import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { ENEMY_BY_ID, enemyAt, huntLevel } from "@/lib/game/enemies";
import { battleVitals, loadPlayer } from "@/lib/game/player";
import { PVE_ENERGY_COST } from "@/lib/game/rules";
import type { BattleState } from "@/lib/game/combat";
import { MAP_RULES } from "@/lib/game/map";
import { ensureLocation, startOfUtcDayIso, tileSpawns } from "@/lib/game/mapServer";

// Caça uma criatura do quadro atual: vira uma batalha normal (aba Batalha) marcada com state.map.
// Ao vencer, battle/action dá os fragmentos carregados. Cada criatura uma vez por janela (map_claim_npc).
export const POST = action("map-hunt", z.object({ slot: z.number().int().min(0).max(16) }).strict(), async ({ user, body, admin }) => {
  const loc = await ensureLocation(admin, user.id);
  if (loc.duel_id) throw new HttpError(409, "in_duel");
  const { bucket, spawns } = await tileSpawns(admin, user.id, loc.region_id, loc.tile_x, loc.tile_y);
  const sp = spawns.find((s) => s.slot === body.slot);
  if (!sp) throw new HttpError(409, "map_spawn_gone");
  const base = ENEMY_BY_ID[sp.enemyId];
  if (!base) throw new HttpError(404, "unknown_enemy");

  const p = await loadPlayer(admin, user.id);
  if (!p) throw new HttpError(404, "no_character");
  if (p.hp < Math.ceil(p.maxHp * MAP_RULES.minHpPct)) throw new HttpError(409, "hp_too_low");
  const { count } = await admin.from("quest_runs").select("id", { count: "exact", head: true }).eq("user_id", user.id).eq("status", "running");
  if (count) throw new HttpError(409, "quest_already_running");
  const { data: hc } = await admin.from("user_counters").select("value").eq("user_id", user.id).eq("key", "map_hunts").eq("day", startOfUtcDayIso().slice(0, 10)).maybeSingle();
  if (Number((hc as { value?: number } | null)?.value ?? 0) >= MAP_RULES.dailyMapHunts) throw new HttpError(429, "daily_hunts");

  const lvl = huntLevel(base, p.row.level);
  const enemy = enemyAt(base, lvl);
  const { count: active } = await admin.from("battles").select("id", { count: "exact", head: true }).eq("user_id", user.id).eq("status", "active");
  if (active) throw new HttpError(409, "in_battle");
  if (!(await rpc<boolean>(admin, "map_claim_npc", { p_user: user.id, p_region: loc.region_id, p_x: loc.tile_x, p_y: loc.tile_y, p_bucket: bucket, p_slot: sp.slot }))) {
    throw new HttpError(409, "map_spawn_gone");
  }
  await rpc(admin, "spend_energy", { p_user: user.id, p_amount: PVE_ENERGY_COST });
  await rpc(admin, "add_counter", { p_user: user.id, p_key: "map_hunts", p_amount: 1 });

  const state: BattleState = {
    enemyId: enemy.id,
    enemy: { name: enemy.name, image: enemy.image, hp: enemy.maxHp, maxHp: enemy.maxHp, boss: enemy.boss },
    lvl, player: battleVitals(p), turn: 0, skillCooldown: 0, log: [],
    map: { region: loc.region_id, x: loc.tile_x, y: loc.tile_y, bucket, slot: sp.slot },
  };
  const { data, error } = await admin.from("battles").insert({ user_id: user.id, kind: "pve", state }).select("id").single();
  if (error) {
    if (error.code === "23505") throw new HttpError(409, "in_battle");
    throw error;
  }
  return { ok: true, battleId: data.id };
});
