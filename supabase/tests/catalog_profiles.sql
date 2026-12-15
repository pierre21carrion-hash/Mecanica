begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('e8000000-0000-4000-8000-000000000001','catalog-admin@example.test','{}'),
 ('e8000000-0000-4000-8000-000000000002','catalog-client@example.test','{"full_name":"Cliente de prueba","phone":"0991234567"}');
update public.profiles set role='admin' where id='e8000000-0000-4000-8000-000000000001';
insert into public.providers(id,name,zone,category_id,base_rate,public_listing,is_demo,service_ids,phone,rating)
values
 ('e8000000-0000-4000-8000-000000000011','Profesional de prueba','La Carolina','plomeria',30,false,false,'{}','593991234567',5),
 ('e8000000-0000-4000-8000-000000000012','Profesional de prueba oculto','La Carolina','plomeria',30,false,false,'{plo-inspeccion}',null,null),
 ('e8000000-0000-4000-8000-000000000013','Profesional demo de prueba','La Carolina','plomeria',30,true,true,'{plo-inspeccion}',null,null),
 ('e8000000-0000-4000-8000-000000000014','Equipo demo anterior de prueba','La Carolina','plomeria',30,true,false,'{plo-inspeccion}',null,null),
 ('e8000000-0000-4000-8000-000000000015','Otro servicio de prueba','La Carolina','plomeria',30,true,false,'{plo_destape}',null,null);

set local role authenticated;
select set_config('request.jwt.claim.sub','e8000000-0000-4000-8000-000000000001',true);
update public.providers set public_listing=true,service_ids='{plo-inspeccion}',experience_years=7,
  public_references='Referencia autorizada de prueba',bio='Biografía de prueba',avatar='https://example.test/foto.jpg',
  experience_summary='Mantenimiento en edificios de prueba'
where id='e8000000-0000-4000-8000-000000000011';
update public.services set included_work='Revisión de instalaciones',excluded_work='Compra de repuestos'
where id='plo-inspeccion';
do $$ begin
  begin
    update public.providers set service_ids='{ele_punto}' where id='e8000000-0000-4000-8000-000000000011';
    raise exception 'incompatible service accepted';
  exception when check_violation then null; end;
end $$;

select set_config('request.jwt.claim.sub','e8000000-0000-4000-8000-000000000002',true);
do $$
declare job jsonb;
begin
  update public.providers set bio='Edición de prueba sin permiso' where id='e8000000-0000-4000-8000-000000000011';
  if found then raise exception 'client wrote public biography'; end if;
  for i in 1..2 loop
    job:=public.market_create_order(jsonb_build_object('request_id',gen_random_uuid(),'service_id','plo-inspeccion',
      'request_mode','visita_tecnica','address','Dirección de prueba','zone_id','carolina','quoted_total',25,
      'details','{"instalacion":"Baño"}'::jsonb));
    perform set_config('test.catalog_order_'||i,job->>'ref',true);
  end loop;
end $$;
reset role;

update public.orders set provider_id='e8000000-0000-4000-8000-000000000011',status='completado',
  payment_status=case when ref=current_setting('test.catalog_order_1') then 'pagado_al_profesional' else 'pendiente' end
where ref in (current_setting('test.catalog_order_1'),current_setting('test.catalog_order_2'));
insert into public.market_activity(kind,owner_id,order_id,provider_id,state,title,detail,amount,data)
select 'resena',user_id,id,provider_id,'publicado','Reseña de prueba',case when payment_status='pendiente' then 'Sin pago' else 'Con pago' end,
  case when payment_status='pendiente' then 1 else 4 end,'{"direction":"provider"}'
from public.orders where ref in (current_setting('test.catalog_order_1'),current_setting('test.catalog_order_2'));

set local role anon;
do $$
declare
  visible jsonb:=public.market_service_directory('plo-inspeccion');
  card jsonb;
  team jsonb:=public.market_group_directory(array['plomeria'],array['plo-inspeccion']);
  page jsonb:=public.market_directory(p_provider=>'e8000000-0000-4000-8000-000000000011');
begin
  select entry into strict card from jsonb_array_elements(visible) entry
    where entry->>'id' like 'e8000000-%';
  if card->>'id' <> 'e8000000-0000-4000-8000-000000000011'
    or card->>'bio'<>'Biografía de prueba' or card->>'experience_years'<>'7'
    or card->>'experience_summary' is distinct from 'Mantenimiento en edificios de prueba'
    or card->>'public_references'<>'Referencia autorizada de prueba'
    or card->>'avatar'<>'https://example.test/foto.jpg'
    or (card->>'rating')::numeric is distinct from 4::numeric or card->>'review_count'<>'1'
    or card ?| array['phone','whatsapp','profile_id','base_rate','commission_pct']
    or card->'reviews'<>'[]'::jsonb
    or page#>>'{0,reviews,0,detail}' is distinct from 'Con pago'
    or jsonb_array_length(page#>'{0,reviews}')<>1
    or public.market_directory(p_provider=>'e8000000-0000-4000-8000-000000000012')<>'[]'::jsonb
    or (select count(*) from jsonb_array_elements(team) e where e->>'id' like 'e8000000-%')<>2
    or (select count(*) from jsonb_array_elements(public.market_group_directory('{}','{plo-inspeccion}')) e
        where e->>'id' like 'e8000000-%')<>1
    or exists(select from jsonb_array_elements(public.market_group_directory('{electricidad}','{}')) e
        where e->>'id' like 'e8000000-%')
    or not exists (select from public.services where id='plo-inspeccion' and included_work='Revisión de instalaciones')
  then raise exception 'incorrect public profile'; end if;
end $$;
reset role;
rollback;
