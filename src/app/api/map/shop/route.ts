import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { FRAG_SHOP } from "@/lib/game/map";

// Loja do Bastião: troca fragmentos guardados por itens. Preço só do servidor.
export const POST = action("map-shop", z.object({ offer: z.string().max(32) }).strict(), async ({ user, body, admin }) => {
  const o = FRAG_SHOP.find((x) => x.id === body.offer);
  if (!o) throw new HttpError(404, "unknown_offer");
  const left = await rpc<number>(admin, "map_frag_spend", { p_user: user.id, p_amount: o.price });
  await rpc(admin, "give_item", { p_user: user.id, p_item: o.item, p_qty: o.qty });
  return { ok: true, fragments: left };
});
