begin;

create table market_private.catalog_example_workers (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  bio text not null,
  experience_years smallint not null check (experience_years between 0 and 65),
  public_references text not null,
  example_score numeric(2,1) not null check (example_score between 1 and 5),
  service_ids text[] not null check (cardinality(service_ids) between 1 and 5)
);
alter table market_private.catalog_example_workers enable row level security;
revoke all on market_private.catalog_example_workers from public,anon,authenticated;

create function market_private.example_workers(service_key text, worker_key uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',w.id,'name',w.name,'bio',w.bio,'experience_years',w.experience_years,
    'public_references',w.public_references,'example_score',w.example_score,
    'service_ids',w.service_ids,'example',true
  ) order by w.name),'[]')
  from market_private.catalog_example_workers w
  where (service_key is not null or worker_key is not null)
    and (service_key is null or service_key=any(w.service_ids))
    and (worker_key is null or worker_key=w.id)
$$;
create function public.market_example_workers(p_service_id text default null,p_worker_id uuid default null)
returns jsonb language sql stable set search_path='' as $$
  select market_private.example_workers(p_service_id,p_worker_id)
$$;
revoke execute on function market_private.example_workers(text,uuid),public.market_example_workers(text,uuid)
  from public,anon,authenticated;
grant execute on function market_private.example_workers(text,uuid),public.market_example_workers(text,uuid)
  to anon,authenticated;

create function market_private.clear_worker_cards(confirmation text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  real_count integer;
  example_count integer;
begin
  if market_private.current_role() is distinct from 'admin' then raise insufficient_privilege; end if;
  if confirmation is distinct from 'BORRAR FICHAS' then raise exception 'validation_failed'; end if;

  update public.providers set public_listing=false,bio='',experience_years=0,
    avatar=null,public_references='',service_ids='{}'
  where public_listing or bio<>'' or experience_years<>0 or avatar is not null
    or public_references<>'' or cardinality(service_ids)<>0;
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
create function public.market_clear_worker_cards(p_confirmation text)
returns jsonb language sql set search_path='' as $$
  select market_private.clear_worker_cards(p_confirmation)
$$;
revoke execute on function market_private.clear_worker_cards(text),public.market_clear_worker_cards(text)
  from public,anon,authenticated;
grant execute on function market_private.clear_worker_cards(text),public.market_clear_worker_cards(text)
  to authenticated;

notify pgrst,'reload schema';
commit;
