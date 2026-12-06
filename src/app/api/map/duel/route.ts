import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { DUEL_ACTIONS, duelView } from "@/lib/game/liveDuel";
import { advanceDuel, getDuel, sideOf } from "@/lib/game/mapDuel";

// Duelo ao vivo: envia a ação da rodada (opcional) e sincroniza. Se as duas ações chegaram ou o
// tempo acabou, fecha a rodada (qualquer um dos dois pode disparar; só uma gravação vence).
const Body = z.object({
  duelId: z.string().uuid(),
  turn: z.number().int().min(1).max(100).optional(),
  action: z.enum(DUEL_ACTIONS as [string, ...string[]]).optional(),
}).strict();

export const POST = action("map-duel", Body, async ({ user, body, admin }) => {
  let d = await getDuel(admin, body.duelId);
  const side = d ? sideOf(d, user.id) : null;
  if (!d || !side) throw new HttpError(404, "map_no_duel");
  if (body.action && d.status === "active") {
    if (body.turn !== d.turn) throw new HttpError(409, "stale_battle");
    await rpc(admin, "map_duel_act", { p_duel: d.id, p_user: user.id, p_turn: d.turn, p_action: { action: body.action } });
    d = (await getDuel(admin, d.id))!;
  }
  if (await advanceDuel(admin, d)) d = (await getDuel(admin, d.id))!;
  const acted = side === "a" ? !!d.a_action : !!d.b_action;
  const foeActed = side === "a" ? !!d.b_action : !!d.a_action;
  return {
    duel: {
      id: d.id, status: d.status, turn: d.turn, turnEndsAt: d.turn_ends_at, acted, foeActed,
      won: d.status === "done" ? (d.winner ? d.winner === user.id : null) : undefined,
      ...duelView(d.state, side),
    },
    serverNow: new Date().toISOString(),
  };
}, { max: 120, windowSec: 60 });
