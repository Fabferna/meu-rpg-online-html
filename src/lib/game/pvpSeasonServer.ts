import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { RACES, type Gender, type RaceId } from "./data";
import { COSMETIC_BY_ID } from "@/lib/shop/catalog";
import { PVP_MIN_DUELS } from "./pvpSeason";

export type PvpRow = {
  pos: number; userId: string; name: string; level: number; raceName: string; portrait: string;
  frame: string | null; title: string | null; rating: number; wins: number; losses: number;
};

const CHAR_COLS = "user_id, name, level, race, gender, equipped_frame, equipped_title, equipped_skin";

/**
 * Classificação de uma temporada PvP (usa a service_role). Entra quem lutou ao menos 1 duelo nela.
 * Com `qualified`, só quem fez o mínimo de duelos (é a lista que vale para os prêmios).
 * Temporada encerrada = resultados arquivados na virada + quem ainda não lutou na temporada nova
 * (o personagem dessa pessoa ainda guarda o registro antigo).
 */
export async function pvpBoard(admin: SupabaseClient, season: string, opts: { qualified?: boolean; limit?: number } = {}): Promise<PvpRow[]> {
  const [{ data: live, error: e1 }, { data: archived, error: e2 }] = await Promise.all([
    admin.from("characters").select(`${CHAR_COLS}, pvp_rating, pvp_season_wins, pvp_season_losses`).eq("pvp_season", season),
    admin.from("pvp_season_results").select("user_id, rating, wins, losses").eq("season", season),
  ]);
  if (e1) throw e1;
  if (e2) throw e2;
  const stats = new Map<string, { rating: number; wins: number; losses: number }>();
  for (const a of archived ?? []) stats.set(a.user_id, { rating: a.rating, wins: a.wins, losses: a.losses });
  for (const c of live ?? []) stats.set(c.user_id, { rating: c.pvp_rating, wins: c.pvp_season_wins ?? 0, losses: c.pvp_season_losses ?? 0 });

  const min = opts.qualified ? PVP_MIN_DUELS : 1;
  const ids = [...stats].filter(([, s]) => s.wins + s.losses >= min).map(([id]) => id);
  if (!ids.length) return [];
  type Char = { user_id: string; name: string; level: number; race: string; gender: string; equipped_frame: string | null; equipped_title: string | null; equipped_skin: string | null };
  const chars = new Map<string, Char>((live ?? []).map((c) => [c.user_id, c as Char]));
  const missing = ids.filter((id) => !chars.has(id));
  if (missing.length) {
    const { data } = await admin.from("characters").select(CHAR_COLS).in("user_id", missing);
    for (const c of (data ?? []) as Char[]) chars.set(c.user_id, c);
  }
  return ids
    .filter((id) => chars.has(id))
    .map((id) => ({ id, s: stats.get(id)!, c: chars.get(id)! }))
    // Desempate: rating, depois mais vitórias, depois menos derrotas, depois nível.
    .sort((a, b) => b.s.rating - a.s.rating || b.s.wins - a.s.wins || a.s.losses - b.s.losses || b.c.level - a.c.level || a.id.localeCompare(b.id))
    .slice(0, opts.limit ?? Infinity)
    .map(({ id, s, c }, i) => ({
      pos: i + 1, userId: id, name: c.name, level: c.level, rating: s.rating, wins: s.wins, losses: s.losses,
      raceName: RACES[c.race as RaceId]?.name ?? c.race,
      portrait: (c.equipped_skin && COSMETIC_BY_ID[c.equipped_skin]?.image) || RACES[c.race as RaceId]?.portraits[c.gender as Gender],
      frame: c.equipped_frame, title: c.equipped_title ? COSMETIC_BY_ID[c.equipped_title]?.name ?? null : null,
    }));
}
