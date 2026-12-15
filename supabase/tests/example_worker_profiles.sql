begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('e9000000-0000-4000-8000-000000000001','clear-worker-admin@example.test','{}'),
 ('e9000000-0000-4000-8000-000000000002','clear-worker-staff@example.test','{}');
update public.profiles set role='admin' where id='e9000000-0000-4000-8000-000000000001';
update public.profiles set role='staff' where id='e9000000-0000-4000-8000-000000000002';
insert into public.providers(id,name,zone,category_id,phone,base_rate,public_listing,bio,experience_years,public_references,service_ids,avatar,experience_summary)
values ('e9000000-0000-4000-8000-000000000011','Profesional de prueba','La Carolina','plomeria','593990000001',
  20,true,'Bio de prueba',7,'Referencia de prueba','{plo-inspeccion}','https://example.test/foto.jpg','Trayectoria de prueba');
insert into market_private.catalog_example_workers(slug,name,bio,experience_years,public_references,example_score,service_ids)
values ('test-clear','Persona ficticia de prueba','Bio ficticia',3,'Referencia ficticia',4.5,'{ejemplo-prueba}');

set local role anon;
do $$ begin
  if has_function_privilege('anon','public.market_clear_worker_cards(text)','execute')
    or public.market_example_workers() <> '[]'::jsonb
    or public.market_example_workers('ejemplo-prueba')#>>'{0,example}' is distinct from 'true'
    or jsonb_array_length(public.market_service_directory('ejemplo-prueba'))<>0
  then raise exception 'invalid anonymous access to worker cards'; end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','e9000000-0000-4000-8000-000000000002',true);
do $$ begin
  begin
    perform public.market_clear_worker_cards('BORRAR FICHAS');
    raise exception 'staff cleared worker data';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','e9000000-0000-4000-8000-000000000001',true);
do $$
declare receipt jsonb;
begin
  begin
    perform public.market_clear_worker_cards('no confirmado');
    raise exception 'clear without confirmation';
  exception when raise_exception then if sqlerrm<>'validation_failed' then raise; end if; end;
  receipt := public.market_clear_worker_cards('BORRAR FICHAS');
  if (receipt->>'profiles_cleared')::integer<1 or (receipt->>'examples_deleted')::integer<1
    or public.market_example_workers('ejemplo-prueba')<>'[]'::jsonb
    or public.market_directory(p_provider=>'e9000000-0000-4000-8000-000000000011')<>'[]'::jsonb
    or not exists(select from public.providers where id='e9000000-0000-4000-8000-000000000011'
      and not public_listing and bio='' and experience_years=0 and avatar is null and public_references=''
      and experience_summary=''
      and cardinality(service_ids)=0 and phone='593990000001' and status='activo')
    or not exists(select from public.market_activity where owner_id=auth.uid() and title='Fichas de trabajadores borradas')
  then raise exception 'worker clear did not preserve operational record or audit'; end if;
  if public.market_clear_worker_cards('BORRAR FICHAS') <> '{"profiles_cleared":0,"examples_deleted":0}' then
    raise exception 'duplicate clear is not a no-op';
  end if;
end $$;
reset role;
rollback;
