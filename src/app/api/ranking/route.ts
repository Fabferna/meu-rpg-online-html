import { NextResponse } from "next/server";
import { getUser } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { jsonError } from "@/lib/security/http";
import { previousSeasonStart, rewardFor, secondsToSeasonEnd, seasonStart } from "@/lib/game/weekly";
import { weeklyBoard } from "@/lib/game/weeklyServer";
import { PVP_MIN_DUELS, pvpRewardFor } from "@/lib/game/pvpSeason";
import { pvpBoard } from "@/lib/game/pvpSeasonServer";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const { user } = await getUser();
  if (!user) return jsonError(401, "unauthorized");
  const admin = createAdminClient();
  const scope = new URL(request.url).searchParams.get("scope");

  if (scope === "week") {
    const cur = seasonStart(), prev = previousSeasonStart();
    const [board, last, claim] = await Promise.all([
      weeklyBoard(admin, cur),
      weeklyBoard(admin, prev),
      admin.from("reward_claims").select("claim_key").eq("user_id", user.id).eq("claim_key", `season:${prev}`).maybeSingle(),
    ]);
    const strip = ({ userId: _u, ...r }: (typeof board)[number]) => r; // não expõe ids
    const me = board.find((r) => r.userId === user.id);
    const mePrev = last.find((r) => r.userId === user.id);
    return NextResponse.json({
      week: cur, endsInSec: secondsToSeasonEnd(),
      rows: board.slice(0, 50).map(strip),
      me: me ? { pos: me.pos, score: me.score, reward: rewardFor(me.pos, me.score) } : null,
      lastWeek: mePrev ? { week: prev, pos: mePrev.pos, score: mePrev.score, reward: rewardFor(mePrev.pos, mePrev.score), claimed: !!claim.data } : null,
    }, { headers: { "Cache-Control": "no-store" } });
  }

  // Ranking PvP da temporada (14 dias; todos voltam a 1000 na virada: pvpSeason.ts).
  const cur = seasonStart(), prev = previousSeasonStart();
  const [board, last, claim] = await Promise.all([
    pvpBoard(admin, cur),
    pvpBoard(admin, prev, { qualified: true }),
    admin.from("reward_claims").select("claim_key").eq("user_id", user.id).eq("claim_key", `pvp:${prev}`).maybeSingle(),
  ]);
  const me = board.find((r) => r.userId === user.id);
  const mePrev = last.find((r) => r.userId === user.id);
  const rows = board.slice(0, 50).map(({ userId: _u, rating, wins, losses, ...r }) => ({ ...r, pvp_rating: rating, pvp_wins: wins, pvp_losses: losses }));
  return NextResponse.json({
    rows, season: cur, endsInSec: secondsToSeasonEnd(), minDuels: PVP_MIN_DUELS,
    me: me ? { pos: me.pos, rating: me.rating, duels: me.wins + me.losses, reward: pvpRewardFor(me.pos, me.wins + me.losses) } : null,
    lastSeason: mePrev ? { season: prev, pos: mePrev.pos, rating: mePrev.rating, reward: pvpRewardFor(mePrev.pos, mePrev.wins + mePrev.losses), claimed: !!claim.data } : null,
  }, { headers: { "Cache-Control": "no-store" } });
}
