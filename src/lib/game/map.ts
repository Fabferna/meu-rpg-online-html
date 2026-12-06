// Mapa interativo: regiões divididas em quadros (tiles), zonas seguras/PvE/PvP/hardcore, portais e criaturas.
// Regras puras: servidor e telas usam as mesmas. O espelho em SQL (map_regions/map_tiles, migração 0050)
// é conferido contra este arquivo pelo teste `test:db:map`.
import { REGION_BY_ID } from "./regions";

export type Zone = "safe" | "pve" | "pvp" | "hardcore";
export type Dir = "n" | "s" | "e" | "w";

export type MapTile = {
  x: number; y: number; name: string; zone: Zone;
  /** Criaturas que aparecem neste quadro (ids de enemies.ts). */
  spawns: string[];
  /** Portal para outra região: região e quadro de chegada. */
  gateway?: { to: string; x: number; y: number };
  /** Chefe de Região nasce aqui. */
  boss?: boolean;
  /** Masmorra existente com entrada neste quadro (dungeons.ts). */
  dungeon?: string;
};

export type MapRegion = {
  id: string; name: string; w: number; h: number;
  /** Faixa de nível para o PvP (hardcore usa a maior). */
  levelGap: number; shieldSec: number; fragLossPct: number;
  /** Chefe de Região (id em MAP_BOSSES). */
  boss: string;
  tiles: MapTile[];
};

export const MAP_RULES = {
  /** Intervalo mínimo entre dois passos (conferido no relógio do banco). */
  moveCooldownMs: 1200,
  /** Abaixo deste nível ninguém ataca nem é atacado. */
  newbieLevel: 8,
  /** Energia gasta para desafiar alguém no mapa. */
  pvpEnergy: 5,
  /** Confrontos por dia no mapa (separado da Arena). */
  dailyMapDuels: 20,
  /** Vida mínima (%) para desafiar. */
  minHpPct: 0.15,
  /** Duelo ao vivo: tempo de cada rodada, rodadas máximas e rodadas ausente até perder por W.O. */
  turnSec: 15, maxRounds: 20, afkForfeit: 3,
  /** Nocauteado volta para a base e fica este tempo recuperando. */
  knockoutRecoverSec: 60, knockoutHpPct: 0.1,
  /** Depois de um PvP, os dois continuam atacáveis mesmo se saírem do jogo. */
  vulnerableSec: 30,
  /** Retornar à base: canalização e recarga. */
  recallChannelSec: 8, recallCooldownSec: 300,
  /** Viagem entre regiões pelo portal. */
  travelEnergy: 2,
  /** Online = deu sinal nos últimos N segundos. */
  onlineWindowSec: 90,
  /** Criaturas: janela de reaparecimento e quantas por quadro. */
  spawnBucketSec: 300, spawnMin: 2, spawnMax: 4,
  /** Caçadas no mapa por dia. */
  dailyMapHunts: 30,
  /** Fragmentos por criatura (carregados). */
  fragPerKill: [1, 3] as [number, number],
  /** Fragmentos por vitória PvP (além do que se toma do perdedor). */
  fragPerPvpWin: 3,
  /** Abaixo disso o herói aparece como "Recuperando". */
  recoveringPct: 0.3,
  /** Vitórias sobre o mesmo alvo no dia antes de a recompensa cair. */
  pairDailyFull: 2, pairPenalty: 0.25,
  /** Vingança: minutos em que o derrotado pode revidar ignorando o limite por alvo. */
  revengeMin: 10,
  /** Máximo de avatares desenhados num quadro (o resto aparece só na lista). */
  maxPins: 24,
} as const;

const T = (x: number, y: number, name: string, zone: Zone, spawns: string[] = [], extra: Partial<MapTile> = {}): MapTile => ({ x, y, name, zone, spawns, ...extra });

export const MAP_REGIONS: MapRegion[] = [
  { id: "valerion", name: "Valerion", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "guardiao_cemiterio", tiles: [
    T(0, 0, "Muralha Norte", "pve", ["sombra_fraca"]),
    T(1, 0, "Estrada do Rei", "pve", ["lobo_corrompido"], { gateway: { to: "sylvandell", x: 1, y: 2 } }),
    T(2, 0, "Moinhos Queimados", "pve", ["culto_acolito"]),
    T(0, 1, "Cemitério Antigo", "pve", ["sombra_fraca", "culto_acolito"], { boss: true, dungeon: "cripta" }),
    T(1, 1, "Cidadela de Valerion", "safe"),
    T(2, 1, "Porto do Rio", "pve", ["lobo_corrompido"]),
    T(0, 2, "Bosque dos Uivos", "pve", ["lobo_corrompido"]),
    T(1, 2, "Portão Sul", "pve", ["sombra_fraca"]),
    T(2, 2, "Fazendas Abandonadas", "pve", ["sombra_fraca", "culto_acolito"]),
  ] },
  { id: "sylvandell", name: "Sylvandell", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "javali_anciao", tiles: [
    T(0, 0, "Copas Ancestrais", "pvp", ["vulto_menor"]),
    T(1, 0, "Ruínas Sussurrantes", "pvp", ["vulto_menor"]),
    T(2, 0, "Lago da Lua", "pvp", ["javali_corrompido"]),
    T(0, 1, "Trilha dos Vultos", "pvp", ["vulto_menor"]),
    T(1, 1, "Santuário de Lyra", "safe"),
    T(2, 1, "Carvalho Sagrado", "pvp", ["javali_corrompido"], { boss: true }),
    T(0, 2, "Clareira Corrompida", "pve", ["javali_corrompido", "vulto_menor"]),
    T(1, 2, "Portal das Raízes", "pve", ["vulto_menor"], { gateway: { to: "valerion", x: 1, y: 0 } }),
    T(2, 2, "Ponte dos Druidas", "pvp", ["javali_corrompido"], { gateway: { to: "deserto", x: 0, y: 0 } }),
  ] },
  { id: "deserto", name: "Deserto Âmbar", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "verme_ambar", tiles: [
    T(0, 0, "Passagem das Areias", "pvp", ["escorpiao_ambar"], { gateway: { to: "sylvandell", x: 2, y: 2 } }),
    T(1, 0, "Dunas Cantantes", "pvp", ["escorpiao_ambar"]),
    T(2, 0, "Templo do Culto", "pvp", ["lider_cultista"]),
    T(0, 1, "Caravana Perdida", "pvp", ["escorpiao_ambar"]),
    T(1, 1, "Oásis de Kher", "safe"),
    T(2, 1, "Cidade Soterrada", "pvp", ["lider_cultista", "escorpiao_ambar"]),
    T(0, 2, "Cânion Rubro", "pvp", ["escorpiao_ambar"]),
    T(1, 2, "Olho da Tempestade", "pvp", ["escorpiao_ambar"], { boss: true }),
    T(2, 2, "Trilha Gelada", "pvp", ["escorpiao_ambar"], { gateway: { to: "agulhas", x: 0, y: 2 } }),
  ] },
  { id: "agulhas", name: "Agulhas Congeladas", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "tita_gelo", tiles: [
    T(0, 0, "Pico do Vento Branco", "pvp", ["golem_gelo"]),
    T(1, 0, "Coração de Gelo", "pvp", ["golem_gelo"]),
    T(2, 0, "Descida Abissal", "pvp", ["golem_gelo"], { gateway: { to: "meria", x: 0, y: 0 } }),
    T(0, 1, "Glaciar Partido", "pvp", ["golem_gelo"]),
    T(1, 1, "Forja de Khaz-Durim", "safe"),
    T(2, 1, "Minas Profundas", "pvp", ["golem_gelo"], { dungeon: "minas" }),
    T(0, 2, "Sopé das Agulhas", "pvp", ["golem_gelo"], { gateway: { to: "deserto", x: 2, y: 2 } }),
    T(1, 2, "Lago Congelado", "pvp", ["golem_gelo"]),
    T(2, 2, "Trono do Colosso", "hardcore", ["golem_gelo"], { boss: true }),
  ] },
  { id: "meria", name: "Reino Abissal de Meria", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "kraken_meria", tiles: [
    T(0, 0, "Escadaria Submersa", "pvp", ["serpente_abissal"], { gateway: { to: "agulhas", x: 2, y: 0 } }),
    T(1, 0, "Recifes de Ossos", "pvp", ["serpente_abissal"]),
    T(2, 0, "Jardins de Coral Negro", "pvp", ["serpente_abissal"]),
    T(0, 1, "Farol dos Exilados", "safe"),
    T(1, 1, "Ruas Afogadas", "pvp", ["serpente_abissal"]),
    T(2, 1, "Fortaleza de Vorlag", "hardcore", ["lorde_vorlag"], { dungeon: "fortaleza" }),
    T(0, 2, "Fossa Bioluminescente", "pvp", ["serpente_abissal"]),
    T(1, 2, "Trono Afundado", "hardcore", ["lorde_vorlag", "serpente_abissal"], { boss: true }),
    T(2, 2, "Corrente Ascendente", "hardcore", ["serpente_abissal"], { gateway: { to: "ilhas", x: 0, y: 2 } }),
  ] },
  { id: "ilhas", name: "Ilhas Celestes", w: 3, h: 3, levelGap: 5, shieldSec: 5, fragLossPct: 20, boss: "dragao_ancestral", tiles: [
    T(0, 0, "Ninho das Harpias", "pvp", ["harpia_tempestade"]),
    T(1, 0, "Pináculo do Éter", "pvp", ["sentinela_eter"]),
    T(2, 0, "Céu Partido", "pvp", ["harpia_tempestade", "sentinela_eter"], { gateway: { to: "vazio", x: 0, y: 2 } }),
    T(0, 1, "Ponte de Cristal", "pvp", ["sentinela_eter"]),
    T(1, 1, "Templo das Nuvens", "safe"),
    T(2, 1, "Cascatas Invertidas", "pvp", ["harpia_tempestade"]),
    T(0, 2, "Âncora das Marés", "pvp", ["harpia_tempestade"], { gateway: { to: "meria", x: 2, y: 2 } }),
    T(1, 2, "Jardim Suspenso", "pvp", ["harpia_tempestade", "sentinela_eter"]),
    T(2, 2, "Santuário de Aurion", "hardcore", ["dragao_celeste"], { boss: true, dungeon: "santuario" }),
  ] },
  { id: "vazio", name: "Fenda do Vazio", w: 3, h: 3, levelGap: 8, shieldSec: 0, fragLossPct: 50, boss: "eco_nyx", tiles: [
    T(0, 0, "Mar de Estrelas Mortas", "hardcore", ["devorador_estrelas"]),
    T(1, 0, "Olho que Tudo Vê", "hardcore", ["avatar_nyx", "espectro_vazio"], { boss: true }),
    T(2, 0, "Coroa de Estilhaços", "hardcore", ["espectro_vazio"]),
    T(0, 1, "Ilhas à Deriva", "hardcore", ["espectro_vazio"]),
    T(1, 1, "Abismo", "hardcore", ["devorador_estrelas"], { dungeon: "abismo" }),
    T(2, 1, "Nebulosa Sangrenta", "hardcore", ["devorador_estrelas"]),
    T(0, 2, "Último Bastião", "safe", [], { gateway: { to: "ilhas", x: 2, y: 0 } }),
    T(1, 2, "Ponte do Fim", "hardcore", ["espectro_vazio"]),
    T(2, 2, "Cemitério de Heróis", "hardcore", ["espectro_vazio"]),
  ] },
];

export const MAP_REGION_BY_ID: Record<string, MapRegion> = Object.fromEntries(MAP_REGIONS.map((r) => [r.id, r]));
export const START = { region: "valerion", x: 1, y: 1 } as const;

export const tileAt = (region: string, x: number, y: number) => MAP_REGION_BY_ID[region]?.tiles.find((t) => t.x === x && t.y === y);
export const safeTileOf = (region: string) => MAP_REGION_BY_ID[region]?.tiles.find((t) => t.zone === "safe") ?? tileAt(START.region, START.x, START.y)!;
export const tileImage = (region: string, x: number, y: number) => `/maps/${region}/tile_${x}_${y}.webp`;
export const tileKey = (region: string, x: number, y: number) => `${region}:${x}:${y}`;
/** Tópicos de tempo real (canais privados: política em realtime.messages, migração 0050). */
export const tileTopic = (region: string, x: number, y: number) => `map:${region}:${x}:${y}`;
export const regionTopic = (region: string) => `map:${region}`;
export const duelTopic = (id: string) => `duel:${id}`;

export const isPvpZone = (z: Zone) => z === "pvp" || z === "hardcore";
export const regionChapter = (region: string) => REGION_BY_ID[region]?.unlockChapter ?? 0;

/** Regras de PvP do quadro (hardcore: sem escudo, faixa maior, perde metade dos fragmentos). */
export function pvpRules(region: string, zone: Zone) {
  const r = MAP_REGION_BY_ID[region];
  const hc = zone === "hardcore";
  return { levelGap: hc ? Math.max(8, r.levelGap) : r.levelGap, shieldSec: hc ? 0 : r.shieldSec, fragLossPct: hc ? 50 : r.fragLossPct, fragMult: hc ? 1.5 : 1 };
}

export const DIRS: Record<Dir, [number, number]> = { n: [0, -1], s: [0, 1], e: [1, 0], w: [-1, 0] };
export function neighbor(region: string, x: number, y: number, d: Dir) {
  const [dx, dy] = DIRS[d];
  return tileAt(region, x + dx, y + dy) ?? null;
}
export const isAdjacent = (ax: number, ay: number, bx: number, by: number) => Math.abs(ax - bx) + Math.abs(ay - by) === 1;

/** Status visível para os outros jogadores. */
export type MapStatus = "free" | "combat" | "recovering" | "shielded";
export const STATUS_LABEL: Record<MapStatus, string> = { free: "Livre", combat: "Em combate", recovering: "Recuperando", shielded: "Protegido" };
export const ZONE_LABEL: Record<Zone, string> = { safe: "Zona Segura", pve: "Zona de Aprendiz", pvp: "PvP Aberto", hardcore: "Hardcore" };
export const ZONE_ICON: Record<Zone, string> = { safe: "🛡️", pve: "🌿", pvp: "⚔️", hardcore: "☠️" };

// ───────────── Criaturas (instância pessoal, sorteio determinístico) ─────────────

/** Janela atual de reaparecimento das criaturas. */
export const spawnBucket = (now = Date.now()) => Math.floor(now / 1000 / MAP_RULES.spawnBucketSec);

/** Hash estável (FNV-1a) → número de 32 bits. */
export function hash32(s: string) {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 0x01000193); }
  return h >>> 0;
}
/** Gerador pseudoaleatório pequeno (mulberry32) para o sorteio determinístico. */
function prng(seed: number) {
  let a = seed;
  return () => {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export type Spawn = { slot: number; enemyId: string; spot: number };

/** Criaturas do quadro nesta janela: todo mundo vê o mesmo sorteio; cada um caça as suas. */
export function spawnsFor(region: string, x: number, y: number, bucket: number): Spawn[] {
  const t = tileAt(region, x, y);
  if (!t || !t.spawns.length || t.zone === "safe") return [];
  const rnd = prng(hash32(`${tileKey(region, x, y)}#${bucket}`));
  const n = MAP_RULES.spawnMin + Math.floor(rnd() * (MAP_RULES.spawnMax - MAP_RULES.spawnMin + 1));
  return Array.from({ length: n }, (_, slot) => ({ slot, enemyId: t.spawns[Math.floor(rnd() * t.spawns.length)], spot: Math.floor(rnd() * SPOTS.length) }));
}

/**
 * Pontos (em % da imagem) onde avatares e criaturas aparecem. Todos dentro da "área segura" central
 * (70%), que nunca é cortada no celular. Um jogador fica sempre no mesmo ponto (hash do nome).
 */
export const SPOTS: [number, number][] = [
  [50, 55], [36, 46], [64, 46], [30, 64], [70, 64], [44, 34], [57, 34], [42, 72], [58, 72], [24, 50],
  [76, 50], [33, 30], [67, 30], [50, 40], [50, 70], [22, 36], [78, 36], [26, 74], [74, 74], [40, 58],
  [60, 58], [47, 26], [53, 82], [18, 60], [82, 60],
];
export const spotOf = (name: string, taken?: Set<number>) => {
  let i = hash32(name) % SPOTS.length;
  if (taken) { for (let k = 0; k < SPOTS.length && taken.has(i); k++) i = (i + 1) % SPOTS.length; taken.add(i); }
  return i;
};

// ───────────── Chefes de Região ─────────────

export type MapBoss = { id: string; name: string; image: string; hp: number; atk: [number, number]; def: number; minLevel: number };
export const MAP_BOSSES: Record<string, MapBoss> = {
  guardiao_cemiterio: { id: "guardiao_cemiterio", name: "Guardião do Cemitério", image: "/assets/enemies/guardiao_cemiterio.webp", hp: 6000, atk: [10, 16], def: 6, minLevel: 3 },
  javali_anciao: { id: "javali_anciao", name: "Javali Ancião do Carvalho", image: "/assets/enemies/javali_anciao.webp", hp: 15000, atk: [18, 28], def: 12, minLevel: 6 },
  verme_ambar: { id: "verme_ambar", name: "Verme Âmbar Colossal", image: "/assets/enemies/verme_ambar.webp", hp: 30000, atk: [26, 40], def: 18, minLevel: 10 },
  tita_gelo: { id: "tita_gelo", name: "Titã de Gelo", image: "/assets/raids/tita_gelo.webp", hp: 50000, atk: [32, 48], def: 28, minLevel: 15 },
  kraken_meria: { id: "kraken_meria", name: "Kraken de Meria", image: "/assets/raids/kraken.webp", hp: 80000, atk: [42, 62], def: 30, minLevel: 20 },
  dragao_ancestral: { id: "dragao_ancestral", name: "Dragão Ancestral", image: "/assets/raids/dragao.webp", hp: 120000, atk: [56, 80], def: 36, minLevel: 27 },
  eco_nyx: { id: "eco_nyx", name: "Eco de Nyx", image: "/assets/enemies/eco_nyx.webp", hp: 180000, atk: [66, 94], def: 42, minLevel: 34 },
};
/** O chefe nasce a cada 2 h e fica 30 min (janela em UTC). */
export const BOSS_EVERY_MIN = 120, BOSS_LIFE_MIN = 30;
export function bossWindow(now = Date.now()) {
  const minute = Math.floor(now / 60_000);
  const start = minute - (minute % BOSS_EVERY_MIN);
  return { key: start, open: minute - start < BOSS_LIFE_MIN, endsAt: new Date((start + BOSS_LIFE_MIN) * 60_000).toISOString(), nextAt: new Date((start + BOSS_EVERY_MIN) * 60_000).toISOString() };
}
export const bossTileOf = (region: string) => MAP_REGION_BY_ID[region]?.tiles.find((t) => t.boss) ?? null;

// ───────────── Missões do mapa (diárias) ─────────────

export type MapMission = { id: string; title: string; event: string; target: number; fragments: number; gold: number; gems: number; icon: string };
export const MAP_MISSIONS: MapMission[] = [
  { id: "map_pvp", title: "Derrote 5 jogadores no mapa", event: "map_pvp_win", target: 5, fragments: 30, gold: 0, gems: 5, icon: "⚔️" },
  { id: "map_hunt", title: "Cace 15 criaturas no mapa", event: "map_hunt", target: 15, fragments: 20, gold: 200, gems: 0, icon: "🐾" },
  { id: "map_explore", title: "Ande 20 quadros pelo mapa", event: "map_move", target: 20, fragments: 10, gold: 100, gems: 0, icon: "🧭" },
  { id: "map_boss", title: "Ataque um Chefe de Região", event: "map_boss_hit", target: 1, fragments: 15, gold: 0, gems: 2, icon: "👑" },
  { id: "map_bank", title: "Deposite 30 fragmentos na base", event: "map_bank", target: 30, fragments: 0, gold: 300, gems: 3, icon: "🏦" },
];
export const MAP_MISSION_BY_ID = Object.fromEntries(MAP_MISSIONS.map((m) => [m.id, m]));

// ───────────── Loja do Bastião (troca de fragmentos depositados) ─────────────

export type FragOffer = { id: string; item: string; qty: number; price: number };
export const FRAG_SHOP: FragOffer[] = [
  { id: "f_hp", item: "pocao_vida", qty: 3, price: 15 },
  { id: "f_mp", item: "pocao_mana", qty: 3, price: 15 },
  { id: "f_sp", item: "pocao_stamina", qty: 3, price: 15 },
];
