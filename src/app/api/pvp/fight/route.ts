import { z } from "zod";
import { xpRate } from "@/lib/game/rules";
import { action, HttpError, rpc } from "@/lib/api";
import { battleVitals, heroCombatant, loadPlayer } from "@/lib/game/player";
import { PVP_ENERGY_COST } from "@/lib/game/rules";
import { dailyCounts } from "@/lib/game/dailyLimits";
import { rateLimit } from "@/lib/security/rateLimit";
import { eloDelta, simulateDuel } from "@/lib/game/combat";
import { seasonStart } from "@/lib/game/weekly";
import { seasonStats } from "@/lib/game/pvpSeason";

export const POST = action(
  "pvp-fight",
  z.object({ opponent: z.string().regex(/^[A-Za-zÀ-ÿ0-9_]{3,16}$/) }).strict(),
  async ({ user, body, admin }) => {
    const { data: opp } = await admin.from("characters").select("user_id, level").eq("name", body.opponent).maybeSingle();
    if (!opp || opp.user_id === user.id) throw new HttpError(404, "unknown_opponent");

    const [me, them] = await Promise.all([loadPlayer(admin, user.id), loadPlayer(admin, opp.user_id)]);
    if (!me || !them) throw new HttpError(404, "unknown_opponent");
    if (Math.abs(me.row.level - them.row.level) > 5) throw new HttpError(403, "level_gap");
    // Quem desafia luta com a vida/mana/stamina que tem agora (e sai com o que sobrar).
    if (me.hp < Math.ceil(me.maxHp * 0.15)) throw new HttpError(409, "hp_too_low");
    const { count: inBattle } = await admin.from("battles").select("id", { count: "exact", head: true }).eq("user_id", user.id).eq("status", "active");
    if (inBattle) throw new HttpError(409, "in_battle");

    // Máx. 3 ataques ao mesmo alvo por hora (anti "farm" de ranking).
    if (!(await rateLimit(`pvp-target:${user.id}:${opp.user_id}`, 3, 3600))) throw new HttpError(429, "target_cooldown");

    // Limite diário de duelos (15 + renovação com gemas), conferido antes de gastar energia.
    const daily = await dailyCounts(admin, user.id);
    if (daily.duels >= daily.duelLimit) throw new HttpError(429, "daily_duels");

    await rpc(admin, "spend_energy", { p_user: user.id, p_amount: PVP_ENERGY_COST });

    // Quem desafia gasta vida, mana e stamina de verdade; o defensor (offline) luta sempre cheio.
    const va = battleVitals(me), vb = battleVitals({ ...them, hp: them.maxHp });
    const a = heroCombatant(me, va.hp, va.maxHp);
    const b = heroCombatant(them, vb.hp, vb.maxHp);
    const duel = simulateDuel(a, b, { hp: va.hp, mp: va.mp, sp: va.sp });
    await rpc(admin, "set_hp", { p_user: user.id, p_hp: duel.hpA });
    await rpc(admin, "set_vitals", { p_user: user.id, p_mp: duel.mpA, p_sp: duel.spA });

    // Rating da temporada atual (quem ainda não lutou nela conta como 1000: pvpSeason.ts).
    const season = seasonStart();
    const [winner, loser] = duel.aWins ? [me, them] : [them, me];
    const delta = eloDelta(seasonStats(winner.row, season).rating, seasonStats(loser.row, season).rating);
    await rpc(admin, "apply_pvp_result", { p_winner: winner.row.user_id, p_loser: loser.row.user_id, p_delta: delta, p_season: season });

    const gold = duel.aWins ? 10 + me.row.level * 3 : 0;
    const xp = xpRate(duel.aWins ? 20 + me.row.level * 4 : 5 + me.row.level);
    const { data: rec } = await admin
      .from("battles")
      .insert({
        user_id: user.id, kind: "pvp", status: duel.aWins ? "won" : "lost",
        state: { opponent: them.row.name, log: duel.log, hpA: duel.hpA, hpB: duel.hpB, maxA: a.maxHp, maxB: b.maxHp, delta },
      })
      .select("id").single();
    await rpc(admin, "record_event", { p_user: user.id, p_event: "pvp", p_amount: 1 });
    if (duel.aWins) await rpc(admin, "record_event", { p_user: user.id, p_event: "pvp_win", p_amount: 1 });
    const levelUps = await rpc<number>(admin, "grant_rewards", {
      p_user: user.id, p_xp: xp, p_gold: gold, p_item: null, p_reason: "pvp", p_ref: `pvp:${rec?.id}`,
    });

    return {
      won: duel.aWins, delta, rewards: { xp, gold, levelUps },
      me: { name: a.name, maxHp: a.maxHp, hp: duel.hpA, startHp: va.hp, pet: me.pet }, them: { name: b.name, maxHp: b.maxHp, hp: duel.hpB, pet: them.pet },
      log: duel.log,
    };
  },
  { max: 20, windowSec: 60 },
);
