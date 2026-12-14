begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('e6000000-0000-4000-8000-000000000001','guest-extra-provider@example.test','{}'),
 ('e6000000-0000-4000-8000-000000000002','guest-extra-other@example.test','{}');
update public.profiles set role='provider' where id in
 ('e6000000-0000-4000-8000-000000000001','e6000000-0000-4000-8000-000000000002');
insert into public.providers(id,profile_id,name,zone,category_id,base_rate)
values ('e6000000-0000-4000-8000-000000000011','e6000000-0000-4000-8000-000000000001','Profesional de prueba','La Carolina','plomeria',30),
 ('e6000000-0000-4000-8000-000000000012','e6000000-0000-4000-8000-000000000002','Profesional distinto de prueba','La Carolina','plomeria',30);

set local role anon;
do $$ declare result jsonb; begin
  result:=public.market_create_order(jsonb_build_object('request_id',gen_random_uuid(),'service_id','plo_emergencia',
    'address','Dirección de prueba','zone_id','carolina','guest_name','Invitado de prueba','guest_phone','0997766001',
    'details','{"instalacion":"Baño","llave":"Sí"}'::jsonb));
  perform set_config('test.extra_ref',result->>'ref',true);
  perform set_config('test.extra_token',result->>'tracking_token',true);
  perform set_config('test.initial_total',result->>'total_amount',true);
end $$;
reset role;
select set_config('test.extra_order',id::text,true) from public.orders where ref=current_setting('test.extra_ref');
update public.orders set provider_id='e6000000-0000-4000-8000-000000000011',flow_status='en_progreso',status='en_proceso'
where id=current_setting('test.extra_order')::uuid;

set local role authenticated;
select set_config('request.jwt.claim.sub','e6000000-0000-4000-8000-000000000001',true);
do $$ declare extra uuid; request uuid:=gen_random_uuid(); img text:='/9j/4P/Z'; begin
  begin
    perform public.market_propose_photo_extra(current_setting('test.extra_order')::uuid,gen_random_uuid(),'Una válvula','Material de prueba',6,null);
    raise exception 'accepted missing photo';
  exception when raise_exception then if sqlerrm<>'invalid_photo' then raise; end if; end;
  extra:=public.market_propose_photo_extra(current_setting('test.extra_order')::uuid,request,'Una válvula','Material de prueba',6,img);
  if public.market_propose_photo_extra(current_setting('test.extra_order')::uuid,request,'Una válvula','Material de prueba',6,img)<>extra then
    raise exception 'duplicate proposal';
  end if;
  perform set_config('test.extra_id',extra::text,true);
end $$;
select set_config('request.jwt.claim.sub','e6000000-0000-4000-8000-000000000002',true);
do $$ begin
  if public.market_read_extra_photo(current_setting('test.extra_id')::uuid) is not null then raise exception 'extra photo exposed'; end if;
  begin
    perform public.market_propose_photo_extra(current_setting('test.extra_order')::uuid,gen_random_uuid(),'Una válvula','Material de prueba',6,'/9j/4P/Z');
    raise exception 'other provider proposed extra';
  exception when insufficient_privilege then null; end;
end $$;

reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
do $$
declare ref text:=current_setting('test.extra_ref'); token uuid:=current_setting('test.extra_token')::uuid;
  extra uuid:=current_setting('test.extra_id')::uuid; initial numeric:=current_setting('test.initial_total')::numeric;
  info jsonb;
begin
  info:=public.market_track_order(ref,token);
  if (info->>'total_amount')::numeric is distinct from initial
    or info#>>'{pending_extras,0,id}' is distinct from extra::text
    or info#>>'{pending_extras,0,has_photo}' is distinct from 'true' then raise exception 'bad extras projection'; end if;
  if public.market_read_extra_photo(extra,ref,gen_random_uuid()) is not null
    or public.market_read_extra_photo(extra,'QT-OTHER',token) is not null
    or public.market_read_extra_photo(extra,ref,token) is distinct from '/9j/4P/Z' then raise exception 'bad photo scope'; end if;
  begin
    perform public.market_resolve_guest_extra(ref,gen_random_uuid(),extra,6,'aceptado');
    raise exception 'wrong token accepted';
  exception when insufficient_privilege then null; end;
  begin
    perform public.market_resolve_guest_extra(ref,token,gen_random_uuid(),6,'aceptado');
    raise exception 'unrelated extra accepted';
  exception when insufficient_privilege then null; end;
  begin
    perform public.market_resolve_guest_extra(ref,token,extra,1,'aceptado');
    raise exception 'changed price accepted';
  exception when raise_exception then if sqlerrm<>'quote_changed' then raise; end if; end;
  if (public.market_resolve_guest_extra(ref,token,extra,6,'rechazado')->>'total_amount')::numeric is distinct from initial then
    raise exception 'rejected extra changed the total';
  end if;
  begin
    perform public.market_resolve_guest_extra(ref,token,extra,6,'aceptado');
    raise exception 'rejected decision overwritten';
  exception when raise_exception then if sqlerrm<>'order_changed' then raise; end if; end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','e6000000-0000-4000-8000-000000000001',true);
select set_config('test.extra_id',public.market_propose_photo_extra(current_setting('test.extra_order')::uuid,
  gen_random_uuid(),'Otra válvula','Material de prueba',8,'/9j/4P/Z')::text,true);
reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
do $$ declare ref text:=current_setting('test.extra_ref'); token uuid:=current_setting('test.extra_token')::uuid;
  extra uuid:=current_setting('test.extra_id')::uuid; initial numeric:=current_setting('test.initial_total')::numeric;
begin
  for attempt in 1..2 loop
    if (public.market_resolve_guest_extra(ref,token,extra,8,'aceptado')->>'total_amount')::numeric is distinct from initial+8
      then raise exception 'extra was not added exactly once'; end if;
  end loop;
end $$;
reset role;
do $$ begin
  if not exists(select from public.market_activity where id=current_setting('test.extra_id')::uuid
    and data->>'decided_by'='guest' and data->>'decided_at' is not null)
    then raise exception 'extra approval has no audit'; end if;
end $$;
rollback;
