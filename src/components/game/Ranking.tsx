"use client";

import { useCallback, useEffect, useState } from "react";
import { motion } from "motion/react";
import type { GameCtx } from "./GameApp";
import { WEEKLY_PARTICIPATION, WEEKLY_POINTS, WEEKLY_REWARDS, type WeeklyTier } from "@/lib/game/weekly";
import { fmtTime, post } from "./api";
import { Panel } from "./ui";
import Avatar from "./Avatar";
import ProfileCard from "./ProfileCard";
import { play } from "./sfx";
import { useT } from "@/lib/i18n/client";
import type { TFn } from "@/lib/i18n/translate";
import { PVP_MIN_DUELS, PVP_REWARDS, type PvpTier } from "@/lib/game/pvpSeason";

type Base = { pos: number; name: string; raceName: string; level: number; portrait: string; frame: string | null; title: string | null };
type GlobalRow = Base & { pvp_rating: number; pvp_wins: number; pvp_losses: number };
type WeekRow = Base & { score: number };
type Pvp = {
  season: string; endsInSec: number; rows: GlobalRow[]; minDuels: number;
  me: { pos: number; rating: number; duels: number; reward: PvpTier | null } | null;
  lastSeason: { season: string; pos: number; rating: number; reward: PvpTier | null; claimed: boolean } | null;
};
type Week = {
  week: string; endsInSec: number; rows: WeekRow[];
  me: { pos: number; score: number; reward: WeeklyTier | null } | null;
  lastWeek: { week: string; pos: number; score: number; reward: WeeklyTier | null; claimed: boolean } | null;
};

const medal = ["🥇", "🥈", "🥉"];
const TITLE_NAME: Record<string, string> = { title_campeao: "título “Campeão Semanal”", title_gladiador: "título “Gladiador de Aethelgard”" };
const prize = (tr: TFn, p: { gems: number; gold: number; cosmetic?: string } | null) =>
  p ? [p.gems && `💎 ${p.gems}`, p.gold && `🪙 ${p.gold}`, p.cosmetic && tr(TITLE_NAME[p.cosmetic] ?? "título")].filter(Boolean).join(" + ") : "—";

export default function Ranking({ ctx }: { ctx: GameCtx }) {
  const t = useT();
  const [scope, setScope] = useState<"week" | "global">("week");
  const [week, setWeek] = useState<Week | null>(null);
  const [pvp, setPvp] = useState<Pvp | null>(null);
  const [busy, setBusy] = useState(false);
  const [profile, setProfile] = useState<string | null>(null);
  const [loadedAt, setLoadedAt] = useState(Date.now());
  const [, tick] = useState(0);

  const load = useCallback(async () => {
    const [w, g] = await Promise.all([
      fetch("/api/ranking?scope=week", { cache: "no-store" }).then((r) => (r.ok ? r.json() : null)),
      fetch("/api/ranking").then((r) => (r.ok ? r.json() : null)),
    ]);
    setWeek(w); setPvp(g ?? { season: "", endsInSec: 0, rows: [], minDuels: PVP_MIN_DUELS, me: null, lastSeason: null }); setLoadedAt(Date.now());
  }, []);
  useEffect(() => { load(); const t = setInterval(() => tick((n) => n + 1), 1000); return () => clearInterval(t); }, [load]);

  async function claim(kind: "week" | "pvp" = "week") {
    setBusy(true);
    try {
      const r = await post<{ pos: number; gems: number; gold: number; cosmetic?: string }>(kind === "pvp" ? "/api/ranking/pvp-claim" : "/api/ranking/claim");
      play("victory");
      ctx.toast(`🏆 ${t(kind === "pvp" ? "Prêmio da temporada PvP ({n}º):" : "Prêmio da temporada ({n}º):", { n: r.pos })} ${prize(t, r)}`, "reward");
      await Promise.all([load(), ctx.refresh()]);
    } catch (e) {
      ctx.toast((e as Error).message, "error");
    } finally {
      setBusy(false);
    }
  }

  const lw = week?.lastWeek;
  const lp = pvp?.lastSeason;
  return (
    <div className="space-y-5">
      {lw?.reward && !lw.claimed && (
        <motion.div initial={{ scale: 0.95, opacity: 0 }} animate={{ scale: 1, opacity: 1 }}
          className="panel flex flex-wrap items-center gap-4 bg-gradient-to-r from-amber-900/50 to-fuchsia-900/30 p-5 ring-2 ring-gold">
          <span className="text-4xl">{medal[lw.pos - 1] ?? "🏆"}</span>
          <div className="min-w-0 flex-1">
            <p className="font-display text-lg">{t("A temporada passada terminou! Você ficou em {p}º com {s} pontos.", { p: lw.pos, s: lw.score })}</p>
            <p className="text-sm text-white/70">{t("Prêmio:")} {prize(t, lw.reward)}</p>
          </div>
          <button className="btn-gold" disabled={busy} onClick={() => claim("week")}>{t("Resgatar prêmio")}</button>
        </motion.div>
      )}
      {lp?.reward && !lp.claimed && (
        <motion.div initial={{ scale: 0.95, opacity: 0 }} animate={{ scale: 1, opacity: 1 }}
          className="panel flex flex-wrap items-center gap-4 bg-gradient-to-r from-red-900/50 to-amber-900/30 p-5 ring-2 ring-gold">
          <span className="text-4xl">{medal[lp.pos - 1] ?? "⚔️"}</span>
          <div className="min-w-0 flex-1">
            <p className="font-display text-lg">{t("A temporada PvP passada terminou! Você ficou em {p}º com {r} de rating.", { p: lp.pos, r: lp.rating })}</p>
            <p className="text-sm text-white/70">{t("Prêmio:")} {prize(t, lp.reward)}</p>
          </div>
          <button className="btn-gold" disabled={busy} onClick={() => claim("pvp")}>{t("Resgatar prêmio")}</button>
        </motion.div>
      )}

      <div className="flex flex-wrap items-center gap-2">
        {([["week", "📅 Temporada (14 dias)"], ["global", "⚔️ PvP (Rating da temporada)"]] as const).map(([k, l]) => (
          <button key={k} onClick={() => setScope(k)} className={`rounded-lg px-4 py-2 text-sm font-display ${scope === k ? "bg-gold text-ink" : "bg-white/5 text-white/70"}`}>{t(l)}</button>
        ))}
        {(scope === "week" ? week : pvp) && (
          <span className="ml-auto rounded-full bg-ember/30 px-3 py-1 text-xs">{t(scope === "week" ? "Termina em {tempo}" : "Zera em {tempo}", { tempo: fmtTime((scope === "week" ? week! : pvp!).endsInSec - (Date.now() - loadedAt) / 1000) })}</span>
        )}
      </div>

      {scope === "week" ? (
        <div className="grid gap-5 lg:grid-cols-[1fr_300px]">
          <Panel className="overflow-x-auto p-2">
            {week?.me && (
              <p className="m-2 rounded-lg bg-gold/10 px-3 py-2 text-sm">
                {t("Você está em")} <b>{week.me.pos}º</b> {t("com")} <b>{week.me.score}</b> {t("pontos")}{week.me.reward ? ` · ${t("prêmio atual:")} ${prize(t, week.me.reward)}` : ""}.
              </p>
            )}
            <Table onName={setProfile} rows={week?.rows ?? null} me={ctx.state.character.name} cols={[[t("Pontos"), (r) => <span className="font-display text-gold">{(r as WeekRow).score}</span>]]}
              empty={t("Ninguém pontuou ainda nesta temporada. Seja o primeiro!")} />
          </Panel>
          <div className="space-y-4">
            <Panel className="p-4 text-sm">
              <h3 className="font-display text-gold">{t("Como pontuar")}</h3>
              <ul className="mt-2 space-y-1 text-white/80">
                <li>{t("🏟️ Vitória na Arena:")} <b>{WEEKLY_POINTS.pvp_win}</b></li>
                <li>{t("👑 Chefe derrotado:")} <b>{WEEKLY_POINTS.boss_win}</b></li>
                <li>{t("📜 Missão concluída:")} <b>{WEEKLY_POINTS.quest}</b></li>
                <li>{t("⚔️ Caçada vencida:")} <b>{WEEKLY_POINTS.pve_win}</b></li>
              </ul>
            </Panel>
            <Panel className="p-4 text-sm">
              <h3 className="font-display text-gold">{t("Prêmios da temporada")}</h3>
              <ul className="mt-2 space-y-1.5">
                {WEEKLY_REWARDS.map((w) => <li key={w.label} className="flex justify-between gap-2"><span className="text-white/70">{t(w.label)}</span><span className="text-right">{prize(t, w)}</span></li>)}
                <li className="flex justify-between gap-2"><span className="text-white/70">{t("{n}+ pontos", { n: WEEKLY_PARTICIPATION.minScore })}</span><span>{prize(t, WEEKLY_PARTICIPATION)}</span></li>
              </ul>
              <p className="mt-3 text-[11px] text-white/40">{t("Cada temporada dura 14 dias, de segunda a domingo da semana seguinte (horário UTC). Resgate o prêmio durante a temporada seguinte.")}</p>
            </Panel>
          </div>
        </div>
      ) : (
        <div className="grid gap-5 lg:grid-cols-[1fr_300px]">
          <Panel className="overflow-x-auto p-2">
            {pvp?.me && (
              <p className="m-2 rounded-lg bg-gold/10 px-3 py-2 text-sm">
                {t("Você está em")} <b>{pvp.me.pos}º</b> {t("com")} <b>{pvp.me.rating}</b> {t("de rating")}
                {pvp.me.duels < pvp.minDuels
                  ? ` · ${t("faça mais {n} duelo(s) para disputar prêmio", { n: pvp.minDuels - pvp.me.duels })}`
                  : pvp.me.reward ? ` · ${t("prêmio atual:")} ${prize(t, pvp.me.reward)}` : ""}.
              </p>
            )}
            <Table onName={setProfile} rows={pvp?.rows ?? null} me={ctx.state.character.name} cols={[
              [t("Rating"), (r) => <span className="font-display text-gold">{(r as GlobalRow).pvp_rating}</span>],
              [t("V/D"), (r) => <span className="text-white/60">{(r as GlobalRow).pvp_wins}/{(r as GlobalRow).pvp_losses}</span>],
            ]} empty={t("Ninguém duelou ainda nesta temporada. Vá à Arena e seja o primeiro!")} />
          </Panel>
          <Panel className="h-fit p-4 text-sm">
            <h3 className="font-display text-gold">{t("Prêmios da temporada PvP")}</h3>
            <ul className="mt-2 space-y-1.5">
              {PVP_REWARDS.map((w) => <li key={w.label} className="flex justify-between gap-2"><span className="text-white/70">{t(w.label)}</span><span className="text-right">{prize(t, w)}</span></li>)}
            </ul>
            <p className="mt-3 text-[11px] text-white/40">{t("A cada 14 dias o rating de todos volta a 1000 e o ranking recomeça. Para receber prêmio é preciso ter feito pelo menos {n} duelos na temporada. Resgate durante a temporada seguinte.", { n: PVP_MIN_DUELS })}</p>
          </Panel>
        </div>
      )}
      <ProfileCard name={profile} onClose={() => setProfile(null)} onError={(m) => ctx.toast(m, "error")} />
    </div>
  );
}

function Table({ rows, cols, me, empty, onName }: { rows: Base[] | null; cols: [string, (r: Base) => React.ReactNode][]; me: string; empty: string; onName?: (n: string) => void }) {
  const t = useT();
  if (!rows) return <p className="p-6 text-center text-white/50">{t("Carregando…")}</p>;
  if (!rows.length) return <p className="p-6 text-center text-white/50">{empty}</p>;
  return (
    <table className="w-full text-sm">
      <thead className="text-left text-xs uppercase text-white/40">
        <tr><th className="p-3">#</th><th>{t("Herói")}</th><th className="hidden sm:table-cell">{t("Raça")}</th><th>{t("Nível")}</th>{cols.map(([h]) => <th key={h}>{h}</th>)}</tr>
      </thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.name} className={`border-t border-white/5 ${r.name === me ? "bg-gold/10" : ""}`}>
            <td className="p-3 font-display">{medal[r.pos - 1] ?? r.pos}</td>
            <td><div className="flex items-center gap-2 py-1"><Avatar src={r.portrait} frame={r.frame} size={36} /><div className="min-w-0"><button type="button" onClick={() => onName?.(r.name)} className="truncate font-display hover:underline">{r.name}</button>{r.title && <p className="text-[11px] text-amber-200/80">« {r.title} »</p>}</div></div></td>
            <td className="hidden text-white/60 sm:table-cell">{r.raceName}</td>
            <td>{r.level}</td>
            {cols.map(([h, f]) => <td key={h}>{f(r)}</td>)}
          </tr>
        ))}
      </tbody>
    </table>
  );
}
