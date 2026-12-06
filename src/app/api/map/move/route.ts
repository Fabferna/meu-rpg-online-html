import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { DIRS, MAP_RULES, neighbor } from "@/lib/game/map";
import { ensureLocation } from "@/lib/game/mapServer";

// Um passo para o quadro vizinho. Adjacência, cadência e combate são conferidos no banco (map_move).
export const POST = action("map-move", z.object({ dir: z.enum(["n", "s", "e", "w"]) }).strict(), async ({ user, body, admin }) => {
  const loc = await ensureLocation(admin, user.id);
  const to = neighbor(loc.region_id, loc.tile_x, loc.tile_y, body.dir);
  if (!to || !DIRS[body.dir]) throw new HttpError(409, "map_no_tile");
  const pos = await rpc(admin, "map_move", { p_user: user.id, p_x: to.x, p_y: to.y, p_cooldown_ms: MAP_RULES.moveCooldownMs, p_shield_sec: 3 });
  return { ok: true, pos };
}, { max: 60, windowSec: 60 });
