-- 0052 — Criaturas do mapa compartilhadas: quem ataca primeiro leva; ela some do quadro para todos
-- até a próxima janela de reaparecimento (5 min). Antes cada herói tinha a própria cópia.
-- Pode rodar mais de uma vez.

-- Uma criatura (quadro + janela + posição) só pode ser enfrentada por um herói.
delete from public.map_npc_kills k
 using public.map_npc_kills o
 where k.region_id = o.region_id and k.tile_x = o.tile_x and k.tile_y = o.tile_y
   and k.bucket = o.bucket and k.slot = o.slot and (k.at, k.user_id::text) > (o.at, o.user_id::text);
create unique index if not exists map_npc_kills_spawn_uniq
  on public.map_npc_kills (region_id, tile_x, tile_y, bucket, slot);

create or replace function public.map_claim_npc(p_user uuid, p_region text, p_x int, p_y int, p_bucket bigint, p_slot int) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.map_npc_kills (user_id, region_id, tile_x, tile_y, bucket, slot)
  values (p_user, p_region, p_x, p_y, p_bucket, p_slot) on conflict do nothing;
  if not found then return false; end if;
  delete from public.map_npc_kills where at < now() - interval '2 days';
  -- Quem está no quadro vê a criatura sumir na hora.
  perform public.map_emit('map:' || p_region || ':' || p_x || ':' || p_y, 'spawn', jsonb_build_object('slot', p_slot, 'by', p_user));
  return true;
end;
$$;
revoke execute on function public.map_claim_npc(uuid,text,int,int,bigint,int) from public, anon, authenticated;
grant execute on function public.map_claim_npc(uuid,text,int,int,bigint,int) to service_role;
