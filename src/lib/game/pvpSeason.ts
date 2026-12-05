// Temporada do ranking PvP: 14 dias, no mesmo calendário da Temporada do ranking (weekly.ts).
// Na virada todo mundo volta a 1000 de rating, e o resultado final dá prêmio a quem lutou o bastante.
// A virada é "preguiçosa": o banco arquiva e zera o herói na primeira luta dele na temporada nova
// (pvp_rollover, migração 0049). Até lá, quem tem pvp_season antiga conta como 1000 aqui.
import { seasonStart } from "./weekly";

export const PVP_BASE_RATING = 1000;
/** Duelos mínimos na temporada (vitórias + derrotas) para receber prêmio. */
export const PVP_MIN_DUELS = 5;

export type PvpTier = { maxRank: number; label: string; gems: number; gold: number; cosmetic?: string };
export const PVP_REWARDS: PvpTier[] = [
  { maxRank: 1, label: "1º lugar", gems: 150, gold: 3000, cosmetic: "title_gladiador" },
  { maxRank: 3, label: "2º–3º", gems: 75, gold: 1500 },
  { maxRank: 10, label: "4º–10º", gems: 30, gold: 700 },
  { maxRank: 50, label: "11º–50º", gems: 10, gold: 300 },
];

export function pvpRewardFor(rank: number, duels: number): PvpTier | null {
  if (duels < PVP_MIN_DUELS) return null;
  return PVP_REWARDS.find((t) => rank <= t.maxRank) ?? null;
}

type SeasonRow = {
  pvp_rating: number; pvp_season?: string | null;
  pvp_season_wins?: number | null; pvp_season_losses?: number | null;
};

/** Rating, vitórias e derrotas que valem na temporada `season` (padrão: a atual). */
export function seasonStats(row: SeasonRow, season = seasonStart()) {
  if (row.pvp_season !== season) return { rating: PVP_BASE_RATING, wins: 0, losses: 0 };
  return { rating: row.pvp_rating, wins: row.pvp_season_wins ?? 0, losses: row.pvp_season_losses ?? 0 };
}
