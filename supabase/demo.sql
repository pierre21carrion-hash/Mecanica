-- Executed by scripts/seed-demo.mjs against the local Supabase instance only.
begin;

do $$ begin
  if (select count(*) from auth.users where email in ('cliente@a-punto.test','profesional@a-punto.test',
    'alterno@a-punto.test','staff@a-punto.test','admin@a-punto.test'))<>5 then
    raise exception 'Crea primero las cuentas con npm run demo:seed.';
  end if;
end $$;

update public.profiles p set role=case
 when u.email='admin@a-punto.test' then 'admin' when u.email='staff@a-punto.test' then 'staff'
 when u.email in ('profesional@a-punto.test','alterno@a-punto.test') then 'provider' else 'client' end
from auth.users u where u.id=p.id and u.email in ('cliente@a-punto.test','profesional@a-punto.test',
  'alterno@a-punto.test','staff@a-punto.test','admin@a-punto.test');

insert into market_private.demo_actors(profile_id) select id from auth.users where email in
 ('cliente@a-punto.test','profesional@a-punto.test','alterno@a-punto.test','staff@a-punto.test','admin@a-punto.test') on conflict do nothing;

with people as (
  select c.id,c.name, row_number() over(order by c.id) place from public.categories c where c.active
), fixture as (
  select id,name,place from people
  union all values ('plomeria','Plomería',95), ('plomeria','Plomería',96), ('mecanica','Mecánica',97), ('arquitectura','Arquitectura',98)
), names as (
  select f.*,('00000000-d3a0-4000-8000-'||lpad(place::text,12,'0'))::uuid person_id,
    (array['Alba','Andrés','Bárbara','Camila','Diego','Elena','Felipe','Gabriela','Hugo','Inés','Jorge','Lucía','Maribel','Nicolás','Rocío','Santiago','Valeria'])[1+(place%17)]
    ||' '||(array['Viteri','Paredes','Cevallos','Vega','Salazar','Andrade','Guamán','Cruz','Mora','López','Reinoso'])[1+(place%11)] full_name,
    (array['carolina','cotocollao','centro','chillogallo','cumbaya','tumbaco','chillos','calderon','floresta','quitumbe'])[1+(place%10)] zone_id
  from fixture f
)
insert into public.providers(id,profile_id,name,category_id,secondary_category_ids,zone,coverage,base_rate,rating,status,online,bio,experience_years,is_demo,public_listing)
select n.person_id,u.id,n.full_name,n.id,case when place=95 then array['contratistas','electricidad','arquitectura'] else '{}'::text[] end,
  z.name, case when place in (95,96) then array['carolina','floresta','centro','cumbaya'] else array[z.id] end,
  25+(n.place%8)*5,4.4+(n.place%6)/10.0,'verificado',true,'Profesional de demostración en '||lower(n.name)||'. Atiende en Quito con cita previa.',
  3+(n.place%16),true,true
from names n join public.service_zones z on z.id=n.zone_id left join auth.users u on
  u.email=case n.place when 95 then 'profesional@a-punto.test' when 96 then 'alterno@a-punto.test' end
on conflict(id) do nothing;

with seed(position,step,legacy) as (values
 (1,'solicitado','nuevo'),(2,'buscando_profesional','nuevo'),(3,'propuestas_recibidas','nuevo'),(4,'asignado','confirmado'),
 (5,'aceptado','confirmado'),(6,'en_camino','en_camino'),(7,'en_sitio','en_proceso'),(8,'en_progreso','en_proceso'),
 (9,'pendiente_aprobacion_extras','en_proceso'),(10,'completado','completado'),(11,'calificado','completado'),
 (12,'cancelado','cancelado'),(13,'rechazado','cancelado'),(14,'expirado','cancelado'),(15,'en_disputa','completado')
)
insert into public.orders(ref,user_id,provider_id,status,flow_status,category_id,service,request_mode,zone_id,address,lat,lng,is_emergency,
  contact_name,contact_phone,base_amount,extra_amount,catalog_fee_pct,platform_fee_pct)
select 'DEMO-'||lpad(seed.position::text,3,'0'),u.id,
  case when position>=4 and position not in (12,13,14) then '00000000-d3a0-4000-8000-000000000095'::uuid end,
  seed.legacy,seed.step,'plomeria',case when position in (2,14) then 'plo_emergencia' else 'plo-inspeccion' end,
  case when position in (2,14) then 'emergencia' else 'visita_tecnica' end,'carolina','Av. República y Eloy Alfaro',-0.188,-78.484,
  position in (2,14),'Cliente de demostración','593990000001',30+position,0,18,18
from seed cross join auth.users u where u.email='cliente@a-punto.test'
on conflict (ref) where branch is null do nothing;

insert into public.market_activity(kind,owner_id,provider_id,state,title,detail,data,amount)
select 'resena',u.id,p.id,'publicado','Reseña de demostración','Llegó en el horario acordado y explicó el trabajo antes de comenzar.',
  '{"direction":"provider","demo":true}',p.rating
from public.providers p cross join auth.users u where p.is_demo and u.email='cliente@a-punto.test'
  and not exists(select 1 from public.market_activity a where a.kind='resena' and a.provider_id=p.id and a.data->>'demo'='true');

insert into public.market_activity(kind,order_id,owner_id,recipient_id,provider_id,state,title,detail,amount,expires_at)
select 'propuesta',o.id,p.profile_id,o.user_id,p.id,'pendiente',p.name,
  'Inspección, revisión de conexiones y diagnóstico de presión en sitio.',40 + (p.id::text like '%96')::integer * 8,now()+interval '48 hours'
from public.orders o cross join public.providers p where o.ref='DEMO-003' and p.id in
  ('00000000-d3a0-4000-8000-000000000095','00000000-d3a0-4000-8000-000000000096')
  and not exists(select 1 from public.market_activity a where a.order_id=o.id and a.kind='propuesta' and a.provider_id=p.id);

insert into public.market_activity(kind,order_id,owner_id,recipient_id,provider_id,state,title,detail,amount)
select 'extra',o.id,p.profile_id,o.user_id,p.id,'pendiente','Cambio de válvula','Incluye repuesto y prueba de presión.',18
from public.orders o join public.providers p on p.id=o.provider_id where o.ref='DEMO-009'
and not exists(select 1 from public.market_activity a where a.order_id=o.id and a.kind='extra');

commit;
