-- 0051 — As checagens das políticas do Realtime (map_can_listen / map_can_track) saem do esquema
-- public (exposto em /rest/v1/rpc) para o esquema "private", que a API REST não publica.
-- Continuam executáveis por usuários logados, porque as políticas de realtime.messages rodam como eles.
-- Pode rodar mais de uma vez.

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;

create or replace function private.map_can_listen(p_topic text) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when auth.uid() is null or p_topic is null then false
    when p_topic = 'me:' || auth.uid()::text then true
    when p_topic like 'duel:%' then exists (
      select 1 from public.map_duels d
       where d.id::text = substr(p_topic, 6) and auth.uid() in (d.a_user, d.b_user))
    when p_topic like 'map:%' then exists (
      select 1 from public.player_locations l
       where l.user_id = auth.uid()
         and (p_topic = 'map:' || l.region_id or p_topic = 'map:' || l.region_id || ':' || l.tile_x || ':' || l.tile_y))
    else false end;
$$;

create or replace function private.map_can_track(p_topic text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (
    select 1 from public.player_locations l
     where l.user_id = auth.uid() and p_topic = 'map:' || l.region_id || ':' || l.tile_x || ':' || l.tile_y);
$$;

revoke execute on function private.map_can_listen(text) from public, anon;
revoke execute on function private.map_can_track(text) from public, anon;
grant execute on function private.map_can_listen(text) to authenticated, service_role;
grant execute on function private.map_can_track(text) to authenticated, service_role;

do $$ begin
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "map listen" on realtime.messages';
    execute 'drop policy if exists "map track" on realtime.messages';
    execute $p$create policy "map listen" on realtime.messages for select to authenticated
      using (realtime.messages.extension in ('broadcast', 'presence') and private.map_can_listen(realtime.topic()))$p$;
    execute $p$create policy "map track" on realtime.messages for insert to authenticated
      with check (realtime.messages.extension = 'presence' and private.map_can_track(realtime.topic()))$p$;
  end if;
end $$;

drop function if exists public.map_can_listen(text);
drop function if exists public.map_can_track(text);
