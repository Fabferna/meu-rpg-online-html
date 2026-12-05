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
