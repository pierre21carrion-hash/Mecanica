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
