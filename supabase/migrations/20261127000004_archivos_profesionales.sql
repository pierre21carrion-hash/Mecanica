begin;

create function market_private.media_allowed(object_name text, writing boolean)
returns boolean language sql stable security definer set search_path='' as $$
  select case when auth.uid() is null then false
    when writing then split_part(object_name,'/',1)=auth.uid()::text and
      (split_part(object_name,'/',2) in ('documento','imagen') or exists (
        select 1 from public.orders o where o.id::text=split_part(object_name,'/',2) and market_private.can_read_order(o.id)))
    when split_part(object_name,'/',1)=auth.uid()::text then true
    else exists(select 1 from public.market_activity a
      where a.kind in ('foto','documento','portafolio') and a.data->>'path'=object_name and (
        market_private.current_role() in ('staff','admin') or (a.kind='foto' and market_private.can_read_order(a.order_id))))
  end
$$;
grant execute on function market_private.media_allowed(text,boolean) to authenticated;

do $$ begin
  if to_regclass('storage.buckets') is not null and to_regclass('storage.objects') is not null then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
      values('market-media','market-media',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
      on conflict (id) do nothing;
    execute 'create policy market_media_upload on storage.objects for insert to authenticated
      with check (bucket_id=''market-media'' and market_private.media_allowed(name,true))';
    execute 'create policy market_media_read on storage.objects for select to authenticated
      using (bucket_id=''market-media'' and market_private.media_allowed(name,false))';
  end if;
end $$;

-- A dedicated update RPC exposes policy values only to operations.
create function market_private.operations_policy() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if coalesce(market_private.current_role(),'') not in ('staff','admin') then raise exception 'access_denied'; end if;
  return (select to_jsonb(s)-'singleton' from market_private.settings s);
end $$;
create function public.market_settings() returns jsonb language sql stable set search_path='' as $$ select market_private.operations_policy() $$;
revoke execute on function public.market_settings() from public,anon,authenticated;
grant execute on function public.market_settings(),market_private.operations_policy() to authenticated;

notify pgrst, 'reload schema';
commit;
