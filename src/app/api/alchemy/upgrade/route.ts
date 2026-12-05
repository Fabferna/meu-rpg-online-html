import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { ALCHEMY, alchemyLevel, nextAlchemy } from "@/lib/game/vitals";

// Sobe um nível de Alquimia (eficiência das poções) pagando ouro. Requisitos e preços em vitals.ts.
export const POST = action("alchemy-upgrade", z.object({}).strict(), async ({ user, admin }) => {
  const { data: c } = await admin.from("characters").select("level, alchemy").eq("user_id", user.id).single();
  if (!c) throw new HttpError(404, "no_character");
  const cur = alchemyLevel(c.alchemy);
  const next = nextAlchemy(cur);
  if (!next) throw new HttpError(409, "alchemy_max");
  if (c.level < next.heroLevel) throw new HttpError(403, "level_too_low");
  const level = await rpc<number>(admin, "upgrade_alchemy", { p_user: user.id, p_from: cur, p_cost: next.cost, p_max: ALCHEMY.max });
  return { ok: true, level };
}, { max: 30, windowSec: 60 });
