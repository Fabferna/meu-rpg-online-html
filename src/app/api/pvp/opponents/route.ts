import { NextResponse } from "next/server";
import { getUser } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { jsonError } from "@/lib/security/http";
import { RACES, type Gender, type RaceId } from "@/lib/game/data";
import { COSMETIC_BY_ID } from "@/lib/shop/catalog";
import { seasonStats } from "@/lib/game/pvpSeason";

export const dynamic = "force-dynamic";

// Lista adversários com nível próximo. Só expõe dados públicos.
export async function GET() {
  const { user } = await getUser();
  if (!user) return jsonError(401, "unauthorized");
  const admin = createAdminClient();
  const { data: me } = await admin.from("characters").select("level").eq("user_id", user.id).single();
  if (!me) return jsonError(404, "no_character");

  const { data } = await admin
    .from("characters")
    .select("name, race, gender, level, pvp_rating, pvp_season, pvp_season_wins, pvp_season_losses, equipped_frame, equipped_title, equipped_skin")
    .neq("user_id", user.id)
    .gte("level", Math.max(1, me.level - 5))
    .lte("level", me.level + 5)
    .order("pvp_rating", { ascending: false })
    .limit(12);

  // Rating/V-D da temporada PvP atual (pvpSeason.ts).
  const opponents = (data ?? []).map((o) => ({ o, s: seasonStats(o) })).sort((x, y) => y.s.rating - x.s.rating).map(({ o, s }) => ({
    name: o.name, level: o.level, rating: s.rating, wins: s.wins, losses: s.losses,
    raceName: RACES[o.race as RaceId].name,
    portrait: (o.equipped_skin && COSMETIC_BY_ID[o.equipped_skin]?.image) || RACES[o.race as RaceId].portraits[o.gender as Gender],
    frame: o.equipped_frame, title: o.equipped_title ? COSMETIC_BY_ID[o.equipped_title]?.name ?? null : null,
  }));
  return NextResponse.json({ opponents }, { headers: { "Cache-Control": "no-store" } });
}
