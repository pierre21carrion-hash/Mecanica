begin;

insert into auth.users(id,email,raw_user_meta_data) values
 ('d4000000-0000-4000-8000-000000000001','applicant@example.test','{"role":"admin","full_name":"Postulante de prueba"}'),
 ('d4000000-0000-4000-8000-000000000002','other-applicant@example.test','{}'),
 ('d4000000-0000-4000-8000-000000000003','application-staff@example.test','{}'),
 ('d4000000-0000-4000-8000-000000000004','application-admin@example.test','{}');
update public.profiles set role='staff' where id='d4000000-0000-4000-8000-000000000003';
update public.profiles set role='admin' where id='d4000000-0000-4000-8000-000000000004';
select set_config('test.app_form',
  '{"name":"Postulante de prueba","whatsapp":"0998675301","category_id":"plomeria","zone_id":"carolina",
    "experience":"Experiencia de prueba en grifería","services":"Cambiar grifería","prices":"Visita de ejemplo",
    "schedule":"Lunes por la tarde","tax_status":"ruc","references_note":"Referencia autorizada de prueba",
    "accepted_rules":true}',true);

set local role anon;
do $$ declare form jsonb:=current_setting('test.app_form')::jsonb;
begin
  form:=form||'{"whatsapp":"0998675302"}'::jsonb;
  begin
    perform public.market_apply_professional(form||'{"accepted_rules":false}'::jsonb);
    raise exception 'application without consent';
  exception when raise_exception then if sqlerrm <> 'validation_failed' then raise; end if; end;
  begin
    perform public.market_apply_professional(form||'{"role":"admin"}'::jsonb);
    raise exception 'accepted untrusted role';
  exception when raise_exception then if sqlerrm <> 'validation_failed' then raise; end if; end;
  if public.market_apply_professional(form) <> '{"received":true}'::jsonb
     or public.market_apply_professional(form) <> '{"received":true}'::jsonb then raise exception 'unexpected receipt'; end if;
  begin
    perform id from public.professional_applications;
    raise exception 'visitor read applications';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d4000000-0000-4000-8000-000000000001',true);
do $$ declare key uuid;
begin
  perform public.market_apply_professional(current_setting('test.app_form')::jsonb);
  select id into strict key from public.professional_applications;
  perform set_config('test.app_id',key::text,true);
  if not exists(select from public.professional_applications where id=key and state='pendiente') then
    raise exception 'submission did not stay pending';
  end if;
  if (select role from public.profiles where id=auth.uid()) <> 'client' then raise exception 'role escalation'; end if;
  begin
    update public.professional_applications set state='aprobado' where id=key;
    raise exception 'applicant updated decision';
  exception when insufficient_privilege then null; end;
  if not market_private.media_allowed(auth.uid()::text||'/documento/private.pdf',false)
     or market_private.media_allowed('d4000000-0000-4000-8000-000000000002/documento/private.pdf',false)
     or market_private.media_allowed('d4000000-0000-4000-8000-000000000002/documento/private.pdf',true) then
    raise exception 'document ownership mismatch';
  end if;
end $$;

select set_config('request.jwt.claim.sub','d4000000-0000-4000-8000-000000000002',true);
do $$ begin
  if exists(select from public.professional_applications) then raise exception 'other client read application'; end if;
end $$;

select set_config('request.jwt.claim.sub','d4000000-0000-4000-8000-000000000003',true);
do $$ begin
  if exists(select from public.professional_applications) then raise exception 'staff read review queue'; end if;
  begin
    perform public.market_review_application(current_setting('test.app_id')::uuid,'aprobado','');
    raise exception 'staff reviewed application';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub','d4000000-0000-4000-8000-000000000004',true);
do $$ declare key uuid:=current_setting('test.app_id')::uuid;
begin
  if (select count(*) from public.professional_applications)<>2 then raise exception 'admin queue/duplicate mismatch'; end if;
  perform public.market_review_application(key,'aprobado','Revisión de prueba');
  if not exists(select from public.professional_applications where id=key and state='aprobado' and reviewed_by=auth.uid()) then
    raise exception 'review or actor missing';
  end if;
  if (select role from public.profiles where id='d4000000-0000-4000-8000-000000000001')<>'client'
     or exists(select from public.providers where profile_id='d4000000-0000-4000-8000-000000000001') then
    raise exception 'approval activated a professional';
  end if;
  begin
    perform public.market_review_application(key,'rechazado','');
    raise exception 'review overwritten';
  exception when raise_exception then if sqlerrm <> 'order_changed' then raise; end if; end;
end $$;
reset role;
rollback;
