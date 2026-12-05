import { z } from "zod";
import { action, HttpError, rpc } from "@/lib/api";
import { loadPlayer } from "@/lib/game/player";
import { POTION_KIND, POTIONS, potionAmount } from "@/lib/game/vitals";
import { ITEM_BY_ID } from "@/lib/game/items";
import { DUNGEON_BY_ID } from "@/lib/game/dungeons";
import { chance } from "@/lib/game/rng";

// Usar um consumível do inventário: poção (cura), elixir (bônus de XP) ou baú de masmorra (abre e entrega o conteúdo).
// Tudo decidido aqui no servidor; o conteúdo do baú é sorteado com RNG criptográfico e entregue junto com o gasto do baú.
export const POST = action("use-item", z.object({ itemId: z.string().regex(/^[a-z0-9_]{2,40}$/) }).strict(), async ({ user, body, admin }) => {
  const def = ITEM_BY_ID[body.itemId];
  if (!def || def.slot) throw new HttpError(404, "unknown_item");
  const { count } = await admin.from("battles").select("id", { count: "exact", head: true }).eq("user_id", user.id).eq("status", "active");
  if (count) throw new HttpError(409, "in_battle");

  // Poções de Vida, Mana e Stamina: restauram uma % do máximo que sobe com a Alquimia (vitals.ts).
  const potion = POTION_KIND[def.id];
  if (potion) {
    const p = await loadPlayer(admin, user.id);
    if (!p) throw new HttpError(404, "no_character");
    const cur = potion === "hp" ? p.hp : potion === "mp" ? p.mp : p.sp;
    const max = potion === "hp" ? p.maxHp : potion === "mp" ? p.maxMp : p.maxSp;
    if (cur >= max) throw new HttpError(409, potion === "hp" ? "hp_full" : "res_full");
    if (!(await rpc<boolean>(admin, "consume_item", { p_user: user.id, p_item: POTIONS[potion] }))) throw new HttpError(409, "no_item");
    const amount = Math.min(potionAmount(potion, p.alchemy, max), max - cur);
    if (potion === "hp") {
      await rpc(admin, "set_hp", { p_user: user.id, p_hp: cur + amount });
      return { ok: true, kind: "heal", heal: amount };
    }
    await rpc(admin, "set_vitals", { p_user: user.id, p_mp: potion === "mp" ? cur + amount : null, p_sp: potion === "sp" ? cur + amount : null });
    return { ok: true, kind: potion, restored: amount };
  }
  if (def.use?.kind === "boost") {
    const until = await rpc<string>(admin, "use_elixir", { p_user: user.id, p_item: def.id, p_minutes: def.use.minutes });
    return { ok: true, kind: "boost", minutes: def.use.minutes, until };
  }
  if (def.use?.kind === "chest") {
    const d = DUNGEON_BY_ID[def.use.dungeon];
    if (!d) throw new HttpError(404, "unknown_item");
    const item = d.chest.item && chance(d.chest.item.chance) && ITEM_BY_ID[d.chest.item.id] ? d.chest.item.id : null;
    await rpc(admin, "open_chest", { p_user: user.id, p_item: def.id, p_gold: d.chest.gold, p_gems: d.chest.gems, p_reward: item });
    return { ok: true, kind: "chest", gold: d.chest.gold, gems: d.chest.gems, item };
  }
  throw new HttpError(409, "invalid_action");
});
