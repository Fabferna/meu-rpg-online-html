import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { previousSeasonStart } from "@/lib/game/weekly";
import { pvpRewardFor } from "@/lib/game/pvpSeason";
import { pvpBoard } from "@/lib/game/pvpSeasonServer";

// Resgata o prêmio da temporada PvP ANTERIOR (já encerrada). A posição é recalculada aqui.
export const POST = action("pvp-season-claim", z.object({}).strict(), async ({ user, admin }) => {
  const prev = previousSeasonStart();
  const me = (await pvpBoard(admin, prev, { qualified: true })).find((r) => r.userId === user.id);
  const reward = me && pvpRewardFor(me.pos, me.wins + me.losses);
  if (!me || !reward) throw new HttpError(409, "goal_incomplete");
  await rpc(admin, "claim_reward", {
    p_user: user.id, p_key: `pvp:${prev}`, p_gold: reward.gold, p_gems: reward.gems, p_xp: 0, p_cosmetic: reward.cosmetic ?? null,
  });
  return { ok: true, pos: me.pos, ...reward };
}, { max: 5, windowSec: 60 });
