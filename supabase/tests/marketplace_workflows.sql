begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('a0000000-0000-4000-8000-000000000001','buyer-workflow@example.test','{"full_name":"Cliente de prueba","phone":"0991234567"}'),
 ('a0000000-0000-4000-8000-000000000002','provider-workflow@example.test','{}'),
 ('a0000000-0000-4000-8000-000000000003','admin-workflow@example.test','{}'),
 ('a0000000-0000-4000-8000-000000000004','other-workflow@example.test','{}'),
 ('a0000000-0000-4000-8000-000000000005','alternate-workflow@example.test','{}');
update public.profiles set role='provider' where id='a0000000-0000-4000-8000-000000000002';
update public.profiles set role='provider' where id='a0000000-0000-4000-8000-000000000005';
update public.profiles set role='admin' where id='a0000000-0000-4000-8000-000000000003';
insert into public.providers(id,profile_id,name,zone,category_id,base_rate,online,weekly_days,opens_at,closes_at)
 values('b0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000002','Proveedor de prueba','La Carolina','plomeria',30,true,array[1,2,3,4,5,6,7]::smallint[],'00:00','23:59');

set local role authenticated;
select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000003',true);
select public.market_action('cupon',null,'{"title":"PRUEBA50","amount":50}',gen_random_uuid());

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
do $$ declare result jsonb; order_key uuid; begin
  if (public.market_price_preview('plo-inspeccion','PRUEBA50')->>'total_amount')::numeric<>12.50 then raise exception 'coupon price'; end if;
  result:=public.market_create_order(jsonb_build_object('request_id',gen_random_uuid(),'service_id','plo-inspeccion',
    'request_mode','visita_tecnica','address','Av. República y Eloy Alfaro','zone_id','carolina','coupon','PRUEBA50','quoted_total',12.50,
    'details','{"instalacion":"Baño"}'::jsonb));
  select id into strict order_key from public.orders where ref=result->>'ref';
  perform set_config('test.order',order_key::text,true);
  if result->>'flow_status'<>'solicitado' then raise exception 'initial flow'; end if;
  begin
    perform public.market_action('estado',order_key,'{"state":"completado"}',gen_random_uuid());
    raise exception 'client controls the state';
  exception when raise_exception then if sqlerrm<>'access_denied' then raise; end if; end;
end $$;

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
do $$ declare order_key uuid:=current_setting('test.order')::uuid; begin
  if public.market_opportunities() <> '[]'::jsonb or exists(select from public.orders where id=order_key) then
    raise exception 'unassigned quote exposed';
  end if;
  begin
    perform public.market_action('cotizar',order_key,'{"amount":35,"detail":"Incluye inspección de presión"}',gen_random_uuid());
    raise exception 'unassigned quote accepted';
  exception when insufficient_privilege then null; end;
end $$;

-- A proposal recorded before the change remains actionable by its owner.
reset role;
with legacy as (
  insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount,expires_at)
    values ('propuesta','a0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000001',
      current_setting('test.order')::uuid,'b0000000-0000-4000-8000-000000000002','pendiente','Propuesta anterior de prueba',
      'Incluye inspección de presión',35,now()+interval '1 hour') returning id
) select set_config('test.quote',id::text,true) from legacy;
update public.orders set flow_status='propuestas_recibidas' where id=current_setting('test.order')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000004',true);
do $$ begin
  if exists(select 1 from public.market_activity where order_id=current_setting('test.order')::uuid) then raise exception 'activity exposed'; end if;
  begin
    perform public.market_action('elegir_propuesta',current_setting('test.order')::uuid,jsonb_build_object('entry_id',current_setting('test.quote')),gen_random_uuid());
    raise exception 'foreign acceptance';
  exception when raise_exception then if sqlerrm<>'access_denied' then raise; end if; end;
end $$;

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
select public.market_action('elegir_propuesta',current_setting('test.order')::uuid,jsonb_build_object('entry_id',current_setting('test.quote')),gen_random_uuid());

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
do $$ declare key uuid:=current_setting('test.order')::uuid; item text; result jsonb; begin
  foreach item in array array['en_camino','en_sitio','en_progreso'] loop
    perform public.market_action('estado',key,jsonb_build_object('state',item),gen_random_uuid());
  end loop;
  result:=public.market_action('extra',key,'{"title":"Válvula","amount":10}',gen_random_uuid());
  perform set_config('test.extra',result->>'id',true);
end $$;

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
do $$ begin
  if (select total_amount from public.orders where id=current_setting('test.order')::uuid) is distinct from 22.50::numeric then
    raise exception 'pending extra changed the total';
  end if;
end $$;
select public.market_action('resolver_extra',current_setting('test.order')::uuid,jsonb_build_object('entry_id',current_setting('test.extra'),'state','rechazado'),gen_random_uuid());
do $$ begin
  if (select total_amount from public.orders where id=current_setting('test.order')::uuid) is distinct from 22.50::numeric then
    raise exception 'rejected extra changed the total';
  end if;
end $$;
select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
select set_config('test.extra',public.market_action('extra',current_setting('test.order')::uuid,
  '{"title":"Válvula aprobada de prueba","amount":10}',gen_random_uuid())->>'id',true);

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
select public.market_action('resolver_extra',current_setting('test.order')::uuid,jsonb_build_object('entry_id',current_setting('test.extra'),'state','aceptado'),gen_random_uuid());
do $$ begin
  if not exists(select 1 from public.orders where id=current_setting('test.order')::uuid and total_amount=32.50 and platform_fee_amount=5.85
    and flow_status='en_progreso') then raise exception 'extra and fee snapshot'; end if;
end $$;

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
select public.market_action('estado',current_setting('test.order')::uuid,'{"state":"completado"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
select public.market_action('resena',current_setting('test.order')::uuid,'{"amount":5,"detail":"Puntual"}',gen_random_uuid());
do $$ begin
  if not exists(select 1 from public.orders where flow_status='calificado' and id=current_setting('test.order')::uuid) then raise exception 'review flow'; end if;
end $$;

reset role;
update public.providers set online=false where is_demo;
update market_private.settings set offer_batch=1;
insert into public.providers(id,profile_id,name,zone,category_id,base_rate,online,weekly_days,opens_at,closes_at)
 values('b0000000-0000-4000-8000-000000000005','a0000000-0000-4000-8000-000000000005','Segundo profesional de prueba','La Carolina','plomeria',30,true,array[1,2,3,4,5,6,7]::smallint[],'00:00','23:59');

set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare result jsonb; begin
  result:=public.market_create_order(jsonb_build_object('request_id',gen_random_uuid(),'service_id','plo_emergencia',
    'request_mode','emergencia','address','Av. Eloy Alfaro, Quito','zone_id','carolina','guest_name','Invitado de prueba',
    'guest_phone','0998887191','details','{"instalacion":"Baño","llave":"Sí"}'::jsonb));
  if result->>'flow_status'<>'buscando_profesional' then raise exception 'emergency initial state'; end if;
  perform set_config('test.emergency_ref',result->>'ref',true);
  perform set_config('test.emergency_token',result->>'tracking_token',true);
end $$;

reset role;
do $$ declare key uuid; first_offer public.market_activity; begin
  select id into strict key from public.orders where ref=current_setting('test.emergency_ref');
  select * into strict first_offer from public.market_activity where order_id=key and kind='oferta' and state='pendiente';
  update public.market_activity set expires_at=clock_timestamp()-interval '1 second' where id=first_offer.id;
  perform set_config('test.offer_order',key::text,true);
  perform set_config('test.first_offer',first_offer.id::text,true);
end $$;

set local role anon;
select public.market_track_order(current_setting('test.emergency_ref'),current_setting('test.emergency_token')::uuid)->>'flow_status';
reset role;
do $$ declare next_offer public.market_activity; begin
  select * into strict next_offer from public.market_activity where order_id=current_setting('test.offer_order')::uuid and kind='oferta' and state='pendiente';
  if next_offer.id=current_setting('test.first_offer')::uuid then raise exception 'offer did not rotate'; end if;
  perform set_config('test.second_offer',next_offer.id::text,true);
  perform set_config('test.second_actor',next_offer.recipient_id::text,true);
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('test.second_actor'),true);
select public.market_action('aceptar_oferta',current_setting('test.offer_order')::uuid,
  jsonb_build_object('entry_id',current_setting('test.second_offer')),gen_random_uuid());
do $$ begin
  if not exists(select 1 from public.orders where id=current_setting('test.offer_order')::uuid and flow_status='aceptado'
    and provider_id is not null) then raise exception 'offer acceptance'; end if;
end $$;

select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
select public.market_set_rate('plo_instalacion',36);
select set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
do $$ declare slot timestamptz; result jsonb; p uuid:='b0000000-0000-4000-8000-000000000002'; begin
  if (public.market_direct_price('plo_instalacion',p)->>'total_amount')::numeric<>36 then raise exception 'direct price'; end if;
  select min(x.slot_at) into slot from generate_series(1,7) d(n)
    cross join lateral public.market_available_slots('plo_instalacion',current_date+d.n,null,p) x where x.available;
  result:=public.market_create_order(jsonb_build_object('request_id',gen_random_uuid(),'request_mode','agendado',
    'service_id','plo_instalacion','provider_id',p,'quoted_total',36,'address','Quito test','scheduled_at',slot,
    'details','{"instalacion":"Baño"}'::jsonb));
  if (result->>'total_amount')::numeric<>36 then raise exception 'direct booking snapshot'; end if;
end $$;
reset role;
select 'extended marketplace checks passed' as result;
rollback;
