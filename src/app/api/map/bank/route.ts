import { z } from "zod";
import { action, rpc } from "@/lib/api";

// Guarda os fragmentos carregados (só num quadro seguro).
export const POST = action("map-bank", z.object({}).strict(), async ({ user, admin }) => {
  const banked = await rpc<number>(admin, "map_bank", { p_user: user.id });
  return { ok: true, banked };
});
