import { z } from "zod";
import { action, rpc } from "@/lib/api";
import { MAP_RULES } from "@/lib/game/map";

// Retornar à base: a 1ª chamada começa a canalizar (8 s); a 2ª, depois do tempo, teleporta.
export const POST = action("map-recall", z.object({}).strict(), async ({ user, admin }) => {
  const pos = await rpc(admin, "map_recall", { p_user: user.id, p_channel_sec: MAP_RULES.recallChannelSec, p_cooldown_sec: MAP_RULES.recallCooldownSec });
  return { ok: true, pos };
}, { max: 20, windowSec: 60 });
