-- Use a disposable Supabase/PostgreSQL test database. Fixtures and assertions are rolled back.
begin;

do $$
declare
  price jsonb := market_private.breakdown(100,12.50,18);
begin
  if price <> '{"base_amount":100,"extra_amount":12.50,"subtotal_amount":112.50,
                "platform_fee_pct":18,"platform_fee_amount":20.25,"provider_payout_amount":92.25,"total_amount":112.50}'::jsonb then
    raise exception 'Incorrect standard breakdown: %', price;
  end if;
  if (market_private.breakdown(0.05,0,50)->>'platform_fee_amount')::numeric <> 0.03
     or (market_private.breakdown(100,0,0)->>'provider_payout_amount')::numeric <> 100
     or (market_private.breakdown(100,0,100)->>'provider_payout_amount')::numeric <> 0 then
    raise exception 'Incorrect rounding or percentage boundary';
  end if;
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'orders') then
    raise exception 'Missing Realtime publication for orders';
  end if;
end $$;

insert into auth.users (id,email,raw_user_meta_data) values
  ('10000000-0000-4000-8000-000000000001','client-market-test@example.test','{"full_name":"Cliente de prueba","phone":"0987654321","role":"admin"}'),
  ('10000000-0000-4000-8000-000000000002','client2-market-test@example.test','{"full_name":"Otra persona","phone":"0987654322"}'),
  ('10000000-0000-4000-8000-000000000003','staff-market-test@example.test','{}'),
  ('10000000-0000-4000-8000-000000000004','admin-market-test@example.test','{}'),
  ('10000000-0000-4000-8000-000000000005','provider-market-test@example.test','{}');

update public.profiles set role = 'staff' where id = '10000000-0000-4000-8000-000000000003';
update public.profiles set role = 'admin' where id = '10000000-0000-4000-8000-000000000004';
update public.profiles set role = 'provider' where id = '10000000-0000-4000-8000-000000000005';

insert into public.categories (id,name,commission_pct,questions) values
  ('prueba_market','Oficio de prueba',12.5,'[{"key":"ambiente","type":"select","label":"Ambiente","required":true,"options":["Patio","Casa"]}]'),
  ('prueba_otro','Oficio de reserva',null,'[]'),
  ('prueba_inactivo','Oficio desactivado',null,'[]');
update public.categories set active = false where id = 'prueba_inactivo';

insert into public.services (id,category_id,name,mode,unit,base_price,extra_fee,duration_minutes,commission_pct) values
  ('market_test_urg','prueba_market','Visita urgente','emergencia','emergencia_base',50,7.25,60,20),
  ('market_test_book','prueba_market','Visita programada','agendado','por_hora',40,5,120,null),
  ('market_test_other','prueba_otro','Otra profesión','agendado','fijo',50,0,60,null),
  ('market_test_hidden','prueba_inactivo','Servicio visibilidad','agendado','fijo',50,0,60,null);

insert into public.providers (id,profile_id,name,category_id,zone,base_rate,commission_pct) values
  ('10000000-0000-4000-8000-000000000011','10000000-0000-4000-8000-000000000005','Profesional de prueba','prueba_market','Quito norte',27,25),
  ('10000000-0000-4000-8000-000000000012',null,'Profesional alterno','prueba_otro','Quito sur',25,null);

set local role anon;
do $$
declare
  auth_user uuid := auth.uid();
  emergency jsonb := '{
    "service_id":"market_test_urg",
    "request_id":"10000000-0000-4000-8000-000000000020",
    "address":"Dirección de prueba, Quito",
    "guest_name":"Contacto de prueba","guest_phone":"0987654320",
    "details":{"ambiente":"Patio"},"lat":-0.22,"lng":-78.51,"quoted_total":57.25
  }';
  result jsonb;
  tracked jsonb;
begin
  if auth_user is not null or not exists (select 1 from public.categories where id='prueba_market')
     or exists (select 1 from public.services where id='market_test_hidden') then
    raise exception 'Incorrect anonymous catalog visibility';
  end if;
  if (public.market_quote('market_test_urg')->>'platform_fee_pct')::numeric <> 20
     or (public.market_quote('market_test_other')->>'platform_fee_pct')::numeric <> 18 then
    raise exception 'Incorrect catalog override or global rate';
  end if;
  begin
    perform public.market_create_order(emergency || '{"base_amount":0}');
    raise exception 'Unknown financial field unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm <> 'validation_failed' then raise; end if;
  end;
  begin
    perform public.market_create_order(emergency || '{"quoted_total":57}');
    raise exception 'A stale quote unexpectedly passed';
  exception when raise_exception then
    if sqlerrm <> 'quote_changed' then raise; end if;
  end;
  begin
    perform public.market_create_order(emergency || '{"details":{"ambiente":"Otro"}}');
    raise exception 'An unsupported response unexpectedly passed';
  exception when raise_exception then
    if sqlerrm <> 'validation_failed' then raise; end if;
  end;
  begin
    perform public.market_create_order(emergency || '{"guest_phone":null}');
    raise exception 'Missing guest contact unexpectedly passed';
  exception when raise_exception then
    if sqlerrm <> 'invalid_contact' then raise; end if;
  end;
  begin
    perform public.market_create_order(emergency || '{"service_id":"market_test_book"}');
    raise exception 'Anonymous booking unexpectedly passed';
  exception when raise_exception then
    if sqlerrm <> 'login_required' then raise; end if;
  end;
  begin
    perform count(*) from public.orders;
    raise exception 'Anonymous order read unexpectedly passed';
  exception when insufficient_privilege then null;
  end;
  result := public.market_create_order(emergency);
  if result->>'status' <> 'nuevo' or result->>'payment_status' <> 'pendiente'
     or (result->>'platform_fee_amount')::numeric <> 11.45
     or (result->>'provider_payout_amount')::numeric <> 45.80 then raise exception 'Incorrect guest order'; end if;
  if public.market_create_order(emergency)->>'ref' is distinct from result->>'ref' then
    raise exception 'Retry created a second order';
  end if;
  tracked := public.market_track_order(result->>'ref',(result->>'tracking_token')::uuid);
  if tracked->>'ref' is distinct from result->>'ref'
     or tracked ? 'address' or tracked ? 'guest_phone'
     or public.market_track_order(result->>'ref',gen_random_uuid()) is not null then
    raise exception 'Incorrect token-based tracking access';
  end if;
  perform set_config('market_test.guest_ref',result->>'ref',true);
  perform public.market_create_order(emergency || jsonb_build_object('request_id',gen_random_uuid()));
  perform public.market_create_order(emergency || jsonb_build_object('request_id',gen_random_uuid(),'guest_phone','+593 98 765 4320'));
  begin
    perform public.market_create_order(emergency || jsonb_build_object('request_id',gen_random_uuid()));
    raise exception 'Guest rate limit did not apply';
  exception when raise_exception then
    if sqlerrm <> 'rate_limited' then raise; end if;
  end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$
declare
  appointment_day date := (now() at time zone 'America/Guayaquil')::date + 1;
  first_slot timestamptz;
  mine public.orders%rowtype;
  booking jsonb;
  result jsonb;
  other_order jsonb;
begin
  if extract(isodow from appointment_day) = 7 then appointment_day := appointment_day + 1; end if;
  select slot_at into strict first_slot from public.taken_slots('market_test_book',appointment_day)
    where available order by slot_at limit 1;
  if (select role from public.profiles where id=auth.uid()) <> 'client' then
    raise exception 'Mutable auth metadata elevated a client';
  end if;
  begin
    update public.profiles set role = 'admin' where id=auth.uid();
    raise exception 'Client could elevate own role';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.orders (ref,status,address) values ('BYPASS','nuevo','Quito');
    raise exception 'Direct order insert unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  if exists (select 1 from public.orders where ref=current_setting('market_test.guest_ref')) then
    raise exception 'Client sees guest order';
  end if;
  booking := jsonb_build_object('service_id','market_test_book','request_id',gen_random_uuid(),
    'address','Quito, patio de prueba','details','{"ambiente":"Casa"}'::jsonb,
    'scheduled_at', first_slot, 'quoted_total',45,
    'guest_name','Contacto de la cita','guest_phone','0987654329');
  result := public.market_create_order(booking);
  if result->>'tracking_token' is not null or (result->>'platform_fee_pct')::numeric <> 25
     or (result->>'total_amount')::numeric <> 45
     or (public.market_quote('market_test_book')->>'platform_fee_pct')::numeric <> 12.5 then
    raise exception 'Incorrect provider override, customer total or category override';
  end if;
  select * into strict mine from public.orders where ref=result->>'ref';
  if mine.contact_name <> 'Contacto de la cita' or mine.contact_phone <> '593987654329'
     or mine.guest_name is not null or mine.provider_id <> '10000000-0000-4000-8000-000000000011' then
    raise exception 'Incorrect authenticated snapshots or assignment';
  end if;
  if exists (select 1 from public.taken_slots('market_test_book',appointment_day)
    where slot_at in (first_slot,first_slot + interval '90 minutes') and available) then
    raise exception 'Overlapping slots are still offered';
  end if;
  begin
    perform public.market_create_order(booking || jsonb_build_object('request_id',gen_random_uuid(),
      'scheduled_at', first_slot + interval '90 minutes'));
    raise exception 'Overlap unexpectedly booked';
  exception when raise_exception then
    if sqlerrm <> 'slot_unavailable' then raise; end if;
  end;
  other_order := public.market_create_order(booking || jsonb_build_object('service_id','market_test_other',
    'request_id',gen_random_uuid(),'details','{}'::jsonb,'quoted_total',50));
  if other_order->>'ref' is null then raise exception 'Unrelated provider could not book concurrently'; end if;
  begin
    perform public.market_update_order(mine.id,'{"base_amount":0}');
    raise exception 'Client edited own order finances';
  exception when insufficient_privilege then null;
  end;
  perform set_config('market_test.owned_order',mine.id::text,true);
  perform set_config('market_test.slot_first',first_slot::text,true);
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
set local role authenticated;
do $$
begin
  if exists (select 1 from public.orders where id=current_setting('market_test.owned_order')::uuid) then
    raise exception 'Client sees another account order';
  end if;
  begin
    perform public.market_cancel_order(current_setting('market_test.owned_order')::uuid);
    raise exception 'Client canceled another account order';
  exception when raise_exception then
    if sqlerrm <> 'order_not_found' then raise; end if;
  end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000005',true);
set local role authenticated;
do $$
begin
  if not exists (select 1 from public.orders where id=current_setting('market_test.owned_order')::uuid)
     or exists (select 1 from public.orders where ref=current_setting('market_test.guest_ref')) then
    raise exception 'Incorrect assigned provider visibility';
  end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$
declare
  start_at timestamptz := current_setting('market_test.slot_first')::timestamptz;
begin
  perform public.market_cancel_order(current_setting('market_test.owned_order')::uuid);
  if public.market_cancel_order(current_setting('market_test.owned_order')::uuid)->>'status' <> 'cancelado' then
    raise exception 'Cancel was not safe to retry';
  end if;
  if not exists (select 1 from public.taken_slots('market_test_book',(start_at at time zone 'America/Guayaquil')::date)
    where slot_at=start_at and available) then raise exception 'Cancel did not free appointment'; end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
set local role authenticated;
do $$
declare
  guest public.orders%rowtype;
  result jsonb;
begin
  select * into strict guest from public.orders where ref=current_setting('market_test.guest_ref');
  begin
    insert into public.categories (id,name) values ('staff_cannot_write','Prohibido');
    raise exception 'Staff inserted into catalog';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.market_update_order(guest.id,jsonb_build_object('provider_id','10000000-0000-4000-8000-000000000012'));
    raise exception 'Staff assigned mismatched provider';
  exception when raise_exception then
    if sqlerrm <> 'provider_unavailable' then raise; end if;
  end;
  result := public.market_update_order(guest.id,jsonb_build_object(
    'provider_id','10000000-0000-4000-8000-000000000011','status','confirmado',
    'extra_amount',12.50,'updated_at',guest.updated_at));
  if (result->>'total_amount')::numeric <> 62.50 or (result->>'platform_fee_amount')::numeric <> 15.63 then
    raise exception 'Operational adjustment failed to recalculate consistently';
  end if;
  begin
    perform public.market_update_order(guest.id,jsonb_build_object('status','en_camino','updated_at',guest.updated_at));
    raise exception 'Operations accepted stale version';
  exception when raise_exception then
    if sqlerrm <> 'order_changed' then raise; end if;
  end;
  perform public.market_update_order(guest.id,'{"status":"completado","payment_status":"autorizado"}');
  begin
    perform public.market_update_order(guest.id,'{"payment_status":"pagado_al_profesional"}');
    raise exception 'Staff settled order payment';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.market_update_order(guest.id,'{"extra_amount":99}');
    raise exception 'Staff adjusted authorized payment';
  exception when raise_exception then
    if sqlerrm <> 'invalid_transition' then raise; end if;
  end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
set local role authenticated;
do $$
declare
  guest public.orders%rowtype;
  result jsonb;
begin
  select * into strict guest from public.orders where ref=current_setting('market_test.guest_ref');
  update public.categories set commission_pct=19 where id='prueba_market';
  update public.services set commission_pct=33 where id='market_test_urg';
  update public.providers set commission_pct=40 where id='10000000-0000-4000-8000-000000000011';
  result := public.market_update_order(guest.id,'{"payment_status":"pagado_al_profesional"}');
  if (result->>'platform_fee_pct')::numeric <> 25 or result->>'payment_status' <> 'pagado_al_profesional' then
    raise exception 'Stored financial snapshot changed or admin settlement failed';
  end if;
  perform public.market_update_order(guest.id,'{"payment_status":"reembolsado"}');
end $$;
reset role;

do $$
begin
  if (select count(*) from market_private.order_events where changes->'to'->>'payment_status' = 'pagado_al_profesional') < 1 then
    raise exception 'Missing operational audit event';
  end if;
end $$;

rollback;
select 'marketplace checks passed' as result;
