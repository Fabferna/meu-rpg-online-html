import { z } from "zod";
import { action, rpc } from "@/lib/api";
import { MAP_RULES } from "@/lib/game/map";

// Portal do quadro atual para outra região (capítulo da história e energia conferidos no banco).
export const POST = action("map-travel", z.object({}).strict(), async ({ user, admin }) => {
  const pos = await rpc(admin, "map_travel", { p_user: user.id, p_energy: MAP_RULES.travelEnergy, p_shield_sec: 5 });
  return { ok: true, pos };
}, { max: 20, windowSec: 60 });
