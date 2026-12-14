begin;

-- Keep existing proposals readable to their participants, but close the public queue
-- and stop new provider quotes against work that operations hasn't assigned.
create or replace function market_private.opportunities() returns jsonb
language sql stable set search_path='' as $$ select '[]'::jsonb $$;

alter function market_private.market_action(text,uuid,jsonb,uuid) rename to market_action_legacy;
revoke execute on function market_private.market_action_legacy(text,uuid,jsonb,uuid) from public,anon,authenticated;
create function market_private.market_action(op text, key uuid, payload jsonb, request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null then raise exception 'login_required'; end if;
  if op='cotizar' then raise exception 'access_denied' using errcode='42501'; end if;
  return market_private.market_action_legacy(op,key,payload,request);
end $$;
revoke execute on function market_private.market_action(text,uuid,jsonb,uuid) from public,anon,authenticated;
grant execute on function market_private.market_action(text,uuid,jsonb,uuid) to authenticated;
create or replace function public.market_action(p_action text,p_key uuid,p_payload jsonb,p_request_id uuid)
returns jsonb language sql set search_path='' as $$ select market_private.market_action(p_action,p_key,p_payload,p_request_id) $$;

create table market_private.extra_photos (
  extra_id uuid primary key references public.market_activity(id) on delete cascade,
  request_id uuid not null,
  actor_id uuid not null,
  photo bytea not null check (octet_length(photo) between 5 and 262144),
  unique (actor_id, request_id)
);
alter table market_private.extra_photos enable row level security;
revoke all on market_private.extra_photos from public,anon,authenticated;

create function market_private.propose_photo_extra(
  order_key uuid, request_key uuid, label text, explanation text, price numeric, encoded text
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  job public.orders;
  prior public.market_activity;
  extra_key uuid;
  image bytea;
begin
  if actor is null or market_private.current_role() is distinct from 'provider' then
    raise exception 'access_denied' using errcode='42501';
  end if;
  if request_key is null or price is null or price not between 0.01 and 100000 or price<>round(price,2)
     or coalesce(char_length(btrim(label)),0) not between 3 and 140
     or coalesce(char_length(btrim(explanation)),0) not between 3 and 1000 then raise exception 'validation_failed'; end if;

  perform pg_advisory_xact_lock(603051,1);
  select o.* into job from public.orders o join public.providers p on p.id=o.provider_id
    where o.id=order_key and p.profile_id=actor for update of o;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;

  select a.* into prior from market_private.extra_photos x join public.market_activity a on a.id=x.extra_id
    where x.actor_id=actor and x.request_id=request_key;
  if found then
    if prior.order_id=job.id and prior.amount=price and prior.title=btrim(label) and prior.detail=btrim(explanation) then
      return prior.id;
    end if;
    raise exception 'order_changed';
  end if;
  if job.flow_status is distinct from 'en_progreso' or job.payment_status<>'pendiente'
    or job.extra_amount+price>100000 then raise exception 'invalid_transition'; end if;
  if (select count(*) from market_private.extra_photos p join public.market_activity a on a.id=p.extra_id
    where p.actor_id=actor and a.created_at>now()-interval '1 minute')>=6 then raise exception 'rate_limited'; end if;

  if encoded is null or length(encoded) not between 8 and 349528 or encoded !~ '^[A-Za-z0-9+/]+={0,2}$'
    then raise exception 'invalid_photo'; end if;
  begin
    image := decode(encoded,'base64');
  exception when others then raise exception 'invalid_photo'; end;
  if octet_length(image) not between 5 and 262144 or substring(image from 1 for 3)<>decode('ffd8ff','hex')
     or substring(image from octet_length(image)-1 for 2)<>decode('ffd9','hex')
    then raise exception 'invalid_photo'; end if;

  insert into public.market_activity(kind,owner_id,recipient_id,order_id,provider_id,state,title,detail,amount,data)
    values('extra',actor,job.user_id,job.id,job.provider_id,'pendiente',btrim(label),btrim(explanation),price,'{"has_photo":true}')
    returning id into extra_key;
  insert into market_private.extra_photos(extra_id,request_id,actor_id,photo) values(extra_key,request_key,actor,image);
  perform market_private.apply_flow(job,'pendiente_aprobacion_extras');
  return extra_key;
end $$;

create function market_private.guest_order_matches(order_key uuid, reference text, token uuid)
returns boolean language sql stable set search_path='' as $$
  select exists(select from public.orders o join market_private.requests r on r.order_id=o.id
    where o.id=order_key and o.ref=upper(btrim(reference)) and o.user_id is null and r.actor_id is null
    and r.request_hash=sha256(token::text::bytea))
$$;

create function market_private.read_extra_photo(extra_key uuid, reference text, token uuid)
returns text language sql stable security definer set search_path='' as $$
  select translate(encode(x.photo,'base64'),chr(10),'')
  from market_private.extra_photos x join public.market_activity a on a.id=x.extra_id
  where x.extra_id=extra_key and (market_private.can_read_order(a.order_id)
    or market_private.guest_order_matches(a.order_id,reference,token))
$$;

create function market_private.resolve_guest_extra(reference text, token uuid, extra_key uuid, price numeric, decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; item public.market_activity;
begin
  if decision is null or decision not in ('aceptado','rechazado') or price is null
    or price not between 0.01 and 100000 or price<>round(price,2) then raise exception 'validation_failed'; end if;

  perform pg_advisory_xact_lock(603051,1);
  select o.* into job from public.orders o join market_private.requests r on r.order_id=o.id
    where o.ref=upper(btrim(reference)) and o.user_id is null and r.actor_id is null
      and r.request_hash=sha256(token::text::bytea) for update of o;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;
  select a.* into item from public.market_activity a join market_private.extra_photos x on x.extra_id=a.id
    where a.id=extra_key and a.order_id=job.id and a.kind='extra' for update of a;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;
  if item.amount is distinct from price then raise exception 'quote_changed'; end if;
  if item.state=decision then return jsonb_build_object('state',item.state,'total_amount',job.total_amount); end if;
  if item.state<>'pendiente' or item.provider_id is distinct from job.provider_id or job.flow_status<>'pendiente_aprobacion_extras'
    or job.payment_status<>'pendiente' then raise exception 'order_changed'; end if;

  if decision='aceptado' then
    if job.extra_amount+item.amount>100000 then raise exception 'invalid_transition'; end if;
    update public.orders set extra_amount=extra_amount+item.amount where id=job.id returning * into job;
  end if;
  update public.market_activity set state=decision,data=data||jsonb_build_object(
    'decided_by','guest','decided_at',clock_timestamp(),'decided_amount',item.amount) where id=item.id;
  job := market_private.apply_flow(job,'en_progreso');
  return jsonb_build_object('state',decision,'total_amount',job.total_amount);
end $$;

create function public.market_propose_photo_extra(
  p_order_id uuid,p_request_id uuid,p_title text,p_detail text,p_amount numeric,p_photo text
) returns uuid language sql set search_path='' as $$
  select market_private.propose_photo_extra(p_order_id,p_request_id,p_title,p_detail,p_amount,p_photo)
$$;
create function public.market_read_extra_photo(p_extra_id uuid,p_ref text default null,p_token uuid default null)
returns text language sql stable set search_path='' as $$ select market_private.read_extra_photo(p_extra_id,p_ref,p_token) $$;
create function public.market_resolve_guest_extra(p_ref text,p_token uuid,p_extra_id uuid,p_amount numeric,p_decision text)
returns jsonb language sql set search_path='' as $$
  select market_private.resolve_guest_extra(p_ref,p_token,p_extra_id,p_amount,p_decision)
$$;

revoke execute on function market_private.guest_order_matches(uuid,text,uuid),
  public.market_propose_photo_extra(uuid,uuid,text,text,numeric,text),market_private.propose_photo_extra(uuid,uuid,text,text,numeric,text),
  public.market_read_extra_photo(uuid,text,uuid),market_private.read_extra_photo(uuid,text,uuid),
  public.market_resolve_guest_extra(text,uuid,uuid,numeric,text),market_private.resolve_guest_extra(text,uuid,uuid,numeric,text)
  from public,anon,authenticated;
grant execute on function public.market_propose_photo_extra(uuid,uuid,text,text,numeric,text),
  market_private.propose_photo_extra(uuid,uuid,text,text,numeric,text) to authenticated;
grant execute on function public.market_read_extra_photo(uuid,text,uuid),market_private.read_extra_photo(uuid,text,uuid),
  public.market_resolve_guest_extra(text,uuid,uuid,numeric,text),market_private.resolve_guest_extra(text,uuid,uuid,numeric,text)
  to anon,authenticated;

create or replace function market_private.client_tracking(reference text, token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare job public.orders; answer jsonb; intake market_private.intake; professional public.providers; price_pending boolean;
begin
  answer := market_private.track_order(reference,token);
  if answer is null then return null; end if;
  select o.* into strict job from public.orders o join market_private.requests r on r.order_id=o.id
    where r.request_hash=sha256(token::text::bytea) and r.actor_id is null and o.ref=upper(reference);
  if job.flow_status='buscando_profesional' then
    perform market_private.dispatch(job.id);
    select * into job from public.orders where id=job.id;
  end if;
  select * into intake from market_private.intake where order_id=job.id;
  select * into professional from public.providers where id=job.provider_id;
  price_pending := coalesce(job.request_mode='cotizacion',false) and not exists (
    select from market_private.order_events e where e.order_id=job.id
      and (e.changes#>'{from,base_amount}' is distinct from e.changes#>'{to,base_amount}'
        or e.changes#>'{from,extra_amount}' is distinct from e.changes#>'{to,extra_amount}')
  );
  return answer || jsonb_build_object(
    'flow_status',job.flow_status,'request_mode',job.request_mode,'contact_window',intake.contact_window,
    'initial_total',intake.initial_total,'total_amount',case when not price_pending then job.total_amount end,'payment_status',job.payment_status,
    'provider_name',professional.name,'provider_photo',case when professional.avatar ~ '^https://' then professional.avatar end,
    'price_pending',price_pending,
    'approved_extras',greatest(job.extra_amount-job.included_extra,0),
    'pending_extras',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'title',title,'detail',detail,'amount',amount,'has_photo',exists(select from market_private.extra_photos p where p.extra_id=market_activity.id)) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='extra' and state='pendiente'),
    'timeline',(select coalesce(jsonb_agg(jsonb_build_object('state',title,'at',created_at) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='evento'));
end $$;
commit;
