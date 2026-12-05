import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Attributes, RaceId } from "./data";
import { currentEnergy, currentHp, maxEnergy, maxHp } from "./rules";
import { playerCombatant, type ItemBonus } from "./combat";
import { ITEM_BY_ID, itemStatsFor, upgradedStats } from "./items";
import { petBonus } from "./pets";
import { heroStats, type Piece } from "./gear";
import { setBonuses } from "./sets";
import { isElement } from "./elements";
import { normalizeTalents, talentMods, type TalentMods } from "./talents";
import { isBlessed, withBlessing } from "./encounters";
import { withGuildBuff } from "./guilds";
import { alchemyLevel, currentRes } from "./vitals";

export type CharacterRow = {
  user_id: string; name: string; race: string; region: string; gender: string;
  level: number; xp: number; attribute_points: number;
  str: number; dex: number; con: number; intel: number; wis: number; cha: number;
  hp: number; hp_updated_at: string; energy: number; energy_updated_at: string;
  pvp_rating: number; pvp_wins: number; pvp_losses: number; pve_wins: number;
  equipped_frame: string | null; equipped_title: string | null; equipped_skin: string | null; xp_boost_until: string | null;
  story_chapter: number;
  element?: string | null;
  talents?: unknown;
  skills?: unknown;
  /** Mana/stamina gravadas (null = cheias) e quando foram gravadas (vitals.ts). */
  mp?: number | null; mp_updated_at?: string | null;
  sp?: number | null; sp_updated_at?: string | null;
  /** Temporada do ranking PvP em que o rating vale (pvpSeason.ts). */
  pvp_season?: string | null; pvp_season_wins?: number | null; pvp_season_losses?: number | null;
  /** Nível de Alquimia (null = 1). */
  alchemy?: number | null;
};

export type LoadedPlayer = {
  row: CharacterRow;
  attributes: Attributes;
  hp: number;
  maxHp: number;
  energy: number;
  maxEnergy: number;
  /** Mana e stamina atuais (com a recuperação do tempo) e máximas (com equipamento). */
  mp: number; maxMp: number; sp: number; maxSp: number;
  /** Nível de Alquimia (1..5). */
  alchemy: number;
  gear: ItemBonus[];
  /** Peças equipadas (do catálogo) com atributos finais: arma com tipo, peças com peso. */
  pieces: Piece[];
  /** Bônus da árvore de talentos. */
  talents: TalentMods;
  /** Pet ativo (age sozinho nas lutas). */
  pet: { id: string; level: number } | null;
};

export function deriveVitals(row: CharacterRow, now = new Date()) {
  const attributes = { str: row.str, dex: row.dex, con: row.con, intel: row.intel, wis: row.wis, cha: row.cha };
  const mHp = maxHp(attributes, row.level);
  const mEn = maxEnergy(attributes, row.level);
  return {
    attributes,
    maxHp: mHp,
    maxEnergy: mEn,
    hp: currentHp(row.hp, new Date(row.hp_updated_at), mHp, now),
    ...(() => {
      const e = currentEnergy(row.energy, new Date(row.energy_updated_at), mEn, now);
      return { energy: e.energy, nextEnergyInSec: e.nextPointInSec };
    })(),
  };
}

/** Carrega personagem + bônus dos equipamentos. `db` pode ser admin ou cliente com RLS. */
export async function loadPlayer(db: SupabaseClient, userId: string): Promise<LoadedPlayer | null> {
  const [{ data: row }, { data: gear }, { data: pet }, { data: bless }, { data: gm }] = await Promise.all([
    db.from("characters").select("*").eq("user_id", userId).maybeSingle<CharacterRow>(),
    db.from("inventory").select("item_id, upgrade, items(data)").eq("user_id", userId).eq("equipped", true),
    db.from("owned_pets").select("pet_id, level").eq("user_id", userId).eq("active", true).maybeSingle(),
    db.from("user_counters").select("value").eq("user_id", userId).eq("key", "blessing_until").eq("day", "2000-01-01").maybeSingle(),
    db.from("guild_members").select("guilds(level)").eq("user_id", userId).maybeSingle(),
  ]);
  const guildLevel = (gm as unknown as { guilds: { level: number } | null } | null)?.guilds?.level ?? null;
  if (!row) return null;
  const v = deriveVitals(row);
  const pieces: Piece[] = ((gear ?? []) as unknown as { item_id: string; upgrade: number; items: { data: Record<string, number | string> } }[])
    .map((g) => {
      const def = ITEM_BY_ID[g.item_id];
      const stats = itemStatsFor(def, upgradedStats(g.items.data as Record<string, number>, g.upgrade ?? 0), row.race) as Record<string, number>;
      return { item: { id: g.item_id, slot: def?.slot ?? String(g.items.data.slot ?? ""), rarity: def?.rarity ?? "common", weapon: def?.weapon, weight: def?.weight }, stats };
    });
  const p: LoadedPlayer = {
    row,
    attributes: v.attributes,
    hp: v.hp,
    maxHp: v.maxHp,
    energy: v.energy,
    maxEnergy: v.maxEnergy,
    mp: 0, maxMp: 0, sp: 0, maxSp: 0,
    alchemy: alchemyLevel(row.alchemy),
    // Peças + bônus de conjunto (2 ou 3 peças do mesmo conjunto, sets.ts) + pet ativo.
    gear: pieces.map((x) => x.stats as ItemBonus)
      .concat(setBonuses(pieces.map((x) => x.item.id ?? "")) as ItemBonus[])
      .concat(pet ? [petBonus(pet.pet_id, pet.level) as ItemBonus] : []),
    pieces,
    pet: pet ? { id: String(pet.pet_id), level: Number(pet.level) } : null,
    // Talentos + Bênção dos Ancestrais (24 h, encounters.ts) + bônus do nível da guilda (guilds.ts).
    talents: withGuildBuff(withBlessing(talentMods(normalizeTalents(row.talents)), isBlessed(Number((bless as { value?: number } | null)?.value ?? 0))), guildLevel),
  };
  // Máximos de mana/stamina dependem do equipamento: calculados com o herói montado.
  const c = heroCombatant(p, p.hp, p.maxHp);
  p.maxMp = c.maxMp ?? 0; p.maxSp = c.maxSp ?? 0;
  p.mp = currentRes(row.mp, row.mp_updated_at, p.maxMp).value;
  p.sp = currentRes(row.sp, row.sp_updated_at, p.maxSp).value;
  return p;
}

/** Herói pronto para lutar (arma escala com atributo; peças com peso dão bônus por raça). */
export function heroCombatant(p: LoadedPlayer, hp: number, maxHp: number) {
  return playerCombatant(p.row.name, p.attributes, p.row.level, hp, maxHp, p.gear, p.row.race as RaceId, p.pieces, isElement(p.row.element) ? p.row.element : null, p.talents, p.pet);
}

/**
 * Vida no início de uma luta: peças pesadas (anão/gronar) dão vida extra SÓ em combate.
 * Ao terminar, o banco limita a vida ao máximo normal (set_hp), então o extra é o primeiro a ir embora.
 */
export function battleVitals(p: LoadedPlayer) {
  const bonus = Math.round(p.maxHp * heroStats(p.attributes, p.row.level, p.gear, p.row.race as RaceId, p.pieces, p.talents).hpPct);
  // Mana e stamina entram como estão (gastas na luta anterior, recuperadas com o tempo: vitals.ts).
  return { hp: p.hp + bonus, maxHp: p.maxHp + bonus, mp: p.mp, maxMp: p.maxMp, sp: p.sp, maxSp: p.maxSp };
}
