import { NextResponse } from "next/server";
import { getUser } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { jsonError } from "@/lib/security/http";
import { deriveVitals, type CharacterRow } from "@/lib/game/player";
import { MAP_REGIONS, MAP_RULES, regionChapter, tileAt } from "@/lib/game/map";
import { ensureLocation, mapMissions, recoverInSec, regionBoss, startOfUtcDayIso, regionCounts, statusOf, tilePlayers, tileSpawns } from "@/lib/game/mapServer";
import { ENEMY_BY_ID, enemyAt, huntLevel } from "@/lib/game/enemies";

export const dynamic = "force-dynamic";

// Estado do mapa para a tela: minha posição/status, o quadro atual (heróis, criaturas, chefe),
// contagem por quadro da região (minimapa) e missões do dia. Só leitura.
export async function GET() {
  const { user } = await getUser();
  if (!user) return jsonError(401, "unauthorized");
  const admin = createAdminClient();
  const { data: c } = await admin.from("characters").select("*").eq("user_id", user.id).maybeSingle();
  if (!c) return jsonError(404, "no_character");
  const ch = c as CharacterRow;
  const loc = await ensureLocation(admin, user.id);
  const { region_id: region, tile_x: x, tile_y: y } = loc;
  const v = deriveVitals(ch);
  const [players, spawnInfo, boss, counts, missions, { data: w }, { data: hc }] = await Promise.all([
    tilePlayers(admin, region, x, y, { userId: user.id, level: ch.level, loc }),
    tileSpawns(admin, user.id, region, x, y),
    regionBoss(admin, region, x, y),
    regionCounts(admin, region),
    mapMissions(admin, user.id),
    admin.from("wallets").select("fragments").eq("user_id", user.id).maybeSingle(),
    admin.from("user_counters").select("value").eq("user_id", user.id).eq("key", "map_hunts").eq("day", startOfUtcDayIso().slice(0, 10)).maybeSingle(),
  ]);
  const t = tileAt(region, x, y)!;
  const spawns = spawnInfo.spawns.map((s) => {
    const e = ENEMY_BY_ID[s.enemyId];
    const lvl = e ? huntLevel(e, ch.level) : 1;
    const at = e ? enemyAt(e, lvl) : null;
    return { slot: s.slot, spot: s.spot, enemyId: s.enemyId, name: at?.name ?? s.enemyId, image: at?.image ?? "", level: lvl };
  });
  return NextResponse.json({
    me: {
      userId: user.id, name: ch.name, level: ch.level, chapter: ch.story_chapter,
      hp: v.hp, maxHp: v.maxHp, energy: v.energy, status: statusOf(loc, v.maxHp ? v.hp / v.maxHp : 1),
      recoverInSec: recoverInSec(v.hp, v.maxHp), carried: loc.fragments_carried, banked: Number((w as { fragments?: number } | null)?.fragments ?? 0),
      shieldUntil: loc.pvp_shield_until, recoveringUntil: loc.recovering_until, recallAt: loc.recall_at, recallReadyAt: loc.recall_ready_at,
      movedAt: loc.moved_at, duelId: loc.duel_id, huntsToday: Number((hc as { value?: number } | null)?.value ?? 0),
    },
    pos: { region, x, y },
    tile: { name: t.name, zone: t.zone, gateway: t.gateway ?? null, dungeon: t.dungeon ?? null, boss: !!t.boss },
    players, spawns, boss, counts, missions,
    unlocked: MAP_REGIONS.filter((r) => ch.story_chapter >= regionChapter(r.id)).map((r) => r.id),
    rules: { moveCooldownMs: MAP_RULES.moveCooldownMs, turnSec: MAP_RULES.turnSec, dailyMapHunts: MAP_RULES.dailyMapHunts, recallChannelSec: MAP_RULES.recallChannelSec },
    serverNow: new Date().toISOString(),
  }, { headers: { "Cache-Control": "no-store" } });
}
