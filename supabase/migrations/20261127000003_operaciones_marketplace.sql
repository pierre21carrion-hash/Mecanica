begin;

create table public.service_zones (
  id text primary key, name text not null unique, lat numeric not null, lng numeric not null,
  active boolean not null default true
);
insert into public.service_zones values
 ('carolina','La Carolina',-0.1849,-78.4842,true), ('cotocollao','Cotocollao',-0.1095,-78.4997,true),
 ('centro','Centro Histórico',-0.2200,-78.5110,true), ('chillogallo','Chillogallo',-0.2868,-78.5520,true),
 ('cumbaya','Cumbayá',-0.1984,-78.4292,true), ('tumbaco','Tumbaco',-0.2138,-78.4001,true),
 ('chillos','Valle de los Chillos',-0.3174,-78.4497,true), ('calderon','Calderón',-0.0961,-78.4291,true),
 ('floresta','La Floresta',-0.2072,-78.4825,true), ('quitumbe','Quitumbe',-0.3147,-78.5479,true);
alter table public.service_zones enable row level security;
revoke all on public.service_zones from public,anon,authenticated;
grant select on public.service_zones to anon,authenticated;
grant insert,update on public.service_zones to authenticated;
create policy zone_read on public.service_zones for select to anon,authenticated using (active);
create policy zone_admin on public.service_zones for all to authenticated
  using ((select market_private.current_role())='admin') with check ((select market_private.current_role())='admin');

alter table public.providers
  add column online boolean not null default false,
  add column bio text not null default '' check (char_length(bio)<=1200),
  add column experience_years integer not null default 0 check (experience_years between 0 and 65),
  add column coverage text[] not null default '{}',
  add column weekly_days smallint[] not null default '{1,2,3,4,5,6}',
  add column opens_at time not null default '08:00',
  add column closes_at time not null default '18:30',
  add column is_demo boolean not null default false,
  add column public_listing boolean not null default false,
  add column avatar text,
  add constraint provider_working_hours check (closes_at > opens_at and weekly_days <@ array[1,2,3,4,5,6,7]::smallint[]);

alter table market_private.settings
  add column cancellation_hours integer not null default 2 check (cancellation_hours between 0 and 72),
  add column search_radius_km numeric not null default 20 check (search_radius_km between 1 and 100),
  add column offer_seconds integer not null default 120 check (offer_seconds between 15 and 3600),
  add column offer_batch integer not null default 3 check (offer_batch between 1 and 15),
  add column match_order text not null default 'distancia' check (match_order in ('distancia','calificacion'));

alter table public.orders
  add column request_mode text check (request_mode in ('agendado','emergencia','cotizacion','visita_tecnica','proyecto')),
  add column zone_id text references public.service_zones(id),
  add column flow_status text check (flow_status in ('solicitado','buscando_profesional','propuestas_recibidas',
    'asignado','aceptado','en_camino','en_sitio','en_progreso','pendiente_aprobacion_extras','completado','calificado',
    'cancelado','rechazado','expirado','en_disputa')),
  add column discount_amount numeric(10,2) not null default 0 check (discount_amount between 0 and 100000),
  add column included_extra numeric(10,2) not null default 0 check (included_extra >= 0),
  drop constraint orders_current_fields_check;
alter table public.orders add constraint orders_current_fields_check check (
  branch is not null or (
    service is not null and base_amount is not null and extra_amount is not null
    and platform_fee_pct is not null and catalog_fee_pct is not null
    and char_length(btrim(address)) between 3 and 500
    and contact_name is not null and char_length(btrim(contact_name)) between 2 and 100
    and contact_phone is not null and contact_phone ~ '^[1-9][0-9]{6,14}$'
    and ((lat is null and lng is null) or (lat is not null and lng is not null and lat between -90 and 90 and lng between -180 and 180))
    and ((is_emergency and scheduled_at is null and scheduled_end_at is null)
      or (not is_emergency and user_id is not null and (
        (request_mode in ('cotizacion','visita_tecnica','proyecto') and scheduled_at is null and scheduled_end_at is null)
        or (provider_id is not null and scheduled_at is not null and scheduled_end_at is not null and scheduled_end_at > scheduled_at))))
    and ((user_id is not null and guest_name is null and guest_phone is null)
      or (user_id is null and is_emergency and guest_name is not null and guest_phone is not null
        and guest_name=contact_name and guest_phone=contact_phone))
  ));

-- Each record has an owner and optional recipient or order. Order access is checked at read time.
create table public.market_activity (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('evento','notificacion','propuesta','extra','mensaje','resena','ticket','incidencia',
    'direccion','vehiculo','propiedad','favorito','recurrente','alta','documento','portafolio','bloqueo','oferta',
    'equipo','miembro','proyecto','hito','foto','cupon')),
  owner_id uuid references public.profiles(id),
  recipient_id uuid references public.profiles(id),
  order_id uuid references public.orders(id),
  provider_id uuid references public.providers(id),
  state text not null default 'activo',
  title text not null check (char_length(btrim(title)) between 1 and 140),
  detail text not null default '' check (char_length(detail) <= 2500),
  amount numeric(10,2) check (amount between 0 and 100000),
  data jsonb not null default '{}' check (jsonb_typeof(data)='object' and octet_length(data::text)<=8192),
  expires_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create index activity_order_idx on public.market_activity(order_id,kind,created_at);
create index activity_owner_idx on public.market_activity(owner_id,kind,created_at desc);
create index activity_recipient_idx on public.market_activity(recipient_id,kind,created_at desc);
create index activity_provider_idx on public.market_activity(provider_id,kind,created_at desc);
create unique index activity_one_review on public.market_activity(order_id,owner_id) where kind='resena';
create unique index activity_open_quote on public.market_activity(order_id,provider_id) where kind='propuesta' and state='pendiente';
create unique index activity_unique_coupon on public.market_activity(upper(title)) where kind='cupon';
create unique index activity_one_offer on public.market_activity(order_id,provider_id) where kind='oferta';
create index orders_dashboard_idx on public.orders(created_at desc,id desc);
create index orders_zone_idx on public.orders(zone_id,created_at desc);

create table market_private.action_requests (
  actor_id uuid not null references public.profiles(id), request_id uuid not null,
  action text not null, result jsonb, created_at timestamptz not null default now(),
  primary key(actor_id,request_id)
);
create index action_rate_idx on market_private.action_requests(actor_id,created_at desc);
alter table market_private.action_requests enable row level security;
revoke all on market_private.action_requests from public,anon,authenticated;

create function market_private.can_read_order(order_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.orders o left join public.providers p on p.id=o.provider_id
    where o.id=order_key and (o.user_id=auth.uid() or p.profile_id=auth.uid()
      or market_private.current_role() in ('staff','admin')))
$$;

alter table public.market_activity enable row level security;
revoke all on public.market_activity from public,anon,authenticated;
grant select on public.market_activity to authenticated;
grant execute on function market_private.can_read_order(uuid) to authenticated;
create policy market_activity_read on public.market_activity for select to authenticated using (
  owner_id=(select auth.uid()) or recipient_id=(select auth.uid())
  or (kind in ('evento','extra','mensaje','foto','proyecto','hito') and market_private.can_read_order(order_id))
  or (kind='propuesta' and market_private.can_read_order(order_id) and exists (
    select 1 from public.orders o where o.id=order_id and o.user_id=(select auth.uid())))
  or (kind in ('alta','documento','ticket','incidencia','cupon','resena','oferta','propuesta','bloqueo','equipo','miembro')
    and (select market_private.current_role()) in ('staff','admin'))
);

create function market_private.distance_km(y numeric,x numeric,py numeric,px numeric)
returns numeric language sql immutable strict set search_path='' as $$
  select (6371 * 2 * asin(least(1.0,sqrt(power(sin(radians((py-y)/2)),2)
    + cos(radians(y))*cos(radians(py))*power(sin(radians((px-x)/2)),2)))))::numeric
$$;

create function market_private.provider_schedule(p public.providers, starts timestamptz, ends timestamptz, ignore_order uuid)
returns boolean language sql stable set search_path='' as $$
  select (extract(isodow from starts at time zone 'America/Guayaquil')::smallint=any(p.weekly_days))
    and (starts at time zone 'America/Guayaquil')::time >= p.opens_at
    and (ends at time zone 'America/Guayaquil')::time <= p.closes_at
    and market_private.provider_fits(p.id,p.category_id,starts,ends,ignore_order)
    and not exists(select 1 from public.market_activity a where a.provider_id=p.id and a.kind='bloqueo' and a.state='activo'
      and a.expires_at > starts and (a.data->>'start')::timestamptz < ends)
$$;

create function market_private.candidates(item public.services, zone_key text, y numeric, x numeric,
  starts timestamptz, ends timestamptz, live boolean, ignore_order uuid default null)
returns table (provider_id uuid, distance_km numeric) language sql stable set search_path='' as $$
  select p.id, d.km from public.providers p
  cross join market_private.settings policy
  left join public.service_zones target on target.id=zone_key
  left join lateral (
    select min(market_private.distance_km(coalesce(y,target.lat),coalesce(x,target.lng),z.lat,z.lng)) km
    from public.service_zones z where z.id=any(p.coverage) and z.active
  ) d on true
  where market_private.provider_eligible(p,item.category_id)
    and (not item.requires_credential or p.status='verificado')
    and (not live or (p.online and p.profile_id is not null))
    and (not live or not exists(select 1 from public.orders busy where busy.provider_id=p.id and busy.is_emergency
      and busy.status in ('confirmado','en_camino','en_proceso') and busy.id is distinct from ignore_order))
    and (zone_key is null or cardinality(p.coverage)=0 or zone_key=any(p.coverage) or (live and d.km<=policy.search_radius_km))
    and (not live or coalesce(d.km,0)<=policy.search_radius_km)
    and (starts is null or market_private.provider_schedule(p,starts,ends,ignore_order))
  order by case when policy.match_order='calificacion' then p.rating end desc nulls last,
    d.km nulls last, (p.status='verificado') desc,p.rating desc nulls last,p.id
$$;

create function market_private.dispatch(order_key uuid) returns integer
language plpgsql set search_path='' as $$
declare
  job public.orders; item public.services; policy market_private.settings; count_offers integer;
begin
  select * into job from public.orders where id=order_key for update;
  if not found or not job.is_emergency or job.provider_id is not null
    or job.status in ('cancelado','completado') or job.flow_status='expirado' then return 0; end if;
  update public.market_activity set state='expirado'
    where order_id=job.id and kind='oferta' and state='pendiente' and expires_at<=clock_timestamp();
  select count(*) into count_offers from public.market_activity where order_id=job.id and kind='oferta' and state='pendiente';
  if count_offers > 0 then return count_offers; end if;
  select * into item from public.services where id=job.service;
  select * into policy from market_private.settings;
  insert into public.market_activity(kind,recipient_id,order_id,provider_id,state,title,detail,expires_at)
  select 'oferta',p.profile_id,job.id,p.id,'pendiente',item.name,coalesce(z.name,'Quito'),clock_timestamp()+make_interval(secs=>policy.offer_seconds)
  from market_private.candidates(item,job.zone_id,job.lat,job.lng,now(),now()+make_interval(mins=>item.duration_minutes),true,job.id) match
  join public.providers p on p.id=match.provider_id left join public.service_zones z on z.id=job.zone_id
  where not exists(select 1 from public.market_activity old where old.order_id=job.id and old.provider_id=p.id and old.kind='oferta')
  limit policy.offer_batch;
  get diagnostics count_offers = row_count;
  update public.orders set flow_status=case when count_offers=0 and exists (select 1 from public.market_activity
    where order_id=job.id and kind='oferta') then 'expirado' else 'buscando_profesional' end, updated_at=clock_timestamp()
  where id=job.id and flow_status is distinct from case when count_offers=0 and exists (select 1 from public.market_activity
    where order_id=job.id and kind='oferta') then 'expirado' else 'buscando_profesional' end;
  return count_offers;
end $$;

create function market_private.flow_event() returns trigger language plpgsql security definer set search_path='' as $$
declare
  recipient uuid;
begin
  if tg_op='UPDATE' and new.flow_status is not distinct from old.flow_status and new.provider_id is not distinct from old.provider_id then return new; end if;
  if tg_op='INSERT' and new.flow_status is null then return new; end if;
  select p.profile_id into recipient from public.providers p where p.id=new.provider_id;
  insert into public.market_activity(kind,owner_id,order_id,title,data)
    values('evento',auth.uid(),new.id,coalesce(new.flow_status,new.status),jsonb_build_object('ref',new.ref));
  insert into public.market_activity(kind,recipient_id,order_id,title,detail)
    select 'notificacion',u,new.id,coalesce(new.flow_status,new.status),new.ref
    from (select distinct unnest(array[new.user_id,recipient])) v(u) where u is not null;
  return new;
end $$;

-- Order rows must exist before activity acquires the order foreign key.
create function market_private.sync_flow() returns trigger language plpgsql set search_path='' as $$
begin
  if new.status is distinct from old.status and new.flow_status is not distinct from old.flow_status then
    new.flow_status := case new.status when 'nuevo' then 'solicitado' when 'confirmado' then 'asignado'
      when 'en_proceso' then 'en_progreso' else new.status end;
  end if;
  return new;
end $$;
create trigger orders_sync_flow before update on public.orders for each row execute function market_private.sync_flow();
create trigger orders_flow_events after insert or update on public.orders for each row execute function market_private.flow_event();

-- Extended request validation, quote snapshot and reservation share the existing RPC.

create or replace function market_private.create_order(payload jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  requester public.profiles%rowtype;
  item public.services%rowtype;
  assigned public.providers%rowtype;
  created public.orders%rowtype;
  previous market_private.requests%rowtype;
  request_key bytea;
  phone_key bytea;
  customer_name text;
  customer_phone text;
  street text;
  start_at timestamptz;
  end_at timestamptz;
  latitude numeric;
  longitude numeric;
  catalog_pct numeric;
  mode_answers jsonb;
  result jsonb;
  kind text;
  sector text;
  chosen uuid;
  discount numeric := 0;
begin
  if coalesce(jsonb_typeof(payload),'') <> 'object' or octet_length(payload::text) > 12288 then
    raise exception 'validation_failed';
  end if;
  if exists (select 1 from jsonb_object_keys(payload) k where k not in (
     'service_id','details','address','lat','lng','scheduled_at','guest_name','guest_phone','request_id','quoted_total','request_mode','zone_id','provider_id','coupon'
   )) or coalesce(payload->>'request_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    raise exception 'validation_failed';
  end if;
  request_key := sha256(lower(payload->>'request_id')::bytea);
  perform pg_advisory_xact_lock(hashtextextended('market-request:' || lower(payload->>'request_id'),0));
  select * into previous from market_private.requests where request_hash = request_key;
  if found then
    if previous.actor_id is distinct from actor then raise exception 'access_denied' using errcode = '42501'; end if;
    select * into strict created from public.orders where id = previous.order_id;
    result := market_private.order_result(created);
    if actor is null then result := result || jsonb_build_object('tracking_token',lower(payload->>'request_id')); end if;
    return result;
  end if;

  if coalesce(jsonb_typeof(payload->'service_id'),'') <> 'string'
     or coalesce(jsonb_typeof(payload->'address'),'') <> 'string'
     or char_length(btrim(payload->>'address')) not between 3 and 500 then
    raise exception 'validation_failed';
  end if;
  street := btrim(payload->>'address');
  select s.* into item from public.services s join public.categories c on c.id = s.category_id
  where s.id = payload->>'service_id' and s.active and c.active
  for share of s,c;
  if not found then raise exception 'catalog_unavailable'; end if;
  if actor is null and item.mode <> 'emergencia' then raise exception 'login_required'; end if;
  kind := coalesce(payload->>'request_mode',item.mode);
  sector := nullif(payload->>'zone_id','');
  if not (kind=any(coalesce(item.request_modes,array[item.mode]))) then raise exception 'catalog_unavailable'; end if;
  if (kind='emergencia') <> (item.mode='emergencia') then raise exception 'validation_failed'; end if;
  if sector is not null and not exists(select 1 from public.service_zones where id=sector and active) then
    raise exception 'validation_failed';
  end if;
  if nullif(payload->>'provider_id','') is not null then
    if kind <> 'agendado' or (payload->>'provider_id') !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
      raise exception 'validation_failed';
    end if;
    chosen := (payload->>'provider_id')::uuid;
  end if;
  if actor is not null then
    select * into requester from public.profiles where id = actor;
    if not found then raise exception 'access_denied' using errcode = '42501'; end if;
  end if;

  if coalesce(jsonb_typeof(payload->'guest_name'),'null') not in ('string','null')
     or coalesce(jsonb_typeof(payload->'guest_phone'),'null') not in ('string','null') then
    raise exception 'invalid_contact';
  end if;
  customer_name := btrim(coalesce(nullif(payload->>'guest_name',''),requester.full_name,''));
  customer_phone := market_private.normalize_phone(coalesce(nullif(payload->>'guest_phone',''),requester.phone));
  if char_length(customer_name) not between 2 and 100 or customer_phone is null then
    raise exception 'invalid_contact';
  end if;
  phone_key := sha256(customer_phone::bytea);
  if actor is null then
    perform pg_advisory_xact_lock(hashtextextended('market-guest:' || customer_phone,0));
    if (select count(*) from market_private.requests where actor_id is null and phone_hash = phone_key
        and created_at > now() - interval '20 minutes') >= 3 then raise exception 'rate_limited'; end if;
  else
    perform pg_advisory_xact_lock(hashtextextended('market-actor:' || actor::text,0));
    if (select count(*) from market_private.requests where actor_id = actor
        and created_at > now() - interval '20 minutes') >= 8 then raise exception 'rate_limited'; end if;
  end if;

  if coalesce(jsonb_typeof(payload->'lat'),'null') = 'number' and jsonb_typeof(payload->'lng') = 'number' then
    latitude := (payload->>'lat')::numeric;
    longitude := (payload->>'lng')::numeric;
    if latitude not between -90 and 90 or longitude not between -180 and 180 then raise exception 'validation_failed'; end if;
  elsif coalesce(jsonb_typeof(payload->'lat'),'null') <> 'null' or coalesce(jsonb_typeof(payload->'lng'),'null') <> 'null' then
    raise exception 'validation_failed';
  end if;
  mode_answers := coalesce(payload->'details','{}'::jsonb);
  perform market_private.validate_answers(mode_answers,
    (select questions from public.categories where id = item.category_id),item.mode);
  if nullif(btrim(payload->>'coupon'),'') is not null then
    select round(item.base_price * a.amount / 100,2) into discount
    from public.market_activity a where a.kind='cupon' and a.state='activo'
      and upper(a.title)=upper(btrim(payload->>'coupon')) and (a.expires_at is null or a.expires_at>now());
    if not found then raise exception 'coupon_invalid'; end if;
  end if;
  if payload ? 'quoted_total' then
    if jsonb_typeof(payload->'quoted_total') <> 'number' then raise exception 'validation_failed'; end if;
    if (payload->>'quoted_total')::numeric <> item.base_price + item.extra_fee - discount then raise exception 'quote_changed'; end if;
  end if;
  catalog_pct := market_private.catalog_rate(item);

  if kind = 'agendado' then
    if coalesce(payload->>'scheduled_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,6})?)?(Z|[+-][0-9]{2}:[0-9]{2})$' then
      raise exception 'validation_failed';
    end if;
    begin
      start_at := (payload->>'scheduled_at')::timestamptz;
    exception when invalid_datetime_format or datetime_field_overflow or sqlstate '22009' then raise exception 'validation_failed';
    end;
    select slot_end_at into end_at
    from market_private.slot_options((start_at at time zone 'America/Guayaquil')::date,item.duration_minutes)
    where slot_at = start_at;
    if not found then raise exception 'slot_unavailable'; end if;

    -- Serialize the small prototype's reserve/reassign operations. The exclusion constraint
    -- additionally protects across concurrent writes and future integrations.
    perform pg_advisory_xact_lock(603051,1);
    select p.* into assigned from market_private.candidates(item,sector,latitude,longitude,start_at,end_at,false) matched
    join public.providers p on p.id=matched.provider_id
    where (chosen is null or p.id=chosen)
      and market_private.provider_fits(p.id,item.category_id,start_at,end_at,null)
    limit 1;
    if not found then raise exception 'slot_unavailable'; end if;
  elsif coalesce(jsonb_typeof(payload->'scheduled_at'),'null') <> 'null' then
    raise exception 'validation_failed';
  end if;

  insert into public.orders (
    ref,user_id,service,category_id,provider_id,details,address,lat,lng,scheduled_at,scheduled_end_at,
    is_emergency,contact_name,contact_phone,guest_name,guest_phone,base_amount,extra_amount,catalog_fee_pct,platform_fee_pct,
    request_mode,zone_id,flow_status,discount_amount,included_extra
  )
  values (
    'QT-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,16)),
    actor,item.id,item.category_id,assigned.id,mode_answers,street,latitude,longitude,start_at,end_at,
    item.mode = 'emergencia',customer_name,customer_phone,
    case when actor is null then customer_name end,case when actor is null then customer_phone end,
    item.base_price-discount,item.extra_fee,catalog_pct,coalesce(assigned.commission_pct,catalog_pct),
    kind,sector,case when assigned.id is not null then 'asignado' else 'solicitado' end,discount,item.extra_fee
  )
  returning * into created;
  insert into market_private.requests (request_hash,order_id,actor_id,phone_hash)
  values (request_key,created.id,actor,phone_key);
  if kind='emergencia' and payload ? 'request_mode' then
    perform market_private.dispatch(created.id);
    select * into created from public.orders where id=created.id;
  end if;
  result := market_private.order_result(created) || jsonb_build_object('flow_status',created.flow_status);
  if actor is null then result := result || jsonb_build_object('tracking_token',lower(payload->>'request_id')); end if;
  return result;
exception when exclusion_violation then raise exception 'slot_unavailable';
end $$;

create function market_private.public_directory(category text, sector text, provider_key uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(result)),'[]'::jsonb) from (
    select p.id,p.name,p.category_id,p.coverage,p.bio,p.rating,p.status,p.avatar,p.online,p.experience_years,
      p.secondary_category_ids,
      (select coalesce(jsonb_agg(jsonb_build_object('title',a.title,'detail',a.detail,'photo',a.data->>'photo')),'[]')
        from public.market_activity a where a.provider_id=p.id and a.kind='portafolio' and a.state='publicado') portfolio,
      (select coalesce(jsonb_agg(jsonb_build_object('rating',a.amount,'detail',a.detail)),'[]')
        from public.market_activity a where a.provider_id=p.id and a.kind='resena' and a.state='publicado'
        and a.data->>'direction'='provider') reviews
    from public.providers p join public.categories c on c.id=p.category_id and c.active
    where p.public_listing and p.status<>'inactivo' and (provider_key is null or p.id=provider_key)
      and (category is null or market_private.provider_eligible(p,category))
      and (sector is null or cardinality(p.coverage)=0 or sector=any(p.coverage))
    order by (p.status='verificado') desc,p.rating desc nulls last,p.name,p.id limit 100
  ) result
$$;
create function public.market_directory(p_category text default null,p_zone text default null,p_provider uuid default null)
returns jsonb language sql stable set search_path='' as $$ select market_private.public_directory(p_category,p_zone,p_provider) $$;

create function market_private.filtered_slots(target text, day date, sector text, chosen uuid)
returns table(slot_at timestamptz,available boolean) language plpgsql stable security definer set search_path='' as $$
declare item public.services;
begin
  item := market_private.fetch_service(target);
  if not ('agendado'=any(coalesce(item.request_modes,array[item.mode]))) then raise exception 'validation_failed'; end if;
  return query select s.slot_at, exists(select 1 from market_private.candidates(item,sector,null,null,s.slot_at,s.slot_end_at,false) c
    where chosen is null or c.provider_id=chosen)
  from market_private.slot_options(day,item.duration_minutes) s;
end $$;
create function public.market_available_slots(p_service_id text,p_date date,p_zone text default null,p_provider uuid default null)
returns table(slot_at timestamptz,available boolean) language sql stable set search_path='' as $$
  select * from market_private.filtered_slots(p_service_id,p_date,p_zone,p_provider)
$$;

create or replace function market_private.slots(target_id text, slot_day date)
returns table(slot_at timestamptz,available boolean) language sql stable security definer set search_path='' as $$
  select * from market_private.filtered_slots(target_id,slot_day,null,null)
$$;

create function market_private.coupon_preview(target text, code text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare item public.services; discount numeric := 0;
begin
  item := market_private.fetch_service(target);
  if nullif(btrim(code),'') is not null then
    select round(item.base_price*a.amount/100,2) into discount from public.market_activity a
    where a.kind='cupon' and a.state='activo' and upper(a.title)=upper(btrim(code)) and (a.expires_at is null or a.expires_at>now());
    if not found then raise exception 'coupon_invalid'; end if;
  end if;
  return market_private.breakdown(item.base_price-discount,item.extra_fee,market_private.catalog_rate(item))
    || jsonb_build_object('discount_amount',discount);
end $$;
create function public.market_price_preview(p_service_id text,p_coupon text default null)
returns jsonb language sql stable set search_path='' as $$ select market_private.coupon_preview(p_service_id,p_coupon) $$;

create function market_private.client_tracking(reference text, token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; answer jsonb;
begin
  answer := market_private.track_order(reference,token);
  if answer is null then return null; end if;
  select o.* into job from public.orders o join market_private.requests r on r.order_id=o.id
    where r.request_hash=sha256(token::text::bytea) and r.actor_id is null and o.ref=upper(reference);
  if job.flow_status='buscando_profesional' then
    perform market_private.dispatch(job.id);
    select * into job from public.orders where id=job.id;
  end if;
  return answer || jsonb_build_object('flow_status',job.flow_status,'timeline',
    (select coalesce(jsonb_agg(jsonb_build_object('state',title,'at',created_at) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='evento'));
end $$;
create or replace function public.market_track_order(p_ref text, p_token uuid)
returns jsonb language sql set search_path='' as $$ select market_private.client_tracking(p_ref,p_token) $$;

create function market_private.next_state(current_state text, next_state text) returns boolean
language sql immutable set search_path='' as $$
  select next_state=any(case current_state
    when 'solicitado' then array['buscando_profesional','propuestas_recibidas','asignado','rechazado','cancelado']
    when 'buscando_profesional' then array['asignado','aceptado','expirado','cancelado']
    when 'propuestas_recibidas' then array['asignado','aceptado','expirado','cancelado']
    when 'asignado' then array['aceptado','rechazado','cancelado']
    when 'aceptado' then array['en_camino','cancelado']
    when 'en_camino' then array['en_sitio','cancelado']
    when 'en_sitio' then array['en_progreso','cancelado']
    when 'en_progreso' then array['pendiente_aprobacion_extras','completado','en_disputa']
    when 'pendiente_aprobacion_extras' then array['en_progreso','en_disputa']
    when 'completado' then array['calificado','en_disputa']
    when 'calificado' then array['en_disputa']
    when 'en_disputa' then array['completado','cancelado']
    else array[]::text[] end)
$$;

create function market_private.apply_flow(job public.orders, next_state text) returns public.orders
language plpgsql set search_path='' as $$
begin
  if not coalesce(market_private.next_state(coalesce(job.flow_status,
    case job.status when 'nuevo' then 'solicitado' when 'confirmado' then 'asignado'
      when 'en_proceso' then 'en_progreso' else job.status end),next_state),false) then raise exception 'invalid_transition'; end if;
  update public.orders set flow_status=next_state,updated_at=clock_timestamp(),status=case
    when next_state in ('rechazado','expirado','cancelado') then 'cancelado'
    when next_state in ('asignado','aceptado') then 'confirmado'
    when next_state='en_camino' then 'en_camino'
    when next_state in ('en_sitio','en_progreso','pendiente_aprobacion_extras') then 'en_proceso'
    when next_state in ('completado','calificado') then 'completado' else status end
  where id=job.id returning * into job;
  return job;
end $$;

revoke execute on function public.market_directory(text,text,uuid),public.market_available_slots(text,date,text,uuid),
  public.market_price_preview(text,text) from public,anon,authenticated;
grant execute on function public.market_directory(text,text,uuid),public.market_available_slots(text,date,text,uuid),
  public.market_price_preview(text,text),market_private.public_directory(text,text,uuid),
  market_private.filtered_slots(text,date,text,uuid),market_private.coupon_preview(text,text),
  market_private.client_tracking(text,uuid) to anon,authenticated;

create or replace function market_private.market_action(op text, key uuid, payload jsonb, request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid(); role_name text := market_private.current_role();
  operator boolean := coalesce(role_name in ('staff','admin'),false);
  me public.providers; job public.orders; item public.services; entry public.market_activity; parent public.market_activity;
  policy market_private.settings; prior market_private.action_requests; action_result jsonb;
  mine boolean; assigned boolean; next_state text; entry_kind text; label text; note text;
  amount numeric; starts timestamptz; ends timestamptz; recipient uuid; provider_key uuid;
  fields jsonb; sector text;
begin
  if actor is null or role_name is null then raise exception 'login_required'; end if;
  if request is null or coalesce(jsonb_typeof(payload),'')<>'object' or octet_length(payload::text)>8192 then
    raise exception 'validation_failed';
  end if;
  perform pg_advisory_xact_lock(603051,1);
  select * into prior from market_private.action_requests where actor_id=actor and request_id=request;
  if found then
    if prior.action<>op then raise exception 'order_changed'; end if;
    return prior.result;
  end if;
  if (select count(*) from market_private.action_requests where actor_id=actor and created_at>now()-interval '1 minute')>=45 then
    raise exception 'rate_limited';
  end if;
  insert into market_private.action_requests values(actor,request,op,null,now());
  select * into me from public.providers p where p.profile_id=actor;
  select * into policy from market_private.settings;
  if key is not null then select * into job from public.orders where id=key for update; end if;
  if job.id is not null then select * into item from public.services where id=job.service; end if;
  mine := job.user_id is not distinct from actor;
  assigned := coalesce(me.id=job.provider_id and role_name='provider',false);
  label := btrim(coalesce(payload->>'title',''));
  note := btrim(coalesce(payload->>'detail',''));
  fields := case when jsonb_typeof(payload->'data')='object' then payload->'data' else '{}' end;
  if jsonb_typeof(payload->'amount')='number' then amount := round((payload->>'amount')::numeric,2); end if;

  if op='cotizar' then
    if role_name<>'provider' or me.id is null or job.id is null or job.user_id is null
      or job.request_mode not in ('cotizacion','visita_tecnica','proyecto') or job.provider_id is not null
      or job.flow_status not in ('solicitado','propuestas_recibidas') or amount is null
      or amount < item.base_price or amount > coalesce(item.price_ceiling,100000)
      or length(note) not between 3 and 2500 or not exists(select 1 from market_private.candidates(
        item,job.zone_id,job.lat,job.lng,null,null,false,job.id) c where c.provider_id=me.id) then raise exception 'validation_failed'; end if;
    update public.market_activity set state='expirado' where order_id=job.id and provider_id=me.id and kind='propuesta'
      and state='pendiente' and expires_at<=clock_timestamp();
    insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount,expires_at)
      values('propuesta',actor,job.user_id,job.id,me.id,'pendiente',me.name,note,amount,clock_timestamp()+interval '48 hours') returning * into entry;
    if job.flow_status='solicitado' then job := market_private.apply_flow(job,'propuestas_recibidas'); end if;

  elsif op in ('elegir_propuesta','aceptar_oferta','rechazar_oferta') then
    select * into entry from public.market_activity where id=(payload->>'entry_id')::uuid and order_id=job.id for update;
    if not found or entry.state<>'pendiente' or entry.expires_at<=clock_timestamp() or job.provider_id is not null then
      raise exception 'order_changed';
    end if;
    if not ((op='elegir_propuesta' and mine and entry.kind='propuesta') or
       (op in ('aceptar_oferta','rechazar_oferta') and role_name='provider' and entry.kind='oferta'
        and entry.recipient_id=actor and me.id=entry.provider_id)) then raise exception 'access_denied'; end if;
    if op='rechazar_oferta' then
      update public.market_activity set state='rechazado' where id=entry.id;
      perform market_private.dispatch(job.id);
    else
      if not exists(select 1 from market_private.candidates(item,job.zone_id,job.lat,job.lng,
          case when entry.kind='oferta' then now() end,
          case when entry.kind='oferta' then now()+make_interval(mins=>item.duration_minutes) end,
          entry.kind='oferta',job.id) c where c.provider_id=entry.provider_id) then raise exception 'provider_unavailable'; end if;
      update public.orders set provider_id=entry.provider_id,
        base_amount=case when entry.kind='propuesta' then greatest(0,entry.amount-discount_amount) else base_amount end,
        platform_fee_pct=catalog_fee_pct where id=job.id returning * into job;
      job := market_private.apply_flow(job,'aceptado');
      update public.market_activity set state=case when id=entry.id then 'aceptado' else 'cerrado' end
        where order_id=job.id and kind=entry.kind and state='pendiente';
      if job.request_mode='proyecto' then
        insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,title,state)
          values('proyecto',job.user_id,entry.owner_id,job.id,job.provider_id,item.name,'en_progreso');
      end if;
    end if;

  elsif op='actualizar_difusion' then
    if job.id is null or not (mine or assigned or operator or (role_name='provider' and exists(
        select 1 from public.market_activity where order_id=job.id and kind='oferta' and recipient_id=actor))) then
      raise exception 'access_denied';
    end if;
    perform market_private.dispatch(job.id);

  elsif op='estado' then
    next_state := payload->>'state';
    if job.id is null or not (assigned or operator) then raise exception 'access_denied'; end if;
    if next_state not in ('aceptado','en_camino','en_sitio','en_progreso','completado','rechazado')
      or job.provider_id is null then raise exception 'invalid_transition'; end if;
    job := market_private.apply_flow(job,next_state);

  elsif op in ('cancelar','reprogramar') then
    if job.id is null or not (mine or operator) then raise exception 'access_denied'; end if;
    if job.payment_status<>'pendiente' or length(note) not between 3 and 500
      or job.status not in ('nuevo','confirmado','en_camino') then raise exception 'invalid_transition'; end if;
    if not operator and job.scheduled_at is not null and job.scheduled_at < now()+make_interval(hours=>policy.cancellation_hours) then
      raise exception 'cancellation_window';
    end if;
    if op='cancelar' then
      job := market_private.apply_flow(job,'cancelado');
      update public.market_activity set state='cerrado' where order_id=job.id and kind in ('oferta','propuesta') and state='pendiente';
    else
      if job.is_emergency or job.provider_id is null then raise exception 'invalid_transition'; end if;
      starts := (payload->>'start')::timestamptz;
      select s.slot_end_at into ends from market_private.slot_options((starts at time zone 'America/Guayaquil')::date,item.duration_minutes) s where s.slot_at=starts;
      if ends is null or not exists(select 1 from market_private.candidates(item,job.zone_id,job.lat,job.lng,
          starts,ends,false,job.id) c where c.provider_id=job.provider_id) then raise exception 'slot_unavailable'; end if;
      update public.orders set scheduled_at=starts,scheduled_end_at=ends,updated_at=clock_timestamp() where id=job.id returning * into job;
    end if;
    entry_kind := 'evento'; label := case when op='cancelar' then 'Motivo de cancelación' else 'Cita reprogramada' end;

  elsif op='extra' then
    if not assigned or job.user_id is null or job.flow_status<>'en_progreso' or job.payment_status<>'pendiente'
      or amount is null or amount<=0 or job.extra_amount+amount>100000 then raise exception 'invalid_transition'; end if;
    insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount)
      values('extra',actor,job.user_id,job.id,me.id,'pendiente',label,note,amount) returning * into entry;
    job := market_private.apply_flow(job,'pendiente_aprobacion_extras');

  elsif op='resolver_extra' then
    if not mine or job.flow_status<>'pendiente_aprobacion_extras' or job.payment_status<>'pendiente' then raise exception 'access_denied'; end if;
    select * into entry from public.market_activity where id=(payload->>'entry_id')::uuid and order_id=job.id and kind='extra' and state='pendiente' for update;
    if not found or coalesce(payload->>'state','') not in ('aceptado','rechazado') then raise exception 'order_changed'; end if;
    if payload->>'state'='aceptado' then
      update public.orders set extra_amount=extra_amount+entry.amount, updated_at=clock_timestamp() where id=job.id returning * into job;
    end if;
    update public.market_activity set state=payload->>'state' where id=entry.id;
    job := market_private.apply_flow(job,'en_progreso');

  elsif op in ('mensaje','foto','resena','ticket','incidencia','hito') then
    if job.id is null or not (mine or assigned or operator) then raise exception 'access_denied'; end if;
    provider_key := job.provider_id;
    if mine then select profile_id into recipient from public.providers where id=job.provider_id;
    else recipient := job.user_id; end if;
    entry_kind := op;
    case op
      when 'mensaje' then label := 'Mensaje'; if length(note) not between 1 and 1500 then raise exception 'validation_failed'; end if;
      when 'foto' then label := 'Foto del pedido'; if not coalesce(fields->>'path' like actor::text||'/'||job.id::text||'/%',false) then raise exception 'validation_failed'; end if;
      when 'resena' then
        if not (mine or assigned) or job.provider_id is null or job.user_id is null or job.status<>'completado'
          or amount is null or amount not between 1 and 5 or amount<>trunc(amount) then raise exception 'validation_failed'; end if;
        label := 'Reseña'; fields := jsonb_build_object('direction',case when mine then 'provider' else 'client' end);
        if mine and job.flow_status='completado' then job := market_private.apply_flow(job,'calificado'); end if;
      when 'incidencia' then
        if not mine or job.flow_status not in ('en_progreso','pendiente_aprobacion_extras','completado','calificado') then raise exception 'invalid_transition'; end if;
        job := market_private.apply_flow(job,'en_disputa');
      when 'hito' then
        if not (assigned or operator) or job.request_mode<>'proyecto' or amount is null or amount not between 0 and 100 then raise exception 'validation_failed'; end if;
      else null;
    end case;

  elsif op in ('direccion','vehiculo','propiedad','favorito','recurrente','alta','documento','portafolio','bloqueo','equipo','miembro','cupon') then
    entry_kind := op;
    if key is not null then raise exception 'validation_failed'; end if;
    if op='cupon' then
      if role_name<>'admin' or amount is null or amount not between 1 and 70 or label !~ '^[A-Z0-9-]{3,24}$' then raise exception 'access_denied'; end if;
    elsif op in ('portafolio','bloqueo','equipo','miembro') then
      if role_name<>'provider' or me.id is null then raise exception 'access_denied'; end if;
      provider_key := me.id;
      if op='bloqueo' then
        starts := (fields->>'start')::timestamptz; ends := (fields->>'end')::timestamptz;
        if starts is null or ends is null or starts>=ends or ends<=now() or exists(select 1 from public.orders o
          where o.provider_id=me.id and o.status not in ('cancelado','completado') and o.scheduled_at<ends and o.scheduled_end_at>starts)
        then raise exception 'slot_unavailable'; end if;
      elsif op='miembro' then
        select * into parent from public.market_activity where id=(fields->>'team_id')::uuid and kind='equipo' and owner_id=actor;
        if not found then raise exception 'access_denied'; end if;
      end if;
    elsif op='documento' then
      if not exists(select 1 from public.market_activity where kind='alta' and owner_id=actor)
        or not coalesce(fields->>'path' like actor::text||'/documento/%',false) then raise exception 'validation_failed'; end if;
    elsif op='alta' then
      if role_name<>'client' or not exists(select 1 from public.categories where id=fields->>'category_id' and active)
        or not exists(select 1 from public.service_zones where id=fields->>'zone_id' and active) then raise exception 'validation_failed'; end if;
      if exists(select 1 from public.market_activity where kind='alta' and owner_id=actor and state in ('pendiente','aprobado')) then raise exception 'order_changed'; end if;
    elsif op='favorito' then
      provider_key := (fields->>'provider_id')::uuid;
      if not exists(select 1 from public.providers where id=provider_key and public_listing and status<>'inactivo') then raise exception 'validation_failed'; end if;
      delete from public.market_activity where kind='favorito' and owner_id=actor and provider_id=provider_key;
      if found then entry_kind:=null; end if;
    elsif op='recurrente' then
      if fields->>'frequency' not in ('semanal','mensual') or not exists(select 1 from public.services where id=fields->>'service_id' and active) then
        raise exception 'validation_failed';
      end if;
    end if;

  elsif op in ('quitar','leer','resolver','moderar','verificar','asignar_equipo') then
    select * into entry from public.market_activity where id=(payload->>'entry_id')::uuid for update;
    if not found then raise exception 'order_changed'; end if;
    if op='quitar' and entry.owner_id=actor and entry.kind in ('direccion','vehiculo','propiedad','favorito','recurrente','bloqueo','portafolio','miembro') then
      delete from public.market_activity where id=entry.id;
    elsif op='leer' and entry.kind='notificacion' and entry.recipient_id=actor then
      update public.market_activity set state='leido' where id=entry.id;
    elsif op='resolver' and operator and entry.kind in ('ticket','incidencia') and length(note) between 3 and 1500 then
      update public.market_activity set state='resuelto',data=data||jsonb_build_object('resolution',note) where id=entry.id;
      if entry.kind='incidencia' then
        select * into job from public.orders where id=entry.order_id;
        if job.flow_status='en_disputa' then job:=market_private.apply_flow(job,'completado'); end if;
      end if;
    elsif op='moderar' and operator and entry.kind='resena' and payload->>'state' in ('publicado','oculto') then
      update public.market_activity set state=payload->>'state' where id=entry.id;
      update public.providers p set rating=(select round(sum(r.amount * case when r.created_at>now()-interval '90 days' then 2 else 1 end)
        / nullif(sum(case when r.created_at>now()-interval '90 days' then 2 else 1 end),0),2)
        from public.market_activity r where r.kind='resena' and r.state='publicado' and r.data->>'direction'='provider' and r.provider_id=p.id)
      where p.id=entry.provider_id and entry.data->>'direction'='provider';
    elsif op='verificar' and role_name='admin' and entry.kind in ('alta','documento') and entry.state='pendiente'
      and payload->>'state' in ('aprobado','rechazado') then
      if entry.kind='alta' and payload->>'state'='aprobado' then
        if not exists(select 1 from public.market_activity where kind='documento' and owner_id=entry.owner_id and state='aprobado') then
          raise exception 'validation_failed';
        end if;
        update public.profiles set role='provider' where id=entry.owner_id and role='client';
        if not found then raise exception 'order_changed'; end if;
        insert into public.providers(profile_id,name,category_id,zone,base_rate,status,coverage,bio,public_listing)
          select entry.owner_id,entry.title,entry.data->>'category_id',z.name,0,'verificado',array[z.id],entry.detail,true
          from public.service_zones z where z.id=entry.data->>'zone_id' and z.active;
        if not found then raise exception 'validation_failed'; end if;
      end if;
      update public.market_activity set state=payload->>'state' where id=entry.id;
    elsif op='asignar_equipo' and assigned and entry.kind='miembro' and entry.owner_id=actor then
      entry_kind:='evento'; label:='Asignación interna'; note:=entry.title;
    else raise exception 'access_denied'; end if;

  elsif op='perfil' then
    if me.id is null or role_name<>'provider' or length(note)>1200 then raise exception 'access_denied'; end if;
    update public.providers set bio=note, experience_years=coalesce((fields->>'years')::integer,experience_years),
      online=coalesce((fields->>'online')::boolean,online), public_listing=coalesce((fields->>'listing')::boolean,public_listing),
      weekly_days=coalesce((select array_agg(v::smallint) from jsonb_array_elements_text(fields->'days') v),weekly_days),
      opens_at=coalesce((fields->>'opens')::time,opens_at),closes_at=coalesce((fields->>'closes')::time,closes_at),
      coverage=coalesce((select array_agg(z.id) from public.service_zones z where z.active and fields->'coverage' ? z.id),coverage)
    where id=me.id;

  elsif op='politicas' then
    if role_name<>'admin' then raise exception 'access_denied'; end if;
    update market_private.settings set commission_pct=(fields->>'commission')::numeric,
      cancellation_hours=(fields->>'cancellation')::integer, search_radius_km=(fields->>'radius')::numeric,
      offer_seconds=(fields->>'seconds')::integer, offer_batch=(fields->>'batch')::integer, match_order=fields->>'sorting';
  else raise exception 'validation_failed'; end if;

  if entry_kind is not null then
    insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount,data,expires_at)
    values(entry_kind,actor,recipient,job.id,provider_key,
      case when entry_kind in ('alta','documento','resena') then 'pendiente' when entry_kind='portafolio' then 'publicado'
        when entry_kind in ('ticket','incidencia') then 'abierto' else 'activo' end,label,note,amount,fields,ends) returning * into entry;
    if recipient is not null and entry_kind in ('mensaje','ticket','incidencia','hito') then
      insert into public.market_activity(kind,recipient_id,order_id,title,detail)
        values('notificacion',recipient,job.id,label,job.ref);
    end if;
  end if;
  action_result := jsonb_build_object('id',entry.id,'order_id',job.id,'state',job.flow_status);
  update market_private.action_requests set result=action_result where actor_id=actor and request_id=request;
  return action_result;
exception when exclusion_violation then raise exception 'slot_unavailable';
  when unique_violation then raise exception 'order_changed';
  when invalid_text_representation or invalid_datetime_format or datetime_field_overflow or check_violation or not_null_violation
    or foreign_key_violation or numeric_value_out_of_range then raise exception 'validation_failed';
end $$;

create function public.market_action(p_action text,p_key uuid,p_payload jsonb,p_request_id uuid)
returns jsonb language sql set search_path='' as $$ select market_private.market_action(p_action,p_key,p_payload,p_request_id) $$;

create function market_private.opportunities() returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(q)),'[]') from (
    select o.id,o.ref,o.request_mode,o.created_at,o.flow_status,s.name as service_name,z.name as zone_name,
      s.base_price,s.price_ceiling
    from public.orders o join public.services s on s.id=o.service left join public.service_zones z on z.id=o.zone_id
    join public.providers p on p.profile_id=auth.uid()
    where market_private.current_role()='provider' and o.request_mode in ('cotizacion','visita_tecnica','proyecto')
      and o.flow_status in ('solicitado','propuestas_recibidas') and o.provider_id is null
      and exists(select 1 from market_private.candidates(s,o.zone_id,o.lat,o.lng,null,null,false,o.id) x where x.provider_id=p.id)
    order by o.created_at desc limit 80
  ) q
$$;
create function public.market_opportunities() returns jsonb language sql stable set search_path='' as $$ select market_private.opportunities() $$;

revoke execute on function public.market_action(text,uuid,jsonb,uuid),public.market_opportunities() from public,anon,authenticated;
grant execute on function public.market_action(text,uuid,jsonb,uuid),public.market_opportunities(),
  market_private.market_action(text,uuid,jsonb,uuid),market_private.opportunities() to authenticated;

do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime' and not puballtables)
    and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='market_activity') then
    alter publication supabase_realtime add table public.market_activity;
  end if;
end $$;

notify pgrst, 'reload schema';
commit;
