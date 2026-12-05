import type { LogEntry } from "@/lib/game/combat";
import type { Element } from "@/lib/game/elements";
import manifest from "./manifest.json";

// Mapa "o que aconteceu na luta → efeito visual". Os arquivos vêm do projeto Remotion em /fx
// (cd fx && npm run render:all gera public/fx/<id>.webp e manifest.json).
// Para um poder novo: crie a composição em fx/src/Root.tsx com o id, renderize e ponha o id aqui.

export type FxId = keyof typeof manifest;
export const FX_MANIFEST = manifest as Record<FxId, { frames: number; fps: number }>;
export const fxUrl = (id: FxId) => `/fx/${id}.webp`;
export const fxDuration = (id: FxId) => FX_MANIFEST[id].frames / FX_MANIFEST[id].fps;

/** Habilidade (id em skills.ts) → efeito próprio. Habilidades fora do mapa usam o golpe básico por enquanto. */
export const SKILL_FX: Partial<Record<string, FxId>> = {
  t_centelha: "t-centelha",
};

/** Habilidade racial (por raça, a mesma do poder de nome igual). */
export const RACIAL_FX: Partial<Record<string, FxId>> = {
  aetheliano: "t-centelha",
};

const CLAW: Record<Element, FxId> = {
  fogo: "claw-fogo", agua: "claw-agua", terra: "claw-terra", ar: "claw-ar", luz: "claw-luz", sombra: "claw-sombra",
};

export type FxContext = { enemyElement?: Element | null; race?: string };

/** Efeito de uma entrada do registro do turno (ou nada, se ela não tem animação própria). */
export function fxFor(l: LogEntry, c: FxContext): FxId | undefined {
  if (l.action === "potion") return "potion";
  if (l.miss || l.action === "poison" || l.action === "stunned" || l.action === "pet" || l.action === "defend") return undefined;
  if (l.actor === "enemy") return l.dmg ? (c.enemyElement ? CLAW[c.enemyElement] : "claw-neutro") : undefined;
  const own = l.skillId ? SKILL_FX[l.skillId] : l.action === "racial" && c.race ? RACIAL_FX[c.race] : undefined;
  if (own) return own;
  if (!l.dmg) return undefined;
  return l.crit ? "slash-crit" : "slash";
}

/** Efeitos que a luta pode usar: carregados antes para não piscar na primeira vez. */
export function battleFxIds(skillIds: string[], c: FxContext): FxId[] {
  const ids = new Set<FxId>(["slash", "slash-crit", "potion", c.enemyElement ? CLAW[c.enemyElement] : "claw-neutro"]);
  for (const s of skillIds) { const f = SKILL_FX[s]; if (f) ids.add(f); }
  const r = c.race ? RACIAL_FX[c.race] : undefined;
  if (r) ids.add(r);
  return [...ids];
}

const loaded = new Set<string>();
export function preloadFx(ids: FxId[]) {
  if (typeof window === "undefined") return;
  for (const id of ids) {
    if (loaded.has(id)) continue;
    loaded.add(id);
    const img = new window.Image();
    img.decoding = "async";
    img.src = fxUrl(id);
  }
}
