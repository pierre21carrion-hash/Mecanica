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
