import { z } from "zod";
import { action } from "@/lib/api";
import { startDuel } from "@/lib/game/mapDuel";

// Desafia um herói do mesmo quadro para um duelo ao vivo em turnos.
export const POST = action("map-challenge", z.object({ target: z.string().uuid() }).strict(), async ({ user, body, admin }) => {
  const duelId = await startDuel(admin, user.id, body.target);
  return { ok: true, duelId };
}, { max: 10, windowSec: 60 });
