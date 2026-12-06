import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { MAP_MISSION_BY_ID } from "@/lib/game/map";
import { mapMissions, missionKey, startOfUtcDayIso } from "@/lib/game/mapServer";

// Resgata uma missão diária do mapa (uma vez por dia; a chave garante).
export const POST = action("map-claim", z.object({ mission: z.string().max(32) }).strict(), async ({ user, body, admin }) => {
  const m = MAP_MISSION_BY_ID[body.mission];
  if (!m) throw new HttpError(404, "unknown_offer");
  const prog = (await mapMissions(admin, user.id)).find((x) => x.id === m.id);
  if (!prog || prog.progress < m.target) throw new HttpError(409, "goal_incomplete");
  await rpc(admin, "map_claim_mission", { p_user: user.id, p_key: missionKey(m.id, startOfUtcDayIso().slice(0, 10)), p_gold: m.gold, p_gems: m.gems, p_frags: m.fragments });
  return { ok: true };
});
