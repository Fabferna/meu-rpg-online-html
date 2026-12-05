// Mana e stamina FORA da luta + poções + Alquimia. Regras puras (servidor e telas usam as mesmas).
//
// • Mana (MP) e stamina (SP) ficam gravadas como a vida: o que se gasta numa luta continua gasto na próxima.
//   Recuperam 1 ponto a cada RES_REGEN_SECONDS (a vida recupera 1 a cada 10 s: rules.ts).
//   Dentro da luta continuam valendo a recuperação por turno e "defender recupera mana" (resources.ts).
// • Três poções: Vida, Mana e Stamina. Cada uma restaura uma % do máximo, que sobe com a Alquimia.
//   A Poção de Vida nunca cura menos que os 60 de antes.
// • Alquimia (aba Habilidades): 5 níveis, pagos em ouro, cada um pede um nível mínimo de herói.

export const RES_REGEN_SECONDS = 20;

/** Valor atual de mana/stamina: gravado + recuperação desde a última gravação (null = cheia). */
export function currentRes(stored: number | null | undefined, at: string | null | undefined, max: number, now = new Date()) {
  if (stored == null) return { value: max, nextInSec: 0 };
  const base = Math.max(0, Math.min(max, stored));
  if (base >= max) return { value: max, nextInSec: 0 };
  const since = at ? Math.max(0, (now.getTime() - new Date(at).getTime()) / 1000) : Infinity;
  if (!Number.isFinite(since)) return { value: max, nextInSec: 0 };
  const value = Math.min(max, base + Math.floor(since / RES_REGEN_SECONDS));
  return { value, nextInSec: value >= max ? 0 : Math.ceil(RES_REGEN_SECONDS - (since % RES_REGEN_SECONDS)) };
}

export type PotionKind = "hp" | "mp" | "sp";
export const POTIONS: Record<PotionKind, string> = { hp: "pocao_vida", mp: "pocao_mana", sp: "pocao_stamina" };
export const POTION_KIND: Record<string, PotionKind> = { pocao_vida: "hp", pocao_mana: "mp", pocao_stamina: "sp" };
export const POTION_KINDS: PotionKind[] = ["hp", "mp", "sp"];
export const POTION_LABEL: Record<PotionKind, string> = { hp: "Vida", mp: "Mana", sp: "Stamina" };
export const POTION_IMAGE: Record<PotionKind, string> = {
  hp: "/assets/shop/potion_hp.webp", mp: "/assets/shop/potion_mp.webp", sp: "/assets/shop/potion_sp.webp",
};

export const ALCHEMY = {
  max: 5,
  /** % do máximo que cada poção restaura em cada nível (índice = nível − 1). */
  pct: [0.2, 0.25, 0.3, 0.35, 0.4],
  /** Ouro para SUBIR para o nível índice+1 (o nível 1 já vem de graça). */
  cost: [0, 300, 800, 1800, 3500],
  /** Nível mínimo do herói para ter cada nível de Alquimia. */
  heroLevel: [1, 5, 10, 15, 20],
  /** A Poção de Vida nunca cura menos que isso. */
  minHeal: 60,
};

export const alchemyLevel = (v: number | null | undefined) => Math.max(1, Math.min(ALCHEMY.max, Math.floor(Number(v ?? 1)) || 1));
export const alchemyPct = (lv: number) => ALCHEMY.pct[alchemyLevel(lv) - 1];

/** Quanto uma poção restaura para quem tem `max` daquele recurso e Alquimia `lv`. */
export function potionAmount(kind: PotionKind, lv: number, max: number) {
  const v = Math.round(Math.max(0, max) * alchemyPct(lv));
  return kind === "hp" ? Math.max(ALCHEMY.minHeal, v) : Math.max(1, v);
}

/** Próximo nível de Alquimia: custo e requisito (null = já no máximo). */
export function nextAlchemy(lv: number) {
  const cur = alchemyLevel(lv);
  if (cur >= ALCHEMY.max) return null;
  return { level: cur + 1, cost: ALCHEMY.cost[cur], heroLevel: ALCHEMY.heroLevel[cur], pct: ALCHEMY.pct[cur] };
}
