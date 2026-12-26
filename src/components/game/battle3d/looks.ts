import { ENEMIES, ENEMY_BY_ID } from "@/lib/game/enemies";

// Quem aparece no palco 3D: qual arquivo GLB usar e, sem arquivo, como é o boneco provisório.
// Este arquivo não importa a biblioteca 3D (ela só é baixada quando a batalha abre).

export type Weapon = "sword" | "axe" | "hammer" | "bow" | "staff" | "dagger";
export type Look = {
  kind: "humanoid" | "beast" | "wraith" | "serpent";
  /** Cor principal (roupa, pelo, escama) e secundária (pele, detalhe). */
  main: string;
  accent: string;
  /** Altura em unidades do palco (herói humano = 1,8). */
  height: number;
  /** Largura do corpo (1 = normal). */
  bulk?: number;
  /** Olhos brilhantes. */
  eye?: string;
  hair?: string;
  longHair?: boolean;
  beard?: boolean;
  hood?: boolean;
  wings?: boolean;
  tusks?: boolean;
  stinger?: boolean;
  weapon?: Weapon;
};
export type Fighter3D = { url: string | null; look: Look };

const HERO: Record<string, Look> = {
  humano: { kind: "humanoid", main: "#b8a77c", accent: "#c98f68", height: 1.8, hair: "#2e1d14", weapon: "sword" },
  elfo: { kind: "humanoid", main: "#3f7a4d", accent: "#e2b896", height: 1.9, bulk: 0.85, hair: "#d9c27a", longHair: true, weapon: "bow" },
  anao: { kind: "humanoid", main: "#7a4a2b", accent: "#c98a63", height: 1.4, bulk: 1.4, hair: "#a5451f", beard: true, weapon: "hammer" },
  gronar: { kind: "humanoid", main: "#5b3a2a", accent: "#7d8f5a", height: 2.1, bulk: 1.35, hair: "#1c1512", tusks: true, weapon: "axe" },
  aetheliano: { kind: "humanoid", main: "#4b3c9c", accent: "#a9b8ea", height: 1.85, bulk: 0.85, hair: "#e8ecff", eye: "#9fd4ff", longHair: true, weapon: "staff" },
};

const ENEMY: Record<string, Look> = {
  sombra_fraca: { kind: "wraith", main: "#2a1f3d", accent: "#4a3470", height: 1.8, eye: "#b45cff" },
  lobo_corrompido: { kind: "beast", main: "#3a3350", accent: "#221b2e", height: 1.35, eye: "#c06bff" },
  culto_acolito: { kind: "humanoid", main: "#35313c", accent: "#8a6f5a", height: 1.8, eye: "#ff9a4a", hood: true, weapon: "dagger" },
  vulto_menor: { kind: "wraith", main: "#4f6a80", accent: "#8fb6cc", height: 1.9, eye: "#bff0ff" },
  javali_corrompido: { kind: "beast", main: "#4a3328", accent: "#2b1c16", height: 1.35, bulk: 1.45, eye: "#ff5a3c", tusks: true },
  lider_cultista: { kind: "humanoid", main: "#5a1f33", accent: "#8a6f5a", height: 2, bulk: 1.1, eye: "#ff4a6a", hood: true, weapon: "staff" },
  escorpiao_ambar: { kind: "beast", main: "#b8782a", accent: "#7a4a18", height: 1.3, bulk: 1.5, eye: "#ffe08a", stinger: true },
  golem_gelo: { kind: "humanoid", main: "#5d7f96", accent: "#9fd8ee", height: 2.35, bulk: 1.75, eye: "#4be8ff" },
  lorde_vorlag: { kind: "humanoid", main: "#2b2436", accent: "#6d6480", height: 2.3, bulk: 1.3, eye: "#ff3b3b", hood: true, weapon: "sword" },
  serpente_abissal: { kind: "serpent", main: "#1f6f78", accent: "#7fd6c8", height: 2.3, eye: "#b7ff6a" },
  harpia_tempestade: { kind: "humanoid", main: "#4f6fa8", accent: "#d8c0a8", height: 1.9, bulk: 0.85, eye: "#ffe45c", hair: "#cfe0ff", longHair: true, wings: true },
  sentinela_eter: { kind: "humanoid", main: "#a58f5a", accent: "#e8dcae", height: 2.3, bulk: 1.45, eye: "#7fe9ff", weapon: "hammer" },
  dragao_celeste: { kind: "beast", main: "#5f8fd0", accent: "#e8dcae", height: 2, bulk: 1.3, eye: "#ffe45c", wings: true },
  espectro_vazio: { kind: "wraith", main: "#1d1538", accent: "#5b3bb0", height: 2.1, eye: "#e05cff" },
  devorador_estrelas: { kind: "serpent", main: "#33205c", accent: "#c98aff", height: 2.2, bulk: 1.35, eye: "#ffd36a" },
  avatar_nyx: { kind: "wraith", main: "#3a1650", accent: "#a34bd6", height: 2.4, bulk: 1.15, eye: "#ffffff" },
  story_arauto: { kind: "serpent", main: "#3b4f6b", accent: "#a85a7a", height: 2.4, bulk: 1.3, eye: "#ffb03b" },
};

// Lista de arquivos de public/models (next.config.ts lê a pasta ao iniciar/compilar): "id:versão,id:versão".
const MODELS = new Map((process.env.BATTLE_MODELS ?? "").split(",").filter(Boolean).map((s) => s.split(":") as [string, string]));

/** Primeiro id da lista que tem GLB (a versão na URL evita modelo antigo no cache). */
const urlOf = (ids: string[]) => {
  const id = ids.find((x) => MODELS.has(x));
  return id ? `/models/${id}.glb` + `?v=${MODELS.get(id)}` : null;
};

/** Herói: public/models/<raça>_<male|female>.glb */
export function heroFighter(race: string, gender: string): Fighter3D {
  const base = HERO[race] ?? HERO.humano;
  const look = gender === "female" ? { ...base, height: base.height * 0.95, bulk: (base.bulk ?? 1) * 0.88, longHair: true, beard: false } : base;
  return { url: urlOf([`${race}_${gender}`]), look };
}

/** Monstro da Caçada que tem a mesma arte (o lobo da história e o Errante usam o modelo do lobo). */
export function artFamily(enemyId: string): string {
  const image = ENEMY_BY_ID[enemyId]?.image;
  return ENEMIES.find((e) => e.image === image)?.id ?? enemyId;
}

/** Inimigo: public/models/<id>.glb; sem ele, o GLB do monstro com a mesma arte. */
export function enemyFighter(enemyId: string): Fighter3D {
  const family = artFamily(enemyId);
  return { url: urlOf([enemyId, family]), look: ENEMY[family] ?? ENEMY.sombra_fraca };
}
