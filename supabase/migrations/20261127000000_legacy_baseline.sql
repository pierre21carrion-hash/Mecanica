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
