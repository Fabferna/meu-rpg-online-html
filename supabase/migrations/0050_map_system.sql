-- 0050 — Mapa interativo (PvP/PvE): regiões em quadros, posição autoritativa, duelo ao vivo em turnos,
-- fragmentos carregados/guardados, caçadas por quadro, Chefes de Região e avisos em tempo real.
--
-- Regras e números moram em src/lib/game/map.ts (o servidor passa os valores para as funções).
-- Ninguém escreve nestas tabelas pelo cliente: RLS ligado e sem grants para anon/authenticated.
-- O tempo real usa canais privados do Supabase Realtime (realtime.messages com RLS). Num Postgres
-- sem o esquema realtime (testes locais), as partes de tempo real são puladas.

-- ── Catálogo: regiões e quadros (espelho de MAP_REGIONS; conferido pelo test:db:map) ─────────────
create table if not exists public.map_regions (
  id              text primary key,
  grid_w          int  not null check (grid_w between 1 and 8),
  grid_h          int  not null check (grid_h between 1 and 8),
  unlock_chapter  int  not null default 0,
  pvp_level_gap   int  not null default 5,
  shield_seconds  int  not null default 5,
  frag_loss_pct   int  not null default 20 check (frag_loss_pct between 0 and 100),
  sort            int  not null default 0
);

create table if not exists public.map_tiles (
  region_id   text not null references public.map_regions (id) on delete cascade,
  x           int  not null,
  y           int  not null,
  zone        text not null check (zone in ('safe', 'pve', 'pvp', 'hardcore')),
  gateway_to  text references public.map_regions (id),
  gateway_x   int,
  gateway_y   int,
  primary key (region_id, x, y)
);

insert into public.map_regions (id, grid_w, grid_h, unlock_chapter, pvp_level_gap, shield_seconds, frag_loss_pct, sort) values
  ('valerion', 3, 3, 0, 5, 5, 20, 1),
  ('sylvandell', 3, 3, 2, 5, 5, 20, 2),
  ('deserto', 3, 3, 4, 5, 5, 20, 3),
  ('agulhas', 3, 3, 6, 5, 5, 20, 4),
  ('meria', 3, 3, 8, 5, 5, 20, 5),
  ('ilhas', 3, 3, 10, 5, 5, 20, 6),
  ('vazio', 3, 3, 13, 8, 0, 50, 7)
on conflict (id) do update set grid_w = excluded.grid_w, grid_h = excluded.grid_h, unlock_chapter = excluded.unlock_chapter,
  pvp_level_gap = excluded.pvp_level_gap, shield_seconds = excluded.shield_seconds, frag_loss_pct = excluded.frag_loss_pct, sort = excluded.sort;

insert into public.map_tiles (region_id, x, y, zone, gateway_to, gateway_x, gateway_y) values
  ('valerion', 0, 0, 'pve', null, null, null),
  ('valerion', 1, 0, 'pve', 'sylvandell', 1, 2),
  ('valerion', 2, 0, 'pve', null, null, null),
  ('valerion', 0, 1, 'pve', null, null, null),
  ('valerion', 1, 1, 'safe', null, null, null),
  ('valerion', 2, 1, 'pve', null, null, null),
  ('valerion', 0, 2, 'pve', null, null, null),
  ('valerion', 1, 2, 'pve', null, null, null),
  ('valerion', 2, 2, 'pve', null, null, null),
  ('sylvandell', 0, 0, 'pvp', null, null, null),
  ('sylvandell', 1, 0, 'pvp', null, null, null),
  ('sylvandell', 2, 0, 'pvp', null, null, null),
  ('sylvandell', 0, 1, 'pvp', null, null, null),
  ('sylvandell', 1, 1, 'safe', null, null, null),
  ('sylvandell', 2, 1, 'pvp', null, null, null),
  ('sylvandell', 0, 2, 'pve', null, null, null),
  ('sylvandell', 1, 2, 'pve', 'valerion', 1, 0),
  ('sylvandell', 2, 2, 'pvp', 'deserto', 0, 0),
  ('deserto', 0, 0, 'pvp', 'sylvandell', 2, 2),
  ('deserto', 1, 0, 'pvp', null, null, null),
  ('deserto', 2, 0, 'pvp', null, null, null),
  ('deserto', 0, 1, 'pvp', null, null, null),
  ('deserto', 1, 1, 'safe', null, null, null),
  ('deserto', 2, 1, 'pvp', null, null, null),
  ('deserto', 0, 2, 'pvp', null, null, null),
  ('deserto', 1, 2, 'pvp', null, null, null),
  ('deserto', 2, 2, 'pvp', 'agulhas', 0, 2),
  ('agulhas', 0, 0, 'pvp', null, null, null),
  ('agulhas', 1, 0, 'pvp', null, null, null),
  ('agulhas', 2, 0, 'pvp', 'meria', 0, 0),
  ('agulhas', 0, 1, 'pvp', null, null, null),
  ('agulhas', 1, 1, 'safe', null, null, null),
  ('agulhas', 2, 1, 'pvp', null, null, null),
  ('agulhas', 0, 2, 'pvp', 'deserto', 2, 2),
  ('agulhas', 1, 2, 'pvp', null, null, null),
  ('agulhas', 2, 2, 'hardcore', null, null, null),
  ('meria', 0, 0, 'pvp', 'agulhas', 2, 0),
  ('meria', 1, 0, 'pvp', null, null, null),
  ('meria', 2, 0, 'pvp', null, null, null),
  ('meria', 0, 1, 'safe', null, null, null),
  ('meria', 1, 1, 'pvp', null, null, null),
  ('meria', 2, 1, 'hardcore', null, null, null),
  ('meria', 0, 2, 'pvp', null, null, null),
  ('meria', 1, 2, 'hardcore', null, null, null),
  ('meria', 2, 2, 'hardcore', 'ilhas', 0, 2),
  ('ilhas', 0, 0, 'pvp', null, null, null),
  ('ilhas', 1, 0, 'pvp', null, null, null),
  ('ilhas', 2, 0, 'pvp', 'vazio', 0, 2),
  ('ilhas', 0, 1, 'pvp', null, null, null),
  ('ilhas', 1, 1, 'safe', null, null, null),
  ('ilhas', 2, 1, 'pvp', null, null, null),
  ('ilhas', 0, 2, 'pvp', 'meria', 2, 2),
  ('ilhas', 1, 2, 'pvp', null, null, null),
  ('ilhas', 2, 2, 'hardcore', null, null, null),
  ('vazio', 0, 0, 'hardcore', null, null, null),
  ('vazio', 1, 0, 'hardcore', null, null, null),
  ('vazio', 2, 0, 'hardcore', null, null, null),
  ('vazio', 0, 1, 'hardcore', null, null, null),
  ('vazio', 1, 1, 'hardcore', null, null, null),
  ('vazio', 2, 1, 'hardcore', null, null, null),
  ('vazio', 0, 2, 'safe', 'ilhas', 2, 0),
  ('vazio', 1, 2, 'hardcore', null, null, null),
  ('vazio', 2, 2, 'hardcore', null, null, null)
on conflict (region_id, x, y) do update set zone = excluded.zone, gateway_to = excluded.gateway_to, gateway_x = excluded.gateway_x, gateway_y = excluded.gateway_y;

-- ── Posição de cada herói (a fonte da verdade; presence do Realtime é só um sinal de conexão) ────
create table if not exists public.player_locations (
  user_id            uuid primary key references auth.users (id) on delete cascade,
  region_id          text not null,
  tile_x             int  not null,
  tile_y             int  not null,
  last_seen          timestamptz not null default now(),
  moved_at           timestamptz not null default now() - interval '1 hour',
  duel_id            uuid,
  pvp_shield_until   timestamptz,
  recovering_until   timestamptz,
  vulnerable_until   timestamptz,
  recall_at          timestamptz,
  recall_ready_at    timestamptz,
  fragments_carried  int not null default 0 check (fragments_carried >= 0),
  updated_at         timestamptz not null default now(),
  foreign key (region_id, tile_x, tile_y) references public.map_tiles (region_id, x, y)
);
create index if not exists player_locations_tile_idx on public.player_locations (region_id, tile_x, tile_y, last_seen desc);

-- Fragmentos guardados (no banco da cidade): não se perdem em PvP.
alter table public.wallets add column if not exists fragments int not null default 0 check (fragments >= 0);

-- Histórico de confrontos no mapa (limites por dia, por par e vingança).
create table if not exists public.map_pvp_log (
  id         bigserial primary key,
  duel_id    uuid,
  attacker   uuid not null references auth.users (id) on delete cascade,
  defender   uuid not null references auth.users (id) on delete cascade,
  winner     uuid,
  region_id  text not null,
  tile_x     int not null,
  tile_y     int not null,
  fragments  int not null default 0,
  at         timestamptz not null default now()
);
create index if not exists map_pvp_log_attacker_idx on public.map_pvp_log (attacker, at desc);
create index if not exists map_pvp_log_defender_idx on public.map_pvp_log (defender, at desc);

-- Criaturas do mapa já enfrentadas (instância pessoal por janela de reaparecimento).
create table if not exists public.map_npc_kills (
  user_id    uuid not null references auth.users (id) on delete cascade,
  region_id  text not null,
  tile_x     int  not null,
  tile_y     int  not null,
  bucket     bigint not null,
  slot       int  not null,
  at         timestamptz not null default now(),
  primary key (user_id, region_id, tile_x, tile_y, bucket, slot)
);
create index if not exists map_npc_kills_at_idx on public.map_npc_kills (at);

-- Duelo ao vivo: rodadas simultâneas. Cada um escolhe a ação; quando as duas chegam (ou o tempo
-- acaba), o servidor resolve a rodada (src/lib/game/liveDuel.ts) e grava com checagem de versão.
create table if not exists public.map_duels (
  id            uuid primary key default gen_random_uuid(),
  a_user        uuid not null references auth.users (id) on delete cascade,
  b_user        uuid not null references auth.users (id) on delete cascade,
  region_id     text not null,
  tile_x        int  not null,
  tile_y        int  not null,
  status        text not null default 'active' check (status in ('active', 'done')),
  state         jsonb not null,
  version       int  not null default 0,
  turn          int  not null default 1,
  turn_ends_at  timestamptz not null,
  a_action      jsonb,
  b_action      jsonb,
  winner        uuid,
  created_at    timestamptz not null default now(),
  ended_at      timestamptz,
  check (a_user <> b_user)
);
create unique index if not exists map_duels_active_a on public.map_duels (a_user) where status = 'active';
create unique index if not exists map_duels_active_b on public.map_duels (b_user) where status = 'active';

-- Chefes de Região: vida compartilhada por janela (como o Chefe Mundial).
create table if not exists public.map_boss_state (
  region_id     text not null,
  window_start  timestamptz not null,
  hp            int not null check (hp >= 0),
  max_hp        int not null,
  killed_by     uuid,
  killed_at     timestamptz,
  primary key (region_id, window_start)
);
create table if not exists public.map_boss_hits (
  region_id     text not null,
  window_start  timestamptz not null,
  user_id       uuid not null references auth.users (id) on delete cascade,
  damage        int not null default 0,
  hits          int not null default 0,
  primary key (region_id, window_start, user_id)
);

do $$ declare t text; begin
  foreach t in array array['map_regions','map_tiles','player_locations','map_pvp_log','map_npc_kills','map_duels','map_boss_state','map_boss_hits'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;
grant usage, select on sequence public.map_pvp_log_id_seq to service_role;

-- ── Tempo real: envia um aviso num canal privado (sem efeito se o Realtime não existir) ──────────
create or replace function public.map_emit(p_topic text, p_event text, p_payload jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then return; end if;
  execute 'select realtime.send($1, $2, $3, true)' using p_payload, p_event, p_topic;
exception when others then null; -- aviso é melhor esforço: nunca derruba a jogada
end;
$$;

create or replace function public.map_loc_json(l public.player_locations) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'region', l.region_id, 'x', l.tile_x, 'y', l.tile_y, 'duelId', l.duel_id,
    'shieldUntil', l.pvp_shield_until, 'recoveringUntil', l.recovering_until,
    'vulnerableUntil', l.vulnerable_until, 'recallAt', l.recall_at, 'recallReadyAt', l.recall_ready_at,
    'carried', l.fragments_carried, 'movedAt', l.moved_at);
$$;

-- Avisa os quadros envolvidos (quem saiu e quem chegou) e a região (minimapa).
create or replace function public.map_announce(p_user uuid, p_from text, p_to text, p_region_from text, p_region_to text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_from is not null and p_from is distinct from p_to then
    perform public.map_emit('map:' || p_from, 'leave', jsonb_build_object('user', p_user));
  end if;
  if p_to is not null then perform public.map_emit('map:' || p_to, 'enter', jsonb_build_object('user', p_user)); end if;
  perform public.map_emit('map:' || p_region_to, 'move', jsonb_build_object('user', p_user, 'tile', p_to));
  if p_region_from is distinct from p_region_to and p_region_from is not null then
    perform public.map_emit('map:' || p_region_from, 'move', jsonb_build_object('user', p_user, 'tile', null));
  end if;
end;
$$;

-- Primeira visita: Cidadela de Valerion com escudo de entrada. Depois só atualiza o "visto".
create or replace function public.map_enter(p_user uuid, p_shield_sec int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.player_locations;
begin
  insert into public.player_locations (user_id, region_id, tile_x, tile_y, pvp_shield_until)
  values (p_user, 'valerion', 1, 1, now() + make_interval(secs => p_shield_sec))
  on conflict (user_id) do update set last_seen = now()
  returning * into l;
  return public.map_loc_json(l);
end;
$$;

-- Um passo para um quadro vizinho (4 direções), no relógio do banco.
create or replace function public.map_move(p_user uuid, p_x int, p_y int, p_cooldown_ms int, p_shield_sec int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.player_locations; old_zone text; new_zone text; v_from text;
begin
  select * into l from public.player_locations where user_id = p_user for update;
  if not found then raise exception 'map_not_entered'; end if;
  if l.duel_id is not null then raise exception 'in_duel'; end if;
  if l.recovering_until > now() then raise exception 'map_recovering'; end if;
  if abs(l.tile_x - p_x) + abs(l.tile_y - p_y) <> 1 then raise exception 'map_not_adjacent'; end if;
  if l.moved_at + make_interval(secs => p_cooldown_ms / 1000.0) > now() then raise exception 'map_cooldown'; end if;
  select zone into new_zone from public.map_tiles where region_id = l.region_id and x = p_x and y = p_y;
  if not found then raise exception 'map_no_tile'; end if;
  select zone into old_zone from public.map_tiles where region_id = l.region_id and x = l.tile_x and y = l.tile_y;
  v_from := l.region_id || ':' || l.tile_x || ':' || l.tile_y;
  update public.player_locations
     set tile_x = p_x, tile_y = p_y, moved_at = now(), last_seen = now(), updated_at = now(), recall_at = null,
         -- Escudo curto ao entrar numa zona de PvP vindo de um lugar sem PvP (não acumula).
         pvp_shield_until = case when new_zone in ('pvp', 'hardcore') and old_zone not in ('pvp', 'hardcore')
                                 then now() + make_interval(secs => p_shield_sec) else pvp_shield_until end
   where user_id = p_user returning * into l;
  perform public.record_event(p_user, 'map_move', 1);
  perform public.map_announce(p_user, v_from, l.region_id || ':' || p_x || ':' || p_y, l.region_id, l.region_id);
  return public.map_loc_json(l);
end;
$$;

-- Portal: o quadro atual leva a outra região (precisa do capítulo da história) e custa energia.
create or replace function public.map_travel(p_user uuid, p_energy int, p_shield_sec int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.player_locations; t public.map_tiles; v_chapter int; v_unlock int; v_from text; v_from_region text;
begin
  select * into l from public.player_locations where user_id = p_user for update;
  if not found then raise exception 'map_not_entered'; end if;
  if l.duel_id is not null then raise exception 'in_duel'; end if;
  if l.recovering_until > now() then raise exception 'map_recovering'; end if;
  select * into t from public.map_tiles where region_id = l.region_id and x = l.tile_x and y = l.tile_y;
  if t.gateway_to is null then raise exception 'map_no_gateway'; end if;
  select coalesce(story_chapter, 0) into v_chapter from public.characters where user_id = p_user;
  select unlock_chapter into v_unlock from public.map_regions where id = t.gateway_to;
  if v_chapter < v_unlock then raise exception 'region_locked'; end if;
  if p_energy > 0 then perform public.spend_energy(p_user, p_energy); end if;
  v_from := l.region_id || ':' || l.tile_x || ':' || l.tile_y; v_from_region := l.region_id;
  update public.player_locations
     set region_id = t.gateway_to, tile_x = t.gateway_x, tile_y = t.gateway_y, moved_at = now(), last_seen = now(),
         updated_at = now(), recall_at = null, pvp_shield_until = now() + make_interval(secs => p_shield_sec)
   where user_id = p_user returning * into l;
  perform public.map_announce(p_user, v_from, l.region_id || ':' || l.tile_x || ':' || l.tile_y, v_from_region, l.region_id);
  return public.map_loc_json(l);
end;
$$;

-- Retornar à base da região: 1ª chamada começa a canalizar; depois do tempo, a 2ª teleporta.
-- Andar, entrar em duelo ou ser atacado cancela (recall_at = null).
create or replace function public.map_recall(p_user uuid, p_channel_sec int, p_cooldown_sec int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.player_locations; s public.map_tiles; v_from text;
begin
  select * into l from public.player_locations where user_id = p_user for update;
  if not found then raise exception 'map_not_entered'; end if;
  if l.duel_id is not null then raise exception 'in_duel'; end if;
  select * into s from public.map_tiles where region_id = l.region_id and zone = 'safe' order by y, x limit 1;
  if not found then select * into s from public.map_tiles where region_id = 'valerion' and zone = 'safe' limit 1; end if;
  if s.region_id = l.region_id and s.x = l.tile_x and s.y = l.tile_y then raise exception 'map_already_safe'; end if;
  if l.recall_at is null then
    if l.recall_ready_at > now() then raise exception 'map_recall_cooldown'; end if;
    update public.player_locations set recall_at = now() + make_interval(secs => p_channel_sec), updated_at = now()
     where user_id = p_user returning * into l;
    return public.map_loc_json(l) || jsonb_build_object('phase', 'channel');
  end if;
  if l.recall_at > now() then raise exception 'map_recall_channeling'; end if;
  v_from := l.region_id || ':' || l.tile_x || ':' || l.tile_y;
  update public.player_locations
     set region_id = s.region_id, tile_x = s.x, tile_y = s.y, recall_at = null, moved_at = now(), last_seen = now(),
         recall_ready_at = now() + make_interval(secs => p_cooldown_sec), updated_at = now()
   where user_id = p_user returning * into l;
  perform public.map_announce(p_user, v_from, l.region_id || ':' || l.tile_x || ':' || l.tile_y, l.region_id, l.region_id);
  return public.map_loc_json(l) || jsonb_build_object('phase', 'done');
end;
$$;

-- Guarda os fragmentos carregados (só num quadro seguro). Retorna quanto guardou.
create or replace function public.map_bank(p_user uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare l public.player_locations; z text; n int;
begin
  select * into l from public.player_locations where user_id = p_user for update;
  if not found then raise exception 'map_not_entered'; end if;
  select zone into z from public.map_tiles where region_id = l.region_id and x = l.tile_x and y = l.tile_y;
  if z <> 'safe' then raise exception 'map_not_safe'; end if;
  n := l.fragments_carried;
  if n = 0 then return 0; end if;
  update public.player_locations set fragments_carried = 0, updated_at = now() where user_id = p_user;
  insert into public.wallets (user_id, fragments) values (p_user, n)
    on conflict (user_id) do update set fragments = public.wallets.fragments + n;
  perform public.record_event(p_user, 'map_bank', n);
  return n;
end;
$$;

-- Fragmentos ganhos no mapa (ficam carregados até guardar).
create or replace function public.map_add_carried(p_user uuid, p_amount int) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_amount < 0 or p_amount > 1000 then raise exception 'bad_amount'; end if;
  update public.player_locations set fragments_carried = fragments_carried + p_amount, updated_at = now()
   where user_id = p_user returning fragments_carried into n;
  if not found then raise exception 'map_not_entered'; end if;
  return n;
end;
$$;

-- Gasta fragmentos guardados (Loja do Bastião). Retorna o saldo.
create or replace function public.map_frag_spend(p_user uuid, p_amount int) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_amount <= 0 then raise exception 'bad_amount'; end if;
  update public.wallets set fragments = fragments - p_amount
   where user_id = p_user and fragments >= p_amount returning fragments into n;
  if not found then raise exception 'not_enough_fragments'; end if;
  return n;
end;
$$;

-- Marca uma criatura do mapa como enfrentada (uma vez por janela). false = já enfrentada.
create or replace function public.map_claim_npc(p_user uuid, p_region text, p_x int, p_y int, p_bucket bigint, p_slot int) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.map_npc_kills (user_id, region_id, tile_x, tile_y, bucket, slot)
  values (p_user, p_region, p_x, p_y, p_bucket, p_slot) on conflict do nothing;
  if not found then return false; end if;
  delete from public.map_npc_kills where user_id = p_user and at < now() - interval '2 days';
  return true;
end;
$$;

-- Batimento do jogo (60 s) também mantém o herói "visto" no mapa.
create or replace function public.presence_ping(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.player_presence (user_id, last_seen) values (p_user, now())
    on conflict (user_id) do update set last_seen = now();
  update public.player_locations set last_seen = now() where user_id = p_user;
end;
$$;

-- ── Duelo ao vivo ────────────────────────────────────────────────────────────────────────────
-- Começa: trava as duas posições em ordem de user_id (sem deadlock) e confere tudo de novo.
-- A API já conferiu nível, faixa, limites por dia/par e vida; aqui ficam as regras de corrida.
create or replace function public.map_duel_start(p_a uuid, p_b uuid, p_state jsonb, p_turn_sec int, p_energy int) returns uuid
language plpgsql security definer set search_path = '' as $$
declare la public.player_locations; lb public.player_locations; z text; v_id uuid;
begin
  if p_a = p_b then raise exception 'map_self'; end if;
  perform 1 from public.player_locations where user_id in (p_a, p_b) order by user_id for update;
  select * into la from public.player_locations where user_id = p_a;
  select * into lb from public.player_locations where user_id = p_b;
  if la.user_id is null or lb.user_id is null then raise exception 'map_not_entered'; end if;
  if (la.region_id, la.tile_x, la.tile_y) is distinct from (lb.region_id, lb.tile_x, lb.tile_y) then raise exception 'map_not_same_tile'; end if;
  select zone into z from public.map_tiles where region_id = la.region_id and x = la.tile_x and y = la.tile_y;
  if z not in ('pvp', 'hardcore') then raise exception 'map_safe_zone'; end if;
  if la.duel_id is not null then raise exception 'in_duel'; end if;
  if lb.duel_id is not null then raise exception 'map_target_busy'; end if;
  if la.recovering_until > now() then raise exception 'map_recovering'; end if;
  if lb.recovering_until > now() then raise exception 'map_target_recovering'; end if;
  if lb.pvp_shield_until > now() then raise exception 'map_target_shielded'; end if;
  if lb.last_seen < now() - interval '90 seconds' and coalesce(lb.vulnerable_until, now() - interval '1 second') < now() then
    raise exception 'map_target_offline';
  end if;
  if exists (select 1 from public.battles where user_id in (p_a, p_b) and status = 'active') then raise exception 'map_target_busy'; end if;
  if p_energy > 0 then perform public.spend_energy(p_a, p_energy); end if;
  insert into public.map_duels (a_user, b_user, region_id, tile_x, tile_y, state, turn_ends_at)
  values (p_a, p_b, la.region_id, la.tile_x, la.tile_y, p_state, now() + make_interval(secs => p_turn_sec))
  returning id into v_id;
  -- Quem ataca perde o escudo; os dois param de canalizar o retorno.
  update public.player_locations
     set duel_id = v_id, recall_at = null, updated_at = now(),
         pvp_shield_until = case when user_id = p_a then null else pvp_shield_until end
   where user_id in (p_a, p_b);
  perform public.map_emit('me:' || p_b, 'duel', jsonb_build_object('duelId', v_id, 'from', p_a));
  perform public.map_emit('me:' || p_a, 'duel', jsonb_build_object('duelId', v_id, 'from', p_a));
  perform public.map_emit('map:' || la.region_id || ':' || la.tile_x || ':' || la.tile_y, 'status', jsonb_build_object('users', jsonb_build_array(p_a, p_b)));
  return v_id;
end;
$$;

-- Grava a ação de um dos lados nesta rodada (uma por rodada). Retorna o duelo.
create or replace function public.map_duel_act(p_duel uuid, p_user uuid, p_turn int, p_action jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d public.map_duels;
begin
  select * into d from public.map_duels where id = p_duel for update;
  if not found then raise exception 'map_no_duel'; end if;
  if d.status <> 'active' then raise exception 'map_duel_over'; end if;
  if d.turn <> p_turn then raise exception 'stale_battle'; end if;
  if p_user = d.a_user then
    if d.a_action is not null then raise exception 'map_already_acted'; end if;
    update public.map_duels set a_action = p_action where id = p_duel returning * into d;
  elsif p_user = d.b_user then
    if d.b_action is not null then raise exception 'map_already_acted'; end if;
    update public.map_duels set b_action = p_action where id = p_duel returning * into d;
  else
    raise exception 'map_no_duel';
  end if;
  perform public.map_emit('duel:' || p_duel, 'acted', jsonb_build_object('turn', d.turn, 'side', case when p_user = d.a_user then 'a' else 'b' end));
  return to_jsonb(d);
end;
$$;

-- Fecha uma rodada (versão otimista). p_end = null continua; senão encerra com o resultado:
-- {winner, loser, a_hp, a_mp, a_sp, b_hp, b_mp, b_sp, frag_pct, frag_bonus, shield_sec,
--  knockout, recover_sec, vulnerable_sec}. p_consume = [{user, item}] poções usadas na rodada.
create or replace function public.map_duel_commit(p_duel uuid, p_version int, p_state jsonb, p_turn_sec int, p_consume jsonb, p_end jsonb)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare d public.map_duels; c jsonb; v_winner uuid; v_loser uuid; v_lost int := 0; s public.map_tiles; v_tile text;
begin
  select * into d from public.map_duels where id = p_duel for update;
  if not found or d.status <> 'active' or d.version <> p_version then return false; end if;
  for c in select * from jsonb_array_elements(coalesce(p_consume, '[]'::jsonb)) loop
    if (c->>'user')::uuid not in (d.a_user, d.b_user) then raise exception 'bad_consume'; end if;
    perform public.consume_item((c->>'user')::uuid, c->>'item');
  end loop;
  v_tile := d.region_id || ':' || d.tile_x || ':' || d.tile_y;

  if p_end is null then
    update public.map_duels
       set state = p_state, version = version + 1, turn = turn + 1, a_action = null, b_action = null,
           turn_ends_at = now() + make_interval(secs => p_turn_sec)
     where id = p_duel;
    perform public.map_emit('duel:' || p_duel, 'round', jsonb_build_object('turn', d.turn + 1, 'version', d.version + 1));
    return true;
  end if;

  v_winner := nullif(p_end->>'winner', '')::uuid;
  v_loser := nullif(p_end->>'loser', '')::uuid;
  update public.map_duels
     set state = p_state, version = version + 1, status = 'done', winner = v_winner, ended_at = now(),
         a_action = null, b_action = null
   where id = p_duel;

  perform public.set_hp(d.a_user, (p_end->>'a_hp')::int);
  perform public.set_hp(d.b_user, (p_end->>'b_hp')::int);
  perform public.set_vitals(d.a_user, (p_end->>'a_mp')::int, (p_end->>'a_sp')::int);
  perform public.set_vitals(d.b_user, (p_end->>'b_mp')::int, (p_end->>'b_sp')::int);

  perform 1 from public.player_locations where user_id in (d.a_user, d.b_user) order by user_id for update;
  update public.player_locations
     set duel_id = null, updated_at = now(),
         vulnerable_until = now() + make_interval(secs => coalesce((p_end->>'vulnerable_sec')::int, 30))
   where user_id in (d.a_user, d.b_user);

  if v_winner is not null and v_loser is not null then
    -- Fragmentos carregados: o perdedor perde a %; o vencedor leva isso (× multiplicador) + o bônus.
    select floor(fragments_carried * least(100, greatest(0, coalesce((p_end->>'frag_pct')::int, 0))) / 100.0)::int
      into v_lost from public.player_locations where user_id = v_loser;
    v_lost := coalesce(v_lost, 0);
    update public.player_locations set fragments_carried = fragments_carried - v_lost where user_id = v_loser;
    update public.player_locations
       set fragments_carried = fragments_carried
             + floor(v_lost * greatest(1, least(3, coalesce((p_end->>'frag_mult')::numeric, 1))))::int
             + greatest(0, least(100, coalesce((p_end->>'frag_bonus')::int, 0))),
           pvp_shield_until = now() + make_interval(secs => greatest(0, coalesce((p_end->>'shield_sec')::int, 0)))
     where user_id = v_winner;
    if coalesce((p_end->>'knockout')::boolean, false) then
      select * into s from public.map_tiles where region_id = d.region_id and zone = 'safe' order by y, x limit 1;
      if not found then select * into s from public.map_tiles where region_id = 'valerion' and zone = 'safe' limit 1; end if;
      update public.player_locations
         set region_id = s.region_id, tile_x = s.x, tile_y = s.y, moved_at = now(),
             recovering_until = now() + make_interval(secs => coalesce((p_end->>'recover_sec')::int, 60)),
             vulnerable_until = null
       where user_id = v_loser;
      perform public.map_announce(v_loser, v_tile, s.region_id || ':' || s.x || ':' || s.y, d.region_id, s.region_id);
    end if;
    perform public.record_event(v_winner, 'map_pvp_win', 1);
  end if;
  perform public.record_event(d.a_user, 'map_pvp', 1);
  perform public.record_event(d.b_user, 'map_pvp', 1);
  insert into public.map_pvp_log (duel_id, attacker, defender, winner, region_id, tile_x, tile_y, fragments)
  values (p_duel, d.a_user, d.b_user, v_winner, d.region_id, d.tile_x, d.tile_y, v_lost);

  perform public.map_emit('duel:' || p_duel, 'end', jsonb_build_object('winner', v_winner));
  perform public.map_emit('map:' || v_tile, 'status', jsonb_build_object('users', jsonb_build_array(d.a_user, d.b_user)));
  return true;
end;
$$;

-- Missão diária do mapa: ouro/gemas (claim_reward, idempotente pela chave) + fragmentos guardados.
create or replace function public.map_claim_mission(p_user uuid, p_key text, p_gold int, p_gems int, p_frags int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.claim_reward(p_user, p_key, p_gold, p_gems, 0, null);
  if p_frags > 0 then
    insert into public.wallets (user_id, fragments) values (p_user, p_frags)
      on conflict (user_id) do update set fragments = public.wallets.fragments + p_frags;
  end if;
end;
$$;

-- ── Chefes de Região ─────────────────────────────────────────────────────────────────────────
-- Um golpe no chefe da janela atual (vida compartilhada). Cria o chefe na primeira pancada.
create or replace function public.map_boss_hit(p_user uuid, p_region text, p_window timestamptz, p_max_hp int, p_damage int, p_energy int)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b public.map_boss_state; v_dmg int; v_kill boolean := false;
begin
  if p_damage < 0 or p_damage > 1000000 then raise exception 'bad_amount'; end if;
  insert into public.map_boss_state (region_id, window_start, hp, max_hp) values (p_region, p_window, p_max_hp, p_max_hp)
    on conflict do nothing;
  select * into b from public.map_boss_state where region_id = p_region and window_start = p_window for update;
  if b.hp <= 0 then raise exception 'boss_dead'; end if;
  if p_energy > 0 then perform public.spend_energy(p_user, p_energy); end if;
  v_dmg := least(b.hp, p_damage);
  v_kill := v_dmg >= b.hp;
  update public.map_boss_state
     set hp = hp - v_dmg,
         killed_by = case when v_kill then p_user else killed_by end,
         killed_at = case when v_kill then now() else killed_at end
   where region_id = p_region and window_start = p_window returning * into b;
  insert into public.map_boss_hits (region_id, window_start, user_id, damage, hits) values (p_region, p_window, p_user, v_dmg, 1)
    on conflict (region_id, window_start, user_id) do update set damage = public.map_boss_hits.damage + v_dmg, hits = public.map_boss_hits.hits + 1;
  perform public.record_event(p_user, 'map_boss_hit', 1);
  if v_kill then
    perform public.record_event(user_id, 'map_boss', 1) from public.map_boss_hits where region_id = p_region and window_start = p_window;
  end if;
  perform public.map_emit('map:' || p_region, 'boss', jsonb_build_object('hp', b.hp, 'maxHp', b.max_hp, 'killed', v_kill));
  return jsonb_build_object('hp', b.hp, 'maxHp', b.max_hp, 'damage', v_dmg, 'killed', v_kill);
end;
$$;

-- ── Canais privados do Realtime ───────────────────────────────────────────────────────────────
-- Quem pode ouvir um tópico: o próprio canal (me:<id>), o quadro e a região onde o herói está,
-- e o duelo de que participa. Usado pelas políticas de realtime.messages.
create or replace function public.map_can_listen(p_topic text) returns boolean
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

-- Presence só no próprio quadro (o cliente anuncia "estou aqui"; a lista oficial vem do servidor).
create or replace function public.map_can_track(p_topic text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (
    select 1 from public.player_locations l
     where l.user_id = auth.uid() and p_topic = 'map:' || l.region_id || ':' || l.tile_x || ':' || l.tile_y);
$$;

do $$ begin
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "map listen" on realtime.messages';
    execute 'drop policy if exists "map track" on realtime.messages';
    execute $p$create policy "map listen" on realtime.messages for select to authenticated
      using (realtime.messages.extension in ('broadcast', 'presence') and public.map_can_listen(realtime.topic()))$p$;
    execute $p$create policy "map track" on realtime.messages for insert to authenticated
      with check (realtime.messages.extension = 'presence' and public.map_can_track(realtime.topic()))$p$;
  end if;
end $$;

-- ── Permissões: só o servidor chama as funções (exceto as checagens das políticas) ──────────────
do $$ declare f text; begin
  foreach f in array array[
    'map_emit(text,text,jsonb)', 'map_loc_json(public.player_locations)', 'map_announce(uuid,text,text,text,text)',
    'map_enter(uuid,int)', 'map_move(uuid,int,int,int,int)', 'map_travel(uuid,int,int)', 'map_recall(uuid,int,int)',
    'map_bank(uuid)', 'map_add_carried(uuid,int)', 'map_frag_spend(uuid,int)',
    'map_claim_npc(uuid,text,int,int,bigint,int)', 'presence_ping(uuid)',
    'map_duel_start(uuid,uuid,jsonb,int,int)', 'map_duel_act(uuid,uuid,int,jsonb)',
    'map_duel_commit(uuid,int,jsonb,int,jsonb,jsonb)', 'map_claim_mission(uuid,text,int,int,int)', 'map_boss_hit(uuid,text,timestamptz,int,int,int)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
revoke execute on function public.map_can_listen(text) from public, anon;
revoke execute on function public.map_can_track(text) from public, anon;
grant execute on function public.map_can_listen(text) to authenticated, service_role;
grant execute on function public.map_can_track(text) to authenticated, service_role;
