begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('e7000000-0000-4000-8000-000000000001','calendar-staff@example.test','{}'),
 ('e7000000-0000-4000-8000-000000000002','calendar-provider@example.test','{}'),
 ('e7000000-0000-4000-8000-000000000003','calendar-client@example.test','{}');
update public.profiles set role='staff' where id='e7000000-0000-4000-8000-000000000001';
update public.profiles set role='provider' where id='e7000000-0000-4000-8000-000000000002';
insert into public.providers(id,profile_id,name,category_id,zone,base_rate,coverage,weekly_days,opens_at,closes_at)
values ('e7000000-0000-4000-8000-000000000012','e7000000-0000-4000-8000-000000000002',
  'Profesional de prueba','limpieza','La Carolina',30,array['carolina'],array[1,2,3,4,5,6]::smallint[],'08:00','18:30');

set local role anon;
do $$
declare
  input jsonb := '{"zone_id":"carolina","address":"Dirección de prueba","guest_name":"Invitado de prueba","guest_phone":"0991234545","request_mode":"cotizacion","service_id":"limpieza-3","details":{"alcance":"Dos habitaciones","notes":"Limpieza posterior a mudanza"}}';
  booking jsonb;
begin
  for i in 1..2 loop
    booking:=public.market_submit_intake(input || jsonb_build_object('request_id',gen_random_uuid()),'tarde','/9j/4P/Z');
    perform set_config('test.calendar_ref_'||i,booking->>'ref',true);
    perform set_config('test.calendar_token_'||i,booking->>'tracking_token',true);
  end loop;
  if has_function_privilege('anon','public.market_schedule_visit(uuid,timestamptz,timestamptz)','execute') then
    raise exception 'anonymous appointment permission';
  end if;
end $$;
reset role;

with slots as (
  select slot_at from public.services s cross join generate_series(1,12) d
  cross join lateral market_private.slot_options((now() at time zone 'America/Guayaquil')::date+d,s.duration_minutes)
  where s.id='limpieza-3'
)
select set_config('test.calendar_first',(select min(slot_at)::text from slots),true),
  set_config('test.calendar_next',(select min(slot_at)::text from slots
    where slot_at >= (select min(slot_at) + interval '1 day' from slots)),true);

set local role authenticated;
select set_config('request.jwt.claim.sub','e7000000-0000-4000-8000-000000000003',true);
do $$ begin
  if exists(select from public.orders where ref=current_setting('test.calendar_ref_1')) then
    raise exception 'client can read another appointment';
  end if;
  begin
    perform public.market_schedule_visit(gen_random_uuid(),now(),now());
    raise exception 'client managed appointment';
  exception when raise_exception then if sqlerrm<>'access_denied' then raise; end if; end;
end $$;

select set_config('request.jwt.claim.sub','e7000000-0000-4000-8000-000000000001',true);
do $$
declare
  first_job public.orders;
  second_job public.orders;
  professional uuid := 'e7000000-0000-4000-8000-000000000012';
  first_start timestamptz := current_setting('test.calendar_first')::timestamptz;
  next_start timestamptz := current_setting('test.calendar_next')::timestamptz;
begin
  select * into strict first_job from public.orders where ref=current_setting('test.calendar_ref_1');
  select * into strict second_job from public.orders where ref=current_setting('test.calendar_ref_2');
  if first_start is null or next_start is null then raise exception 'no fixture slots'; end if;
  perform public.market_update_order(first_job.id,jsonb_build_object('provider_id',professional));
  perform public.market_update_order(second_job.id,jsonb_build_object('provider_id',professional));
  select * into first_job from public.orders where id=first_job.id;
  select * into second_job from public.orders where id=second_job.id;
  perform public.market_schedule_visit(first_job.id,first_start,first_job.updated_at);
  begin
    perform public.market_schedule_visit(second_job.id,first_start,second_job.updated_at);
    raise exception 'booking overlapped';
  exception when raise_exception then if sqlerrm<>'slot_unavailable' then raise; end if; end;
  begin
    perform public.market_schedule_visit(first_job.id,next_start,first_job.updated_at);
    raise exception 'stale update succeeded';
  exception when raise_exception then if sqlerrm<>'order_changed' then raise; end if; end;
  select * into first_job from public.orders where id=first_job.id;
  perform public.market_schedule_visit(first_job.id,next_start,first_job.updated_at);
  perform set_config('test.calendar_start',next_start::text,true);
end $$;

select set_config('request.jwt.claim.sub','e7000000-0000-4000-8000-000000000002',true);
do $$ begin
  if not exists(select from public.orders where ref=current_setting('test.calendar_ref_1')
      and scheduled_at=current_setting('test.calendar_start')::timestamptz)
    or not exists(select from public.market_activity where kind='notificacion' and title='Cita reprogramada'
      and recipient_id=auth.uid()) then raise exception 'professional appointment or notification missing'; end if;
end $$;
reset role;

set local role anon;
do $$ declare status jsonb; begin
  status:=public.market_track_order(current_setting('test.calendar_ref_1'),current_setting('test.calendar_token_1')::uuid);
  if (status->>'scheduled_at')::timestamptz is distinct from current_setting('test.calendar_start')::timestamptz then
    raise exception 'guest cannot see rescheduled appointment';
  end if;
end $$;
reset role;
rollback;
