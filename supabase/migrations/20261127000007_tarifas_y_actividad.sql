begin;

create table public.provider_service_rates (
  provider_id uuid references public.providers(id) on delete cascade,
  service_id text references public.services(id) on delete cascade,
  amount numeric(10,2) not null check (amount between 0 and 100000),
  primary key(provider_id,service_id)
);
alter table public.provider_service_rates enable row level security;
revoke all on public.provider_service_rates from public,anon,authenticated;
grant select on public.provider_service_rates to authenticated;
create policy own_provider_rates on public.provider_service_rates for select to authenticated using (
  (select market_private.current_role()) in ('staff','admin') or exists(select 1 from public.providers p
    where p.id=provider_id and p.profile_id=(select auth.uid()))
);

create function market_private.set_rate(target text, price numeric) returns numeric
language plpgsql security definer set search_path='' as $$
declare item public.services; provider public.providers;
begin
  if coalesce(market_private.current_role(),'')<>'provider' then raise exception 'access_denied'; end if;
  item:=market_private.fetch_service(target);
  select * into provider from public.providers where profile_id=auth.uid();
  if not found or not market_private.provider_eligible(provider,item.category_id) or price is null
    or price not between item.base_price and greatest(item.base_price,coalesce(item.price_ceiling,item.base_price))
    or not ('agendado'=any(coalesce(item.request_modes,array[item.mode]))) then raise exception 'validation_failed'; end if;
  insert into public.provider_service_rates(provider_id,service_id,amount) values(provider.id,item.id,price)
    on conflict(provider_id,service_id) do update set amount=excluded.amount;
  return round(price,2);
end $$;

create function market_private.direct_price(target text, chosen uuid, coupon text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare item public.services; result jsonb; price numeric; discount numeric;
begin
  item:=market_private.fetch_service(target);
  result:=market_private.coupon_preview(target,coupon);
  select r.amount into price from public.provider_service_rates r where r.service_id=item.id and r.provider_id=chosen
    and r.amount between item.base_price and greatest(item.base_price,coalesce(item.price_ceiling,item.base_price));
  if price is null then return result; end if;
  discount:=(result->>'discount_amount')::numeric;
  return market_private.breakdown(price-discount,item.extra_fee,market_private.catalog_rate(item))
    || jsonb_build_object('discount_amount',discount);
end $$;

alter table public.orders add column catalog_commission_only boolean not null default false;
create function market_private.preserve_catalog_commission() returns trigger language plpgsql set search_path='' as $$
begin
  if new.catalog_commission_only then new.platform_fee_pct:=new.catalog_fee_pct; end if;
  return new;
end $$;
create trigger orders_catalog_commission before update on public.orders
  for each row execute function market_private.preserve_catalog_commission();

create or replace function market_private.sync_flow() returns trigger language plpgsql set search_path='' as $$
begin
  if old.flow_status='pendiente_aprobacion_extras' and new.flow_status is not distinct from old.flow_status
    and (new.status='completado' or new.payment_status<>'pendiente') then raise exception 'invalid_transition'; end if;
  if new.flow_status in ('expirado','rechazado','cancelado') and new.flow_status is distinct from old.flow_status then
    new.status:='cancelado';
  elsif new.status is distinct from old.status and new.flow_status is not distinct from old.flow_status then
    new.flow_status:=case new.status when 'nuevo' then 'solicitado' when 'confirmado' then 'asignado'
      when 'en_proceso' then 'en_progreso' else new.status end;
  end if;
  return new;
end $$;

create or replace function market_private.order_with_provider_rate(payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare target text:=payload->>'service_id'; chosen uuid; direct_quote jsonb; original jsonb; result jsonb; job public.orders;
  modern boolean:=coalesce(payload ? 'request_mode',false);
begin
  if not modern and coalesce(payload->>'provider_id','')='' then return market_private.create_order(payload); end if;
  perform pg_advisory_xact_lock(hashtextextended('market-request:'||lower(payload->>'request_id'),0));
  if exists(select 1 from market_private.requests where request_hash=sha256(lower(payload->>'request_id')::bytea)) then
    return market_private.create_order(payload);
  end if;
  if coalesce(payload->>'provider_id','')<>'' then
    begin chosen:=(payload->>'provider_id')::uuid;
    exception when invalid_text_representation then raise exception 'validation_failed'; end;
    perform 1 from public.services where id=target for share;
    perform 1 from public.provider_service_rates where provider_id=chosen and service_id=target for share;
    direct_quote:=market_private.direct_price(target,chosen,payload->>'coupon');
    original:=market_private.coupon_preview(target,payload->>'coupon');
    if payload ? 'quoted_total' and (jsonb_typeof(payload->'quoted_total')<>'number'
      or (payload->>'quoted_total')::numeric<>(direct_quote->>'total_amount')::numeric) then raise exception 'quote_changed'; end if;
    result:=market_private.create_order(payload || jsonb_build_object('quoted_total',original->'total_amount'));
  else result:=market_private.create_order(payload);
  end if;
  update public.orders set base_amount=coalesce((direct_quote->>'base_amount')::numeric,base_amount),catalog_commission_only=modern
    where ref=result->>'ref' and user_id is not distinct from auth.uid() and branch is null
    returning * into job;
  return result||market_private.order_result(job)||jsonb_build_object('flow_status',job.flow_status,'discount_amount',job.discount_amount);
end $$;

create function public.market_set_rate(p_service_id text,p_amount numeric) returns numeric language sql set search_path='' as $$
  select market_private.set_rate(p_service_id,p_amount)
$$;
create function public.market_direct_price(p_service_id text,p_provider uuid,p_coupon text default null) returns jsonb
language sql stable set search_path='' as $$ select market_private.direct_price(p_service_id,p_provider,p_coupon) $$;
create or replace function public.market_create_order(p_payload jsonb) returns jsonb language sql set search_path='' as $$
  select market_private.order_with_provider_rate(p_payload)
$$;
revoke execute on function public.market_set_rate(text,numeric),public.market_direct_price(text,uuid,text) from public,anon,authenticated;
grant execute on function public.market_set_rate(text,numeric),market_private.set_rate(text,numeric) to authenticated;
grant execute on function public.market_direct_price(text,uuid,text),market_private.direct_price(text,uuid,text),
  market_private.order_with_provider_rate(jsonb) to anon,authenticated;

create function market_private.published_portfolio(object_name text) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.market_activity a join public.providers p on p.id=a.provider_id
    where a.kind='portafolio' and a.state='publicado' and a.data->>'path'=object_name
      and object_name like a.owner_id::text||'/imagen/%' and p.public_listing and p.status<>'inactivo')
$$;
grant execute on function market_private.published_portfolio(text) to anon,authenticated;
do $$ begin
  if to_regclass('storage.objects') is not null then
    execute 'create policy market_public_portfolio on storage.objects for select to anon,authenticated
      using (bucket_id=''market-media'' and market_private.published_portfolio(name))';
  end if;
end $$;

create function market_private.audit_order(order_key uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then raise exception 'access_denied'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(rows) order by created_at),'[]') from (
    select title,created_at,detail from public.market_activity where order_id=order_key and kind='evento'
    union all
    select 'Edición operativa',e.created_at,coalesce(p.full_name,'Operaciones')||' · '||coalesce(e.changes->'to'->>'status','Actualización')
    from market_private.order_events e left join public.profiles p on p.id=e.actor_id where e.order_id=order_key
    order by created_at desc limit 100
  ) rows);
end $$;
create function public.market_audit_order(p_order_id uuid) returns jsonb language sql stable set search_path='' as $$
  select market_private.audit_order(p_order_id)
$$;
revoke execute on function public.market_audit_order(uuid) from public,anon,authenticated;
grant execute on function public.market_audit_order(uuid),market_private.audit_order(uuid) to authenticated;

create function market_private.prepare_recurrence(template uuid, next_slot timestamptz, request uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare plan public.market_activity; prev public.orders; result jsonb;
begin
  if auth.uid() is null then raise exception 'login_required'; end if;
  select * into plan from public.market_activity where id=template and owner_id=auth.uid() and kind='recurrente' and state='activo' for update;
  if not found then raise exception 'access_denied'; end if;
  select * into prev from public.orders where user_id=auth.uid() and service=plan.data->>'service_id' and request_mode='agendado'
    and status<>'cancelado' order by created_at desc limit 1;
  if not found then raise exception 'validation_failed'; end if;
  if plan.expires_at is not null and next_slot<plan.expires_at and not exists(select 1 from market_private.requests
    where request_hash=sha256(request::text::bytea) and actor_id=auth.uid()) then raise exception 'slot_unavailable'; end if;
  result:=market_private.order_with_provider_rate(jsonb_build_object('service_id',prev.service,'request_id',request,'request_mode','agendado',
    'details',prev.details,'address',prev.address,'lat',prev.lat,'lng',prev.lng,'zone_id',prev.zone_id,'scheduled_at',next_slot,
    'guest_name',prev.contact_name,'guest_phone',prev.contact_phone));
  update public.market_activity set expires_at=greatest(expires_at,next_slot+case plan.data->>'frequency'
    when 'semanal' then interval '7 days' else interval '1 month' end) where id=plan.id;
  return result;
end $$;
create function public.market_recurrence(p_template uuid,p_slot timestamptz,p_request_id uuid) returns jsonb language sql set search_path='' as $$
  select market_private.prepare_recurrence(p_template,p_slot,p_request_id)
$$;
revoke execute on function public.market_recurrence(uuid,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.market_recurrence(uuid,timestamptz,uuid),market_private.prepare_recurrence(uuid,timestamptz,uuid) to authenticated;

create function public.market_my_rating() returns numeric language sql stable set search_path='' as $$
  select round(sum(a.amount*case when a.created_at>now()-interval '90 days' then 2 else 1 end)
    / nullif(sum(case when a.created_at>now()-interval '90 days' then 2 else 1 end),0),2)
  from public.market_activity a where a.kind='resena' and a.state='publicado' and a.recipient_id=(select auth.uid())
$$;
revoke execute on function public.market_my_rating() from public,anon,authenticated;
grant execute on function public.market_my_rating() to authenticated;

-- Some early marketplace snapshots predate replay-safe client cancellation.
create or replace function market_private.cancel_order(order_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid:=auth.uid(); changed public.orders;
begin
  if actor is null then raise exception 'access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(603051,1);
  update public.orders set status='cancelado',updated_at=clock_timestamp()
    where id=order_key and user_id=actor and status='nuevo' and payment_status='pendiente' returning * into changed;
  if not found then
    select * into changed from public.orders where id=order_key and user_id=actor and status='cancelado';
    if not found then raise exception 'order_not_found'; end if;
  else
    insert into market_private.order_events(order_id,actor_id,changes)
      values(order_key,actor,'{"from":{"status":"nuevo"},"to":{"status":"cancelado"}}');
  end if;
  return market_private.order_result(changed);
end $$;

create function market_private.advance_dispatch_rounds() returns integer language plpgsql set search_path='' as $$
declare key uuid; processed integer:=0;
begin
  if not pg_try_advisory_xact_lock(603051,1) then return 0; end if;
  for key in select o.id from public.orders o where o.flow_status='buscando_profesional' and o.provider_id is null
    and not exists(select 1 from public.market_activity a where a.order_id=o.id and a.kind='oferta'
      and a.state='pendiente' and a.expires_at>clock_timestamp())
    order by o.updated_at limit 40 for update skip locked
  loop
    perform market_private.dispatch(key);
    processed:=processed+1;
    update public.orders set updated_at=clock_timestamp() where id=key;
  end loop;
  return processed;
end $$;
revoke execute on function market_private.advance_dispatch_rounds() from public,anon,authenticated;

do $$ begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('apunto_emergency_rounds','* * * * *','select market_private.advance_dispatch_rounds()');
  end if;
end $$;


create or replace function market_private.demo_simulate(order_key uuid, action text, request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid(); job public.orders; step text; result jsonb; matched uuid;
begin
  if not exists(select 1 from market_private.demo_actors where profile_id=actor)
    or market_private.current_role()<>'admin' then raise exception 'access_denied'; end if;
  if request is null or action not in ('avanzar','mover','mensaje') then raise exception 'validation_failed'; end if;
  perform pg_advisory_xact_lock(603051,1);
  select a.result into result from market_private.action_requests a where a.actor_id=actor and a.request_id=request and a.action='demo-'||$2;
  if found then return result; end if;
  if (select count(*) from market_private.action_requests where actor_id=actor and created_at>now()-interval '1 minute')>=45 then raise exception 'rate_limited'; end if;
  select * into job from public.orders where id=order_key and ref like 'DEMO-%' for update;
  if not found then raise exception 'order_not_found'; end if;
  case action when 'avanzar' then
    step:=case job.flow_status when 'solicitado' then 'asignado' when 'buscando_profesional' then 'asignado'
      when 'propuestas_recibidas' then 'asignado' when 'asignado' then 'aceptado' when 'aceptado' then 'en_camino'
      when 'en_camino' then 'en_sitio' when 'en_sitio' then 'en_progreso' when 'en_progreso' then 'completado'
      when 'completado' then 'calificado' end;
    if step is null then raise exception 'invalid_transition'; end if;
    if job.provider_id is null and step='asignado' then
      select c.provider_id into matched from public.services s cross join lateral market_private.candidates(
        s,job.zone_id,job.lat,job.lng,job.scheduled_at,job.scheduled_end_at,false,job.id) c
      join public.providers p on p.id=c.provider_id and p.is_demo
      where s.id=job.service order by (p.profile_id is not null) desc limit 1;
      if matched is null then raise exception 'provider_unavailable'; end if;
      update public.orders set provider_id=matched where id=job.id returning * into job;
    end if;
    job:=market_private.apply_flow(job,step);
  when 'mover' then
    if job.flow_status<>'en_camino' or job.lat is null then raise exception 'invalid_transition'; end if;
    insert into public.market_activity(kind,owner_id,order_id,title,data)
      values('evento',actor,job.id,'Posición de demostración',jsonb_build_object(
        'lat',job.lat + .001+random()*.004,'lng',job.lng - .001-random()*.004));
  when 'mensaje' then
    insert into public.market_activity(kind,owner_id,order_id,title,detail)
      values('mensaje',actor,job.id,'Mensaje de demostración','Hola, ya estoy coordinando la visita. Te aviso al llegar.');
    if job.user_id is not null then
      insert into public.market_activity(kind,recipient_id,order_id,title,detail)
        values('notificacion',job.user_id,job.id,'Mensaje nuevo',job.ref);
    end if;
  end case;
  result:=jsonb_build_object('id',job.id,'state',job.flow_status);
  insert into market_private.action_requests(actor_id,request_id,action,result) values(actor,request,'demo-'||action,result);
  return result;
end $$;

notify pgrst, 'reload schema';
commit;
