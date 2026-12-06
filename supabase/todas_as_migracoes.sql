-- =====================================================================
-- Aethelgard Online — TODAS as migrações em um arquivo
-- Gerado por scripts/build-all-migrations.sh. Rode UMA vez num projeto Supabase NOVO.
-- =====================================================================

-- >>> 0001_init.sql
-- =====================================================================
-- Aethelgard Online — Fase 1: esquema base + segurança
-- =====================================================================
-- Princípio: o NAVEGADOR SÓ LÊ os próprios dados (RLS).
-- Toda escrita passa pelo backend (Next.js, com a chave service_role),
-- através de funções SQL atômicas. Nenhuma tabela aceita INSERT/UPDATE/
-- DELETE vindos das roles `anon` ou `authenticated`.
-- =====================================================================

create extension if not exists citext;

-- ---------------------------------------------------------------------
-- PROFILES (1:1 com auth.users)
-- ---------------------------------------------------------------------
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  is_banned   boolean     not null default false,
  created_at  timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id) on conflict do nothing;
  insert into public.wallets (user_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

-- ---------------------------------------------------------------------
-- WALLETS — moeda grátis (gold) e premium (gems)
-- ---------------------------------------------------------------------
create table public.wallets (
  user_id     uuid primary key references auth.users (id) on delete cascade,
  gold        bigint      not null default 0 check (gold >= 0),
  gems        bigint      not null default 0 check (gems >= 0),
  updated_at  timestamptz not null default now()
);

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- LEDGER — registro imutável de TODA movimentação de moeda
-- `ref` único garante idempotência (ex.: id do pagamento no Stripe).
-- ---------------------------------------------------------------------
create table public.ledger (
  id             bigint generated always as identity primary key,
  user_id        uuid        not null references auth.users (id) on delete cascade,
  currency       text        not null check (currency in ('gold', 'gems')),
  delta          bigint      not null check (delta <> 0),
  balance_after  bigint      not null check (balance_after >= 0),
  reason         text        not null,
  ref            text,
  created_at     timestamptz not null default now()
);
create index ledger_user_idx on public.ledger (user_id, created_at desc);
create unique index ledger_ref_uniq on public.ledger (ref) where ref is not null;

-- ---------------------------------------------------------------------
-- CHARACTERS — 1 personagem por conta (por enquanto)
-- energy: valor armazenado em `energy_updated_at`; a regeneração é
-- calculada pelo servidor a partir do tempo decorrido (anti-cheat).
-- ---------------------------------------------------------------------
create table public.characters (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid        not null unique references auth.users (id) on delete cascade,
  name               citext      not null unique
                       check (char_length(name) between 3 and 16 and name ~ '^[A-Za-zÀ-ÿ0-9_]+$'),
  race               text        not null check (race in ('humano','elfo','anao','gronar','aetheliano')),
  region             text        not null check (region in ('sylvandell','agulhas_congeladas','deserto_ambar')),
  gender             text        not null check (gender in ('male','female')),
  level              int         not null default 1 check (level between 1 and 200),
  xp                 bigint      not null default 0 check (xp >= 0),
  attribute_points   int         not null default 0 check (attribute_points >= 0),
  str                smallint    not null check (str > 0),
  dex                smallint    not null check (dex > 0),
  con                smallint    not null check (con > 0),
  intel              smallint    not null check (intel > 0),
  wis                smallint    not null check (wis > 0),
  cha                smallint    not null check (cha > 0),
  hp                 int         not null check (hp >= 0),
  energy             int         not null check (energy >= 0),
  energy_updated_at  timestamptz not null default now(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- ITEMS (catálogo) + INVENTORY
-- ---------------------------------------------------------------------
create table public.items (
  id        text primary key,
  name      text   not null,
  kind      text   not null check (kind in ('weapon','armor','accessory','consumable','cosmetic')),
  rarity    text   not null default 'common' check (rarity in ('common','rare','epic','legendary')),
  data      jsonb  not null default '{}'::jsonb
);

create table public.inventory (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid        not null references auth.users (id) on delete cascade,
  item_id      text        not null references public.items (id),
  qty          int         not null default 1 check (qty > 0),
  equipped     boolean     not null default false,
  acquired_at  timestamptz not null default now()
);
create index inventory_user_idx on public.inventory (user_id);

-- ---------------------------------------------------------------------
-- QUEST RUNS — missões com timer validado no servidor
-- ---------------------------------------------------------------------
create table public.quest_runs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid        not null references auth.users (id) on delete cascade,
  quest_id    text        not null,
  started_at  timestamptz not null default now(),
  ends_at     timestamptz not null,
  status      text        not null default 'running' check (status in ('running','claimed','cancelled')),
  rewards     jsonb       not null default '{}'::jsonb
);
-- No máximo UMA missão ativa por jogador.
create unique index quest_runs_one_active on public.quest_runs (user_id) where status = 'running';

-- =====================================================================
-- RLS: leitura apenas dos próprios dados; nenhuma escrita pelo cliente
-- =====================================================================
alter table public.profiles   enable row level security;
alter table public.wallets    enable row level security;
alter table public.ledger     enable row level security;
alter table public.characters enable row level security;
alter table public.items      enable row level security;
alter table public.inventory  enable row level security;
alter table public.quest_runs enable row level security;

create policy "own profile"    on public.profiles   for select to authenticated using (id = auth.uid());
create policy "own wallet"     on public.wallets    for select to authenticated using (user_id = auth.uid());
create policy "own ledger"     on public.ledger     for select to authenticated using (user_id = auth.uid());
create policy "own character"  on public.characters for select to authenticated using (user_id = auth.uid());
create policy "item catalog"   on public.items      for select to authenticated using (true);
create policy "own inventory"  on public.inventory  for select to authenticated using (user_id = auth.uid());
create policy "own quests"     on public.quest_runs for select to authenticated using (user_id = auth.uid());

-- Defesa em profundidade: mesmo que alguém crie uma policy errada no
-- futuro, as roles do cliente não têm privilégio de escrita.
revoke insert, update, delete, truncate on all tables in schema public from anon, authenticated;
revoke all on all tables in schema public from anon;
grant select on all tables in schema public to authenticated;
alter default privileges in schema public revoke insert, update, delete, truncate on tables from anon, authenticated;

-- =====================================================================
-- FUNÇÕES ATÔMICAS (somente service_role = backend)
-- =====================================================================

-- Aplica um crédito/débito com lock de linha, valida saldo e grava ledger.
create or replace function public.wallet_apply(
  p_user uuid, p_currency text, p_delta bigint, p_reason text, p_ref text default null
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_balance bigint;
begin
  if p_currency not in ('gold', 'gems') then
    raise exception 'invalid currency';
  end if;
  if p_delta = 0 then
    raise exception 'zero delta';
  end if;

  -- Idempotência: mesma ref => não aplica duas vezes.
  if p_ref is not null and exists (select 1 from public.ledger where ref = p_ref) then
    select case when p_currency = 'gold' then gold else gems end into v_balance
      from public.wallets where user_id = p_user;
    return v_balance;
  end if;

  if p_currency = 'gold' then
    update public.wallets set gold = gold + p_delta, updated_at = now()
      where user_id = p_user returning gold into v_balance;
  else
    update public.wallets set gems = gems + p_delta, updated_at = now()
      where user_id = p_user returning gems into v_balance;
  end if;

  if v_balance is null then
    raise exception 'wallet not found';
  end if;
  -- (o CHECK >= 0 da tabela já aborta saldo negativo)

  insert into public.ledger (user_id, currency, delta, balance_after, reason, ref)
    values (p_user, p_currency, p_delta, v_balance, p_reason, p_ref);

  return v_balance;
end;
$$;

-- Cria o personagem + ouro inicial numa única transação.
-- Atributos/HP/energia são calculados no backend (src/lib/game/rules.ts).
create or replace function public.create_character(
  p_user uuid, p_name text, p_race text, p_region text, p_gender text,
  p_str int, p_dex int, p_con int, p_int int, p_wis int, p_cha int,
  p_hp int, p_energy int, p_starting_gold int
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.wallets (user_id) values (p_user) on conflict do nothing;

  insert into public.characters
    (user_id, name, race, region, gender, str, dex, con, intel, wis, cha, hp, energy)
  values
    (p_user, p_name, p_race, p_region, p_gender, p_str, p_dex, p_con, p_int, p_wis, p_cha, p_hp, p_energy)
  returning id into v_id;

  if p_starting_gold > 0 then
    perform public.wallet_apply(p_user, 'gold', p_starting_gold, 'starting_gold', 'start:' || p_user::text);
  end if;

  return v_id;
end;
$$;

revoke execute on function public.wallet_apply(uuid, text, bigint, text, text) from public, anon, authenticated;
revoke execute on function public.create_character(uuid, text, text, text, text, int, int, int, int, int, int, int, int, int) from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
grant execute on function public.wallet_apply(uuid, text, bigint, text, text) to service_role;
grant execute on function public.create_character(uuid, text, text, text, text, int, int, int, int, int, int, int, int, int) to service_role;

-- >>> 0002_core_loop.sql
-- =====================================================================
-- Aethelgard Online — Fase 2: core loop (missões, combate, PVP, itens)
-- =====================================================================
-- Todas as mutações são funções SECURITY DEFINER executáveis apenas
-- pela service_role (backend). Elas travam a linha do personagem
-- (SELECT ... FOR UPDATE), então dois cliques simultâneos não conseguem
-- gastar a mesma energia duas vezes nem resgatar a mesma missão 2x.
--
-- As fórmulas de energia/HP/XP abaixo ESPELHAM src/lib/game/rules.ts.
-- Se mudar uma, mude a outra.
-- =====================================================================

alter table public.characters
  add column hp_updated_at timestamptz not null default now(),
  add column pvp_rating    int         not null default 1000 check (pvp_rating >= 0),
  add column pvp_wins      int         not null default 0,
  add column pvp_losses    int         not null default 0,
  add column pve_wins      int         not null default 0;

create index characters_rating_idx on public.characters (pvp_rating desc);

-- ---------------------------------------------------------------------
-- Fórmulas (espelho de rules.ts)
-- ---------------------------------------------------------------------
create or replace function public.f_max_energy(p_dex int, p_level int) returns int
language sql immutable as $$ select 50 + p_dex * 2 + ((p_level - 1) / 5) * 5 $$;

create or replace function public.f_max_hp(p_con int, p_level int) returns int
language sql immutable as $$ select 50 + p_con * 8 + (p_level - 1) * 10 $$;

create or replace function public.f_xp_next(p_level int) returns int
language sql immutable as $$ select 50 + (p_level - 1) * 25 $$;

-- Regeneração: 1 energia / 180s ; 1 HP / 10s
create or replace function public.f_regen(p_stored int, p_at timestamptz, p_max int, p_every int) returns int
language sql stable as $$
  select least(p_max, p_stored + floor(extract(epoch from (now() - p_at)) / p_every)::int)
$$;

-- ---------------------------------------------------------------------
-- BATTLES — estado do combate guardado no servidor
-- ---------------------------------------------------------------------
create table public.battles (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid        not null references auth.users (id) on delete cascade,
  kind        text        not null check (kind in ('pve', 'pvp')),
  status      text        not null default 'active' check (status in ('active', 'won', 'lost', 'fled')),
  state       jsonb       not null,
  version     int         not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index battles_one_active on public.battles (user_id) where status = 'active';
create index battles_user_idx on public.battles (user_id, created_at desc);

alter table public.battles enable row level security;
create policy "own battles" on public.battles for select to authenticated using (user_id = auth.uid());
revoke insert, update, delete, truncate on public.battles from anon, authenticated;
revoke all on public.battles from anon;
grant select on public.battles to authenticated;

-- Um item equipado por slot.
alter table public.inventory add column slot text;
create unique index inventory_one_per_slot on public.inventory (user_id, slot) where equipped;

-- ---------------------------------------------------------------------
-- Catálogo inicial de itens
-- ---------------------------------------------------------------------
insert into public.items (id, name, kind, rarity, data) values
  ('espada_curta',      'Espada Curta Funcional',      'weapon',    'common',    '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp","price":120}'),
  ('arco_elfico',       'Arco Élfico Elegante',        'weapon',    'rare',      '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp","price":420}'),
  ('cajado_luminoso',   'Cajado Mágico Luminoso',      'weapon',    'rare',      '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp","price":420}'),
  ('peitoral_anao',     'Peitoral de Placas Anão',     'armor',     'epic',      '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp","price":900}'),
  ('amuleto_serpente',  'Amuleto da Serpente Sinistra','accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp","price":2500}'),
  ('pocao_vida',        'Poção de Vida',               'consumable','common',    '{"heal":60,"image":"/assets/loader.webp","price":25}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- =====================================================================
-- FUNÇÕES
-- =====================================================================

-- Gasta energia (com regeneração aplicada) de forma atômica.
create or replace function public.spend_energy(p_user uuid, p_amount int) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_now_energy int;
  v_max int;
begin
  select * into c from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;

  v_max := public.f_max_energy(c.dex, c.level);
  v_now_energy := public.f_regen(c.energy, c.energy_updated_at, v_max, 180);
  if v_now_energy < p_amount then raise exception 'not_enough_energy'; end if;

  -- Preserva o "progresso" do próximo ponto: avança o carimbo só pelos
  -- pontos inteiros já regenerados.
  update public.characters set
    energy = v_now_energy - p_amount,
    energy_updated_at = case
      when v_now_energy >= v_max then now()
      else c.energy_updated_at + make_interval(secs => (v_now_energy - c.energy) * 180)
    end,
    updated_at = now()
  where user_id = p_user;

  return v_now_energy - p_amount;
end;
$$;

-- Define o HP atual (após combate / poção).
create or replace function public.set_hp(p_user uuid, p_hp int) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.characters;
begin
  select * into c from public.characters where user_id = p_user for update;
  update public.characters
    set hp = greatest(0, least(p_hp, public.f_max_hp(c.con, c.level))), hp_updated_at = now(), updated_at = now()
    where user_id = p_user;
end;
$$;

-- Concede XP (com level up), ouro e item. Retorna o nº de níveis ganhos.
create or replace function public.grant_rewards(
  p_user uuid, p_xp int, p_gold int, p_item text, p_reason text, p_ref text
) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_xp bigint;
  v_level int;
  v_ups int := 0;
begin
  if p_xp < 0 or p_gold < 0 then raise exception 'negative_reward'; end if;

  select * into c from public.characters where user_id = p_user for update;
  v_xp := c.xp + p_xp;
  v_level := c.level;
  while v_level < 200 and v_xp >= public.f_xp_next(v_level) loop
    v_xp := v_xp - public.f_xp_next(v_level);
    v_level := v_level + 1;
    v_ups := v_ups + 1;
  end loop;

  update public.characters set
    xp = v_xp,
    level = v_level,
    attribute_points = attribute_points + v_ups * 3,
    -- Level up enche a vida.
    hp = case when v_ups > 0 then public.f_max_hp(c.con, v_level) else hp end,
    hp_updated_at = case when v_ups > 0 then now() else hp_updated_at end,
    updated_at = now()
  where user_id = p_user;

  if p_gold > 0 then
    perform public.wallet_apply(p_user, 'gold', p_gold, p_reason, p_ref);
  end if;

  if p_item is not null then
    perform public.give_item(p_user, p_item, 1);
  end if;

  return v_ups;
end;
$$;

-- Adiciona item ao inventário (consumíveis empilham).
create or replace function public.give_item(p_user uuid, p_item text, p_qty int) returns void
language plpgsql security definer set search_path = '' as $$
declare v_kind text; v_slot text;
begin
  select kind, data->>'slot' into v_kind, v_slot from public.items where id = p_item;
  if v_kind is null then raise exception 'unknown_item'; end if;

  if v_kind = 'consumable' then
    update public.inventory set qty = qty + p_qty where user_id = p_user and item_id = p_item;
    if found then return; end if;
    insert into public.inventory (user_id, item_id, qty) values (p_user, p_item, p_qty);
  else
    insert into public.inventory (user_id, item_id, qty, slot) select p_user, p_item, 1, v_slot from generate_series(1, p_qty);
  end if;
end;
$$;

-- Consome 1 unidade de um consumível. Retorna false se não tiver.
create or replace function public.consume_item(p_user uuid, p_item text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_qty int;
begin
  select id, qty into v_id, v_qty from public.inventory where user_id = p_user and item_id = p_item for update;
  if v_id is null then return false; end if;
  if v_qty > 1 then update public.inventory set qty = qty - 1 where id = v_id;
  else delete from public.inventory where id = v_id; end if;
  return true;
end;
$$;

-- Equipa / desequipa.
create or replace function public.toggle_equip(p_user uuid, p_inventory_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare inv public.inventory;
begin
  select * into inv from public.inventory where id = p_inventory_id and user_id = p_user for update;
  if not found then raise exception 'not_owner'; end if;
  if inv.slot is null then raise exception 'not_equippable'; end if;

  if inv.equipped then
    update public.inventory set equipped = false where id = inv.id;
    return false;
  end if;
  update public.inventory set equipped = false where user_id = p_user and slot = inv.slot and equipped;
  update public.inventory set equipped = true where id = inv.id;
  return true;
end;
$$;

-- Distribui pontos de atributo.
create or replace function public.spend_attribute_points(
  p_user uuid, p_str int, p_dex int, p_con int, p_intel int, p_wis int, p_cha int
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_total int := p_str + p_dex + p_con + p_intel + p_wis + p_cha;
begin
  if least(p_str, p_dex, p_con, p_intel, p_wis, p_cha) < 0 or v_total <= 0 then raise exception 'invalid_points'; end if;
  select * into c from public.characters where user_id = p_user for update;
  if c.attribute_points < v_total then raise exception 'not_enough_points'; end if;
  update public.characters set
    str = str + p_str, dex = dex + p_dex, con = con + p_con,
    intel = intel + p_intel, wis = wis + p_wis, cha = cha + p_cha,
    attribute_points = attribute_points - v_total, updated_at = now()
  where user_id = p_user;
end;
$$;

-- Inicia missão: gasta energia + cria a run com recompensa já sorteada.
create or replace function public.start_quest(
  p_user uuid, p_quest text, p_energy int, p_duration_sec int, p_rewards jsonb
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if exists (select 1 from public.quest_runs where user_id = p_user and status = 'running') then
    raise exception 'quest_already_running';
  end if;
  if exists (select 1 from public.battles where user_id = p_user and status = 'active') then
    raise exception 'in_battle';
  end if;
  perform public.spend_energy(p_user, p_energy);
  insert into public.quest_runs (user_id, quest_id, ends_at, rewards)
    values (p_user, p_quest, now() + make_interval(secs => p_duration_sec), p_rewards)
    returning id into v_id;
  return v_id;
end;
$$;

-- Resgata missão concluída (só depois de ends_at, pelo relógio do banco).
create or replace function public.claim_quest(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r public.quest_runs;
  v_ups int;
begin
  select * into r from public.quest_runs where user_id = p_user and status = 'running' for update;
  if not found then raise exception 'no_quest'; end if;
  if now() < r.ends_at then raise exception 'quest_not_finished'; end if;

  update public.quest_runs set status = 'claimed' where id = r.id;
  v_ups := public.grant_rewards(
    p_user, (r.rewards->>'xp')::int, (r.rewards->>'gold')::int, r.rewards->>'item', 'quest:' || r.quest_id, 'quest:' || r.id
  );
  return r.rewards || jsonb_build_object('levelUps', v_ups);
end;
$$;

-- Atualiza ranking PVP dos dois lados.
create or replace function public.apply_pvp_result(p_winner uuid, p_loser uuid, p_delta int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Ordem fixa de lock evita deadlock entre duas lutas cruzadas.
  perform 1 from public.characters where user_id in (p_winner, p_loser) order by user_id for update;
  update public.characters set pvp_rating = pvp_rating + p_delta, pvp_wins = pvp_wins + 1 where user_id = p_winner;
  update public.characters set pvp_rating = greatest(0, pvp_rating - p_delta), pvp_losses = pvp_losses + 1 where user_id = p_loser;
end;
$$;

-- Ranking público (apenas colunas seguras).
create or replace view public.ranking as
  select name, race, level, pvp_rating, pvp_wins, pvp_losses
  from public.characters order by pvp_rating desc, level desc;
revoke all on public.ranking from anon, authenticated;
grant select on public.ranking to service_role;

do $$
declare f text;
begin
  foreach f in array array[
    'spend_energy(uuid,int)', 'set_hp(uuid,int)', 'grant_rewards(uuid,int,int,text,text,text)',
    'give_item(uuid,text,int)', 'consume_item(uuid,text)', 'toggle_equip(uuid,uuid)',
    'spend_attribute_points(uuid,int,int,int,int,int,int)', 'start_quest(uuid,text,int,int,jsonb)',
    'claim_quest(uuid)', 'apply_pvp_result(uuid,uuid,int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- Starter kit: espada + 3 poções para quem cria personagem a partir de agora.
create or replace function public.create_character(
  p_user uuid, p_name text, p_race text, p_region text, p_gender text,
  p_str int, p_dex int, p_con int, p_int int, p_wis int, p_cha int,
  p_hp int, p_energy int, p_starting_gold int
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  insert into public.wallets (user_id) values (p_user) on conflict do nothing;
  insert into public.characters
    (user_id, name, race, region, gender, str, dex, con, intel, wis, cha, hp, energy)
  values
    (p_user, p_name, p_race, p_region, p_gender, p_str, p_dex, p_con, p_int, p_wis, p_cha, p_hp, p_energy)
  returning id into v_id;
  if p_starting_gold > 0 then
    perform public.wallet_apply(p_user, 'gold', p_starting_gold, 'starting_gold', 'start:' || p_user::text);
  end if;
  perform public.give_item(p_user, 'espada_curta', 1);
  perform public.give_item(p_user, 'pocao_vida', 3);
  return v_id;
end;
$$;

-- >>> 0003_economy.sql
-- =====================================================================
-- Aethelgard Online — Fase 3: economia, loja e pagamentos
-- =====================================================================
-- Gemas (premium) SÓ entram na carteira por:
--   1) fulfill_payment()  — chamado pelo webhook assinado do gateway
--   2) recompensas do jogo (login diário)
-- Nunca por pedido do navegador.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Cosméticos
-- ---------------------------------------------------------------------
alter table public.characters
  add column equipped_frame text,
  add column equipped_title text,
  add column equipped_skin  text,
  add column xp_boost_until timestamptz;

create table public.owned_cosmetics (
  user_id      uuid not null references auth.users (id) on delete cascade,
  cosmetic_id  text not null,
  acquired_at  timestamptz not null default now(),
  primary key (user_id, cosmetic_id)
);

-- ---------------------------------------------------------------------
-- Contadores por jogador (recargas do dia, ofertas diárias, login)
-- ---------------------------------------------------------------------
create table public.user_counters (
  user_id  uuid not null references auth.users (id) on delete cascade,
  key      text not null,
  day      date not null default (now() at time zone 'utc')::date,
  value    int  not null default 0,
  primary key (user_id, key, day)
);

-- ---------------------------------------------------------------------
-- Ofertas de estoque limitado GLOBAL (escassez real, compartilhada)
-- ---------------------------------------------------------------------
create table public.limited_offers (
  id            text primary key,
  cosmetic_id   text,
  item_id       text references public.items (id),
  item_qty      int  not null default 1,
  price_gems    int  not null check (price_gems > 0),
  stock_total   int  not null check (stock_total > 0),
  sold          int  not null default 0,
  per_user      int  not null default 1,
  starts_at     timestamptz not null default now(),
  ends_at       timestamptz not null,
  check (sold <= stock_total),
  check ((cosmetic_id is null) <> (item_id is null))
);

create table public.offer_purchases (
  user_id    uuid not null references auth.users (id) on delete cascade,
  offer_id   text not null references public.limited_offers (id),
  bought_at  timestamptz not null default now()
);
create index offer_purchases_idx on public.offer_purchases (user_id, offer_id);

-- ---------------------------------------------------------------------
-- Pagamentos com dinheiro real
-- ---------------------------------------------------------------------
create table public.payments (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid        not null references auth.users (id) on delete cascade,
  provider             text        not null check (provider in ('stripe', 'mercadopago', 'dev')),
  product_id           text        not null,
  currency             text        not null check (currency in ('BRL', 'USD')),
  amount_cents         int         not null check (amount_cents > 0),
  gems                 int         not null check (gems >= 0),
  status               text        not null default 'pending' check (status in ('pending', 'paid', 'refunded', 'failed')),
  checkout_ref         text unique,           -- id da sessão/preferência
  provider_payment_id  text unique,           -- id do pagamento confirmado
  bonus_gems           int         not null default 0,
  created_at           timestamptz not null default now(),
  paid_at              timestamptz,
  refunded_at          timestamptz
);
create index payments_user_idx on public.payments (user_id, created_at desc);

-- RLS
alter table public.owned_cosmetics  enable row level security;
alter table public.user_counters    enable row level security;
alter table public.limited_offers   enable row level security;
alter table public.offer_purchases  enable row level security;
alter table public.payments         enable row level security;

create policy "own cosmetics"   on public.owned_cosmetics for select to authenticated using (user_id = auth.uid());
create policy "own counters"    on public.user_counters   for select to authenticated using (user_id = auth.uid());
create policy "offers public"   on public.limited_offers  for select to authenticated using (true);
create policy "own offer buys"  on public.offer_purchases for select to authenticated using (user_id = auth.uid());
create policy "own payments"    on public.payments        for select to authenticated using (user_id = auth.uid());

revoke insert, update, delete, truncate on public.owned_cosmetics, public.user_counters, public.limited_offers,
  public.offer_purchases, public.payments from anon, authenticated;
revoke all on public.owned_cosmetics, public.user_counters, public.limited_offers, public.offer_purchases, public.payments from anon;
grant select on public.owned_cosmetics, public.user_counters, public.limited_offers, public.offer_purchases, public.payments to authenticated;

-- =====================================================================
-- FUNÇÕES
-- =====================================================================

-- Débito com mensagem amigável quando falta saldo.
create or replace function public.charge(p_user uuid, p_currency text, p_cost int, p_reason text, p_ref text default null)
returns bigint
language plpgsql security definer set search_path = '' as $$
begin
  if p_cost <= 0 then raise exception 'invalid_cost'; end if;
  return public.wallet_apply(p_user, p_currency, -p_cost, p_reason, p_ref);
exception when check_violation then
  raise exception 'insufficient_funds';
end;
$$;

-- Incrementa contador diário e retorna o valor ANTES do incremento.
create or replace function public.bump_counter(p_user uuid, p_key text) returns int
language plpgsql security definer set search_path = '' as $$
declare v int;
begin
  insert into public.user_counters (user_id, key, value) values (p_user, p_key, 1)
    on conflict (user_id, key, day) do update set value = public.user_counters.value + 1
    returning value - 1 into v;
  return v;
end;
$$;

-- Recarga de energia: preço sobe a cada uso no mesmo dia (10, 20, 30... máx 50).
create or replace function public.refill_energy(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_used int;
  v_price int;
  v_max int;
begin
  select * into c from public.characters where user_id = p_user for update;
  v_max := public.f_max_energy(c.dex, c.level);
  if public.f_regen(c.energy, c.energy_updated_at, v_max, 180) >= v_max then raise exception 'energy_full'; end if;

  v_used := public.bump_counter(p_user, 'energy_refill');
  v_price := least(50, 10 * (v_used + 1));
  perform public.charge(p_user, 'gems', v_price, 'energy_refill');

  update public.characters set energy = v_max, energy_updated_at = now(), updated_at = now() where user_id = p_user;
  return jsonb_build_object('price', v_price, 'energy', v_max);
end;
$$;

-- Terminar missão agora: 1 gema a cada 5 min restantes (mín. 1).
create or replace function public.rush_quest(p_user uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare r public.quest_runs; v_price int;
begin
  select * into r from public.quest_runs where user_id = p_user and status = 'running' for update;
  if not found then raise exception 'no_quest'; end if;
  if r.ends_at <= now() then raise exception 'quest_already_done'; end if;
  v_price := greatest(1, ceil(extract(epoch from (r.ends_at - now())) / 300.0)::int);
  perform public.charge(p_user, 'gems', v_price, 'quest_rush', 'rush:' || r.id);
  update public.quest_runs set ends_at = now() where id = r.id;
  return v_price;
end;
$$;

-- Compra de cosmético do catálogo (preço vem do catálogo do servidor).
create or replace function public.buy_cosmetic(p_user uuid, p_cosmetic text, p_currency text, p_price int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.owned_cosmetics where user_id = p_user and cosmetic_id = p_cosmetic) then
    raise exception 'already_owned';
  end if;
  perform public.charge(p_user, p_currency, p_price, 'cosmetic:' || p_cosmetic);
  insert into public.owned_cosmetics (user_id, cosmetic_id) values (p_user, p_cosmetic);
end;
$$;

create or replace function public.equip_cosmetic(p_user uuid, p_kind text, p_cosmetic text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_cosmetic is not null and not exists (
    select 1 from public.owned_cosmetics where user_id = p_user and cosmetic_id = p_cosmetic
  ) then raise exception 'not_owner'; end if;
  if p_kind = 'frame' then update public.characters set equipped_frame = p_cosmetic where user_id = p_user;
  elsif p_kind = 'title' then update public.characters set equipped_title = p_cosmetic where user_id = p_user;
  elsif p_kind = 'skin' then update public.characters set equipped_skin = p_cosmetic where user_id = p_user;
  else raise exception 'invalid_kind'; end if;
end;
$$;

-- Itens / conveniência com limite diário por jogador.
create or replace function public.buy_daily(
  p_user uuid, p_key text, p_limit int, p_currency text, p_price int, p_item text, p_qty int, p_boost_minutes int
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.bump_counter(p_user, 'deal:' || p_key) >= p_limit then raise exception 'daily_limit'; end if;
  perform public.charge(p_user, p_currency, p_price, 'shop:' || p_key);
  if p_item is not null then perform public.give_item(p_user, p_item, p_qty); end if;
  if p_boost_minutes > 0 then
    update public.characters
      set xp_boost_until = greatest(coalesce(xp_boost_until, now()), now()) + make_interval(mins => p_boost_minutes)
      where user_id = p_user;
  end if;
end;
$$;

-- Oferta de estoque limitado: trava a linha da oferta (sem overselling).
create or replace function public.buy_limited_offer(p_user uuid, p_offer text) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.limited_offers; v_mine int;
begin
  select * into o from public.limited_offers where id = p_offer for update;
  if not found then raise exception 'unknown_offer'; end if;
  if now() < o.starts_at or now() > o.ends_at then raise exception 'offer_expired'; end if;
  if o.sold >= o.stock_total then raise exception 'sold_out'; end if;
  select count(*) into v_mine from public.offer_purchases where user_id = p_user and offer_id = p_offer;
  if v_mine >= o.per_user then raise exception 'daily_limit'; end if;
  if o.cosmetic_id is not null and exists (select 1 from public.owned_cosmetics where user_id = p_user and cosmetic_id = o.cosmetic_id) then
    raise exception 'already_owned';
  end if;

  perform public.charge(p_user, 'gems', o.price_gems, 'offer:' || o.id);
  update public.limited_offers set sold = sold + 1 where id = o.id;
  insert into public.offer_purchases (user_id, offer_id) values (p_user, o.id);
  if o.cosmetic_id is not null then
    insert into public.owned_cosmetics (user_id, cosmetic_id) values (p_user, o.cosmetic_id);
  else
    perform public.give_item(p_user, o.item_id, o.item_qty);
  end if;
end;
$$;

-- Login diário em sequência (ciclo de 7 dias).
create or replace function public.claim_daily_login(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := (now() at time zone 'utc')::date;
  v_yesterday_streak int;
  v_streak int;
  v_day int;
  v_gold int;
  v_gems int;
begin
  if exists (select 1 from public.user_counters where user_id = p_user and key = 'login' and day = v_today) then
    raise exception 'already_claimed';
  end if;
  select value into v_yesterday_streak from public.user_counters where user_id = p_user and key = 'login' and day = v_today - 1;
  v_streak := coalesce(v_yesterday_streak, 0) + 1;
  insert into public.user_counters (user_id, key, day, value) values (p_user, 'login', v_today, v_streak);

  v_day := ((v_streak - 1) % 7) + 1;
  v_gold := (array[50, 75, 100, 125, 150, 200, 300])[v_day];
  v_gems := case v_day when 3 then 2 when 5 then 3 when 7 then 10 else 0 end;

  perform public.wallet_apply(p_user, 'gold', v_gold, 'daily_login', 'login:' || p_user || ':' || v_today);
  if v_gems > 0 then
    perform public.wallet_apply(p_user, 'gems', v_gems, 'daily_login', 'login-gems:' || p_user || ':' || v_today);
  end if;
  if v_day = 4 then perform public.give_item(p_user, 'pocao_vida', 2); end if;

  return jsonb_build_object('streak', v_streak, 'day', v_day, 'gold', v_gold, 'gems', v_gems);
end;
$$;

-- Confirmação de pagamento (chamada SÓ pelo webhook verificado).
-- Idempotente: o mesmo webhook pode chegar várias vezes.
create or replace function public.fulfill_payment(
  p_payment uuid, p_provider_payment_id text, p_amount_cents int, p_currency text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p public.payments;
  v_bonus int := 0;
  v_first boolean;
begin
  select * into p from public.payments where id = p_payment for update;
  if not found then raise exception 'unknown_payment'; end if;
  if p.status = 'paid' then return jsonb_build_object('already', true); end if;
  if p.status <> 'pending' then raise exception 'payment_not_pending'; end if;

  -- O valor pago TEM que bater com o que foi cobrado.
  if p_amount_cents <> p.amount_cents or upper(p_currency) <> p.currency then
    raise exception 'amount_mismatch';
  end if;

  -- Bônus de primeira compra: dobra as gemas (não vale para o pacote inicial).
  select not exists (select 1 from public.payments where user_id = p.user_id and status in ('paid', 'refunded')) into v_first;
  if v_first and p.product_id <> 'starter' then v_bonus := p.gems; end if;

  update public.payments
    set status = 'paid', provider_payment_id = p_provider_payment_id, paid_at = now(), bonus_gems = v_bonus
    where id = p.id;

  perform public.wallet_apply(p.user_id, 'gems', p.gems + v_bonus, 'purchase:' || p.product_id, 'pay:' || p.id);

  if p.product_id = 'starter' then
    perform public.give_item(p.user_id, 'peitoral_anao', 1);
    perform public.give_item(p.user_id, 'pocao_vida', 5);
    insert into public.owned_cosmetics (user_id, cosmetic_id) values (p.user_id, 'title_pioneiro') on conflict do nothing;
  end if;

  return jsonb_build_object('gems', p.gems + v_bonus, 'bonus', v_bonus);
end;
$$;

-- Estorno/chargeback: remove as gemas (até o saldo disponível).
create or replace function public.refund_payment(p_provider_payment_id text) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.payments; v_bal bigint; v_take bigint;
begin
  select * into p from public.payments where provider_payment_id = p_provider_payment_id for update;
  if not found or p.status <> 'paid' then return; end if;
  update public.payments set status = 'refunded', refunded_at = now() where id = p.id;
  select gems into v_bal from public.wallets where user_id = p.user_id for update;
  v_take := least(v_bal, p.gems + p.bonus_gems);
  if v_take > 0 then
    perform public.wallet_apply(p.user_id, 'gems', -v_take, 'refund', 'refund:' || p.id);
  end if;
  -- Gastou as gemas e pediu estorno? Marca a conta para revisão.
  if v_take < p.gems + p.bonus_gems then
    update public.profiles set is_banned = true where id = p.user_id;
  end if;
end;
$$;

-- Bônus de XP (poção de sabedoria) aplicado nas recompensas.
create or replace function public.grant_rewards(
  p_user uuid, p_xp int, p_gold int, p_item text, p_reason text, p_ref text
) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_xp bigint;
  v_level int;
  v_ups int := 0;
  v_gain int := p_xp;
begin
  if p_xp < 0 or p_gold < 0 then raise exception 'negative_reward'; end if;
  select * into c from public.characters where user_id = p_user for update;
  if c.xp_boost_until is not null and c.xp_boost_until > now() then v_gain := round(p_xp * 1.5); end if;

  v_xp := c.xp + v_gain;
  v_level := c.level;
  while v_level < 200 and v_xp >= public.f_xp_next(v_level) loop
    v_xp := v_xp - public.f_xp_next(v_level);
    v_level := v_level + 1;
    v_ups := v_ups + 1;
  end loop;

  update public.characters set
    xp = v_xp, level = v_level,
    attribute_points = attribute_points + v_ups * 3,
    hp = case when v_ups > 0 then public.f_max_hp(c.con, v_level) else hp end,
    hp_updated_at = case when v_ups > 0 then now() else hp_updated_at end,
    updated_at = now()
  where user_id = p_user;

  if p_gold > 0 then perform public.wallet_apply(p_user, 'gold', p_gold, p_reason, p_ref); end if;
  if p_item is not null then perform public.give_item(p_user, p_item, 1); end if;
  return v_ups;
end;
$$;

-- Ranking agora mostra título e moldura.
drop view if exists public.ranking;
create view public.ranking as
  select name, race, gender, level, pvp_rating, pvp_wins, pvp_losses, equipped_title, equipped_frame, equipped_skin
  from public.characters order by pvp_rating desc, level desc;
revoke all on public.ranking from anon, authenticated;
grant select on public.ranking to service_role;

-- Ofertas limitadas iniciais (edite/rotacione pelo SQL Editor).
insert into public.limited_offers (id, cosmetic_id, price_gems, stock_total, per_user, ends_at) values
  ('lancamento_moldura_dragao', 'frame_dragao', 400, 500, 1, now() + interval '14 days'),
  ('lancamento_skin_vorlag',    'skin_vorlag',  900, 200, 1, now() + interval '14 days')
on conflict (id) do nothing;

do $$
declare f text;
begin
  foreach f in array array[
    'charge(uuid,text,int,text,text)', 'bump_counter(uuid,text)', 'refill_energy(uuid)', 'rush_quest(uuid)',
    'buy_cosmetic(uuid,text,text,int)', 'equip_cosmetic(uuid,text,text)',
    'buy_daily(uuid,text,int,text,int,text,int,int)', 'buy_limited_offer(uuid,text)', 'claim_daily_login(uuid)',
    'fulfill_payment(uuid,text,int,text)', 'refund_payment(text)', 'grant_rewards(uuid,int,int,text,text,text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- Ícone novo da poção (gerado no Canva).
update public.items set data = jsonb_set(data, '{image}', '"/assets/shop/potion_hp.webp"') where id = 'pocao_vida';

-- >>> 0004_progression.sql
-- =====================================================================
-- Aethelgard Online — Missões diárias, conquistas e ferreiro
-- =====================================================================

alter table public.characters
  add column quests_done  int not null default 0,
  add column bosses_slain int not null default 0;

-- Recompensas já resgatadas (diárias e conquistas). A PK garante
-- que cada recompensa só pode ser resgatada uma vez.
create table public.reward_claims (
  user_id     uuid not null references auth.users (id) on delete cascade,
  claim_key   text not null,          -- ex.: 'daily:2026-11-05:quests'  /  'ach:level_10'
  claimed_at  timestamptz not null default now(),
  primary key (user_id, claim_key)
);
alter table public.reward_claims enable row level security;
create policy "own claims" on public.reward_claims for select to authenticated using (user_id = auth.uid());
revoke insert, update, delete, truncate on public.reward_claims from anon, authenticated;
revoke all on public.reward_claims from anon;
grant select on public.reward_claims to authenticated;

-- Soma N num contador diário (eventos: missões, vitórias, energia gasta…).
create or replace function public.add_counter(p_user uuid, p_key text, p_amount int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.user_counters (user_id, key, value) values (p_user, p_key, p_amount)
    on conflict (user_id, key, day) do update set value = public.user_counters.value + p_amount;
end;
$$;

-- Registra eventos de jogo (estatística vitalícia + contador do dia).
create or replace function public.record_event(p_user uuid, p_event text, p_amount int default 1) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.add_counter(p_user, 'ev:' || p_event, p_amount);
  if p_event = 'pve_win' then
    update public.characters set pve_wins = pve_wins + 1 where user_id = p_user;
  elsif p_event = 'boss_win' then
    update public.characters set bosses_slain = bosses_slain + 1 where user_id = p_user;
  elsif p_event = 'quest' then
    update public.characters set quests_done = quests_done + 1 where user_id = p_user;
  end if;
end;
$$;

-- Resgate único. O backend já validou a condição (meta atingida);
-- a PK de reward_claims impede resgate duplo mesmo com cliques simultâneos.
create or replace function public.claim_reward(
  p_user uuid, p_key text, p_gold int, p_gems int, p_xp int, p_cosmetic text
) returns int
language plpgsql security definer set search_path = '' as $$
declare v_ups int := 0;
begin
  begin
    insert into public.reward_claims (user_id, claim_key) values (p_user, p_key);
  exception when unique_violation then
    raise exception 'already_claimed';
  end;
  if p_gems > 0 then perform public.wallet_apply(p_user, 'gems', p_gems, 'reward:' || p_key, 'reward-gems:' || p_user || ':' || p_key); end if;
  if p_xp > 0 or p_gold > 0 then
    v_ups := public.grant_rewards(p_user, p_xp, p_gold, null, 'reward:' || p_key, 'reward-gold:' || p_user || ':' || p_key);
  end if;
  if p_cosmetic is not null then
    insert into public.owned_cosmetics (user_id, cosmetic_id) values (p_user, p_cosmetic) on conflict do nothing;
  end if;
  return v_ups;
end;
$$;

-- Gasto de energia passa a contar para as diárias.
create or replace function public.spend_energy(p_user uuid, p_amount int) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_now_energy int;
  v_max int;
begin
  select * into c from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  v_max := public.f_max_energy(c.dex, c.level);
  v_now_energy := public.f_regen(c.energy, c.energy_updated_at, v_max, 180);
  if v_now_energy < p_amount then raise exception 'not_enough_energy'; end if;
  update public.characters set
    energy = v_now_energy - p_amount,
    energy_updated_at = case
      when v_now_energy >= v_max then now()
      else c.energy_updated_at + make_interval(secs => (v_now_energy - c.energy) * 180)
    end,
    updated_at = now()
  where user_id = p_user;
  perform public.add_counter(p_user, 'ev:energy', p_amount);
  return v_now_energy - p_amount;
end;
$$;

-- Missão resgatada conta para diárias/conquistas.
create or replace function public.claim_quest(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.quest_runs; v_ups int;
begin
  select * into r from public.quest_runs where user_id = p_user and status = 'running' for update;
  if not found then raise exception 'no_quest'; end if;
  if now() < r.ends_at then raise exception 'quest_not_finished'; end if;
  update public.quest_runs set status = 'claimed' where id = r.id;
  v_ups := public.grant_rewards(
    p_user, (r.rewards->>'xp')::int, (r.rewards->>'gold')::int, r.rewards->>'item', 'quest:' || r.quest_id, 'quest:' || r.id
  );
  perform public.record_event(p_user, 'quest');
  return r.rewards || jsonb_build_object('levelUps', v_ups);
end;
$$;

-- ---------------------------------------------------------------------
-- Ferreiro: comprar e vender equipamentos por ouro
-- ---------------------------------------------------------------------
create or replace function public.buy_item(p_user uuid, p_item text, p_price int, p_qty int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.charge(p_user, 'gold', p_price, 'smith:buy:' || p_item);
  perform public.give_item(p_user, p_item, p_qty);
end;
$$;

-- Vende 1 unidade (item não equipado). Preço de venda vem do backend.
create or replace function public.sell_item(p_user uuid, p_inventory_id uuid, p_price int) returns text
language plpgsql security definer set search_path = '' as $$
declare inv public.inventory;
begin
  if p_price <= 0 then raise exception 'invalid_cost'; end if;
  select * into inv from public.inventory where id = p_inventory_id and user_id = p_user for update;
  if not found then raise exception 'not_owner'; end if;
  if inv.equipped then raise exception 'item_equipped'; end if;
  if inv.qty > 1 then update public.inventory set qty = qty - 1 where id = inv.id;
  else delete from public.inventory where id = inv.id; end if;
  perform public.wallet_apply(p_user, 'gold', p_price, 'smith:sell:' || inv.item_id);
  return inv.item_id;
end;
$$;

-- Novos equipamentos (artes já existentes no projeto).
insert into public.items (id, name, kind, rarity, data) values
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('martelo_forja',         'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('foco_arcano',           'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

do $$
declare f text;
begin
  foreach f in array array[
    'add_counter(uuid,text,int)', 'record_event(uuid,text,int)', 'claim_reward(uuid,text,int,int,int,text)',
    'spend_energy(uuid,int)', 'claim_quest(uuid)', 'buy_item(uuid,text,int,int)', 'sell_item(uuid,uuid,int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0005_webp_images.sql
-- Imagens convertidas de PNG para WebP (97 MB -> 5 MB).
-- Atualiza caminhos gravados no banco (itens e estado de batalhas antigas).
update public.items set data = jsonb_set(data, '{image}', to_jsonb(replace(data->>'image', '.png', '.webp')))
  where data->>'image' like '%.png';
update public.battles set state = jsonb_set(state, '{enemy,image}', to_jsonb(replace(state#>>'{enemy,image}', '.png', '.webp')))
  where status = 'active' and state#>>'{enemy,image}' like '%.png';

-- >>> 0006_weekly_ranking.sql
-- =====================================================================
-- Ranking semanal (temporada de segunda 00:00 UTC a domingo 23:59 UTC)
-- =====================================================================
-- Pontuação calculada a partir dos contadores diários já gravados
-- pelas funções do jogo (sem tabela extra, sem cron):
--   vitória PVP = 10 · chefe derrotado = 8 · missão concluída = 4 · caçada vencida = 2
-- As recompensas são resgatadas pelo jogador na semana seguinte
-- (claim_reward com a chave 'week:AAAA-MM-DD', que só pode ser usada 1 vez).

create or replace function public.weekly_scores(p_start date)
returns table (user_id uuid, score bigint)
language sql stable security definer set search_path = '' as $$
  select c.user_id,
         sum(case c.key
               when 'ev:pvp_win'  then 10 * c.value
               when 'ev:boss_win' then 8 * c.value
               when 'ev:quest'    then 4 * c.value
               when 'ev:pve_win'  then 2 * c.value
               else 0 end)::bigint as score
  from public.user_counters c
  where c.day between p_start and p_start + 6
    and c.key in ('ev:pvp_win', 'ev:boss_win', 'ev:quest', 'ev:pve_win')
  group by c.user_id
  having sum(c.value) > 0;
$$;

create index if not exists user_counters_day_key_idx on public.user_counters (day, key);

-- Título exclusivo do campeão (concedido pelo resgate da recompensa).
revoke execute on function public.weekly_scores(date) from public, anon, authenticated;
grant execute on function public.weekly_scores(date) to service_role;

-- >>> 0007_daily_login_streak.sql
-- =====================================================================
-- Login diário: ciclo de 7 dias + marcos de sequência (14 e 30 dias)
-- =====================================================================
create or replace function public.claim_daily_login(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := (now() at time zone 'utc')::date;
  v_prev int;
  v_streak int;
  v_day int;
  v_gold int;
  v_gems int;
  v_milestone text;
begin
  if exists (select 1 from public.user_counters where user_id = p_user and key = 'login' and day = v_today) then
    raise exception 'already_claimed';
  end if;
  select value into v_prev from public.user_counters where user_id = p_user and key = 'login' and day = v_today - 1;
  v_streak := coalesce(v_prev, 0) + 1;
  insert into public.user_counters (user_id, key, day, value) values (p_user, 'login', v_today, v_streak);

  -- Recompensa do ciclo de 7 dias (espelho de DAILY_LOGIN em catalog.ts).
  v_day := ((v_streak - 1) % 7) + 1;
  v_gold := (array[50, 75, 100, 125, 150, 200, 300])[v_day];
  v_gems := case v_day when 3 then 2 when 5 then 3 when 7 then 10 else 0 end;
  if v_day = 4 then perform public.give_item(p_user, 'pocao_vida', 2); end if;

  -- Marcos de sequência (espelho de LOGIN_MILESTONES).
  if v_streak = 14 then
    v_gems := v_gems + 15; v_milestone := 'streak_14';
  elsif v_streak = 30 then
    v_gems := v_gems + 30; v_milestone := 'streak_30';
    insert into public.owned_cosmetics (user_id, cosmetic_id) values (p_user, 'title_fiel') on conflict do nothing;
  end if;

  perform public.wallet_apply(p_user, 'gold', v_gold, 'daily_login', 'login:' || p_user || ':' || v_today);
  if v_gems > 0 then
    perform public.wallet_apply(p_user, 'gems', v_gems, 'daily_login', 'login-gems:' || p_user || ':' || v_today);
  end if;

  return jsonb_build_object('streak', v_streak, 'day', v_day, 'gold', v_gold, 'gems', v_gems,
                            'potions', case when v_day = 4 then 2 else 0 end, 'milestone', v_milestone);
end;
$$;
revoke execute on function public.claim_daily_login(uuid) from public, anon, authenticated;
grant execute on function public.claim_daily_login(uuid) to service_role;

-- >>> 0008_referrals.sql
-- =====================================================================
-- Indique um amigo
-- =====================================================================
-- Convidado: ganha 🪙 300 ao criar o herói pelo link.
-- Quem convidou: 💎 20 por convidado que chegar ao nível 5 (máx. 10 pagos),
-- resgatado com claim_reward (chave 'ref:<id do convidado>', uso único).
-- Exigir nível 5 dificulta contas falsas criadas só para ganhar gemas.

alter table public.characters add column referred_by uuid references auth.users (id) on delete set null;
create index characters_referred_by_idx on public.characters (referred_by);

create or replace function public.apply_referral(p_user uuid, p_referrer_name text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_ref uuid;
begin
  select user_id into v_ref from public.characters where lower(name::text) = lower(p_referrer_name);
  if v_ref is null or v_ref = p_user then return false; end if;
  update public.characters set referred_by = v_ref
    where user_id = p_user and referred_by is null
      and created_at > now() - interval '1 hour'; -- só logo após criar o herói
  if not found then return false; end if;
  perform public.wallet_apply(p_user, 'gold', 300, 'referral_welcome', 'ref-welcome:' || p_user);
  return true;
end;
$$;

revoke execute on function public.apply_referral(uuid, text) from public, anon, authenticated;
grant execute on function public.apply_referral(uuid, text) to service_role;

-- >>> 0009_guilds_chat.sql
-- =====================================================================
-- Guildas e chat
-- =====================================================================

-- ---------------------------------------------------------------------
-- GUILDAS
-- ---------------------------------------------------------------------
create table public.guilds (
  id            uuid primary key default gen_random_uuid(),
  name          citext      not null unique check (char_length(name) between 3 and 20 and name ~ '^[A-Za-zÀ-ÿ0-9 _]+$'),
  tag           text        not null unique check (tag ~ '^[A-Z0-9]{2,4}$'),
  description   text        not null default '' check (char_length(description) <= 200),
  level         int         not null default 1 check (level between 1 and 10),
  xp            bigint      not null default 0 check (xp >= 0),
  treasury      bigint      not null default 0 check (treasury >= 0),
  member_limit  int         not null default 20,
  created_at    timestamptz not null default now()
);

create table public.guild_members (
  user_id      uuid primary key references auth.users (id) on delete cascade,  -- 1 guilda por jogador
  guild_id     uuid        not null references public.guilds (id) on delete cascade,
  role         text        not null default 'member' check (role in ('leader', 'officer', 'member')),
  contributed  bigint      not null default 0,
  joined_at    timestamptz not null default now()
);
create index guild_members_guild_idx on public.guild_members (guild_id);
create unique index guild_one_leader on public.guild_members (guild_id) where role = 'leader';

alter table public.guilds        enable row level security;
alter table public.guild_members enable row level security;
-- Informação pública dentro do jogo (lista de guildas, membros).
create policy "guilds visible"  on public.guilds        for select to authenticated using (true);
create policy "members visible" on public.guild_members for select to authenticated using (true);
revoke insert, update, delete, truncate on public.guilds, public.guild_members from anon, authenticated;
revoke all on public.guilds, public.guild_members from anon;
grant select on public.guilds, public.guild_members to authenticated;

-- XP necessário para o próximo nível da guilda (espelho de guilds.ts).
create or replace function public.f_guild_xp_next(p_level int) returns bigint
language sql immutable as $$ select (1000 * p_level)::bigint $$;

-- Soma XP na guilda do jogador (se tiver) e sobe de nível.
create or replace function public.guild_add_xp(p_user uuid, p_xp int) returns void
language plpgsql security definer set search_path = '' as $$
declare g public.guilds;
begin
  select gu.* into g from public.guilds gu join public.guild_members m on m.guild_id = gu.id
    where m.user_id = p_user for update of gu;
  if not found or g.level >= 10 then return; end if;
  g.xp := g.xp + p_xp;
  while g.level < 10 and g.xp >= public.f_guild_xp_next(g.level) loop
    g.xp := g.xp - public.f_guild_xp_next(g.level);
    g.level := g.level + 1;
  end loop;
  if g.level >= 10 then g.xp := 0; end if;
  update public.guilds set xp = g.xp, level = g.level where id = g.id;
end;
$$;

create or replace function public.create_guild(p_user uuid, p_name text, p_tag text, p_description text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if exists (select 1 from public.guild_members where user_id = p_user) then raise exception 'already_in_guild'; end if;
  perform public.charge(p_user, 'gold', 1000, 'guild_create');
  begin
    insert into public.guilds (name, tag, description) values (p_name, upper(p_tag), coalesce(p_description, '')) returning id into v_id;
  exception when unique_violation then
    raise exception 'guild_name_taken';
  end;
  insert into public.guild_members (user_id, guild_id, role) values (p_user, v_id, 'leader');
  return v_id;
end;
$$;

create or replace function public.join_guild(p_user uuid, p_guild uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare g public.guilds; v_count int;
begin
  if exists (select 1 from public.guild_members where user_id = p_user) then raise exception 'already_in_guild'; end if;
  select * into g from public.guilds where id = p_guild for update;
  if not found then raise exception 'unknown_guild'; end if;
  select count(*) into v_count from public.guild_members where guild_id = p_guild;
  if v_count >= g.member_limit then raise exception 'guild_full'; end if;
  insert into public.guild_members (user_id, guild_id) values (p_user, p_guild);
end;
$$;

-- Sair. Se for o líder, a liderança passa para o oficial (ou membro) mais antigo;
-- se não houver ninguém, a guilda é desfeita.
create or replace function public.leave_guild(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; v_next uuid;
begin
  select * into m from public.guild_members where user_id = p_user for update;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = m.guild_id for update;
  delete from public.guild_members where user_id = p_user;
  if m.role = 'leader' then
    select user_id into v_next from public.guild_members where guild_id = m.guild_id
      order by (role = 'officer') desc, joined_at limit 1;
    if v_next is null then
      delete from public.guilds where id = m.guild_id;
    else
      update public.guild_members set role = 'leader' where user_id = v_next;
    end if;
  end if;
end;
$$;

-- Líder: promove/rebaixa/transfere. Líder ou oficial: expulsa membros comuns.
create or replace function public.guild_manage(p_actor uuid, p_target uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members; t public.guild_members;
begin
  if p_actor = p_target then raise exception 'invalid_target'; end if;
  select * into a from public.guild_members where user_id = p_actor;
  select * into t from public.guild_members where user_id = p_target for update;
  if a.guild_id is null or t.guild_id is null or a.guild_id <> t.guild_id then raise exception 'not_owner'; end if;

  if p_action = 'kick' then
    if not (a.role = 'leader' or (a.role = 'officer' and t.role = 'member')) then raise exception 'no_permission'; end if;
    delete from public.guild_members where user_id = p_target;
  elsif p_action in ('promote', 'demote', 'transfer') then
    if a.role <> 'leader' then raise exception 'no_permission'; end if;
    if p_action = 'promote' then update public.guild_members set role = 'officer' where user_id = p_target;
    elsif p_action = 'demote' then update public.guild_members set role = 'member' where user_id = p_target;
    else
      update public.guild_members set role = 'officer' where user_id = p_actor;
      update public.guild_members set role = 'leader' where user_id = p_target;
    end if;
  else
    raise exception 'invalid_action';
  end if;
end;
$$;

-- Doação de ouro ao cofre: 1 ouro = 1 XP de guilda.
create or replace function public.guild_donate(p_user uuid, p_amount int) returns void
language plpgsql security definer set search_path = '' as $$
declare v_guild uuid;
begin
  if p_amount < 10 then raise exception 'invalid_cost'; end if;
  select guild_id into v_guild from public.guild_members where user_id = p_user for update;
  if v_guild is null then raise exception 'not_in_guild'; end if;
  perform public.charge(p_user, 'gold', p_amount, 'guild_donate');
  update public.guilds set treasury = treasury + p_amount where id = v_guild;
  update public.guild_members set contributed = contributed + p_amount where user_id = p_user;
  perform public.guild_add_xp(p_user, p_amount);
end;
$$;

-- Atividade dos membros também dá XP à guilda.
create or replace function public.record_event(p_user uuid, p_event text, p_amount int default 1) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.add_counter(p_user, 'ev:' || p_event, p_amount);
  if p_event = 'pve_win' then
    update public.characters set pve_wins = pve_wins + 1 where user_id = p_user;
    perform public.guild_add_xp(p_user, 5);
  elsif p_event = 'boss_win' then
    update public.characters set bosses_slain = bosses_slain + 1 where user_id = p_user;
    perform public.guild_add_xp(p_user, 30);
  elsif p_event = 'quest' then
    update public.characters set quests_done = quests_done + 1 where user_id = p_user;
    perform public.guild_add_xp(p_user, 10);
  elsif p_event = 'pvp_win' then
    perform public.guild_add_xp(p_user, 15);
  end if;
end;
$$;

-- Bônus de XP: elixir (+50%) e guilda (+1% por nível da guilda).
create or replace function public.grant_rewards(
  p_user uuid, p_xp int, p_gold int, p_item text, p_reason text, p_ref text
) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_xp bigint; v_level int; v_ups int := 0;
  v_mult numeric := 1;
  v_glevel int;
begin
  if p_xp < 0 or p_gold < 0 then raise exception 'negative_reward'; end if;
  select * into c from public.characters where user_id = p_user for update;
  if c.xp_boost_until is not null and c.xp_boost_until > now() then v_mult := v_mult + 0.5; end if;
  select g.level into v_glevel from public.guilds g join public.guild_members m on m.guild_id = g.id where m.user_id = p_user;
  if v_glevel is not null then v_mult := v_mult + v_glevel * 0.01; end if;

  v_xp := c.xp + round(p_xp * v_mult);
  v_level := c.level;
  while v_level < 200 and v_xp >= public.f_xp_next(v_level) loop
    v_xp := v_xp - public.f_xp_next(v_level);
    v_level := v_level + 1;
    v_ups := v_ups + 1;
  end loop;

  update public.characters set
    xp = v_xp, level = v_level,
    attribute_points = attribute_points + v_ups * 3,
    hp = case when v_ups > 0 then public.f_max_hp(c.con, v_level) else hp end,
    hp_updated_at = case when v_ups > 0 then now() else hp_updated_at end,
    updated_at = now()
  where user_id = p_user;

  if p_gold > 0 then perform public.wallet_apply(p_user, 'gold', p_gold, p_reason, p_ref); end if;
  if p_item is not null then perform public.give_item(p_user, p_item, 1); end if;
  return v_ups;
end;
$$;

-- ---------------------------------------------------------------------
-- CHAT
-- ---------------------------------------------------------------------
create table public.chat_messages (
  id          bigint generated always as identity primary key,
  channel     text        not null check (channel = 'global' or channel like 'guild:%'),
  user_id     uuid        not null references auth.users (id) on delete cascade,
  name        text        not null,
  tag         text,
  title       text,
  frame       text,
  body        text        not null check (char_length(body) between 1 and 300),
  created_at  timestamptz not null default now()
);
create index chat_channel_idx on public.chat_messages (channel, id desc);

alter table public.chat_messages enable row level security;
-- Global: todos os jogadores logados. Guilda: só membros daquela guilda.
create policy "read chat" on public.chat_messages for select to authenticated using (
  channel = 'global'
  or channel = 'guild:' || (select m.guild_id::text from public.guild_members m where m.user_id = auth.uid())
);
revoke insert, update, delete, truncate on public.chat_messages from anon, authenticated;
revoke all on public.chat_messages from anon;
grant select on public.chat_messages to authenticated;

-- Envia mensagem (o backend já filtrou o texto e aplicou rate limit).
create or replace function public.post_chat(p_user uuid, p_channel text, p_body text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare c public.characters; v_tag text; v_guild uuid; v_id bigint;
begin
  if exists (select 1 from public.profiles where id = p_user and is_banned) then raise exception 'no_permission'; end if;
  select * into c from public.characters where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
  select m.guild_id, g.tag into v_guild, v_tag from public.guild_members m join public.guilds g on g.id = m.guild_id where m.user_id = p_user;
  if p_channel = 'guild' then
    if v_guild is null then raise exception 'not_in_guild'; end if;
    p_channel := 'guild:' || v_guild;
  elsif p_channel <> 'global' then
    raise exception 'invalid_action';
  end if;
  insert into public.chat_messages (channel, user_id, name, tag, title, frame, body)
    values (p_channel, p_user, c.name, v_tag, c.equipped_title, c.equipped_frame, p_body)
    returning id into v_id;
  -- Faxina ocasional: mantém só os últimos 3 dias.
  if random() < 0.02 then delete from public.chat_messages where created_at < now() - interval '3 days'; end if;
  return v_id;
end;
$$;

-- Tempo real (Supabase Realtime). Ignorado fora do Supabase.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    execute 'alter publication supabase_realtime add table public.chat_messages';
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'guild_add_xp(uuid,int)', 'create_guild(uuid,text,text,text)', 'join_guild(uuid,uuid)', 'leave_guild(uuid)',
    'guild_manage(uuid,uuid,text)', 'guild_donate(uuid,int)', 'record_event(uuid,text,int)',
    'grant_rewards(uuid,int,int,text,text,text)', 'post_chat(uuid,text,text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0010_guild_boss_war_moderation.sql
-- =====================================================================
-- Chefe de guilda, guerra de guildas e moderação do chat
-- =====================================================================

-- ---------------------------------------------------------------------
-- CHEFE DE GUILDA (um por guilda por semana; vida compartilhada)
-- ---------------------------------------------------------------------
create table public.guild_bosses (
  guild_id     uuid        not null references public.guilds (id) on delete cascade,
  week         date        not null,
  boss_id      text        not null,
  hp           bigint      not null check (hp >= 0),
  max_hp       bigint      not null check (max_hp > 0),
  defeated_at  timestamptz,
  primary key (guild_id, week)
);

create table public.guild_boss_hits (
  guild_id  uuid   not null references public.guilds (id) on delete cascade,
  week      date   not null,
  user_id   uuid   not null references auth.users (id) on delete cascade,
  damage    bigint not null default 0,
  attacks   int    not null default 0,
  primary key (guild_id, week, user_id)
);

alter table public.guild_bosses    enable row level security;
alter table public.guild_boss_hits enable row level security;
create policy "boss visible" on public.guild_bosses    for select to authenticated using (true);
create policy "hits visible" on public.guild_boss_hits for select to authenticated using (true);
revoke insert, update, delete, truncate on public.guild_bosses, public.guild_boss_hits from anon, authenticated;
revoke all on public.guild_bosses, public.guild_boss_hits from anon;
grant select on public.guild_bosses, public.guild_boss_hits to authenticated;

-- Registra um ataque. O dano é calculado no backend (combat.ts).
-- p_max_hp/p_boss_id só são usados se o chefe da semana ainda não existir.
create or replace function public.guild_boss_attack(
  p_user uuid, p_week date, p_boss_id text, p_max_hp bigint, p_damage bigint, p_daily_limit int, p_energy int
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_guild uuid; b public.guild_bosses; v_dealt bigint; v_used int;
begin
  select guild_id into v_guild from public.guild_members where user_id = p_user;
  if v_guild is null then raise exception 'not_in_guild'; end if;

  insert into public.guild_bosses (guild_id, week, boss_id, hp, max_hp)
    values (v_guild, p_week, p_boss_id, p_max_hp, p_max_hp) on conflict do nothing;
  select * into b from public.guild_bosses where guild_id = v_guild and week = p_week for update;
  if b.hp <= 0 then raise exception 'boss_defeated'; end if;

  if public.bump_counter(p_user, 'gboss') >= p_daily_limit then raise exception 'daily_limit'; end if;
  perform public.spend_energy(p_user, p_energy);

  v_dealt := least(b.hp, greatest(0, p_damage));
  update public.guild_bosses set hp = hp - v_dealt,
    defeated_at = case when hp - v_dealt <= 0 then now() else null end
    where guild_id = v_guild and week = p_week;
  insert into public.guild_boss_hits (guild_id, week, user_id, damage, attacks) values (v_guild, p_week, p_user, v_dealt, 1)
    on conflict (guild_id, week, user_id) do update set damage = public.guild_boss_hits.damage + v_dealt, attacks = public.guild_boss_hits.attacks + 1;

  perform public.guild_add_xp(p_user, 5);
  if b.hp - v_dealt <= 0 then
    perform public.guild_add_xp(p_user, 500); -- bônus para a guilda pela vitória
  end if;
  return jsonb_build_object('dealt', v_dealt, 'hp', b.hp - v_dealt, 'defeated', b.hp - v_dealt <= 0);
end;
$$;

-- ---------------------------------------------------------------------
-- GUERRA DE GUILDAS (pontuação semanal da guilda)
-- = soma dos pontos semanais dos membros atuais + 200 se derrotou o chefe
-- ---------------------------------------------------------------------
create or replace function public.guild_weekly_scores(p_start date)
returns table (guild_id uuid, score bigint)
language sql stable security definer set search_path = '' as $$
  with member_scores as (
    select m.guild_id, coalesce(sum(ws.score), 0) as s
    from public.guild_members m
    left join public.weekly_scores(p_start) ws on ws.user_id = m.user_id
    group by m.guild_id
  )
  select g.id,
         (coalesce(ms.s, 0) + case when gb.defeated_at is not null then 200 else 0 end)::bigint
  from public.guilds g
  left join member_scores ms on ms.guild_id = g.id
  left join public.guild_bosses gb on gb.guild_id = g.id and gb.week = p_start
  where coalesce(ms.s, 0) > 0 or gb.defeated_at is not null;
$$;

-- ---------------------------------------------------------------------
-- MODERAÇÃO
-- ---------------------------------------------------------------------
alter table public.profiles
  add column is_admin    boolean not null default false,
  add column muted_until timestamptz;

alter table public.chat_messages add column hidden boolean not null default false;

create table public.chat_reports (
  message_id  bigint      not null references public.chat_messages (id) on delete cascade,
  reporter    uuid        not null references auth.users (id) on delete cascade,
  reason      text        not null check (reason in ('ofensa', 'spam', 'golpe', 'outro')),
  created_at  timestamptz not null default now(),
  resolved    boolean     not null default false,
  primary key (message_id, reporter)
);
alter table public.chat_reports enable row level security;
revoke all on public.chat_reports from anon, authenticated;

-- Mensagens ocultas não aparecem para os outros (o autor ainda vê a própria).
drop policy "read chat" on public.chat_messages;
create policy "read chat" on public.chat_messages for select to authenticated using (
  (not hidden or user_id = auth.uid())
  and (channel = 'global'
       or channel = 'guild:' || (select m.guild_id::text from public.guild_members m where m.user_id = auth.uid()))
);

-- Denúncia: 3 denúncias de jogadores diferentes ocultam a mensagem automaticamente.
create or replace function public.report_message(p_user uuid, p_message bigint, p_reason text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_author uuid; v_count int;
begin
  select user_id into v_author from public.chat_messages where id = p_message;
  if v_author is null then raise exception 'not_owner'; end if;
  if v_author = p_user then raise exception 'invalid_target'; end if;
  insert into public.chat_reports (message_id, reporter, reason) values (p_message, p_user, p_reason) on conflict do nothing;
  select count(*) into v_count from public.chat_reports where message_id = p_message;
  if v_count >= 3 then update public.chat_messages set hidden = true where id = p_message; end if;
  return v_count >= 3;
end;
$$;

-- Ações de administrador.
create or replace function public.admin_moderate(p_admin uuid, p_target uuid, p_action text, p_minutes int, p_message bigint)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.profiles where id = p_admin and is_admin) then raise exception 'no_permission'; end if;
  if p_action = 'mute' then
    update public.profiles set muted_until = now() + make_interval(mins => greatest(1, p_minutes)) where id = p_target;
  elsif p_action = 'unmute' then
    update public.profiles set muted_until = null where id = p_target;
  elsif p_action = 'ban' then
    update public.profiles set is_banned = true where id = p_target;
    update public.chat_messages set hidden = true where user_id = p_target and created_at > now() - interval '3 days';
  elsif p_action = 'unban' then
    update public.profiles set is_banned = false where id = p_target;
  elsif p_action = 'hide' then
    update public.chat_messages set hidden = true where id = p_message;
  elsif p_action = 'restore' then
    update public.chat_messages set hidden = false where id = p_message;
  elsif p_action <> 'dismiss' then
    raise exception 'invalid_action';
  end if;
  if p_message is not null then update public.chat_reports set resolved = true where message_id = p_message; end if;
end;
$$;

-- post_chat passa a respeitar o silenciamento.
create or replace function public.post_chat(p_user uuid, p_channel text, p_body text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare c public.characters; v_tag text; v_guild uuid; v_id bigint; p public.profiles;
begin
  select * into p from public.profiles where id = p_user;
  if p.is_banned then raise exception 'no_permission'; end if;
  if p.muted_until is not null and p.muted_until > now() then raise exception 'muted'; end if;
  select * into c from public.characters where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
  select m.guild_id, g.tag into v_guild, v_tag from public.guild_members m join public.guilds g on g.id = m.guild_id where m.user_id = p_user;
  if p_channel = 'guild' then
    if v_guild is null then raise exception 'not_in_guild'; end if;
    p_channel := 'guild:' || v_guild;
  elsif p_channel <> 'global' then
    raise exception 'invalid_action';
  end if;
  insert into public.chat_messages (channel, user_id, name, tag, title, frame, body)
    values (p_channel, p_user, c.name, v_tag, c.equipped_title, c.equipped_frame, p_body)
    returning id into v_id;
  if random() < 0.02 then delete from public.chat_messages where created_at < now() - interval '3 days'; end if;
  return v_id;
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'guild_boss_attack(uuid,date,text,bigint,bigint,int,int)', 'guild_weekly_scores(date)',
    'report_message(uuid,bigint,text)', 'admin_moderate(uuid,uuid,text,int,bigint)', 'post_chat(uuid,text,text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- Para tornar alguém administrador (rode no SQL Editor):
--   update public.profiles set is_admin = true
--   where id = (select user_id from public.characters where name = 'SeuHeroi');

-- >>> 0011_events_upgrades_stats.sql
-- =====================================================================
-- Eventos temporários, aprimoramento de equipamentos e estatísticas
-- =====================================================================

-- ---------------------------------------------------------------------
-- EVENTOS: multiplicadores de XP / ouro por período (ou todo fim de semana)
-- ---------------------------------------------------------------------
create table public.game_events (
  id                 text primary key,
  name               text        not null,
  description        text        not null default '',
  kind               text        not null check (kind in ('xp', 'gold')),
  multiplier         numeric     not null check (multiplier between 1 and 5),
  starts_at          timestamptz,
  ends_at            timestamptz,
  recurring_weekend  boolean     not null default false,  -- sábado e domingo (UTC), toda semana
  enabled            boolean     not null default true
);
alter table public.game_events enable row level security;
create policy "events visible" on public.game_events for select to authenticated using (true);
revoke insert, update, delete, truncate on public.game_events from anon, authenticated;
revoke all on public.game_events from anon;
grant select on public.game_events to authenticated;
-- Também visível na página inicial (sem login).
grant select on public.game_events to anon;
create policy "events public" on public.game_events for select to anon using (true);

create or replace function public.event_multiplier(p_kind text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(max(multiplier), 1) from public.game_events
  where enabled and kind = p_kind and (
    (starts_at is not null and now() between starts_at and ends_at)
    or (recurring_weekend and extract(isodow from (now() at time zone 'utc')) in (6, 7))
  );
$$;

insert into public.game_events (id, name, description, kind, multiplier, recurring_weekend) values
  ('fim_de_semana_xp', 'Fim de Semana Heroico', 'XP em dobro todo sábado e domingo!', 'xp', 2, true)
on conflict (id) do nothing;

-- grant_rewards: elixir + guilda + eventos.
create or replace function public.grant_rewards(
  p_user uuid, p_xp int, p_gold int, p_item text, p_reason text, p_ref text
) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_xp bigint; v_level int; v_ups int := 0;
  v_mult numeric := 1; v_glevel int; v_gold int;
begin
  if p_xp < 0 or p_gold < 0 then raise exception 'negative_reward'; end if;
  select * into c from public.characters where user_id = p_user for update;
  if c.xp_boost_until is not null and c.xp_boost_until > now() then v_mult := v_mult + 0.5; end if;
  select g.level into v_glevel from public.guilds g join public.guild_members m on m.guild_id = g.id where m.user_id = p_user;
  if v_glevel is not null then v_mult := v_mult + v_glevel * 0.01; end if;
  v_mult := v_mult * public.event_multiplier('xp');
  v_gold := round(p_gold * public.event_multiplier('gold'));

  v_xp := c.xp + round(p_xp * v_mult);
  v_level := c.level;
  while v_level < 200 and v_xp >= public.f_xp_next(v_level) loop
    v_xp := v_xp - public.f_xp_next(v_level);
    v_level := v_level + 1;
    v_ups := v_ups + 1;
  end loop;

  update public.characters set
    xp = v_xp, level = v_level,
    attribute_points = attribute_points + v_ups * 3,
    hp = case when v_ups > 0 then public.f_max_hp(c.con, v_level) else hp end,
    hp_updated_at = case when v_ups > 0 then now() else hp_updated_at end,
    updated_at = now()
  where user_id = p_user;

  if v_gold > 0 then perform public.wallet_apply(p_user, 'gold', v_gold, p_reason, p_ref); end if;
  if p_item is not null then perform public.give_item(p_user, p_item, 1); end if;
  return v_ups;
end;
$$;

-- ---------------------------------------------------------------------
-- APRIMORAMENTO (+0 a +10). Custo e chance vêm do backend (items.ts).
-- Falhar não destrói nem rebaixa o item: só gasta o ouro.
-- ---------------------------------------------------------------------
alter table public.inventory add column upgrade int not null default 0 check (upgrade between 0 and 10);

create or replace function public.upgrade_item(p_user uuid, p_inventory_id uuid, p_cost int, p_chance int)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare inv public.inventory; v_ok boolean;
begin
  select * into inv from public.inventory where id = p_inventory_id and user_id = p_user for update;
  if not found then raise exception 'not_owner'; end if;
  if inv.slot is null then raise exception 'not_equippable'; end if;
  if inv.upgrade >= 10 then raise exception 'max_upgrade'; end if;
  perform public.charge(p_user, 'gold', p_cost, 'upgrade:' || inv.item_id || ':' || (inv.upgrade + 1));
  v_ok := random() * 100 < p_chance;
  if v_ok then update public.inventory set upgrade = upgrade + 1 where id = inv.id; end if;
  return jsonb_build_object('success', v_ok, 'upgrade', inv.upgrade + case when v_ok then 1 else 0 end);
end;
$$;

-- ---------------------------------------------------------------------
-- ESTATÍSTICAS para o painel de administração
-- ---------------------------------------------------------------------
create or replace function public.admin_stats() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'players',       (select count(*) from public.characters),
    'new_24h',       (select count(*) from public.characters where created_at > now() - interval '1 day'),
    'new_7d',        (select count(*) from public.characters where created_at > now() - interval '7 days'),
    'active_24h',    (select count(*) from public.characters where updated_at > now() - interval '1 day'),
    'active_7d',     (select count(*) from public.characters where updated_at > now() - interval '7 days'),
    'guilds',        (select count(*) from public.guilds),
    'messages_24h',  (select count(*) from public.chat_messages where created_at > now() - interval '1 day'),
    'open_reports',  (select count(distinct message_id) from public.chat_reports where not resolved),
    'avg_level',     (select round(avg(level), 1) from public.characters),
    'revenue_30d',   (select coalesce(jsonb_object_agg(currency, total), '{}'::jsonb) from (
                        select currency, sum(amount_cents) as total from public.payments
                        where status = 'paid' and paid_at > now() - interval '30 days' group by currency) r),
    'refunds_30d',   (select count(*) from public.payments where status = 'refunded' and refunded_at > now() - interval '30 days'),
    'payers_total',  (select count(distinct user_id) from public.payments where status = 'paid'),
    'gems_in_7d',    (select coalesce(sum(delta), 0) from public.ledger where currency = 'gems' and delta > 0 and created_at > now() - interval '7 days'),
    'gems_out_7d',   (select coalesce(-sum(delta), 0) from public.ledger where currency = 'gems' and delta < 0 and created_at > now() - interval '7 days'),
    'gold_in_7d',    (select coalesce(sum(delta), 0) from public.ledger where currency = 'gold' and delta > 0 and created_at > now() - interval '7 days'),
    'gold_out_7d',   (select coalesce(-sum(delta), 0) from public.ledger where currency = 'gold' and delta < 0 and created_at > now() - interval '7 days'),
    'signups_14d',   (select coalesce(jsonb_agg(jsonb_build_object('day', d::date, 'n', n) order by d), '[]'::jsonb) from (
                        select gs.d, count(c.user_id) as n
                        from generate_series((now() at time zone 'utc')::date - 13, (now() at time zone 'utc')::date, interval '1 day') gs(d)
                        left join public.characters c on (c.created_at at time zone 'utc')::date = gs.d::date
                        group by gs.d) s),
    'levels',        (select coalesce(jsonb_agg(jsonb_build_object('band', band, 'n', n) order by band), '[]'::jsonb) from (
                        select least(level / 5, 6) * 5 as band, count(*) as n from public.characters group by 1) l),
    'top_spend',     (select coalesce(jsonb_agg(jsonb_build_object('reason', reason, 'gems', gems) order by gems desc), '[]'::jsonb) from (
                        select split_part(reason, ':', 1) as reason, -sum(delta) as gems from public.ledger
                        where currency = 'gems' and delta < 0 and created_at > now() - interval '30 days'
                        group by 1 order by 2 desc limit 6) t)
  );
$$;

do $$
declare f text;
begin
  foreach f in array array['event_multiplier(text)', 'grant_rewards(uuid,int,int,text,text,text)', 'upgrade_item(uuid,uuid,int,int)', 'admin_stats()'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0012_pass_pets_dungeons.sql
-- =====================================================================
-- Passe de temporada, pets e masmorras
-- =====================================================================

-- ---------------------------------------------------------------------
-- PASSE DE TEMPORADA (temporada = mês UTC)
-- Os pontos do passe são calculados a partir dos contadores diários
-- já existentes (missões, caçadas, chefes, Arena, logins).
-- ---------------------------------------------------------------------
create table public.season_passes (
  user_id    uuid not null references auth.users (id) on delete cascade,
  season     text not null check (season ~ '^\d{4}-\d{2}$'),
  bought_at  timestamptz not null default now(),
  primary key (user_id, season)
);
alter table public.season_passes enable row level security;
create policy "own pass" on public.season_passes for select to authenticated using (user_id = auth.uid());
revoke insert, update, delete, truncate on public.season_passes from anon, authenticated;
revoke all on public.season_passes from anon;
grant select on public.season_passes to authenticated;

-- Pontos do passe no mês (espelho de PASS_POINTS em seasonPass.ts).
create or replace function public.season_points(p_user uuid, p_start date, p_end date) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(case key
    when 'ev:quest'    then 40 * value
    when 'ev:pve_win'  then 10 * value
    when 'ev:boss_win' then 40 * value
    when 'ev:pvp'      then 20 * value
    when 'login'       then 30
    else 0 end), 0)::bigint
  from public.user_counters
  where user_id = p_user and day between p_start and p_end
    and key in ('ev:quest', 'ev:pve_win', 'ev:boss_win', 'ev:pvp', 'login');
$$;

create or replace function public.buy_season_pass(p_user uuid, p_season text, p_price int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.season_passes where user_id = p_user and season = p_season) then raise exception 'already_owned'; end if;
  perform public.charge(p_user, 'gems', p_price, 'season_pass:' || p_season);
  insert into public.season_passes (user_id, season) values (p_user, p_season);
end;
$$;

-- ---------------------------------------------------------------------
-- PETS
-- ---------------------------------------------------------------------
create table public.owned_pets (
  user_id     uuid not null references auth.users (id) on delete cascade,
  pet_id      text not null,
  level       int  not null default 1 check (level between 1 and 5),
  active      boolean not null default false,
  acquired_at timestamptz not null default now(),
  primary key (user_id, pet_id)
);
create unique index owned_pets_one_active on public.owned_pets (user_id) where active;
alter table public.owned_pets enable row level security;
create policy "own pets" on public.owned_pets for select to authenticated using (user_id = auth.uid());
revoke insert, update, delete, truncate on public.owned_pets from anon, authenticated;
revoke all on public.owned_pets from anon;
grant select on public.owned_pets to authenticated;

create or replace function public.give_pet(p_user uuid, p_pet text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.owned_pets (user_id, pet_id, active)
    values (p_user, p_pet, not exists (select 1 from public.owned_pets where user_id = p_user))
    on conflict do nothing;
end;
$$;

create or replace function public.buy_pet(p_user uuid, p_pet text, p_currency text, p_price int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.owned_pets where user_id = p_user and pet_id = p_pet) then raise exception 'already_owned'; end if;
  perform public.charge(p_user, p_currency, p_price, 'pet:' || p_pet);
  perform public.give_pet(p_user, p_pet);
end;
$$;

-- Treinar (subir de nível) com ouro. Custo vem do backend.
create or replace function public.train_pet(p_user uuid, p_pet text, p_cost int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_level int;
begin
  select level into v_level from public.owned_pets where user_id = p_user and pet_id = p_pet for update;
  if v_level is null then raise exception 'not_owner'; end if;
  if v_level >= 5 then raise exception 'max_upgrade'; end if;
  perform public.charge(p_user, 'gold', p_cost, 'pet_train:' || p_pet);
  update public.owned_pets set level = level + 1 where user_id = p_user and pet_id = p_pet;
  return v_level + 1;
end;
$$;

create or replace function public.set_active_pet(p_user uuid, p_pet text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_pet is not null and not exists (select 1 from public.owned_pets where user_id = p_user and pet_id = p_pet) then
    raise exception 'not_owner';
  end if;
  update public.owned_pets set active = false where user_id = p_user and active;
  if p_pet is not null then update public.owned_pets set active = true where user_id = p_user and pet_id = p_pet; end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Resgate genérico (passe, masmorras): ouro, gemas, cosmético, item,
-- elixir de XP e pet, tudo numa transação e uma única vez por chave.
-- ---------------------------------------------------------------------
create or replace function public.claim_bundle(
  p_user uuid, p_key text, p_gold int, p_gems int, p_cosmetic text, p_item text, p_qty int, p_boost_min int, p_pet text
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.claim_reward(p_user, p_key, p_gold, p_gems, 0, p_cosmetic);
  if p_item is not null and p_qty > 0 then perform public.give_item(p_user, p_item, p_qty); end if;
  if p_boost_min > 0 then
    update public.characters
      set xp_boost_until = greatest(coalesce(xp_boost_until, now()), now()) + make_interval(mins => p_boost_min)
      where user_id = p_user;
  end if;
  if p_pet is not null then perform public.give_pet(p_user, p_pet); end if;
end;
$$;

-- ---------------------------------------------------------------------
-- MASMORRAS: entrada diária atômica (limite + energia)
-- ---------------------------------------------------------------------
create or replace function public.enter_dungeon(p_user uuid, p_dungeon text, p_daily_limit int, p_energy int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.battles where user_id = p_user and status = 'active') then raise exception 'in_battle'; end if;
  if exists (select 1 from public.quest_runs where user_id = p_user and status = 'running') then raise exception 'quest_already_running'; end if;
  if public.bump_counter(p_user, 'dungeon:' || p_dungeon) >= p_daily_limit then raise exception 'daily_limit'; end if;
  perform public.spend_energy(p_user, p_energy);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'season_points(uuid,date,date)', 'buy_season_pass(uuid,text,int)', 'give_pet(uuid,text)', 'buy_pet(uuid,text,text,int)',
    'train_pet(uuid,text,int)', 'set_active_pet(uuid,text)', 'claim_bundle(uuid,text,int,int,text,text,int,int,text)',
    'enter_dungeon(uuid,text,int,int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0013_story_regions.sql
-- =====================================================================
-- História principal (capítulos) e regiões
-- =====================================================================
alter table public.characters add column story_chapter int not null default 0 check (story_chapter between 0 and 100);

-- Heróis criados antes desta versão: libera os capítulos compatíveis com o
-- nível (sem recompensa), para ninguém perder acesso a regiões que já usava.
-- Níveis exigidos por capítulo = espelho de story.ts.
update public.characters c set story_chapter = (
  select count(*) from unnest(array[1, 3, 5, 7, 10, 13, 16, 19, 22, 25]) as req where req <= c.level
) where story_chapter = 0 and level > 1;

-- Avança a história em ordem e entrega a recompensa do capítulo (uma vez).
create or replace function public.complete_chapter(
  p_user uuid, p_chapter int, p_xp int, p_gold int, p_gems int, p_item text, p_cosmetic text
) returns int
language plpgsql security definer set search_path = '' as $$
declare v_cur int; v_ups int;
begin
  select story_chapter into v_cur from public.characters where user_id = p_user for update;
  if v_cur is null then raise exception 'no_character'; end if;
  if p_chapter <> v_cur + 1 then raise exception 'invalid_action'; end if;
  update public.characters set story_chapter = p_chapter where user_id = p_user;
  perform public.claim_bundle(p_user, 'story:' || p_chapter, 0, p_gems, p_cosmetic, p_item, case when p_item is null then 0 else 1 end, 0, null);
  v_ups := public.grant_rewards(p_user, p_xp, p_gold, null, 'story:' || p_chapter, 'story-gold:' || p_user || ':' || p_chapter);
  return v_ups;
end;
$$;

revoke execute on function public.complete_chapter(uuid, int, int, int, int, text, text) from public, anon, authenticated;
grant execute on function public.complete_chapter(uuid, int, int, int, int, text, text) to service_role;

-- >>> 0014_skills_reset.sql
-- 0014: árvore de habilidades por classe + resetar/excluir personagem.

-- Habilidades: { "lv": { "<skill>": nível }, "eq": ["<skill>", ...] }
alter table public.characters add column if not exists skills jsonb not null default '{}'::jsonb;

-- Quantas vezes o jogador já resetou/excluiu (a 1ª é grátis).
alter table public.profiles
  add column if not exists resets_used  int not null default 0,
  add column if not exists deletes_used int not null default 0;

-- Aprende/melhora uma habilidade, cobrando ouro de forma atômica.
-- p_from = nível atual esperado (evita cobrança dupla em cliques simultâneos).
create or replace function public.upgrade_skill(p_user uuid, p_skill text, p_from int, p_cost int, p_max int)
returns int
language plpgsql security definer set search_path = '' as $$
declare v_sk jsonb; v_lv int;
begin
  select skills into v_sk from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  v_lv := coalesce((v_sk -> 'lv' ->> p_skill)::int, 0);
  if v_lv <> p_from then raise exception 'stale_battle'; end if;
  if v_lv >= p_max then raise exception 'max_upgrade'; end if;
  if p_cost > 0 then perform public.charge(p_user, 'gold', p_cost, 'skill:' || p_skill); end if;
  update public.characters
     set skills = jsonb_set(coalesce(v_sk, '{}'::jsonb), '{lv}', coalesce(v_sk -> 'lv', '{}'::jsonb) || jsonb_build_object(p_skill, v_lv + 1)),
         updated_at = now()
   where user_id = p_user;
  return v_lv + 1;
end;
$$;

-- Define a barra de combate (a validação de quais habilidades valem é feita no servidor da aplicação).
create or replace function public.equip_skills(p_user uuid, p_eq jsonb)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if jsonb_typeof(p_eq) <> 'array' or jsonb_array_length(p_eq) > 3 then raise exception 'invalid_action'; end if;
  update public.characters
     set skills = jsonb_set(coalesce(skills, '{}'::jsonb), '{eq}', p_eq), updated_at = now()
   where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
end;
$$;

-- Apaga o progresso do herói (usado por resetar e excluir).
-- Mantém: ouro, gemas, cosméticos, pets, passe, contadores do ranking e recompensas já resgatadas (anti-farm).
-- A 1ª vez de cada tipo é grátis; depois custa p_cost de ouro (cobrado antes de zerar).
create or replace function public.wipe_character(p_user uuid, p_mode text, p_cost int)
returns void
language plpgsql security definer set search_path = '' as $$
declare v_used int; v_gid uuid; v_role text; v_members int;
begin
  if p_mode not in ('reset', 'delete') then raise exception 'invalid_action'; end if;
  perform 1 from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;

  select case when p_mode = 'reset' then resets_used else deletes_used end into v_used
    from public.profiles where id = p_user for update;
  if coalesce(v_used, 0) > 0 and p_cost > 0 then
    perform public.charge(p_user, 'gold', p_cost, p_mode || '_character');
  end if;
  if p_mode = 'reset' then update public.profiles set resets_used = resets_used + 1 where id = p_user;
  else update public.profiles set deletes_used = deletes_used + 1 where id = p_user; end if;

  -- Guilda: ao excluir, sai da guilda (líder com outros membros precisa passar a liderança antes).
  if p_mode = 'delete' then
    select guild_id, role into v_gid, v_role from public.guild_members where user_id = p_user;
    if v_gid is not null then
      select count(*) into v_members from public.guild_members where guild_id = v_gid;
      if v_role = 'leader' and v_members > 1 then raise exception 'guild_leader'; end if;
      delete from public.guild_members where user_id = p_user;
      if v_members = 1 then delete from public.guilds where id = v_gid; end if;
    end if;
  end if;

  delete from public.battles where user_id = p_user;
  delete from public.quest_runs where user_id = p_user;
  delete from public.inventory where user_id = p_user;

  delete from public.characters where user_id = p_user;
end;
$$;

-- História: depois de um reset, rejogar um capítulo não entrega o prêmio de novo (nem trava o avanço).
create or replace function public.complete_chapter(
  p_user uuid, p_chapter int, p_xp int, p_gold int, p_gems int, p_item text, p_cosmetic text
) returns int
language plpgsql security definer set search_path = '' as $$
declare v_cur int; v_ups int;
begin
  select story_chapter into v_cur from public.characters where user_id = p_user for update;
  if v_cur is null then raise exception 'no_character'; end if;
  if p_chapter <> v_cur + 1 then raise exception 'invalid_action'; end if;
  update public.characters set story_chapter = p_chapter where user_id = p_user;
  if not exists (select 1 from public.reward_claims where user_id = p_user and claim_key = 'story:' || p_chapter) then
    perform public.claim_bundle(p_user, 'story:' || p_chapter, 0, p_gems, p_cosmetic, p_item, case when p_item is null then 0 else 1 end, 0, null);
  end if;
  v_ups := public.grant_rewards(p_user, p_xp, p_gold, null, 'story:' || p_chapter, 'story-gold:' || p_user || ':' || p_chapter);
  return v_ups;
end;
$$;

revoke execute on function public.upgrade_skill(uuid, text, int, int, int) from public, anon, authenticated;
revoke execute on function public.equip_skills(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.wipe_character(uuid, text, int) from public, anon, authenticated;
grant execute on function public.upgrade_skill(uuid, text, int, int, int) to service_role;
grant execute on function public.equip_skills(uuid, jsonb) to service_role;
grant execute on function public.wipe_character(uuid, text, int) to service_role;

-- >>> 0015_multi_characters.sql
-- 0015: vários heróis por conta.
-- O herói ATIVO continua em public.characters (1 por conta), então todo o resto do jogo não muda.
-- Os outros heróis ficam guardados em public.character_stash (personagem + itens).
-- Compartilhado pela conta: ouro, gemas, cosméticos, pets, passe, guilda e contadores.

alter table public.profiles add column if not exists char_slots int not null default 2 check (char_slots between 1 and 10);

create table if not exists public.character_stash (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid        not null references auth.users (id) on delete cascade,
  name       citext      not null unique,
  data       jsonb       not null,
  inventory  jsonb       not null default '[]'::jsonb,
  stashed_at timestamptz not null default now()
);
create index if not exists character_stash_user_idx on public.character_stash (user_id);
alter table public.character_stash enable row level security;
create policy "own stash" on public.character_stash for select to authenticated using (user_id = auth.uid());

-- Regras ao criar/restaurar um herói: nome livre (inclusive entre os guardados) e espaço disponível.
create or replace function public.tg_character_limits() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_slots int; v_n int;
begin
  if exists (select 1 from public.character_stash where name = new.name) then
    raise exception using errcode = '23505', message = 'name_taken';
  end if;
  select coalesce((select char_slots from public.profiles where id = new.user_id), 2) into v_slots;
  select count(*) into v_n from public.character_stash where user_id = new.user_id;
  if v_n + 1 > v_slots then raise exception 'no_slot'; end if;
  return new;
end;
$$;
drop trigger if exists character_limits on public.characters;
create trigger character_limits before insert on public.characters for each row execute function public.tg_character_limits();

-- Guarda o herói ativo (fora de batalha e de missão).
create or replace function public.stash_character(p_user uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.characters; v_inv jsonb; v_id uuid;
begin
  select * into c from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  if exists (select 1 from public.battles where user_id = p_user and status = 'active') then raise exception 'in_battle'; end if;
  if exists (select 1 from public.quest_runs where user_id = p_user and status = 'running') then raise exception 'quest_already_running'; end if;
  select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) into v_inv from public.inventory i where i.user_id = p_user;
  insert into public.character_stash (user_id, name, data, inventory) values (p_user, c.name, to_jsonb(c), v_inv) returning id into v_id;
  delete from public.inventory where user_id = p_user;
  delete from public.characters where user_id = p_user;
  return v_id;
end;
$$;

-- Traz de volta um herói guardado (a conta não pode ter herói ativo).
-- Obs.: se uma migração futura criar coluna NOT NULL em characters/inventory, atualize também os dados guardados.
create or replace function public.restore_character(p_user uuid, p_stash uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.character_stash;
begin
  if exists (select 1 from public.characters where user_id = p_user) then raise exception 'already_has_character'; end if;
  select * into s from public.character_stash where id = p_stash and user_id = p_user for update;
  if not found then raise exception 'invalid_target'; end if;
  delete from public.character_stash where id = s.id;
  insert into public.characters select * from jsonb_populate_record(null::public.characters, s.data);
  insert into public.inventory select * from jsonb_populate_recordset(null::public.inventory, s.inventory);
end;
$$;

-- Compra +1 espaço de herói com gemas.
create or replace function public.buy_char_slot(p_user uuid, p_price int, p_max int) returns int
language plpgsql security definer set search_path = '' as $$
declare v int;
begin
  select char_slots into v from public.profiles where id = p_user for update;
  if v is null then raise exception 'no_character'; end if;
  if v >= p_max then raise exception 'max_upgrade'; end if;
  perform public.charge(p_user, 'gems', p_price, 'char_slot');
  update public.profiles set char_slots = v + 1 where id = p_user;
  return v + 1;
end;
$$;

revoke execute on function public.stash_character(uuid) from public, anon, authenticated;
revoke execute on function public.restore_character(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.buy_char_slot(uuid, int, int) from public, anon, authenticated;
revoke execute on function public.tg_character_limits() from public, anon, authenticated;
grant execute on function public.stash_character(uuid) to service_role;
grant execute on function public.restore_character(uuid, uuid) to service_role;
grant execute on function public.buy_char_slot(uuid, int, int) to service_role;

-- >>> 0016_friends.sql
-- 0016: amigos, chat privado (DM) entre amigos.
-- Amizade é da CONTA (user_id); o nome exibido é o do herói ativo.

create table if not exists public.friendships (
  id           uuid primary key default gen_random_uuid(),
  user_a       uuid        not null references auth.users (id) on delete cascade,
  user_b       uuid        not null references auth.users (id) on delete cascade,
  requested_by uuid        not null references auth.users (id) on delete cascade,
  status       text        not null default 'pending' check (status in ('pending', 'accepted')),
  created_at   timestamptz not null default now(),
  check (user_a < user_b),
  unique (user_a, user_b)
);
create index if not exists friendships_b_idx on public.friendships (user_b);
alter table public.friendships enable row level security;
create policy "own friendships" on public.friendships for select to authenticated
  using (auth.uid() = user_a or auth.uid() = user_b);

-- Canal de DM: 'dm:<id da amizade>'.
alter table public.chat_messages drop constraint if exists chat_messages_channel_check;
alter table public.chat_messages add constraint chat_messages_channel_check
  check (channel = 'global' or channel like 'guild:%' or channel like 'dm:%');

drop policy if exists "read chat" on public.chat_messages;
create policy "read chat" on public.chat_messages for select to authenticated using (
  (not hidden or user_id = auth.uid())
  and (channel = 'global'
       or channel = 'guild:' || (select m.guild_id::text from public.guild_members m where m.user_id = auth.uid())
       or (channel like 'dm:%' and exists (
             select 1 from public.friendships f
             where 'dm:' || f.id::text = channel and f.status = 'accepted' and auth.uid() in (f.user_a, f.user_b))))
);

-- Pedido de amizade (se o outro já tinha pedido, aceita direto). Limite de 100 amigos.
create or replace function public.friend_request(p_user uuid, p_target uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare a uuid := least(p_user, p_target); b uuid := greatest(p_user, p_target); f public.friendships;
begin
  if p_user = p_target then raise exception 'invalid_target'; end if;
  if (select count(*) from public.friendships where (user_a = p_user or user_b = p_user)) >= 100 then raise exception 'friend_limit'; end if;
  select * into f from public.friendships where user_a = a and user_b = b for update;
  if found then
    if f.status = 'accepted' then raise exception 'already_friends'; end if;
    if f.requested_by = p_user then raise exception 'already_requested'; end if;
    update public.friendships set status = 'accepted' where id = f.id;
    return 'accepted';
  end if;
  insert into public.friendships (user_a, user_b, requested_by) values (a, b, p_user);
  return 'requested';
end;
$$;

-- Aceitar / recusar / remover (recusar e remover apagam a ligação).
create or replace function public.friend_respond(p_user uuid, p_other uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare a uuid := least(p_user, p_other); b uuid := greatest(p_user, p_other); f public.friendships;
begin
  select * into f from public.friendships where user_a = a and user_b = b for update;
  if not found then raise exception 'invalid_target'; end if;
  if p_accept then
    if f.status <> 'pending' or f.requested_by = p_user then raise exception 'invalid_action'; end if;
    update public.friendships set status = 'accepted' where id = f.id;
  else
    delete from public.chat_messages where channel = 'dm:' || f.id::text;
    delete from public.friendships where id = f.id;
  end if;
end;
$$;

-- post_chat com suporte a DM entre amigos.
create or replace function public.post_chat(p_user uuid, p_channel text, p_body text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare c public.characters; v_tag text; v_guild uuid; v_id bigint; p public.profiles;
begin
  select * into p from public.profiles where id = p_user;
  if p.is_banned then raise exception 'no_permission'; end if;
  if p.muted_until is not null and p.muted_until > now() then raise exception 'muted'; end if;
  select * into c from public.characters where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
  select m.guild_id, g.tag into v_guild, v_tag from public.guild_members m join public.guilds g on g.id = m.guild_id where m.user_id = p_user;
  if p_channel = 'guild' then
    if v_guild is null then raise exception 'not_in_guild'; end if;
    p_channel := 'guild:' || v_guild;
  elsif p_channel like 'dm:%' then
    if not exists (select 1 from public.friendships f where 'dm:' || f.id::text = p_channel and f.status = 'accepted' and p_user in (f.user_a, f.user_b)) then
      raise exception 'no_permission';
    end if;
  elsif p_channel <> 'global' then
    raise exception 'invalid_action';
  end if;
  insert into public.chat_messages (channel, user_id, name, tag, title, frame, body)
    values (p_channel, p_user, c.name, v_tag, c.equipped_title, c.equipped_frame, p_body)
    returning id into v_id;
  if random() < 0.02 then
    delete from public.chat_messages where created_at < now() - interval '3 days' and channel not like 'dm:%';
    delete from public.chat_messages where created_at < now() - interval '30 days';
  end if;
  return v_id;
end;
$$;

revoke execute on function public.friend_request(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.friend_respond(uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.post_chat(uuid, text, text) from public, anon, authenticated;
grant execute on function public.friend_request(uuid, uuid) to service_role;
grant execute on function public.friend_respond(uuid, uuid, boolean) to service_role;
grant execute on function public.post_chat(uuid, text, text) to service_role;

-- >>> 0017_equipment_act2.sql
-- 0017: revisão de equipamentos (5 espaços: arma, elmo, armadura, botas, acessório),
-- novos itens do Ato II. Gerado por scripts/gen-items-sql.ts a partir de src/lib/game/items.ts.
-- Elmos e botas usam kind 'armor' no catálogo; o espaço real fica em data.slot / inventory.slot.

insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":2,"intel":4,"image":"/assets/items/tiara_lunar.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":3,"image":"/assets/items/anel_vigor.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- Itens já no inventário herdam o espaço do catálogo (para o caso de algum ter mudado).
update public.inventory i set slot = it.data->>'slot'
  from public.items it where it.id = i.item_id and i.slot is distinct from it.data->>'slot';

-- >>> 0018_battle_commit.sql
-- 0018: fim de turno ATÔMICO nas lutas PvE (caçada, história e masmorras).
--
-- Antes, a rota gravava "venceu" na batalha e só depois entregava XP, capítulo e baú
-- em chamadas separadas. Se uma delas falhasse (ex.: item da recompensa ainda não
-- existia na tabela `items`), o jogador via "Algo deu errado", a luta sumia como
-- vencida e o capítulo NÃO era concluído. Agora tudo acontece numa transação só:
-- ou grava tudo, ou nada (e o jogador pode clicar de novo).

create or replace function public.battle_commit(
  p_user uuid, p_battle uuid, p_version int, p_state jsonb, p_status text, p_hp int,
  -- Recompensa da luta (null = não venceu este estágio).
  p_xp int, p_gold int, p_item text, p_reason text, p_ref text, p_boss boolean,
  -- História (null = não é capítulo).
  p_chapter int, p_ch_xp int, p_ch_gold int, p_ch_gems int, p_ch_item text, p_ch_cosmetic text,
  -- Baú da masmorra (null = sem baú).
  p_chest_key text, p_chest_gold int, p_chest_gems int, p_chest_item text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_ups int; v_story int; v_cur int;
begin
  if p_status not in ('active', 'won', 'lost') then raise exception 'invalid_action'; end if;

  -- Concorrência otimista: dois cliques simultâneos → só um grava.
  update public.battles
     set state = p_state, status = p_status, version = version + 1, updated_at = now()
   where id = p_battle and user_id = p_user and status = 'active' and version = p_version;
  if not found then raise exception 'stale_battle'; end if;

  if p_status <> 'active' then perform public.set_hp(p_user, p_hp); end if;

  -- Item de recompensa que não existe no banco não pode travar a luta inteira.
  if p_item is not null and not exists (select 1 from public.items where id = p_item) then
    raise warning 'battle_commit: item % não existe na tabela items', p_item; p_item := null;
  end if;
  if p_ch_item is not null and not exists (select 1 from public.items where id = p_ch_item) then
    raise warning 'battle_commit: item % não existe na tabela items', p_ch_item; p_ch_item := null;
  end if;
  if p_chest_item is not null and not exists (select 1 from public.items where id = p_chest_item) then
    raise warning 'battle_commit: item % não existe na tabela items', p_chest_item; p_chest_item := null;
  end if;

  if p_xp is not null then
    v_ups := public.grant_rewards(p_user, p_xp, coalesce(p_gold, 0), p_item, p_reason, p_ref);
    perform public.record_event(p_user, 'pve_win', 1);
    if p_boss then perform public.record_event(p_user, 'boss_win', 1); end if;
  end if;

  -- Capítulo: só conclui se for exatamente o próximo (repetir não dá erro nem recompensa).
  if p_chapter is not null then
    select story_chapter into v_cur from public.characters where user_id = p_user;
    if v_cur = p_chapter - 1 then
      v_story := public.complete_chapter(p_user, p_chapter, p_ch_xp, p_ch_gold, p_ch_gems, p_ch_item, p_ch_cosmetic);
    end if;
  end if;

  if p_chest_key is not null then
    perform public.claim_bundle(p_user, p_chest_key, coalesce(p_chest_gold, 0), coalesce(p_chest_gems, 0), null,
      p_chest_item, case when p_chest_item is null then 0 else 1 end, 0, null);
  end if;

  return jsonb_build_object('level_ups', coalesce(v_ups, 0), 'story_ups', v_story, 'story_done', v_story is not null);
end;
$$;

revoke execute on function public.battle_commit(uuid, uuid, int, jsonb, text, int, int, int, text, text, text, boolean, int, int, int, int, text, text, text, int, int, text) from public, anon, authenticated;
grant execute on function public.battle_commit(uuid, uuid, int, jsonb, text, int, int, int, text, text, text, boolean, int, int, int, int, text, text, text, int, int, text) to service_role;

-- >>> 0019_items_art_v2.sql
-- 0019: novos caminhos das artes do Ato II (sufixo -v2, para furar o cache da CDN/navegador).
-- Gerado por scripts/gen-items-sql.ts a partir de src/lib/game/items.ts.
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":2,"intel":4,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":3,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0020_xp_curve.sql
-- 0020: nova curva de XP por nível (espelho de xpForNextLevel em src/lib/game/rules.ts).
-- Antes: 50 + 25×(nível−1) → do 1 ao 40 bastavam ~20 mil XP, e só a história dava 49 mil.
-- Agora: 50 + 12 × nível^2,7 → primeiros níveis rápidos, fim do jogo bem mais longo.
-- Heróis existentes mantêm o nível e o XP que já têm (ninguém perde nível).
create or replace function public.f_xp_next(p_level int) returns int
language sql immutable as $$ select round(50 + 12 * power(p_level::numeric, 2.7))::int $$;

-- >>> 0021_reset_progresso.sql
-- 0021: RESET DE PROGRESSO de todos os jogadores (contas e heróis continuam existindo).
--
-- ⚠️ IRREVERSÍVEL. Faça um backup antes (Supabase → Database → Backups).
-- Tem trava: se já foi rodado uma vez, a segunda execução não faz nada.
--
-- ZERA:  nível, XP, atributos (voltam aos da raça), pontos, habilidades, história, vida/energia,
--        PvP (rating 1000), contadores de vitórias/missões/chefes, elixir de XP, bolsa e
--        equipamentos (inclusive aprimoramentos), ouro (volta a 50), nível dos pets (→ 1),
--        progresso do passe, conquistas (podem ser resgatadas de novo), nível/XP/tesouro das guildas.
--        Vale também para os heróis guardados (troca de herói).
-- MANTÉM: contas, nomes, raças, aparência, GEMAS, cosméticos (skins, molduras, títulos),
--        pets adquiridos, passe premium comprado, guildas e membros, amigos, compras e pagamentos.

create table if not exists public.game_resets (
  id text primary key,
  ran_at timestamptz not null default now()
);
alter table public.game_resets enable row level security;

-- Atributos iniciais de cada raça (espelho de RACES em src/lib/game/data.ts).
create or replace function public.f_race_base(p_race text) returns jsonb
language sql immutable as $$
  select case p_race
    when 'humano'     then '{"str":10,"dex":10,"con":10,"intel":10,"wis":10,"cha":10}'
    when 'elfo'       then '{"str":9,"dex":12,"con":9,"intel":11,"wis":10,"cha":9}'
    when 'anao'       then '{"str":12,"dex":8,"con":13,"intel":9,"wis":10,"cha":8}'
    when 'gronar'     then '{"str":13,"dex":9,"con":12,"intel":7,"wis":8,"cha":7}'
    when 'aetheliano' then '{"str":8,"dex":10,"con":8,"intel":13,"wis":12,"cha":9}'
  end::jsonb
$$;

do $$
declare r record; v_delta bigint;
begin
  if exists (select 1 from public.game_resets where id = 'reset-progresso-1') then
    raise notice 'Reset já foi feito antes: nada alterado.';
    return;
  end if;
  insert into public.game_resets (id) values ('reset-progresso-1');

  -- Lutas e missões em andamento são encerradas (sem recompensa).
  update public.battles set status = 'fled', updated_at = now() where status = 'active';
  update public.quest_runs set status = 'cancelled' where status = 'running';

  -- Herói ativo de cada conta.
  update public.characters c set
    level = 1, xp = 0, attribute_points = 0, story_chapter = 0, skills = '{}'::jsonb,
    str = (b->>'str')::int, dex = (b->>'dex')::int, con = (b->>'con')::int,
    intel = (b->>'intel')::int, wis = (b->>'wis')::int, cha = (b->>'cha')::int,
    hp = 50 + (b->>'con')::int * 8, hp_updated_at = now(),
    energy = 50 + (b->>'dex')::int * 2, energy_updated_at = now(),
    pvp_rating = 1000, pvp_wins = 0, pvp_losses = 0, pve_wins = 0, quests_done = 0, bosses_slain = 0,
    xp_boost_until = null, updated_at = now()
  from (select id, public.f_race_base(race) b from public.characters) x
  where x.id = c.id;

  -- Heróis guardados (troca de herói): mesmo reset dentro do JSON, bolsa vazia.
  update public.character_stash s set
    data = s.data || jsonb_build_object(
      'level', 1, 'xp', 0, 'attribute_points', 0, 'story_chapter', 0, 'skills', '{}'::jsonb,
      'str', (b->>'str')::int, 'dex', (b->>'dex')::int, 'con', (b->>'con')::int,
      'intel', (b->>'intel')::int, 'wis', (b->>'wis')::int, 'cha', (b->>'cha')::int,
      'hp', 50 + (b->>'con')::int * 8, 'hp_updated_at', now(),
      'energy', 50 + (b->>'dex')::int * 2, 'energy_updated_at', now(),
      'pvp_rating', 1000, 'pvp_wins', 0, 'pvp_losses', 0, 'pve_wins', 0, 'quests_done', 0, 'bosses_slain', 0,
      'xp_boost_until', null),
    inventory = '[]'::jsonb
  from (select id, public.f_race_base(data->>'race') b from public.character_stash) x
  where x.id = s.id;

  -- Bolsa e equipamentos.
  delete from public.inventory;

  -- Ouro volta a 50 (registrado no extrato); gemas ficam intactas.
  for r in select user_id, gold from public.wallets where gold <> 50 loop
    v_delta := 50 - r.gold;
    perform public.wallet_apply(r.user_id, 'gold', v_delta, 'reset_progresso', 'reset-progresso-1:' || r.user_id);
  end loop;

  -- Pets continuam, no nível 1.
  update public.owned_pets set level = 1;

  -- Passe: pontos vêm dos contadores de eventos; resgates do passe e conquistas liberados de novo.
  delete from public.user_counters where key like 'ev:%';
  delete from public.reward_claims where claim_key like 'story:%' or claim_key like 'ach:%' or claim_key like 'pass:%';

  -- Guildas continuam com os membros, no nível 1.
  update public.guilds set level = 1, xp = 0, treasury = 0, member_limit = 20;
  update public.guild_members set contributed = 0;
end $$;

-- Recompensas re-resgatáveis precisam de uma "referência" nova no extrato, senão o banco
-- acharia que o ouro/gemas já foram pagos (proteção contra pagar duas vezes).
create or replace function public.claim_reward(
  p_user uuid, p_key text, p_gold int, p_gems int, p_xp int, p_cosmetic text
) returns int
language plpgsql security definer set search_path = '' as $$
declare v_ups int := 0;
begin
  begin
    insert into public.reward_claims (user_id, claim_key) values (p_user, p_key);
  exception when unique_violation then
    raise exception 'already_claimed';
  end;
  if p_gems > 0 then perform public.wallet_apply(p_user, 'gems', p_gems, 'reward:' || p_key, 'reward-gems:r1:' || p_user || ':' || p_key); end if;
  if p_xp > 0 or p_gold > 0 then
    v_ups := public.grant_rewards(p_user, p_xp, p_gold, null, 'reward:' || p_key, 'reward-gold:r1:' || p_user || ':' || p_key);
  end if;
  if p_cosmetic is not null then
    insert into public.owned_cosmetics (user_id, cosmetic_id) values (p_user, p_cosmetic) on conflict do nothing;
  end if;
  return v_ups;
end;
$$;

create or replace function public.complete_chapter(
  p_user uuid, p_chapter int, p_xp int, p_gold int, p_gems int, p_item text, p_cosmetic text
) returns int
language plpgsql security definer set search_path = '' as $$
declare v_cur int; v_ups int;
begin
  select story_chapter into v_cur from public.characters where user_id = p_user for update;
  if v_cur is null then raise exception 'no_character'; end if;
  if p_chapter <> v_cur + 1 then raise exception 'invalid_action'; end if;
  update public.characters set story_chapter = p_chapter where user_id = p_user;
  if not exists (select 1 from public.reward_claims where user_id = p_user and claim_key = 'story:' || p_chapter) then
    perform public.claim_bundle(p_user, 'story:' || p_chapter, 0, p_gems, p_cosmetic, p_item, case when p_item is null then 0 else 1 end, 0, null);
  end if;
  v_ups := public.grant_rewards(p_user, p_xp, p_gold, null, 'story:' || p_chapter, 'story-gold:r1:' || p_user || ':' || p_chapter);
  return v_ups;
end;
$$;

revoke execute on function public.f_race_base(text) from public, anon, authenticated;

-- >>> 0022_hunt_refill.sql
-- 0022: renovar caçadas do dia com gemas (+30 caçadas, 1 vez por dia).
-- O preço e o limite vêm do servidor (HUNT_REFILL em src/lib/game/rules.ts).
-- Gemas e contador numa transação só: sem gemas → nada muda; 2ª compra no dia → daily_limit.
create or replace function public.buy_hunt_refill(p_user uuid, p_limit int, p_price int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  v_n := public.bump_counter(p_user, 'hunt_refill');          -- compras ANTES desta, hoje
  if v_n >= p_limit then raise exception 'daily_limit'; end if;
  perform public.charge(p_user, 'gems', p_price, 'hunt_refill', 'hunt_refill:' || p_user || ':' || current_date || ':' || v_n);
  return v_n + 1;
end;
$$;
revoke execute on function public.buy_hunt_refill(uuid, int, int) from public, anon, authenticated;
grant execute on function public.buy_hunt_refill(uuid, int, int) to service_role;

-- >>> 0023_quest_refill.sql
-- 0023: renovar as missões do dia com gemas (+30 missões, 1 vez por dia).
-- Igual à renovação de caçadas (0022). Preço e limite vêm do servidor (QUEST_REFILL em rules.ts).
create or replace function public.buy_quest_refill(p_user uuid, p_limit int, p_price int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  v_n := public.bump_counter(p_user, 'quest_refill');          -- compras ANTES desta, hoje
  if v_n >= p_limit then raise exception 'daily_limit'; end if;
  perform public.charge(p_user, 'gems', p_price, 'quest_refill', 'quest_refill:' || p_user || ':' || current_date || ':' || v_n);
  return v_n + 1;
end;
$$;
revoke execute on function public.buy_quest_refill(uuid, int, int) from public, anon, authenticated;
grant execute on function public.buy_quest_refill(uuid, int, int) to service_role;

-- >>> 0024_loot_table.sql
-- 0024: tabela de saque da Caçada (vários itens por vitória), limite da bolsa e proteção contra azar.
--
-- O sorteio continua na rota (servidor, RNG criptográfico, src/lib/game/loot.ts). Aqui:
--  • give_loot: entrega uma LISTA de itens. Bolsa cheia → o item vira ouro (preço de venda),
--    com registro no extrato (ledger). Nunca some em silêncio.
--  • battle_commit (nova versão, com p_loot jsonb e p_pity): tudo na MESMA transação da luta.
--  • Contador de azar em user_counters (chave 'loot_pity', dia fixo 2000-01-01 = não reinicia por dia).
-- A versão antiga de battle_commit (com p_item text) continua existindo para o site atual não quebrar
-- entre rodar esta migração e publicar o código novo. Pode ser removida numa migração futura.

create or replace function public.give_loot(p_user uuid, p_loot jsonb, p_ref text, p_bag_limit int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  e jsonb; v_item text; v_qty int; v_sell int; v_kind text; v_used int; v_need int; v_gold int; v_i int := 0;
  v_out jsonb := '[]'::jsonb;
begin
  if p_loot is null or jsonb_typeof(p_loot) <> 'array' then return v_out; end if;
  if jsonb_array_length(p_loot) > 10 then raise exception 'invalid_loot'; end if;
  if p_bag_limit is null or p_bag_limit < 1 or p_bag_limit > 500 then raise exception 'invalid_loot'; end if;
  -- Trava o herói: duas entregas simultâneas não passam juntas do limite da bolsa.
  perform 1 from public.characters where user_id = p_user for update;

  for e in select * from jsonb_array_elements(p_loot) loop
    v_i := v_i + 1;
    v_item := e->>'item';
    v_qty := coalesce((e->>'qty')::int, 1);
    v_sell := coalesce((e->>'sell')::int, 0);
    if v_qty < 1 or v_qty > 10 or v_sell < 0 or v_sell > 100000 then raise exception 'invalid_loot'; end if;

    select kind into v_kind from public.items where id = v_item;
    if v_kind is null then
      -- Item que não existe no banco não pode travar a luta inteira.
      raise warning 'give_loot: item % não existe na tabela items', v_item;
      continue;
    end if;

    select count(*) into v_used from public.inventory where user_id = p_user and not equipped;
    if v_kind = 'consumable' then
      v_need := case when exists (select 1 from public.inventory where user_id = p_user and item_id = v_item) then 0 else 1 end;
    else
      v_need := v_qty;
    end if;

    if v_used + v_need <= p_bag_limit then
      perform public.give_item(p_user, v_item, v_qty);
      v_out := v_out || jsonb_build_object('item', v_item, 'qty', v_qty, 'gold', 0);
    else
      v_gold := v_sell * v_qty;
      if v_gold > 0 then
        perform public.wallet_apply(p_user, 'gold', v_gold, 'loot_bag_full:' || v_item, p_ref || ':full:' || v_i);
      end if;
      v_out := v_out || jsonb_build_object('item', v_item, 'qty', v_qty, 'gold', v_gold);
    end if;
  end loop;
  return v_out;
end;
$$;

create or replace function public.battle_commit(
  p_user uuid, p_battle uuid, p_version int, p_state jsonb, p_status text, p_hp int,
  -- Recompensa da luta (null = não venceu este estágio). p_loot = [{item, qty, sell}].
  p_xp int, p_gold int, p_loot jsonb, p_reason text, p_ref text, p_boss boolean,
  -- História (null = não é capítulo).
  p_chapter int, p_ch_xp int, p_ch_gold int, p_ch_gems int, p_ch_item text, p_ch_cosmetic text,
  -- Baú da masmorra (null = sem baú).
  p_chest_key text, p_chest_gold int, p_chest_gems int, p_chest_item text,
  -- Saque: limite da bolsa e contador de azar ('reset' | 'bump' | null).
  p_bag_limit int, p_pity text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_ups int; v_story int; v_cur int; v_loot jsonb := '[]'::jsonb;
begin
  if p_status not in ('active', 'won', 'lost') then raise exception 'invalid_action'; end if;
  if p_pity is not null and p_pity not in ('reset', 'bump') then raise exception 'invalid_action'; end if;

  -- Concorrência otimista: dois cliques simultâneos → só um grava (e só um recebe o saque).
  update public.battles
     set state = p_state, status = p_status, version = version + 1, updated_at = now()
   where id = p_battle and user_id = p_user and status = 'active' and version = p_version;
  if not found then raise exception 'stale_battle'; end if;

  if p_status <> 'active' then perform public.set_hp(p_user, p_hp); end if;

  if p_ch_item is not null and not exists (select 1 from public.items where id = p_ch_item) then
    raise warning 'battle_commit: item % não existe na tabela items', p_ch_item; p_ch_item := null;
  end if;
  if p_chest_item is not null and not exists (select 1 from public.items where id = p_chest_item) then
    raise warning 'battle_commit: item % não existe na tabela items', p_chest_item; p_chest_item := null;
  end if;

  if p_xp is not null then
    v_ups := public.grant_rewards(p_user, p_xp, coalesce(p_gold, 0), null, p_reason, p_ref);
    v_loot := public.give_loot(p_user, p_loot, p_ref, p_bag_limit);
    perform public.record_event(p_user, 'pve_win', 1);
    if p_boss then perform public.record_event(p_user, 'boss_win', 1); end if;

    if p_pity = 'reset' then
      insert into public.user_counters (user_id, key, day, value) values (p_user, 'loot_pity', date '2000-01-01', 0)
        on conflict (user_id, key, day) do update set value = 0;
    elsif p_pity = 'bump' then
      insert into public.user_counters (user_id, key, day, value) values (p_user, 'loot_pity', date '2000-01-01', 1)
        on conflict (user_id, key, day) do update set value = public.user_counters.value + 1;
    end if;
  end if;

  if p_chapter is not null then
    select story_chapter into v_cur from public.characters where user_id = p_user;
    if v_cur = p_chapter - 1 then
      v_story := public.complete_chapter(p_user, p_chapter, p_ch_xp, p_ch_gold, p_ch_gems, p_ch_item, p_ch_cosmetic);
    end if;
  end if;

  if p_chest_key is not null then
    perform public.claim_bundle(p_user, p_chest_key, coalesce(p_chest_gold, 0), coalesce(p_chest_gems, 0), null,
      p_chest_item, case when p_chest_item is null then 0 else 1 end, 0, null);
  end if;

  return jsonb_build_object('level_ups', coalesce(v_ups, 0), 'story_ups', v_story, 'story_done', v_story is not null, 'loot', v_loot);
end;
$$;

revoke execute on function public.give_loot(uuid, jsonb, text, int) from public, anon, authenticated;
grant execute on function public.give_loot(uuid, jsonb, text, int) to service_role;
revoke execute on function public.battle_commit(uuid, uuid, int, jsonb, text, int, int, int, jsonb, text, text, boolean, int, int, int, int, text, text, text, int, int, text, int, text) from public, anon, authenticated;
grant execute on function public.battle_commit(uuid, uuid, int, jsonb, text, int, int, int, jsonb, text, text, boolean, int, int, int, int, text, text, text, int, int, text, int, text) to service_role;

-- >>> 0025_catalog_review.sql
-- 0025: revisão do catálogo, venda em lote e limite da bolsa nas compras.
--
-- • 18 equipamentos novos (lacunas: botas médias, armadura leve lendária, armas lendárias para
--   elfo/anão/gronar/aetheliano, itens raros/épicos para os níveis 18–34 e Ferreiro até o nível 22).
-- • Ajustes de poder: Anel do Vigor (CON 3 → CON 4 + DEF 1) e Tiara Lunar (DEF 2/INT 4 → DEF 3/INT 5).
--   Itens que os jogadores já têm recebem os novos atributos automaticamente (vêm da tabela items).
-- • sell_many: vende vários itens de uma vez, numa transação só, com uma linha no extrato por item.
-- A tabela items abaixo é gerada por scripts/gen-items-sql.ts (espelho de src/lib/game/items.ts).

insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":2,"con":1,"str":1,"image":"/assets/items/botas_cavaleiro.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":5,"con":2,"dex":2,"image":"/assets/items/botas_guardiao.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- Vende vários itens (inteiros, inclusive pilhas) de uma vez. p_sales = [{id, price}] com o preço
-- de venda POR UNIDADE calculado no servidor (items.ts). Tudo ou nada.
create or replace function public.sell_many(p_user uuid, p_sales jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e jsonb; inv public.inventory; v_price int; v_total bigint := 0; v_n int := 0;
begin
  if p_sales is null or jsonb_typeof(p_sales) <> 'array' or jsonb_array_length(p_sales) = 0 or jsonb_array_length(p_sales) > 60 then
    raise exception 'invalid_sale';
  end if;
  for e in select * from jsonb_array_elements(p_sales) loop
    v_price := (e->>'price')::int;
    if v_price is null or v_price <= 0 or v_price > 100000 then raise exception 'invalid_cost'; end if;
    select * into inv from public.inventory where id = (e->>'id')::uuid and user_id = p_user for update;
    if not found then raise exception 'not_owner'; end if;
    if inv.equipped then raise exception 'item_equipped'; end if;
    delete from public.inventory where id = inv.id;
    perform public.wallet_apply(p_user, 'gold', v_price * inv.qty, 'smith:sell:' || inv.item_id);
    v_total := v_total + v_price * inv.qty;
    v_n := v_n + inv.qty;
  end loop;
  return jsonb_build_object('gold', v_total, 'count', v_n);
end;
$$;

revoke execute on function public.sell_many(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.sell_many(uuid, jsonb) to service_role;

-- >>> 0026_collector_sets.sql
-- 0026: Encomendas do Colecionador (entrega atômica de itens por recompensa).
--
-- As encomendas do dia são calculadas no servidor (src/lib/game/collector.ts) a partir do dia (UTC)
-- e da faixa de nível; a rota confere se os itens escolhidos servem e manda para cá:
--  • p_take = [{id, qty}]: linhas do inventário e quantas unidades tirar de cada uma.
--  • Tudo numa transação: marca a encomenda como entregue (reward_claims, não repete), consome os
--    itens (não equipados, do próprio jogador) e paga ouro/gemas/XP com registro no extrato.
-- Os conjuntos de equipamento (sets.ts) não precisam de banco: o bônus é calculado no servidor
-- a partir das peças equipadas, como o bônus do pet.

create or replace function public.collector_deliver(
  p_user uuid, p_key text, p_take jsonb, p_gold int, p_gems int, p_xp int
) returns int
language plpgsql security definer set search_path = '' as $$
declare e jsonb; inv public.inventory; v_qty int; v_ups int;
begin
  if p_key not like 'collector:%' then raise exception 'invalid_action'; end if;
  if p_take is null or jsonb_typeof(p_take) <> 'array' or jsonb_array_length(p_take) = 0 or jsonb_array_length(p_take) > 10 then
    raise exception 'invalid_action';
  end if;
  if p_gold < 0 or p_gems < 0 or p_xp < 0 or p_gems > 10 then raise exception 'invalid_action'; end if;

  -- Primeiro marca como entregue: dois cliques → o segundo cai em already_claimed e nada é consumido.
  v_ups := public.claim_reward(p_user, p_key, p_gold, p_gems, p_xp, null);

  for e in select * from jsonb_array_elements(p_take) loop
    v_qty := (e->>'qty')::int;
    if v_qty is null or v_qty < 1 then raise exception 'invalid_action'; end if;
    select * into inv from public.inventory where id = (e->>'id')::uuid and user_id = p_user for update;
    if not found then raise exception 'not_owner'; end if;
    if inv.equipped then raise exception 'item_equipped'; end if;
    if inv.qty < v_qty then raise exception 'not_enough_items'; end if;
    if inv.qty > v_qty then update public.inventory set qty = qty - v_qty where id = inv.id;
    else delete from public.inventory where id = inv.id; end if;
  end loop;
  perform public.record_event(p_user, 'collector', 1);
  return v_ups;
end;
$$;

revoke execute on function public.collector_deliver(uuid, text, jsonb, int, int, int) from public, anon, authenticated;
grant execute on function public.collector_deliver(uuid, text, jsonb, int, int, int) to service_role;

-- >>> 0027_drop_old_battle_commit.sql
-- 0027: remove a versão ANTIGA de battle_commit (com p_item text, de antes da tabela de saque).
-- A 0024 manteve as duas para o site não quebrar entre rodar a migração e publicar o código novo.
-- O código no ar (PR #24) só chama a versão nova (com p_loot jsonb), então a antiga pode sair.
-- Independente da 0026 (pode rodar antes ou depois dela).
drop function if exists public.battle_commit(uuid, uuid, int, jsonb, text, int, int, int, text, text, text, boolean, int, int, int, int, text, text, text, int, int, text);

-- >>> 0028_dungeon_enter_atomic.sql
-- 0028: entrar na masmorra de forma ATÔMICA.
-- Antes: a rota gastava a energia e a entrada do dia (enter_dungeon) e SÓ DEPOIS criava a luta.
-- Se a criação falhasse (ex.: dois pedidos no mesmo segundo, uma caçada começando junto),
-- o jogador perdia a energia e a entrada sem lutar. Agora tudo acontece numa transação só.
create or replace function public.enter_dungeon_battle(
  p_user uuid, p_dungeon text, p_daily_limit int, p_energy int, p_state jsonb
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public.enter_dungeon(p_user, p_dungeon, p_daily_limit, p_energy);
  begin
    insert into public.battles (user_id, kind, state) values (p_user, 'pve', p_state) returning id into v_id;
  exception when unique_violation then
    -- Já existe uma luta ativa: desfaz energia e entrada (a transação inteira volta).
    raise exception 'in_battle';
  end;
  return v_id;
end;
$$;

revoke execute on function public.enter_dungeon_battle(uuid, text, int, int, jsonb) from public, anon, authenticated;
grant execute on function public.enter_dungeon_battle(uuid, text, int, int, jsonb) to service_role;

-- >>> 0029_items_art_canva.sql
-- 0029: artes definitivas (feitas no Canva) dos 18 equipamentos novos. Só muda o campo image
-- (nome novo com -v2, para a CDN e o navegador não mostrarem a arte provisória em cache).
update public.items
   set data = jsonb_set(data, '{image}', to_jsonb('/assets/items/' || id || '-v2.webp'))
 where id in ('arco_tempestade', 'martelo_trovao', 'machado_colosso', 'cajado_astral', 'arco_longo', 'martelo_guerra',
              'espada_capitao', 'cajado_carvalho', 'machado_guerra', 'capuz_sentinela', 'elmo_estelar', 'couraca_escamas',
              'veste_lunar', 'botas_cavaleiro', 'botas_guardiao', 'grevas_eter', 'anel_tempestade', 'talisma_estelar');

-- >>> 0030_items_progression.sql
-- 0030: progressão completa de equipamentos por classe (99 itens novos nos níveis 5, 7, 10, 13, 15, 17, 20 … 38).
-- Arma, elmo, armadura, botas e acessório para cada estilo (espada, arco, martelo, machado, cajado; peças leves e pesadas).
-- Regera a tabela items inteira (upsert): seguro rodar mais de uma vez.
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra-v2.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra-v2.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho-v2.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade-v2.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao-v2.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso-v2.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":2,"con":1,"str":1,"image":"/assets/items/botas_cavaleiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":5,"con":2,"dex":2,"image":"/assets/items/botas_guardiao-v2.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade-v2.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar-v2.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}'),
  ('espada_do_recruta', 'Espada do Recruta', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/espada_do_recruta.webp"}'),
  ('gladio_de_ferro', 'Gládio de Ferro', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/gladio_de_ferro.webp"}'),
  ('espada_da_guarda', 'Espada da Guarda', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/espada_da_guarda.webp"}'),
  ('sabre_do_veterano', 'Sabre do Veterano', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/sabre_do_veterano.webp"}'),
  ('lamina_do_juramento', 'Lâmina do Juramento', 'weapon', 'epic', '{"slot":"weapon","atk":16,"str":4,"dex":1,"image":"/assets/items/tier/lamina_do_juramento.webp"}'),
  ('espada_runica', 'Espada Rúnica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":4,"dex":2,"image":"/assets/items/tier/espada_runica.webp"}'),
  ('espada_do_alvorecer', 'Espada do Alvorecer', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"dex":2,"image":"/assets/items/tier/espada_do_alvorecer.webp"}'),
  ('montante_real', 'Montante Real', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":6,"dex":2,"image":"/assets/items/tier/montante_real.webp"}'),
  ('lamina_do_firmamento', 'Lâmina do Firmamento', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":6,"dex":2,"image":"/assets/items/tier/lamina_do_firmamento.webp"}'),
  ('espada_do_rei_eterno', 'Espada do Rei Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"str":6,"dex":3,"image":"/assets/items/tier/espada_do_rei_eterno.webp"}'),
  ('arco_do_cacador', 'Arco do Caçador', 'weapon', 'common', '{"slot":"weapon","atk":5,"dex":2,"image":"/assets/items/tier/arco_do_cacador.webp"}'),
  ('arco_de_teixo', 'Arco de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/items/tier/arco_de_teixo.webp"}'),
  ('arco_do_batedor', 'Arco do Batedor', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":2,"image":"/assets/items/tier/arco_do_batedor.webp"}'),
  ('arco_do_vento_norte', 'Arco do Vento Norte', 'weapon', 'epic', '{"slot":"weapon","atk":16,"dex":4,"image":"/assets/items/tier/arco_do_vento_norte.webp"}'),
  ('arco_de_prata_elfica', 'Arco de Prata Élfica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":4,"image":"/assets/items/tier/arco_de_prata_elfica.webp"}'),
  ('arco_estrelado', 'Arco Estrelado', 'weapon', 'epic', '{"slot":"weapon","atk":20,"dex":5,"image":"/assets/items/tier/arco_estrelado.webp"}'),
  ('arco_do_crepusculo', 'Arco do Crepúsculo', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":6,"image":"/assets/items/tier/arco_do_crepusculo.webp"}'),
  ('arco_da_aurora_boreal', 'Arco da Aurora Boreal', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"dex":6,"image":"/assets/items/tier/arco_da_aurora_boreal.webp"}'),
  ('arco_do_ultimo_luar', 'Arco do Último Luar', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"dex":6,"image":"/assets/items/tier/arco_do_ultimo_luar.webp"}'),
  ('martelo_de_pedra', 'Martelo de Pedra', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/martelo_de_pedra.webp"}'),
  ('martelo_do_ferreiro', 'Martelo do Ferreiro', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/martelo_do_ferreiro.webp"}'),
  ('malho_de_bronze', 'Malho de Bronze', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/malho_de_bronze.webp"}'),
  ('martelo_da_montanha', 'Martelo da Montanha', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"con":1,"image":"/assets/items/tier/martelo_da_montanha.webp"}'),
  ('martelo_runico_de_guerra', 'Martelo Rúnico de Guerra', 'weapon', 'epic', '{"slot":"weapon","atk":19,"str":4,"con":2,"image":"/assets/items/tier/martelo_runico_de_guerra.webp"}'),
  ('malho_do_trovao_profundo', 'Malho do Trovão Profundo', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"con":2,"image":"/assets/items/tier/malho_do_trovao_profundo.webp"}'),
  ('martelo_do_rei_anao', 'Martelo do Rei Anão', 'weapon', 'legendary', '{"slot":"weapon","atk":27,"str":6,"con":2,"image":"/assets/items/tier/martelo_do_rei_anao.webp"}'),
  ('martelo_ancestral', 'Martelo Ancestral', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"con":2,"image":"/assets/items/tier/martelo_ancestral.webp"}'),
  ('martelo_do_coracao_da_terra', 'Martelo do Coração da Terra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"con":3,"image":"/assets/items/tier/martelo_do_coracao_da_terra.webp"}'),
  ('machado_do_lenhador', 'Machado do Lenhador', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/machado_do_lenhador.webp"}'),
  ('machado_tribal', 'Machado Tribal', 'weapon', 'rare', '{"slot":"weapon","atk":7,"str":2,"image":"/assets/items/tier/machado_tribal.webp"}'),
  ('machado_de_duas_laminas', 'Machado de Duas Lâminas', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/machado_de_duas_laminas.webp"}'),
  ('machado_do_berserker', 'Machado do Berserker', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/machado_do_berserker.webp"}'),
  ('machado_sanguinario', 'Machado Sanguinário', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/machado_sanguinario.webp"}'),
  ('machado_do_chefe_guerreiro', 'Machado do Chefe Guerreiro', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"image":"/assets/items/tier/machado_do_chefe_guerreiro.webp"}'),
  ('machado_da_furia', 'Machado da Fúria', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/tier/machado_da_furia.webp"}'),
  ('machado_rachador_de_cranios', 'Machado Rachador de Crânios', 'weapon', 'epic', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_rachador_de_cranios.webp"}'),
  ('machado_do_tita', 'Machado do Titã', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"image":"/assets/items/tier/machado_do_tita.webp"}'),
  ('machado_do_fim_dos_tempos', 'Machado do Fim dos Tempos', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"image":"/assets/items/tier/machado_do_fim_dos_tempos.webp"}'),
  ('cajado_do_aprendiz', 'Cajado do Aprendiz', 'weapon', 'common', '{"slot":"weapon","atk":2,"intel":3,"image":"/assets/items/tier/cajado_do_aprendiz.webp"}'),
  ('cajado_de_cristal_azul', 'Cajado de Cristal Azul', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":5,"image":"/assets/items/tier/cajado_de_cristal_azul.webp"}'),
  ('cajado_do_iniciado', 'Cajado do Iniciado', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":6,"image":"/assets/items/tier/cajado_do_iniciado.webp"}'),
  ('cajado_das_mares', 'Cajado das Marés', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_das_mares.webp"}'),
  ('cajado_do_arcanista', 'Cajado do Arcanista', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_do_arcanista.webp"}'),
  ('cajado_da_lua_crescente', 'Cajado da Lua Crescente', 'weapon', 'epic', '{"slot":"weapon","atk":8,"intel":10,"image":"/assets/items/tier/cajado_da_lua_crescente.webp"}'),
  ('cajado_do_arquimago', 'Cajado do Arquimago', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":13,"image":"/assets/items/tier/cajado_do_arquimago.webp"}'),
  ('cajado_das_constelacoes', 'Cajado das Constelações', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_das_constelacoes.webp"}'),
  ('cajado_do_veu_etereo', 'Cajado do Véu Etéreo', 'weapon', 'legendary', '{"slot":"weapon","atk":12,"intel":16,"image":"/assets/items/tier/cajado_do_veu_etereo.webp"}'),
  ('cajado_do_primeiro_arcano', 'Cajado do Primeiro Arcano', 'weapon', 'legendary', '{"slot":"weapon","atk":14,"intel":19,"image":"/assets/items/tier/cajado_do_primeiro_arcano.webp"}'),
  ('capuz_de_la', 'Capuz de Lã', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_de_la.webp"}'),
  ('capuz_do_arqueiro', 'Capuz do Arqueiro', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_do_arqueiro.webp"}'),
  ('diadema_etereo', 'Diadema Etéreo', 'armor', 'epic', '{"slot":"helmet","def":5,"dex":2,"intel":2,"image":"/assets/items/tier/diadema_etereo.webp"}'),
  ('capuz_das_sombras_celestes', 'Capuz das Sombras Celestes', 'armor', 'legendary', '{"slot":"helmet","def":7,"dex":3,"intel":3,"image":"/assets/items/tier/capuz_das_sombras_celestes.webp"}'),
  ('diadema_da_noite_eterna', 'Diadema da Noite Eterna', 'armor', 'legendary', '{"slot":"helmet","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/diadema_da_noite_eterna.webp"}'),
  ('elmo_de_bronze', 'Elmo de Bronze', 'armor', 'common', '{"slot":"helmet","def":2,"con":1,"image":"/assets/items/tier/elmo_de_bronze.webp"}'),
  ('elmo_do_soldado', 'Elmo do Soldado', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/tier/elmo_do_soldado.webp"}'),
  ('elmo_de_placas', 'Elmo de Placas', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/tier/elmo_de_placas.webp"}'),
  ('elmo_do_guardiao', 'Elmo do Guardião', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/tier/elmo_do_guardiao.webp"}'),
  ('elmo_runico', 'Elmo Rúnico', 'armor', 'epic', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/tier/elmo_runico.webp"}'),
  ('elmo_do_colosso', 'Elmo do Colosso', 'armor', 'legendary', '{"slot":"helmet","def":11,"con":3,"image":"/assets/items/tier/elmo_do_colosso.webp"}'),
  ('elmo_do_rei_da_montanha', 'Elmo do Rei da Montanha', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":3,"image":"/assets/items/tier/elmo_do_rei_da_montanha.webp"}'),
  ('tunica_do_aprendiz', 'Túnica do Aprendiz', 'armor', 'common', '{"slot":"armor","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/tunica_do_aprendiz.webp"}'),
  ('veste_do_batedor', 'Veste do Batedor', 'armor', 'rare', '{"slot":"armor","def":4,"dex":2,"intel":2,"image":"/assets/items/tier/veste_do_batedor.webp"}'),
  ('manto_do_arcanista', 'Manto do Arcanista', 'armor', 'epic', '{"slot":"armor","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/manto_do_arcanista.webp"}'),
  ('manto_das_estrelas', 'Manto das Estrelas', 'armor', 'epic', '{"slot":"armor","def":10,"dex":4,"intel":4,"image":"/assets/items/tier/manto_das_estrelas.webp"}'),
  ('veste_do_crepusculo', 'Veste do Crepúsculo', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":5,"intel":5,"image":"/assets/items/tier/veste_do_crepusculo.webp"}'),
  ('manto_do_veu_etereo', 'Manto do Véu Etéreo', 'armor', 'legendary', '{"slot":"armor","def":14,"dex":5,"intel":5,"image":"/assets/items/tier/manto_do_veu_etereo.webp"}'),
  ('cota_de_bronze', 'Cota de Bronze', 'armor', 'common', '{"slot":"armor","def":4,"con":1,"image":"/assets/items/tier/cota_de_bronze.webp"}'),
  ('armadura_de_placas', 'Armadura de Placas', 'armor', 'rare', '{"slot":"armor","def":7,"con":2,"image":"/assets/items/tier/armadura_de_placas.webp"}'),
  ('couraca_do_guardiao', 'Couraça do Guardião', 'armor', 'rare', '{"slot":"armor","def":10,"con":3,"image":"/assets/items/tier/couraca_do_guardiao.webp"}'),
  ('armadura_runica', 'Armadura Rúnica', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/tier/armadura_runica.webp"}'),
  ('armadura_do_colosso', 'Armadura do Colosso', 'armor', 'legendary', '{"slot":"armor","def":20,"con":5,"image":"/assets/items/tier/armadura_do_colosso.webp"}'),
  ('armadura_do_rei_da_montanha', 'Armadura do Rei da Montanha', 'armor', 'legendary', '{"slot":"armor","def":22,"con":6,"image":"/assets/items/tier/armadura_do_rei_da_montanha.webp"}'),
  ('sapatilhas_do_batedor', 'Sapatilhas do Batedor', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"image":"/assets/items/tier/sapatilhas_do_batedor.webp"}'),
  ('botas_do_andarilho', 'Botas do Andarilho', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/tier/botas_do_andarilho.webp"}'),
  ('botas_da_brisa', 'Botas da Brisa', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/tier/botas_da_brisa.webp"}'),
  ('botas_etereas', 'Botas Etéreas', 'armor', 'legendary', '{"slot":"boots","def":6,"dex":2,"image":"/assets/items/tier/botas_etereas.webp"}'),
  ('botas_do_passo_estelar', 'Botas do Passo Estelar', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":3,"image":"/assets/items/tier/botas_do_passo_estelar.webp"}'),
  ('botas_de_bronze', 'Botas de Bronze', 'armor', 'common', '{"slot":"boots","def":2,"con":1,"image":"/assets/items/tier/botas_de_bronze.webp"}'),
  ('grevas_do_soldado', 'Grevas do Soldado', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/tier/grevas_do_soldado.webp"}'),
  ('grevas_de_placas', 'Grevas de Placas', 'armor', 'epic', '{"slot":"boots","def":6,"con":2,"image":"/assets/items/tier/grevas_de_placas.webp"}'),
  ('grevas_do_guardiao', 'Grevas do Guardião', 'armor', 'epic', '{"slot":"boots","def":8,"con":2,"image":"/assets/items/tier/grevas_do_guardiao.webp"}'),
  ('grevas_do_colosso', 'Grevas do Colosso', 'armor', 'legendary', '{"slot":"boots","def":10,"con":2,"image":"/assets/items/tier/grevas_do_colosso.webp"}'),
  ('grevas_do_rei_da_montanha', 'Grevas do Rei da Montanha', 'armor', 'legendary', '{"slot":"boots","def":11,"con":3,"image":"/assets/items/tier/grevas_do_rei_da_montanha.webp"}'),
  ('anel_do_aprendiz', 'Anel do Aprendiz', 'accessory', 'rare', '{"slot":"accessory","intel":4,"def":1,"image":"/assets/items/tier/anel_do_aprendiz.webp"}'),
  ('pingente_arcano', 'Pingente Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/tier/pingente_arcano.webp"}'),
  ('orbe_das_mares', 'Orbe das Marés', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/tier/orbe_das_mares.webp"}'),
  ('coracao_do_primeiro_arcano', 'Coração do Primeiro Arcano', 'accessory', 'legendary', '{"slot":"accessory","intel":15,"def":3,"image":"/assets/items/tier/coracao_do_primeiro_arcano.webp"}'),
  ('anel_da_agilidade', 'Anel da Agilidade', 'accessory', 'rare', '{"slot":"accessory","dex":3,"atk":1,"image":"/assets/items/tier/anel_da_agilidade.webp"}'),
  ('bracelete_do_cacador', 'Bracelete do Caçador', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/tier/bracelete_do_cacador.webp"}'),
  ('anel_do_vento_veloz', 'Anel do Vento Veloz', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":3,"image":"/assets/items/tier/anel_do_vento_veloz.webp"}'),
  ('pena_da_fenix_prateada', 'Pena da Fênix Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":11,"atk":4,"image":"/assets/items/tier/pena_da_fenix_prateada.webp"}'),
  ('bracelete_de_couro', 'Bracelete de Couro', 'accessory', 'rare', '{"slot":"accessory","str":2,"atk":2,"image":"/assets/items/tier/bracelete_de_couro.webp"}'),
  ('anel_do_guerreiro', 'Anel do Guerreiro', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/tier/anel_do_guerreiro.webp"}'),
  ('insignia_do_campeao', 'Insígnia do Campeão', 'accessory', 'legendary', '{"slot":"accessory","str":8,"atk":6,"image":"/assets/items/tier/insignia_do_campeao.webp"}'),
  ('medalhao_do_tita', 'Medalhão do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":10,"atk":7,"image":"/assets/items/tier/medalhao_do_tita.webp"}'),
  ('amuleto_de_pedra', 'Amuleto de Pedra', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/tier/amuleto_de_pedra.webp"}'),
  ('pingente_do_guardiao', 'Pingente do Guardião', 'accessory', 'rare', '{"slot":"accessory","con":6,"def":2,"image":"/assets/items/tier/pingente_do_guardiao.webp"}'),
  ('amuleto_da_montanha', 'Amuleto da Montanha', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":4,"image":"/assets/items/tier/amuleto_da_montanha.webp"}'),
  ('coracao_do_colosso', 'Coração do Colosso', 'accessory', 'legendary', '{"slot":"accessory","con":13,"def":6,"image":"/assets/items/tier/coracao_do_colosso.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0031_energy_regen_faster.sql
-- 0031: energia volta 3× mais rápido — 1 ponto a cada 60 s (antes 180 s).
-- Espelho de ENERGY_REGEN_SECONDS em src/lib/game/rules.ts. Os custos (caçada 3, arena 6) ficam no código.
-- Só troca o 180 por 60 nas duas funções que calculam a energia atual.

create or replace function public.spend_energy(p_user uuid, p_amount int) returns int
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_now_energy int;
  v_max int;
begin
  select * into c from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  v_max := public.f_max_energy(c.dex, c.level);
  v_now_energy := public.f_regen(c.energy, c.energy_updated_at, v_max, 60);
  if v_now_energy < p_amount then raise exception 'not_enough_energy'; end if;
  update public.characters set
    energy = v_now_energy - p_amount,
    energy_updated_at = case
      when v_now_energy >= v_max then now()
      else c.energy_updated_at + make_interval(secs => (v_now_energy - c.energy) * 60)
    end,
    updated_at = now()
  where user_id = p_user;
  perform public.add_counter(p_user, 'ev:energy', p_amount);
  return v_now_energy - p_amount;
end;
$$;

create or replace function public.refill_energy(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.characters;
  v_used int;
  v_price int;
  v_max int;
begin
  select * into c from public.characters where user_id = p_user for update;
  v_max := public.f_max_energy(c.dex, c.level);
  if public.f_regen(c.energy, c.energy_updated_at, v_max, 60) >= v_max then raise exception 'energy_full'; end if;

  v_used := public.bump_counter(p_user, 'energy_refill');
  v_price := least(50, 10 * (v_used + 1));
  perform public.charge(p_user, 'gems', v_price, 'energy_refill');

  update public.characters set energy = v_max, energy_updated_at = now(), updated_at = now() where user_id = p_user;
  return jsonb_build_object('price', v_price, 'energy', v_max);
end;
$$;

-- >>> 0032_set_accessories.sql
-- 0032: 5 acessórios novos para os conjuntos de humano e gronar (Brasão de Valerion, Colar de Presas,
-- Selo do Paladino, Totem de Guerra, Presa do Titã). Os conjuntos em si não usam o banco (sets.ts).
-- Regera a tabela items inteira (upsert): seguro rodar mais de uma vez.
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra-v2.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra-v2.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho-v2.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade-v2.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao-v2.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso-v2.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":2,"con":1,"str":1,"image":"/assets/items/botas_cavaleiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":5,"con":2,"dex":2,"image":"/assets/items/botas_guardiao-v2.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade-v2.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar-v2.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}'),
  ('espada_do_recruta', 'Espada do Recruta', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/espada_do_recruta.webp"}'),
  ('gladio_de_ferro', 'Gládio de Ferro', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/gladio_de_ferro.webp"}'),
  ('espada_da_guarda', 'Espada da Guarda', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/espada_da_guarda.webp"}'),
  ('sabre_do_veterano', 'Sabre do Veterano', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/sabre_do_veterano.webp"}'),
  ('lamina_do_juramento', 'Lâmina do Juramento', 'weapon', 'epic', '{"slot":"weapon","atk":16,"str":4,"dex":1,"image":"/assets/items/tier/lamina_do_juramento.webp"}'),
  ('espada_runica', 'Espada Rúnica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":4,"dex":2,"image":"/assets/items/tier/espada_runica.webp"}'),
  ('espada_do_alvorecer', 'Espada do Alvorecer', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"dex":2,"image":"/assets/items/tier/espada_do_alvorecer.webp"}'),
  ('montante_real', 'Montante Real', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":6,"dex":2,"image":"/assets/items/tier/montante_real.webp"}'),
  ('lamina_do_firmamento', 'Lâmina do Firmamento', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":6,"dex":2,"image":"/assets/items/tier/lamina_do_firmamento.webp"}'),
  ('espada_do_rei_eterno', 'Espada do Rei Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"str":6,"dex":3,"image":"/assets/items/tier/espada_do_rei_eterno.webp"}'),
  ('arco_do_cacador', 'Arco do Caçador', 'weapon', 'common', '{"slot":"weapon","atk":5,"dex":2,"image":"/assets/items/tier/arco_do_cacador.webp"}'),
  ('arco_de_teixo', 'Arco de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/items/tier/arco_de_teixo.webp"}'),
  ('arco_do_batedor', 'Arco do Batedor', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":2,"image":"/assets/items/tier/arco_do_batedor.webp"}'),
  ('arco_do_vento_norte', 'Arco do Vento Norte', 'weapon', 'epic', '{"slot":"weapon","atk":16,"dex":4,"image":"/assets/items/tier/arco_do_vento_norte.webp"}'),
  ('arco_de_prata_elfica', 'Arco de Prata Élfica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":4,"image":"/assets/items/tier/arco_de_prata_elfica.webp"}'),
  ('arco_estrelado', 'Arco Estrelado', 'weapon', 'epic', '{"slot":"weapon","atk":20,"dex":5,"image":"/assets/items/tier/arco_estrelado.webp"}'),
  ('arco_do_crepusculo', 'Arco do Crepúsculo', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":6,"image":"/assets/items/tier/arco_do_crepusculo.webp"}'),
  ('arco_da_aurora_boreal', 'Arco da Aurora Boreal', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"dex":6,"image":"/assets/items/tier/arco_da_aurora_boreal.webp"}'),
  ('arco_do_ultimo_luar', 'Arco do Último Luar', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"dex":6,"image":"/assets/items/tier/arco_do_ultimo_luar.webp"}'),
  ('martelo_de_pedra', 'Martelo de Pedra', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/martelo_de_pedra.webp"}'),
  ('martelo_do_ferreiro', 'Martelo do Ferreiro', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/martelo_do_ferreiro.webp"}'),
  ('malho_de_bronze', 'Malho de Bronze', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/malho_de_bronze.webp"}'),
  ('martelo_da_montanha', 'Martelo da Montanha', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"con":1,"image":"/assets/items/tier/martelo_da_montanha.webp"}'),
  ('martelo_runico_de_guerra', 'Martelo Rúnico de Guerra', 'weapon', 'epic', '{"slot":"weapon","atk":19,"str":4,"con":2,"image":"/assets/items/tier/martelo_runico_de_guerra.webp"}'),
  ('malho_do_trovao_profundo', 'Malho do Trovão Profundo', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"con":2,"image":"/assets/items/tier/malho_do_trovao_profundo.webp"}'),
  ('martelo_do_rei_anao', 'Martelo do Rei Anão', 'weapon', 'legendary', '{"slot":"weapon","atk":27,"str":6,"con":2,"image":"/assets/items/tier/martelo_do_rei_anao.webp"}'),
  ('martelo_ancestral', 'Martelo Ancestral', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"con":2,"image":"/assets/items/tier/martelo_ancestral.webp"}'),
  ('martelo_do_coracao_da_terra', 'Martelo do Coração da Terra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"con":3,"image":"/assets/items/tier/martelo_do_coracao_da_terra.webp"}'),
  ('machado_do_lenhador', 'Machado do Lenhador', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/machado_do_lenhador.webp"}'),
  ('machado_tribal', 'Machado Tribal', 'weapon', 'rare', '{"slot":"weapon","atk":7,"str":2,"image":"/assets/items/tier/machado_tribal.webp"}'),
  ('machado_de_duas_laminas', 'Machado de Duas Lâminas', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/machado_de_duas_laminas.webp"}'),
  ('machado_do_berserker', 'Machado do Berserker', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/machado_do_berserker.webp"}'),
  ('machado_sanguinario', 'Machado Sanguinário', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/machado_sanguinario.webp"}'),
  ('machado_do_chefe_guerreiro', 'Machado do Chefe Guerreiro', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"image":"/assets/items/tier/machado_do_chefe_guerreiro.webp"}'),
  ('machado_da_furia', 'Machado da Fúria', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/tier/machado_da_furia.webp"}'),
  ('machado_rachador_de_cranios', 'Machado Rachador de Crânios', 'weapon', 'epic', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_rachador_de_cranios.webp"}'),
  ('machado_do_tita', 'Machado do Titã', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"image":"/assets/items/tier/machado_do_tita.webp"}'),
  ('machado_do_fim_dos_tempos', 'Machado do Fim dos Tempos', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"image":"/assets/items/tier/machado_do_fim_dos_tempos.webp"}'),
  ('cajado_do_aprendiz', 'Cajado do Aprendiz', 'weapon', 'common', '{"slot":"weapon","atk":2,"intel":3,"image":"/assets/items/tier/cajado_do_aprendiz.webp"}'),
  ('cajado_de_cristal_azul', 'Cajado de Cristal Azul', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":5,"image":"/assets/items/tier/cajado_de_cristal_azul.webp"}'),
  ('cajado_do_iniciado', 'Cajado do Iniciado', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":6,"image":"/assets/items/tier/cajado_do_iniciado.webp"}'),
  ('cajado_das_mares', 'Cajado das Marés', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_das_mares.webp"}'),
  ('cajado_do_arcanista', 'Cajado do Arcanista', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_do_arcanista.webp"}'),
  ('cajado_da_lua_crescente', 'Cajado da Lua Crescente', 'weapon', 'epic', '{"slot":"weapon","atk":8,"intel":10,"image":"/assets/items/tier/cajado_da_lua_crescente.webp"}'),
  ('cajado_do_arquimago', 'Cajado do Arquimago', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":13,"image":"/assets/items/tier/cajado_do_arquimago.webp"}'),
  ('cajado_das_constelacoes', 'Cajado das Constelações', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_das_constelacoes.webp"}'),
  ('cajado_do_veu_etereo', 'Cajado do Véu Etéreo', 'weapon', 'legendary', '{"slot":"weapon","atk":12,"intel":16,"image":"/assets/items/tier/cajado_do_veu_etereo.webp"}'),
  ('cajado_do_primeiro_arcano', 'Cajado do Primeiro Arcano', 'weapon', 'legendary', '{"slot":"weapon","atk":14,"intel":19,"image":"/assets/items/tier/cajado_do_primeiro_arcano.webp"}'),
  ('capuz_de_la', 'Capuz de Lã', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_de_la.webp"}'),
  ('capuz_do_arqueiro', 'Capuz do Arqueiro', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_do_arqueiro.webp"}'),
  ('diadema_etereo', 'Diadema Etéreo', 'armor', 'epic', '{"slot":"helmet","def":5,"dex":2,"intel":2,"image":"/assets/items/tier/diadema_etereo.webp"}'),
  ('capuz_das_sombras_celestes', 'Capuz das Sombras Celestes', 'armor', 'legendary', '{"slot":"helmet","def":7,"dex":3,"intel":3,"image":"/assets/items/tier/capuz_das_sombras_celestes.webp"}'),
  ('diadema_da_noite_eterna', 'Diadema da Noite Eterna', 'armor', 'legendary', '{"slot":"helmet","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/diadema_da_noite_eterna.webp"}'),
  ('elmo_de_bronze', 'Elmo de Bronze', 'armor', 'common', '{"slot":"helmet","def":2,"con":1,"image":"/assets/items/tier/elmo_de_bronze.webp"}'),
  ('elmo_do_soldado', 'Elmo do Soldado', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/tier/elmo_do_soldado.webp"}'),
  ('elmo_de_placas', 'Elmo de Placas', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/tier/elmo_de_placas.webp"}'),
  ('elmo_do_guardiao', 'Elmo do Guardião', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/tier/elmo_do_guardiao.webp"}'),
  ('elmo_runico', 'Elmo Rúnico', 'armor', 'epic', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/tier/elmo_runico.webp"}'),
  ('elmo_do_colosso', 'Elmo do Colosso', 'armor', 'legendary', '{"slot":"helmet","def":11,"con":3,"image":"/assets/items/tier/elmo_do_colosso.webp"}'),
  ('elmo_do_rei_da_montanha', 'Elmo do Rei da Montanha', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":3,"image":"/assets/items/tier/elmo_do_rei_da_montanha.webp"}'),
  ('tunica_do_aprendiz', 'Túnica do Aprendiz', 'armor', 'common', '{"slot":"armor","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/tunica_do_aprendiz.webp"}'),
  ('veste_do_batedor', 'Veste do Batedor', 'armor', 'rare', '{"slot":"armor","def":4,"dex":2,"intel":2,"image":"/assets/items/tier/veste_do_batedor.webp"}'),
  ('manto_do_arcanista', 'Manto do Arcanista', 'armor', 'epic', '{"slot":"armor","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/manto_do_arcanista.webp"}'),
  ('manto_das_estrelas', 'Manto das Estrelas', 'armor', 'epic', '{"slot":"armor","def":10,"dex":4,"intel":4,"image":"/assets/items/tier/manto_das_estrelas.webp"}'),
  ('veste_do_crepusculo', 'Veste do Crepúsculo', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":5,"intel":5,"image":"/assets/items/tier/veste_do_crepusculo.webp"}'),
  ('manto_do_veu_etereo', 'Manto do Véu Etéreo', 'armor', 'legendary', '{"slot":"armor","def":14,"dex":5,"intel":5,"image":"/assets/items/tier/manto_do_veu_etereo.webp"}'),
  ('cota_de_bronze', 'Cota de Bronze', 'armor', 'common', '{"slot":"armor","def":4,"con":1,"image":"/assets/items/tier/cota_de_bronze.webp"}'),
  ('armadura_de_placas', 'Armadura de Placas', 'armor', 'rare', '{"slot":"armor","def":7,"con":2,"image":"/assets/items/tier/armadura_de_placas.webp"}'),
  ('couraca_do_guardiao', 'Couraça do Guardião', 'armor', 'rare', '{"slot":"armor","def":10,"con":3,"image":"/assets/items/tier/couraca_do_guardiao.webp"}'),
  ('armadura_runica', 'Armadura Rúnica', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/tier/armadura_runica.webp"}'),
  ('armadura_do_colosso', 'Armadura do Colosso', 'armor', 'legendary', '{"slot":"armor","def":20,"con":5,"image":"/assets/items/tier/armadura_do_colosso.webp"}'),
  ('armadura_do_rei_da_montanha', 'Armadura do Rei da Montanha', 'armor', 'legendary', '{"slot":"armor","def":22,"con":6,"image":"/assets/items/tier/armadura_do_rei_da_montanha.webp"}'),
  ('sapatilhas_do_batedor', 'Sapatilhas do Batedor', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"image":"/assets/items/tier/sapatilhas_do_batedor.webp"}'),
  ('botas_do_andarilho', 'Botas do Andarilho', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/tier/botas_do_andarilho.webp"}'),
  ('botas_da_brisa', 'Botas da Brisa', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/tier/botas_da_brisa.webp"}'),
  ('botas_etereas', 'Botas Etéreas', 'armor', 'legendary', '{"slot":"boots","def":6,"dex":2,"image":"/assets/items/tier/botas_etereas.webp"}'),
  ('botas_do_passo_estelar', 'Botas do Passo Estelar', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":3,"image":"/assets/items/tier/botas_do_passo_estelar.webp"}'),
  ('botas_de_bronze', 'Botas de Bronze', 'armor', 'common', '{"slot":"boots","def":2,"con":1,"image":"/assets/items/tier/botas_de_bronze.webp"}'),
  ('grevas_do_soldado', 'Grevas do Soldado', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/tier/grevas_do_soldado.webp"}'),
  ('grevas_de_placas', 'Grevas de Placas', 'armor', 'epic', '{"slot":"boots","def":6,"con":2,"image":"/assets/items/tier/grevas_de_placas.webp"}'),
  ('grevas_do_guardiao', 'Grevas do Guardião', 'armor', 'epic', '{"slot":"boots","def":8,"con":2,"image":"/assets/items/tier/grevas_do_guardiao.webp"}'),
  ('grevas_do_colosso', 'Grevas do Colosso', 'armor', 'legendary', '{"slot":"boots","def":10,"con":2,"image":"/assets/items/tier/grevas_do_colosso.webp"}'),
  ('grevas_do_rei_da_montanha', 'Grevas do Rei da Montanha', 'armor', 'legendary', '{"slot":"boots","def":11,"con":3,"image":"/assets/items/tier/grevas_do_rei_da_montanha.webp"}'),
  ('anel_do_aprendiz', 'Anel do Aprendiz', 'accessory', 'rare', '{"slot":"accessory","intel":4,"def":1,"image":"/assets/items/tier/anel_do_aprendiz.webp"}'),
  ('pingente_arcano', 'Pingente Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/tier/pingente_arcano.webp"}'),
  ('orbe_das_mares', 'Orbe das Marés', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/tier/orbe_das_mares.webp"}'),
  ('coracao_do_primeiro_arcano', 'Coração do Primeiro Arcano', 'accessory', 'legendary', '{"slot":"accessory","intel":15,"def":3,"image":"/assets/items/tier/coracao_do_primeiro_arcano.webp"}'),
  ('anel_da_agilidade', 'Anel da Agilidade', 'accessory', 'rare', '{"slot":"accessory","dex":3,"atk":1,"image":"/assets/items/tier/anel_da_agilidade.webp"}'),
  ('bracelete_do_cacador', 'Bracelete do Caçador', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/tier/bracelete_do_cacador.webp"}'),
  ('anel_do_vento_veloz', 'Anel do Vento Veloz', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":3,"image":"/assets/items/tier/anel_do_vento_veloz.webp"}'),
  ('pena_da_fenix_prateada', 'Pena da Fênix Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":11,"atk":4,"image":"/assets/items/tier/pena_da_fenix_prateada.webp"}'),
  ('bracelete_de_couro', 'Bracelete de Couro', 'accessory', 'rare', '{"slot":"accessory","str":2,"atk":2,"image":"/assets/items/tier/bracelete_de_couro.webp"}'),
  ('anel_do_guerreiro', 'Anel do Guerreiro', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/tier/anel_do_guerreiro.webp"}'),
  ('brasao_de_valerion', 'Brasão de Valerion', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"dex":1,"image":"/assets/items/tier/brasao_de_valerion.webp"}'),
  ('colar_de_presas', 'Colar de Presas', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"con":1,"image":"/assets/items/tier/colar_de_presas.webp"}'),
  ('selo_do_paladino', 'Selo do Paladino', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"def":2,"image":"/assets/items/tier/selo_do_paladino.webp"}'),
  ('totem_de_guerra', 'Totem de Guerra', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"con":3,"image":"/assets/items/tier/totem_de_guerra.webp"}'),
  ('presa_do_tita', 'Presa do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":9,"atk":7,"con":3,"image":"/assets/items/tier/presa_do_tita.webp"}'),
  ('insignia_do_campeao', 'Insígnia do Campeão', 'accessory', 'legendary', '{"slot":"accessory","str":8,"atk":6,"image":"/assets/items/tier/insignia_do_campeao.webp"}'),
  ('medalhao_do_tita', 'Medalhão do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":10,"atk":7,"image":"/assets/items/tier/medalhao_do_tita.webp"}'),
  ('amuleto_de_pedra', 'Amuleto de Pedra', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/tier/amuleto_de_pedra.webp"}'),
  ('pingente_do_guardiao', 'Pingente do Guardião', 'accessory', 'rare', '{"slot":"accessory","con":6,"def":2,"image":"/assets/items/tier/pingente_do_guardiao.webp"}'),
  ('amuleto_da_montanha', 'Amuleto da Montanha', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":4,"image":"/assets/items/tier/amuleto_da_montanha.webp"}'),
  ('coracao_do_colosso', 'Coração do Colosso', 'accessory', 'legendary', '{"slot":"accessory","con":13,"def":6,"image":"/assets/items/tier/coracao_do_colosso.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0033_pvp_daily_refill.sql
-- 0033: Arena com limite diário de 15 duelos e renovação com gemas (+15 duelos, 1 vez por dia).
-- O limite e o preço vêm do servidor (DAILY_DUELS / DUEL_REFILL em src/lib/game/rules.ts).
-- Gemas e contador numa transação só: sem gemas → nada muda; 2ª compra no dia → daily_limit.
create or replace function public.buy_pvp_refill(p_user uuid, p_limit int, p_price int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  v_n := public.bump_counter(p_user, 'pvp_refill');          -- compras ANTES desta, hoje
  if v_n >= p_limit then raise exception 'daily_limit'; end if;
  perform public.charge(p_user, 'gems', p_price, 'pvp_refill', 'pvp_refill:' || p_user || ':' || current_date || ':' || v_n);
  return v_n + 1;
end;
$$;
revoke execute on function public.buy_pvp_refill(uuid, int, int) from public, anon, authenticated;
grant execute on function public.buy_pvp_refill(uuid, int, int) to service_role;

-- >>> 0034_story_trail.sql
-- 0034: modo história com trechos — 2 lutas antes do chefe de cada capítulo.
-- O progresso fica em user_counters (chave 'story_trail', dia fixo 2000-01-01):
--   valor = capítulo × 10 + trechos vencidos. Ex.: 62 = capítulo 6, 2 trechos vencidos.
-- Ao concluir um capítulo o valor antigo deixa de valer sozinho (o capítulo muda), então não precisa limpar.
create or replace function public.advance_story_trail(p_user uuid, p_chapter int, p_step int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_cur int; v_val int; v_done int;
begin
  if p_step < 1 or p_step > 9 then raise exception 'invalid_action'; end if;
  select story_chapter into v_cur from public.characters where user_id = p_user for update;
  if v_cur is null then raise exception 'no_character'; end if;
  if p_chapter <> v_cur + 1 then raise exception 'invalid_action'; end if;

  select value into v_val from public.user_counters where user_id = p_user and key = 'story_trail' and day = date '2000-01-01';
  v_done := case when coalesce(v_val, 0) / 10 = p_chapter then coalesce(v_val, 0) % 10 else 0 end;
  if p_step <> v_done + 1 then return v_done; end if;   -- repetido: não muda nada

  insert into public.user_counters (user_id, key, day, value) values (p_user, 'story_trail', date '2000-01-01', p_chapter * 10 + p_step)
    on conflict (user_id, key, day) do update set value = excluded.value;
  return p_step;
end;
$$;
revoke execute on function public.advance_story_trail(uuid, int, int) from public, anon, authenticated;
grant execute on function public.advance_story_trail(uuid, int, int) to service_role;

-- >>> 0035_world_boss.sql
-- 0035: Chefe do Mundo — todos os dias às 21h (Brasília), 1 hora, vida compartilhada por todos os jogadores.
-- Horário, dano (combat.ts), vida e sorteio de itens são decididos no servidor (src/lib/game/worldBoss.ts).
-- Aqui: o chefe do dia, os golpes de cada jogador e o ataque atômico (limite + energia + vida numa transação).

create table if not exists public.world_bosses (
  day          date        primary key,          -- data do evento no horário de Brasília
  boss_id      text        not null,
  hp           bigint      not null check (hp >= 0),
  max_hp       bigint      not null check (max_hp > 0),
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  defeated_at  timestamptz
);

create table if not exists public.world_boss_hits (
  day      date   not null references public.world_bosses (day) on delete cascade,
  user_id  uuid   not null references auth.users (id) on delete cascade,
  damage   bigint not null default 0,
  attacks  int    not null default 0,
  primary key (day, user_id)
);
create index if not exists world_boss_hits_rank on public.world_boss_hits (day, damage desc);

alter table public.world_bosses    enable row level security;
alter table public.world_boss_hits enable row level security;
drop policy if exists "world boss visible" on public.world_bosses;
drop policy if exists "world hits visible" on public.world_boss_hits;
create policy "world boss visible" on public.world_bosses    for select to authenticated using (true);
create policy "world hits visible" on public.world_boss_hits for select to authenticated using (true);
revoke all on public.world_bosses, public.world_boss_hits from anon;
revoke insert, update, delete, truncate on public.world_bosses, public.world_boss_hits from authenticated;
grant select on public.world_bosses, public.world_boss_hits to authenticated;

-- Um ataque. p_boss_id/p_max_hp/p_starts/p_ends só valem na criação do chefe do dia (1º ataque).
create or replace function public.world_boss_attack(
  p_user uuid, p_day date, p_boss_id text, p_max_hp bigint, p_starts timestamptz, p_ends timestamptz,
  p_damage bigint, p_limit int, p_energy int
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b public.world_bosses; v_dealt bigint; v_used int;
begin
  insert into public.world_bosses (day, boss_id, hp, max_hp, starts_at, ends_at)
    values (p_day, p_boss_id, p_max_hp, p_max_hp, p_starts, p_ends) on conflict do nothing;
  select * into b from public.world_bosses where day = p_day for update;
  if now() < b.starts_at or now() >= b.ends_at then raise exception 'world_boss_closed'; end if;
  if b.hp <= 0 then raise exception 'boss_defeated'; end if;

  select coalesce(attacks, 0) into v_used from public.world_boss_hits where day = p_day and user_id = p_user;
  if coalesce(v_used, 0) >= p_limit then raise exception 'daily_limit'; end if;
  perform public.spend_energy(p_user, p_energy);

  v_dealt := least(b.hp, greatest(0, p_damage));
  update public.world_bosses set hp = hp - v_dealt,
    defeated_at = case when hp - v_dealt <= 0 then now() else null end
    where day = p_day;
  insert into public.world_boss_hits (day, user_id, damage, attacks) values (p_day, p_user, v_dealt, 1)
    on conflict (day, user_id) do update set damage = public.world_boss_hits.damage + v_dealt, attacks = public.world_boss_hits.attacks + 1;
  perform public.record_event(p_user, 'world_boss', 1);

  return jsonb_build_object('dealt', v_dealt, 'hp', b.hp - v_dealt, 'defeated', b.hp - v_dealt <= 0);
end;
$$;
revoke execute on function public.world_boss_attack(uuid, date, text, bigint, timestamptz, timestamptz, bigint, int, int) from public, anon, authenticated;
grant execute on function public.world_boss_attack(uuid, date, text, bigint, timestamptz, timestamptz, bigint, int, int) to service_role;

-- Itens exclusivos do Chefe do Mundo (regera a tabela items inteira, upsert: seguro rodar mais de uma vez).
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra-v2.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra-v2.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho-v2.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade-v2.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao-v2.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso-v2.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":2,"con":1,"str":1,"image":"/assets/items/botas_cavaleiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":5,"con":2,"dex":2,"image":"/assets/items/botas_guardiao-v2.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":3,"intel":3,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade-v2.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar-v2.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}'),
  ('espada_do_recruta', 'Espada do Recruta', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/espada_do_recruta.webp"}'),
  ('gladio_de_ferro', 'Gládio de Ferro', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/gladio_de_ferro.webp"}'),
  ('espada_da_guarda', 'Espada da Guarda', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/espada_da_guarda.webp"}'),
  ('sabre_do_veterano', 'Sabre do Veterano', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/sabre_do_veterano.webp"}'),
  ('lamina_do_juramento', 'Lâmina do Juramento', 'weapon', 'epic', '{"slot":"weapon","atk":16,"str":4,"dex":1,"image":"/assets/items/tier/lamina_do_juramento.webp"}'),
  ('espada_runica', 'Espada Rúnica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":4,"dex":2,"image":"/assets/items/tier/espada_runica.webp"}'),
  ('espada_do_alvorecer', 'Espada do Alvorecer', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"dex":2,"image":"/assets/items/tier/espada_do_alvorecer.webp"}'),
  ('montante_real', 'Montante Real', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":6,"dex":2,"image":"/assets/items/tier/montante_real.webp"}'),
  ('lamina_do_firmamento', 'Lâmina do Firmamento', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":6,"dex":2,"image":"/assets/items/tier/lamina_do_firmamento.webp"}'),
  ('espada_do_rei_eterno', 'Espada do Rei Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"str":6,"dex":3,"image":"/assets/items/tier/espada_do_rei_eterno.webp"}'),
  ('arco_do_cacador', 'Arco do Caçador', 'weapon', 'common', '{"slot":"weapon","atk":5,"dex":2,"image":"/assets/items/tier/arco_do_cacador.webp"}'),
  ('arco_de_teixo', 'Arco de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/items/tier/arco_de_teixo.webp"}'),
  ('arco_do_batedor', 'Arco do Batedor', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":2,"image":"/assets/items/tier/arco_do_batedor.webp"}'),
  ('arco_do_vento_norte', 'Arco do Vento Norte', 'weapon', 'epic', '{"slot":"weapon","atk":16,"dex":4,"image":"/assets/items/tier/arco_do_vento_norte.webp"}'),
  ('arco_de_prata_elfica', 'Arco de Prata Élfica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":4,"image":"/assets/items/tier/arco_de_prata_elfica.webp"}'),
  ('arco_estrelado', 'Arco Estrelado', 'weapon', 'epic', '{"slot":"weapon","atk":20,"dex":5,"image":"/assets/items/tier/arco_estrelado.webp"}'),
  ('arco_do_crepusculo', 'Arco do Crepúsculo', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":6,"image":"/assets/items/tier/arco_do_crepusculo.webp"}'),
  ('arco_da_aurora_boreal', 'Arco da Aurora Boreal', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"dex":6,"image":"/assets/items/tier/arco_da_aurora_boreal.webp"}'),
  ('arco_do_ultimo_luar', 'Arco do Último Luar', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"dex":6,"image":"/assets/items/tier/arco_do_ultimo_luar.webp"}'),
  ('martelo_de_pedra', 'Martelo de Pedra', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/martelo_de_pedra.webp"}'),
  ('martelo_do_ferreiro', 'Martelo do Ferreiro', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/martelo_do_ferreiro.webp"}'),
  ('malho_de_bronze', 'Malho de Bronze', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/malho_de_bronze.webp"}'),
  ('martelo_da_montanha', 'Martelo da Montanha', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"con":1,"image":"/assets/items/tier/martelo_da_montanha.webp"}'),
  ('martelo_runico_de_guerra', 'Martelo Rúnico de Guerra', 'weapon', 'epic', '{"slot":"weapon","atk":19,"str":4,"con":2,"image":"/assets/items/tier/martelo_runico_de_guerra.webp"}'),
  ('malho_do_trovao_profundo', 'Malho do Trovão Profundo', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"con":2,"image":"/assets/items/tier/malho_do_trovao_profundo.webp"}'),
  ('martelo_do_rei_anao', 'Martelo do Rei Anão', 'weapon', 'legendary', '{"slot":"weapon","atk":27,"str":6,"con":2,"image":"/assets/items/tier/martelo_do_rei_anao.webp"}'),
  ('martelo_ancestral', 'Martelo Ancestral', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"con":2,"image":"/assets/items/tier/martelo_ancestral.webp"}'),
  ('martelo_do_coracao_da_terra', 'Martelo do Coração da Terra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"con":3,"image":"/assets/items/tier/martelo_do_coracao_da_terra.webp"}'),
  ('machado_do_lenhador', 'Machado do Lenhador', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/machado_do_lenhador.webp"}'),
  ('machado_tribal', 'Machado Tribal', 'weapon', 'rare', '{"slot":"weapon","atk":7,"str":2,"image":"/assets/items/tier/machado_tribal.webp"}'),
  ('machado_de_duas_laminas', 'Machado de Duas Lâminas', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/machado_de_duas_laminas.webp"}'),
  ('machado_do_berserker', 'Machado do Berserker', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/machado_do_berserker.webp"}'),
  ('machado_sanguinario', 'Machado Sanguinário', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/machado_sanguinario.webp"}'),
  ('machado_do_chefe_guerreiro', 'Machado do Chefe Guerreiro', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"image":"/assets/items/tier/machado_do_chefe_guerreiro.webp"}'),
  ('machado_da_furia', 'Machado da Fúria', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/tier/machado_da_furia.webp"}'),
  ('machado_rachador_de_cranios', 'Machado Rachador de Crânios', 'weapon', 'epic', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_rachador_de_cranios.webp"}'),
  ('machado_do_tita', 'Machado do Titã', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"image":"/assets/items/tier/machado_do_tita.webp"}'),
  ('machado_do_fim_dos_tempos', 'Machado do Fim dos Tempos', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"image":"/assets/items/tier/machado_do_fim_dos_tempos.webp"}'),
  ('cajado_do_aprendiz', 'Cajado do Aprendiz', 'weapon', 'common', '{"slot":"weapon","atk":2,"intel":3,"image":"/assets/items/tier/cajado_do_aprendiz.webp"}'),
  ('cajado_de_cristal_azul', 'Cajado de Cristal Azul', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":5,"image":"/assets/items/tier/cajado_de_cristal_azul.webp"}'),
  ('cajado_do_iniciado', 'Cajado do Iniciado', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":6,"image":"/assets/items/tier/cajado_do_iniciado.webp"}'),
  ('cajado_das_mares', 'Cajado das Marés', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_das_mares.webp"}'),
  ('cajado_do_arcanista', 'Cajado do Arcanista', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_do_arcanista.webp"}'),
  ('cajado_da_lua_crescente', 'Cajado da Lua Crescente', 'weapon', 'epic', '{"slot":"weapon","atk":8,"intel":10,"image":"/assets/items/tier/cajado_da_lua_crescente.webp"}'),
  ('cajado_do_arquimago', 'Cajado do Arquimago', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":13,"image":"/assets/items/tier/cajado_do_arquimago.webp"}'),
  ('cajado_das_constelacoes', 'Cajado das Constelações', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_das_constelacoes.webp"}'),
  ('cajado_do_veu_etereo', 'Cajado do Véu Etéreo', 'weapon', 'legendary', '{"slot":"weapon","atk":12,"intel":16,"image":"/assets/items/tier/cajado_do_veu_etereo.webp"}'),
  ('cajado_do_primeiro_arcano', 'Cajado do Primeiro Arcano', 'weapon', 'legendary', '{"slot":"weapon","atk":14,"intel":19,"image":"/assets/items/tier/cajado_do_primeiro_arcano.webp"}'),
  ('capuz_de_la', 'Capuz de Lã', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_de_la.webp"}'),
  ('capuz_do_arqueiro', 'Capuz do Arqueiro', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_do_arqueiro.webp"}'),
  ('diadema_etereo', 'Diadema Etéreo', 'armor', 'epic', '{"slot":"helmet","def":5,"dex":2,"intel":2,"image":"/assets/items/tier/diadema_etereo.webp"}'),
  ('capuz_das_sombras_celestes', 'Capuz das Sombras Celestes', 'armor', 'legendary', '{"slot":"helmet","def":7,"dex":3,"intel":3,"image":"/assets/items/tier/capuz_das_sombras_celestes.webp"}'),
  ('diadema_da_noite_eterna', 'Diadema da Noite Eterna', 'armor', 'legendary', '{"slot":"helmet","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/diadema_da_noite_eterna.webp"}'),
  ('elmo_de_bronze', 'Elmo de Bronze', 'armor', 'common', '{"slot":"helmet","def":2,"con":1,"image":"/assets/items/tier/elmo_de_bronze.webp"}'),
  ('elmo_do_soldado', 'Elmo do Soldado', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/tier/elmo_do_soldado.webp"}'),
  ('elmo_de_placas', 'Elmo de Placas', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/tier/elmo_de_placas.webp"}'),
  ('elmo_do_guardiao', 'Elmo do Guardião', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/tier/elmo_do_guardiao.webp"}'),
  ('elmo_runico', 'Elmo Rúnico', 'armor', 'epic', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/tier/elmo_runico.webp"}'),
  ('elmo_do_colosso', 'Elmo do Colosso', 'armor', 'legendary', '{"slot":"helmet","def":11,"con":3,"image":"/assets/items/tier/elmo_do_colosso.webp"}'),
  ('elmo_do_rei_da_montanha', 'Elmo do Rei da Montanha', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":3,"image":"/assets/items/tier/elmo_do_rei_da_montanha.webp"}'),
  ('tunica_do_aprendiz', 'Túnica do Aprendiz', 'armor', 'common', '{"slot":"armor","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/tunica_do_aprendiz.webp"}'),
  ('veste_do_batedor', 'Veste do Batedor', 'armor', 'rare', '{"slot":"armor","def":4,"dex":2,"intel":2,"image":"/assets/items/tier/veste_do_batedor.webp"}'),
  ('manto_do_arcanista', 'Manto do Arcanista', 'armor', 'epic', '{"slot":"armor","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/manto_do_arcanista.webp"}'),
  ('manto_das_estrelas', 'Manto das Estrelas', 'armor', 'epic', '{"slot":"armor","def":10,"dex":4,"intel":4,"image":"/assets/items/tier/manto_das_estrelas.webp"}'),
  ('veste_do_crepusculo', 'Veste do Crepúsculo', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":5,"intel":5,"image":"/assets/items/tier/veste_do_crepusculo.webp"}'),
  ('manto_do_veu_etereo', 'Manto do Véu Etéreo', 'armor', 'legendary', '{"slot":"armor","def":14,"dex":5,"intel":5,"image":"/assets/items/tier/manto_do_veu_etereo.webp"}'),
  ('cota_de_bronze', 'Cota de Bronze', 'armor', 'common', '{"slot":"armor","def":4,"con":1,"image":"/assets/items/tier/cota_de_bronze.webp"}'),
  ('armadura_de_placas', 'Armadura de Placas', 'armor', 'rare', '{"slot":"armor","def":7,"con":2,"image":"/assets/items/tier/armadura_de_placas.webp"}'),
  ('couraca_do_guardiao', 'Couraça do Guardião', 'armor', 'rare', '{"slot":"armor","def":10,"con":3,"image":"/assets/items/tier/couraca_do_guardiao.webp"}'),
  ('armadura_runica', 'Armadura Rúnica', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/tier/armadura_runica.webp"}'),
  ('armadura_do_colosso', 'Armadura do Colosso', 'armor', 'legendary', '{"slot":"armor","def":20,"con":5,"image":"/assets/items/tier/armadura_do_colosso.webp"}'),
  ('armadura_do_rei_da_montanha', 'Armadura do Rei da Montanha', 'armor', 'legendary', '{"slot":"armor","def":22,"con":6,"image":"/assets/items/tier/armadura_do_rei_da_montanha.webp"}'),
  ('sapatilhas_do_batedor', 'Sapatilhas do Batedor', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"image":"/assets/items/tier/sapatilhas_do_batedor.webp"}'),
  ('botas_do_andarilho', 'Botas do Andarilho', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/tier/botas_do_andarilho.webp"}'),
  ('botas_da_brisa', 'Botas da Brisa', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/tier/botas_da_brisa.webp"}'),
  ('botas_etereas', 'Botas Etéreas', 'armor', 'legendary', '{"slot":"boots","def":6,"dex":2,"image":"/assets/items/tier/botas_etereas.webp"}'),
  ('botas_do_passo_estelar', 'Botas do Passo Estelar', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":3,"image":"/assets/items/tier/botas_do_passo_estelar.webp"}'),
  ('botas_de_bronze', 'Botas de Bronze', 'armor', 'common', '{"slot":"boots","def":2,"con":1,"image":"/assets/items/tier/botas_de_bronze.webp"}'),
  ('grevas_do_soldado', 'Grevas do Soldado', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/tier/grevas_do_soldado.webp"}'),
  ('grevas_de_placas', 'Grevas de Placas', 'armor', 'epic', '{"slot":"boots","def":6,"con":2,"image":"/assets/items/tier/grevas_de_placas.webp"}'),
  ('grevas_do_guardiao', 'Grevas do Guardião', 'armor', 'epic', '{"slot":"boots","def":8,"con":2,"image":"/assets/items/tier/grevas_do_guardiao.webp"}'),
  ('grevas_do_colosso', 'Grevas do Colosso', 'armor', 'legendary', '{"slot":"boots","def":10,"con":2,"image":"/assets/items/tier/grevas_do_colosso.webp"}'),
  ('grevas_do_rei_da_montanha', 'Grevas do Rei da Montanha', 'armor', 'legendary', '{"slot":"boots","def":11,"con":3,"image":"/assets/items/tier/grevas_do_rei_da_montanha.webp"}'),
  ('anel_do_aprendiz', 'Anel do Aprendiz', 'accessory', 'rare', '{"slot":"accessory","intel":4,"def":1,"image":"/assets/items/tier/anel_do_aprendiz.webp"}'),
  ('pingente_arcano', 'Pingente Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/tier/pingente_arcano.webp"}'),
  ('orbe_das_mares', 'Orbe das Marés', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/tier/orbe_das_mares.webp"}'),
  ('coracao_do_primeiro_arcano', 'Coração do Primeiro Arcano', 'accessory', 'legendary', '{"slot":"accessory","intel":15,"def":3,"image":"/assets/items/tier/coracao_do_primeiro_arcano.webp"}'),
  ('anel_da_agilidade', 'Anel da Agilidade', 'accessory', 'rare', '{"slot":"accessory","dex":3,"atk":1,"image":"/assets/items/tier/anel_da_agilidade.webp"}'),
  ('bracelete_do_cacador', 'Bracelete do Caçador', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/tier/bracelete_do_cacador.webp"}'),
  ('anel_do_vento_veloz', 'Anel do Vento Veloz', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":3,"image":"/assets/items/tier/anel_do_vento_veloz.webp"}'),
  ('pena_da_fenix_prateada', 'Pena da Fênix Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":11,"atk":4,"image":"/assets/items/tier/pena_da_fenix_prateada.webp"}'),
  ('bracelete_de_couro', 'Bracelete de Couro', 'accessory', 'rare', '{"slot":"accessory","str":2,"atk":2,"image":"/assets/items/tier/bracelete_de_couro.webp"}'),
  ('anel_do_guerreiro', 'Anel do Guerreiro', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/tier/anel_do_guerreiro.webp"}'),
  ('brasao_de_valerion', 'Brasão de Valerion', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"dex":1,"image":"/assets/items/tier/brasao_de_valerion.webp"}'),
  ('colar_de_presas', 'Colar de Presas', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"con":1,"image":"/assets/items/tier/colar_de_presas.webp"}'),
  ('selo_do_paladino', 'Selo do Paladino', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"def":2,"image":"/assets/items/tier/selo_do_paladino.webp"}'),
  ('totem_de_guerra', 'Totem de Guerra', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"con":3,"image":"/assets/items/tier/totem_de_guerra.webp"}'),
  ('presa_do_tita', 'Presa do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":9,"atk":7,"con":3,"image":"/assets/items/tier/presa_do_tita.webp"}'),
  ('lamina_eclipse_solar', 'Lâmina do Eclipse Solar', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"dex":3,"image":"/assets/items/tier/lamina_eclipse_solar.webp"}'),
  ('arco_cometa_errante', 'Arco do Cometa Errante', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/tier/arco_cometa_errante.webp"}'),
  ('martelo_nucleo_ardente', 'Martelo do Núcleo Ardente', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"con":3,"image":"/assets/items/tier/martelo_nucleo_ardente.webp"}'),
  ('machado_devorador_mundos', 'Machado do Devorador de Mundos', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_devorador_mundos.webp"}'),
  ('cajado_abismo_estelar', 'Cajado do Abismo Estelar', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_abismo_estelar.webp"}'),
  ('selo_rei_dourado', 'Selo do Rei Dourado', 'accessory', 'legendary', '{"slot":"accessory","str":6,"atk":5,"def":2,"image":"/assets/items/tier/selo_rei_dourado.webp"}'),
  ('lagrima_lua_prateada', 'Lágrima da Lua Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":8,"atk":4,"image":"/assets/items/tier/lagrima_lua_prateada.webp"}'),
  ('runa_coracao_ferro', 'Runa do Coração de Ferro', 'accessory', 'legendary', '{"slot":"accessory","con":9,"def":4,"str":2,"image":"/assets/items/tier/runa_coracao_ferro.webp"}'),
  ('presa_leviata', 'Presa do Leviatã', 'accessory', 'legendary', '{"slot":"accessory","str":7,"atk":5,"con":2,"image":"/assets/items/tier/presa_leviata.webp"}'),
  ('olho_firmamento', 'Olho do Firmamento', 'accessory', 'legendary', '{"slot":"accessory","intel":11,"def":2,"con":2,"image":"/assets/items/tier/olho_firmamento.webp"}'),
  ('insignia_do_campeao', 'Insígnia do Campeão', 'accessory', 'legendary', '{"slot":"accessory","str":8,"atk":6,"image":"/assets/items/tier/insignia_do_campeao.webp"}'),
  ('medalhao_do_tita', 'Medalhão do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":10,"atk":7,"image":"/assets/items/tier/medalhao_do_tita.webp"}'),
  ('amuleto_de_pedra', 'Amuleto de Pedra', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/tier/amuleto_de_pedra.webp"}'),
  ('pingente_do_guardiao', 'Pingente do Guardião', 'accessory', 'rare', '{"slot":"accessory","con":6,"def":2,"image":"/assets/items/tier/pingente_do_guardiao.webp"}'),
  ('amuleto_da_montanha', 'Amuleto da Montanha', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":4,"image":"/assets/items/tier/amuleto_da_montanha.webp"}'),
  ('coracao_do_colosso', 'Coração do Colosso', 'accessory', 'legendary', '{"slot":"accessory","con":13,"def":6,"image":"/assets/items/tier/coracao_do_colosso.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0036_elements.sql
-- 0036: Elementos — cada herói escolhe um (Fogo, Água, Terra, Ar, Luz, Sombra).
-- A vantagem no combate é calculada no servidor (src/lib/game/elements.ts). Aqui só guardamos a escolha.
-- 1ª escolha grátis; trocar custa gemas (preço vem do servidor). Gemas e troca na mesma transação.
alter table public.characters add column if not exists element text
  check (element is null or element in ('fogo', 'agua', 'terra', 'ar', 'luz', 'sombra'));

create or replace function public.set_element(p_user uuid, p_element text, p_price int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_cur text; v_paid int := 0;
begin
  if p_element not in ('fogo', 'agua', 'terra', 'ar', 'luz', 'sombra') then raise exception 'invalid_action'; end if;
  select element into v_cur from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  if v_cur = p_element then raise exception 'invalid_action'; end if;
  if v_cur is not null then
    perform public.charge(p_user, 'gems', p_price, 'element_change');
    v_paid := p_price;
  end if;
  update public.characters set element = p_element, updated_at = now() where user_id = p_user;
  return jsonb_build_object('element', p_element, 'paid', v_paid);
end;
$$;
revoke execute on function public.set_element(uuid, text, int) from public, anon, authenticated;
grant execute on function public.set_element(uuid, text, int) to service_role;

-- >>> 0037_talents.sql
-- 0037: Árvore de talentos. Os pontos de cada talento ficam em characters.talents (jsonb: id → pontos).
-- A validação (pontos livres, andares, talentos que se excluem) é feita no servidor (src/lib/game/talents.ts).
-- Aqui: gravação com trava otimista (só grava se ninguém mudou antes) e cobrança da redistribuição.
alter table public.characters add column if not exists talents jsonb not null default '{}'::jsonb;

create or replace function public.talent_save(p_user uuid, p_old jsonb, p_new jsonb, p_cost int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if jsonb_typeof(p_new) <> 'object' or length(p_new::text) > 2000 then raise exception 'invalid_action'; end if;
  perform 1 from public.characters where user_id = p_user and talents = p_old for update;
  if not found then raise exception 'stale_talents'; end if;
  if p_cost > 0 then perform public.charge(p_user, 'gold', p_cost, 'talent_reset'); end if;
  update public.characters set talents = p_new, updated_at = now() where user_id = p_user;
  return p_new;
end;
$$;
revoke execute on function public.talent_save(uuid, jsonb, jsonb, int) from public, anon, authenticated;
grant execute on function public.talent_save(uuid, jsonb, jsonb, int) to service_role;

-- >>> 0038_rare_blessing.sql
-- 0038: Encontros raros (Errantes) e Bênção dos Ancestrais. Regras em src/lib/game/encounters.ts.
-- Tudo em user_counters:
--   'rare_pending' (dia)        = índice do Errante esperando + 1 (some na virada do dia)
--   'rare_fight'   (dia)        = lutas contra Errantes hoje
--   'bless_roll'   (dia)        = já sorteou a Bênção hoje
--   'bless_points' (2000-01-01) = dias seguidos sem ganhar a Bênção (aumenta a chance)
--   'blessing_until' (2000-01-01) = fim da Bênção em minutos desde 1970

-- Um Errante aparece (depois de uma vitória na Caçada). Não substitui um que já esteja esperando.
create or replace function public.rare_spawn(p_user uuid, p_idx int, p_limit int) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_today date := (now() at time zone 'utc')::date; v_used int;
begin
  if p_idx < 0 or p_idx > 200 then raise exception 'invalid_action'; end if;
  select value into v_used from public.user_counters where user_id = p_user and key = 'rare_fight' and day = v_today;
  if coalesce(v_used, 0) >= p_limit then return false; end if;
  insert into public.user_counters (user_id, key, day, value) values (p_user, 'rare_pending', v_today, p_idx + 1)
    on conflict (user_id, key, day) do nothing;
  return found;
end;
$$;

-- Começar a luta contra o Errante: consome o encontro e conta no limite do dia (tudo ou nada).
create or replace function public.rare_start(p_user uuid, p_limit int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_today date := (now() at time zone 'utc')::date; v_idx int;
begin
  delete from public.user_counters where user_id = p_user and key = 'rare_pending' and day = v_today returning value - 1 into v_idx;
  if v_idx is null then raise exception 'no_encounter'; end if;
  if public.bump_counter(p_user, 'rare_fight') >= p_limit then raise exception 'daily_limit'; end if;
  return v_idx;
end;
$$;

-- Sorteio da Bênção (1 vez por dia, depois de resgatar a recompensa diária).
-- p_roll = número aleatório 0..999999 gerado no servidor (RNG criptográfico); a chance vem dos pontos.
create or replace function public.bless_roll(p_user uuid, p_roll int, p_base_ppm int, p_per_point_ppm int, p_max_ppm int, p_minutes int)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := (now() at time zone 'utc')::date;
  v_pts int; v_chance int; v_won boolean; v_until int;
begin
  if not exists (select 1 from public.user_counters where user_id = p_user and key = 'login' and day = v_today) then
    raise exception 'goal_incomplete';
  end if;
  insert into public.user_counters (user_id, key, day, value) values (p_user, 'bless_roll', v_today, 1)
    on conflict (user_id, key, day) do nothing;
  if not found then raise exception 'already_claimed'; end if;

  select value into v_pts from public.user_counters where user_id = p_user and key = 'bless_points' and day = date '2000-01-01';
  v_pts := coalesce(v_pts, 0);
  v_chance := least(p_max_ppm, p_base_ppm + p_per_point_ppm * v_pts);
  v_won := p_roll < v_chance;

  if v_won then
    v_until := floor(extract(epoch from now()) / 60)::int + p_minutes;
    insert into public.user_counters (user_id, key, day, value) values (p_user, 'blessing_until', date '2000-01-01', v_until)
      on conflict (user_id, key, day) do update set value = excluded.value;
    insert into public.user_counters (user_id, key, day, value) values (p_user, 'bless_points', date '2000-01-01', 0)
      on conflict (user_id, key, day) do update set value = 0;
  else
    insert into public.user_counters (user_id, key, day, value) values (p_user, 'bless_points', date '2000-01-01', v_pts + 1)
      on conflict (user_id, key, day) do update set value = v_pts + 1;
  end if;
  return jsonb_build_object('won', v_won, 'chance_ppm', v_chance, 'until', v_until, 'points', case when v_won then 0 else v_pts + 1 end);
end;
$$;

revoke execute on function public.rare_spawn(uuid, int, int) from public, anon, authenticated;
revoke execute on function public.rare_start(uuid, int) from public, anon, authenticated;
revoke execute on function public.bless_roll(uuid, int, int, int, int, int) from public, anon, authenticated;
grant execute on function public.rare_spawn(uuid, int, int) to service_role;
grant execute on function public.rare_start(uuid, int) to service_role;
grant execute on function public.bless_roll(uuid, int, int, int, int, int) to service_role;

-- >>> 0039_sets_balance.sql
-- 0039: conjuntos balanceados (todas as peças de cada conjunto no mesmo nível).
-- 4 itens novos (Capuz do Patrulheiro, Pingente do Arcanista, Cota Escarlate, Estandarte Escarlate) e
-- ajuste de nível/atributos de algumas peças. Os conjuntos em si não usam o banco (sets.ts).
-- Regera a tabela items inteira (upsert): seguro rodar mais de uma vez.
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra-v2.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra-v2.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho-v2.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade-v2.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao-v2.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso-v2.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":5,"con":2,"str":2,"image":"/assets/items/botas_cavaleiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"dex":2,"image":"/assets/items/botas_guardiao-v2.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":4,"intel":9,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade-v2.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar-v2.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}'),
  ('espada_do_recruta', 'Espada do Recruta', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/espada_do_recruta.webp"}'),
  ('gladio_de_ferro', 'Gládio de Ferro', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/gladio_de_ferro.webp"}'),
  ('espada_da_guarda', 'Espada da Guarda', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/espada_da_guarda.webp"}'),
  ('sabre_do_veterano', 'Sabre do Veterano', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/sabre_do_veterano.webp"}'),
  ('lamina_do_juramento', 'Lâmina do Juramento', 'weapon', 'epic', '{"slot":"weapon","atk":16,"str":4,"dex":1,"image":"/assets/items/tier/lamina_do_juramento.webp"}'),
  ('espada_runica', 'Espada Rúnica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":4,"dex":2,"image":"/assets/items/tier/espada_runica.webp"}'),
  ('espada_do_alvorecer', 'Espada do Alvorecer', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"dex":2,"image":"/assets/items/tier/espada_do_alvorecer.webp"}'),
  ('montante_real', 'Montante Real', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":6,"dex":2,"image":"/assets/items/tier/montante_real.webp"}'),
  ('lamina_do_firmamento', 'Lâmina do Firmamento', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":6,"dex":2,"image":"/assets/items/tier/lamina_do_firmamento.webp"}'),
  ('espada_do_rei_eterno', 'Espada do Rei Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"str":6,"dex":3,"image":"/assets/items/tier/espada_do_rei_eterno.webp"}'),
  ('arco_do_cacador', 'Arco do Caçador', 'weapon', 'common', '{"slot":"weapon","atk":5,"dex":2,"image":"/assets/items/tier/arco_do_cacador.webp"}'),
  ('arco_de_teixo', 'Arco de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/items/tier/arco_de_teixo.webp"}'),
  ('arco_do_batedor', 'Arco do Batedor', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":2,"image":"/assets/items/tier/arco_do_batedor.webp"}'),
  ('arco_do_vento_norte', 'Arco do Vento Norte', 'weapon', 'epic', '{"slot":"weapon","atk":16,"dex":4,"image":"/assets/items/tier/arco_do_vento_norte.webp"}'),
  ('arco_de_prata_elfica', 'Arco de Prata Élfica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":4,"image":"/assets/items/tier/arco_de_prata_elfica.webp"}'),
  ('arco_estrelado', 'Arco Estrelado', 'weapon', 'epic', '{"slot":"weapon","atk":20,"dex":5,"image":"/assets/items/tier/arco_estrelado.webp"}'),
  ('arco_do_crepusculo', 'Arco do Crepúsculo', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":6,"image":"/assets/items/tier/arco_do_crepusculo.webp"}'),
  ('arco_da_aurora_boreal', 'Arco da Aurora Boreal', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"dex":6,"image":"/assets/items/tier/arco_da_aurora_boreal.webp"}'),
  ('arco_do_ultimo_luar', 'Arco do Último Luar', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"dex":6,"image":"/assets/items/tier/arco_do_ultimo_luar.webp"}'),
  ('martelo_de_pedra', 'Martelo de Pedra', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/martelo_de_pedra.webp"}'),
  ('martelo_do_ferreiro', 'Martelo do Ferreiro', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/martelo_do_ferreiro.webp"}'),
  ('malho_de_bronze', 'Malho de Bronze', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/malho_de_bronze.webp"}'),
  ('martelo_da_montanha', 'Martelo da Montanha', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"con":1,"image":"/assets/items/tier/martelo_da_montanha.webp"}'),
  ('martelo_runico_de_guerra', 'Martelo Rúnico de Guerra', 'weapon', 'epic', '{"slot":"weapon","atk":19,"str":4,"con":2,"image":"/assets/items/tier/martelo_runico_de_guerra.webp"}'),
  ('malho_do_trovao_profundo', 'Malho do Trovão Profundo', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"con":2,"image":"/assets/items/tier/malho_do_trovao_profundo.webp"}'),
  ('martelo_do_rei_anao', 'Martelo do Rei Anão', 'weapon', 'legendary', '{"slot":"weapon","atk":27,"str":6,"con":2,"image":"/assets/items/tier/martelo_do_rei_anao.webp"}'),
  ('martelo_ancestral', 'Martelo Ancestral', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"con":2,"image":"/assets/items/tier/martelo_ancestral.webp"}'),
  ('martelo_do_coracao_da_terra', 'Martelo do Coração da Terra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"con":3,"image":"/assets/items/tier/martelo_do_coracao_da_terra.webp"}'),
  ('machado_do_lenhador', 'Machado do Lenhador', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/machado_do_lenhador.webp"}'),
  ('machado_tribal', 'Machado Tribal', 'weapon', 'rare', '{"slot":"weapon","atk":7,"str":2,"image":"/assets/items/tier/machado_tribal.webp"}'),
  ('machado_de_duas_laminas', 'Machado de Duas Lâminas', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/machado_de_duas_laminas.webp"}'),
  ('machado_do_berserker', 'Machado do Berserker', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/machado_do_berserker.webp"}'),
  ('machado_sanguinario', 'Machado Sanguinário', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/machado_sanguinario.webp"}'),
  ('machado_do_chefe_guerreiro', 'Machado do Chefe Guerreiro', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"image":"/assets/items/tier/machado_do_chefe_guerreiro.webp"}'),
  ('machado_da_furia', 'Machado da Fúria', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/tier/machado_da_furia.webp"}'),
  ('machado_rachador_de_cranios', 'Machado Rachador de Crânios', 'weapon', 'epic', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_rachador_de_cranios.webp"}'),
  ('machado_do_tita', 'Machado do Titã', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"image":"/assets/items/tier/machado_do_tita.webp"}'),
  ('machado_do_fim_dos_tempos', 'Machado do Fim dos Tempos', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"image":"/assets/items/tier/machado_do_fim_dos_tempos.webp"}'),
  ('cajado_do_aprendiz', 'Cajado do Aprendiz', 'weapon', 'common', '{"slot":"weapon","atk":2,"intel":3,"image":"/assets/items/tier/cajado_do_aprendiz.webp"}'),
  ('cajado_de_cristal_azul', 'Cajado de Cristal Azul', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":5,"image":"/assets/items/tier/cajado_de_cristal_azul.webp"}'),
  ('cajado_do_iniciado', 'Cajado do Iniciado', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":6,"image":"/assets/items/tier/cajado_do_iniciado.webp"}'),
  ('cajado_das_mares', 'Cajado das Marés', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_das_mares.webp"}'),
  ('cajado_do_arcanista', 'Cajado do Arcanista', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_do_arcanista.webp"}'),
  ('cajado_da_lua_crescente', 'Cajado da Lua Crescente', 'weapon', 'epic', '{"slot":"weapon","atk":8,"intel":10,"image":"/assets/items/tier/cajado_da_lua_crescente.webp"}'),
  ('cajado_do_arquimago', 'Cajado do Arquimago', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":13,"image":"/assets/items/tier/cajado_do_arquimago.webp"}'),
  ('cajado_das_constelacoes', 'Cajado das Constelações', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_das_constelacoes.webp"}'),
  ('cajado_do_veu_etereo', 'Cajado do Véu Etéreo', 'weapon', 'legendary', '{"slot":"weapon","atk":12,"intel":16,"image":"/assets/items/tier/cajado_do_veu_etereo.webp"}'),
  ('cajado_do_primeiro_arcano', 'Cajado do Primeiro Arcano', 'weapon', 'legendary', '{"slot":"weapon","atk":14,"intel":19,"image":"/assets/items/tier/cajado_do_primeiro_arcano.webp"}'),
  ('capuz_de_la', 'Capuz de Lã', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_de_la.webp"}'),
  ('capuz_do_arqueiro', 'Capuz do Arqueiro', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_do_arqueiro.webp"}'),
  ('diadema_etereo', 'Diadema Etéreo', 'armor', 'epic', '{"slot":"helmet","def":5,"dex":2,"intel":2,"image":"/assets/items/tier/diadema_etereo.webp"}'),
  ('capuz_das_sombras_celestes', 'Capuz das Sombras Celestes', 'armor', 'legendary', '{"slot":"helmet","def":7,"dex":3,"intel":3,"image":"/assets/items/tier/capuz_das_sombras_celestes.webp"}'),
  ('diadema_da_noite_eterna', 'Diadema da Noite Eterna', 'armor', 'legendary', '{"slot":"helmet","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/diadema_da_noite_eterna.webp"}'),
  ('elmo_de_bronze', 'Elmo de Bronze', 'armor', 'common', '{"slot":"helmet","def":2,"con":1,"image":"/assets/items/tier/elmo_de_bronze.webp"}'),
  ('elmo_do_soldado', 'Elmo do Soldado', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/tier/elmo_do_soldado.webp"}'),
  ('elmo_de_placas', 'Elmo de Placas', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/tier/elmo_de_placas.webp"}'),
  ('elmo_do_guardiao', 'Elmo do Guardião', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/tier/elmo_do_guardiao.webp"}'),
  ('elmo_runico', 'Elmo Rúnico', 'armor', 'epic', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/tier/elmo_runico.webp"}'),
  ('elmo_do_colosso', 'Elmo do Colosso', 'armor', 'legendary', '{"slot":"helmet","def":11,"con":3,"image":"/assets/items/tier/elmo_do_colosso.webp"}'),
  ('elmo_do_rei_da_montanha', 'Elmo do Rei da Montanha', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":3,"image":"/assets/items/tier/elmo_do_rei_da_montanha.webp"}'),
  ('tunica_do_aprendiz', 'Túnica do Aprendiz', 'armor', 'common', '{"slot":"armor","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/tunica_do_aprendiz.webp"}'),
  ('veste_do_batedor', 'Veste do Batedor', 'armor', 'rare', '{"slot":"armor","def":4,"dex":2,"intel":2,"image":"/assets/items/tier/veste_do_batedor.webp"}'),
  ('manto_do_arcanista', 'Manto do Arcanista', 'armor', 'epic', '{"slot":"armor","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/manto_do_arcanista.webp"}'),
  ('manto_das_estrelas', 'Manto das Estrelas', 'armor', 'epic', '{"slot":"armor","def":10,"dex":4,"intel":4,"image":"/assets/items/tier/manto_das_estrelas.webp"}'),
  ('veste_do_crepusculo', 'Veste do Crepúsculo', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":5,"intel":5,"image":"/assets/items/tier/veste_do_crepusculo.webp"}'),
  ('manto_do_veu_etereo', 'Manto do Véu Etéreo', 'armor', 'legendary', '{"slot":"armor","def":14,"dex":5,"intel":5,"image":"/assets/items/tier/manto_do_veu_etereo.webp"}'),
  ('cota_de_bronze', 'Cota de Bronze', 'armor', 'common', '{"slot":"armor","def":4,"con":1,"image":"/assets/items/tier/cota_de_bronze.webp"}'),
  ('armadura_de_placas', 'Armadura de Placas', 'armor', 'rare', '{"slot":"armor","def":7,"con":2,"image":"/assets/items/tier/armadura_de_placas.webp"}'),
  ('couraca_do_guardiao', 'Couraça do Guardião', 'armor', 'rare', '{"slot":"armor","def":10,"con":3,"image":"/assets/items/tier/couraca_do_guardiao.webp"}'),
  ('armadura_runica', 'Armadura Rúnica', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/tier/armadura_runica.webp"}'),
  ('armadura_do_colosso', 'Armadura do Colosso', 'armor', 'legendary', '{"slot":"armor","def":20,"con":5,"image":"/assets/items/tier/armadura_do_colosso.webp"}'),
  ('armadura_do_rei_da_montanha', 'Armadura do Rei da Montanha', 'armor', 'legendary', '{"slot":"armor","def":22,"con":6,"image":"/assets/items/tier/armadura_do_rei_da_montanha.webp"}'),
  ('sapatilhas_do_batedor', 'Sapatilhas do Batedor', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"image":"/assets/items/tier/sapatilhas_do_batedor.webp"}'),
  ('botas_do_andarilho', 'Botas do Andarilho', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/tier/botas_do_andarilho.webp"}'),
  ('botas_da_brisa', 'Botas da Brisa', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/tier/botas_da_brisa.webp"}'),
  ('botas_etereas', 'Botas Etéreas', 'armor', 'legendary', '{"slot":"boots","def":6,"dex":2,"image":"/assets/items/tier/botas_etereas.webp"}'),
  ('botas_do_passo_estelar', 'Botas do Passo Estelar', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":3,"image":"/assets/items/tier/botas_do_passo_estelar.webp"}'),
  ('botas_de_bronze', 'Botas de Bronze', 'armor', 'common', '{"slot":"boots","def":2,"con":1,"image":"/assets/items/tier/botas_de_bronze.webp"}'),
  ('grevas_do_soldado', 'Grevas do Soldado', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/tier/grevas_do_soldado.webp"}'),
  ('grevas_de_placas', 'Grevas de Placas', 'armor', 'epic', '{"slot":"boots","def":6,"con":2,"image":"/assets/items/tier/grevas_de_placas.webp"}'),
  ('grevas_do_guardiao', 'Grevas do Guardião', 'armor', 'epic', '{"slot":"boots","def":8,"con":2,"image":"/assets/items/tier/grevas_do_guardiao.webp"}'),
  ('grevas_do_colosso', 'Grevas do Colosso', 'armor', 'legendary', '{"slot":"boots","def":10,"con":2,"image":"/assets/items/tier/grevas_do_colosso.webp"}'),
  ('grevas_do_rei_da_montanha', 'Grevas do Rei da Montanha', 'armor', 'legendary', '{"slot":"boots","def":11,"con":3,"image":"/assets/items/tier/grevas_do_rei_da_montanha.webp"}'),
  ('anel_do_aprendiz', 'Anel do Aprendiz', 'accessory', 'rare', '{"slot":"accessory","intel":4,"def":1,"image":"/assets/items/tier/anel_do_aprendiz.webp"}'),
  ('pingente_arcano', 'Pingente Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/tier/pingente_arcano.webp"}'),
  ('orbe_das_mares', 'Orbe das Marés', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/tier/orbe_das_mares.webp"}'),
  ('coracao_do_primeiro_arcano', 'Coração do Primeiro Arcano', 'accessory', 'legendary', '{"slot":"accessory","intel":15,"def":3,"image":"/assets/items/tier/coracao_do_primeiro_arcano.webp"}'),
  ('anel_da_agilidade', 'Anel da Agilidade', 'accessory', 'rare', '{"slot":"accessory","dex":3,"atk":1,"image":"/assets/items/tier/anel_da_agilidade.webp"}'),
  ('bracelete_do_cacador', 'Bracelete do Caçador', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/tier/bracelete_do_cacador.webp"}'),
  ('anel_do_vento_veloz', 'Anel do Vento Veloz', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":3,"image":"/assets/items/tier/anel_do_vento_veloz.webp"}'),
  ('pena_da_fenix_prateada', 'Pena da Fênix Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":11,"atk":4,"image":"/assets/items/tier/pena_da_fenix_prateada.webp"}'),
  ('bracelete_de_couro', 'Bracelete de Couro', 'accessory', 'rare', '{"slot":"accessory","str":2,"atk":2,"image":"/assets/items/tier/bracelete_de_couro.webp"}'),
  ('anel_do_guerreiro', 'Anel do Guerreiro', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/tier/anel_do_guerreiro.webp"}'),
  ('brasao_de_valerion', 'Brasão de Valerion', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"dex":1,"image":"/assets/items/tier/brasao_de_valerion.webp"}'),
  ('colar_de_presas', 'Colar de Presas', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"con":1,"image":"/assets/items/tier/colar_de_presas.webp"}'),
  ('selo_do_paladino', 'Selo do Paladino', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"def":2,"image":"/assets/items/tier/selo_do_paladino.webp"}'),
  ('totem_de_guerra', 'Totem de Guerra', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"con":3,"image":"/assets/items/tier/totem_de_guerra.webp"}'),
  ('presa_do_tita', 'Presa do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":9,"atk":7,"con":3,"image":"/assets/items/tier/presa_do_tita.webp"}'),
  ('lamina_eclipse_solar', 'Lâmina do Eclipse Solar', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"dex":3,"image":"/assets/items/tier/lamina_eclipse_solar.webp"}'),
  ('arco_cometa_errante', 'Arco do Cometa Errante', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/tier/arco_cometa_errante.webp"}'),
  ('martelo_nucleo_ardente', 'Martelo do Núcleo Ardente', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"con":3,"image":"/assets/items/tier/martelo_nucleo_ardente.webp"}'),
  ('machado_devorador_mundos', 'Machado do Devorador de Mundos', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_devorador_mundos.webp"}'),
  ('cajado_abismo_estelar', 'Cajado do Abismo Estelar', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_abismo_estelar.webp"}'),
  ('selo_rei_dourado', 'Selo do Rei Dourado', 'accessory', 'legendary', '{"slot":"accessory","str":6,"atk":5,"def":2,"image":"/assets/items/tier/selo_rei_dourado.webp"}'),
  ('lagrima_lua_prateada', 'Lágrima da Lua Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":8,"atk":4,"image":"/assets/items/tier/lagrima_lua_prateada.webp"}'),
  ('runa_coracao_ferro', 'Runa do Coração de Ferro', 'accessory', 'legendary', '{"slot":"accessory","con":9,"def":4,"str":2,"image":"/assets/items/tier/runa_coracao_ferro.webp"}'),
  ('presa_leviata', 'Presa do Leviatã', 'accessory', 'legendary', '{"slot":"accessory","str":7,"atk":5,"con":2,"image":"/assets/items/tier/presa_leviata.webp"}'),
  ('olho_firmamento', 'Olho do Firmamento', 'accessory', 'legendary', '{"slot":"accessory","intel":11,"def":2,"con":2,"image":"/assets/items/tier/olho_firmamento.webp"}'),
  ('capuz_do_patrulheiro', 'Capuz do Patrulheiro', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"image":"/assets/items/tier/capuz_do_patrulheiro.webp"}'),
  ('pingente_do_arcanista', 'Pingente do Arcanista', 'accessory', 'rare', '{"slot":"accessory","intel":7,"def":1,"image":"/assets/items/tier/pingente_do_arcanista.webp"}'),
  ('cota_escarlate', 'Cota Escarlate', 'armor', 'epic', '{"slot":"armor","def":11,"con":3,"str":1,"image":"/assets/items/tier/cota_escarlate.webp"}'),
  ('estandarte_escarlate', 'Estandarte Escarlate', 'accessory', 'epic', '{"slot":"accessory","atk":4,"str":4,"con":2,"image":"/assets/items/tier/estandarte_escarlate.webp"}'),
  ('insignia_do_campeao', 'Insígnia do Campeão', 'accessory', 'legendary', '{"slot":"accessory","str":8,"atk":6,"image":"/assets/items/tier/insignia_do_campeao.webp"}'),
  ('medalhao_do_tita', 'Medalhão do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":10,"atk":7,"image":"/assets/items/tier/medalhao_do_tita.webp"}'),
  ('amuleto_de_pedra', 'Amuleto de Pedra', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/tier/amuleto_de_pedra.webp"}'),
  ('pingente_do_guardiao', 'Pingente do Guardião', 'accessory', 'rare', '{"slot":"accessory","con":6,"def":2,"image":"/assets/items/tier/pingente_do_guardiao.webp"}'),
  ('amuleto_da_montanha', 'Amuleto da Montanha', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":4,"image":"/assets/items/tier/amuleto_da_montanha.webp"}'),
  ('coracao_do_colosso', 'Coração do Colosso', 'accessory', 'legendary', '{"slot":"accessory","con":13,"def":6,"image":"/assets/items/tier/coracao_do_colosso.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0040_inventory_consumables.sql
-- 0040: Elixires e baús ficam no inventário e o jogador usa quando quiser.
-- • use_elixir: gasta 1 elixir e soma os minutos de bônus de XP (se já houver bônus, emenda no fim).
-- • open_chest: gasta 1 baú e entrega o conteúdo sorteado no servidor (ouro, gemas, item) — tudo ou nada.
-- Os itens novos (elixires e baús) estão no fim deste arquivo (tabela items regerada, upsert).

create or replace function public.use_elixir(p_user uuid, p_item text, p_minutes int) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare v_until timestamptz;
begin
  if p_minutes <= 0 or p_minutes > 24 * 60 then raise exception 'invalid_action'; end if;
  if not public.consume_item(p_user, p_item) then raise exception 'no_item'; end if;
  update public.characters
     set xp_boost_until = greatest(coalesce(xp_boost_until, now()), now()) + make_interval(mins => p_minutes)
   where user_id = p_user
   returning xp_boost_until into v_until;
  return v_until;
end;
$$;

create or replace function public.open_chest(p_user uuid, p_item text, p_gold int, p_gems int, p_reward text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_ref text := 'chest:' || p_item || ':' || gen_random_uuid();
begin
  if p_gold < 0 or p_gems < 0 or p_gold > 100000 or p_gems > 1000 then raise exception 'invalid_action'; end if;
  if not public.consume_item(p_user, p_item) then raise exception 'no_item'; end if;
  if p_gold > 0 then perform public.wallet_apply(p_user, 'gold', p_gold, 'chest:' || p_item, v_ref || ':gold'); end if;
  if p_gems > 0 then perform public.wallet_apply(p_user, 'gems', p_gems, 'chest:' || p_item, v_ref || ':gems'); end if;
  if p_reward is not null then perform public.give_item(p_user, p_reward, 1); end if;
end;
$$;

revoke execute on function public.use_elixir(uuid, text, int) from public, anon, authenticated;
revoke execute on function public.open_chest(uuid, text, int, int, text) from public, anon, authenticated;
grant execute on function public.use_elixir(uuid, text, int) to service_role;
grant execute on function public.open_chest(uuid, text, int, int, text) to service_role;

-- Itens novos: elixires e baús de masmorra (tabela items regerada, upsert: seguro rodar mais de uma vez).
insert into public.items (id, name, kind, rarity, data) values
  ('elixir_xp_1h', 'Elixir da Sabedoria (1h)', 'consumable', 'rare', '{"image":"/assets/items/tier/elixir_sabedoria.webp"}'),
  ('elixir_xp_2h', 'Elixir da Sabedoria (2h)', 'consumable', 'epic', '{"image":"/assets/items/tier/elixir_sabedoria.webp"}'),
  ('elixir_xp_3h', 'Elixir da Sabedoria (3h)', 'consumable', 'epic', '{"image":"/assets/items/tier/elixir_sabedoria.webp"}'),
  ('bau_cripta', 'Baú da Cripta', 'consumable', 'rare', '{"image":"/assets/items/tier/bau_masmorra.webp"}'),
  ('bau_minas', 'Baú das Minas', 'consumable', 'rare', '{"image":"/assets/items/tier/bau_masmorra.webp"}'),
  ('bau_fortaleza', 'Baú da Fortaleza', 'consumable', 'epic', '{"image":"/assets/items/tier/bau_masmorra.webp"}'),
  ('bau_santuario', 'Baú do Santuário', 'consumable', 'epic', '{"image":"/assets/items/tier/bau_masmorra.webp"}'),
  ('bau_abismo', 'Baú do Abismo', 'consumable', 'legendary', '{"image":"/assets/items/tier/bau_masmorra.webp"}'),
  ('pocao_vida', 'Poção de Vida', 'consumable', 'common', '{"heal":60,"image":"/assets/shop/potion_hp.webp"}'),
  ('espada_curta', 'Espada Curta Funcional', 'weapon', 'common', '{"slot":"weapon","atk":4,"image":"/assets/espada_curta_funcional.webp"}'),
  ('machado_bronze', 'Machado de Bronze', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":1,"image":"/assets/items/machado_bronze-v2.webp"}'),
  ('arco_elfico', 'Arco Élfico Elegante', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/arco_elfico_elegante.webp"}'),
  ('cajado_luminoso', 'Cajado Mágico Luminoso', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":4,"image":"/assets/cajado_magico_luminoso.webp"}'),
  ('lamina_valerion', 'Lâmina de Valerion', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":1,"image":"/assets/items/lamina_valerion-v2.webp"}'),
  ('martelo_guerra', 'Martelo de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":8,"str":1,"image":"/assets/items/martelo_guerra-v2.webp"}'),
  ('machado_guerra', 'Machado de Guerra', 'weapon', 'rare', '{"slot":"weapon","atk":10,"str":2,"image":"/assets/items/machado_guerra-v2.webp"}'),
  ('cajado_carvalho', 'Cajado de Carvalho Rúnico', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/cajado_carvalho-v2.webp"}'),
  ('arco_longo', 'Arco Longo de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/arco_longo-v2.webp"}'),
  ('martelo_forja', 'Martelo da Forja Ancestral', 'weapon', 'epic', '{"slot":"weapon","atk":11,"str":2,"image":"/assets/icone_forja_ancestral.webp"}'),
  ('arco_lunar', 'Arco Lunar', 'weapon', 'epic', '{"slot":"weapon","atk":13,"dex":4,"image":"/assets/items/arco_lunar-v2.webp"}'),
  ('espada_capitao', 'Espada do Capitão', 'weapon', 'epic', '{"slot":"weapon","atk":15,"str":2,"dex":1,"image":"/assets/items/espada_capitao-v2.webp"}'),
  ('cajado_eter', 'Cajado do Éter', 'weapon', 'epic', '{"slot":"weapon","atk":6,"intel":10,"image":"/assets/items/cajado_eter-v2.webp"}'),
  ('machado_escarlate', 'Machado Escarlate', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":3,"image":"/assets/items/machado_escarlate-v2.webp"}'),
  ('lamina_aurora', 'Lâmina da Aurora', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":3,"dex":3,"image":"/assets/items/lamina_aurora-v2.webp"}'),
  ('tridente_meria', 'Tridente de Meria', 'weapon', 'legendary', '{"slot":"weapon","atk":20,"intel":8,"image":"/assets/items/tridente_meria-v2.webp"}'),
  ('arco_tempestade', 'Arco da Tempestade', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/arco_tempestade-v2.webp"}'),
  ('martelo_trovao', 'Martelo do Trovão Rúnico', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"con":2,"image":"/assets/items/martelo_trovao-v2.webp"}'),
  ('machado_colosso', 'Machado do Colosso', 'weapon', 'legendary', '{"slot":"weapon","atk":25,"str":4,"image":"/assets/items/machado_colosso-v2.webp"}'),
  ('cajado_astral', 'Cajado Astral', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/cajado_astral-v2.webp"}'),
  ('capuz_viajante', 'Capuz do Viajante', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"image":"/assets/items/capuz_viajante-v2.webp"}'),
  ('elmo_ferro', 'Elmo de Ferro', 'armor', 'rare', '{"slot":"helmet","def":3,"con":1,"image":"/assets/items/elmo_ferro-v2.webp"}'),
  ('tiara_lunar', 'Tiara Lunar', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/tiara_lunar-v2.webp"}'),
  ('capuz_sentinela', 'Capuz da Sentinela', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"intel":1,"image":"/assets/items/capuz_sentinela-v2.webp"}'),
  ('coroa_vorlag', 'Coroa de Vorlag', 'armor', 'legendary', '{"slot":"helmet","def":5,"atk":3,"intel":3,"image":"/assets/items/coroa_vorlag-v2.webp"}'),
  ('elmo_estelar', 'Elmo de Aço Estelar', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/elmo_estelar-v2.webp"}'),
  ('gibao_couro', 'Gibão de Couro', 'armor', 'common', '{"slot":"armor","def":3,"image":"/assets/items/gibao_couro-v2.webp"}'),
  ('cota_malha', 'Cota de Malha', 'armor', 'rare', '{"slot":"armor","def":6,"con":1,"image":"/assets/items/cota_malha-v2.webp"}'),
  ('peitoral_anao', 'Peitoral de Placas Anão', 'armor', 'epic', '{"slot":"armor","def":8,"con":2,"image":"/assets/peitoral_de_placas_anao.webp"}'),
  ('manto_arcano', 'Manto Arcano', 'armor', 'epic', '{"slot":"armor","def":6,"intel":5,"image":"/assets/items/manto_arcano-v2.webp"}'),
  ('couraca_escamas', 'Couraça de Escamas', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/couraca_escamas-v2.webp"}'),
  ('armadura_celeste', 'Armadura Celeste', 'armor', 'legendary', '{"slot":"armor","def":16,"con":4,"image":"/assets/items/armadura_celeste-v2.webp"}'),
  ('veste_lunar', 'Veste Lunar das Sombras', 'armor', 'legendary', '{"slot":"armor","def":11,"dex":5,"intel":4,"image":"/assets/items/veste_lunar-v2.webp"}'),
  ('botas_couro', 'Botas de Couro', 'armor', 'common', '{"slot":"boots","dex":1,"def":1,"image":"/assets/items/botas_couro-v2.webp"}'),
  ('botas_patrulheiro', 'Botas do Patrulheiro', 'armor', 'rare', '{"slot":"boots","dex":3,"def":1,"image":"/assets/items/botas_patrulheiro-v2.webp"}'),
  ('botas_cavaleiro', 'Botas de Cavaleiro', 'armor', 'rare', '{"slot":"boots","def":5,"con":2,"str":2,"image":"/assets/items/botas_cavaleiro-v2.webp"}'),
  ('grevas_runicas', 'Grevas Rúnicas', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/grevas_runicas-v2.webp"}'),
  ('botas_vento', 'Botas do Vento Celeste', 'armor', 'legendary', '{"slot":"boots","dex":7,"def":3,"image":"/assets/items/botas_vento-v2.webp"}'),
  ('botas_guardiao', 'Botas do Guardião', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"dex":2,"image":"/assets/items/botas_guardiao-v2.webp"}'),
  ('grevas_eter', 'Grevas de Éter', 'armor', 'epic', '{"slot":"boots","def":7,"con":3,"image":"/assets/items/grevas_eter-v2.webp"}'),
  ('anel_vigor', 'Anel do Vigor', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":1,"image":"/assets/items/anel_vigor-v2.webp"}'),
  ('estandarte_inspirador', 'Estandarte Inspirador', 'accessory', 'rare', '{"slot":"accessory","atk":2,"con":2,"image":"/assets/estandarte_inspirador.webp"}'),
  ('foco_arcano', 'Foco de Canalização Arcana', 'accessory', 'epic', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/canalizacao_de_magia.webp"}'),
  ('amuleto_serpente', 'Amuleto da Serpente Sinistra', 'accessory', 'legendary', '{"slot":"accessory","atk":4,"def":4,"intel":9,"image":"/assets/amuleto_da_serpente_sinistra.webp"}'),
  ('anel_tempestade', 'Anel da Tempestade', 'accessory', 'rare', '{"slot":"accessory","atk":2,"dex":3,"image":"/assets/items/anel_tempestade-v2.webp"}'),
  ('talisma_estelar', 'Talismã Estelar', 'accessory', 'epic', '{"slot":"accessory","intel":6,"con":3,"def":2,"image":"/assets/items/talisma_estelar-v2.webp"}'),
  ('olho_vazio', 'Olho do Vazio', 'accessory', 'legendary', '{"slot":"accessory","atk":6,"def":4,"intel":6,"str":2,"image":"/assets/items/olho_vazio-v2.webp"}'),
  ('espada_do_recruta', 'Espada do Recruta', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/espada_do_recruta.webp"}'),
  ('gladio_de_ferro', 'Gládio de Ferro', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/gladio_de_ferro.webp"}'),
  ('espada_da_guarda', 'Espada da Guarda', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/espada_da_guarda.webp"}'),
  ('sabre_do_veterano', 'Sabre do Veterano', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/sabre_do_veterano.webp"}'),
  ('lamina_do_juramento', 'Lâmina do Juramento', 'weapon', 'epic', '{"slot":"weapon","atk":16,"str":4,"dex":1,"image":"/assets/items/tier/lamina_do_juramento.webp"}'),
  ('espada_runica', 'Espada Rúnica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":4,"dex":2,"image":"/assets/items/tier/espada_runica.webp"}'),
  ('espada_do_alvorecer', 'Espada do Alvorecer', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"dex":2,"image":"/assets/items/tier/espada_do_alvorecer.webp"}'),
  ('montante_real', 'Montante Real', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":6,"dex":2,"image":"/assets/items/tier/montante_real.webp"}'),
  ('lamina_do_firmamento', 'Lâmina do Firmamento', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":6,"dex":2,"image":"/assets/items/tier/lamina_do_firmamento.webp"}'),
  ('espada_do_rei_eterno', 'Espada do Rei Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"str":6,"dex":3,"image":"/assets/items/tier/espada_do_rei_eterno.webp"}'),
  ('arco_do_cacador', 'Arco do Caçador', 'weapon', 'common', '{"slot":"weapon","atk":5,"dex":2,"image":"/assets/items/tier/arco_do_cacador.webp"}'),
  ('arco_de_teixo', 'Arco de Teixo', 'weapon', 'rare', '{"slot":"weapon","atk":7,"dex":2,"image":"/assets/items/tier/arco_de_teixo.webp"}'),
  ('arco_do_batedor', 'Arco do Batedor', 'weapon', 'rare', '{"slot":"weapon","atk":9,"dex":2,"image":"/assets/items/tier/arco_do_batedor.webp"}'),
  ('arco_do_vento_norte', 'Arco do Vento Norte', 'weapon', 'epic', '{"slot":"weapon","atk":16,"dex":4,"image":"/assets/items/tier/arco_do_vento_norte.webp"}'),
  ('arco_de_prata_elfica', 'Arco de Prata Élfica', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":4,"image":"/assets/items/tier/arco_de_prata_elfica.webp"}'),
  ('arco_estrelado', 'Arco Estrelado', 'weapon', 'epic', '{"slot":"weapon","atk":20,"dex":5,"image":"/assets/items/tier/arco_estrelado.webp"}'),
  ('arco_do_crepusculo', 'Arco do Crepúsculo', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":6,"image":"/assets/items/tier/arco_do_crepusculo.webp"}'),
  ('arco_da_aurora_boreal', 'Arco da Aurora Boreal', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"dex":6,"image":"/assets/items/tier/arco_da_aurora_boreal.webp"}'),
  ('arco_do_ultimo_luar', 'Arco do Último Luar', 'weapon', 'legendary', '{"slot":"weapon","atk":30,"dex":6,"image":"/assets/items/tier/arco_do_ultimo_luar.webp"}'),
  ('martelo_de_pedra', 'Martelo de Pedra', 'weapon', 'rare', '{"slot":"weapon","atk":9,"str":2,"image":"/assets/items/tier/martelo_de_pedra.webp"}'),
  ('martelo_do_ferreiro', 'Martelo do Ferreiro', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/martelo_do_ferreiro.webp"}'),
  ('malho_de_bronze', 'Malho de Bronze', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/malho_de_bronze.webp"}'),
  ('martelo_da_montanha', 'Martelo da Montanha', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"con":1,"image":"/assets/items/tier/martelo_da_montanha.webp"}'),
  ('martelo_runico_de_guerra', 'Martelo Rúnico de Guerra', 'weapon', 'epic', '{"slot":"weapon","atk":19,"str":4,"con":2,"image":"/assets/items/tier/martelo_runico_de_guerra.webp"}'),
  ('malho_do_trovao_profundo', 'Malho do Trovão Profundo', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"con":2,"image":"/assets/items/tier/malho_do_trovao_profundo.webp"}'),
  ('martelo_do_rei_anao', 'Martelo do Rei Anão', 'weapon', 'legendary', '{"slot":"weapon","atk":27,"str":6,"con":2,"image":"/assets/items/tier/martelo_do_rei_anao.webp"}'),
  ('martelo_ancestral', 'Martelo Ancestral', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"con":2,"image":"/assets/items/tier/martelo_ancestral.webp"}'),
  ('martelo_do_coracao_da_terra', 'Martelo do Coração da Terra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"con":3,"image":"/assets/items/tier/martelo_do_coracao_da_terra.webp"}'),
  ('machado_do_lenhador', 'Machado do Lenhador', 'weapon', 'common', '{"slot":"weapon","atk":5,"str":2,"image":"/assets/items/tier/machado_do_lenhador.webp"}'),
  ('machado_tribal', 'Machado Tribal', 'weapon', 'rare', '{"slot":"weapon","atk":7,"str":2,"image":"/assets/items/tier/machado_tribal.webp"}'),
  ('machado_de_duas_laminas', 'Machado de Duas Lâminas', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/tier/machado_de_duas_laminas.webp"}'),
  ('machado_do_berserker', 'Machado do Berserker', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/tier/machado_do_berserker.webp"}'),
  ('machado_sanguinario', 'Machado Sanguinário', 'weapon', 'rare', '{"slot":"weapon","atk":14,"str":3,"image":"/assets/items/tier/machado_sanguinario.webp"}'),
  ('machado_do_chefe_guerreiro', 'Machado do Chefe Guerreiro', 'weapon', 'epic', '{"slot":"weapon","atk":17,"str":4,"image":"/assets/items/tier/machado_do_chefe_guerreiro.webp"}'),
  ('machado_da_furia', 'Machado da Fúria', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/tier/machado_da_furia.webp"}'),
  ('machado_rachador_de_cranios', 'Machado Rachador de Crânios', 'weapon', 'epic', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_rachador_de_cranios.webp"}'),
  ('machado_do_tita', 'Machado do Titã', 'weapon', 'legendary', '{"slot":"weapon","atk":29,"str":6,"image":"/assets/items/tier/machado_do_tita.webp"}'),
  ('machado_do_fim_dos_tempos', 'Machado do Fim dos Tempos', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":6,"image":"/assets/items/tier/machado_do_fim_dos_tempos.webp"}'),
  ('cajado_do_aprendiz', 'Cajado do Aprendiz', 'weapon', 'common', '{"slot":"weapon","atk":2,"intel":3,"image":"/assets/items/tier/cajado_do_aprendiz.webp"}'),
  ('cajado_de_cristal_azul', 'Cajado de Cristal Azul', 'weapon', 'rare', '{"slot":"weapon","atk":3,"intel":5,"image":"/assets/items/tier/cajado_de_cristal_azul.webp"}'),
  ('cajado_do_iniciado', 'Cajado do Iniciado', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":6,"image":"/assets/items/tier/cajado_do_iniciado.webp"}'),
  ('cajado_das_mares', 'Cajado das Marés', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_das_mares.webp"}'),
  ('cajado_do_arcanista', 'Cajado do Arcanista', 'weapon', 'rare', '{"slot":"weapon","atk":6,"intel":8,"image":"/assets/items/tier/cajado_do_arcanista.webp"}'),
  ('cajado_da_lua_crescente', 'Cajado da Lua Crescente', 'weapon', 'epic', '{"slot":"weapon","atk":8,"intel":10,"image":"/assets/items/tier/cajado_da_lua_crescente.webp"}'),
  ('cajado_do_arquimago', 'Cajado do Arquimago', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":13,"image":"/assets/items/tier/cajado_do_arquimago.webp"}'),
  ('cajado_das_constelacoes', 'Cajado das Constelações', 'weapon', 'epic', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_das_constelacoes.webp"}'),
  ('cajado_do_veu_etereo', 'Cajado do Véu Etéreo', 'weapon', 'legendary', '{"slot":"weapon","atk":12,"intel":16,"image":"/assets/items/tier/cajado_do_veu_etereo.webp"}'),
  ('cajado_do_primeiro_arcano', 'Cajado do Primeiro Arcano', 'weapon', 'legendary', '{"slot":"weapon","atk":14,"intel":19,"image":"/assets/items/tier/cajado_do_primeiro_arcano.webp"}'),
  ('capuz_de_la', 'Capuz de Lã', 'armor', 'common', '{"slot":"helmet","def":1,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_de_la.webp"}'),
  ('capuz_do_arqueiro', 'Capuz do Arqueiro', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/capuz_do_arqueiro.webp"}'),
  ('diadema_etereo', 'Diadema Etéreo', 'armor', 'epic', '{"slot":"helmet","def":5,"dex":2,"intel":2,"image":"/assets/items/tier/diadema_etereo.webp"}'),
  ('capuz_das_sombras_celestes', 'Capuz das Sombras Celestes', 'armor', 'legendary', '{"slot":"helmet","def":7,"dex":3,"intel":3,"image":"/assets/items/tier/capuz_das_sombras_celestes.webp"}'),
  ('diadema_da_noite_eterna', 'Diadema da Noite Eterna', 'armor', 'legendary', '{"slot":"helmet","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/diadema_da_noite_eterna.webp"}'),
  ('elmo_de_bronze', 'Elmo de Bronze', 'armor', 'common', '{"slot":"helmet","def":2,"con":1,"image":"/assets/items/tier/elmo_de_bronze.webp"}'),
  ('elmo_do_soldado', 'Elmo do Soldado', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/tier/elmo_do_soldado.webp"}'),
  ('elmo_de_placas', 'Elmo de Placas', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/tier/elmo_de_placas.webp"}'),
  ('elmo_do_guardiao', 'Elmo do Guardião', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/tier/elmo_do_guardiao.webp"}'),
  ('elmo_runico', 'Elmo Rúnico', 'armor', 'epic', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/tier/elmo_runico.webp"}'),
  ('elmo_do_colosso', 'Elmo do Colosso', 'armor', 'legendary', '{"slot":"helmet","def":11,"con":3,"image":"/assets/items/tier/elmo_do_colosso.webp"}'),
  ('elmo_do_rei_da_montanha', 'Elmo do Rei da Montanha', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":3,"image":"/assets/items/tier/elmo_do_rei_da_montanha.webp"}'),
  ('tunica_do_aprendiz', 'Túnica do Aprendiz', 'armor', 'common', '{"slot":"armor","def":2,"dex":1,"intel":1,"image":"/assets/items/tier/tunica_do_aprendiz.webp"}'),
  ('veste_do_batedor', 'Veste do Batedor', 'armor', 'rare', '{"slot":"armor","def":4,"dex":2,"intel":2,"image":"/assets/items/tier/veste_do_batedor.webp"}'),
  ('manto_do_arcanista', 'Manto do Arcanista', 'armor', 'epic', '{"slot":"armor","def":8,"dex":3,"intel":3,"image":"/assets/items/tier/manto_do_arcanista.webp"}'),
  ('manto_das_estrelas', 'Manto das Estrelas', 'armor', 'epic', '{"slot":"armor","def":10,"dex":4,"intel":4,"image":"/assets/items/tier/manto_das_estrelas.webp"}'),
  ('veste_do_crepusculo', 'Veste do Crepúsculo', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":5,"intel":5,"image":"/assets/items/tier/veste_do_crepusculo.webp"}'),
  ('manto_do_veu_etereo', 'Manto do Véu Etéreo', 'armor', 'legendary', '{"slot":"armor","def":14,"dex":5,"intel":5,"image":"/assets/items/tier/manto_do_veu_etereo.webp"}'),
  ('cota_de_bronze', 'Cota de Bronze', 'armor', 'common', '{"slot":"armor","def":4,"con":1,"image":"/assets/items/tier/cota_de_bronze.webp"}'),
  ('armadura_de_placas', 'Armadura de Placas', 'armor', 'rare', '{"slot":"armor","def":7,"con":2,"image":"/assets/items/tier/armadura_de_placas.webp"}'),
  ('couraca_do_guardiao', 'Couraça do Guardião', 'armor', 'rare', '{"slot":"armor","def":10,"con":3,"image":"/assets/items/tier/couraca_do_guardiao.webp"}'),
  ('armadura_runica', 'Armadura Rúnica', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/tier/armadura_runica.webp"}'),
  ('armadura_do_colosso', 'Armadura do Colosso', 'armor', 'legendary', '{"slot":"armor","def":20,"con":5,"image":"/assets/items/tier/armadura_do_colosso.webp"}'),
  ('armadura_do_rei_da_montanha', 'Armadura do Rei da Montanha', 'armor', 'legendary', '{"slot":"armor","def":22,"con":6,"image":"/assets/items/tier/armadura_do_rei_da_montanha.webp"}'),
  ('sapatilhas_do_batedor', 'Sapatilhas do Batedor', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"image":"/assets/items/tier/sapatilhas_do_batedor.webp"}'),
  ('botas_do_andarilho', 'Botas do Andarilho', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/tier/botas_do_andarilho.webp"}'),
  ('botas_da_brisa', 'Botas da Brisa', 'armor', 'epic', '{"slot":"boots","def":4,"dex":2,"image":"/assets/items/tier/botas_da_brisa.webp"}'),
  ('botas_etereas', 'Botas Etéreas', 'armor', 'legendary', '{"slot":"boots","def":6,"dex":2,"image":"/assets/items/tier/botas_etereas.webp"}'),
  ('botas_do_passo_estelar', 'Botas do Passo Estelar', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":3,"image":"/assets/items/tier/botas_do_passo_estelar.webp"}'),
  ('botas_de_bronze', 'Botas de Bronze', 'armor', 'common', '{"slot":"boots","def":2,"con":1,"image":"/assets/items/tier/botas_de_bronze.webp"}'),
  ('grevas_do_soldado', 'Grevas do Soldado', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/tier/grevas_do_soldado.webp"}'),
  ('grevas_de_placas', 'Grevas de Placas', 'armor', 'epic', '{"slot":"boots","def":6,"con":2,"image":"/assets/items/tier/grevas_de_placas.webp"}'),
  ('grevas_do_guardiao', 'Grevas do Guardião', 'armor', 'epic', '{"slot":"boots","def":8,"con":2,"image":"/assets/items/tier/grevas_do_guardiao.webp"}'),
  ('grevas_do_colosso', 'Grevas do Colosso', 'armor', 'legendary', '{"slot":"boots","def":10,"con":2,"image":"/assets/items/tier/grevas_do_colosso.webp"}'),
  ('grevas_do_rei_da_montanha', 'Grevas do Rei da Montanha', 'armor', 'legendary', '{"slot":"boots","def":11,"con":3,"image":"/assets/items/tier/grevas_do_rei_da_montanha.webp"}'),
  ('anel_do_aprendiz', 'Anel do Aprendiz', 'accessory', 'rare', '{"slot":"accessory","intel":4,"def":1,"image":"/assets/items/tier/anel_do_aprendiz.webp"}'),
  ('pingente_arcano', 'Pingente Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/tier/pingente_arcano.webp"}'),
  ('orbe_das_mares', 'Orbe das Marés', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/tier/orbe_das_mares.webp"}'),
  ('coracao_do_primeiro_arcano', 'Coração do Primeiro Arcano', 'accessory', 'legendary', '{"slot":"accessory","intel":15,"def":3,"image":"/assets/items/tier/coracao_do_primeiro_arcano.webp"}'),
  ('anel_da_agilidade', 'Anel da Agilidade', 'accessory', 'rare', '{"slot":"accessory","dex":3,"atk":1,"image":"/assets/items/tier/anel_da_agilidade.webp"}'),
  ('bracelete_do_cacador', 'Bracelete do Caçador', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/tier/bracelete_do_cacador.webp"}'),
  ('anel_do_vento_veloz', 'Anel do Vento Veloz', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":3,"image":"/assets/items/tier/anel_do_vento_veloz.webp"}'),
  ('pena_da_fenix_prateada', 'Pena da Fênix Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":11,"atk":4,"image":"/assets/items/tier/pena_da_fenix_prateada.webp"}'),
  ('bracelete_de_couro', 'Bracelete de Couro', 'accessory', 'rare', '{"slot":"accessory","str":2,"atk":2,"image":"/assets/items/tier/bracelete_de_couro.webp"}'),
  ('anel_do_guerreiro', 'Anel do Guerreiro', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/tier/anel_do_guerreiro.webp"}'),
  ('brasao_de_valerion', 'Brasão de Valerion', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"dex":1,"image":"/assets/items/tier/brasao_de_valerion.webp"}'),
  ('colar_de_presas', 'Colar de Presas', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"con":1,"image":"/assets/items/tier/colar_de_presas.webp"}'),
  ('selo_do_paladino', 'Selo do Paladino', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"def":2,"image":"/assets/items/tier/selo_do_paladino.webp"}'),
  ('totem_de_guerra', 'Totem de Guerra', 'accessory', 'epic', '{"slot":"accessory","str":6,"atk":4,"con":3,"image":"/assets/items/tier/totem_de_guerra.webp"}'),
  ('presa_do_tita', 'Presa do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":9,"atk":7,"con":3,"image":"/assets/items/tier/presa_do_tita.webp"}'),
  ('lamina_eclipse_solar', 'Lâmina do Eclipse Solar', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"dex":3,"image":"/assets/items/tier/lamina_eclipse_solar.webp"}'),
  ('arco_cometa_errante', 'Arco do Cometa Errante', 'weapon', 'legendary', '{"slot":"weapon","atk":21,"dex":6,"image":"/assets/items/tier/arco_cometa_errante.webp"}'),
  ('martelo_nucleo_ardente', 'Martelo do Núcleo Ardente', 'weapon', 'legendary', '{"slot":"weapon","atk":22,"str":4,"con":3,"image":"/assets/items/tier/martelo_nucleo_ardente.webp"}'),
  ('machado_devorador_mundos', 'Machado do Devorador de Mundos', 'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":5,"image":"/assets/items/tier/machado_devorador_mundos.webp"}'),
  ('cajado_abismo_estelar', 'Cajado do Abismo Estelar', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":14,"image":"/assets/items/tier/cajado_abismo_estelar.webp"}'),
  ('selo_rei_dourado', 'Selo do Rei Dourado', 'accessory', 'legendary', '{"slot":"accessory","str":6,"atk":5,"def":2,"image":"/assets/items/tier/selo_rei_dourado.webp"}'),
  ('lagrima_lua_prateada', 'Lágrima da Lua Prateada', 'accessory', 'legendary', '{"slot":"accessory","dex":8,"atk":4,"image":"/assets/items/tier/lagrima_lua_prateada.webp"}'),
  ('runa_coracao_ferro', 'Runa do Coração de Ferro', 'accessory', 'legendary', '{"slot":"accessory","con":9,"def":4,"str":2,"image":"/assets/items/tier/runa_coracao_ferro.webp"}'),
  ('presa_leviata', 'Presa do Leviatã', 'accessory', 'legendary', '{"slot":"accessory","str":7,"atk":5,"con":2,"image":"/assets/items/tier/presa_leviata.webp"}'),
  ('olho_firmamento', 'Olho do Firmamento', 'accessory', 'legendary', '{"slot":"accessory","intel":11,"def":2,"con":2,"image":"/assets/items/tier/olho_firmamento.webp"}'),
  ('capuz_do_patrulheiro', 'Capuz do Patrulheiro', 'armor', 'rare', '{"slot":"helmet","def":3,"dex":2,"image":"/assets/items/tier/capuz_do_patrulheiro.webp"}'),
  ('pingente_do_arcanista', 'Pingente do Arcanista', 'accessory', 'rare', '{"slot":"accessory","intel":7,"def":1,"image":"/assets/items/tier/pingente_do_arcanista.webp"}'),
  ('cota_escarlate', 'Cota Escarlate', 'armor', 'epic', '{"slot":"armor","def":11,"con":3,"str":1,"image":"/assets/items/tier/cota_escarlate.webp"}'),
  ('estandarte_escarlate', 'Estandarte Escarlate', 'accessory', 'epic', '{"slot":"accessory","atk":4,"str":4,"con":2,"image":"/assets/items/tier/estandarte_escarlate.webp"}'),
  ('insignia_do_campeao', 'Insígnia do Campeão', 'accessory', 'legendary', '{"slot":"accessory","str":8,"atk":6,"image":"/assets/items/tier/insignia_do_campeao.webp"}'),
  ('medalhao_do_tita', 'Medalhão do Titã', 'accessory', 'legendary', '{"slot":"accessory","str":10,"atk":7,"image":"/assets/items/tier/medalhao_do_tita.webp"}'),
  ('amuleto_de_pedra', 'Amuleto de Pedra', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/tier/amuleto_de_pedra.webp"}'),
  ('pingente_do_guardiao', 'Pingente do Guardião', 'accessory', 'rare', '{"slot":"accessory","con":6,"def":2,"image":"/assets/items/tier/pingente_do_guardiao.webp"}'),
  ('amuleto_da_montanha', 'Amuleto da Montanha', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":4,"image":"/assets/items/tier/amuleto_da_montanha.webp"}'),
  ('coracao_do_colosso', 'Coração do Colosso', 'accessory', 'legendary', '{"slot":"accessory","con":13,"def":6,"image":"/assets/items/tier/coracao_do_colosso.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0041_guild_privacy.sql
-- 0041: Guilda aberta ou privada. Na privada, o jogador manda um pedido (com mensagem) e o líder
-- ou um oficial aceita ou recusa. Na aberta, qualquer um entra direto (como antes).

alter table public.guilds add column if not exists privacy text not null default 'open';
alter table public.guilds drop constraint if exists guilds_privacy_check;
alter table public.guilds add constraint guilds_privacy_check check (privacy in ('open', 'private'));

create table if not exists public.guild_requests (
  user_id     uuid        not null references auth.users (id) on delete cascade,
  guild_id    uuid        not null references public.guilds (id) on delete cascade,
  message     text        not null default '' check (char_length(message) <= 200),
  created_at  timestamptz not null default now(),
  primary key (user_id, guild_id)
);
create index if not exists guild_requests_guild_idx on public.guild_requests (guild_id, created_at);
alter table public.guild_requests enable row level security;
revoke all on public.guild_requests from anon, authenticated;

-- Fundar escolhendo aberta/privada (a versão antiga, sem privacidade, continua funcionando como "aberta").
create or replace function public.create_guild(p_user uuid, p_name text, p_tag text, p_description text, p_privacy text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if p_privacy not in ('open', 'private') then raise exception 'invalid_action'; end if;
  v_id := public.create_guild(p_user, p_name, p_tag, p_description);
  update public.guilds set privacy = p_privacy where id = v_id;
  delete from public.guild_requests where user_id = p_user;
  return v_id;
end;
$$;

-- Entrar direto: só em guilda aberta. Ao entrar, os pedidos pendentes do jogador somem.
create or replace function public.join_guild(p_user uuid, p_guild uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare g public.guilds; v_count int;
begin
  if exists (select 1 from public.guild_members where user_id = p_user) then raise exception 'already_in_guild'; end if;
  select * into g from public.guilds where id = p_guild for update;
  if not found then raise exception 'unknown_guild'; end if;
  if g.privacy = 'private' then raise exception 'guild_private'; end if;
  select count(*) into v_count from public.guild_members where guild_id = p_guild;
  if v_count >= g.member_limit then raise exception 'guild_full'; end if;
  insert into public.guild_members (user_id, guild_id) values (p_user, p_guild);
  delete from public.guild_requests where user_id = p_user;
end;
$$;

-- Pedir para entrar numa guilda privada (no máximo p_limit pedidos pendentes por jogador).
-- Pedir de novo para a mesma guilda só atualiza a mensagem.
create or replace function public.guild_request(p_user uuid, p_guild uuid, p_message text, p_limit int) returns void
language plpgsql security definer set search_path = '' as $$
declare g public.guilds;
begin
  if exists (select 1 from public.guild_members where user_id = p_user) then raise exception 'already_in_guild'; end if;
  select * into g from public.guilds where id = p_guild;
  if not found then raise exception 'unknown_guild'; end if;
  if g.privacy <> 'private' then raise exception 'invalid_action'; end if;
  if not exists (select 1 from public.guild_requests where user_id = p_user and guild_id = p_guild)
     and (select count(*) from public.guild_requests where user_id = p_user) >= p_limit then
    raise exception 'request_limit';
  end if;
  insert into public.guild_requests (user_id, guild_id, message) values (p_user, p_guild, left(coalesce(p_message, ''), 200))
    on conflict (user_id, guild_id) do update set message = excluded.message, created_at = now();
end;
$$;

create or replace function public.guild_request_cancel(p_user uuid, p_guild uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.guild_requests where user_id = p_user and guild_id = p_guild;
  if not found then raise exception 'no_request'; end if;
end;
$$;

-- Líder ou oficial aceita/recusa um pedido para a SUA guilda.
create or replace function public.guild_request_decide(p_actor uuid, p_target uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members; g public.guilds; v_count int;
begin
  select * into a from public.guild_members where user_id = p_actor;
  if not found or a.role not in ('leader', 'officer') then raise exception 'no_permission'; end if;
  select * into g from public.guilds where id = a.guild_id for update;
  perform 1 from public.guild_requests where user_id = p_target and guild_id = a.guild_id for update;
  if not found then raise exception 'no_request'; end if;

  if not p_accept then
    delete from public.guild_requests where user_id = p_target and guild_id = a.guild_id;
    return;
  end if;
  if exists (select 1 from public.guild_members where user_id = p_target) then
    delete from public.guild_requests where user_id = p_target;
    raise exception 'already_in_guild';
  end if;
  select count(*) into v_count from public.guild_members where guild_id = a.guild_id;
  if v_count >= g.member_limit then raise exception 'guild_full'; end if;
  insert into public.guild_members (user_id, guild_id) values (p_target, a.guild_id);
  delete from public.guild_requests where user_id = p_target;
end;
$$;

-- Líder muda entre aberta e privada.
create or replace function public.guild_set_privacy(p_actor uuid, p_privacy text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members;
begin
  if p_privacy not in ('open', 'private') then raise exception 'invalid_action'; end if;
  select * into a from public.guild_members where user_id = p_actor;
  if not found or a.role <> 'leader' then raise exception 'no_permission'; end if;
  update public.guilds set privacy = p_privacy where id = a.guild_id;
end;
$$;

revoke execute on function public.create_guild(uuid, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.join_guild(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.guild_request(uuid, uuid, text, int) from public, anon, authenticated;
revoke execute on function public.guild_request_cancel(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.guild_request_decide(uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.guild_set_privacy(uuid, text) from public, anon, authenticated;
grant execute on function public.create_guild(uuid, text, text, text, text) to service_role;
grant execute on function public.join_guild(uuid, uuid) to service_role;
grant execute on function public.guild_request(uuid, uuid, text, int) to service_role;
grant execute on function public.guild_request_cancel(uuid, uuid) to service_role;
grant execute on function public.guild_request_decide(uuid, uuid, boolean) to service_role;
grant execute on function public.guild_set_privacy(uuid, text) to service_role;

-- >>> 0042_world_boss_concurrent.sql
-- 0042: Chefe do Mundo — vários jogadores atacando AO MESMO TEMPO sem esperar uns pelos outros.
-- Antes, cada ataque travava a linha do chefe do começo ao fim (energia, limite, contadores...),
-- então os ataques entravam em fila. Agora tudo que é do próprio jogador vem primeiro e a vida do
-- chefe é descontada numa única instrução atômica no final (a trava dura milissegundos).

create or replace function public.world_boss_attack(
  p_user uuid, p_day date, p_boss_id text, p_max_hp bigint, p_starts timestamptz, p_ends timestamptz,
  p_damage bigint, p_limit int, p_energy int
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_used int; v_hp bigint; v_before bigint; v_dealt bigint;
begin
  if now() < p_starts or now() >= p_ends then raise exception 'world_boss_closed'; end if;
  insert into public.world_bosses (day, boss_id, hp, max_hp, starts_at, ends_at)
    values (p_day, p_boss_id, p_max_hp, p_max_hp, p_starts, p_ends) on conflict do nothing;
  if exists (select 1 from public.world_bosses where day = p_day and hp <= 0) then raise exception 'boss_defeated'; end if;

  -- Só o jogador: limite de ataques (trava apenas a linha DELE) e energia.
  insert into public.world_boss_hits (day, user_id, damage, attacks) values (p_day, p_user, 0, 0)
    on conflict (day, user_id) do nothing;
  select attacks into v_used from public.world_boss_hits where day = p_day and user_id = p_user for update;
  if v_used >= p_limit then raise exception 'daily_limit'; end if;
  perform public.spend_energy(p_user, p_energy);

  -- Vida compartilhada: desconto atômico. "for no key update" (e não "for update"): não briga com a
  -- trava leve que o registro do golpe (chave estrangeira) põe no chefe; com "for update" dava deadlock.
  update public.world_bosses w
     set hp = greatest(0, w.hp - greatest(0, p_damage)),
         defeated_at = case when w.hp - greatest(0, p_damage) <= 0 then now() else w.defeated_at end
    from (select hp from public.world_bosses where day = p_day for no key update) o
   where w.day = p_day and w.hp > 0
   returning w.hp, o.hp into v_hp, v_before;
  if not found then raise exception 'boss_defeated'; end if;
  v_dealt := v_before - v_hp; -- o golpe final não passa da vida que restava

  update public.world_boss_hits set damage = damage + v_dealt, attacks = attacks + 1 where day = p_day and user_id = p_user;
  perform public.record_event(p_user, 'world_boss', 1);
  return jsonb_build_object('dealt', v_dealt, 'hp', v_hp, 'defeated', v_hp <= 0);
end;
$$;
revoke execute on function public.world_boss_attack(uuid, date, text, bigint, timestamptz, timestamptz, bigint, int, int) from public, anon, authenticated;
grant execute on function public.world_boss_attack(uuid, date, text, bigint, timestamptz, timestamptz, bigint, int, int) to service_role;

-- >>> 0043_guild_squads.sql
-- 0043: Guildas no estilo "esquadrão".
--   • Hierarquia de 4 cargos: Capitão (leader), Vice-Capitão (officer), Líder de Esquadrão (squad_leader) e Membro (member).
--     Os valores antigos 'leader' e 'officer' continuam os mesmos no banco: só ganharam nome novo na tela.
--   • Nível da guilda vai até 20 e libera: bônus de ataque/defesa, mais vagas e mais espaços no cofre.
--   • Cofre de itens compartilhado (guild_inventory) com taxa de retirada em ouro e histórico (guild_vault_log).
-- Pode rodar mais de uma vez sem problema.

-- ---------------------------------------------------------------------
-- CARGOS
-- ---------------------------------------------------------------------
alter table public.guild_members drop constraint if exists guild_members_role_check;
alter table public.guild_members add constraint guild_members_role_check
  check (role in ('leader', 'officer', 'squad_leader', 'member'));

-- Peso do cargo: quem tem peso maior manda em quem tem peso menor.
create or replace function public.f_guild_rank(p_role text) returns int
language sql immutable as $$
  select case p_role when 'leader' then 3 when 'officer' then 2 when 'squad_leader' then 1 else 0 end
$$;

-- ---------------------------------------------------------------------
-- PROGRESSÃO (espelho de src/lib/game/guilds.ts)
-- ---------------------------------------------------------------------
alter table public.guilds drop constraint if exists guilds_level_check;
alter table public.guilds add constraint guilds_level_check check (level between 1 and 20);

-- XP para o próximo nível: igual a antes até o 10; do 10 em diante fica mais caro.
create or replace function public.f_guild_xp_next(p_level int) returns bigint
language sql immutable as $$
  select (case when p_level < 10 then 1000 * p_level else 5000 * (p_level - 8) end)::bigint
$$;
-- Vagas: 20 no nível 1, +2 por nível (58 no nível 20).
create or replace function public.f_guild_member_limit(p_level int) returns int
language sql immutable as $$ select 20 + 2 * (p_level - 1) $$;
-- Espaços do cofre: 10 no nível 1, +4 por nível (86 no nível 20).
create or replace function public.f_guild_vault_slots(p_level int) returns int
language sql immutable as $$ select 10 + 4 * (p_level - 1) $$;

-- Guildas que já existem ganham as vagas do nível atual.
update public.guilds set member_limit = public.f_guild_member_limit(level)
  where member_limit < public.f_guild_member_limit(level);

-- Soma XP na guilda do jogador e sobe de nível (agora até 20, e as vagas crescem junto).
create or replace function public.guild_add_xp(p_user uuid, p_xp int) returns void
language plpgsql security definer set search_path = '' as $$
declare g public.guilds;
begin
  select gu.* into g from public.guilds gu join public.guild_members m on m.guild_id = gu.id
    where m.user_id = p_user for update of gu;
  if not found or g.level >= 20 then return; end if;
  g.xp := g.xp + p_xp;
  while g.level < 20 and g.xp >= public.f_guild_xp_next(g.level) loop
    g.xp := g.xp - public.f_guild_xp_next(g.level);
    g.level := g.level + 1;
  end loop;
  if g.level >= 20 then g.xp := 0; end if;
  update public.guilds set xp = g.xp, level = g.level,
    member_limit = greatest(member_limit, public.f_guild_member_limit(g.level))
    where id = g.id;
end;
$$;

-- ---------------------------------------------------------------------
-- PERMISSÕES
-- ---------------------------------------------------------------------
-- Sair. Se for o Capitão, o comando passa para o cargo mais alto (e mais antigo); sem ninguém, a guilda é desfeita.
create or replace function public.leave_guild(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; v_next uuid;
begin
  select * into m from public.guild_members where user_id = p_user for update;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = m.guild_id for update;
  delete from public.guild_members where user_id = p_user;
  if m.role = 'leader' then
    select user_id into v_next from public.guild_members where guild_id = m.guild_id
      order by public.f_guild_rank(role) desc, joined_at limit 1;
    if v_next is null then
      delete from public.guilds where id = m.guild_id;
    else
      update public.guild_members set role = 'leader' where user_id = v_next;
    end if;
  end if;
end;
$$;

-- Expulsar: Capitão e Vice-Capitão, só quem está abaixo deles. Passar o comando: só o Capitão.
-- 'promote'/'demote' são os botões da versão antiga do jogo (Membro <-> Vice) e continuam funcionando.
create or replace function public.guild_manage(p_actor uuid, p_target uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members; t public.guild_members;
begin
  if p_actor = p_target then raise exception 'invalid_target'; end if;
  select * into a from public.guild_members where user_id = p_actor;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = a.guild_id for update;
  select * into a from public.guild_members where user_id = p_actor;
  select * into t from public.guild_members where user_id = p_target for update;
  if a.guild_id is null or t.guild_id is null or a.guild_id <> t.guild_id then raise exception 'not_owner'; end if;

  if p_action = 'kick' then
    if public.f_guild_rank(a.role) < 2 or public.f_guild_rank(a.role) <= public.f_guild_rank(t.role) then
      raise exception 'no_permission';
    end if;
    delete from public.guild_members where user_id = p_target;
  elsif p_action in ('promote', 'demote', 'transfer') then
    if a.role <> 'leader' then raise exception 'no_permission'; end if;
    if p_action = 'promote' then update public.guild_members set role = 'officer' where user_id = p_target;
    elsif p_action = 'demote' then update public.guild_members set role = 'member' where user_id = p_target;
    else
      update public.guild_members set role = 'officer' where user_id = p_actor;
      update public.guild_members set role = 'leader' where user_id = p_target;
    end if;
  else
    raise exception 'invalid_action';
  end if;
end;
$$;

-- Definir o cargo de alguém.
--   Capitão: escolhe Vice-Capitão, Líder de Esquadrão ou Membro para qualquer um.
--   Vice-Capitão: escolhe Líder de Esquadrão ou Membro, só para quem está abaixo dele.
-- p_max_vice / p_max_squad: quantos cabem em cada cargo (vêm do backend).
create or replace function public.guild_set_role(p_actor uuid, p_target uuid, p_role text, p_max_vice int, p_max_squad int) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members; t public.guild_members; v_count int;
begin
  if p_actor = p_target then raise exception 'invalid_target'; end if;
  if p_role not in ('officer', 'squad_leader', 'member') then raise exception 'invalid_action'; end if;
  select * into a from public.guild_members where user_id = p_actor;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = a.guild_id for update;
  select * into a from public.guild_members where user_id = p_actor;
  select * into t from public.guild_members where user_id = p_target for update;
  if a.guild_id is null or t.guild_id is null or a.guild_id <> t.guild_id then raise exception 'not_owner'; end if;

  if public.f_guild_rank(a.role) < 2
     or public.f_guild_rank(a.role) <= public.f_guild_rank(t.role)
     or public.f_guild_rank(a.role) <= public.f_guild_rank(p_role) then
    raise exception 'no_permission';
  end if;
  if t.role = p_role then return; end if;

  if p_role <> 'member' then
    select count(*) into v_count from public.guild_members where guild_id = a.guild_id and role = p_role;
    if v_count >= (case when p_role = 'officer' then p_max_vice else p_max_squad end) then raise exception 'role_full'; end if;
  end if;
  update public.guild_members set role = p_role where user_id = p_target;
end;
$$;

-- Aceitar/recusar pedidos: Capitão, Vice-Capitão e Líder de Esquadrão.
create or replace function public.guild_request_decide(p_actor uuid, p_target uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members; g public.guilds; v_count int;
begin
  select * into a from public.guild_members where user_id = p_actor;
  if not found or public.f_guild_rank(a.role) < 1 then raise exception 'no_permission'; end if;
  select * into g from public.guilds where id = a.guild_id for update;
  perform 1 from public.guild_requests where user_id = p_target and guild_id = a.guild_id for update;
  if not found then raise exception 'no_request'; end if;

  if not p_accept then
    delete from public.guild_requests where user_id = p_target and guild_id = a.guild_id;
    return;
  end if;
  if exists (select 1 from public.guild_members where user_id = p_target) then
    delete from public.guild_requests where user_id = p_target;
    raise exception 'already_in_guild';
  end if;
  select count(*) into v_count from public.guild_members where guild_id = a.guild_id;
  if v_count >= g.member_limit then raise exception 'guild_full'; end if;
  insert into public.guild_members (user_id, guild_id) values (p_target, a.guild_id);
  delete from public.guild_requests where user_id = p_target;
end;
$$;

-- Configurações (aberta/privada e descrição): Capitão e Vice-Capitão.
create or replace function public.guild_set_privacy(p_actor uuid, p_privacy text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members;
begin
  if p_privacy not in ('open', 'private') then raise exception 'invalid_action'; end if;
  select * into a from public.guild_members where user_id = p_actor;
  if not found or public.f_guild_rank(a.role) < 2 then raise exception 'no_permission'; end if;
  update public.guilds set privacy = p_privacy where id = a.guild_id;
end;
$$;

create or replace function public.guild_set_description(p_actor uuid, p_description text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.guild_members;
begin
  select * into a from public.guild_members where user_id = p_actor;
  if not found or public.f_guild_rank(a.role) < 2 then raise exception 'no_permission'; end if;
  update public.guilds set description = left(coalesce(p_description, ''), 200) where id = a.guild_id;
end;
$$;

-- ---------------------------------------------------------------------
-- COFRE DE ITENS
-- ---------------------------------------------------------------------
create table if not exists public.guild_inventory (
  id            uuid primary key default gen_random_uuid(),
  guild_id      uuid        not null references public.guilds (id) on delete cascade,
  item_id       text        not null references public.items (id),
  qty           int         not null default 1 check (qty > 0),
  upgrade       int         not null default 0 check (upgrade between 0 and 10),
  deposited_by  uuid        references auth.users (id) on delete set null,
  deposited_at  timestamptz not null default now()
);
create index if not exists guild_inventory_guild_idx on public.guild_inventory (guild_id, deposited_at);

-- Histórico do cofre (quem guardou e quem retirou).
create table if not exists public.guild_vault_log (
  id          bigint generated always as identity primary key,
  guild_id    uuid        not null references public.guilds (id) on delete cascade,
  user_id     uuid        references auth.users (id) on delete set null,
  name        text        not null,
  action      text        not null check (action in ('deposit', 'withdraw')),
  item_id     text        not null,
  qty         int         not null,
  upgrade     int         not null default 0,
  fee         int         not null default 0,
  created_at  timestamptz not null default now()
);
create index if not exists guild_vault_log_guild_idx on public.guild_vault_log (guild_id, id desc);

alter table public.guild_inventory enable row level security;
alter table public.guild_vault_log enable row level security;
-- Só os membros da própria guilda enxergam o cofre e o histórico. Ninguém escreve direto.
drop policy if exists "vault visible to members" on public.guild_inventory;
create policy "vault visible to members" on public.guild_inventory for select to authenticated using (
  guild_id = (select m.guild_id from public.guild_members m where m.user_id = auth.uid())
);
drop policy if exists "vault log visible to members" on public.guild_vault_log;
create policy "vault log visible to members" on public.guild_vault_log for select to authenticated using (
  guild_id = (select m.guild_id from public.guild_members m where m.user_id = auth.uid())
);
revoke all on public.guild_inventory, public.guild_vault_log from anon, authenticated;
grant select on public.guild_inventory, public.guild_vault_log to authenticated;

-- Guardar um item da bolsa no cofre (qualquer membro, sem custo).
-- Equipamento ocupa 1 espaço por peça; consumíveis iguais empilham no mesmo espaço.
create or replace function public.guild_vault_deposit(p_user uuid, p_inventory_id uuid, p_qty int) returns uuid
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; g public.guilds; inv public.inventory; v_kind text; v_name text; v_id uuid; v_used int;
begin
  select * into m from public.guild_members where user_id = p_user;
  if not found then raise exception 'not_in_guild'; end if;
  select * into g from public.guilds where id = m.guild_id for update;
  select * into inv from public.inventory where id = p_inventory_id and user_id = p_user for update;
  if not found then raise exception 'not_owner'; end if;
  if inv.equipped then raise exception 'item_equipped'; end if;
  if p_qty is null or p_qty < 1 or p_qty > inv.qty then raise exception 'invalid_action'; end if;
  select kind into v_kind from public.items where id = inv.item_id;
  if v_kind = 'cosmetic' then raise exception 'invalid_action'; end if;

  if v_kind = 'consumable' then
    select id into v_id from public.guild_inventory where guild_id = g.id and item_id = inv.item_id limit 1 for update;
  end if;
  if v_id is not null then
    update public.guild_inventory set qty = qty + p_qty where id = v_id;
  else
    select count(*) into v_used from public.guild_inventory where guild_id = g.id;
    if v_used >= public.f_guild_vault_slots(g.level) then raise exception 'vault_full'; end if;
    insert into public.guild_inventory (guild_id, item_id, qty, upgrade, deposited_by)
      values (g.id, inv.item_id, p_qty, coalesce(inv.upgrade, 0), p_user) returning id into v_id;
  end if;

  if inv.qty > p_qty then update public.inventory set qty = qty - p_qty where id = inv.id;
  else delete from public.inventory where id = inv.id; end if;

  select name into v_name from public.characters where user_id = p_user;
  insert into public.guild_vault_log (guild_id, user_id, name, action, item_id, qty, upgrade)
    values (g.id, p_user, coalesce(v_name, '?'), 'deposit', inv.item_id, p_qty, coalesce(inv.upgrade, 0));
  -- Faxina ocasional: mantém só os últimos 30 dias de histórico.
  if random() < 0.05 then delete from public.guild_vault_log where created_at < now() - interval '30 days'; end if;
  return v_id;
end;
$$;

-- Retirar um item do cofre pagando a taxa (p_fee, calculada no backend) em ouro. A taxa vai para o tesouro da guilda.
-- p_min_hours: tempo de guilda que um Membro precisa ter para retirar (evita "entrar, esvaziar o cofre e sair").
-- p_bag_limit: tamanho da bolsa do jogador.
create or replace function public.guild_vault_withdraw(
  p_user uuid, p_vault_id uuid, p_qty int, p_fee int, p_bag_limit int, p_min_hours int
) returns text
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; v public.guild_inventory; v_kind text; v_slot text; v_name text; v_used int; v_need int := 1;
begin
  if p_fee is null or p_fee < 0 then raise exception 'invalid_cost'; end if;
  select * into m from public.guild_members where user_id = p_user;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = m.guild_id for update;
  select * into v from public.guild_inventory where id = p_vault_id and guild_id = m.guild_id for update;
  if not found then raise exception 'vault_item_gone'; end if;
  if p_qty is null or p_qty < 1 or p_qty > v.qty then raise exception 'invalid_action'; end if;
  if m.role = 'member' and m.joined_at > now() - make_interval(hours => p_min_hours) then raise exception 'vault_locked'; end if;

  select kind, data->>'slot' into v_kind, v_slot from public.items where id = v.item_id;
  if v_kind = 'consumable' and exists (select 1 from public.inventory where user_id = p_user and item_id = v.item_id) then
    v_need := 0;
  end if;
  select count(*) into v_used from public.inventory where user_id = p_user and not equipped;
  if v_used + v_need > p_bag_limit then raise exception 'bag_full'; end if;

  if p_fee > 0 then
    perform public.charge(p_user, 'gold', p_fee, 'guild_vault_fee');
    update public.guilds set treasury = treasury + p_fee where id = m.guild_id;
  end if;

  if v_kind = 'consumable' then
    perform public.give_item(p_user, v.item_id, p_qty);
  else
    insert into public.inventory (user_id, item_id, qty, slot, upgrade) values (p_user, v.item_id, 1, v_slot, v.upgrade);
  end if;
  if v.qty > p_qty then update public.guild_inventory set qty = qty - p_qty where id = v.id;
  else delete from public.guild_inventory where id = v.id; end if;

  select name into v_name from public.characters where user_id = p_user;
  insert into public.guild_vault_log (guild_id, user_id, name, action, item_id, qty, upgrade, fee)
    values (m.guild_id, p_user, coalesce(v_name, '?'), 'withdraw', v.item_id, p_qty, v.upgrade, p_fee);
  return v.item_id;
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'guild_add_xp(uuid,int)', 'leave_guild(uuid)', 'guild_manage(uuid,uuid,text)',
    'guild_set_role(uuid,uuid,text,int,int)', 'guild_request_decide(uuid,uuid,boolean)',
    'guild_set_privacy(uuid,text)', 'guild_set_description(uuid,text)',
    'guild_vault_deposit(uuid,uuid,int)', 'guild_vault_withdraw(uuid,uuid,int,int,int,int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0044_player_counters.sql
-- 0044: Contadores de jogadores em tempo real.
--   • "Jogadores Registrados": total de contas criadas (public.profiles).
--   • "Jogadores Online": contas cujo jogo deu sinal de vida nos últimos minutos (player_presence).
-- O jogo (/jogo) manda um "batimento" por minuto; quem fecha a aba some da contagem sozinho.
-- Pode rodar mais de uma vez sem problema.

create table if not exists public.player_presence (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  last_seen  timestamptz not null default now()
);
create index if not exists player_presence_seen_idx on public.player_presence (last_seen desc);

-- Ninguém lê nem escreve direto: só o servidor, pelas funções abaixo.
alter table public.player_presence enable row level security;
revoke all on public.player_presence from anon, authenticated;

-- Batimento: marca o jogador como online agora.
create or replace function public.presence_ping(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.player_presence (user_id, last_seen) values (p_user, now())
    on conflict (user_id) do update set last_seen = now();
$$;

-- Números públicos (só totais, nenhum dado de jogador).
create or replace function public.player_counters(p_window_sec int default 180) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'registered', (select count(*) from public.profiles),
    'online',     (select count(*) from public.player_presence
                    where last_seen > now() - make_interval(secs => greatest(30, least(coalesce(p_window_sec, 180), 3600))))
  );
$$;

revoke execute on function public.presence_ping(uuid) from public, anon, authenticated;
revoke execute on function public.player_counters(int) from public, anon, authenticated;
grant execute on function public.presence_ping(uuid) to service_role;
grant execute on function public.player_counters(int) to service_role;

-- >>> 0045_chat_cleanup.sql
-- 0045: Limpeza automática do chat. A cada mensagem nova, o próprio canal apaga o que passou do limite:
--   • Global:   guarda as 150 últimas e nada com mais de 3 dias
--   • Guilda:   guarda as 300 últimas e nada com mais de 14 dias
--   • Amigos (conversa privada): guarda as 200 últimas e nada com mais de 30 dias
-- Denúncias ligadas a uma mensagem apagada somem junto (chat_reports tem "on delete cascade").

create or replace function public.chat_limits(p_channel text, out keep_n int, out max_age interval)
language sql immutable as $$
  select case when p_channel = 'global' then 150 when p_channel like 'guild:%' then 300 else 200 end,
         case when p_channel = 'global' then interval '3 days' when p_channel like 'guild:%' then interval '14 days' else interval '30 days' end
$$;

create or replace function public.chat_prune() returns trigger
language plpgsql security definer set search_path = '' as $$
declare l record; v_cut bigint;
begin
  select * into l from public.chat_limits(new.channel);
  -- Id da mensagem mais nova que já passou do limite de quantidade (usa o índice canal + id).
  select id into v_cut from public.chat_messages where channel = new.channel order by id desc offset l.keep_n limit 1;
  delete from public.chat_messages
   where channel = new.channel
     and (id <= coalesce(v_cut, 0) or created_at < now() - l.max_age);
  return null;
end;
$$;

drop trigger if exists chat_prune_after_insert on public.chat_messages;
create trigger chat_prune_after_insert after insert on public.chat_messages
  for each row execute function public.chat_prune();

-- Limpeza única do que já está guardado hoje.
delete from public.chat_messages m
 using (select id, channel, row_number() over (partition by channel order by id desc) as pos from public.chat_messages) r
 where m.id = r.id
   and (r.pos > (public.chat_limits(m.channel)).keep_n or m.created_at < now() - (public.chat_limits(m.channel)).max_age);

revoke execute on function public.chat_prune() from public, anon, authenticated;

-- >>> 0046_guild_expeditions.sql
-- 0046: Expedições da Guilda — o ouro do tesouro da guilda finalmente tem uso.
--   • Capitão, Vice-Capitão ou Líder de Esquadrão organiza uma caçada, missão ou incursão pagando com o TESOURO.
--   • Saguão de alguns minutos para os membros entrarem (ou parte sozinho); depois o grupo viaja (15 min a 2 h).
--   • Na volta, o resultado (triunfo, sucesso ou fracasso) é sorteado no servidor e cada um resgata a sua parte.
-- Catálogo, custos e chances ficam em src/lib/game/expeditions.ts; aqui o banco garante dinheiro, tempo e "uma vez só".
-- Pode rodar mais de uma vez sem problema.

-- Relíquias lendárias de expedição (uma por raça).
insert into public.items (id, name, kind, rarity, data) values
  ('gladio_esquadrao',      'Gládio do Esquadrão',      'weapon', 'legendary', '{"slot":"weapon","atk":23,"str":4,"dex":3,"image":"/assets/items/expedition/gladio_esquadrao.webp"}'),
  ('arco_batedor_mor',      'Arco do Batedor-Mor',      'weapon', 'legendary', '{"slot":"weapon","atk":22,"dex":7,"image":"/assets/items/expedition/arco_batedor_mor.webp"}'),
  ('martelo_vanguarda',     'Martelo da Vanguarda',     'weapon', 'legendary', '{"slot":"weapon","atk":24,"str":4,"con":3,"image":"/assets/items/expedition/martelo_vanguarda.webp"}'),
  ('machado_incursor',      'Machado do Incursor',      'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":5,"image":"/assets/items/expedition/machado_incursor.webp"}'),
  ('cajado_expedicionario', 'Cajado do Expedicionário', 'weapon', 'legendary', '{"slot":"weapon","atk":10,"intel":15,"image":"/assets/items/expedition/cajado_expedicionario.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

create table if not exists public.guild_expeditions (
  id           uuid primary key default gen_random_uuid(),
  guild_id     uuid        not null references public.guilds (id) on delete cascade,
  expedition   text        not null,                       -- id do catálogo (expeditions.ts)
  strategy     text        not null default 'balanced' check (strategy in ('cautious', 'balanced', 'bold')),
  created_by   uuid        references auth.users (id) on delete set null,
  cost         int         not null check (cost >= 0),
  minutes      int         not null check (minutes between 1 and 1440),
  max_party    int         not null check (max_party between 1 and 50),
  status       text        not null default 'active' check (status in ('active', 'done', 'cancelled')),
  created_at   timestamptz not null default now(),
  departs_at   timestamptz not null,                       -- fim do saguão
  ends_at      timestamptz not null,                       -- volta do grupo
  outcome      text        check (outcome in ('triumph', 'success', 'fail')),
  power        int,                                        -- poder do grupo usado no sorteio
  report       jsonb       not null default '[]'::jsonb,   -- relato da viagem
  settled_at   timestamptz
);
create index if not exists guild_expeditions_guild_idx on public.guild_expeditions (guild_id, created_at desc);

create table if not exists public.guild_expedition_members (
  expedition_id  uuid        not null references public.guild_expeditions (id) on delete cascade,
  user_id        uuid        not null references auth.users (id) on delete cascade,
  name           text        not null,
  race           text        not null,
  level          int         not null default 1,
  power          int         not null check (power >= 0),
  joined_at      timestamptz not null default now(),
  claimed_at     timestamptz,
  reward         jsonb,
  primary key (expedition_id, user_id)
);
create index if not exists guild_expedition_members_user_idx on public.guild_expedition_members (user_id);

-- Só o servidor lê e escreve (as telas recebem tudo pela rota /api/guild-expeditions).
alter table public.guild_expeditions        enable row level security;
alter table public.guild_expedition_members enable row level security;
revoke all on public.guild_expeditions, public.guild_expedition_members from anon, authenticated;

-- O jogador já está numa expedição que ainda não voltou?
create or replace function public.f_on_expedition(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.guild_expedition_members m join public.guild_expeditions e on e.id = m.expedition_id
     where m.user_id = p_user and e.status = 'active' and now() < e.ends_at)
$$;

-- Organizar: paga com o tesouro, abre o saguão e já coloca o organizador no grupo.
-- p_lobby_sec = 0 → parte sozinho, na hora. p_announce (opcional) vira um aviso no chat da guilda.
create or replace function public.guild_expedition_start(
  p_user uuid, p_expedition text, p_strategy text, p_cost int, p_minutes int, p_min_level int, p_max_party int,
  p_lobby_sec int, p_max_active int, p_power int, p_announce text
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; g public.guilds; c public.characters; v_id uuid; v_active int;
begin
  if p_cost <= 0 or p_minutes <= 0 or p_lobby_sec < 0 or p_power < 0 then raise exception 'invalid_action'; end if;
  select * into m from public.guild_members where user_id = p_user;
  if not found then raise exception 'not_in_guild'; end if;
  if public.f_guild_rank(m.role) < 1 then raise exception 'no_permission'; end if;
  select * into g from public.guilds where id = m.guild_id for update;
  if g.level < p_min_level then raise exception 'guild_level_low'; end if;
  if g.treasury < p_cost then raise exception 'treasury_low'; end if;
  select count(*) into v_active from public.guild_expeditions where guild_id = g.id and status = 'active';
  if v_active >= p_max_active then raise exception 'expedition_limit'; end if;
  if public.f_on_expedition(p_user) then raise exception 'already_on_expedition'; end if;
  select * into c from public.characters where user_id = p_user;
  if not found then raise exception 'no_character'; end if;

  update public.guilds set treasury = treasury - p_cost where id = g.id;
  insert into public.guild_expeditions (guild_id, expedition, strategy, created_by, cost, minutes, max_party, departs_at, ends_at)
    values (g.id, p_expedition, p_strategy, p_user, p_cost, p_minutes, greatest(1, p_max_party),
            now() + make_interval(secs => p_lobby_sec), now() + make_interval(secs => p_lobby_sec, mins => p_minutes))
    returning id into v_id;
  insert into public.guild_expedition_members (expedition_id, user_id, name, race, level, power)
    values (v_id, p_user, c.name, c.race, c.level, p_power);

  if p_announce is not null and p_lobby_sec > 0 then
    insert into public.chat_messages (channel, user_id, name, tag, title, frame, body)
      values ('guild:' || g.id, p_user, c.name, g.tag, c.equipped_title, c.equipped_frame, left(p_announce, 300));
  end if;
  return v_id;
end;
$$;

-- Entrar no grupo (qualquer membro da guilda, só durante o saguão).
create or replace function public.guild_expedition_join(p_user uuid, p_id uuid, p_power int) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; e public.guild_expeditions; c public.characters; v_count int;
begin
  select * into m from public.guild_members where user_id = p_user;
  if not found then raise exception 'not_in_guild'; end if;
  select * into e from public.guild_expeditions where id = p_id and guild_id = m.guild_id for update;
  if not found then raise exception 'expedition_gone'; end if;
  if e.status <> 'active' or now() >= e.departs_at then raise exception 'expedition_departed'; end if;
  if exists (select 1 from public.guild_expedition_members where expedition_id = p_id and user_id = p_user) then return; end if;
  if public.f_on_expedition(p_user) then raise exception 'already_on_expedition'; end if;
  select count(*) into v_count from public.guild_expedition_members where expedition_id = p_id;
  if v_count >= e.max_party then raise exception 'expedition_full'; end if;
  select * into c from public.characters where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
  insert into public.guild_expedition_members (expedition_id, user_id, name, race, level, power)
    values (p_id, p_user, c.name, c.race, c.level, greatest(0, p_power));
end;
$$;

-- Sair do grupo durante o saguão (o organizador não sai: ele cancela).
create or replace function public.guild_expedition_leave(p_user uuid, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.guild_expeditions;
begin
  select * into e from public.guild_expeditions where id = p_id for update;
  if not found then raise exception 'expedition_gone'; end if;
  if e.status <> 'active' or now() >= e.departs_at then raise exception 'expedition_departed'; end if;
  if e.created_by = p_user then raise exception 'invalid_action'; end if;
  delete from public.guild_expedition_members where expedition_id = p_id and user_id = p_user;
end;
$$;

-- Cancelar durante o saguão: o ouro volta inteiro para o tesouro. Organizador, Capitão ou Vice-Capitão.
create or replace function public.guild_expedition_cancel(p_user uuid, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.guild_members; e public.guild_expeditions;
begin
  select * into m from public.guild_members where user_id = p_user;
  if not found then raise exception 'not_in_guild'; end if;
  perform 1 from public.guilds where id = m.guild_id for update;
  select * into e from public.guild_expeditions where id = p_id and guild_id = m.guild_id for update;
  if not found then raise exception 'expedition_gone'; end if;
  if e.status <> 'active' or now() >= e.departs_at then raise exception 'expedition_departed'; end if;
  if e.created_by is distinct from p_user and public.f_guild_rank(m.role) < 2 then raise exception 'no_permission'; end if;
  update public.guild_expeditions set status = 'cancelled', settled_at = now() where id = p_id;
  update public.guilds set treasury = treasury + e.cost where id = e.guild_id;
end;
$$;

-- Partir agora: o organizador encerra o saguão antes da hora.
create or replace function public.guild_expedition_depart(p_user uuid, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.guild_expeditions;
begin
  select * into e from public.guild_expeditions where id = p_id for update;
  if not found then raise exception 'expedition_gone'; end if;
  if e.created_by is distinct from p_user then raise exception 'no_permission'; end if;
  if e.status <> 'active' or now() >= e.departs_at then raise exception 'expedition_departed'; end if;
  update public.guild_expeditions set departs_at = now(), ends_at = now() + make_interval(mins => e.minutes) where id = p_id;
end;
$$;

-- Fechar a expedição quando o grupo volta: grava o resultado sorteado pelo servidor (uma vez só) e dá XP à guilda.
-- Devolve o resultado que ficou valendo (se outro pedido fechou antes, é o dele).
create or replace function public.guild_expedition_settle(p_id uuid, p_outcome text, p_power int, p_report jsonb, p_guild_xp int) returns text
language plpgsql security definer set search_path = '' as $$
declare e public.guild_expeditions; g public.guilds; v_xp bigint; v_level int;
begin
  select * into e from public.guild_expeditions where id = p_id for update;
  if not found then raise exception 'expedition_gone'; end if;
  if e.status = 'done' then return e.outcome; end if;
  if e.status <> 'active' or now() < e.ends_at then raise exception 'expedition_running'; end if;
  if p_outcome not in ('triumph', 'success', 'fail') then raise exception 'invalid_action'; end if;
  update public.guild_expeditions set status = 'done', outcome = p_outcome, power = p_power, report = coalesce(p_report, '[]'::jsonb), settled_at = now() where id = p_id;

  if p_guild_xp > 0 then
    select * into g from public.guilds where id = e.guild_id for update;
    if g.level < 20 then
      v_xp := g.xp + p_guild_xp; v_level := g.level;
      while v_level < 20 and v_xp >= public.f_guild_xp_next(v_level) loop
        v_xp := v_xp - public.f_guild_xp_next(v_level);
        v_level := v_level + 1;
      end loop;
      if v_level >= 20 then v_xp := 0; end if;
      update public.guilds set xp = v_xp, level = v_level,
        member_limit = greatest(member_limit, public.f_guild_member_limit(v_level)) where id = g.id;
    end if;
  end if;
  return p_outcome;
end;
$$;

-- Resgatar a parte de um participante (valores e itens sorteados pelo servidor). Uma vez só.
-- p_items: [{"item":"pocao_vida","qty":2}, …]. Equipamento sem espaço na bolsa vira ouro (p_fallback_gold de cada um).
create or replace function public.guild_expedition_claim(p_user uuid, p_id uuid, p_xp int, p_gold int, p_items jsonb, p_bag_limit int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.guild_expeditions; pm public.guild_expedition_members; it jsonb; v_kind text; v_used int; v_need int;
  v_extra int := 0; v_given jsonb := '[]'::jsonb; v_ups int; v_reward jsonb;
begin
  if p_xp < 0 or p_gold < 0 then raise exception 'negative_reward'; end if;
  select * into e from public.guild_expeditions where id = p_id;
  if not found then raise exception 'expedition_gone'; end if;
  if e.status <> 'done' then raise exception 'expedition_running'; end if;
  select * into pm from public.guild_expedition_members where expedition_id = p_id and user_id = p_user for update;
  if not found then raise exception 'not_on_expedition'; end if;
  if pm.claimed_at is not null then raise exception 'already_claimed'; end if;

  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    select kind into v_kind from public.items where id = it->>'item';
    if v_kind is null then continue; end if;
    select count(*) into v_used from public.inventory where user_id = p_user and not equipped;
    v_need := case when v_kind = 'consumable' and exists (select 1 from public.inventory where user_id = p_user and item_id = it->>'item') then 0 else 1 end;
    if v_used + v_need > p_bag_limit then
      v_extra := v_extra + coalesce((it->>'gold')::int, 0);
      v_given := v_given || jsonb_build_object('item', it->>'item', 'qty', coalesce((it->>'qty')::int, 1), 'sold', coalesce((it->>'gold')::int, 0));
    else
      perform public.give_item(p_user, it->>'item', coalesce((it->>'qty')::int, 1));
      v_given := v_given || jsonb_build_object('item', it->>'item', 'qty', coalesce((it->>'qty')::int, 1));
    end if;
  end loop;

  v_ups := public.grant_rewards(p_user, p_xp, p_gold + v_extra, null, 'guild_expedition', 'gexp:' || p_id || ':' || p_user);
  v_reward := jsonb_build_object('xp', p_xp, 'gold', p_gold + v_extra, 'items', v_given, 'levelUps', v_ups);
  update public.guild_expedition_members set claimed_at = now(), reward = v_reward where expedition_id = p_id and user_id = p_user;
  return v_reward;
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'f_on_expedition(uuid)',
    'guild_expedition_start(uuid,text,text,int,int,int,int,int,int,int,text)',
    'guild_expedition_join(uuid,uuid,int)', 'guild_expedition_leave(uuid,uuid)', 'guild_expedition_cancel(uuid,uuid)',
    'guild_expedition_depart(uuid,uuid)', 'guild_expedition_settle(uuid,text,int,jsonb,int)',
    'guild_expedition_claim(uuid,uuid,int,int,jsonb,int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0047_class_sets.sql
-- 0047: conjuntos de classe (src/lib/game/classSets.ts).
-- Para cada raça, 2 estilos de jogo em 3 níveis (12, 22 e 32): 30 conjuntos de 5 peças
-- (arma, elmo, armadura, botas e acessório) = 150 itens novos, todos à venda no Ferreiro.
-- Os bônus de conjunto (2, 3 e 5 peças) ficam no código (sets.ts), não no banco.
-- Upsert: seguro rodar mais de uma vez.
insert into public.items (id, name, kind, rarity, data) values
  ('espada_leao_rubro', 'Espada do Leão Rubro', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":3,"image":"/assets/items/sets/espada_leao_rubro.webp"}'),
  ('elmo_leao_rubro', 'Elmo do Leão Rubro', 'armor', 'rare', '{"slot":"helmet","def":3,"str":1,"image":"/assets/items/sets/elmo_leao_rubro.webp"}'),
  ('couraca_leao_rubro', 'Couraça do Leão Rubro', 'armor', 'rare', '{"slot":"armor","def":6,"str":2,"image":"/assets/items/sets/couraca_leao_rubro.webp"}'),
  ('botas_leao_rubro', 'Botas do Leão Rubro', 'armor', 'rare', '{"slot":"boots","def":3,"dex":1,"image":"/assets/items/sets/botas_leao_rubro.webp"}'),
  ('brasao_leao_rubro', 'Brasão do Leão Rubro', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"dex":1,"image":"/assets/items/sets/brasao_leao_rubro.webp"}'),
  ('espada_coroa_solar', 'Espada da Coroa Solar', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":5,"image":"/assets/items/sets/espada_coroa_solar.webp"}'),
  ('elmo_coroa_solar', 'Elmo da Coroa Solar', 'armor', 'epic', '{"slot":"helmet","def":5,"str":2,"image":"/assets/items/sets/elmo_coroa_solar.webp"}'),
  ('couraca_coroa_solar', 'Couraça da Coroa Solar', 'armor', 'epic', '{"slot":"armor","def":10,"str":3,"image":"/assets/items/sets/couraca_coroa_solar.webp"}'),
  ('botas_coroa_solar', 'Botas da Coroa Solar', 'armor', 'epic', '{"slot":"boots","def":5,"dex":2,"image":"/assets/items/sets/botas_coroa_solar.webp"}'),
  ('brasao_coroa_solar', 'Brasão da Coroa Solar', 'accessory', 'epic', '{"slot":"accessory","str":5,"atk":3,"dex":2,"image":"/assets/items/sets/brasao_coroa_solar.webp"}'),
  ('espada_imperador_dourado', 'Espada do Imperador Dourado', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":7,"image":"/assets/items/sets/espada_imperador_dourado.webp"}'),
  ('elmo_imperador_dourado', 'Elmo do Imperador Dourado', 'armor', 'legendary', '{"slot":"helmet","def":7,"str":2,"image":"/assets/items/sets/elmo_imperador_dourado.webp"}'),
  ('couraca_imperador_dourado', 'Couraça do Imperador Dourado', 'armor', 'legendary', '{"slot":"armor","def":14,"str":5,"image":"/assets/items/sets/couraca_imperador_dourado.webp"}'),
  ('botas_imperador_dourado', 'Botas do Imperador Dourado', 'armor', 'legendary', '{"slot":"boots","def":7,"dex":2,"image":"/assets/items/sets/botas_imperador_dourado.webp"}'),
  ('brasao_imperador_dourado', 'Brasão do Imperador Dourado', 'accessory', 'legendary', '{"slot":"accessory","str":7,"atk":5,"dex":2,"image":"/assets/items/sets/brasao_imperador_dourado.webp"}'),
  ('gladio_guarda_prateada', 'Gládio da Guarda Prateada', 'weapon', 'rare', '{"slot":"weapon","atk":10,"dex":2,"con":1,"image":"/assets/items/sets/gladio_guarda_prateada.webp"}'),
  ('elmo_guarda_prateada', 'Elmo da Guarda Prateada', 'armor', 'rare', '{"slot":"helmet","def":4,"con":1,"image":"/assets/items/sets/elmo_guarda_prateada.webp"}'),
  ('couraca_guarda_prateada', 'Couraça da Guarda Prateada', 'armor', 'rare', '{"slot":"armor","def":8,"con":2,"image":"/assets/items/sets/couraca_guarda_prateada.webp"}'),
  ('botas_guarda_prateada', 'Botas da Guarda Prateada', 'armor', 'rare', '{"slot":"boots","def":4,"dex":1,"image":"/assets/items/sets/botas_guarda_prateada.webp"}'),
  ('medalhao_guarda_prateada', 'Medalhão da Guarda Prateada', 'accessory', 'rare', '{"slot":"accessory","con":4,"def":2,"image":"/assets/items/sets/medalhao_guarda_prateada.webp"}'),
  ('gladio_juramento_sagrado', 'Gládio do Juramento Sagrado', 'weapon', 'epic', '{"slot":"weapon","atk":17,"dex":3,"con":2,"image":"/assets/items/sets/gladio_juramento_sagrado.webp"}'),
  ('elmo_juramento_sagrado', 'Elmo do Juramento Sagrado', 'armor', 'epic', '{"slot":"helmet","def":7,"con":2,"image":"/assets/items/sets/elmo_juramento_sagrado.webp"}'),
  ('couraca_juramento_sagrado', 'Couraça do Juramento Sagrado', 'armor', 'epic', '{"slot":"armor","def":13,"con":3,"image":"/assets/items/sets/couraca_juramento_sagrado.webp"}'),
  ('botas_juramento_sagrado', 'Botas do Juramento Sagrado', 'armor', 'epic', '{"slot":"boots","def":7,"dex":2,"image":"/assets/items/sets/botas_juramento_sagrado.webp"}'),
  ('medalhao_juramento_sagrado', 'Medalhão do Juramento Sagrado', 'accessory', 'epic', '{"slot":"accessory","con":7,"def":3,"image":"/assets/items/sets/medalhao_juramento_sagrado.webp"}'),
  ('gladio_paladino_eterno', 'Gládio do Paladino Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":24,"dex":5,"con":2,"image":"/assets/items/sets/gladio_paladino_eterno.webp"}'),
  ('elmo_paladino_eterno', 'Elmo do Paladino Eterno', 'armor', 'legendary', '{"slot":"helmet","def":9,"con":2,"image":"/assets/items/sets/elmo_paladino_eterno.webp"}'),
  ('couraca_paladino_eterno', 'Couraça do Paladino Eterno', 'armor', 'legendary', '{"slot":"armor","def":19,"con":5,"image":"/assets/items/sets/couraca_paladino_eterno.webp"}'),
  ('botas_paladino_eterno', 'Botas do Paladino Eterno', 'armor', 'legendary', '{"slot":"boots","def":9,"dex":2,"image":"/assets/items/sets/botas_paladino_eterno.webp"}'),
  ('medalhao_paladino_eterno', 'Medalhão do Paladino Eterno', 'accessory', 'legendary', '{"slot":"accessory","con":9,"def":5,"image":"/assets/items/sets/medalhao_paladino_eterno.webp"}'),
  ('arco_falcao_verde', 'Arco do Falcão Verde', 'weapon', 'rare', '{"slot":"weapon","atk":11,"dex":3,"image":"/assets/items/sets/arco_falcao_verde.webp"}'),
  ('capuz_falcao_verde', 'Capuz do Falcão Verde', 'armor', 'rare', '{"slot":"helmet","def":2,"dex":2,"image":"/assets/items/sets/capuz_falcao_verde.webp"}'),
  ('gibao_falcao_verde', 'Gibão do Falcão Verde', 'armor', 'rare', '{"slot":"armor","def":4,"dex":3,"image":"/assets/items/sets/gibao_falcao_verde.webp"}'),
  ('botas_falcao_verde', 'Botas do Falcão Verde', 'armor', 'rare', '{"slot":"boots","def":2,"dex":2,"image":"/assets/items/sets/botas_falcao_verde.webp"}'),
  ('anel_falcao_verde', 'Anel do Falcão Verde', 'accessory', 'rare', '{"slot":"accessory","dex":4,"atk":2,"image":"/assets/items/sets/anel_falcao_verde.webp"}'),
  ('arco_luar_prateado', 'Arco do Luar Prateado', 'weapon', 'epic', '{"slot":"weapon","atk":18,"dex":5,"image":"/assets/items/sets/arco_luar_prateado.webp"}'),
  ('capuz_luar_prateado', 'Capuz do Luar Prateado', 'armor', 'epic', '{"slot":"helmet","def":3,"dex":3,"image":"/assets/items/sets/capuz_luar_prateado.webp"}'),
  ('gibao_luar_prateado', 'Gibão do Luar Prateado', 'armor', 'epic', '{"slot":"armor","def":7,"dex":5,"image":"/assets/items/sets/gibao_luar_prateado.webp"}'),
  ('botas_luar_prateado', 'Botas do Luar Prateado', 'armor', 'epic', '{"slot":"boots","def":3,"dex":3,"image":"/assets/items/sets/botas_luar_prateado.webp"}'),
  ('anel_luar_prateado', 'Anel do Luar Prateado', 'accessory', 'epic', '{"slot":"accessory","dex":7,"atk":3,"image":"/assets/items/sets/anel_luar_prateado.webp"}'),
  ('arco_estrela_cadente', 'Arco da Estrela Cadente', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"dex":7,"image":"/assets/items/sets/arco_estrela_cadente.webp"}'),
  ('capuz_estrela_cadente', 'Capuz da Estrela Cadente', 'armor', 'legendary', '{"slot":"helmet","def":5,"dex":5,"image":"/assets/items/sets/capuz_estrela_cadente.webp"}'),
  ('gibao_estrela_cadente', 'Gibão da Estrela Cadente', 'armor', 'legendary', '{"slot":"armor","def":9,"dex":7,"image":"/assets/items/sets/gibao_estrela_cadente.webp"}'),
  ('botas_estrela_cadente', 'Botas da Estrela Cadente', 'armor', 'legendary', '{"slot":"boots","def":5,"dex":5,"image":"/assets/items/sets/botas_estrela_cadente.webp"}'),
  ('anel_estrela_cadente', 'Anel da Estrela Cadente', 'accessory', 'legendary', '{"slot":"accessory","dex":9,"atk":5,"image":"/assets/items/sets/anel_estrela_cadente.webp"}'),
  ('arco_bosque_antigo', 'Arco do Bosque Antigo', 'weapon', 'rare', '{"slot":"weapon","atk":10,"dex":2,"intel":2,"image":"/assets/items/sets/arco_bosque_antigo.webp"}'),
  ('tiara_bosque_antigo', 'Tiara do Bosque Antigo', 'armor', 'rare', '{"slot":"helmet","def":2,"intel":2,"dex":1,"image":"/assets/items/sets/tiara_bosque_antigo.webp"}'),
  ('manto_bosque_antigo', 'Manto do Bosque Antigo', 'armor', 'rare', '{"slot":"armor","def":5,"dex":1,"intel":2,"con":1,"image":"/assets/items/sets/manto_bosque_antigo.webp"}'),
  ('sandalias_bosque_antigo', 'Sandálias do Bosque Antigo', 'armor', 'rare', '{"slot":"boots","def":2,"dex":1,"con":1,"image":"/assets/items/sets/sandalias_bosque_antigo.webp"}'),
  ('pingente_bosque_antigo', 'Pingente do Bosque Antigo', 'accessory', 'rare', '{"slot":"accessory","dex":2,"intel":3,"con":2,"image":"/assets/items/sets/pingente_bosque_antigo.webp"}'),
  ('arco_raiz_sagrada', 'Arco da Raiz Sagrada', 'weapon', 'epic', '{"slot":"weapon","atk":17,"dex":3,"intel":3,"image":"/assets/items/sets/arco_raiz_sagrada.webp"}'),
  ('tiara_raiz_sagrada', 'Tiara da Raiz Sagrada', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":3,"dex":2,"image":"/assets/items/sets/tiara_raiz_sagrada.webp"}'),
  ('manto_raiz_sagrada', 'Manto da Raiz Sagrada', 'armor', 'epic', '{"slot":"armor","def":8,"dex":2,"intel":3,"con":2,"image":"/assets/items/sets/manto_raiz_sagrada.webp"}'),
  ('sandalias_raiz_sagrada', 'Sandálias da Raiz Sagrada', 'armor', 'epic', '{"slot":"boots","def":3,"dex":2,"con":2,"image":"/assets/items/sets/sandalias_raiz_sagrada.webp"}'),
  ('pingente_raiz_sagrada', 'Pingente da Raiz Sagrada', 'accessory', 'epic', '{"slot":"accessory","dex":3,"intel":5,"con":3,"image":"/assets/items/sets/pingente_raiz_sagrada.webp"}'),
  ('arco_arvore_mae', 'Arco da Árvore-Mãe', 'weapon', 'legendary', '{"slot":"weapon","atk":24,"dex":5,"intel":5,"image":"/assets/items/sets/arco_arvore_mae.webp"}'),
  ('tiara_arvore_mae', 'Tiara da Árvore-Mãe', 'armor', 'legendary', '{"slot":"helmet","def":5,"intel":5,"dex":2,"image":"/assets/items/sets/tiara_arvore_mae.webp"}'),
  ('manto_arvore_mae', 'Manto da Árvore-Mãe', 'armor', 'legendary', '{"slot":"armor","def":12,"dex":2,"intel":5,"con":2,"image":"/assets/items/sets/manto_arvore_mae.webp"}'),
  ('sandalias_arvore_mae', 'Sandálias da Árvore-Mãe', 'armor', 'legendary', '{"slot":"boots","def":5,"dex":2,"con":2,"image":"/assets/items/sets/sandalias_arvore_mae.webp"}'),
  ('pingente_arvore_mae', 'Pingente da Árvore-Mãe', 'accessory', 'legendary', '{"slot":"accessory","dex":5,"intel":7,"con":5,"image":"/assets/items/sets/pingente_arvore_mae.webp"}'),
  ('martelo_bigorna_rubra', 'Martelo da Bigorna Rubra', 'weapon', 'rare', '{"slot":"weapon","atk":12,"str":3,"image":"/assets/items/sets/martelo_bigorna_rubra.webp"}'),
  ('elmo_bigorna_rubra', 'Elmo da Bigorna Rubra', 'armor', 'rare', '{"slot":"helmet","def":4,"str":1,"image":"/assets/items/sets/elmo_bigorna_rubra.webp"}'),
  ('peitoral_bigorna_rubra', 'Peitoral da Bigorna Rubra', 'armor', 'rare', '{"slot":"armor","def":8,"str":2,"image":"/assets/items/sets/peitoral_bigorna_rubra.webp"}'),
  ('grevas_bigorna_rubra', 'Grevas da Bigorna Rubra', 'armor', 'rare', '{"slot":"boots","def":3,"str":1,"image":"/assets/items/sets/grevas_bigorna_rubra.webp"}'),
  ('runa_bigorna_rubra', 'Runa da Bigorna Rubra', 'accessory', 'rare', '{"slot":"accessory","str":3,"atk":2,"con":1,"image":"/assets/items/sets/runa_bigorna_rubra.webp"}'),
  ('martelo_forja_profunda', 'Martelo da Forja Profunda', 'weapon', 'epic', '{"slot":"weapon","atk":20,"str":5,"image":"/assets/items/sets/martelo_forja_profunda.webp"}'),
  ('elmo_forja_profunda', 'Elmo da Forja Profunda', 'armor', 'epic', '{"slot":"helmet","def":7,"str":2,"image":"/assets/items/sets/elmo_forja_profunda.webp"}'),
  ('peitoral_forja_profunda', 'Peitoral da Forja Profunda', 'armor', 'epic', '{"slot":"armor","def":13,"str":3,"image":"/assets/items/sets/peitoral_forja_profunda.webp"}'),
  ('grevas_forja_profunda', 'Grevas da Forja Profunda', 'armor', 'epic', '{"slot":"boots","def":5,"str":2,"image":"/assets/items/sets/grevas_forja_profunda.webp"}'),
  ('runa_forja_profunda', 'Runa da Forja Profunda', 'accessory', 'epic', '{"slot":"accessory","str":5,"atk":3,"con":2,"image":"/assets/items/sets/runa_forja_profunda.webp"}'),
  ('martelo_magma_eterno', 'Martelo do Magma Eterno', 'weapon', 'legendary', '{"slot":"weapon","atk":28,"str":7,"image":"/assets/items/sets/martelo_magma_eterno.webp"}'),
  ('elmo_magma_eterno', 'Elmo do Magma Eterno', 'armor', 'legendary', '{"slot":"helmet","def":9,"str":2,"image":"/assets/items/sets/elmo_magma_eterno.webp"}'),
  ('peitoral_magma_eterno', 'Peitoral do Magma Eterno', 'armor', 'legendary', '{"slot":"armor","def":19,"str":5,"image":"/assets/items/sets/peitoral_magma_eterno.webp"}'),
  ('grevas_magma_eterno', 'Grevas do Magma Eterno', 'armor', 'legendary', '{"slot":"boots","def":7,"str":2,"image":"/assets/items/sets/grevas_magma_eterno.webp"}'),
  ('runa_magma_eterno', 'Runa do Magma Eterno', 'accessory', 'legendary', '{"slot":"accessory","str":7,"atk":5,"con":2,"image":"/assets/items/sets/runa_magma_eterno.webp"}'),
  ('machado_rocha_viva', 'Machado da Rocha Viva', 'weapon', 'rare', '{"slot":"weapon","atk":11,"con":2,"str":1,"image":"/assets/items/sets/machado_rocha_viva.webp"}'),
  ('elmo_rocha_viva', 'Elmo da Rocha Viva', 'armor', 'rare', '{"slot":"helmet","def":5,"con":1,"image":"/assets/items/sets/elmo_rocha_viva.webp"}'),
  ('armadura_rocha_viva', 'Armadura da Rocha Viva', 'armor', 'rare', '{"slot":"armor","def":10,"con":2,"image":"/assets/items/sets/armadura_rocha_viva.webp"}'),
  ('grevas_rocha_viva', 'Grevas da Rocha Viva', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/sets/grevas_rocha_viva.webp"}'),
  ('amuleto_rocha_viva', 'Amuleto da Rocha Viva', 'accessory', 'rare', '{"slot":"accessory","con":5,"def":2,"image":"/assets/items/sets/amuleto_rocha_viva.webp"}'),
  ('machado_granito_runico', 'Machado do Granito Rúnico', 'weapon', 'epic', '{"slot":"weapon","atk":18,"con":3,"str":2,"image":"/assets/items/sets/machado_granito_runico.webp"}'),
  ('elmo_granito_runico', 'Elmo do Granito Rúnico', 'armor', 'epic', '{"slot":"helmet","def":8,"con":2,"image":"/assets/items/sets/elmo_granito_runico.webp"}'),
  ('armadura_granito_runico', 'Armadura do Granito Rúnico', 'armor', 'epic', '{"slot":"armor","def":17,"con":3,"image":"/assets/items/sets/armadura_granito_runico.webp"}'),
  ('grevas_granito_runico', 'Grevas do Granito Rúnico', 'armor', 'epic', '{"slot":"boots","def":7,"con":2,"image":"/assets/items/sets/grevas_granito_runico.webp"}'),
  ('amuleto_granito_runico', 'Amuleto do Granito Rúnico', 'accessory', 'epic', '{"slot":"accessory","con":8,"def":3,"image":"/assets/items/sets/amuleto_granito_runico.webp"}'),
  ('machado_trono_de_pedra', 'Machado do Trono de Pedra', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"con":5,"str":2,"image":"/assets/items/sets/machado_trono_de_pedra.webp"}'),
  ('elmo_trono_de_pedra', 'Elmo do Trono de Pedra', 'armor', 'legendary', '{"slot":"helmet","def":12,"con":2,"image":"/assets/items/sets/elmo_trono_de_pedra.webp"}'),
  ('armadura_trono_de_pedra', 'Armadura do Trono de Pedra', 'armor', 'legendary', '{"slot":"armor","def":24,"con":5,"image":"/assets/items/sets/armadura_trono_de_pedra.webp"}'),
  ('grevas_trono_de_pedra', 'Grevas do Trono de Pedra', 'armor', 'legendary', '{"slot":"boots","def":9,"con":2,"image":"/assets/items/sets/grevas_trono_de_pedra.webp"}'),
  ('amuleto_trono_de_pedra', 'Amuleto do Trono de Pedra', 'accessory', 'legendary', '{"slot":"accessory","con":12,"def":5,"image":"/assets/items/sets/amuleto_trono_de_pedra.webp"}'),
  ('machado_lobo_sangrento', 'Machado do Lobo Sangrento', 'weapon', 'rare', '{"slot":"weapon","atk":13,"str":3,"image":"/assets/items/sets/machado_lobo_sangrento.webp"}'),
  ('mascara_lobo_sangrento', 'Máscara do Lobo Sangrento', 'armor', 'rare', '{"slot":"helmet","def":3,"str":2,"image":"/assets/items/sets/mascara_lobo_sangrento.webp"}'),
  ('couraca_lobo_sangrento', 'Couraça do Lobo Sangrento', 'armor', 'rare', '{"slot":"armor","def":7,"str":2,"image":"/assets/items/sets/couraca_lobo_sangrento.webp"}'),
  ('grevas_lobo_sangrento', 'Grevas do Lobo Sangrento', 'armor', 'rare', '{"slot":"boots","def":3,"str":1,"dex":1,"image":"/assets/items/sets/grevas_lobo_sangrento.webp"}'),
  ('colar_lobo_sangrento', 'Colar do Lobo Sangrento', 'accessory', 'rare', '{"slot":"accessory","str":4,"atk":3,"image":"/assets/items/sets/colar_lobo_sangrento.webp"}'),
  ('machado_furia_tribal', 'Machado da Fúria Tribal', 'weapon', 'epic', '{"slot":"weapon","atk":21,"str":5,"image":"/assets/items/sets/machado_furia_tribal.webp"}'),
  ('mascara_furia_tribal', 'Máscara da Fúria Tribal', 'armor', 'epic', '{"slot":"helmet","def":5,"str":3,"image":"/assets/items/sets/mascara_furia_tribal.webp"}'),
  ('couraca_furia_tribal', 'Couraça da Fúria Tribal', 'armor', 'epic', '{"slot":"armor","def":12,"str":3,"image":"/assets/items/sets/couraca_furia_tribal.webp"}'),
  ('grevas_furia_tribal', 'Grevas da Fúria Tribal', 'armor', 'epic', '{"slot":"boots","def":5,"str":2,"dex":2,"image":"/assets/items/sets/grevas_furia_tribal.webp"}'),
  ('colar_furia_tribal', 'Colar da Fúria Tribal', 'accessory', 'epic', '{"slot":"accessory","str":7,"atk":5,"image":"/assets/items/sets/colar_furia_tribal.webp"}'),
  ('machado_senhor_da_guerra', 'Machado do Senhor da Guerra', 'weapon', 'legendary', '{"slot":"weapon","atk":31,"str":7,"image":"/assets/items/sets/machado_senhor_da_guerra.webp"}'),
  ('mascara_senhor_da_guerra', 'Máscara do Senhor da Guerra', 'armor', 'legendary', '{"slot":"helmet","def":7,"str":5,"image":"/assets/items/sets/mascara_senhor_da_guerra.webp"}'),
  ('couraca_senhor_da_guerra', 'Couraça do Senhor da Guerra', 'armor', 'legendary', '{"slot":"armor","def":16,"str":5,"image":"/assets/items/sets/couraca_senhor_da_guerra.webp"}'),
  ('grevas_senhor_da_guerra', 'Grevas do Senhor da Guerra', 'armor', 'legendary', '{"slot":"boots","def":7,"str":2,"dex":2,"image":"/assets/items/sets/grevas_senhor_da_guerra.webp"}'),
  ('colar_senhor_da_guerra', 'Colar do Senhor da Guerra', 'accessory', 'legendary', '{"slot":"accessory","str":9,"atk":7,"image":"/assets/items/sets/colar_senhor_da_guerra.webp"}'),
  ('machado_duplo_urso_ancestral', 'Machado Duplo do Urso Ancestral', 'weapon', 'rare', '{"slot":"weapon","atk":11,"str":2,"con":2,"image":"/assets/items/sets/machado_duplo_urso_ancestral.webp"}'),
  ('elmo_urso_ancestral', 'Elmo do Urso Ancestral', 'armor', 'rare', '{"slot":"helmet","def":4,"con":2,"image":"/assets/items/sets/elmo_urso_ancestral.webp"}'),
  ('armadura_urso_ancestral', 'Armadura do Urso Ancestral', 'armor', 'rare', '{"slot":"armor","def":9,"con":3,"image":"/assets/items/sets/armadura_urso_ancestral.webp"}'),
  ('botas_urso_ancestral', 'Botas do Urso Ancestral', 'armor', 'rare', '{"slot":"boots","def":4,"con":1,"image":"/assets/items/sets/botas_urso_ancestral.webp"}'),
  ('totem_urso_ancestral', 'Totem do Urso Ancestral', 'accessory', 'rare', '{"slot":"accessory","con":4,"str":2,"def":1,"image":"/assets/items/sets/totem_urso_ancestral.webp"}'),
  ('machado_duplo_totem_espiritual', 'Machado Duplo do Totem Espiritual', 'weapon', 'epic', '{"slot":"weapon","atk":18,"str":3,"con":3,"image":"/assets/items/sets/machado_duplo_totem_espiritual.webp"}'),
  ('elmo_totem_espiritual', 'Elmo do Totem Espiritual', 'armor', 'epic', '{"slot":"helmet","def":7,"con":3,"image":"/assets/items/sets/elmo_totem_espiritual.webp"}'),
  ('armadura_totem_espiritual', 'Armadura do Totem Espiritual', 'armor', 'epic', '{"slot":"armor","def":15,"con":5,"image":"/assets/items/sets/armadura_totem_espiritual.webp"}'),
  ('botas_totem_espiritual', 'Botas do Totem Espiritual', 'armor', 'epic', '{"slot":"boots","def":7,"con":2,"image":"/assets/items/sets/botas_totem_espiritual.webp"}'),
  ('totem_totem_espiritual', 'Totem do Totem Espiritual', 'accessory', 'epic', '{"slot":"accessory","con":7,"str":3,"def":2,"image":"/assets/items/sets/totem_totem_espiritual.webp"}'),
  ('machado_duplo_mamute_lendario', 'Machado Duplo do Mamute Lendário', 'weapon', 'legendary', '{"slot":"weapon","atk":26,"str":5,"con":5,"image":"/assets/items/sets/machado_duplo_mamute_lendario.webp"}'),
  ('elmo_mamute_lendario', 'Elmo do Mamute Lendário', 'armor', 'legendary', '{"slot":"helmet","def":9,"con":5,"image":"/assets/items/sets/elmo_mamute_lendario.webp"}'),
  ('armadura_mamute_lendario', 'Armadura do Mamute Lendário', 'armor', 'legendary', '{"slot":"armor","def":21,"con":7,"image":"/assets/items/sets/armadura_mamute_lendario.webp"}'),
  ('botas_mamute_lendario', 'Botas do Mamute Lendário', 'armor', 'legendary', '{"slot":"boots","def":9,"con":2,"image":"/assets/items/sets/botas_mamute_lendario.webp"}'),
  ('totem_mamute_lendario', 'Totem do Mamute Lendário', 'accessory', 'legendary', '{"slot":"accessory","con":9,"str":5,"def":2,"image":"/assets/items/sets/totem_mamute_lendario.webp"}'),
  ('cajado_cristal_arcano', 'Cajado do Cristal Arcano', 'weapon', 'rare', '{"slot":"weapon","atk":4,"intel":7,"image":"/assets/items/sets/cajado_cristal_arcano.webp"}'),
  ('diadema_cristal_arcano', 'Diadema do Cristal Arcano', 'armor', 'rare', '{"slot":"helmet","def":2,"intel":3,"image":"/assets/items/sets/diadema_cristal_arcano.webp"}'),
  ('manto_cristal_arcano', 'Manto do Cristal Arcano', 'armor', 'rare', '{"slot":"armor","def":4,"intel":4,"image":"/assets/items/sets/manto_cristal_arcano.webp"}'),
  ('sapatilhas_cristal_arcano', 'Sapatilhas do Cristal Arcano', 'armor', 'rare', '{"slot":"boots","def":2,"intel":2,"image":"/assets/items/sets/sapatilhas_cristal_arcano.webp"}'),
  ('orbe_cristal_arcano', 'Orbe do Cristal Arcano', 'accessory', 'rare', '{"slot":"accessory","intel":6,"def":1,"image":"/assets/items/sets/orbe_cristal_arcano.webp"}'),
  ('cajado_veu_astral', 'Cajado do Véu Astral', 'weapon', 'epic', '{"slot":"weapon","atk":7,"intel":12,"image":"/assets/items/sets/cajado_veu_astral.webp"}'),
  ('diadema_veu_astral', 'Diadema do Véu Astral', 'armor', 'epic', '{"slot":"helmet","def":3,"intel":5,"image":"/assets/items/sets/diadema_veu_astral.webp"}'),
  ('manto_veu_astral', 'Manto do Véu Astral', 'armor', 'epic', '{"slot":"armor","def":7,"intel":7,"image":"/assets/items/sets/manto_veu_astral.webp"}'),
  ('sapatilhas_veu_astral', 'Sapatilhas do Véu Astral', 'armor', 'epic', '{"slot":"boots","def":3,"intel":3,"image":"/assets/items/sets/sapatilhas_veu_astral.webp"}'),
  ('orbe_veu_astral', 'Orbe do Véu Astral', 'accessory', 'epic', '{"slot":"accessory","intel":10,"def":2,"image":"/assets/items/sets/orbe_veu_astral.webp"}'),
  ('cajado_supernova', 'Cajado da Supernova', 'weapon', 'legendary', '{"slot":"weapon","atk":9,"intel":16,"image":"/assets/items/sets/cajado_supernova.webp"}'),
  ('diadema_supernova', 'Diadema da Supernova', 'armor', 'legendary', '{"slot":"helmet","def":5,"intel":7,"image":"/assets/items/sets/diadema_supernova.webp"}'),
  ('manto_supernova', 'Manto da Supernova', 'armor', 'legendary', '{"slot":"armor","def":9,"intel":9,"image":"/assets/items/sets/manto_supernova.webp"}'),
  ('sapatilhas_supernova', 'Sapatilhas da Supernova', 'armor', 'legendary', '{"slot":"boots","def":5,"intel":5,"image":"/assets/items/sets/sapatilhas_supernova.webp"}'),
  ('orbe_supernova', 'Orbe da Supernova', 'accessory', 'legendary', '{"slot":"accessory","intel":14,"def":2,"image":"/assets/items/sets/orbe_supernova.webp"}'),
  ('tridente_mare_runica', 'Tridente da Maré Rúnica', 'weapon', 'rare', '{"slot":"weapon","atk":8,"intel":5,"con":1,"image":"/assets/items/sets/tridente_mare_runica.webp"}'),
  ('coroa_mare_runica', 'Coroa da Maré Rúnica', 'armor', 'rare', '{"slot":"helmet","def":3,"intel":1,"con":1,"image":"/assets/items/sets/coroa_mare_runica.webp"}'),
  ('vestes_mare_runica', 'Vestes da Maré Rúnica', 'armor', 'rare', '{"slot":"armor","def":6,"intel":2,"con":2,"image":"/assets/items/sets/vestes_mare_runica.webp"}'),
  ('botas_mare_runica', 'Botas da Maré Rúnica', 'armor', 'rare', '{"slot":"boots","def":3,"con":1,"image":"/assets/items/sets/botas_mare_runica.webp"}'),
  ('talisma_mare_runica', 'Talismã da Maré Rúnica', 'accessory', 'rare', '{"slot":"accessory","intel":3,"con":3,"def":2,"image":"/assets/items/sets/talisma_mare_runica.webp"}'),
  ('tridente_tempestade_eterea', 'Tridente da Tempestade Etérea', 'weapon', 'epic', '{"slot":"weapon","atk":13,"intel":8,"con":2,"image":"/assets/items/sets/tridente_tempestade_eterea.webp"}'),
  ('coroa_tempestade_eterea', 'Coroa da Tempestade Etérea', 'armor', 'epic', '{"slot":"helmet","def":5,"intel":2,"con":2,"image":"/assets/items/sets/coroa_tempestade_eterea.webp"}'),
  ('vestes_tempestade_eterea', 'Vestes da Tempestade Etérea', 'armor', 'epic', '{"slot":"armor","def":10,"intel":3,"con":3,"image":"/assets/items/sets/vestes_tempestade_eterea.webp"}'),
  ('botas_tempestade_eterea', 'Botas da Tempestade Etérea', 'armor', 'epic', '{"slot":"boots","def":5,"con":2,"image":"/assets/items/sets/botas_tempestade_eterea.webp"}'),
  ('talisma_tempestade_eterea', 'Talismã da Tempestade Etérea', 'accessory', 'epic', '{"slot":"accessory","intel":5,"con":5,"def":3,"image":"/assets/items/sets/talisma_tempestade_eterea.webp"}'),
  ('tridente_leviata_celeste', 'Tridente do Leviatã Celeste', 'weapon', 'legendary', '{"slot":"weapon","atk":19,"intel":12,"con":2,"image":"/assets/items/sets/tridente_leviata_celeste.webp"}'),
  ('coroa_leviata_celeste', 'Coroa do Leviatã Celeste', 'armor', 'legendary', '{"slot":"helmet","def":7,"intel":2,"con":2,"image":"/assets/items/sets/coroa_leviata_celeste.webp"}'),
  ('vestes_leviata_celeste', 'Vestes do Leviatã Celeste', 'armor', 'legendary', '{"slot":"armor","def":14,"intel":5,"con":5,"image":"/assets/items/sets/vestes_leviata_celeste.webp"}'),
  ('botas_leviata_celeste', 'Botas do Leviatã Celeste', 'armor', 'legendary', '{"slot":"boots","def":7,"con":2,"image":"/assets/items/sets/botas_leviata_celeste.webp"}'),
  ('talisma_leviata_celeste', 'Talismã do Leviatã Celeste', 'accessory', 'legendary', '{"slot":"accessory","intel":7,"con":7,"def":5,"image":"/assets/items/sets/talisma_leviata_celeste.webp"}')
on conflict (id) do update set name = excluded.name, kind = excluded.kind, rarity = excluded.rarity, data = excluded.data;

-- >>> 0048_class_sets_art_v2.sql
-- 0048: nova arte dos 150 itens de conjunto de classe (0047).
-- Só troca data.image para /assets/items/sets/<id>-v2.webp (o sufixo novo fura o cache
-- do navegador/CDN). Stats, preços, nomes e ids continuam iguais.
-- Idempotente: só altera linhas que ainda apontam para o arquivo antigo.
update public.items
   set data = jsonb_set(data, '{image}', to_jsonb('/assets/items/sets/' || id || '-v2.webp'))
 where data->>'image' = '/assets/items/sets/' || id || '.webp';

-- >>> 0049_pvp_season_vitals_alchemy.sql
-- 0049 — Temporada do ranking PvP, mana/stamina persistentes e Alquimia.
--
-- 1) Ranking PvP por temporada de 14 dias (mesmo calendário da Temporada do ranking: weekly.ts).
--    O rating de cada herói vale só na temporada gravada em pvp_season. Na primeira luta de uma
--    temporada nova, o resultado antigo vai para pvp_season_results e o rating volta a 1000.
--    Sem tarefa agendada: a virada acontece "preguiçosamente" (pvp_rollover). Quem não luta
--    na temporada nova continua com o registro antigo no personagem, e o app trata como 1000.
-- 2) Mana (mp) e stamina (sp) ficam gravadas como a vida: o que se gasta numa luta continua gasto
--    na próxima. Regeneram com o tempo (calculado no app, src/lib/game/vitals.ts). null = cheia.
--    O máximo depende de equipamento (calculado no app), então o banco só garante >= 0.
-- 3) Alquimia (1..5): eficiência das poções. null = nível 1.
--
-- Todas as colunas novas aceitam null porque a troca de herói guarda/restaura a linha inteira
-- (to_jsonb / jsonb_populate_record, 0015): heróis guardados antes desta migração voltam com null.

alter table public.characters
  add column if not exists mp int check (mp is null or mp >= 0),
  add column if not exists mp_updated_at timestamptz default now(),
  add column if not exists sp int check (sp is null or sp >= 0),
  add column if not exists sp_updated_at timestamptz default now(),
  add column if not exists pvp_season date,
  add column if not exists pvp_season_wins int default 0,
  add column if not exists pvp_season_losses int default 0,
  add column if not exists alchemy int default 1 check (alchemy is null or alchemy between 1 and 5);

-- Início da temporada de 14 dias que contém `d` (mesma conta de seasonStart em weekly.ts).
create or replace function public.f_pvp_season(d date default (now() at time zone 'utc')::date) returns date
language sql immutable set search_path = '' as $$
  select date '1970-01-05' + ((d - date '1970-01-05') - ((((d - date '1970-01-05') - 7) % 14) + 14) % 14);
$$;

-- A temporada atual continua com os ratings de hoje (vale até a próxima virada);
-- V/D da temporada começa pelo histórico, para quem já lutou poder disputar o prêmio desta vez.
update public.characters
   set pvp_season = public.f_pvp_season(),
       pvp_season_wins = pvp_wins,
       pvp_season_losses = pvp_losses
 where pvp_season is null;

create index if not exists characters_pvp_season_idx on public.characters (pvp_season, pvp_rating desc);

-- Resultado final de cada herói em cada temporada (gravado na virada).
create table if not exists public.pvp_season_results (
  season   date not null,
  user_id  uuid not null references auth.users (id) on delete cascade,
  rating   int  not null,
  wins     int  not null default 0,
  losses   int  not null default 0,
  primary key (season, user_id)
);
alter table public.pvp_season_results enable row level security;
revoke all on public.pvp_season_results from anon, authenticated;
grant select, insert on public.pvp_season_results to service_role;

-- Leva o herói para a temporada p_season: arquiva a anterior (se lutou) e zera para 1000.
create or replace function public.pvp_rollover(p_user uuid, p_season date) returns void
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  select pvp_season, pvp_rating, coalesce(pvp_season_wins, 0) w, coalesce(pvp_season_losses, 0) l
    into c from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  if c.pvp_season is not distinct from p_season then return; end if;
  if c.pvp_season is not null and c.pvp_season > p_season then raise exception 'stale_battle'; end if;
  if c.pvp_season is not null and (c.w + c.l) > 0 then
    insert into public.pvp_season_results (season, user_id, rating, wins, losses)
    values (c.pvp_season, p_user, c.pvp_rating, c.w, c.l)
    on conflict (season, user_id) do nothing;
  end if;
  update public.characters
     set pvp_season = p_season, pvp_rating = 1000, pvp_season_wins = 0, pvp_season_losses = 0
   where user_id = p_user;
end;
$$;

-- Resultado de um duelo dentro da temporada p_season (os dois heróis viram de temporada antes).
create or replace function public.apply_pvp_result(p_winner uuid, p_loser uuid, p_delta int, p_season date) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_delta < 0 or p_delta > 100 then raise exception 'bad_delta'; end if;
  -- Ordem fixa de lock evita deadlock entre duas lutas cruzadas.
  perform 1 from public.characters where user_id in (p_winner, p_loser) order by user_id for update;
  perform public.pvp_rollover(p_winner, p_season);
  perform public.pvp_rollover(p_loser, p_season);
  update public.characters
     set pvp_rating = pvp_rating + p_delta, pvp_wins = pvp_wins + 1,
         pvp_season_wins = coalesce(pvp_season_wins, 0) + 1
   where user_id = p_winner;
  update public.characters
     set pvp_rating = greatest(0, pvp_rating - p_delta), pvp_losses = pvp_losses + 1,
         pvp_season_losses = coalesce(pvp_season_losses, 0) + 1
   where user_id = p_loser;
end;
$$;

-- Grava mana e stamina ao fim de uma luta (null mantém o valor de um dos dois).
create or replace function public.set_vitals(p_user uuid, p_mp int, p_sp int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.characters set
    mp = case when p_mp is null then mp else greatest(0, least(p_mp, 100000)) end,
    mp_updated_at = case when p_mp is null then mp_updated_at else now() end,
    sp = case when p_sp is null then sp else greatest(0, least(p_sp, 100000)) end,
    sp_updated_at = case when p_sp is null then sp_updated_at else now() end,
    updated_at = now()
  where user_id = p_user;
  if not found then raise exception 'no_character'; end if;
end;
$$;

-- Sobe um nível de Alquimia pagando ouro (p_from protege contra clique duplo).
create or replace function public.upgrade_alchemy(p_user uuid, p_from int, p_cost int, p_max int) returns int
language plpgsql security definer set search_path = '' as $$
declare v_lv int;
begin
  select coalesce(alchemy, 1) into v_lv from public.characters where user_id = p_user for update;
  if not found then raise exception 'no_character'; end if;
  if v_lv <> p_from then raise exception 'stale_battle'; end if;
  if v_lv >= p_max then raise exception 'max_upgrade'; end if;
  if p_cost > 0 then perform public.charge(p_user, 'gold', p_cost, 'alchemy:' || (v_lv + 1)); end if;
  update public.characters set alchemy = v_lv + 1, updated_at = now() where user_id = p_user;
  return v_lv + 1;
end;
$$;

-- Poções novas (mesmo preço/raridade da Poção de Vida). A quantidade restaurada depende da Alquimia.
insert into public.items (id, name, kind, rarity, data) values
  ('pocao_mana',     'Poção de Mana',     'consumable', 'common', '{"restore":"mp","image":"/assets/shop/potion_mp.webp","price":25}'),
  ('pocao_stamina',  'Poção de Stamina',  'consumable', 'common', '{"restore":"sp","image":"/assets/shop/potion_sp.webp","price":25}')
on conflict (id) do nothing;

do $$
declare f text;
begin
  foreach f in array array[
    'pvp_rollover(uuid,date)', 'apply_pvp_result(uuid,uuid,int,date)', 'set_vitals(uuid,int,int)',
    'upgrade_alchemy(uuid,int,int,int)', 'f_pvp_season(date)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- >>> 0050_map_system.sql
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

-- >>> 0051_map_realtime_private.sql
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

-- >>> 0052_map_shared_spawns.sql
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
