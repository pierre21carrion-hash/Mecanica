begin;

alter table public.providers
  add column experience_summary text not null default '' check (char_length(experience_summary)<=1600);
grant insert(experience_summary),update(experience_summary) on public.providers to authenticated;

create function market_private.catalog_directory(category text, sector text, provider_key uuid, service_key text, group_categories text[], group_services text[])
returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(result)),'[]'::jsonb) from (
    select p.id,p.name,p.category_id,p.coverage,p.bio,p.status,p.experience_years,
      p.secondary_category_ids,p.public_references,p.experience_summary,
      case when p.avatar ~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/|$)' then p.avatar end as avatar,
      (select coalesce(array_agg(s.id order by s.name),'{}') from public.services s
        join public.categories kind on kind.id=s.category_id and kind.active
        where s.id=any(p.service_ids) and s.active
          and market_private.provider_eligible(p,s.category_id)
          and (not s.requires_credential or p.status='verificado')) as service_ids,
      scores.rating,scores.review_count,
      case when provider_key is null then '[]'::jsonb else
        (select coalesce(jsonb_agg(jsonb_build_object('title',a.title,'detail',a.detail,'photo',a.data->>'path')),'[]')
          from (select title,detail,data from public.market_activity
            where provider_id=p.id and kind='portafolio' and state='publicado'
            order by created_at desc limit 20) a) end as portfolio,
      scores.reviews
    from public.providers p join public.categories c on c.id=p.category_id and c.active
    cross join lateral (
      select round(avg(r.amount),1) rating,count(*) review_count,
        coalesce(jsonb_agg(jsonb_build_object('rating',r.amount,'detail',r.detail)
          order by r.created_at desc) filter (where provider_key is not null and r.pos<=20),'[]') reviews
      from (
        select a.amount,a.detail,a.created_at,row_number() over (order by a.created_at desc,a.id) pos
        from public.market_activity a join public.orders job on job.id=a.order_id
        where a.provider_id=p.id and a.kind='resena' and a.state='publicado' and a.data->>'direction'='provider'
          and job.provider_id=p.id and job.user_id=a.owner_id and job.status='completado'
          and job.payment_status='pagado_al_profesional'
      ) r
    ) scores
    where p.public_listing and not p.is_demo and lower(p.name) not like 'equipo demo %'
      and p.status<>'inactivo' and (provider_key is null or p.id=provider_key)
      and (category is null or market_private.provider_eligible(p,category))
      and (sector is null or cardinality(p.coverage)=0 or sector=any(p.coverage))
      and ((service_key is null and group_categories is null and group_services is null) or exists(
        select from public.services s join public.categories kind on kind.id=s.category_id and kind.active
        where s.id=any(p.service_ids) and s.active and (
          s.id=service_key or s.category_id=any(group_categories) or s.id=any(group_services)
        )
          and market_private.provider_eligible(p,s.category_id)
          and (not s.requires_credential or p.status='verificado')
      ))
    order by (p.status='verificado') desc,scores.rating desc nulls last,p.name,p.id limit 100
  ) result
$$;
revoke execute on function market_private.catalog_directory(text,text,uuid,text,text[],text[])
  from public,anon,authenticated;
grant execute on function market_private.catalog_directory(text,text,uuid,text,text[],text[])
  to anon,authenticated;

create or replace function market_private.catalog_directory(category text, sector text, provider_key uuid, service_key text)
returns jsonb language sql stable security definer set search_path='' as $$
  select market_private.catalog_directory(category,sector,provider_key,service_key,null,null)
$$;

create function public.market_group_directory(p_categories text[],p_services text[])
returns jsonb language sql stable set search_path='' as $$
  select case when coalesce(cardinality(p_categories),0)<=12 and coalesce(cardinality(p_services),0)<=40 then
    market_private.catalog_directory(null,null,null,null,coalesce(p_categories,'{}'),coalesce(p_services,'{}'))
    else '[]'::jsonb end
$$;
revoke execute on function public.market_group_directory(text[],text[]) from public,anon,authenticated;
grant execute on function public.market_group_directory(text[],text[]) to anon,authenticated;

create or replace function market_private.clear_worker_cards(confirmation text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  real_count integer;
  example_count integer;
begin
  if market_private.current_role() is distinct from 'admin' then raise insufficient_privilege; end if;
  if confirmation is distinct from 'BORRAR FICHAS' then raise exception 'validation_failed'; end if;

  update public.providers set public_listing=false,bio='',experience_years=0,
    avatar=null,public_references='',experience_summary='',service_ids='{}'
  where public_listing or bio<>'' or experience_years<>0 or avatar is not null
    or public_references<>'' or experience_summary<>'' or cardinality(service_ids)<>0;
  get diagnostics real_count = row_count;
  delete from market_private.catalog_example_workers;
  get diagnostics example_count = row_count;
  if real_count+example_count>0 then
    insert into public.market_activity(kind,owner_id,title,data)
    values('evento',auth.uid(),'Fichas de trabajadores borradas',
      jsonb_build_object('profiles_cleared',real_count,'examples_deleted',example_count));
  end if;
  return jsonb_build_object('profiles_cleared',real_count,'examples_deleted',example_count);
end $$;
notify pgrst,'reload schema';
commit;
