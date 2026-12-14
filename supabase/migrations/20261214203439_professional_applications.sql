begin;

create table public.professional_applications (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references public.profiles(id) on delete set null,
  name text not null check (char_length(name) between 2 and 120),
  whatsapp text not null check (whatsapp ~ '^5939[0-9]{8}$'),
  category_id text not null references public.categories(id),
  zone_id text not null references public.service_zones(id),
  experience text not null check (char_length(experience) between 10 and 700),
  services text not null check (char_length(services) between 5 and 600),
  prices text not null check (char_length(prices) between 3 and 500),
  schedule text not null check (char_length(schedule) between 3 and 250),
  tax_status text not null check (tax_status in ('factura','ruc','ninguno')),
  references_note text not null check (char_length(references_note) between 3 and 600),
  rules_version integer not null default 1 check (rules_version > 0),
  state text not null default 'pendiente' check (state in ('pendiente','aprobado','rechazado')),
  created_at timestamptz not null default clock_timestamp(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id) on delete set null,
  review_note text check (char_length(review_note) <= 600),
  check ((state = 'pendiente') = (reviewed_at is null))
);
create unique index professional_applications_pending_phone
  on public.professional_applications(whatsapp) where state = 'pendiente';
create unique index professional_applications_pending_owner
  on public.professional_applications(owner_id) where state = 'pendiente' and owner_id is not null;
create index professional_applications_phone_created on public.professional_applications(whatsapp,created_at desc);
create index professional_applications_admin_queue on public.professional_applications(state,created_at desc);

alter table public.professional_applications enable row level security;
revoke all on public.professional_applications from public,anon,authenticated;
grant select on public.professional_applications to authenticated;
create policy professional_applications_read on public.professional_applications for select to authenticated
  using (owner_id = (select auth.uid()) or (select market_private.current_role()) = 'admin');

create function market_private.submit_professional_application(details jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  phone text;
  value text;
  limits record;
begin
  if coalesce(jsonb_typeof(details),'') <> 'object' or octet_length(details::text) > 8192
    or (details->'accepted_rules') is distinct from 'true'::jsonb
    or exists(select from jsonb_object_keys(details) k where k not in (
      'name','whatsapp','category_id','zone_id','experience','services','prices','schedule','tax_status','references_note','accepted_rules'
    )) then raise exception 'validation_failed'; end if;
  for limits in select * from (values ('name',2,120),('whatsapp',7,24),('category_id',1,80),('zone_id',1,80),
    ('experience',10,700),('services',5,600),('prices',3,500),('schedule',3,250),('tax_status',3,12),('references_note',3,600))
    fields(field,min_length,max_length)
  loop
    value := btrim(details->>limits.field);
    if coalesce(jsonb_typeof(details->limits.field),'') <> 'string'
      or char_length(value) not between limits.min_length and limits.max_length then raise exception 'validation_failed'; end if;
  end loop;
  phone := market_private.normalize_phone(details->>'whatsapp');
  if phone is null or phone !~ '^5939[0-9]{8}$'
    or details->>'tax_status' not in ('factura','ruc','ninguno')
    or not exists(select from public.categories where id=details->>'category_id' and active)
    or not exists(select from public.service_zones where id=details->>'zone_id' and active)
    then raise exception 'validation_failed'; end if;
  if actor is not null and coalesce(market_private.current_role(),'') <> 'client' then raise exception 'access_denied'; end if;

  perform pg_advisory_xact_lock(hashtextextended('apunto-application:'||phone,0));
  if (select count(*) from public.professional_applications where whatsapp=phone and created_at>now()-interval '1 day') < 3 then
    insert into public.professional_applications (owner_id,name,whatsapp,category_id,zone_id,experience,services,prices,schedule,tax_status,references_note)
    values (actor,btrim(details->>'name'),phone,details->>'category_id',details->>'zone_id',btrim(details->>'experience'),
      btrim(details->>'services'),btrim(details->>'prices'),btrim(details->>'schedule'),details->>'tax_status',
      btrim(details->>'references_note'))
    on conflict do nothing;
  end if;
  -- Every valid submission receives the same result. Duplicates reveal no owner or status.
  return jsonb_build_object('received',true);
end $$;

create function market_private.review_professional_application(target uuid, decision text, note text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or market_private.current_role() is distinct from 'admin' then
    raise exception 'access_denied' using errcode='42501';
  end if;
  if decision is null or decision not in ('aprobado','rechazado') or char_length(coalesce(note,''))>600
    then raise exception 'validation_failed'; end if;
  update public.professional_applications set state=decision,review_note=nullif(btrim(note),''),
    reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=target and state='pendiente';
  if not found then raise exception 'order_changed'; end if;
end $$;

create function public.market_apply_professional(p_details jsonb) returns jsonb
language sql set search_path='' as $$
  select market_private.submit_professional_application(p_details)
$$;
create function public.market_review_application(p_application_id uuid, p_state text, p_note text) returns void
language sql set search_path='' as $$
  select market_private.review_professional_application(p_application_id,p_state,p_note)
$$;
revoke execute on function public.market_apply_professional(jsonb),market_private.submit_professional_application(jsonb),
  public.market_review_application(uuid,text,text),market_private.review_professional_application(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.market_apply_professional(jsonb),market_private.submit_professional_application(jsonb)
  to anon,authenticated;
grant execute on function public.market_review_application(uuid,text,text),market_private.review_professional_application(uuid,text,text)
  to authenticated;

notify pgrst,'reload schema';
commit;
