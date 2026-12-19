import "server-only";
// Servidor do mapa: monta o estado da tela, os cartões dos heróis num quadro e as regras do PvP.
// Tudo que muda o mundo passa pelas funções SQL da migração 0050 (travas e relógio do banco).
import type { SupabaseClient } from "@supabase/supabase-js";
import { rpc } from "@/lib/api";
import { RACES, type Gender, type RaceId } from "./data";
import { COSMETIC_BY_ID } from "@/lib/shop/catalog";
import { PET_BY_ID } from "./pets";
import { deriveVitals, type CharacterRow } from "./player";
import { HP_REGEN_SECONDS, HUNT_REFILL } from "./rules";
import {
  MAP_BOSSES, MAP_MISSIONS, MAP_REGION_BY_ID, MAP_RULES, bossTileOf, bossWindow, isPvpZone, pvpRules, spawnBucket,
  spawnsFor, tileAt, type MapStatus, type Zone,
} from "./map";

type Admin = SupabaseClient;

export type LocRow = {
  user_id: string; region_id: string; tile_x: number; tile_y: number; last_seen: string; moved_at: string;
  duel_id: string | null; pvp_shield_until: string | null; recovering_until: string | null; vulnerable_until: string | null;
  recall_at: string | null; recall_ready_at: string | null; fragments_carried: number;
};

const after = (iso: string | null | undefined, now: number) => !!iso && new Date(iso).getTime() > now;
export const startOfUtcDayIso = (now = new Date()) => new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())).toISOString();

export async function ensureLocation(admin: Admin, userId: string) {
  await rpc(admin, "map_enter", { p_user: userId, p_shield_sec: 5 });
  const { data } = await admin.from("player_locations").select("*").eq("user_id", userId).single();
  return data as LocRow;
}

/** Status público: em combate, recuperando (nocaute ou vida baixa), protegido ou livre. */
export function statusOf(loc: LocRow, hpPct: number, now = Date.now()): MapStatus {
  if (loc.duel_id) return "combat";
  if (after(loc.recovering_until, now) || hpPct < MAP_RULES.recoveringPct) return "recovering";
  if (after(loc.pvp_shield_until, now)) return "shielded";
  return "free";
}

export type PlayerCard = {
  userId: string; name: string; level: number; race: string; raceName: string; portrait: string; frame: string | null;
  title: string | null; guild: string | null; pet: { id: string; name: string; image: string | null; level: number } | null;
  status: MapStatus; online: boolean; hpPct: number; shieldUntil: string | null;
  /** Pode ser desafiado por quem está vendo (e o motivo quando não). */
  attackable: boolean; reason?: string;
};

/** Heróis visíveis num quadro: online (sinal nos últimos 90 s) ou ainda vulneráveis depois de um PvP. */
export async function tilePlayers(admin: Admin, region: string, x: number, y: number, viewer: { userId: string; level: number; loc: LocRow }) {
  const now = Date.now();
  const onlineSince = new Date(now - MAP_RULES.onlineWindowSec * 1000).toISOString();
  const { data: locs } = await admin.from("player_locations").select("*").eq("region_id", region).eq("tile_x", x).eq("tile_y", y)
    .order("last_seen", { ascending: false }).limit(60);
  const rows = ((locs ?? []) as LocRow[]).filter((l) => l.last_seen >= onlineSince || after(l.vulnerable_until, now));
  const ids = rows.map((l) => l.user_id);
  if (!ids.length) return [];
  const [{ data: chars }, { data: guilds }, { data: pets }] = await Promise.all([
    admin.from("characters").select("*").in("user_id", ids),
    admin.from("guild_members").select("user_id, guilds(name, tag)").in("user_id", ids),
    admin.from("owned_pets").select("user_id, pet_id, level").in("user_id", ids).eq("active", true),
  ]);
  const byId = new Map(((chars ?? []) as CharacterRow[]).map((c) => [c.user_id, c]));
  const guildOf = new Map(((guilds ?? []) as unknown as { user_id: string; guilds: { name: string; tag: string } | null }[]).map((g) => [g.user_id, g.guilds]));
  const petOf = new Map(((pets ?? []) as { user_id: string; pet_id: string; level: number }[]).map((p) => [p.user_id, p]));
  const zone = tileAt(region, x, y)?.zone ?? "safe";
  const cards: PlayerCard[] = [];
  for (const l of rows) {
    const c = byId.get(l.user_id);
    if (!c) continue;
    const v = deriveVitals(c);
    const hpPct = v.maxHp ? v.hp / v.maxHp : 1;
    const status = statusOf(l, hpPct, now);
    const g = guildOf.get(l.user_id);
    const pt = petOf.get(l.user_id);
    const pdef = pt ? PET_BY_ID[pt.pet_id] : undefined;
    const race = RACES[c.race as RaceId];
    const why = l.user_id === viewer.userId ? "self" : attackBlock(zone, region, viewer, { level: c.level, loc: l, online: l.last_seen >= onlineSince }, now);
    cards.push({
      userId: l.user_id, name: c.name, level: c.level, race: c.race, raceName: race?.name ?? c.race,
      portrait: (c.equipped_skin && COSMETIC_BY_ID[c.equipped_skin]?.image) || race?.portraits[c.gender as Gender] || "",
      frame: c.equipped_frame, title: c.equipped_title ? COSMETIC_BY_ID[c.equipped_title]?.name ?? null : null,
      guild: g ? `[${g.tag}] ${g.name}` : null,
      pet: pt ? { id: pt.pet_id, name: pdef?.name ?? pt.pet_id, image: pdef?.image ?? null, level: pt.level } : null,
      status, online: l.last_seen >= onlineSince, hpPct: Math.round(hpPct * 100) / 100,
      shieldUntil: after(l.pvp_shield_until, now) ? l.pvp_shield_until : null,
      attackable: why === null, ...(why ? { reason: why } : {}),
    });
  }
  return cards;
}

/** Motivo pelo qual o espectador NÃO pode desafiar o alvo (null = pode). Conferido de novo no SQL. */
export function attackBlock(zone: Zone, region: string, me: { level: number; loc: LocRow }, them: { level: number; loc: LocRow; online: boolean }, now = Date.now()): string | null {
  if (!isPvpZone(zone)) return "map_safe_zone";
  if (me.level < MAP_RULES.newbieLevel) return "map_newbie";
  if (them.level < MAP_RULES.newbieLevel) return "map_target_newbie";
  if (Math.abs(me.level - them.level) > pvpRules(region, zone).levelGap) return "map_level_gap";
  if (me.loc.duel_id) return "in_duel";
  if (them.loc.duel_id) return "map_target_busy";
  if (after(me.loc.recovering_until, now)) return "map_recovering";
  if (after(them.loc.recovering_until, now)) return "map_target_recovering";
  if (after(them.loc.pvp_shield_until, now)) return "map_target_shielded";
  if (!them.online && !after(them.loc.vulnerable_until, now)) return "map_target_offline";
  return null;
}

/** Quantos heróis online em cada quadro da região (minimapa). */
export async function regionCounts(admin: Admin, region: string) {
  const since = new Date(Date.now() - MAP_RULES.onlineWindowSec * 1000).toISOString();
  const { data } = await admin.from("player_locations").select("tile_x, tile_y").eq("region_id", region).gte("last_seen", since).limit(500);
  const out: Record<string, number> = {};
  for (const r of (data ?? []) as { tile_x: number; tile_y: number }[]) out[`${r.tile_x}:${r.tile_y}`] = (out[`${r.tile_x}:${r.tile_y}`] ?? 0) + 1;
  return out;
}

/** Criaturas do quadro nesta janela, sem as que alguém já enfrentou. */
export async function tileSpawns(admin: Admin, userId: string, region: string, x: number, y: number) {
  const bucket = spawnBucket();
  const list = spawnsFor(region, x, y, bucket);
  if (!list.length) return { bucket, spawns: [] as ReturnType<typeof spawnsFor> };
  // Compartilhadas: some para todos assim que alguém a enfrenta (migração 0052).
  void userId;
  const { data } = await admin.from("map_npc_kills").select("slot").eq("region_id", region)
    .eq("tile_x", x).eq("tile_y", y).eq("bucket", bucket);
  const done = new Set(((data ?? []) as { slot: number }[]).map((d) => d.slot));
  return { bucket, spawns: list.filter((s) => !done.has(s.slot)) };
}

/** Chefe da região (só aparece no quadro dele, na janela aberta). */
export async function regionBoss(admin: Admin, region: string, x: number, y: number) {
  const r = MAP_REGION_BY_ID[region];
  const t = bossTileOf(region);
  const boss = r ? MAP_BOSSES[r.boss] : undefined;
  if (!r || !t || !boss) return null;
  const w = bossWindow();
  const here = t.x === x && t.y === y;
  const windowStart = new Date(w.key * 60_000).toISOString();
  let hp = boss.hp;
  if (w.open) {
    const { data } = await admin.from("map_boss_state").select("hp").eq("region_id", region).eq("window_start", windowStart).maybeSingle();
    if (data) hp = (data as { hp: number }).hp;
  }
  return { id: boss.id, name: boss.name, image: boss.image, minLevel: boss.minLevel, maxHp: boss.hp, hp, open: w.open && hp > 0, here,
    tile: { x: t.x, y: t.y }, endsAt: w.endsAt, nextAt: w.nextAt, windowStart };
}

/** Progresso das missões diárias do mapa (contadores ev:<evento> do dia) e quais já foram resgatadas. */
export async function mapMissions(admin: Admin, userId: string) {
  const day = startOfUtcDayIso().slice(0, 10);
  const keys = MAP_MISSIONS.map((m) => `ev:${m.event}`);
  const [{ data: cs }, { data: claims }] = await Promise.all([
    admin.from("user_counters").select("key, value").eq("user_id", userId).eq("day", day).in("key", keys),
    admin.from("reward_claims").select("claim_key").eq("user_id", userId).in("claim_key", MAP_MISSIONS.map((m) => missionKey(m.id, day))),
  ]);
  const val = new Map(((cs ?? []) as { key: string; value: number }[]).map((c) => [c.key, Number(c.value)]));
  const got = new Set(((claims ?? []) as { claim_key: string }[]).map((c) => c.claim_key));
  return MAP_MISSIONS.map((m) => ({ ...m, progress: Math.min(m.target, val.get(`ev:${m.event}`) ?? 0), claimed: got.has(missionKey(m.id, day)) }));
}
export const missionKey = (id: string, day: string) => `map:${id}:${day}`;

/** Confrontos de hoje (como atacante) e vitórias sobre o mesmo alvo; vingança se ele me venceu há pouco. */
export async function duelLimits(admin: Admin, attacker: string, defender: string) {
  const since = startOfUtcDayIso();
  const revengeSince = new Date(Date.now() - MAP_RULES.revengeMin * 60_000).toISOString();
  const [{ count: today }, { count: pairWins }, { count: revenge }] = await Promise.all([
    admin.from("map_pvp_log").select("id", { count: "exact", head: true }).eq("attacker", attacker).gte("at", since),
    admin.from("map_pvp_log").select("id", { count: "exact", head: true }).eq("winner", attacker).eq("defender", defender).gte("at", since),
    admin.from("map_pvp_log").select("id", { count: "exact", head: true }).eq("winner", defender).eq("attacker", defender).eq("defender", attacker).gte("at", revengeSince),
  ]);
  return { today: today ?? 0, pairWins: pairWins ?? 0, revenge: (revenge ?? 0) > 0 };
}

/** Segundos até a vida passar de 30% (para "Recuperando" do próprio herói). */
export function recoverInSec(hp: number, maxHp: number) {
  const need = Math.ceil(maxHp * MAP_RULES.recoveringPct) - hp;
  return need > 0 ? need * HP_REGEN_SECONDS : 0;
}

/** Caçadas no mapa do dia: usadas e limite. A renovação de caçadas (150 gemas) também vale para o mapa. */
export async function mapHuntQuota(admin: SupabaseClient, userId: string): Promise<{ used: number; limit: number }> {
  const day = startOfUtcDayIso().slice(0, 10);
  const { data } = await admin.from("user_counters").select("key,value").eq("user_id", userId).eq("day", day).in("key", ["map_hunts", "hunt_refill"]);
  const val = (k: string) => Number((data as { key: string; value: number }[] | null)?.find((r) => r.key === k)?.value ?? 0);
  return { used: val("map_hunts"), limit: MAP_RULES.dailyMapHunts + val("hunt_refill") * HUNT_REFILL.hunts };
}
