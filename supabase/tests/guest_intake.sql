begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('b0000000-0000-4000-8000-000000000001','guest-intake-provider@example.test','{}'),
 ('b0000000-0000-4000-8000-000000000002','guest-intake-staff@example.test','{}'),
 ('b0000000-0000-4000-8000-000000000003','guest-intake-customer@example.test','{}');
update public.profiles set role='provider' where id='b0000000-0000-4000-8000-000000000001';
update public.profiles set role='staff' where id='b0000000-0000-4000-8000-000000000002';
insert into public.providers (id,profile_id,name,category_id,zone,base_rate,online,weekly_days,opens_at,closes_at)
 values ('b0000000-0000-4000-8000-000000000011','b0000000-0000-4000-8000-000000000001','Profesional de prueba','plomeria','La Carolina',
   30,true,array[1,2,3,4,5,6,7]::smallint[],'00:00','23:59');

select set_config('test.guest_slot', (
  select min(slot_at)::text from generate_series(1,7) day
  cross join lateral market_private.slot_options((now() at time zone 'America/Guayaquil')::date+day,60)
),true);

set local role anon;
do $$
declare
  input jsonb := '{"zone_id":"carolina","address":"Dirección privada de prueba","guest_name":"Invitado de prueba","guest_phone":"0991234545"}';
  quote jsonb; booking jsonb; urgency jsonb; status jsonb; request jsonb;
  image_fixture text := encode(decode('ffd8ffe0ffd9','hex'),'base64');
begin
  urgency := public.market_submit_intake(input || jsonb_build_object('request_id',gen_random_uuid(),
    'request_mode','emergencia','service_id','plo_emergencia','quoted_total',
    (public.market_price_preview('plo_emergencia')->>'total_amount')::numeric,
    'details','{"instalacion":"Baño","llave":"Sí"}'::jsonb),'manana',null);
  if urgency->>'tracking_token' is null then raise exception 'missing emergency tracking token'; end if;

  booking := public.market_submit_intake(input || jsonb_build_object('request_id',gen_random_uuid(),
    'request_mode','agendado','service_id','plo_instalacion','provider_id','b0000000-0000-4000-8000-000000000011',
    'scheduled_at',to_char(current_setting('test.guest_slot')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'quoted_total',30,'details','{"instalacion":"Baño"}'::jsonb),null,null);
  status := public.market_track_order(booking->>'ref',(booking->>'tracking_token')::uuid);
  if status->>'provider_name' <> 'Profesional de prueba' or status->>'scheduled_at' is null
     or (status->>'initial_total')::numeric <> 30 then raise exception 'guest slot or price snapshot missing'; end if;

  request := input || jsonb_build_object('request_id',gen_random_uuid(),'request_mode','cotizacion',
    'service_id','limpieza-3','details','{"alcance":"Dos habitaciones","notes":"Limpieza posterior a mudanza"}'::jsonb);
  begin
    perform public.market_submit_intake(request,'tarde',null);
    raise exception 'accepted quote without photo';
  exception when raise_exception then if sqlerrm <> 'photo_required' then raise; end if; end;
  begin
    perform public.market_submit_intake(request,'tarde','cGxhbm8=');
    raise exception 'accepted non-JPEG';
  exception when raise_exception then if sqlerrm <> 'invalid_photo' then raise; end if; end;
  quote := public.market_submit_intake(request,'tarde',image_fixture);
  if (quote->>'photo_attached')::boolean is distinct from true or
     (public.market_submit_intake(request,'tarde',image_fixture)->>'ref') is distinct from quote->>'ref'
     then raise exception 'photo not atomic or duplicate order'; end if;
  if public.market_track_order(quote->>'ref',(booking->>'tracking_token')::uuid) is not null
     or public.market_track_order(quote->>'ref',gen_random_uuid()) is not null then raise exception 'tracking exposed'; end if;
  status := public.market_track_order(quote->>'ref',(quote->>'tracking_token')::uuid);
  if status is null or status->>'price_pending' <> 'true' or status->>'total_amount' is not null
     or status->>'contact_window' <> 'tarde' or status ?| array['photo','guest_phone','address','tracking_token']
     then raise exception 'unexpected tracking response'; end if;
  perform set_config('test.quote_ref',quote->>'ref',true);
  perform set_config('test.quote_token',quote->>'tracking_token',true);
end $$;
reset role;

select set_config('test.quote_id',(select id::text from public.orders where ref=current_setting('test.quote_ref')),true);
set local role authenticated;
select set_config('request.jwt.claim.sub','b0000000-0000-4000-8000-000000000003',true);
do $$ begin
  if public.market_staff_intake(current_setting('test.quote_id')::uuid) is not null
    or exists(select from public.orders where id=current_setting('test.quote_id')::uuid)
    then raise exception 'photo or order visible to other account'; end if;
end $$;
select set_config('request.jwt.claim.sub','b0000000-0000-4000-8000-000000000002',true);
do $$ declare info jsonb; begin
  info := public.market_staff_intake(current_setting('test.quote_id')::uuid);
  if info->>'photo' is null or info->>'contact_window' <> 'tarde' then raise exception 'staff intake missing'; end if;
end $$;
reset role;
rollback;
