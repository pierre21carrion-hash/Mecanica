begin;

alter table public.orders drop constraint orders_current_fields_check;
alter table public.orders add constraint orders_current_fields_check check (
  branch is not null or (
    service is not null and base_amount is not null and extra_amount is not null
    and platform_fee_pct is not null and catalog_fee_pct is not null
    and char_length(btrim(address)) between 3 and 500
    and contact_name is not null and char_length(btrim(contact_name)) between 2 and 100
    and contact_phone is not null and contact_phone ~ '^[1-9][0-9]{6,14}$'
    and ((lat is null and lng is null) or (lat is not null and lng is not null and lat between -90 and 90 and lng between -180 and 180))
    and ((is_emergency and scheduled_at is null and scheduled_end_at is null)
      or (not is_emergency and (
        (request_mode in ('cotizacion','visita_tecnica','proyecto') and scheduled_at is null and scheduled_end_at is null)
        or (provider_id is not null and scheduled_at is not null and scheduled_end_at is not null and scheduled_end_at > scheduled_at))))
    and ((user_id is not null and guest_name is null and guest_phone is null)
      or (user_id is null and guest_name is not null and guest_phone is not null
        and guest_name=contact_name and guest_phone=contact_phone))
  ));

create or replace function market_private.create_order(payload jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  requester public.profiles%rowtype;
  item public.services%rowtype;
  assigned public.providers%rowtype;
  created public.orders%rowtype;
  previous market_private.requests%rowtype;
  request_key bytea;
  phone_key bytea;
  customer_name text;
  customer_phone text;
  street text;
  start_at timestamptz;
  end_at timestamptz;
  latitude numeric;
  longitude numeric;
  catalog_pct numeric;
  mode_answers jsonb;
  result jsonb;
  kind text;
  sector text;
  chosen uuid;
  discount numeric := 0;
begin
  if coalesce(jsonb_typeof(payload),'') <> 'object' or octet_length(payload::text) > 12288 then
    raise exception 'validation_failed';
  end if;
  if exists (select 1 from jsonb_object_keys(payload) k where k not in (
     'service_id','details','address','lat','lng','scheduled_at','guest_name','guest_phone','request_id','quoted_total','request_mode','zone_id','provider_id','coupon'
   )) or coalesce(payload->>'request_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    raise exception 'validation_failed';
  end if;
  request_key := sha256(lower(payload->>'request_id')::bytea);
  perform pg_advisory_xact_lock(hashtextextended('market-request:' || lower(payload->>'request_id'),0));
  select * into previous from market_private.requests where request_hash = request_key;
  if found then
    if previous.actor_id is distinct from actor then raise exception 'access_denied' using errcode = '42501'; end if;
    select * into strict created from public.orders where id = previous.order_id;
    result := market_private.order_result(created);
    if actor is null then result := result || jsonb_build_object('tracking_token',lower(payload->>'request_id')); end if;
    return result;
  end if;

  if coalesce(jsonb_typeof(payload->'service_id'),'') <> 'string'
     or coalesce(jsonb_typeof(payload->'address'),'') <> 'string'
     or char_length(btrim(payload->>'address')) not between 3 and 500 then
    raise exception 'validation_failed';
  end if;
  street := btrim(payload->>'address');
  select s.* into item from public.services s join public.categories c on c.id = s.category_id
  where s.id = payload->>'service_id' and s.active and c.active
  for share of s,c;
  if not found then raise exception 'catalog_unavailable'; end if;
  kind := coalesce(payload->>'request_mode',item.mode);
  sector := nullif(payload->>'zone_id','');
  if not (kind=any(coalesce(item.request_modes,array[item.mode]))) then raise exception 'catalog_unavailable'; end if;
  if (kind='emergencia') <> (item.mode='emergencia') then raise exception 'validation_failed'; end if;
  if sector is not null and not exists(select 1 from public.service_zones where id=sector and active) then
    raise exception 'validation_failed';
  end if;
  if nullif(payload->>'provider_id','') is not null then
    if kind <> 'agendado' or (payload->>'provider_id') !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
      raise exception 'validation_failed';
    end if;
    chosen := (payload->>'provider_id')::uuid;
  end if;
  if actor is not null then
    select * into requester from public.profiles where id = actor;
    if not found then raise exception 'access_denied' using errcode = '42501'; end if;
  end if;

  if coalesce(jsonb_typeof(payload->'guest_name'),'null') not in ('string','null')
     or coalesce(jsonb_typeof(payload->'guest_phone'),'null') not in ('string','null') then
    raise exception 'invalid_contact';
  end if;
  customer_name := btrim(coalesce(nullif(payload->>'guest_name',''),requester.full_name,''));
  customer_phone := market_private.normalize_phone(coalesce(nullif(payload->>'guest_phone',''),requester.phone));
  if char_length(customer_name) not between 2 and 100 or customer_phone is null then
    raise exception 'invalid_contact';
  end if;
  phone_key := sha256(customer_phone::bytea);
  if actor is null then
    perform pg_advisory_xact_lock(hashtextextended('market-guest:' || customer_phone,0));
    if (select count(*) from market_private.requests where actor_id is null and phone_hash = phone_key
        and created_at > now() - interval '20 minutes') >= 3 then raise exception 'rate_limited'; end if;
  else
    perform pg_advisory_xact_lock(hashtextextended('market-actor:' || actor::text,0));
    if (select count(*) from market_private.requests where actor_id = actor
        and created_at > now() - interval '20 minutes') >= 8 then raise exception 'rate_limited'; end if;
  end if;

  if coalesce(jsonb_typeof(payload->'lat'),'null') = 'number' and jsonb_typeof(payload->'lng') = 'number' then
    latitude := (payload->>'lat')::numeric;
    longitude := (payload->>'lng')::numeric;
    if latitude not between -90 and 90 or longitude not between -180 and 180 then raise exception 'validation_failed'; end if;
  elsif coalesce(jsonb_typeof(payload->'lat'),'null') <> 'null' or coalesce(jsonb_typeof(payload->'lng'),'null') <> 'null' then
    raise exception 'validation_failed';
  end if;
  mode_answers := coalesce(payload->'details','{}'::jsonb);
  perform market_private.validate_answers(mode_answers,
    (select questions from public.categories where id = item.category_id),item.mode);
  if nullif(btrim(payload->>'coupon'),'') is not null then
    select round(item.base_price * a.amount / 100,2) into discount
    from public.market_activity a where a.kind='cupon' and a.state='activo'
      and upper(a.title)=upper(btrim(payload->>'coupon')) and (a.expires_at is null or a.expires_at>now());
    if not found then raise exception 'coupon_invalid'; end if;
  end if;
  if payload ? 'quoted_total' then
    if jsonb_typeof(payload->'quoted_total') <> 'number' then raise exception 'validation_failed'; end if;
    if (payload->>'quoted_total')::numeric <> item.base_price + item.extra_fee - discount then raise exception 'quote_changed'; end if;
  end if;
  catalog_pct := market_private.catalog_rate(item);

  if kind = 'agendado' then
    if coalesce(payload->>'scheduled_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,6})?)?(Z|[+-][0-9]{2}:[0-9]{2})$' then
      raise exception 'validation_failed';
    end if;
    begin
      start_at := (payload->>'scheduled_at')::timestamptz;
    exception when invalid_datetime_format or datetime_field_overflow or sqlstate '22009' then raise exception 'validation_failed';
    end;
    select slot_end_at into end_at
    from market_private.slot_options((start_at at time zone 'America/Guayaquil')::date,item.duration_minutes)
    where slot_at = start_at;
    if not found then raise exception 'slot_unavailable'; end if;

    -- Serialize the small prototype's reserve/reassign operations. The exclusion constraint
    -- additionally protects across concurrent writes and future integrations.
    perform pg_advisory_xact_lock(603051,1);
    select p.* into assigned from market_private.candidates(item,sector,latitude,longitude,start_at,end_at,false) matched
    join public.providers p on p.id=matched.provider_id
    where (chosen is null or p.id=chosen)
      and market_private.provider_fits(p.id,item.category_id,start_at,end_at,null)
    limit 1;
    if not found then raise exception 'slot_unavailable'; end if;
  elsif coalesce(jsonb_typeof(payload->'scheduled_at'),'null') <> 'null' then
    raise exception 'validation_failed';
  end if;

  insert into public.orders (
    ref,user_id,service,category_id,provider_id,details,address,lat,lng,scheduled_at,scheduled_end_at,
    is_emergency,contact_name,contact_phone,guest_name,guest_phone,base_amount,extra_amount,catalog_fee_pct,platform_fee_pct,
    request_mode,zone_id,flow_status,discount_amount,included_extra
  )
  values (
    'QT-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,16)),
    actor,item.id,item.category_id,assigned.id,mode_answers,street,latitude,longitude,start_at,end_at,
    item.mode = 'emergencia',customer_name,customer_phone,
    case when actor is null then customer_name end,case when actor is null then customer_phone end,
    item.base_price-discount,item.extra_fee,catalog_pct,coalesce(assigned.commission_pct,catalog_pct),
    kind,sector,case when assigned.id is not null then 'asignado' else 'solicitado' end,discount,item.extra_fee
  )
  returning * into created;
  insert into market_private.requests (request_hash,order_id,actor_id,phone_hash)
  values (request_key,created.id,actor,phone_key);
  if kind='emergencia' and payload ? 'request_mode' then
    perform market_private.dispatch(created.id);
    select * into created from public.orders where id=created.id;
  end if;
  result := market_private.order_result(created) || jsonb_build_object('flow_status',created.flow_status);
  if actor is null then result := result || jsonb_build_object('tracking_token',lower(payload->>'request_id')); end if;
  return result;
exception when exclusion_violation then raise exception 'slot_unavailable';
end $$;

-- Store the photo and the accepted estimate in the same transaction as the order.
create table market_private.intake (
  order_id uuid primary key references public.orders(id) on delete cascade,
  contact_window text check (contact_window in ('manana','tarde','flexible')),
  initial_total numeric(10,2),
  photo bytea check (octet_length(photo) between 4 and 262144)
);
alter table market_private.intake enable row level security;
revoke all on market_private.intake from public, anon, authenticated;

-- Keep the previous RPC contract and guest rules for existing callers.
create or replace function public.market_create_order(p_payload jsonb) returns jsonb
language plpgsql set search_path='' as $$
begin
  if auth.uid() is null and coalesce(p_payload->>'request_mode','emergencia') <> 'emergencia' then
    raise exception 'login_required';
  end if;
  if auth.uid() is null and not exists (
    select from public.services where id=p_payload->>'service_id' and mode='emergencia'
  ) then raise exception 'login_required'; end if;
  return market_private.order_with_provider_rate(p_payload);
end $$;

create function market_private.submit_intake(payload jsonb, contact_window text, image_base64 text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  mode text := payload->>'request_mode';
  image bytea;
  result jsonb;
  job uuid;
  attached boolean;
  initial_amount numeric;
begin
  if mode is null or mode not in ('emergencia','agendado','cotizacion','visita_tecnica','proyecto')
      or coalesce(payload->>'zone_id','') = ''
      or (mode <> 'agendado' and (contact_window is null or contact_window not in ('manana','tarde','flexible')))
      or (mode = 'agendado' and contact_window is not null)
      or (mode <> 'cotizacion' and coalesce(jsonb_typeof(payload->'quoted_total'),'') <> 'number') then
    raise exception 'validation_failed';
  end if;
  if mode = 'cotizacion' and (image_base64 is null or length(btrim(coalesce(payload#>>'{details,notes}',''))) < 10) then
    raise exception 'photo_required';
  end if;
  if image_base64 is not null then
    if length(image_base64) not between 8 and 349528 or image_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' then
      raise exception 'invalid_photo';
    end if;
    begin
      image := decode(image_base64,'base64');
    exception when others then raise exception 'invalid_photo';
    end;
    if octet_length(image) not between 4 and 262144 or substring(image from 1 for 3) <> decode('ffd8ff','hex')
       or substring(image from octet_length(image)-1 for 2) <> decode('ffd9','hex') then raise exception 'invalid_photo'; end if;
  end if;
  result := market_private.order_with_provider_rate(payload);
  select r.order_id into strict job from market_private.requests r
    where r.request_hash=sha256(lower(payload->>'request_id')::bytea)
      and r.actor_id is not distinct from auth.uid();
  insert into market_private.intake(order_id,contact_window,initial_total,photo)
    values (job,contact_window,case when mode <> 'cotizacion' then (result->>'total_amount')::numeric end,image)
    on conflict (order_id) do nothing;
  select i.photo is not null,i.initial_total into attached,initial_amount from market_private.intake i where i.order_id=job;
  return result || jsonb_build_object('photo_attached',attached,'initial_total',initial_amount);
end $$;

create function public.market_submit_intake(p_payload jsonb, p_contact_window text, p_image_base64 text)
returns jsonb language sql set search_path='' as $$
  select market_private.submit_intake(p_payload,p_contact_window,p_image_base64)
$$;
revoke execute on function public.market_submit_intake(jsonb,text,text), market_private.submit_intake(jsonb,text,text)
  from public,anon,authenticated;
grant execute on function public.market_submit_intake(jsonb,text,text), market_private.submit_intake(jsonb,text,text)
  to anon,authenticated;

-- Staff may read the intake. Guest tracking never contains the submitted image.
create function market_private.staff_intake(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('photo',translate(encode(i.photo,'base64'),chr(10),''),
    'contact_window',i.contact_window,'initial_total',i.initial_total)
  from market_private.intake i where i.order_id=target and market_private.current_role() in ('staff','admin')
$$;
create function public.market_staff_intake(p_order_id uuid) returns jsonb
language sql stable set search_path='' as $$ select market_private.staff_intake(p_order_id) $$;
revoke execute on function market_private.staff_intake(uuid),public.market_staff_intake(uuid) from public,anon,authenticated;
grant execute on function market_private.staff_intake(uuid),public.market_staff_intake(uuid) to authenticated;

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
    'pending_extras',(select coalesce(jsonb_agg(jsonb_build_object('amount',amount) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='extra' and state='pendiente'),
    'timeline',(select coalesce(jsonb_agg(jsonb_build_object('state',title,'at',created_at) order by created_at),'[]')
      from public.market_activity where order_id=job.id and kind='evento'));
end $$;
commit;
