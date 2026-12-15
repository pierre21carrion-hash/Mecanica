begin;

alter table public.services
  add column included_work text not null default '' check (char_length(included_work)<=1200),
  add column excluded_work text not null default '' check (char_length(excluded_work)<=1200);

alter table public.providers
  add column service_ids text[] not null default '{}' check (cardinality(service_ids)<=120),
  add column public_references text not null default '' check (char_length(public_references)<=1600);

grant insert(included_work,excluded_work),update(included_work,excluded_work) on public.services to authenticated;
grant insert(bio,experience_years,avatar,public_listing,coverage,service_ids,public_references),
  update(bio,experience_years,avatar,public_listing,coverage,service_ids,public_references)
  on public.providers to authenticated;

create function market_private.validate_provider_public_fields() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if cardinality(new.service_ids) <> (
    select count(*) from public.services s
    where s.id=any(new.service_ids)
      and (s.category_id=new.category_id or s.category_id=any(new.secondary_category_ids))
  ) or (new.avatar is not null and (char_length(new.avatar)>1000 or
      new.avatar !~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/|$)')) then
    raise check_violation using message='invalid_public_profile';
  end if;
  return new;
end $$;
revoke execute on function market_private.validate_provider_public_fields() from public,anon,authenticated;
create trigger validate_provider_public_fields before insert or update of service_ids,avatar,category_id,secondary_category_ids
  on public.providers for each row execute function market_private.validate_provider_public_fields();

create function market_private.catalog_directory(category text, sector text, provider_key uuid, service_key text)
returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(result)),'[]'::jsonb) from (
    select p.id,p.name,p.category_id,p.coverage,p.bio,p.status,p.experience_years,
      p.secondary_category_ids,p.public_references,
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
      and (service_key is null or exists(
        select from public.services s join public.categories kind on kind.id=s.category_id and kind.active
        where s.id=service_key and s.id=any(p.service_ids) and s.active
          and market_private.provider_eligible(p,s.category_id)
          and (not s.requires_credential or p.status='verificado')
      ))
    order by (p.status='verificado') desc,scores.rating desc nulls last,p.name,p.id limit 100
  ) result
$$;
revoke execute on function market_private.catalog_directory(text,text,uuid,text) from public,anon,authenticated;
grant execute on function market_private.catalog_directory(text,text,uuid,text) to anon,authenticated;

create or replace function market_private.public_directory(category text, sector text, provider_key uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select market_private.catalog_directory(category,sector,provider_key,null)
$$;

create function public.market_service_directory(p_service_id text)
returns jsonb language sql stable set search_path='' as $$
  select market_private.catalog_directory(null,null,null,coalesce(p_service_id,''))
$$;
revoke execute on function public.market_service_directory(text) from public,anon,authenticated;
grant execute on function public.market_service_directory(text) to anon,authenticated;

notify pgrst,'reload schema';
commit;
