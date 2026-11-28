-- Fase 1: ejecutar primero en Supabase SQL Editor.
-- Es aditiva y mantiene la versión actual funcionando mientras se despliega Vercel.
begin;

alter table public.orders add column if not exists guest_name text;
alter table public.orders add column if not exists guest_phone text;
alter table public.orders alter column user_id drop not null;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='orders_address_check') then
    alter table public.orders add constraint orders_address_check
      check (char_length(btrim(address)) between 3 and 500) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='orders_price_check') then
    alter table public.orders add constraint orders_price_check
      check (price is null or price >= 0) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='orders_requester_check') then
    alter table public.orders add constraint orders_requester_check check (
      (branch='emer' and service is null and scheduled_at is null and (
        (user_id is not null and guest_name is null and guest_phone is null) or
        (user_id is null and char_length(btrim(coalesce(guest_name,''))) between 2 and 100
                         and char_length(btrim(coalesce(guest_phone,''))) between 7 and 24)
      )) or
      (branch in ('det','mec') and user_id is not null and guest_name is null
       and guest_phone is null and service is not null and scheduled_at is not null)
    ) not valid;
  end if;
end $$;

create index if not exists orders_user_created_idx on public.orders(user_id, created_at desc);
create index if not exists orders_staff_queue_idx on public.orders(status, scheduled_at) where status not in ('completado','cancelado');

create or replace function public.my_role()
returns text language sql security definer stable set search_path=public as $$
  select role from public.profiles where id=auth.uid()
$$;

create or replace function public.taken_slots(a timestamptz,b timestamptz)
returns setof timestamptz language plpgsql security definer stable set search_path=public as $$
begin
  if b <= a or b-a > interval '1 day' then raise exception 'invalid time range'; end if;
  return query select scheduled_at from public.orders
    where scheduled_at>=a and scheduled_at<b and status<>'cancelado';
end $$;

grant execute on function public.taken_slots(timestamptz,timestamptz) to anon, authenticated;

drop policy if exists o_ins on public.orders;
create policy o_ins on public.orders for insert with check (
  status='nuevo' and (
    user_id=auth.uid() or
    (auth.uid() is null and branch='emer' and user_id is null
     and char_length(btrim(coalesce(guest_name,''))) between 2 and 100
     and char_length(btrim(coalesce(guest_phone,''))) between 7 and 24)
  )
);

commit;

-- Validación antes de la fase 2: ambas consultas deben devolver 0.
select count(*) as invalid_requesters from public.orders where
  not (
    (branch='emer' and service is null and scheduled_at is null and (
      (user_id is not null and guest_name is null and guest_phone is null) or
      (user_id is null and char_length(btrim(coalesce(guest_name,''))) between 2 and 100
                       and char_length(btrim(coalesce(guest_phone,''))) between 7 and 24)
    )) or
    (branch in ('det','mec') and user_id is not null and guest_name is null
     and guest_phone is null and service is not null and scheduled_at is not null)
  );
select count(*) as invalid_prices from public.orders where price is not null and price < 0;
