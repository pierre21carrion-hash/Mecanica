begin;

create function market_private.operations_queue(filters jsonb, page_number integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare total integer; result jsonb;
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then raise exception 'access_denied'; end if;
  if page_number not between 0 and 50000 then raise exception 'validation_failed'; end if;
  with matching as materialized (
    select o.*,jsonb_build_object('full_name',p.full_name,'phone',p.phone) customer
    from public.orders o left join public.profiles p on p.id=o.user_id
    where (coalesce(filters->>'category','')='' or o.category_id=filters->>'category')
      and (coalesce(filters->>'zone','')='' or o.zone_id=filters->>'zone')
      and (coalesce(filters->>'mode','')='' or coalesce(o.request_mode,case when o.is_emergency then 'emergencia' else 'agendado' end)=filters->>'mode')
      and (coalesce(filters->>'status','')='' or (filters->>'status'='open' and o.status not in ('cancelado','completado'))
        or o.status=filters->>'status' or o.flow_status=filters->>'status')
      and (coalesce(filters->>'query','')='' or strpos(translate(lower(concat_ws(' ',o.ref,o.contact_name,p.full_name,o.address)),
        'áéíóúüñ','aeiouun'), translate(lower(left(filters->>'query',120)),'áéíóúüñ','aeiouun'))>0)
  ), page_rows as (
    select * from matching order by (is_emergency and status='nuevo') desc,created_at desc,id limit 24 offset page_number*24
  ) select (select count(*) from matching),coalesce(jsonb_agg(to_jsonb(page_rows)),'[]') into total,result from page_rows;
  return jsonb_build_object('items',result,'total',total);
end $$;

create function market_private.operations_metrics() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then raise exception 'access_denied'; end if;
  return jsonb_build_object(
    'orders', (select count(*) from public.orders),
    'pending', (select count(*) from public.orders where status='nuevo'),
    'urgent', (select count(*) from public.orders where is_emergency and status not in ('cancelado','completado')),
    'today', (select count(*) from public.orders where status not in ('cancelado','completado')
      and (scheduled_at at time zone 'America/Guayaquil')::date=(now() at time zone 'America/Guayaquil')::date),
    'volume', (select coalesce(sum(total_amount),0) from public.orders where status<>'cancelado'),
    'commission', (select coalesce(sum(platform_fee_amount),0) from public.orders where status<>'cancelado'),
    'online', (select count(*) from public.providers where online and status<>'inactivo'),
    'acceptance', (select round(100.0*count(*) filter(where state='aceptado')/nullif(count(*) filter(where state<>'pendiente'),0),1)
      from public.market_activity where kind='oferta'),
    'conversion', (select round(100.0*count(distinct order_id) filter(where state='aceptado')/nullif(count(distinct order_id),0),1)
      from public.market_activity where kind='propuesta'),
    'response_minutes', (select round(avg(extract(epoch from (x.first_at-o.created_at))/60),1) from public.orders o
      join (select order_id,min(created_at) first_at from public.market_activity
        where kind='propuesta' or (kind='evento' and title='aceptado') group by order_id) x on x.order_id=o.id),
    'statuses', (select coalesce(jsonb_object_agg(label,n),'{}') from (select coalesce(flow_status,status) label,count(*) n from public.orders group by 1) q),
    'categories', (select coalesce(jsonb_object_agg(label,n),'{}') from (select c.name label,count(*) n
      from public.orders o join public.categories c on c.id=o.category_id group by 1) q),
    'zones', (select coalesce(jsonb_object_agg(label,n),'{}') from (select coalesce(z.name,'Sin sector') label,count(*) n
      from public.orders o left join public.service_zones z on z.id=o.zone_id group by 1) q));
end $$;

create function public.market_queue(p_filters jsonb,p_page integer)
returns jsonb language sql stable set search_path='' as $$ select market_private.operations_queue(p_filters,p_page) $$;
create function public.market_metrics() returns jsonb language sql stable set search_path='' as $$ select market_private.operations_metrics() $$;
revoke execute on function public.market_queue(jsonb,integer),public.market_metrics() from public,anon,authenticated;
grant execute on function public.market_queue(jsonb,integer),public.market_metrics(),
  market_private.operations_queue(jsonb,integer),market_private.operations_metrics() to authenticated;

notify pgrst, 'reload schema';
commit;
