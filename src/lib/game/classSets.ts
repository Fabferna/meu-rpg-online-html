// Conjuntos de classe: para cada raça, 2 linhas (estilos de jogo diferentes) em 3 níveis (12, 22 e 32).
// Cada conjunto tem 5 peças (arma, elmo, armadura, botas e acessório) e bônus com 2, 3 e 5 peças.
// As duas linhas do mesmo nível têm o MESMO poder total, só que distribuído em atributos diferentes
// (ex.: humano ofensivo × humano defensivo), para o jogador escolher o estilo e não só "o mais forte".
// Tudo é gerado a partir de modelos do nível 12 (×1,65 no nível 22 e ×2,35 no nível 32).
// Artes: geradas no Canva (public/assets/items/sets/<id>-v2.webp; o sufixo -v2 força recarregar o cache).
import type { RaceId } from "./data";
import type { ItemBonus, WeaponType, Weight } from "./gear";

type Stats = ItemBonus;
type Slot = "weapon" | "helmet" | "armor" | "boots" | "accessory";
type Rarity = "rare" | "epic" | "legendary";

/** Item gerado (mesmo formato de ItemDef em items.ts, sem importar valores para evitar ciclo). */
export type ClassSetItem = {
  id: string; name: string; rarity: Rarity; slot: Slot; stats: Stats; image: string;
  buy: number; minLevel: number; sell: number; affinity: string[]; weapon?: WeaponType; weight?: Weight;
};
export type ClassSet = { id: string; name: string; pieces: string[]; bonus: { 2: Stats; 3: Stats; 5: Stats } };

type Tier = { level: number; rarity: Rarity; mult: number; buy: number; sell: number };
export const CLASS_SET_TIERS: Tier[] = [
  { level: 12, rarity: "rare", mult: 1, buy: 1900, sell: 630 },
  { level: 22, rarity: "epic", mult: 1.65, buy: 5600, sell: 1850 },
  { level: 32, rarity: "legendary", mult: 2.35, buy: 13500, sell: 3400 },
];

type Line = {
  race: RaceId;
  /** Estilo da linha (aparece na descrição do conjunto). */
  style: string;
  weapon: WeaponType;
  weight: Weight;
  /** Nome de cada peça (sem o tema). */
  noun: Record<Slot, string>;
  /** Atributos de cada peça no nível 12. */
  base: Record<Slot, Stats>;
  /** Bônus de conjunto no nível 12. */
  bonus: { 2: Stats; 3: Stats; 5: Stats };
  /** Tema de cada nível: [id, "do Leão Rubro", descrição visual usada no prompt da arte do Canva]. */
  themes: [string, string, string][];
};

const LINES: Line[] = [
  // ── Humano: espada, peças médias ──
  {
    race: "humano", style: "Ofensivo (FOR e ataque)", weapon: "espada", weight: "media",
    noun: { weapon: "Espada", helmet: "Elmo", armor: "Couraça", boots: "Botas", accessory: "Brasão" },
    base: { weapon: { atk: 11, str: 3 }, helmet: { def: 3, str: 1 }, armor: { def: 6, str: 2 }, boots: { def: 3, dex: 1 }, accessory: { str: 3, atk: 2, dex: 1 } },
    bonus: { 2: { str: 2 }, 3: { str: 3, atk: 2 }, 5: { str: 5, atk: 4, dex: 2 } },
    themes: [
      ["leao_rubro", "do Leão Rubro", "polished steel with crimson enamel and golden lion motifs"],
      ["coroa_solar", "da Coroa Solar", "radiant gold and white steel with sun-ray engravings and warm glowing light"],
      ["imperador_dourado", "do Imperador Dourado", "legendary imperial gold with royal purple gems and a majestic golden aura"],
    ],
  },
  {
    race: "humano", style: "Defensivo (CON e defesa)", weapon: "espada", weight: "media",
    noun: { weapon: "Gládio", helmet: "Elmo", armor: "Couraça", boots: "Botas", accessory: "Medalhão" },
    base: { weapon: { atk: 10, dex: 2, con: 1 }, helmet: { def: 4, con: 1 }, armor: { def: 8, con: 2 }, boots: { def: 4, dex: 1 }, accessory: { con: 4, def: 2 } },
    bonus: { 2: { def: 2 }, 3: { def: 3, con: 2 }, 5: { def: 5, con: 4, dex: 2 } },
    themes: [
      ["guarda_prateada", "da Guarda Prateada", "bright silver steel with blue cloth trim and a shield crest"],
      ["juramento_sagrado", "do Juramento Sagrado", "white and silver holy knight steel with golden trim and soft blue holy glow"],
      ["paladino_eterno", "do Paladino Eterno", "legendary shining platinum paladin design with sapphire gems and angelic wings motifs, holy light aura"],
    ],
  },
  // ── Elfo: arco, peças leves ──
  {
    race: "elfo", style: "Caçador (DES e ataque)", weapon: "arco", weight: "leve",
    noun: { weapon: "Arco", helmet: "Capuz", armor: "Gibão", boots: "Botas", accessory: "Anel" },
    base: { weapon: { atk: 11, dex: 3 }, helmet: { def: 2, dex: 2 }, armor: { def: 4, dex: 3 }, boots: { def: 2, dex: 2 }, accessory: { dex: 4, atk: 2 } },
    bonus: { 2: { dex: 2 }, 3: { dex: 4, atk: 2 }, 5: { dex: 6, atk: 4 } },
    themes: [
      ["falcao_verde", "do Falcão Verde", "elven green leather and dark wood with falcon feathers"],
      ["luar_prateado", "do Luar Prateado", "midnight blue elven leather with silver crescent moon ornaments and pale moonlight glow"],
      ["estrela_cadente", "da Estrela Cadente", "legendary elven starlight design, deep violet and silver with glowing falling-star trails and sparkles"],
    ],
  },
  {
    race: "elfo", style: "Druida (DES, INT e CON)", weapon: "arco", weight: "leve",
    noun: { weapon: "Arco", helmet: "Tiara", armor: "Manto", boots: "Sandálias", accessory: "Pingente" },
    base: { weapon: { atk: 10, dex: 2, intel: 2 }, helmet: { def: 2, intel: 2, dex: 1 }, armor: { def: 5, dex: 1, intel: 2, con: 1 }, boots: { def: 2, dex: 1, con: 1 }, accessory: { dex: 2, intel: 3, con: 2 } },
    bonus: { 2: { dex: 1, intel: 1 }, 3: { dex: 2, intel: 2, con: 2 }, 5: { dex: 4, intel: 3, con: 3, def: 2 } },
    themes: [
      ["bosque_antigo", "do Bosque Antigo", "living wood, vines and green leaves with small amber gems"],
      ["raiz_sagrada", "da Raiz Sagrada", "twisted sacred roots and moss with glowing emerald runes and fireflies"],
      ["arvore_mae", "da Árvore-Mãe", "legendary golden-white world tree wood with blooming flowers and radiant emerald spirit glow"],
    ],
  },
  // ── Anão: martelo/machado, peças pesadas ──
  {
    race: "anao", style: "Forjador (FOR e ataque)", weapon: "martelo", weight: "pesada",
    noun: { weapon: "Martelo", helmet: "Elmo", armor: "Peitoral", boots: "Grevas", accessory: "Runa" },
    base: { weapon: { atk: 12, str: 3 }, helmet: { def: 4, str: 1 }, armor: { def: 8, str: 2 }, boots: { def: 3, str: 1 }, accessory: { str: 3, atk: 2, con: 1 } },
    bonus: { 2: { str: 2 }, 3: { str: 3, def: 2 }, 5: { str: 5, atk: 3, def: 3 } },
    themes: [
      ["bigorna_rubra", "da Bigorna Rubra", "heavy dwarven dark iron with red-hot forge glow and bronze rivets"],
      ["forja_profunda", "da Forja Profunda", "massive dwarven steel with glowing orange runes, embers and brass ornaments"],
      ["magma_eterno", "do Magma Eterno", "legendary black obsidian dwarven metal with cracks of flowing lava and fiery aura"],
    ],
  },
  {
    race: "anao", style: "Bastião (CON e defesa)", weapon: "machado", weight: "pesada",
    noun: { weapon: "Machado", helmet: "Elmo", armor: "Armadura", boots: "Grevas", accessory: "Amuleto" },
    base: { weapon: { atk: 11, con: 2, str: 1 }, helmet: { def: 5, con: 1 }, armor: { def: 10, con: 2 }, boots: { def: 4, con: 1 }, accessory: { con: 5, def: 2 } },
    bonus: { 2: { def: 2, con: 1 }, 3: { def: 4, con: 2 }, 5: { def: 6, con: 4, str: 2 } },
    themes: [
      ["rocha_viva", "da Rocha Viva", "dwarven grey stone and iron with moss and carved mountain patterns"],
      ["granito_runico", "do Granito Rúnico", "carved granite and steel with glowing cyan dwarven runes"],
      ["trono_de_pedra", "do Trono de Pedra", "legendary royal dwarven stone and gold with huge sapphire gems and ancient glowing runes"],
    ],
  },
  // ── Gronar: machado, peças pesadas ──
  {
    race: "gronar", style: "Berserker (FOR e ataque)", weapon: "machado", weight: "pesada",
    noun: { weapon: "Machado", helmet: "Máscara", armor: "Couraça", boots: "Grevas", accessory: "Colar" },
    base: { weapon: { atk: 13, str: 3 }, helmet: { def: 3, str: 2 }, armor: { def: 7, str: 2 }, boots: { def: 3, str: 1, dex: 1 }, accessory: { str: 4, atk: 3 } },
    bonus: { 2: { str: 2, atk: 1 }, 3: { str: 4, atk: 2 }, 5: { str: 6, atk: 5 } },
    themes: [
      ["lobo_sangrento", "do Lobo Sangrento", "savage tribal iron with wolf fur, bones and blood-red war paint"],
      ["furia_tribal", "da Fúria Tribal", "brutal tribal steel with spikes, red glowing war runes and leather straps"],
      ["senhor_da_guerra", "do Senhor da Guerra", "legendary warlord black steel with skull trophies, crimson fire aura and jagged spikes"],
    ],
  },
  {
    race: "gronar", style: "Ancestral (CON e defesa)", weapon: "machado", weight: "pesada",
    noun: { weapon: "Machado Duplo", helmet: "Elmo", armor: "Armadura", boots: "Botas", accessory: "Totem" },
    base: { weapon: { atk: 11, str: 2, con: 2 }, helmet: { def: 4, con: 2 }, armor: { def: 9, con: 3 }, boots: { def: 4, con: 1 }, accessory: { con: 4, str: 2, def: 1 } },
    bonus: { 2: { con: 2 }, 3: { con: 3, def: 2 }, 5: { con: 5, def: 3, str: 3 } },
    themes: [
      ["urso_ancestral", "do Urso Ancestral", "tribal bronze and thick bear fur with carved bone and tusks"],
      ["totem_espiritual", "do Totem Espiritual", "carved tribal wood and bronze with glowing turquoise spirit markings"],
      ["mamute_lendario", "do Mamute Lendário", "legendary ivory mammoth tusk and gold tribal design with glowing icy-blue spirit aura"],
    ],
  },
  // ── Aetheliano: cajado/tridente, peças leves ──
  {
    race: "aetheliano", style: "Arcanista (INT)", weapon: "cajado", weight: "leve",
    noun: { weapon: "Cajado", helmet: "Diadema", armor: "Manto", boots: "Sapatilhas", accessory: "Orbe" },
    base: { weapon: { atk: 4, intel: 7 }, helmet: { def: 2, intel: 3 }, armor: { def: 4, intel: 4 }, boots: { def: 2, intel: 2 }, accessory: { intel: 6, def: 1 } },
    bonus: { 2: { intel: 2 }, 3: { intel: 4 }, 5: { intel: 7, def: 2 } },
    themes: [
      ["cristal_arcano", "do Cristal Arcano", "mystical blue silk and silver with glowing blue arcane crystals"],
      ["veu_astral", "do Véu Astral", "deep indigo cosmic fabric with golden constellations and floating star particles"],
      ["supernova", "da Supernova", "legendary exploding-star design, white-gold with magenta and cyan cosmic energy bursting around it"],
    ],
  },
  {
    race: "aetheliano", style: "Mago de batalha (INT, CON e defesa)", weapon: "tridente", weight: "leve",
    noun: { weapon: "Tridente", helmet: "Coroa", armor: "Vestes", boots: "Botas", accessory: "Talismã" },
    base: { weapon: { atk: 8, intel: 5, con: 1 }, helmet: { def: 3, intel: 1, con: 1 }, armor: { def: 6, intel: 2, con: 2 }, boots: { def: 3, con: 1 }, accessory: { intel: 3, con: 3, def: 2 } },
    bonus: { 2: { def: 2, con: 1 }, 3: { intel: 2, def: 3, con: 2 }, 5: { intel: 4, def: 4, con: 4 } },
    themes: [
      ["mare_runica", "da Maré Rúnica", "sea-green and silver with seashells and glowing aqua runes"],
      ["tempestade_eterea", "da Tempestade Etérea", "storm-grey and silver with crackling violet lightning"],
      ["leviata_celeste", "do Leviatã Celeste", "legendary celestial sea-dragon scales in teal and gold with swirling water and starlight"],
    ],
  },
];

const SLOT_ORDER: Slot[] = ["weapon", "helmet", "armor", "boots", "accessory"];

/** Escala os atributos (cada atributo do modelo cresce, mínimo +1 por nível acima). */
function scale(s: Stats, mult: number): Stats {
  return Object.fromEntries(Object.entries(s).map(([k, v]) => [k, Math.max(1, Math.round((v as number) * mult))]));
}

function build() {
  const items: ClassSetItem[] = [];
  const sets: ClassSet[] = [];
  for (const line of LINES) {
    CLASS_SET_TIERS.forEach((tier, ti) => {
      const [themeId, suffix] = line.themes[ti];
      const pieces: string[] = [];
      for (const slot of SLOT_ORDER) {
        const noun = line.noun[slot];
        const name = `${noun} ${suffix}`;
        const id = `${noun.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\s+/g, "_")}_${themeId}`;
        const weaponBonus = slot === "weapon" || slot === "accessory" ? 1.1 : 1;
        items.push({
          id, name, rarity: tier.rarity, slot, stats: scale(line.base[slot], tier.mult), image: `/assets/items/sets/${id}-v2.webp`,
          buy: Math.round((tier.buy * weaponBonus) / 10) * 10, minLevel: tier.level, sell: Math.round((tier.sell * weaponBonus) / 10) * 10,
          affinity: [line.race],
          ...(slot === "weapon" ? { weapon: line.weapon } : {}),
          ...(slot === "helmet" || slot === "armor" || slot === "boots" ? { weight: line.weight } : {}),
        });
        pieces.push(id);
      }
      const setName = suffix.replace(/^(do|da|dos|das) /, "");
      sets.push({ id: `classe_${themeId}`, name: setName.charAt(0).toUpperCase() + setName.slice(1), pieces,
        bonus: { 2: scale(line.bonus[2], tier.mult), 3: scale(line.bonus[3], tier.mult), 5: scale(line.bonus[5], tier.mult) } });
    });
  }
  return { items, sets };
}

const BUILT = build();
export const CLASS_SET_ITEMS: ClassSetItem[] = BUILT.items;
export const CLASS_SETS: ClassSet[] = BUILT.sets;
/** Estilo de cada conjunto de classe (ex.: "Ofensivo (FOR e ataque)"). */
export const CLASS_SET_STYLE: Record<string, string> = Object.fromEntries(
  LINES.flatMap((l) => l.themes.map(([id]) => [`classe_${id}`, l.style])),
);
