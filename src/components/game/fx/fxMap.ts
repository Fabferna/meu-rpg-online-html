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

/** Habilidade (id em skills.ts) → efeito próprio. Cada poder tem o seu; nenhum repete o de outro. */
export const SKILL_FX: Partial<Record<string, FxId>> = {
  h_adaptavel: "h-adaptavel", h_demolidor: "h-demolidor", h_estandarte: "h-estandarte", h_comando: "h-comando", h_campeao: "h-campeao",
  e_flecha: "e-flecha", e_passo: "e-passo", e_comunhao: "e-comunhao", e_chuva: "e-chuva", e_vinculo: "e-vinculo",
  a_pele: "a-pele", a_martelo: "a-martelo", a_rugido: "a-rugido", a_sangue: "a-sangue", a_sismico: "a-sismico",
  g_furia: "g-furia", g_rugido: "g-rugido", g_demolidor: "g-demolidor", g_vinculo: "g-vinculo", g_massacre: "g-massacre",
  t_centelha: "t-centelha", t_canalizar: "t-canalizar", t_eterea: "t-eterea", t_maldicao: "t-maldicao", t_primordial: "t-primordial",
};

/** Habilidade racial (racial.ts): é o mesmo poder de nome igual da raça, então usa o mesmo efeito. */
export const RACIAL_FX: Partial<Record<string, FxId>> = {
  humano: "h-adaptavel", elfo: "e-flecha", anao: "a-pele", gronar: "g-furia", aetheliano: "t-centelha",
};

/** Pets (pets.ts) → efeito da habilidade deles. */
export const PET_FX: Partial<Record<string, FxId>> = {
  lobo: "pet-lobo", coruja: "pet-coruja", tartaruga: "pet-tartaruga", fenix: "pet-fenix",
};

const CLAW: Record<Element, FxId> = {
  fogo: "claw-fogo", agua: "claw-agua", terra: "claw-terra", ar: "claw-ar", luz: "claw-luz", sombra: "claw-sombra",
};

export type FxContext = { enemyElement?: Element | null; race?: string; petId?: string | null };

/** Efeito de uma entrada do registro do turno (ou nada, se ela não tem animação). */
export function fxFor(l: LogEntry, c: FxContext): FxId | undefined {
  if (l.action === "potion") return l.potion === "mp" ? "potion-mana" : l.potion === "sp" ? "potion-stamina" : "potion";
  if (l.action === "defend") return "defend";
  if (l.action === "poison") return "poison";
  if (l.action === "stunned") return "stun";
  if (l.action === "pet") return l.petId ? PET_FX[l.petId] : undefined;
  if (l.miss) return "dodge";
  const own = l.skillId ? SKILL_FX[l.skillId] : l.action === "racial" && l.actor === "player" && c.race ? RACIAL_FX[c.race] : undefined;
  if (own) return own;
  if (!l.dmg) return undefined;
  if (l.actor === "enemy") return c.enemyElement ? CLAW[c.enemyElement] : "claw-neutro";
  return l.crit ? "slash-crit" : "slash";
}

/** Efeitos que a luta pode usar: carregados antes para não piscar na primeira vez. */
export function battleFxIds(skillIds: string[], c: FxContext): FxId[] {
  const ids = new Set<FxId>(["slash", "slash-crit", "potion", "potion-mana", "potion-stamina", "defend", "dodge", "poison", "stun", "ko", c.enemyElement ? CLAW[c.enemyElement] : "claw-neutro"]);
  for (const s of skillIds) { const f = SKILL_FX[s]; if (f) ids.add(f); }
  const r = c.race ? RACIAL_FX[c.race] : undefined;
  if (r) ids.add(r);
  const pet = c.petId ? PET_FX[c.petId] : undefined;
  if (pet) ids.add(pet);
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

/** Golpe de chefe (Chefe Mundial / de Guilda): o servidor só diz se foi habilidade, crítico ou erro. */
export const strikeFx = (h: { miss: boolean; crit: boolean; skill: boolean }): FxId =>
  h.miss ? "dodge" : h.skill ? "skill-strike" : h.crit ? "slash-crit" : "slash";
export const BOSS_FX: FxId[] = ["slash", "slash-crit", "skill-strike", "dodge", "ko"];
