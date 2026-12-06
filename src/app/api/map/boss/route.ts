import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { heroCombatant, loadPlayer } from "@/lib/game/player";
import { raidDamage } from "@/lib/game/combat";
import { MAP_BOSSES, MAP_REGION_BY_ID } from "@/lib/game/map";
import { ensureLocation, regionBoss } from "@/lib/game/mapServer";

/** Energia por investida no Chefe de Região. */
const BOSS_ENERGY = 5;

// Investida no Chefe de Região (vida compartilhada): 6 golpes simulados no servidor.
// Cada investida dá fragmentos carregados; quem derruba ganha um bônus.
export const POST = action("map-boss", z.object({}).strict(), async ({ user, admin }) => {
  const loc = await ensureLocation(admin, user.id);
  if (loc.duel_id) throw new HttpError(409, "in_duel");
  const b = await regionBoss(admin, loc.region_id, loc.tile_x, loc.tile_y);
  if (!b || !b.here) throw new HttpError(409, "map_no_boss");
  if (!b.open) throw new HttpError(409, "map_boss_asleep");
  const p = await loadPlayer(admin, user.id);
  if (!p) throw new HttpError(404, "no_character");
  if (p.row.level < b.minLevel) throw new HttpError(403, "level_too_low");
  const def = MAP_BOSSES[MAP_REGION_BY_ID[loc.region_id].boss];
  const dmg = raidDamage(heroCombatant(p, p.hp, p.maxHp), def.def, 6);
  const r = await rpc<{ hp: number; maxHp: number; damage: number; killed: boolean }>(admin, "map_boss_hit", {
    p_user: user.id, p_region: loc.region_id, p_window: b.windowStart, p_max_hp: b.maxHp, p_damage: dmg.total, p_energy: BOSS_ENERGY,
  });
  const frags = 2 + (r.killed ? 10 : 0);
  await rpc(admin, "map_add_carried", { p_user: user.id, p_amount: frags });
  return { ok: true, ...r, hits: dmg.hits, frags };
}, { max: 20, windowSec: 60 });
