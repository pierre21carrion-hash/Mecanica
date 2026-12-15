-- Generated from the ordered files in supabase/migrations. Apply those or this bundle once on a fresh Supabase project.

-- Baseline from Auto Asistencia. IF NOT EXISTS allows onboarding known legacy installs.
begin;
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  full_name text,
  phone text,
  role text not null default 'client',
  created_at timestamptz default now()
);

create table if not exists public.services (
  id text primary key,
  branch text not null,
  name text not null,
  price numeric not null default 0,
  active boolean not null default true
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  ref text not null,
  user_id uuid references public.profiles(id),
  branch text not null,
  service text references public.services(id),
  details jsonb not null default '{}',
  address text not null,
  lat numeric,
  lng numeric,
  scheduled_at timestamptz,
  price numeric,
  status text not null default 'nuevo'
    check (status in ('nuevo', 'confirmado', 'en_camino', 'en_proceso', 'completado', 'cancelado')),
  created_at timestamptz default now()
);

alter table public.profiles enable row level security;
alter table public.services enable row level security;
alter table public.orders enable row level security;
revoke all on public.profiles, public.services, public.orders from public, anon, authenticated;
commit;
-- Onboard the original or audited Auto Asistencia schema. Execute after the baseline on empty databases.
begin;

create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;
set local search_path = public, extensions, pg_catalog;

create schema market_private;
revoke all on schema market_private from public, anon, authenticated;
grant usage on schema market_private to anon, authenticated;
alter default privileges in schema market_private revoke execute on functions from public;

-- Legacy clients wrote directly to orders. This migration switches writes to the new RPCs.
drop trigger if exists orders_guard_update on public.orders;
drop function if exists public.guard_order_update();
drop trigger if exists on_auth_user_created on auth.users;
drop function if exists public.handle_new_user();
drop policy if exists p_sel on public.profiles;
drop policy if exists p_upd on public.profiles;
drop policy if exists s_sel on public.services;
drop policy if exists s_all on public.services;
drop policy if exists o_sel on public.orders;
drop policy if exists o_ins on public.orders;
drop policy if exists o_upd on public.orders;
drop policy if exists o_cancel on public.orders;
drop function if exists public.my_role();
drop function if exists public.taken_slots(timestamptz, timestamptz);
drop index if exists public.one_per_slot;

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('client', 'provider', 'staff', 'admin'));

create table market_private.settings (
  singleton boolean primary key default true check (singleton),
  commission_pct numeric(5,2) not null check (commission_pct between 0 and 100)
);
insert into market_private.settings (commission_pct) values (18);

create function market_private.valid_questions(spec jsonb)
returns boolean language plpgsql immutable set search_path = '' as $$
declare
  question jsonb;
  answer jsonb;
  keys text[] := '{}';
begin
  if jsonb_typeof(spec) <> 'array' or pg_column_size(spec) > 12000 then return false; end if;
  if jsonb_array_length(spec) > 12 then return false; end if;
  for question in select value from jsonb_array_elements(spec) loop
    if jsonb_typeof(question) <> 'object'
       or coalesce(question->>'key','') !~ '^[a-z][a-z0-9_]{0,31}$'
       or question->>'key' = 'notes' or question->>'key' = any(keys)
       or coalesce(jsonb_typeof(question->'label'),'') <> 'string'
       or char_length(btrim(question->>'label')) not between 1 and 120
       or coalesce(question->>'type','') not in ('select','text','number')
       or (question ? 'required' and jsonb_typeof(question->'required') <> 'boolean')
       or (question ? 'mode' and coalesce(question->>'mode','') not in ('agendado','emergencia'))
       or exists (select 1 from jsonb_object_keys(question) as k
                  where k not in ('key','label','type','required','mode','options','min','max')) then
      return false;
    end if;
    keys := array_append(keys, question->>'key');
    if question->>'type' = 'select' then
      if coalesce(jsonb_typeof(question->'options'),'') <> 'array' then return false; end if;
      if jsonb_array_length(question->'options') not between 1 and 16 then return false; end if;
      for answer in select value from jsonb_array_elements(question->'options') loop
        if jsonb_typeof(answer) <> 'string' or char_length(btrim(answer #>> '{}')) not between 1 and 120 then
          return false;
        end if;
      end loop;
    elsif question ? 'options' then
      return false;
    end if;
    if question->>'type' = 'number' then
      if (question ? 'min' and jsonb_typeof(question->'min') <> 'number')
         or (question ? 'max' and jsonb_typeof(question->'max') <> 'number') then return false; end if;
      if coalesce((question->>'min')::numeric, -1000000) > coalesce((question->>'max')::numeric, 1000000)
         or coalesce((question->>'min')::numeric, -1000000) < -1000000
         or coalesce((question->>'max')::numeric, 1000000) > 1000000 then return false; end if;
    elsif question ? 'min' or question ? 'max' then
      return false;
    end if;
  end loop;
  return true;
end $$;

create table public.categories (
  id text primary key check (id ~ '^[a-z][a-z0-9_-]{1,63}$'),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  description text not null default '' check (char_length(description) <= 500),
  active boolean not null default true,
  commission_pct numeric(5,2) check (commission_pct between 0 and 100),
  questions jsonb not null default '[]' check (market_private.valid_questions(questions))
);

insert into public.categories (id, name, description, questions) values
('mecanica','Mecánica a domicilio','Diagnóstico y reparación de vehículos en Quito.',
 '[{"key":"vehiculo","label":"Tipo de vehículo","type":"select","options":["Auto liviano","SUV o camioneta","Motocicleta","Vehículo de trabajo"],"required":true},{"key":"falla","label":"¿Qué falla notas?","type":"text","required":true,"mode":"emergencia"}]'),
('detailing','Detailing a domicilio','Limpieza y cuidado de vehículos a domicilio.',
 '[{"key":"vehiculo","label":"Tipo de vehículo","type":"select","options":["Auto liviano","SUV o camioneta","Motocicleta"],"required":true},{"key":"estado","label":"Estado de la superficie","type":"select","options":["Leve","Moderado","Intenso"]}]'),
('plomeria','Plomería','Reparación de fugas, instalaciones y destapes.',
 '[{"key":"instalacion","label":"¿Dónde está el problema?","type":"select","options":["Baño","Cocina","Patio o lavandería","Otra área"],"required":true},{"key":"llave","label":"¿Pudiste cerrar el paso de agua?","type":"select","options":["Sí","No","No sé"],"required":true,"mode":"emergencia"}]'),
('electricidad','Electricidad','Diagnóstico e instalaciones eléctricas en hogares y negocios.',
 '[{"key":"alcance","label":"Área afectada","type":"select","options":["Un punto o equipo","Una habitación","Toda la propiedad"],"required":true},{"key":"falla","label":"¿Qué ocurrió?","type":"text","required":true,"mode":"emergencia"}]'),
('contratistas','Red de Contratistas','Visitas técnicas, remodelaciones y obras menores.',
 '[{"key":"tipo_obra","label":"Tipo de trabajo","type":"select","options":["Pintura","Acabados","Adecuación de espacio","Otra obra menor"],"required":true},{"key":"superficie","label":"Superficie aproximada en m²","type":"number","min":1,"max":2500}]');

alter table public.services
  alter column branch drop not null,
  alter column price drop not null,
  alter column price drop default,
  add column category_id text references public.categories(id),
  add column description text not null default '' check (char_length(description) <= 500),
  add column mode text not null default 'agendado' check (mode in ('emergencia','agendado')),
  add column unit text not null default 'fijo' check (unit in ('fijo','por_hora','emergencia_base')),
  add column base_price numeric(10,2) not null default 0 check (base_price between 0 and 100000),
  add column extra_fee numeric(10,2) not null default 0 check (extra_fee between 0 and 100000),
  add column duration_minutes integer not null default 90 check (duration_minutes between 15 and 480),
  add column commission_pct numeric(5,2) check (commission_pct between 0 and 100),
  add constraint services_mode_unit_check check (unit <> 'emergencia_base' or mode = 'emergencia');

-- Preserve old IDs and a copy of the original price. Malformed historical prices require manual review.
update public.services set
  category_id = case branch when 'det' then 'detailing' else 'mecanica' end,
  base_price = case when price between 0 and 100000 then price else 0 end,
  active = active and coalesce(price between 0 and 100000, false);
alter table public.services alter column category_id set not null;
alter table public.services add constraint services_category_identity unique (id, category_id);
alter table public.services add constraint services_current_identity check (
  branch is not null or (id ~ '^[a-z][a-z0-9_-]{1,63}$' and char_length(btrim(name)) between 2 and 120)
);
create index services_category_idx on public.services (category_id, mode, active);

insert into public.services
  (id, category_id, name, description, mode, unit, base_price, extra_fee, duration_minutes)
values
  ('mec_diag','mecanica','Diagnóstico computarizado','Lectura de códigos y revisión de la falla.','agendado','fijo',20,0,60),
  ('mec_aceite','mecanica','Cambio de aceite y filtro','Servicio de mantenimiento preventivo.','agendado','fijo',35,0,60),
  ('mec_frenos','mecanica','Revisión de frenos','Inspección del sistema y diagnóstico.','agendado','fijo',60,0,90),
  ('mec_bateria','mecanica','Batería y sistema de carga','Prueba de batería y alternador.','agendado','fijo',40,0,60),
  ('mec_general','mecanica','Revisión general','Inspección de los sistemas principales del vehículo.','agendado','fijo',30,0,90),
  ('mec_otro','mecanica','Consulta mecánica','Cotización para trabajos a medida.','agendado','fijo',0,0,60),
  ('mec_emergencia','mecanica','Vehículo no arranca','Asistencia y diagnóstico inicial en el sitio.','emergencia','emergencia_base',25,5,60),
  ('det_basico','detailing','Lavado básico exterior','Lavado de carrocería, vidrios y aros.','agendado','fijo',25,0,60),
  ('det_completo','detailing','Lavado completo y aspirado','Limpieza exterior y aspirado interior.','agendado','fijo',45,0,90),
  ('det_interior','detailing','Limpieza interior profunda','Limpieza de tapicería y superficies interiores.','agendado','fijo',35,0,120),
  ('det_pulido','detailing','Pulido y abrillantado','Corrección ligera y acabado de la pintura.','agendado','fijo',80,0,180),
  ('det_ceramico','detailing','Recubrimiento cerámico','Protección de la pintura con preparación previa.','agendado','fijo',150,0,180),
  ('det_emergencia','detailing','Limpieza urgente por derrame','Atención de derrames recientes en el interior.','emergencia','emergencia_base',35,8,90),
  ('plo_instalacion','plomeria','Instalación de grifería','Instalación o cambio de grifo, materiales aparte.','agendado','fijo',30,0,60),
  ('plo_destape','plomeria','Destape de desagüe','Primera hora de mano de obra.','agendado','por_hora',35,0,90),
  ('plo_emergencia','plomeria','Fuga activa de agua','Desplazamiento y diagnóstico inmediato.','emergencia','emergencia_base',30,8,60),
  ('ele_punto','electricidad','Revisión de un punto eléctrico','Diagnóstico de tomacorriente o interruptor.','agendado','fijo',28,0,60),
  ('ele_luminaria','electricidad','Instalación de luminaria','Instalación de equipo compatible existente.','agendado','fijo',32,0,60),
  ('ele_emergencia','electricidad','Pérdida parcial de energía','Visita de diagnóstico por interrupción dentro del inmueble.','emergencia','emergencia_base',35,10,60),
  ('con_visita','contratistas','Visita técnica de remodelación','Levantamiento y diagnóstico del alcance de obra.','agendado','fijo',40,0,90),
  ('con_mantenimiento','contratistas','Mantenimiento menor','Primera hora de mano de obra para reparaciones pequeñas.','agendado','por_hora',38,0,90),
  ('con_emergencia','contratistas','Cierre provisional de abertura','Revisión de puerta o ventana dañada y opciones de cierre provisional.','emergencia','emergencia_base',45,10,90)
on conflict (id) do nothing;

create table public.providers (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid unique references public.profiles(id) on delete set null,
  name text not null check (char_length(btrim(name)) between 2 and 120),
  category_id text not null references public.categories(id),
  secondary_category_ids text[] not null default '{}' check (cardinality(secondary_category_ids) <= 12),
  city text not null default 'Quito' check (char_length(btrim(city)) between 2 and 100),
  zone text not null check (char_length(btrim(zone)) between 2 and 120),
  base_rate numeric(10,2) not null check (base_rate between 0 and 100000),
  rating numeric(3,2) check (rating between 0 and 5),
  status text not null default 'activo' check (status in ('activo','inactivo','verificado')),
  phone text check (char_length(phone) <= 24),
  whatsapp text check (char_length(whatsapp) <= 24),
  commission_pct numeric(5,2) check (commission_pct between 0 and 100)
);
create index providers_category_idx on public.providers (category_id);
create index providers_secondaries_idx on public.providers using gin (secondary_category_ids);

-- Teams for prototype availability. Production must replace these rows with actual providers.
insert into public.providers (name,category_id,zone,base_rate,status) values
  ('Equipo demo · Taller Norte','mecanica','Norte de Quito',20,'activo'),
  ('Equipo demo · Taller Sur','mecanica','Sur de Quito',22,'activo'),
  ('Equipo demo · Detailing Quito','detailing','Centro-norte de Quito',25,'activo'),
  ('Equipo demo · Plomería La Floresta','plomeria','Centro-norte de Quito',25,'activo'),
  ('Equipo demo · Instalaciones El Valle','electricidad','Valle de Los Chillos',28,'activo'),
  ('Equipo demo · Obras Quito','contratistas','Distrito Metropolitano de Quito',35,'activo');

create function market_private.normalize_phone(value text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  digits text := regexp_replace(coalesce(value,''), '[^0-9]', '', 'g');
begin
  if coalesce(value,'') !~ '^[+0-9() .-]{7,24}$' then return null; end if;
  if digits ~ '^0[2-7][0-9]{7}$' or digits ~ '^09[0-9]{8}$' then digits := '593' || substr(digits,2);
  elsif digits ~ '^9[0-9]{8}$' then digits := '593' || digits;
  elsif digits ~ '^00' then digits := substr(digits,3);
  end if;
  if digits !~ '^[1-9][0-9]{6,14}$' then return null; end if;
  return digits;
end $$;

create function market_private.breakdown(base numeric, extra numeric, pct numeric)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'base_amount', round(base,2), 'extra_amount', round(extra,2),
    'subtotal_amount', round(base,2) + round(extra,2),
    'platform_fee_pct', round(pct,2),
    'platform_fee_amount', round((round(base,2) + round(extra,2)) * round(pct,2) / 100,2),
    'provider_payout_amount', round(base,2) + round(extra,2)
      - round((round(base,2) + round(extra,2)) * round(pct,2) / 100,2),
    'total_amount', round(base,2) + round(extra,2)
  )
$$;

alter table public.orders
  drop constraint if exists orders_requester_check,
  drop constraint if exists orders_address_check,
  drop constraint if exists orders_price_check,
  drop constraint if exists orders_service_fkey,
  alter column user_id drop not null,
  alter column branch drop not null,
  add column if not exists guest_name text,
  add column if not exists guest_phone text;
alter table public.orders
  add column category_id text references public.categories(id),
  add column provider_id uuid references public.providers(id),
  add column contact_name text,
  add column contact_phone text,
  add column is_emergency boolean,
  add column scheduled_end_at timestamptz,
  add column payment_status text not null default 'pendiente' check (
    payment_status in ('pendiente','autorizado','pagado_al_profesional','reembolsado')
  ),
  add column base_amount numeric(10,2) check (base_amount between 0 and 100000),
  add column extra_amount numeric(10,2) check (extra_amount between 0 and 100000),
  add column catalog_fee_pct numeric(5,2) check (catalog_fee_pct between 0 and 100),
  add column platform_fee_pct numeric(5,2) check (platform_fee_pct between 0 and 100),
  add column subtotal_amount numeric(10,2) generated always as (base_amount + extra_amount) stored,
  add column total_amount numeric(10,2) generated always as (base_amount + extra_amount) stored,
  add column platform_fee_amount numeric(10,2) generated always as (
    round((base_amount + extra_amount) * platform_fee_pct / 100, 2)
  ) stored,
  add column provider_payout_amount numeric(10,2) generated always as (
    base_amount + extra_amount - round((base_amount + extra_amount) * platform_fee_pct / 100, 2)
  ) stored,
  add column updated_at timestamptz not null default now();

update public.orders as target set
  category_id = coalesce((select s.category_id from public.services s where s.id = target.service),
                         case target.branch when 'det' then 'detailing' else 'mecanica' end),
  is_emergency = (target.branch = 'emer'),
  contact_name = coalesce(target.guest_name, (select p.full_name from public.profiles p where p.id = target.user_id)),
  contact_phone = coalesce(target.guest_phone, (select p.phone from public.profiles p where p.id = target.user_id)),
  base_amount = case when target.price between 0 and 100000 then target.price end,
  extra_amount = case when target.price between 0 and 100000 then 0 end,
  updated_at = coalesce(target.created_at, now());

alter table public.orders
  alter column category_id set not null,
  alter column is_emergency set not null,
  add constraint orders_current_fields_check check (
    branch is not null or (
      service is not null and base_amount is not null and extra_amount is not null
      and platform_fee_pct is not null and catalog_fee_pct is not null
      and char_length(btrim(address)) between 3 and 500
      and contact_name is not null and char_length(btrim(contact_name)) between 2 and 100
      and contact_phone is not null and contact_phone ~ '^[1-9][0-9]{6,14}$'
      and ((lat is null and lng is null)
           or (lat is not null and lng is not null and lat between -90 and 90 and lng between -180 and 180))
      and ((is_emergency and scheduled_at is null and scheduled_end_at is null)
           or (not is_emergency and user_id is not null and provider_id is not null and scheduled_at is not null
               and scheduled_end_at is not null and scheduled_end_at > scheduled_at))
      and ((user_id is not null and guest_name is null and guest_phone is null)
           or (user_id is null and is_emergency and guest_name is not null and guest_phone is not null
               and guest_name = contact_name and guest_phone = contact_phone))
    )
  ),
  add constraint orders_service_fkey foreign key (service,category_id)
    references public.services (id,category_id),
  add constraint orders_provider_slot_overlap exclude using gist (
    provider_id with =, tstzrange(scheduled_at,scheduled_end_at,'[)') with &&
  ) where (provider_id is not null and scheduled_at is not null and scheduled_end_at is not null and status <> 'cancelado');

create unique index orders_current_ref_unique on public.orders (ref) where branch is null;
create index if not exists orders_user_created_idx on public.orders (user_id,created_at desc);
create index orders_provider_created_idx on public.orders (provider_id,created_at desc);
create index orders_category_created_idx on public.orders (category_id,created_at desc);
create index orders_service_idx on public.orders (service,category_id);
create index orders_legacy_slots_idx on public.orders (category_id,scheduled_at)
  where branch is not null and provider_id is null and scheduled_at is not null and status <> 'cancelado';

create table market_private.requests (
  request_hash bytea primary key,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete cascade,
  phone_hash bytea not null,
  created_at timestamptz not null default now()
);
create index requests_rate_phone_idx on market_private.requests (phone_hash,created_at) where actor_id is null;
create index requests_rate_actor_idx on market_private.requests (actor_id,created_at) where actor_id is not null;

create table market_private.order_events (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id),
  actor_id uuid not null,
  changes jsonb not null,
  created_at timestamptz not null default now()
);
create index order_events_order_idx on market_private.order_events (order_id,created_at);

create function market_private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id,full_name,phone)
  values (new.id, left(new.raw_user_meta_data->>'full_name',100), left(new.raw_user_meta_data->>'phone',24))
  on conflict (id) do nothing;
  return new;
end $$;
insert into public.profiles (id,full_name,phone)
select id, left(raw_user_meta_data->>'full_name',100), left(raw_user_meta_data->>'phone',24) from auth.users
on conflict (id) do nothing;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function market_private.handle_new_user();

create function market_private.current_role()
returns text language sql stable security definer set search_path = '' as $$
  select role from public.profiles where id = (select auth.uid())
$$;

create function market_private.validate_answers(details jsonb, questions jsonb, mode text)
returns void language plpgsql immutable set search_path = '' as $$
declare
  question jsonb;
  entry jsonb;
  recognized text[] := array['notes'];
  key text;
  value_type text;
  answer_text text;
  answer_number numeric;
begin
  if coalesce(jsonb_typeof(details),'') <> 'object' or octet_length(details::text) > 8192 then
    raise exception 'validation_failed';
  end if;
  if details ? 'notes' and (jsonb_typeof(details->'notes') <> 'string'
                             or char_length(details->>'notes') > 1000) then
    raise exception 'validation_failed';
  end if;
  for question in
    select value from jsonb_array_elements(questions) where not (value ? 'mode') or value->>'mode' = mode
  loop
    key := question->>'key';
    recognized := array_append(recognized,key);
    entry := details->key;
    if entry is null then
      if coalesce((question->>'required')::boolean,false) then raise exception 'validation_failed'; end if;
      continue;
    end if;
    value_type := question->>'type';
    if value_type = 'number' then
      if jsonb_typeof(entry) <> 'number' then raise exception 'validation_failed'; end if;
      answer_number := (entry #>> '{}')::numeric;
      if answer_number not between coalesce((question->>'min')::numeric,-1000000)
                               and coalesce((question->>'max')::numeric,1000000) then
        raise exception 'validation_failed';
      end if;
    else
      if jsonb_typeof(entry) <> 'string' then raise exception 'validation_failed'; end if;
      answer_text := btrim(entry #>> '{}');
      if char_length(answer_text) not between 1 and 500 then raise exception 'validation_failed'; end if;
      if value_type = 'select' and not (question->'options' ? (entry #>> '{}')) then
        raise exception 'validation_failed';
      end if;
    end if;
  end loop;
  if exists (select 1 from jsonb_object_keys(details) as k where k <> all(recognized)) then
    raise exception 'validation_failed';
  end if;
end $$;

create function market_private.fetch_service(target_id text)
returns public.services language plpgsql stable set search_path = '' as $$
declare
  item public.services%rowtype;
begin
  if char_length(target_id) not between 1 and 100 then raise exception 'validation_failed'; end if;
  select s.* into item from public.services s join public.categories c on c.id = s.category_id
  where s.id = target_id and s.active and c.active;
  if not found then raise exception 'catalog_unavailable'; end if;
  return item;
end $$;

create function market_private.catalog_rate(item public.services)
returns numeric language sql stable set search_path = '' as $$
  select coalesce(item.commission_pct, c.commission_pct, settings.commission_pct)
  from public.categories c cross join market_private.settings settings where c.id = item.category_id
$$;

create function market_private.quote(target_id text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  item public.services%rowtype := market_private.fetch_service(target_id);
begin
  return market_private.breakdown(item.base_price,item.extra_fee,market_private.catalog_rate(item));
end $$;

create function market_private.provider_eligible(provider public.providers, category text)
returns boolean language sql immutable set search_path = '' as $$
  select provider.status in ('activo','verificado') and
    (provider.category_id = category or provider.secondary_category_ids @> array[category])
$$;

create function market_private.provider_fits(provider uuid, category text, slot_start timestamptz,
                                              slot_end timestamptz, ignore_order uuid)
returns boolean language sql stable set search_path = '' as $$
  select not exists (
    select 1 from public.orders o
    where o.status <> 'cancelado' and o.id is distinct from ignore_order
      and o.scheduled_at is not null
      and (
        (o.provider_id = provider and o.scheduled_end_at is not null
          and tstzrange(o.scheduled_at,o.scheduled_end_at,'[)') && tstzrange(slot_start,slot_end,'[)'))
        or (o.branch is not null and o.provider_id is null and o.category_id = category
          and tstzrange(o.scheduled_at,o.scheduled_at + interval '90 minutes','[)') && tstzrange(slot_start,slot_end,'[)'))
      )
  )
$$;

create function market_private.slot_options(slot_day date, duration integer)
returns table (slot_at timestamptz, slot_end_at timestamptz)
language sql stable set search_path = '' as $$
  select proposed.starts_at, proposed.ends_at
  from (
    select ((slot_day + t) at time zone 'America/Guayaquil') as starts_at,
      ((slot_day + t + make_interval(mins => duration)) at time zone 'America/Guayaquil') as ends_at
    from unnest(array[time '08:00',time '09:30',time '11:00',time '14:00',time '15:30',time '17:00']) as t
  ) proposed
  where slot_day between (now() at time zone 'America/Guayaquil')::date
    and (now() at time zone 'America/Guayaquil')::date + 30
    and extract(isodow from slot_day) < 7
    and proposed.starts_at > now()
    and proposed.ends_at <= ((slot_day + time '18:30') at time zone 'America/Guayaquil')
$$;

create function market_private.slots(target_id text, slot_day date)
returns table (slot_at timestamptz, available boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  item public.services%rowtype := market_private.fetch_service(target_id);
begin
  if item.mode <> 'agendado' or slot_day is null then raise exception 'validation_failed'; end if;
  return query
    select opts.slot_at, exists (
      select 1 from public.providers p
      where market_private.provider_eligible(p,item.category_id)
        and market_private.provider_fits(p.id,item.category_id,opts.slot_at,opts.slot_end_at,null)
    )
    from market_private.slot_options(slot_day,item.duration_minutes) opts
    order by opts.slot_at;
end $$;

create function market_private.order_result(order_row public.orders)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'ref', order_row.ref,
    'status', order_row.status,
    'payment_status', order_row.payment_status,
    'is_emergency', order_row.is_emergency,
    'scheduled_at', order_row.scheduled_at,
    'updated_at', order_row.updated_at,
    'base_amount', order_row.base_amount,
    'extra_amount', order_row.extra_amount,
    'subtotal_amount', order_row.subtotal_amount,
    'total_amount', order_row.total_amount,
    'platform_fee_pct', order_row.platform_fee_pct,
    'platform_fee_amount', order_row.platform_fee_amount,
    'provider_payout_amount', order_row.provider_payout_amount
  )
$$;

create function market_private.create_order(payload jsonb)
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
begin
  if coalesce(jsonb_typeof(payload),'') <> 'object' or octet_length(payload::text) > 12288 then
    raise exception 'validation_failed';
  end if;
  if exists (select 1 from jsonb_object_keys(payload) k where k not in (
     'service_id','details','address','lat','lng','scheduled_at','guest_name','guest_phone','request_id','quoted_total'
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
  if payload ? 'quoted_total' then
    if jsonb_typeof(payload->'quoted_total') <> 'number' then raise exception 'validation_failed'; end if;
    if (payload->>'quoted_total')::numeric <> item.base_price + item.extra_fee then raise exception 'quote_changed'; end if;
  end if;
  catalog_pct := market_private.catalog_rate(item);

  if item.mode = 'agendado' then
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
    select p.* into assigned from public.providers p
    where market_private.provider_eligible(p,item.category_id)
      and market_private.provider_fits(p.id,item.category_id,start_at,end_at,null)
    order by (p.category_id = item.category_id) desc,(p.status = 'verificado') desc,p.id limit 1;
    if not found then raise exception 'slot_unavailable'; end if;
  elsif coalesce(jsonb_typeof(payload->'scheduled_at'),'null') <> 'null' then
    raise exception 'validation_failed';
  end if;

  insert into public.orders (
    ref,user_id,service,category_id,provider_id,details,address,lat,lng,scheduled_at,scheduled_end_at,
    is_emergency,contact_name,contact_phone,guest_name,guest_phone,base_amount,extra_amount,catalog_fee_pct,platform_fee_pct
  )
  values (
    'QT-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,16)),
    actor,item.id,item.category_id,assigned.id,mode_answers,street,latitude,longitude,start_at,end_at,
    item.mode = 'emergencia',customer_name,customer_phone,
    case when actor is null then customer_name end,case when actor is null then customer_phone end,
    item.base_price,item.extra_fee,catalog_pct,coalesce(assigned.commission_pct,catalog_pct)
  )
  returning * into created;
  insert into market_private.requests (request_hash,order_id,actor_id,phone_hash)
  values (request_key,created.id,actor,phone_key);
  result := market_private.order_result(created);
  if actor is null then result := result || jsonb_build_object('tracking_token',lower(payload->>'request_id')); end if;
  return result;
exception when exclusion_violation then raise exception 'slot_unavailable';
end $$;

create function market_private.track_order(reference text, token uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'ref',o.ref, 'status',o.status,'payment_status',o.payment_status,
    'is_emergency',o.is_emergency,'scheduled_at',o.scheduled_at,'updated_at',o.updated_at,
    'service_name',s.name,'total_amount',o.total_amount
  )
  from market_private.requests r join public.orders o on o.id = r.order_id
  join public.services s on s.id = o.service and s.category_id = o.category_id
  where r.request_hash = sha256(token::text::bytea) and r.actor_id is null
    and o.user_id is null and o.ref = upper(reference)
$$;

create function market_private.guard_provider()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(603051,1);
  if new.secondary_category_ids @> array[new.category_id]
     or cardinality(new.secondary_category_ids) <>
          (select count(distinct c.id) from public.categories c where c.id = any(new.secondary_category_ids))
     or (new.phone is not null and market_private.normalize_phone(new.phone) is null)
     or (new.whatsapp is not null and market_private.normalize_phone(new.whatsapp) is null) then
    raise exception 'validation_failed';
  end if;
  if tg_op = 'UPDATE' and exists (
    select 1 from public.orders o where o.provider_id = old.id and o.status not in ('completado','cancelado')
      and not market_private.provider_eligible(new,o.category_id)
  ) then raise exception 'provider_unavailable'; end if;
  return new;
end $$;
create trigger providers_guard before insert or update on public.providers
  for each row execute function market_private.guard_provider();

create function market_private.update_order(order_key uuid, patch jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  actor_role text := market_private.current_role();
  previous public.orders%rowtype;
  changed public.orders%rowtype;
  assigned public.providers%rowtype;
  item public.services%rowtype;
  next_provider uuid;
  next_status text;
  next_payment text;
  next_base numeric;
  next_extra numeric;
  next_rate numeric;
  next_catalog_rate numeric;
  next_end timestamptz;
  edit_price boolean;
  edit_provider boolean;
  expected_time timestamptz;
  status_sequence constant text[] := array['nuevo','confirmado','en_camino','en_proceso','completado'];
begin
  if actor is null or coalesce(actor_role,'') not in ('staff','admin') then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if coalesce(jsonb_typeof(patch),'') <> 'object' or octet_length(patch::text) > 2048 then
    raise exception 'validation_failed';
  end if;
  if exists (select 1 from jsonb_object_keys(patch) k where k not in
      ('provider_id','status','payment_status','extra_amount','base_amount','updated_at'))
     or (patch ? 'provider_id' and jsonb_typeof(patch->'provider_id') not in ('null','string'))
     or (patch ? 'status' and jsonb_typeof(patch->'status') <> 'string')
     or (patch ? 'payment_status' and jsonb_typeof(patch->'payment_status') <> 'string')
     or (patch ? 'extra_amount' and jsonb_typeof(patch->'extra_amount') <> 'number')
     or (patch ? 'base_amount' and jsonb_typeof(patch->'base_amount') <> 'number')
     or (patch ? 'updated_at' and jsonb_typeof(patch->'updated_at') <> 'string') then
    raise exception 'validation_failed';
  end if;

  perform pg_advisory_xact_lock(603051,1);
  select * into previous from public.orders where id = order_key for update;
  if not found then raise exception 'order_not_found'; end if;
  begin
    next_provider := case when patch ? 'provider_id' then (patch->>'provider_id')::uuid else previous.provider_id end;
    expected_time := (patch->>'updated_at')::timestamptz;
  exception when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
    raise exception 'validation_failed';
  end;
  if patch ? 'updated_at' and expected_time is distinct from previous.updated_at then
    raise exception 'order_changed';
  end if;

  next_status := coalesce(patch->>'status',previous.status);
  next_payment := coalesce(patch->>'payment_status',previous.payment_status);
  if next_status <> previous.status then
    if previous.status in ('completado','cancelado') or (next_status <> 'cancelado' and
       (array_position(status_sequence,next_status) is null
         or array_position(status_sequence,next_status) < array_position(status_sequence,previous.status))) then
      raise exception 'invalid_transition';
    end if;
  end if;
  if next_payment <> previous.payment_status then
    if next_payment in ('pagado_al_profesional','reembolsado') and actor_role <> 'admin' then
      raise exception 'access_denied' using errcode = '42501';
    end if;
    if not (
      (previous.payment_status = 'pendiente' and next_payment = 'autorizado' and next_status <> 'cancelado')
      or (previous.payment_status = 'autorizado' and next_payment = 'pagado_al_profesional'
          and next_status = 'completado' and next_provider is not null)
      or (previous.payment_status in ('autorizado','pagado_al_profesional') and next_payment = 'reembolsado')
    ) then
      raise exception 'invalid_transition';
    end if;
  end if;

  next_base := coalesce((patch->>'base_amount')::numeric,previous.base_amount);
  next_extra := coalesce((patch->>'extra_amount')::numeric,previous.extra_amount);
  if next_base not between 0 and 100000 or next_extra not between 0 and 100000 then
    raise exception 'validation_failed';
  end if;
  next_base := round(next_base,2);
  next_extra := round(next_extra,2);
  edit_price := next_base is distinct from previous.base_amount
    or next_extra is distinct from previous.extra_amount
    or (previous.platform_fee_pct is null and (patch ? 'base_amount' or patch ? 'extra_amount'));
  edit_provider := next_provider is distinct from previous.provider_id;
  if (edit_price or edit_provider) and previous.payment_status <> 'pendiente' then
    raise exception 'invalid_transition';
  end if;
  next_rate := previous.platform_fee_pct;
  next_catalog_rate := previous.catalog_fee_pct;
  next_end := previous.scheduled_end_at;
  if edit_provider or (edit_price and next_rate is null) then
    if next_provider is not null then
      select * into assigned from public.providers where id = next_provider;
      if not found or not market_private.provider_eligible(assigned,previous.category_id) then
        raise exception 'provider_unavailable';
      end if;
    elsif edit_provider and previous.scheduled_at is not null then
      raise exception 'provider_unavailable';
    end if;
    if next_catalog_rate is null then
      select * into item from public.services where id = previous.service;
      next_catalog_rate := coalesce(market_private.catalog_rate(item),
        (select commission_pct from market_private.settings where singleton));
    end if;
    next_rate := coalesce(assigned.commission_pct,next_catalog_rate);
    if next_provider is not null and previous.scheduled_at is not null and next_status <> 'cancelado' then
      next_end := coalesce(next_end,previous.scheduled_at + interval '90 minutes');
      if not market_private.provider_fits(next_provider,previous.category_id,previous.scheduled_at,next_end,previous.id) then
        raise exception 'provider_unavailable';
      end if;
    end if;
  end if;
  if next_payment in ('autorizado','pagado_al_profesional') and (next_base is null or next_extra is null or next_rate is null) then
    raise exception 'invalid_transition';
  end if;

  if not edit_price and not edit_provider and next_status = previous.status and next_payment = previous.payment_status then
    return market_private.order_result(previous) || jsonb_build_object('id',previous.id,'provider_id',previous.provider_id);
  end if;
  update public.orders
  set status = next_status, payment_status = next_payment, provider_id = next_provider,
      base_amount = next_base, extra_amount = next_extra, platform_fee_pct = next_rate,
      catalog_fee_pct = next_catalog_rate, scheduled_end_at = next_end, updated_at = clock_timestamp()
  where id = order_key returning * into changed;
  insert into market_private.order_events(order_id,actor_id,changes)
  values(order_key,actor,jsonb_build_object(
    'from',jsonb_build_object('status',previous.status,'payment_status',previous.payment_status,
      'provider_id',previous.provider_id,'base_amount',previous.base_amount,'extra_amount',previous.extra_amount),
    'to',jsonb_build_object('status',changed.status,'payment_status',changed.payment_status,
      'provider_id',changed.provider_id,'base_amount',changed.base_amount,'extra_amount',changed.extra_amount)
  ));
  return market_private.order_result(changed) || jsonb_build_object('id',changed.id,'provider_id',changed.provider_id);
exception when exclusion_violation then raise exception 'provider_unavailable';
end $$;

create function market_private.cancel_order(order_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  changed public.orders%rowtype;
begin
  if actor is null then raise exception 'access_denied' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(603051,1);
  update public.orders set status = 'cancelado', updated_at = clock_timestamp()
  where id = order_key and user_id = actor and status = 'nuevo' and payment_status = 'pendiente'
  returning * into changed;
  if not found then
    select * into changed from public.orders where id = order_key and user_id = actor and status = 'cancelado';
    if not found then raise exception 'order_not_found'; end if;
    return market_private.order_result(changed);
  end if;
  insert into market_private.order_events(order_id,actor_id,changes)
  values (order_key,actor,'{"from":{"status":"nuevo"},"to":{"status":"cancelado"}}');
  return market_private.order_result(changed);
end $$;

-- Thin invoker RPCs expose typed contracts; role-sensitive functions live outside Data API schemas.
create function public.market_quote(p_service_id text)
returns jsonb language sql stable set search_path = '' as $$
  select market_private.quote(p_service_id)
$$;
create function public.market_create_order(p_payload jsonb)
returns jsonb language sql set search_path = '' as $$
  select market_private.create_order(p_payload)
$$;
create function public.market_track_order(p_ref text, p_token uuid)
returns jsonb language sql stable set search_path = '' as $$
  select market_private.track_order(p_ref,p_token)
$$;
create function public.taken_slots(p_service_id text, p_date date)
returns table (slot_at timestamptz, available boolean)
language sql stable set search_path = '' as $$
  select * from market_private.slots(p_service_id,p_date)
$$;
create function public.market_update_order(p_order_id uuid, p_patch jsonb)
returns jsonb language sql set search_path = '' as $$
  select market_private.update_order(p_order_id,p_patch)
$$;
create function public.market_cancel_order(p_order_id uuid)
returns jsonb language sql set search_path = '' as $$
  select market_private.cancel_order(p_order_id)
$$;

revoke all on all tables in schema market_private from public, anon, authenticated;
revoke execute on all functions in schema market_private from public, anon, authenticated;
grant execute on function market_private.quote(text), market_private.create_order(jsonb),
  market_private.track_order(text,uuid), market_private.slots(text,date) to anon, authenticated;
grant execute on function market_private.current_role(), market_private.valid_questions(jsonb),
  market_private.update_order(uuid,jsonb), market_private.cancel_order(uuid) to authenticated;

revoke execute on function public.market_quote(text), public.market_create_order(jsonb),
  public.market_track_order(text,uuid), public.taken_slots(text,date),
  public.market_update_order(uuid,jsonb), public.market_cancel_order(uuid) from public, anon, authenticated;
grant execute on function public.market_quote(text), public.market_create_order(jsonb),
  public.market_track_order(text,uuid), public.taken_slots(text,date) to anon, authenticated;
grant execute on function public.market_update_order(uuid,jsonb), public.market_cancel_order(uuid) to authenticated;

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.services enable row level security;
alter table public.providers enable row level security;
alter table public.orders enable row level security;
alter table market_private.settings enable row level security;
alter table market_private.requests enable row level security;
alter table market_private.order_events enable row level security;

revoke all on public.profiles, public.categories, public.services, public.providers, public.orders from public, anon, authenticated;
grant select on public.categories,public.services to anon,authenticated;
grant select on public.profiles,public.providers,public.orders to authenticated;
grant update(full_name,phone) on public.profiles to authenticated;
grant insert(id,name,description,active,commission_pct,questions),
  update(name,description,active,commission_pct,questions) on public.categories to authenticated;
grant insert(id,category_id,name,description,active,mode,unit,base_price,extra_fee,duration_minutes,commission_pct),
  update(category_id,name,description,active,mode,unit,base_price,extra_fee,duration_minutes,commission_pct)
  on public.services to authenticated;
grant insert(profile_id,name,category_id,secondary_category_ids,city,zone,base_rate,rating,status,phone,whatsapp,commission_pct),
  update(profile_id,name,category_id,secondary_category_ids,city,zone,base_rate,rating,status,phone,whatsapp,commission_pct)
  on public.providers to authenticated;

create policy profiles_select on public.profiles for select to authenticated using (
  id = (select auth.uid()) or (select market_private.current_role()) in ('staff','admin')
);
create policy profiles_edit_own_contact on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy categories_public_select on public.categories for select to anon,authenticated using (active);
create policy categories_operations_select on public.categories for select to authenticated
  using ((select market_private.current_role()) in ('staff','admin'));
create policy categories_admin_insert on public.categories for insert to authenticated
  with check ((select market_private.current_role()) = 'admin');
create policy categories_admin_update on public.categories for update to authenticated
  using ((select market_private.current_role()) = 'admin') with check ((select market_private.current_role()) = 'admin');

create policy services_public_select on public.services for select to anon,authenticated
  using (active and exists (select 1 from public.categories c where c.id = category_id and c.active));
create policy services_operations_select on public.services for select to authenticated
  using ((select market_private.current_role()) in ('staff','admin'));
create policy services_admin_insert on public.services for insert to authenticated
  with check ((select market_private.current_role()) = 'admin');
create policy services_admin_update on public.services for update to authenticated
  using ((select market_private.current_role()) = 'admin') with check ((select market_private.current_role()) = 'admin');

create policy providers_select on public.providers for select to authenticated using (
  (select market_private.current_role()) in ('staff','admin')
  or ((select market_private.current_role()) = 'provider' and profile_id = (select auth.uid()))
);
create policy providers_admin_insert on public.providers for insert to authenticated
  with check ((select market_private.current_role()) = 'admin');
create policy providers_admin_update on public.providers for update to authenticated
  using ((select market_private.current_role()) = 'admin') with check ((select market_private.current_role()) = 'admin');

create policy orders_select on public.orders for select to authenticated using (
  user_id = (select auth.uid()) or (select market_private.current_role()) in ('staff','admin')
  or ((select market_private.current_role()) = 'provider' and exists (
    select 1 from public.providers p where p.id = provider_id and p.profile_id = (select auth.uid())
  ))
);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'orders') then
    alter publication supabase_realtime add table public.orders;
  end if;
end $$;

notify pgrst, 'reload schema';
commit;
begin;

alter table public.categories add column sector_group text not null default 'Hogar y mantenimiento';
alter table public.services
  add column price_ceiling numeric(10,2) check (price_ceiling between 0 and 100000),
  add column request_modes text[] check (cardinality(request_modes) > 0 and request_modes <@
    array['agendado','emergencia','cotizacion','visita_tecnica','proyecto']::text[]),
  add column requires_credential boolean not null default false;

grant insert(sector_group), update(sector_group) on public.categories to authenticated;
grant insert(price_ceiling,request_modes,requires_credential), update(price_ceiling,request_modes,requires_credential)
  on public.services to authenticated;

update public.categories set sector_group = 'Vehículos' where id in ('mecanica','detailing');
update public.categories set sector_group = 'Construcción y obra' where id = 'contratistas';

create temporary table catalog_seed (
  id text, name text, sector_group text, question text, credential boolean, jobs jsonb
) on commit drop;

insert into catalog_seed values
('electromecanica','Electromecánica automotriz','Vehículos','Marca, modelo, año y testigos encendidos',false,
 '[ ["Diagnóstico de sistema eléctrico",25,55,60], ["Revisión del alternador",30,80,90], ["Detección de consumo parasitario",40,95,120], ["Reparación de motor de arranque",60,180,120] ]'),
('latoneria','Latonería y pintura','Vehículos','Modelo, pieza afectada y tamaño del daño',false,
 '[ ["Evaluación de abolladura",18,35,45], ["Desabollado de panel pequeño",45,100,90], ["Retoque de rayón",35,90,90], ["Cotización de pintura de panel",95,260,60,"cotizacion"] ]'),
('llantas','Llantas y alineación','Vehículos','Medida de la llanta y tipo de vehículo',false,
 '[ ["Cambio de rueda con repuesto",18,35,45], ["Reparación de pinchazo",15,35,45], ["Balanceo de ruedas",22,50,60], ["Evaluación de desgaste y alineación",25,55,60,"visita_tecnica"] ]'),
('auxilio-vial','Auxilio vial','Vehículos','Vehículo, ubicación y asistencia requerida',false,
 '[ ["Arranque auxiliar de batería",25,45,45,"emergencia"], ["Cambio urgente de rueda",25,50,45,"emergencia"], ["Entrega de combustible",25,50,45,"emergencia"], ["Traslado con grúa dentro de Quito",55,140,90,"emergencia"] ]'),
('cerrajeria','Cerrajería','Hogar y mantenimiento','Tipo de cerradura y acceso al inmueble',false,
 '[ ["Apertura urgente de puerta",28,80,45,"emergencia"], ["Cambio de cilindro",30,75,60], ["Instalación de cerradura adicional",38,120,90], ["Ajuste de puerta y pestillo",25,65,60] ]'),
('carpinteria','Carpintería','Hogar y mantenimiento','Tipo de madera, medidas y estado actual',false,
 '[ ["Reparación de bisagras",25,60,60], ["Armado de mueble",30,95,90], ["Instalación de repisas",30,90,90], ["Mueble a medida",200,1200,90,"proyecto"] ]'),
('pintura','Pintura','Hogar y mantenimiento','Superficie aproximada, altura y estado de las paredes',false,
 '[ ["Retoque de pared interior",30,85,90], ["Pintura de habitación",90,240,180,"cotizacion"], ["Pintura de puertas",45,120,120], ["Pintura exterior de fachada",220,1000,90,"proyecto"] ]'),
('vidrieria','Vidriería y aluminio','Hogar y mantenimiento','Medidas, espesor y tipo de estructura',false,
 '[ ["Medición para reemplazo de vidrio",20,45,45,"visita_tecnica"], ["Ajuste de ventana corrediza",30,85,60], ["Instalación de espejo",35,95,90], ["Ventana de aluminio a medida",130,500,60,"cotizacion"] ]'),
('tapiceria','Tapicería','Hogar y mantenimiento','Mueble, medidas y tela de preferencia',false,
 '[ ["Reparación de costuras",25,70,60], ["Cambio de espuma de asiento",35,95,90], ["Retapizado de silla",45,115,120,"cotizacion"], ["Retapizado de sofá",140,450,90,"proyecto"] ]'),
('limpieza','Limpieza del hogar','Hogar y mantenimiento','Tamaño del inmueble y áreas prioritarias',false,
 '[ ["Limpieza regular de departamento",25,60,120], ["Limpieza profunda de cocina",35,90,120], ["Limpieza posterior a mudanza",55,150,180,"cotizacion"], ["Lavado de alfombra",30,80,90] ]'),
('jardineria','Jardinería','Hogar y mantenimiento','Área del jardín y acceso a agua',false,
 '[ ["Corte de césped",25,60,60], ["Poda de setos",30,95,90], ["Limpieza de jardín",35,90,120], ["Diseño de jardín pequeño",90,350,90,"proyecto"] ]'),
('fumigacion','Fumigación','Hogar y mantenimiento','Plaga, área afectada y presencia de mascotas',false,
 '[ ["Inspección de plagas",25,50,60,"visita_tecnica"], ["Control de cucarachas",40,100,90], ["Control de roedores",60,150,120,"cotizacion"], ["Tratamiento de hormigas",35,85,90] ]'),
('mudanzas','Mudanzas y fletes','Hogar y mantenimiento','Origen, destino, pisos y volumen aproximado',false,
 '[ ["Flete de mueble individual",25,65,60], ["Mudanza de dormitorio",60,170,120,"cotizacion"], ["Embalaje de objetos frágiles",35,100,90], ["Mudanza de departamento",120,450,120,"cotizacion"] ]'),
('albanileria','Albañilería','Construcción y obra','Medidas, material del muro y alcance de la obra',false,
 '[ ["Resane de pared",30,90,90], ["Reparación de peldaño",45,120,120], ["Levantamiento de tabique",130,500,90,"cotizacion"], ["Ampliación de área pequeña",350,2500,120,"proyecto"] ]'),
('gypsum','Drywall y gypsum','Construcción y obra','Metros cuadrados, altura y acabado esperado',false,
 '[ ["Parche de drywall",35,85,90], ["Reparación de cielo raso",50,155,120], ["División interior de gypsum",120,550,90,"cotizacion"], ["Cielo raso con iluminación indirecta",250,1200,90,"proyecto"] ]'),
('pisos','Pisos y cerámica','Construcción y obra','Área, tipo de base y recubrimiento',false,
 '[ ["Cambio de baldosa suelta",28,75,60], ["Reparación de boquilla",35,95,90], ["Instalación de piso laminado",100,420,90,"cotizacion"], ["Colocación de cerámica en baño",140,520,90,"proyecto"] ]'),
('impermeabilizacion','Impermeabilización y techos','Construcción y obra','Origen aparente de la filtración y acceso a cubierta',false,
 '[ ["Inspección de filtración",25,65,60,"visita_tecnica"], ["Sellado de junta de cubierta",45,130,90], ["Mantenimiento de canaleta",38,110,90], ["Impermeabilización de terraza",150,780,90,"proyecto"] ]'),
('soldadura','Soldadura y metalmecánica','Construcción y obra','Material, grosor y medidas de la pieza',false,
 '[ ["Reparación de bisagra metálica",30,85,60], ["Soldadura de reja",45,135,90], ["Fabricación de pasamanos",110,420,90,"cotizacion"], ["Portón metálico a medida",270,1300,90,"proyecto"] ]'),
('topografia','Topografía','Construcción y obra','Extensión del terreno y propósito del levantamiento',true,
 '[ ["Reconocimiento de terreno",55,120,90,"visita_tecnica"], ["Levantamiento planimétrico",130,400,120,"cotizacion"], ["Replanteo de ejes",90,320,120,"cotizacion"], ["Modelo de curvas de nivel",200,750,120,"proyecto"] ]'),
('refrigeracion','Refrigeración y aire acondicionado','Técnicos especializados','Marca, capacidad y síntoma del equipo',false,
 '[ ["Mantenimiento de aire acondicionado",40,95,90], ["Diagnóstico de fuga",35,75,60,"visita_tecnica"], ["Instalación de unidad split",100,280,120,"cotizacion"], ["Diagnóstico de cámara refrigerada",65,170,90,"visita_tecnica"] ]'),
('electrodomesticos','Electrodomésticos','Técnicos especializados','Equipo, marca, modelo y descripción de la falla',false,
 '[ ["Diagnóstico de lavadora",25,45,60,"visita_tecnica"], ["Revisión de refrigeradora",28,55,60,"visita_tecnica"], ["Mantenimiento de secadora",35,80,90], ["Diagnóstico de horno eléctrico",30,65,60] ]'),
('gas','Instalación de gas','Técnicos especializados','Tipo de equipo e instalación existente',true,
 '[ ["Inspección de instalación de gas",38,85,60,"visita_tecnica"], ["Revisión de conexiones de cocina",35,80,60], ["Cambio de regulador",40,110,60], ["Instalación de línea certificada",150,500,90,"proyecto"] ]'),
('solar','Paneles solares','Técnicos especializados','Consumo mensual y características de la cubierta',true,
 '[ ["Evaluación de potencial solar",45,120,90,"visita_tecnica"], ["Limpieza de paneles solares",45,160,120], ["Diagnóstico de inversor",60,180,90,"visita_tecnica"], ["Diseño de sistema residencial",300,1600,120,"proyecto"] ]'),
('domotica','Domótica','Técnicos especializados','Sistema existente y equipos que se quieren automatizar',false,
 '[ ["Configuración de iluminación inteligente",30,90,90], ["Instalación de sensores",40,120,90], ["Configuración de control por voz",25,65,60], ["Automatización de vivienda",200,1000,120,"proyecto"] ]'),
('seguridad-electronica','Cámaras CCTV y alarmas','Técnicos especializados','Número de puntos previstos y tipo de inmueble',false,
 '[ ["Instalación de cámara IP",35,110,90], ["Diagnóstico de grabador",35,95,60], ["Configuración de alarma residencial",55,180,120], ["Diseño de sistema CCTV",120,800,90,"proyecto"] ]'),
('computadoras','Soporte de computadoras','Tecnología','Sistema operativo, marca y síntomas',false,
 '[ ["Diagnóstico de equipo lento",25,55,60], ["Instalación de sistema operativo",35,80,90], ["Respaldo de archivos",30,90,90], ["Actualización de memoria o disco",30,100,60] ]'),
('redes','Redes y WiFi','Tecnología','Proveedor de internet, área y número de equipos',false,
 '[ ["Diagnóstico de señal WiFi",25,55,60], ["Configuración de router",30,65,60], ["Instalación de nodo mesh",40,110,90], ["Tendido de red para oficina",100,500,90,"proyecto"] ]'),
('celulares','Reparación de celulares','Tecnología','Marca, modelo y daño visible',false,
 '[ ["Diagnóstico de celular",15,35,45], ["Cambio de batería",25,95,60,"cotizacion"], ["Cambio de pantalla",42,240,90,"cotizacion"], ["Revisión de puerto de carga",20,70,60] ]'),
('arquitectura','Arquitectura','Profesionales y consultoría','Ubicación, superficie y objetivo del proyecto',true,
 '[ ["Consulta arquitectónica",40,110,60], ["Levantamiento arquitectónico",85,300,120,"visita_tecnica"], ["Anteproyecto residencial",230,1600,120,"proyecto"], ["Planos de remodelación",180,980,120,"proyecto"] ]'),
('ingenieria-civil','Ingeniería civil','Profesionales y consultoría','Uso de la edificación, edad y alcance de revisión',true,
 '[ ["Inspección de fisuras",65,150,90,"visita_tecnica"], ["Evaluación estructural preliminar",120,420,120,"cotizacion"], ["Diseño de refuerzo",280,1600,120,"proyecto"], ["Memoria de cálculo",200,1200,120,"proyecto"] ]'),
('ingenieria-electrica','Ingeniería eléctrica','Profesionales y consultoría','Potencia estimada, uso del inmueble y documentación disponible',true,
 '[ ["Evaluación de tablero",55,140,90,"visita_tecnica"], ["Estudio de cargas",95,340,120,"cotizacion"], ["Diseño eléctrico residencial",160,850,120,"proyecto"], ["Inspección de puesta a tierra",60,170,90,"visita_tecnica"] ]'),
('interiores','Diseño de interiores','Profesionales y consultoría','Área, estilo deseado y presupuesto de referencia',false,
 '[ ["Asesoría de distribución",45,100,60], ["Selección de materiales",70,220,90,"cotizacion"], ["Diseño de habitación",130,540,90,"proyecto"], ["Visualización 3D de ambiente",90,370,90,"proyecto"] ]'),
('fiscalizacion','Fiscalización de obra','Profesionales y consultoría','Tipo, etapa y cronograma de obra',true,
 '[ ["Visita de control de avance",65,170,90,"visita_tecnica"], ["Revisión de planillas",70,220,90], ["Informe de conformidad",120,480,120,"cotizacion"], ["Fiscalización mensual",350,1800,120,"proyecto"] ]'),
('avaluos','Avalúos','Profesionales y consultoría','Tipo de bien, ubicación y finalidad del avalúo',true,
 '[ ["Inspección para avalúo residencial",65,140,90,"visita_tecnica"], ["Avalúo de departamento",100,260,90,"cotizacion"], ["Avalúo de lote",120,370,120,"cotizacion"], ["Informe de valoración comercial",200,750,120,"proyecto"] ]'),
('asesoria-legal','Asesoría legal básica','Profesionales y consultoría','Tema de consulta y documentación disponible',true,
 '[ ["Consulta de arrendamiento",35,90,60], ["Revisión de contrato simple",45,120,90], ["Consulta de propiedad horizontal",45,105,60], ["Orientación sobre trámites",35,85,60] ]'),
('contabilidad','Contabilidad','Profesionales y consultoría','Tipo de actividad y periodo contable',true,
 '[ ["Consulta tributaria inicial",30,75,60], ["Organización de registros",45,140,90], ["Revisión de obligaciones",50,160,90], ["Plan contable mensual",90,350,120,"cotizacion"] ]');

insert into public.categories(id,name,description,sector_group,questions)
select id, name, 'Servicios de ' || lower(name) || ' en Quito y sus valles.', sector_group,
  jsonb_build_array(jsonb_build_object('key','alcance','label',question,'type','text','required',true))
from catalog_seed on conflict (id) do nothing;

insert into public.services(id,category_id,name,description,mode,unit,base_price,price_ceiling,duration_minutes,requires_credential,request_modes)
select s.id || '-' || j.position, s.id, item->>0,
  (item->>0) || '. El profesional confirma el alcance, los materiales y el precio final.',
  case when item->>4='emergencia' then 'emergencia' else 'agendado' end,
  case when item->>4='emergencia' then 'emergencia_base' else 'fijo' end,
  (item->>1)::numeric, (item->>2)::numeric, (item->>3)::integer, s.credential,
  array[coalesce(item->>4,'agendado')]
from catalog_seed s cross join lateral jsonb_array_elements(s.jobs) with ordinality as j(item, position)
on conflict (id) do nothing;

insert into public.services(id,category_id,name,description,base_price,price_ceiling,duration_minutes,request_modes) values
 ('plo-inspeccion','plomeria','Inspección de instalaciones de agua','Ubicación de fugas y revisión de presión.',25,60,60,array['visita_tecnica']),
 ('ele-tablero','electricidad','Revisión de tablero eléctrico','Inspección de protecciones y circuitos.',35,90,90,array['visita_tecnica']),
 ('con-obra','contratistas','Remodelación interior','Levantamiento de alcance y planificación por hitos.',250,3000,120,array['proyecto'])
on conflict (id) do nothing;

update public.services set price_ceiling = greatest(base_price + extra_fee, round((base_price + extra_fee)*1.6,2))
where price_ceiling is null;

notify pgrst, 'reload schema';
commit;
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
begin;

create function market_private.media_allowed(object_name text, writing boolean)
returns boolean language sql stable security definer set search_path='' as $$
  select case when auth.uid() is null then false
    when writing then split_part(object_name,'/',1)=auth.uid()::text and
      (split_part(object_name,'/',2) in ('documento','imagen') or exists (
        select 1 from public.orders o where o.id::text=split_part(object_name,'/',2) and market_private.can_read_order(o.id)))
    when split_part(object_name,'/',1)=auth.uid()::text then true
    else exists(select 1 from public.market_activity a
      where a.kind in ('foto','documento','portafolio') and a.data->>'path'=object_name and (
        market_private.current_role() in ('staff','admin') or (a.kind='foto' and market_private.can_read_order(a.order_id))))
  end
$$;
grant execute on function market_private.media_allowed(text,boolean) to authenticated;

do $$ begin
  if to_regclass('storage.buckets') is not null and to_regclass('storage.objects') is not null then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
      values('market-media','market-media',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
      on conflict (id) do nothing;
    execute 'create policy market_media_upload on storage.objects for insert to authenticated
      with check (bucket_id=''market-media'' and market_private.media_allowed(name,true))';
    execute 'create policy market_media_read on storage.objects for select to authenticated
      using (bucket_id=''market-media'' and market_private.media_allowed(name,false))';
  end if;
end $$;

-- A dedicated update RPC exposes policy values only to operations.
create function market_private.operations_policy() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then raise exception 'access_denied'; end if;
  return (select to_jsonb(s)-'singleton' from market_private.settings s);
end $$;
create function public.market_settings() returns jsonb language sql stable set search_path='' as $$ select market_private.operations_policy() $$;
revoke execute on function public.market_settings() from public,anon,authenticated;
grant execute on function public.market_settings(),market_private.operations_policy() to authenticated;

notify pgrst, 'reload schema';
commit;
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
begin;

create table market_private.demo_actors (profile_id uuid primary key references public.profiles(id) on delete cascade);
alter table market_private.demo_actors enable row level security;
revoke all on market_private.demo_actors from public,anon,authenticated;

create function market_private.demo_simulate(order_key uuid, action text, request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid(); job public.orders; step text; result jsonb; matched uuid;
begin
  if not exists(select 1 from market_private.demo_actors where profile_id=actor)
    or market_private.current_role()<>'admin' then raise exception 'access_denied'; end if;
  if request is null or action not in ('avanzar','mover','mensaje') then raise exception 'validation_failed'; end if;
  perform pg_advisory_xact_lock(603051,1);
  select a.result into result from market_private.action_requests a where a.actor_id=actor and a.request_id=request and a.action='demo-'||action;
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

create function public.market_simulate(p_order uuid,p_action text,p_request_id uuid)
returns jsonb language sql set search_path='' as $$ select market_private.demo_simulate(p_order,p_action,p_request_id) $$;
revoke execute on function public.market_simulate(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.market_simulate(uuid,text,uuid),market_private.demo_simulate(uuid,text,uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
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
begin;

alter table public.orders drop constraint orders_current_fields_check;
alter table public.orders add constraint orders_current_fields_check check (
  branch is not null or (
    service is not null and base_amount is not null and extra_amount is not null
    and platform_fee_pct is not null and catalog_fee_pct is not null
    and char_length(btrim(address)) between 3 and 500
    and contact_name is not null and char_length(btrim(contact_name)) between 2 and 100
    and contact_phone is not null and contact_phone ~ '^[1-9][0-9]{6,14}$'
    and ((lat is null and lng is null) or (lat is not null and lng is not null and lat between -90 and 90 and lng between -180 and 180))
    and ((is_emergency and scheduled_at is null and scheduled_end_at is null)
      or (not is_emergency and (
        (request_mode in ('cotizacion','visita_tecnica','proyecto') and scheduled_at is null and scheduled_end_at is null)
        or (provider_id is not null and scheduled_at is not null and scheduled_end_at is not null and scheduled_end_at > scheduled_at))))
    and ((user_id is not null and guest_name is null and guest_phone is null)
      or (user_id is null and guest_name is not null and guest_phone is not null
        and guest_name=contact_name and guest_phone=contact_phone))
  ));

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

-- Store the photo and the accepted estimate in the same transaction as the order.
create table market_private.intake (
  order_id uuid primary key references public.orders(id) on delete cascade,
  contact_window text check (contact_window in ('manana','tarde','flexible')),
  initial_total numeric(10,2),
  photo bytea check (octet_length(photo) between 4 and 262144)
);
alter table market_private.intake enable row level security;
revoke all on market_private.intake from public, anon, authenticated;

-- Keep the previous RPC contract and guest rules for existing callers.
create or replace function public.market_create_order(p_payload jsonb) returns jsonb
language plpgsql set search_path='' as $$
begin
  if auth.uid() is null and coalesce(p_payload->>'request_mode','emergencia') <> 'emergencia' then
    raise exception 'login_required';
  end if;
  if auth.uid() is null and not exists (
    select from public.services where id=p_payload->>'service_id' and mode='emergencia'
  ) then raise exception 'login_required'; end if;
  return market_private.order_with_provider_rate(p_payload);
end $$;

create function market_private.submit_intake(payload jsonb, contact_window text, image_base64 text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  mode text := payload->>'request_mode';
  image bytea;
  result jsonb;
  job uuid;
  attached boolean;
  initial_amount numeric;
begin
  if mode is null or mode not in ('emergencia','agendado','cotizacion','visita_tecnica','proyecto')
      or coalesce(payload->>'zone_id','') = ''
      or (mode <> 'agendado' and (contact_window is null or contact_window not in ('manana','tarde','flexible')))
      or (mode = 'agendado' and contact_window is not null)
      or (mode <> 'cotizacion' and coalesce(jsonb_typeof(payload->'quoted_total'),'') <> 'number') then
    raise exception 'validation_failed';
  end if;
  if mode = 'cotizacion' and (image_base64 is null or length(btrim(coalesce(payload#>>'{details,notes}',''))) < 10) then
    raise exception 'photo_required';
  end if;
  if image_base64 is not null then
    if length(image_base64) not between 8 and 349528 or image_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' then
      raise exception 'invalid_photo';
    end if;
    begin
      image := decode(image_base64,'base64');
    exception when others then raise exception 'invalid_photo';
    end;
    if octet_length(image) not between 4 and 262144 or substring(image from 1 for 3) <> decode('ffd8ff','hex')
       or substring(image from octet_length(image)-1 for 2) <> decode('ffd9','hex') then raise exception 'invalid_photo'; end if;
  end if;
  result := market_private.order_with_provider_rate(payload);
  select r.order_id into strict job from market_private.requests r
    where r.request_hash=sha256(lower(payload->>'request_id')::bytea)
      and r.actor_id is not distinct from auth.uid();
  insert into market_private.intake(order_id,contact_window,initial_total,photo)
    values (job,contact_window,case when mode <> 'cotizacion' then (result->>'total_amount')::numeric end,image)
    on conflict (order_id) do nothing;
  select i.photo is not null,i.initial_total into attached,initial_amount from market_private.intake i where i.order_id=job;
  return result || jsonb_build_object('photo_attached',attached,'initial_total',initial_amount);
end $$;

create function public.market_submit_intake(p_payload jsonb, p_contact_window text, p_image_base64 text)
returns jsonb language sql set search_path='' as $$
  select market_private.submit_intake(p_payload,p_contact_window,p_image_base64)
$$;
revoke execute on function public.market_submit_intake(jsonb,text,text), market_private.submit_intake(jsonb,text,text)
  from public,anon,authenticated;
grant execute on function public.market_submit_intake(jsonb,text,text), market_private.submit_intake(jsonb,text,text)
  to anon,authenticated;

-- Staff may read the intake. Guest tracking never contains the submitted image.
create function market_private.staff_intake(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('photo',translate(encode(i.photo,'base64'),chr(10),''),
    'contact_window',i.contact_window,'initial_total',i.initial_total)
  from market_private.intake i where i.order_id=target and market_private.current_role() in ('staff','admin')
$$;
create function public.market_staff_intake(p_order_id uuid) returns jsonb
language sql stable set search_path='' as $$ select market_private.staff_intake(p_order_id) $$;
revoke execute on function market_private.staff_intake(uuid),public.market_staff_intake(uuid) from public,anon,authenticated;
grant execute on function market_private.staff_intake(uuid),public.market_staff_intake(uuid) to authenticated;

create or replace function market_private.client_tracking(reference text, token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; answer jsonb; intake market_private.intake; professional public.providers; price_pending boolean;
begin
  answer := market_private.track_order(reference,token);
  if answer is null then return null; end if;
  select o.* into strict job from public.orders o join market_private.requests r on r.order_id=o.id
    where r.request_hash=sha256(token::text::bytea) and r.actor_id is null and o.ref=upper(reference);
  if job.flow_status='buscando_profesional' then
    perform market_private.dispatch(job.id);
    select * into job from public.orders where id=job.id;
  end if;
  select * into intake from market_private.intake where order_id=job.id;
  select * into professional from public.providers where id=job.provider_id;
  price_pending := coalesce(job.request_mode='cotizacion',false) and not exists (
    select from market_private.order_events e where e.order_id=job.id
      and (e.changes#>'{from,base_amount}' is distinct from e.changes#>'{to,base_amount}'
        or e.changes#>'{from,extra_amount}' is distinct from e.changes#>'{to,extra_amount}')
  );
  return answer || jsonb_build_object(
    'flow_status',job.flow_status,'request_mode',job.request_mode,'contact_window',intake.contact_window,
    'initial_total',intake.initial_total,'total_amount',case when not price_pending then job.total_amount end,'payment_status',job.payment_status,
    'provider_name',professional.name,'provider_photo',case when professional.avatar ~ '^https://' then professional.avatar end,
    'price_pending',price_pending,
    'approved_extras',greatest(job.extra_amount-job.included_extra,0),
    'pending_extras',(select coalesce(jsonb_agg(jsonb_build_object('amount',amount) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='extra' and state='pendiente'),
    'timeline',(select coalesce(jsonb_agg(jsonb_build_object('state',title,'at',created_at) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='evento'));
end $$;
commit;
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
begin;

-- Keep existing proposals readable to their participants, but close the public queue
-- and stop new provider quotes against work that operations hasn't assigned.
create or replace function market_private.opportunities() returns jsonb
language sql stable set search_path='' as $$ select '[]'::jsonb $$;

alter function market_private.market_action(text,uuid,jsonb,uuid) rename to market_action_legacy;
revoke execute on function market_private.market_action_legacy(text,uuid,jsonb,uuid) from public,anon,authenticated;
create function market_private.market_action(op text, key uuid, payload jsonb, request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null then raise exception 'login_required'; end if;
  if op='cotizar' then raise exception 'access_denied' using errcode='42501'; end if;
  return market_private.market_action_legacy(op,key,payload,request);
end $$;
revoke execute on function market_private.market_action(text,uuid,jsonb,uuid) from public,anon,authenticated;
grant execute on function market_private.market_action(text,uuid,jsonb,uuid) to authenticated;
create or replace function public.market_action(p_action text,p_key uuid,p_payload jsonb,p_request_id uuid)
returns jsonb language sql set search_path='' as $$ select market_private.market_action(p_action,p_key,p_payload,p_request_id) $$;

create table market_private.extra_photos (
  extra_id uuid primary key references public.market_activity(id) on delete cascade,
  request_id uuid not null,
  actor_id uuid not null,
  photo bytea not null check (octet_length(photo) between 5 and 262144),
  unique (actor_id, request_id)
);
alter table market_private.extra_photos enable row level security;
revoke all on market_private.extra_photos from public,anon,authenticated;

create function market_private.propose_photo_extra(
  order_key uuid, request_key uuid, label text, explanation text, price numeric, encoded text
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  job public.orders;
  prior public.market_activity;
  extra_key uuid;
  image bytea;
begin
  if actor is null or market_private.current_role() is distinct from 'provider' then
    raise exception 'access_denied' using errcode='42501';
  end if;
  if request_key is null or price is null or price not between 0.01 and 100000 or price<>round(price,2)
     or coalesce(char_length(btrim(label)),0) not between 3 and 140
     or coalesce(char_length(btrim(explanation)),0) not between 3 and 1000 then raise exception 'validation_failed'; end if;

  perform pg_advisory_xact_lock(603051,1);
  select o.* into job from public.orders o join public.providers p on p.id=o.provider_id
    where o.id=order_key and p.profile_id=actor for update of o;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;

  select a.* into prior from market_private.extra_photos x join public.market_activity a on a.id=x.extra_id
    where x.actor_id=actor and x.request_id=request_key;
  if found then
    if prior.order_id=job.id and prior.amount=price and prior.title=btrim(label) and prior.detail=btrim(explanation) then
      return prior.id;
    end if;
    raise exception 'order_changed';
  end if;
  if job.flow_status is distinct from 'en_progreso' or job.payment_status<>'pendiente'
    or job.extra_amount+price>100000 then raise exception 'invalid_transition'; end if;
  if (select count(*) from market_private.extra_photos p join public.market_activity a on a.id=p.extra_id
    where p.actor_id=actor and a.created_at>now()-interval '1 minute')>=6 then raise exception 'rate_limited'; end if;

  if encoded is null or length(encoded) not between 8 and 349528 or encoded !~ '^[A-Za-z0-9+/]+={0,2}$'
    then raise exception 'invalid_photo'; end if;
  begin
    image := decode(encoded,'base64');
  exception when others then raise exception 'invalid_photo'; end;
  if octet_length(image) not between 5 and 262144 or substring(image from 1 for 3)<>decode('ffd8ff','hex')
     or substring(image from octet_length(image)-1 for 2)<>decode('ffd9','hex')
    then raise exception 'invalid_photo'; end if;

  insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount,data)
    values('extra',actor,job.user_id,job.id,job.provider_id,'pendiente',btrim(label),btrim(explanation),price,'{"has_photo":true}')
    returning id into extra_key;
  insert into market_private.extra_photos(extra_id,request_id,actor_id,photo) values(extra_key,request_key,actor,image);
  perform market_private.apply_flow(job,'pendiente_aprobacion_extras');
  return extra_key;
end $$;

create function market_private.guest_order_matches(order_key uuid, reference text, token uuid)
returns boolean language sql stable set search_path='' as $$
  select exists(select from public.orders o join market_private.requests r on r.order_id=o.id
    where o.id=order_key and o.ref=upper(btrim(reference)) and o.user_id is null and r.actor_id is null
    and r.request_hash=sha256(token::text::bytea))
$$;

create function market_private.read_extra_photo(extra_key uuid, reference text, token uuid)
returns text language sql stable security definer set search_path='' as $$
  select translate(encode(x.photo,'base64'),chr(10),'')
  from market_private.extra_photos x join public.market_activity a on a.id=x.extra_id
  where x.extra_id=extra_key and (market_private.can_read_order(a.order_id)
    or market_private.guest_order_matches(a.order_id,reference,token))
$$;

create function market_private.resolve_guest_extra(reference text, token uuid, extra_key uuid, price numeric, decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; item public.market_activity;
begin
  if decision is null or decision not in ('aceptado','rechazado') or price is null
    or price not between 0.01 and 100000 or price<>round(price,2) then raise exception 'validation_failed'; end if;

  perform pg_advisory_xact_lock(603051,1);
  select o.* into job from public.orders o join market_private.requests r on r.order_id=o.id
    where o.ref=upper(btrim(reference)) and o.user_id is null and r.actor_id is null
      and r.request_hash=sha256(token::text::bytea) for update of o;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;
  select a.* into item from public.market_activity a join market_private.extra_photos x on x.extra_id=a.id
    where a.id=extra_key and a.order_id=job.id and a.kind='extra' for update of a;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;
  if item.amount is distinct from price then raise exception 'quote_changed'; end if;
  if item.state=decision then return jsonb_build_object('state',item.state,'total_amount',job.total_amount); end if;
  if item.state<>'pendiente' or item.provider_id is distinct from job.provider_id or job.flow_status<>'pendiente_aprobacion_extras'
    or job.payment_status<>'pendiente' then raise exception 'order_changed'; end if;

  if decision='aceptado' then
    if job.extra_amount+item.amount>100000 then raise exception 'invalid_transition'; end if;
    update public.orders set extra_amount=extra_amount+item.amount where id=job.id returning * into job;
  end if;
  update public.market_activity set state=decision,data=data||jsonb_build_object(
    'decided_by','guest','decided_at',clock_timestamp(),'decided_amount',item.amount) where id=item.id;
  job := market_private.apply_flow(job,'en_progreso');
  return jsonb_build_object('state',decision,'total_amount',job.total_amount);
end $$;

create function public.market_propose_photo_extra(
  p_order_id uuid,p_request_id uuid,p_title text,p_detail text,p_amount numeric,p_photo text
) returns uuid language sql set search_path='' as $$
  select market_private.propose_photo_extra(p_order_id,p_request_id,p_title,p_detail,p_amount,p_photo)
$$;
create function public.market_read_extra_photo(p_extra_id uuid,p_ref text default null,p_token uuid default null)
returns text language sql stable set search_path='' as $$ select market_private.read_extra_photo(p_extra_id,p_ref,p_token) $$;
create function public.market_resolve_guest_extra(p_ref text,p_token uuid,p_extra_id uuid,p_amount numeric,p_decision text)
returns jsonb language sql set search_path='' as $$
  select market_private.resolve_guest_extra(p_ref,p_token,p_extra_id,p_amount,p_decision)
$$;

revoke execute on function market_private.guest_order_matches(uuid,text,uuid),
  public.market_propose_photo_extra(uuid,uuid,text,text,numeric,text),market_private.propose_photo_extra(uuid,uuid,text,text,numeric,text),
  public.market_read_extra_photo(uuid,text,uuid),market_private.read_extra_photo(uuid,text,uuid),
  public.market_resolve_guest_extra(text,uuid,uuid,numeric,text),market_private.resolve_guest_extra(text,uuid,uuid,numeric,text)
  from public,anon,authenticated;
grant execute on function public.market_propose_photo_extra(uuid,uuid,text,text,numeric,text),
  market_private.propose_photo_extra(uuid,uuid,text,text,numeric,text) to authenticated;
grant execute on function public.market_read_extra_photo(uuid,text,uuid),market_private.read_extra_photo(uuid,text,uuid),
  public.market_resolve_guest_extra(text,uuid,uuid,numeric,text),market_private.resolve_guest_extra(text,uuid,uuid,numeric,text)
  to anon,authenticated;

create or replace function market_private.client_tracking(reference text, token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; answer jsonb; intake market_private.intake; professional public.providers; price_pending boolean;
begin
  answer := market_private.track_order(reference,token);
  if answer is null then return null; end if;
  select o.* into strict job from public.orders o join market_private.requests r on r.order_id=o.id
    where r.request_hash=sha256(token::text::bytea) and r.actor_id is null and o.ref=upper(reference);
  if job.flow_status='buscando_profesional' then
    perform market_private.dispatch(job.id);
    select * into job from public.orders where id=job.id;
  end if;
  select * into intake from market_private.intake where order_id=job.id;
  select * into professional from public.providers where id=job.provider_id;
  price_pending := coalesce(job.request_mode='cotizacion',false) and not exists (
    select from market_private.order_events e where e.order_id=job.id
      and (e.changes#>'{from,base_amount}' is distinct from e.changes#>'{to,base_amount}'
        or e.changes#>'{from,extra_amount}' is distinct from e.changes#>'{to,extra_amount}')
  );
  return answer || jsonb_build_object(
    'flow_status',job.flow_status,'request_mode',job.request_mode,'contact_window',intake.contact_window,
    'initial_total',intake.initial_total,'total_amount',case when not price_pending then job.total_amount end,'payment_status',job.payment_status,
    'provider_name',professional.name,'provider_photo',case when professional.avatar ~ '^https://' then professional.avatar end,
    'price_pending',price_pending,
    'approved_extras',greatest(job.extra_amount-job.included_extra,0),
    'pending_extras',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'title',title,'detail',detail,'amount',amount,'has_photo',exists(select from market_private.extra_photos p where p.extra_id=market_activity.id)) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='extra' and state='pendiente'),
    'timeline',(select coalesce(jsonb_agg(jsonb_build_object('state',title,'at',created_at) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='evento'));
end $$;
commit;
begin;

create function market_private.schedule_visit(target uuid, starts timestamptz, expected_update timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare
  job public.orders;
  item public.services;
  assigned public.providers;
  ends timestamptz;
  label text;
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then
    raise exception 'access_denied';
  end if;
  perform pg_advisory_xact_lock(603051,1);
  select * into job from public.orders where id=target for update;
  if not found then raise exception 'order_not_found'; end if;
  if expected_update is null or expected_update is distinct from job.updated_at then
    raise exception 'order_changed';
  end if;
  if job.is_emergency or job.status not in ('nuevo','confirmado') or job.payment_status<>'pendiente' then
    raise exception 'invalid_transition';
  end if;
  select * into item from public.services where id=job.service;
  select * into assigned from public.providers where id=job.provider_id;
  if assigned.id is null or assigned.profile_id is null
    or ((assigned.is_demo or lower(assigned.name) like 'equipo demo %') and
        not exists(select 1 from market_private.demo_actors where profile_id=auth.uid())) then
    raise exception 'provider_unavailable';
  end if;
  if starts is not null and starts is not distinct from job.scheduled_at then return; end if;
  select slot_end_at into ends
  from market_private.slot_options((starts at time zone 'America/Guayaquil')::date,item.duration_minutes)
  where slot_at=starts;
  if ends is null or not exists (
    select 1 from market_private.candidates(item,job.zone_id,job.lat,job.lng,starts,ends,false,job.id) c
    where c.provider_id=assigned.id
  ) then raise exception 'slot_unavailable'; end if;
  label := case when job.scheduled_at is null then 'Cita programada' else 'Cita reprogramada' end;
  update public.orders set scheduled_at=starts,scheduled_end_at=ends,updated_at=clock_timestamp()
    where id=job.id;
  insert into public.market_activity(kind,owner_id,order_id,title,data)
    values('evento',auth.uid(),job.id,label,jsonb_build_object('previous_start',job.scheduled_at,'start',starts,'end',ends));
  insert into public.market_activity(kind,recipient_id,order_id,title,detail)
    select 'notificacion',recipient,job.id,label,job.ref
    from (select distinct unnest(array[job.user_id,assigned.profile_id])) recipients(recipient)
    where recipient is not null;
exception when exclusion_violation then raise exception 'slot_unavailable';
end $$;

create function public.market_schedule_visit(p_order_id uuid,p_start timestamptz,p_updated_at timestamptz)
returns void language sql set search_path='' as $$
  select market_private.schedule_visit(p_order_id,p_start,p_updated_at)
$$;
revoke execute on function public.market_schedule_visit(uuid,timestamptz,timestamptz),
  market_private.schedule_visit(uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.market_schedule_visit(uuid,timestamptz,timestamptz),
  market_private.schedule_visit(uuid,timestamptz,timestamptz) to authenticated;

create function market_private.check_appointment_reassignment()
returns trigger language plpgsql security definer set search_path='' as $$
declare item public.services;
begin
  if new.scheduled_at > now() and new.branch is null and new.status<>'cancelado'
    and market_private.current_role() in ('staff','admin') then
    select * into item from public.services where id=new.service;
    if not exists (
      select from market_private.candidates(item,new.zone_id,new.lat,new.lng,new.scheduled_at,new.scheduled_end_at,false,new.id) c
      where c.provider_id=new.provider_id
    ) then raise exception 'provider_unavailable'; end if;
  end if;
  return new;
end $$;
revoke execute on function market_private.check_appointment_reassignment() from public,anon,authenticated;
create trigger orders_check_appointment_reassignment before update of provider_id on public.orders
  for each row when (old.provider_id is distinct from new.provider_id)
  execute function market_private.check_appointment_reassignment();

notify pgrst,'reload schema';
commit;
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
