import "server-only";
// Duelo ao vivo no mapa: começar, registrar ações e fechar rodadas (liveDuel.ts faz as contas).
import type { SupabaseClient } from "@supabase/supabase-js";
import { HttpError, rpc } from "@/lib/api";
import type { RaceId } from "./data";
import { COSMETIC_BY_ID } from "@/lib/shop/catalog";
import { battleVitals, heroCombatant, loadPlayer, type LoadedPlayer } from "./player";
import { normalizeLoadout } from "./skills";
import { MAP_RULES, pvpRules, tileAt } from "./map";
import { attackBlock, duelLimits, ensureLocation, type LocRow } from "./mapServer";
import { POTION_ITEM_OF, resolveRound, type DuelAction, type DuelFighter, type LiveDuelState, type Side } from "./liveDuel";

type Admin = SupabaseClient;

export type DuelRow = {
  id: string; a_user: string; b_user: string; region_id: string; tile_x: number; tile_y: number; status: "active" | "done";
  state: LiveDuelState; version: number; turn: number; turn_ends_at: string; a_action: { action: DuelAction } | null;
  b_action: { action: DuelAction } | null; winner: string | null;
};

function fighter(p: LoadedPlayer): DuelFighter {
  const v = battleVitals(p);
  return {
    userId: p.row.user_id, name: p.row.name, level: p.row.level, race: p.row.race,
    title: p.row.equipped_title ? COSMETIC_BY_ID[p.row.equipped_title]?.name ?? null : null,
    c: heroCombatant(p, v.hp, v.maxHp),
    hp: v.hp, maxHp: v.maxHp, mp: v.mp, maxMp: v.maxMp, sp: v.sp, maxSp: v.maxSp,
    loadout: normalizeLoadout(p.row.race as RaceId, p.row.skills, p.row.level), alchemy: p.alchemy,
    cds: {}, fx: {}, afk: 0,
  };
}

/** Desafia um herói no mesmo quadro. As corridas (dois ataques ao mesmo alvo) o SQL resolve com trava. */
export async function startDuel(admin: Admin, attacker: string, target: string) {
  if (attacker === target) throw new HttpError(400, "invalid_target");
  const [pa, pb] = await Promise.all([loadPlayer(admin, attacker), loadPlayer(admin, target)]);
  if (!pa || !pb) throw new HttpError(404, "no_character");
  const la = await ensureLocation(admin, attacker);
  const { data: lbRow } = await admin.from("player_locations").select("*").eq("user_id", target).maybeSingle();
  const lb = lbRow as LocRow | null;
  if (!lb) throw new HttpError(404, "invalid_target");
  if (la.region_id !== lb.region_id || la.tile_x !== lb.tile_x || la.tile_y !== lb.tile_y) throw new HttpError(409, "map_not_same_tile");
  const tile = tileAt(la.region_id, la.tile_x, la.tile_y);
  const online = new Date(lb.last_seen).getTime() > Date.now() - MAP_RULES.onlineWindowSec * 1000;
  const why = attackBlock(tile?.zone ?? "safe", la.region_id, { level: pa.row.level, loc: la }, { level: pb.row.level, loc: lb, online });
  if (why) throw new HttpError(409, why);
  if (pa.hp < Math.ceil(pa.maxHp * MAP_RULES.minHpPct)) throw new HttpError(409, "hp_too_low");
  const lim = await duelLimits(admin, attacker, target);
  if (lim.today >= MAP_RULES.dailyMapDuels) throw new HttpError(429, "daily_limit");

  const state: LiveDuelState = { a: fighter(pa), b: fighter(pb), round: 0, zone: tile!.zone, log: [] };
  const id = await rpc<string>(admin, "map_duel_start", { p_a: attacker, p_b: target, p_state: state, p_turn_sec: MAP_RULES.turnSec, p_energy: MAP_RULES.pvpEnergy });
  return id;
}

export async function getDuel(admin: Admin, duelId: string) {
  const { data } = await admin.from("map_duels").select("*").eq("id", duelId).maybeSingle();
  return data as DuelRow | null;
}

/** Duelo ativo do herói (se houver). */
export async function activeDuelOf(admin: Admin, userId: string) {
  const { data } = await admin.from("player_locations").select("duel_id").eq("user_id", userId).maybeSingle();
  const id = (data as { duel_id: string | null } | null)?.duel_id;
  return id ? getDuel(admin, id) : null;
}

export const sideOf = (d: DuelRow, userId: string): Side | null => (d.a_user === userId ? "a" : d.b_user === userId ? "b" : null);

/**
 * Fecha a rodada se as duas ações chegaram ou se o tempo acabou (quem não escolheu, defende).
 * Seguro para chamadas repetidas e simultâneas: a gravação confere a versão (só uma vence).
 */
export async function advanceDuel(admin: Admin, d: DuelRow): Promise<boolean> {
  if (d.status !== "active") return false;
  const expired = new Date(d.turn_ends_at).getTime() <= Date.now();
  if (!(d.a_action && d.b_action) && !expired) return false;

  const acts: Record<Side, DuelAction | null> = { a: d.a_action?.action ?? null, b: d.b_action?.action ?? null };
  const hasPotion: Record<Side, boolean> = { a: false, b: false };
  for (const side of ["a", "b"] as const) {
    const item = acts[side] ? POTION_ITEM_OF[acts[side]!] : undefined;
    if (!item) continue;
    const { data } = await admin.from("inventory").select("qty").eq("user_id", side === "a" ? d.a_user : d.b_user).eq("item_id", item).maybeSingle();
    hasPotion[side] = Number((data as { qty?: number } | null)?.qty ?? 0) > 0;
  }
  const { state, used } = resolveRound(d.state, { a: { action: acts.a, hasPotion: hasPotion.a }, b: { action: acts.b, hasPotion: hasPotion.b } });
  const consume = used.map((side) => ({ user: side === "a" ? d.a_user : d.b_user, item: POTION_ITEM_OF[acts[side]!] }));

  let end: Record<string, unknown> | null = null;
  if (state.ended) {
    const w = state.ended.winner;
    const winner = w ? (w === "a" ? d.a_user : d.b_user) : null;
    const loser = w ? (w === "a" ? d.b_user : d.a_user) : null;
    const rules = pvpRules(d.region_id, state.zone as "pvp" | "hardcore");
    const ko = !!w && state[w === "a" ? "b" : "a"].hp <= 0;
    let bonus: number = MAP_RULES.fragPerPvpWin;
    if (winner && loser) {
      const lim = await duelLimits(admin, winner, loser);
      if (lim.pairWins >= MAP_RULES.pairDailyFull) bonus = Math.floor(bonus * MAP_RULES.pairPenalty);
    }
    // Sai da luta com a vida que sobrou; o nocauteado volta para a base com 10%.
    const hpOut = (side: Side) => {
      const f = state[side];
      return f.hp <= 0 ? Math.max(1, Math.round(f.maxHp * MAP_RULES.knockoutHpPct)) : f.hp;
    };
    end = {
      winner, loser, a_hp: hpOut("a"), a_mp: state.a.mp, a_sp: state.a.sp, b_hp: hpOut("b"), b_mp: state.b.mp, b_sp: state.b.sp,
      frag_pct: rules.fragLossPct, frag_mult: rules.fragMult, frag_bonus: winner ? bonus : 0, shield_sec: rules.shieldSec,
      knockout: ko, recover_sec: MAP_RULES.knockoutRecoverSec, vulnerable_sec: MAP_RULES.vulnerableSec,
    };
  }
  return rpc<boolean>(admin, "map_duel_commit", {
    p_duel: d.id, p_version: d.version, p_state: state, p_turn_sec: MAP_RULES.turnSec, p_consume: consume, p_end: end,
  });
}
