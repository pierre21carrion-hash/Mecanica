begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('a0000000-0000-4000-8000-000000000001','buyer-workflow@example.test','{"full_name":"Cliente de prueba","phone":"0991234567"}'),
 ('a0000000-0000-4000-8000-000000000002','provider-workflow@example.test','{}'),
 ('a0000000-0000-4000-8000-000000000003','admin-workflow@example.test','{}'),
 ('a0000000-0000-4000-8000-000000000004','other-workflow@example.test','{}');
update public.profiles set role='provider' where id='a0000000-0000-4000-8000-000000000002';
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
do $$ declare result jsonb; req uuid:=gen_random_uuid(); order_key uuid:=current_setting('test.order')::uuid; begin
  if not exists(select 1 from jsonb_array_elements(public.market_opportunities()) item where item->>'id'=order_key::text) then raise exception 'matching'; end if;
  result:=public.market_action('cotizar',order_key,'{"amount":35,"detail":"Incluye inspección de presión"}',req);
  if result is distinct from public.market_action('cotizar',order_key,'{"amount":35,"detail":"Incluye inspección de presión"}',req)
    then raise exception 'idempotency'; end if;
  perform set_config('test.quote',result->>'id',true);
end $$;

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
select 'extended marketplace checks passed' as result;
rollback;
