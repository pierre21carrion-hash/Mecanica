-- Fase 2: ejecutar solo DESPUÉS de desplegar el nuevo api/orders.mjs en Vercel.
-- El endpoint usa la clave de servicio en Vercel; el navegador ya no puede insertar pedidos directo.
begin;

alter table public.orders validate constraint orders_address_check;
alter table public.orders validate constraint orders_price_check;
alter table public.orders validate constraint orders_requester_check;

create or replace function public.guard_order_update()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if public.my_role() in ('staff','admin') then
    if new.id is distinct from old.id
       or new.ref is distinct from old.ref
       or new.user_id is distinct from old.user_id
       or new.guest_name is distinct from old.guest_name
       or new.guest_phone is distinct from old.guest_phone
       or new.branch is distinct from old.branch
       or new.service is distinct from old.service
       or new.details is distinct from old.details
       or new.address is distinct from old.address
       or new.lat is distinct from old.lat
       or new.lng is distinct from old.lng
       or new.scheduled_at is distinct from old.scheduled_at
       or new.created_at is distinct from old.created_at then
      raise exception 'only status and final price can be updated';
    end if;
    return new;
  end if;

  if auth.uid()=old.user_id and old.status='nuevo' and new.status='cancelado'
     and new.id is not distinct from old.id
     and new.ref is not distinct from old.ref
     and new.user_id is not distinct from old.user_id
     and new.guest_name is not distinct from old.guest_name
     and new.guest_phone is not distinct from old.guest_phone
     and new.branch is not distinct from old.branch
     and new.service is not distinct from old.service
     and new.details is not distinct from old.details
     and new.address is not distinct from old.address
     and new.lat is not distinct from old.lat
     and new.lng is not distinct from old.lng
     and new.scheduled_at is not distinct from old.scheduled_at
     and new.price is not distinct from old.price
     and new.created_at is not distinct from old.created_at then
    return new;
  end if;

  raise exception 'forbidden order update';
end $$;

drop trigger if exists orders_guard_update on public.orders;
create trigger orders_guard_update before update on public.orders
  for each row execute function public.guard_order_update();

drop policy if exists o_ins on public.orders;
create policy o_ins on public.orders for insert with check (false);

commit;
