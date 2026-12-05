import { RARE_RULES } from "./encounters";
import { elementOfArt, type Element } from "./elements";
export type Enemy = {
  id: string;
  name: string;
  minLevel: number;
  maxHp: number;
  atk: [number, number];
  def: number;
  agility: number;
  xp: number;
  gold: number;
  drop?: { item: string; chance: number };
  image: string;
  boss?: boolean;
  /** Inimigo exclusivo da história (não aparece na Caçada). */
  story?: boolean;
  /** Chance de envenenar / atordoar ao acertar. */
  traits?: { poison?: number; stun?: number };
  /** Elemento (elements.ts). Vem da família da arte se não for definido. */
  element?: Element;
  /** Errante (encontro raro, encounters.ts): versão de elite de um monstro da Caçada. */
  rare?: boolean;
};

const RAW: Enemy[] = [
  { id: "sombra_fraca", name: "Criatura das Sombras", minLevel: 1, maxHp: 60, atk: [5, 9], def: 2, agility: 6, xp: 18, gold: 6, image: "/assets/enemies/sombra_fraca-hd.webp", drop: { item: "pocao_vida", chance: 0.2 } },
  { id: "lobo_corrompido", name: "Lobo das Sombras", minLevel: 2, maxHp: 75, atk: [6, 11], def: 3, agility: 14, xp: 28, gold: 8, image: "/assets/enemies/lobo_corrompido-hd.webp" },
  { id: "culto_acolito", name: "Acólito do Olho Vazio", minLevel: 4, maxHp: 110, atk: [9, 15], def: 5, agility: 8, xp: 48, gold: 18, image: "/assets/enemies/culto_acolito-hd.webp", drop: { item: "pocao_vida", chance: 0.3 }, traits: { poison: 0.15 } },
  { id: "vulto_menor", name: "Vulto Atormentado", minLevel: 6, maxHp: 150, atk: [12, 20], def: 6, agility: 10, xp: 75, gold: 25, image: "/assets/enemies/vulto_menor-hd.webp", traits: { stun: 0.1 } },
  { id: "javali_corrompido", name: "Javali das Sombras", minLevel: 9, maxHp: 230, atk: [15, 24], def: 10, agility: 6, xp: 120, gold: 35, image: "/assets/enemies/javali_corrompido-hd.webp", drop: { item: "peitoral_anao", chance: 0.03 } },
  { id: "lider_cultista", name: "Mestre dos Rituais", minLevel: 14, maxHp: 420, atk: [22, 34], def: 14, agility: 12, xp: 320, gold: 120, image: "/assets/enemies/lider_cultista-hd.webp", boss: true, drop: { item: "tiara_lunar", chance: 0.06 } },
  { id: "escorpiao_ambar", name: "Escorpião Âmbar", minLevel: 11, maxHp: 300, atk: [18, 28], def: 16, agility: 11, xp: 170, gold: 50, image: "/assets/enemies/escorpiao_ambar-hd.webp", drop: { item: "pocao_vida", chance: 0.4 }, traits: { poison: 0.3 } },
  { id: "golem_gelo", name: "Golem de Gelo", minLevel: 16, maxHp: 520, atk: [24, 36], def: 24, agility: 5, xp: 260, gold: 80, image: "/assets/enemies/golem_gelo-hd.webp", drop: { item: "peitoral_anao", chance: 0.06 }, traits: { stun: 0.15 } },
  { id: "lorde_vorlag", name: "Lorde Vorlag, o Sombrio", minLevel: 20, maxHp: 780, atk: [30, 46], def: 22, agility: 16, xp: 600, gold: 220, image: "/assets/lord_vorlag_sombrio.webp", boss: true, drop: { item: "amuleto_serpente", chance: 0.04 }, traits: { stun: 0.12, poison: 0.15 } },
  { id: "serpente_abissal", name: "Serpente Abissal de Meria", minLevel: 25, maxHp: 1100, atk: [38, 58], def: 28, agility: 14, xp: 950, gold: 380, image: "/assets/enemies/serpente_abissal-hd.webp", boss: true, drop: { item: "amuleto_serpente", chance: 0.05 }, traits: { poison: 0.35 } },
  // ── Ato II: Ilhas Celestes e Fenda do Vazio ──
  { id: "harpia_tempestade", name: "Harpia da Tempestade", minLevel: 27, maxHp: 1150, atk: [40, 60], def: 26, agility: 22, xp: 1050, gold: 400, image: "/assets/enemies/harpia_tempestade-v2.webp", drop: { item: "botas_vento", chance: 0.02 }, traits: { stun: 0.1 } },
  { id: "sentinela_eter", name: "Sentinela de Éter", minLevel: 30, maxHp: 1500, atk: [44, 64], def: 36, agility: 8, xp: 1300, gold: 480, image: "/assets/enemies/sentinela_eter-v2.webp", drop: { item: "armadura_celeste", chance: 0.02 } },
  { id: "dragao_celeste", name: "Dragão Celeste", minLevel: 33, maxHp: 1900, atk: [52, 76], def: 34, agility: 16, xp: 2100, gold: 800, image: "/assets/enemies/dragao_celeste-v2.webp", boss: true, drop: { item: "lamina_aurora", chance: 0.05 }, traits: { stun: 0.12 } },
  { id: "espectro_vazio", name: "Espectro do Vazio", minLevel: 34, maxHp: 1600, atk: [54, 78], def: 30, agility: 20, xp: 1800, gold: 650, image: "/assets/enemies/espectro_vazio-v2.webp", drop: { item: "coroa_vorlag", chance: 0.02 }, traits: { poison: 0.25 } },
  { id: "devorador_estrelas", name: "Devorador de Estrelas", minLevel: 37, maxHp: 2100, atk: [60, 86], def: 40, agility: 12, xp: 2300, gold: 820, image: "/assets/enemies/devorador_estrelas-v2.webp", drop: { item: "tridente_meria", chance: 0.03 }, traits: { stun: 0.1 } },
  { id: "avatar_nyx", name: "Avatar de Nyx", minLevel: 40, maxHp: 2600, atk: [66, 94], def: 42, agility: 18, xp: 3600, gold: 1400, image: "/assets/enemies/avatar_nyx-v2.webp", boss: true, drop: { item: "olho_vazio", chance: 0.06 }, traits: { poison: 0.2, stun: 0.12 } },
  // ── Inimigos da história (únicos, mais fortes que os comuns do mesmo nível) ──
  { id: "story_batedor", name: "Batedor das Sombras", minLevel: 2, maxHp: 120, atk: [7, 11], def: 3, agility: 8, xp: 0, gold: 0, image: "/assets/enemies/sombra_fraca-hd.webp", story: true },
  { id: "story_alfa", name: "Alfa da Matilha Corrompida", minLevel: 4, maxHp: 170, atk: [11, 16], def: 5, agility: 15, xp: 0, gold: 0, image: "/assets/enemies/lobo_corrompido-hd.webp", story: true },
  { id: "story_sacerdote", name: "Sacerdote do Olho Vazio", minLevel: 6, maxHp: 230, atk: [14, 22], def: 7, agility: 9, xp: 0, gold: 0, image: "/assets/enemies/culto_acolito-hd.webp", story: true, traits: { poison: 0.25 } },
  { id: "story_guardiao", name: "Guardião Espectral", minLevel: 8, maxHp: 300, atk: [17, 26], def: 9, agility: 11, xp: 0, gold: 0, image: "/assets/enemies/vulto_menor-hd.webp", story: true, traits: { stun: 0.12 } },
  { id: "story_rainha", name: "Rainha Escorpião", minLevel: 11, maxHp: 900, atk: [22, 32], def: 16, agility: 11, xp: 0, gold: 0, image: "/assets/enemies/escorpiao_ambar-hd.webp", story: true, boss: true, traits: { poison: 0.3 } },
  { id: "story_mestre", name: "Mestre dos Rituais Desperto", minLevel: 14, maxHp: 900, atk: [26, 38], def: 15, agility: 12, xp: 0, gold: 0, image: "/assets/enemies/lider_cultista-hd.webp", story: true, boss: true, traits: { poison: 0.2 } },
  { id: "story_colosso", name: "Colosso das Agulhas", minLevel: 17, maxHp: 1100, atk: [30, 44], def: 26, agility: 5, xp: 0, gold: 0, image: "/assets/enemies/golem_gelo-hd.webp", story: true, boss: true, traits: { stun: 0.18 } },
  { id: "story_arauto", name: "Arauto do Abismo", minLevel: 18, maxHp: 1000, atk: [34, 50], def: 22, agility: 16, xp: 0, gold: 0, image: "/assets/raids/kraken.webp", story: true, boss: true, traits: { poison: 0.3 } },
  { id: "story_vorlag", name: "Lorde Vorlag, Desperto", minLevel: 21, maxHp: 1200, atk: [38, 56], def: 24, agility: 17, xp: 0, gold: 0, image: "/assets/lord_vorlag_sombrio.webp", story: true, boss: true, traits: { stun: 0.15, poison: 0.15 } },
  { id: "story_meria", name: "Meria, a Serpente Primordial", minLevel: 23, maxHp: 1400, atk: [42, 62], def: 28, agility: 15, xp: 0, gold: 0, image: "/assets/enemies/serpente_abissal-hd.webp", story: true, boss: true, traits: { poison: 0.35, stun: 0.1 } },
  { id: "story_rainha_harpia", name: "Rainha das Harpias", minLevel: 26, maxHp: 1600, atk: [46, 66], def: 28, agility: 22, xp: 0, gold: 0, image: "/assets/enemies/harpia_tempestade-v2.webp", story: true, boss: true, traits: { stun: 0.12 } },
  { id: "story_sentinela", name: "Sentinela Ancestral", minLevel: 29, maxHp: 1800, atk: [50, 70], def: 38, agility: 9, xp: 0, gold: 0, image: "/assets/enemies/sentinela_eter-v2.webp", story: true, boss: true },
  { id: "story_aurion", name: "Aurion, o Dragão Celeste", minLevel: 32, maxHp: 2100, atk: [56, 80], def: 36, agility: 16, xp: 0, gold: 0, image: "/assets/enemies/dragao_celeste-v2.webp", story: true, boss: true, traits: { stun: 0.15 } },
  { id: "story_arauto_vazio", name: "Arauto do Vazio", minLevel: 35, maxHp: 2200, atk: [60, 86], def: 34, agility: 20, xp: 0, gold: 0, image: "/assets/enemies/espectro_vazio-v2.webp", story: true, boss: true, traits: { poison: 0.3 } },
  { id: "story_nyx", name: "Nyx, o Olho Vazio", minLevel: 38, maxHp: 2800, atk: [66, 96], def: 40, agility: 18, xp: 0, gold: 0, image: "/assets/enemies/avatar_nyx-v2.webp", story: true, boss: true, traits: { poison: 0.25, stun: 0.15 } },
  // Trechos da história: 2 lutas antes do chefe de cada capítulo (liberadas no nível do capítulo anterior).
  { id: "tr_vigia_sombrio", name: "Vigia Sombrio", minLevel: 1, maxHp: 71, atk: [6, 9], def: 2, agility: 8, xp: 27, gold: 9, image: "/assets/enemies/sombra_fraca-hd.webp", story: true },
  { id: "tr_sombra_portao", name: "Sombra do Portão", minLevel: 1, maxHp: 71, atk: [6, 9], def: 2, agility: 8, xp: 27, gold: 9, image: "/assets/enemies/sombra_fraca-hd.webp", story: true },
  { id: "tr_lobo_raivoso", name: "Lobo Raivoso", minLevel: 1, maxHp: 71, atk: [6, 9], def: 2, agility: 8, xp: 27, gold: 9, image: "/assets/enemies/lobo_corrompido-hd.webp", story: true },
  { id: "tr_lobo_sentinela", name: "Sentinela da Matilha", minLevel: 1, maxHp: 71, atk: [6, 9], def: 2, agility: 8, xp: 27, gold: 9, image: "/assets/enemies/lobo_corrompido-hd.webp", story: true },
  { id: "tr_acolito_floresta", name: "Acólito da Floresta", minLevel: 3, maxHp: 123, atk: [9, 14], def: 4, agility: 9, xp: 57, gold: 20, image: "/assets/enemies/culto_acolito-hd.webp", story: true, traits: {poison: 0.15} },
  { id: "tr_vulto_ruinas", name: "Vulto das Ruínas", minLevel: 3, maxHp: 123, atk: [9, 14], def: 4, agility: 9, xp: 57, gold: 20, image: "/assets/enemies/vulto_menor-hd.webp", story: true },
  { id: "tr_javali_sagrado", name: "Javali Corrompido do Carvalho", minLevel: 5, maxHp: 175, atk: [12, 19], def: 6, agility: 9, xp: 104, gold: 32, image: "/assets/enemies/javali_corrompido-hd.webp", story: true },
  { id: "tr_vulto_selo", name: "Eco do Selo", minLevel: 5, maxHp: 175, atk: [12, 19], def: 6, agility: 9, xp: 104, gold: 32, image: "/assets/enemies/vulto_menor-hd.webp", story: true, traits: {stun: 0.08} },
  { id: "tr_escorpiao_duna", name: "Escorpião das Dunas", minLevel: 7, maxHp: 227, atk: [15, 23], def: 8, agility: 10, xp: 250, gold: 42, image: "/assets/enemies/escorpiao_ambar-hd.webp", story: true, traits: {poison: 0.15} },
  { id: "tr_saqueador_ambar", name: "Saqueador do Culto", minLevel: 7, maxHp: 227, atk: [15, 23], def: 8, agility: 10, xp: 250, gold: 42, image: "/assets/enemies/culto_acolito-hd.webp", story: true },
  { id: "tr_acolito_ritual", name: "Acólito do Ritual", minLevel: 10, maxHp: 305, atk: [20, 30], def: 11, agility: 11, xp: 647, gold: 64, image: "/assets/enemies/culto_acolito-hd.webp", story: true, traits: {poison: 0.15} },
  { id: "tr_guarda_mestre", name: "Guarda do Mestre", minLevel: 10, maxHp: 305, atk: [20, 30], def: 11, agility: 11, xp: 647, gold: 64, image: "/assets/enemies/lider_cultista-hd.webp", story: true },
  { id: "tr_golem_menor", name: "Golem de Gelo Menor", minLevel: 12, maxHp: 357, atk: [23, 35], def: 13, agility: 12, xp: 1308, gold: 84, image: "/assets/enemies/golem_gelo-hd.webp", story: true, traits: {stun: 0.08} },
  { id: "tr_lobo_gelo", name: "Lobo da Nevasca", minLevel: 12, maxHp: 357, atk: [23, 35], def: 13, agility: 12, xp: 1308, gold: 84, image: "/assets/enemies/lobo_corrompido-hd.webp", story: true },
  { id: "tr_cultista_gelo", name: "Cultista das Agulhas", minLevel: 15, maxHp: 435, atk: [28, 41], def: 16, agility: 13, xp: 2287, gold: 111, image: "/assets/enemies/lider_cultista-hd.webp", story: true, traits: {poison: 0.15} },
  { id: "tr_espreitador_abismo", name: "Espreitador do Abismo", minLevel: 15, maxHp: 435, atk: [28, 41], def: 16, agility: 13, xp: 2287, gold: 111, image: "/assets/enemies/espectro_vazio-v2.webp", story: true },
  { id: "tr_guarda_trono", name: "Guarda do Trono", minLevel: 18, maxHp: 513, atk: [32, 48], def: 19, agility: 14, xp: 3635, gold: 207, image: "/assets/lord_vorlag_sombrio.webp", story: true },
  { id: "tr_serpe_menor", name: "Serpe de Meria", minLevel: 18, maxHp: 513, atk: [32, 48], def: 19, agility: 14, xp: 3635, gold: 207, image: "/assets/enemies/serpente_abissal-hd.webp", story: true, traits: {poison: 0.2} },
  { id: "tr_cria_meria", name: "Cria de Meria", minLevel: 21, maxHp: 591, atk: [37, 55], def: 21, agility: 15, xp: 5397, gold: 338, image: "/assets/enemies/serpente_abissal-hd.webp", story: true, traits: {poison: 0.2} },
  { id: "tr_vorlag_eco", name: "Eco de Vorlag", minLevel: 21, maxHp: 591, atk: [37, 55], def: 21, agility: 15, xp: 5397, gold: 338, image: "/assets/lord_vorlag_sombrio.webp", story: true, traits: {stun: 0.1} },
  { id: "tr_harpia_jovem", name: "Harpia Jovem", minLevel: 23, maxHp: 643, atk: [40, 60], def: 23, agility: 15, xp: 7620, gold: 425, image: "/assets/enemies/harpia_tempestade-v2.webp", story: true },
  { id: "tr_harpia_batedora", name: "Batedora das Harpias", minLevel: 23, maxHp: 643, atk: [40, 60], def: 23, agility: 15, xp: 7620, gold: 425, image: "/assets/enemies/harpia_tempestade-v2.webp", story: true, traits: {stun: 0.08} },
  { id: "tr_sentinela_ponte", name: "Sentinela da Ponte", minLevel: 24, maxHp: 669, atk: [41, 62], def: 24, agility: 16, xp: 8471, gold: 469, image: "/assets/enemies/sentinela_eter-v2.webp", story: true },
  { id: "tr_harpia_tempestade", name: "Harpia da Tempestade Furiosa", minLevel: 24, maxHp: 669, atk: [41, 62], def: 24, agility: 16, xp: 8471, gold: 469, image: "/assets/enemies/harpia_tempestade-v2.webp", story: true, traits: {stun: 0.1} },
  { id: "tr_draconato", name: "Draconato Celeste", minLevel: 27, maxHp: 747, atk: [46, 69], def: 27, agility: 17, xp: 11373, gold: 600, image: "/assets/enemies/dragao_celeste-v2.webp", story: true },
  { id: "tr_sentinela_ninho", name: "Guardião do Ninho", minLevel: 27, maxHp: 747, atk: [46, 69], def: 27, agility: 17, xp: 11373, gold: 600, image: "/assets/enemies/sentinela_eter-v2.webp", story: true },
  { id: "tr_espectro_fenda", name: "Espectro da Fenda", minLevel: 30, maxHp: 825, atk: [50, 76], def: 30, agility: 18, xp: 14834, gold: 720, image: "/assets/enemies/espectro_vazio-v2.webp", story: true, traits: {poison: 0.15} },
  { id: "tr_devorador_menor", name: "Devorador Menor", minLevel: 30, maxHp: 825, atk: [50, 76], def: 30, agility: 18, xp: 14834, gold: 720, image: "/assets/enemies/devorador_estrelas-v2.webp", story: true },
  { id: "tr_arauto_nyx", name: "Arauto de Nyx", minLevel: 33, maxHp: 903, atk: [55, 82], def: 33, agility: 19, xp: 18894, gold: 911, image: "/assets/enemies/espectro_vazio-v2.webp", story: true, traits: {poison: 0.2} },
  { id: "tr_devorador_estrelas", name: "Devorador de Estrelas Faminto", minLevel: 33, maxHp: 903, atk: [55, 82], def: 33, agility: 19, xp: 18894, gold: 911, image: "/assets/enemies/devorador_estrelas-v2.webp", story: true, traits: {stun: 0.1} },
];

// Balanceamento: os atributos vêm de uma curva por nível (o "inimigo padrão"
// do nível recomendado) vezes a personalidade de cada inimigo. Os números do
// RAW servem só como proporção entre vida/ataque/defesa. Calibrado por simulação
// (scripts de teste): comuns ~90% de vitória, chefes ~55–75% no nível recomendado.
const K = { hp: 100, hpL: 28, atk: 14, atkL: 3.6, def: 1, defL: 0.9, bossHp: 1.3, bossAtk: 0.85 };

/**
 * Caçada e Errantes: o herói fica bem mais forte com o nível (equipamento, talentos, pet, guilda),
 * então os monstros da Caçada ganham vida e ataque extras em TODOS os níveis:
 *  • desde o nível 1 (`base`), crescendo até o nível `full` (`grow`) e, depois, devagar (`late`, por nível);
 *  • chefes ganham uma parte menor (`boss`), porque já são mais fortes por natureza.
 */
export const HUNT_POWER = {
  base: { hp: 0.15, atk: 0.06 },
  grow: { hp: 0.3, atk: 0.1 },
  late: { hp: 0, atk: 0 },
  full: 13,
  boss: 0.25,
} as const;
const huntBoost = (e: Enemy) => {
  if (e.story && !e.rare) return { hp: 1, atk: 1 };
  const P = HUNT_POWER;
  const f = Math.min(1, Math.max(0, (e.minLevel - 1) / (P.full - 1)));
  const late = Math.max(0, e.minLevel - P.full);
  const k = e.boss ? P.boss : 1;
  return {
    hp: 1 + k * (P.base.hp + P.grow.hp * f + P.late.hp * late),
    atk: 1 + k * (P.base.atk + P.grow.atk * f + P.late.atk * late),
  };
};

/**
 * Dificuldade geral de TODOS os monstros (Caçada, Errantes, Masmorras, História e trechos):
 * multiplica vida e ataque depois de todo o resto. 1 = como era; 1.2 = 20% mais forte.
 * Dez/2026: +15% em vida e ataque sobre o ajuste anterior (vida 1.2, ataque 1.1).
 */
export const MONSTER_DIFFICULTY = { hp: 1.38, atk: 1.265 } as const;

function tune(e: Enemy, scaled = false): Enemy {
  const L = e.minLevel;
  const hp = (K.hp + K.hpL * L) * (e.boss ? K.bossHp : 1);
  const atkMid = (K.atk + K.atkL * L) * (e.boss ? K.bossAtk : 1);
  // Personalidade: proporções relativas da tabela RAW (ex.: golem = muita defesa, lobo = rápido).
  const ref = RAW_REF(L);
  let hpP = e.maxHp / ref.hp, atkP = (e.atk[0] + e.atk[1]) / 2 / ref.atk;
  const defP = (e.def + 1) / ref.def;
  // Monstro escalado: mantém o jeito dele, mas um bicho "fraquinho" não fica fraco demais no nível alto.
  if (scaled) { hpP = Math.max(0.9, hpP); atkP = Math.max(0.9, atkP); }
  const b = huntBoost(e);
  const mid = atkMid * Math.sqrt(atkP) * b.atk * MONSTER_DIFFICULTY.atk;
  return {
    ...e,
    element: e.element ?? elementOfArt(e.image),
    maxHp: Math.round(hp * Math.sqrt(e.boss ? Math.min(1, hpP) : hpP) * b.hp * MONSTER_DIFFICULTY.hp),
    atk: [Math.round(mid * 0.8), Math.round(mid * 1.2)],
    def: Math.round((K.def + K.defL * L) * Math.sqrt(defP)),
  };
}
// Curva aproximada que gerou a tabela RAW original (para extrair as proporções).
function RAW_REF(L: number) { return { hp: 45 + 26 * L, atk: 6 + 1.9 * L, def: 1.5 + 0.95 * L }; }

// Errantes: versão de elite de cada monstro da Caçada (aparecem só como encontro raro; ocultos da lista).
const RARE_RAW: Enemy[] = RAW.filter((e) => !e.story).map((e) => ({
  ...e, id: `rare_${e.id}`, name: `${e.name} Errante`, rare: true, story: true, drop: undefined,
  minLevel: e.minLevel + RARE_RULES.levelUp,
  maxHp: Math.round(e.maxHp * RARE_RULES.statMult),
  atk: [Math.round(e.atk[0] * RARE_RULES.statMult), Math.round(e.atk[1] * RARE_RULES.statMult)],
  xp: e.xp * RARE_RULES.xpMult, gold: e.gold * RARE_RULES.goldMult,
}));

export const ENEMIES: Enemy[] = [...RAW, ...RARE_RAW].map((e) => tune(e));
/** Errantes na ordem fixa (o índice é o que fica salvo no banco). */
export const RARE_ENEMIES = ENEMIES.filter((e) => e.rare);
export const rareOf = (baseId: string) => RARE_ENEMIES.findIndex((e) => e.id === `rare_${baseId}`);

export const ENEMY_BY_ID = Object.fromEntries(ENEMIES.map((e) => [e.id, e]));

// ── Escala por nível (Caçada e Errantes) ────────────────────────────
// Um monstro mais fraco que o herói "sobe" até perto do nível dele: mesma personalidade
// (o golem continua com muita defesa, o lobo continua rápido), mas vida/ataque/defesa do nível novo.
// XP e ouro sobem junto, então caçar qualquer monstro continua valendo a pena.
export const SCALE = {
  /** O monstro fica no máximo este número de níveis abaixo do herói. */
  gap: 1,
} as const;
const RAW_BY_ID: Record<string, Enemy> = Object.fromEntries([...RAW, ...RARE_RAW].map((e) => [e.id, e]));

/** Nível em que o monstro luta contra um herói deste nível (nunca abaixo do nível dele). */
export const huntLevel = (e: Enemy, heroLevel: number) => Math.max(e.minLevel, heroLevel - SCALE.gap);

/** O monstro no nível `level` (sem mudar quem ele é). Nível igual ao dele = ele mesmo. */
export function enemyAt(e: Enemy, level: number): Enemy {
  const raw = RAW_BY_ID[e.id];
  if (!raw || level <= e.minLevel) return e;
  const t = tune({ ...raw, minLevel: level }, true);
  // Recompensa proporcional ao esforço (vida × ataque do monstro escalado).
  const effort = (t.maxHp * (t.atk[0] + t.atk[1])) / (e.maxHp * (e.atk[0] + e.atk[1]));
  const k = Math.sqrt(effort);
  return { ...t, minLevel: level, xp: Math.round(e.xp * k), gold: Math.round(e.gold * k) };
}
