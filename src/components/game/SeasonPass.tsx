"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { ITEM_BY_ID } from "@/lib/game/items";
import { PET_BY_ID } from "@/lib/game/pets";
import Image from "next/image";
import { motion } from "motion/react";
import type { GameCtx } from "./GameApp";
import { PASS_POINTS, PASS_PRICE_GEMS, PASS_REWARDS, PASS_TIER_POINTS, PASS_TIERS, PREMIUM_TOTAL_GEMS, PASS_DUNGEON_BONUS, type PassReward } from "@/lib/game/seasonPass";
import { fmtTime, post } from "./api";
import { Bar, Panel } from "./ui";
import { play } from "./sfx";
import { useT } from "@/lib/i18n/client";

type Data = { season: { id: string; name: string; endsInSec: number }; points: number; tier: number; premium: boolean; claimed: string[] };

export default function SeasonPass({ ctx }: { ctx: GameCtx }) {
  const t = useT();
  const [d, setD] = useState<Data | null>(null);
  const [busy, setBusy] = useState(false);
  const scroller = useRef<HTMLDivElement>(null);

  const load = useCallback(async () => {
    const r = await fetch("/api/pass", { cache: "no-store" });
    if (r.ok) setD(await r.json());
  }, []);
  useEffect(() => { load(); }, [load]);
  // Rola até o nível atual.
  useEffect(() => {
    if (!d || !scroller.current) return;
    const el = scroller.current.querySelector<HTMLElement>(`[data-tier="${Math.max(1, d.tier)}"]`);
    if (el) scroller.current.scrollLeft = el.offsetLeft - 80;
  }, [d?.tier]); // eslint-disable-line react-hooks/exhaustive-deps

  async function run(url: string, body: object, ok: string) {
    setBusy(true);
    try {
      await post(url, body);
      play("coin");
      ctx.toast(ok, "reward");
      await Promise.all([load(), ctx.refresh()]);
    } catch (e) {
      ctx.toast((e as Error).message, "error");
    } finally {
      setBusy(false);
    }
  }

  if (!d) return <p className="text-white/50">{t("Carregando passe…")}</p>;
  const inTier = d.tier >= PASS_TIERS ? PASS_TIER_POINTS : d.points % PASS_TIER_POINTS;
  const claimable = PASS_REWARDS.filter((r) => r.tier <= d.tier).reduce((n, r) =>
    n + (d.claimed.includes(`${r.tier}:free`) ? 0 : 1) + (d.premium && !d.claimed.includes(`${r.tier}:premium`) ? 1 : 0), 0);

  async function claimAll() {
    setBusy(true);
    let n = 0;
    for (const r of PASS_REWARDS.filter((x) => x.tier <= d!.tier)) {
      for (const track of ["free", "premium"] as const) {
        if (track === "premium" && !d!.premium) continue;
        if (d!.claimed.includes(`${r.tier}:${track}`)) continue;
        try { await post("/api/pass/claim", { tier: r.tier, track }); n++; } catch { /* segue */ }
      }
    }
    play("victory");
    ctx.toast(`🎁 ${n} recompensa(s) resgatada(s)!`, "reward");
    await Promise.all([load(), ctx.refresh()]);
    setBusy(false);
  }

  return (
    <div className="space-y-5">
      <Panel className="relative overflow-hidden p-6">
        <div aria-hidden className="absolute inset-0 bg-gradient-to-r from-fuchsia-900/40 via-transparent to-amber-900/30" />
        <div className="relative flex flex-wrap items-center gap-5">
          <div className="min-w-0 flex-1">
            <p className="text-xs uppercase tracking-[0.25em] text-white/60">{t("Passe de Temporada")}</p>
            <h2 className="font-display text-3xl capitalize text-gold">{/^\d{4}-\d{2}$/.test(d.season.id) ? new Date(d.season.id + "-15T00:00:00Z").toLocaleDateString(t.locale, { month: "long", year: "numeric", timeZone: "UTC" }) : d.season.name}</h2>
            <p className="text-sm text-white/60">{t("Termina em {tempo}", { tempo: fmtTime(d.season.endsInSec) })} · {t("Nível")} <b className="text-white">{d.tier}</b>/{PASS_TIERS}</p>
            <div className="mt-3 max-w-md"><Bar value={inTier} max={PASS_TIER_POINTS} color="bg-gradient-to-r from-fuchsia-500 to-gold" label={d.tier >= PASS_TIERS ? t("Passe completo!") : t("Próximo nível: {a}/{b} pontos", { a: inTier, b: PASS_TIER_POINTS })} /></div>
          </div>
          <div className="flex flex-col items-stretch gap-2">
            {claimable > 0 && <button className="btn-gold" disabled={busy} onClick={claimAll}>{t("Resgatar tudo ({n})", { n: claimable })}</button>}
            {!d.premium ? (
              <motion.button whileHover={{ scale: 1.03 }} disabled={busy || ctx.state.wallet.gems < PASS_PRICE_GEMS}
                onClick={() => run("/api/pass/buy", {}, "👑 Passe Premium ativado!")}
                className="rounded-xl bg-gradient-to-r from-fuchsia-600 to-amber-500 px-5 py-3 text-left font-display shadow-lg disabled:opacity-50">
                <span className="block text-lg">👑 Ativar Premium · 💎 {PASS_PRICE_GEMS}</span>
                <span className="block text-xs font-sans text-white/80">{t("Devolve 💎 {n} ao completar · 2 pets · moldura e título", { n: PREMIUM_TOTAL_GEMS })}</span>
              </motion.button>
            ) : <span className="rounded-lg bg-fuchsia-600/30 px-4 py-2 text-center font-display text-sm">{t("👑 Premium ativo · +{n} entrada diária nas masmorras", { n: PASS_DUNGEON_BONUS })}</span>}
          </div>
        </div>
      </Panel>

      <Panel className="p-3">
        <div ref={scroller} className="overflow-x-auto pb-2">
          <div className="grid w-max grid-flow-col gap-2" style={{ gridTemplateRows: "auto auto auto" }}>
            {PASS_REWARDS.map((r) => {
              const reached = r.tier <= d.tier;
              return (
                <div key={r.tier} data-tier={r.tier} className="contents">
                  <div className={`text-center font-display text-sm ${reached ? "text-gold" : "text-white/40"}`}>{r.tier}</div>
                  <Cell reward={r.free} reached={reached} claimed={d.claimed.includes(`${r.tier}:free`)} locked={false} busy={busy}
                    onClaim={() => run("/api/pass/claim", { tier: r.tier, track: "free" }, `🎁 ${t(r.free.label)}`)} />
                  <Cell reward={r.premium} reached={reached} claimed={d.claimed.includes(`${r.tier}:premium`)} locked={!d.premium} premium busy={busy}
                    onClaim={() => run("/api/pass/claim", { tier: r.tier, track: "premium" }, `👑 ${t(r.premium.label)}`)} />
                </div>
              );
            })}
          </div>
        </div>
        <div className="mt-1 flex gap-4 text-[11px] text-white/50"><span>{t("Linha de cima: grátis")}</span><span>{t("Linha de baixo: 👑 premium")}</span></div>
      </Panel>

      <Panel className="p-4 text-sm ring-1 ring-fuchsia-500/40">
        <h3 className="font-display text-gold">{t("👑 O que o Passe Premium dá")}</h3>
        <ul className="mt-2 grid gap-1.5 sm:grid-cols-2">
          <li>💎 {t("{n} gemas no total (mais do que o preço: o passe se paga)", { n: PREMIUM_TOTAL_GEMS })}</li>
          <li>🧪 {t("2 Elixires da Sabedoria (2h e 3h): +50% de XP em tudo. Ficam no inventário até você usar.")}</li>
          <li>🐢 {t("Pet Tartaruga de Cristal (nível 10): mais defesa e vida.")}</li>
          <li>🔥 {t("Pet lendário Fênix (nível 25): fortalece todos os atributos.")}</li>
          <li>🖼️ {t("Moldura da Temporada (nível 15) e título “Herói da Temporada” (nível 30).")}</li>
          <li>🧪 {t("Poções de Vida a cada 3 níveis (cada uma cura 20% da vida, mín. 60).")}</li>
          <li>🗝️ {t("+{n} entrada por dia em cada masmorra enquanto o premium estiver ativo.", { n: PASS_DUNGEON_BONUS })}</li>
        </ul>
      </Panel>

      <Panel className="p-4 text-sm">
        <h3 className="font-display text-gold">{t("Como ganhar pontos do passe")}</h3>
        <ul className="mt-2 grid gap-1 sm:grid-cols-5">
          <li>{t("📜 Missão:")} <b>{PASS_POINTS.quest}</b></li>
          <li>{t("👑 Chefe:")} <b>{PASS_POINTS.boss_win}</b></li>
          <li>{t("🎁 Login do dia:")} <b>{PASS_POINTS.login}</b></li>
          <li>{t("🏟️ Duelo na Arena:")} <b>{PASS_POINTS.pvp}</b></li>
          <li>{t("⚔️ Caçada vencida:")} <b>{PASS_POINTS.pve_win}</b></li>
        </ul>
        <p className="mt-2 text-[11px] text-white/40">{t("Cada {n} pontos = 1 nível. A temporada dura o mês inteiro (UTC); recompensas não resgatadas expiram no fim do mês.", { n: PASS_TIER_POINTS })}</p>
      </Panel>
    </div>
  );
}

/** O que a recompensa faz (item, pet, moldura, título), para mostrar embaixo do nome. */
function rewardDesc(r: PassReward): string | null {
  if (r.item) return ITEM_BY_ID[r.item.id]?.description ?? (r.item.id === "pocao_vida" ? "Cada poção cura 20% da vida (mín. 60)." : null);
  if (r.pet) return PET_BY_ID[r.pet]?.description ?? null;
  if (r.cosmetic?.startsWith("frame")) return "Moldura brilhante no seu retrato.";
  if (r.cosmetic?.startsWith("title")) return "Título exibido ao lado do seu nome.";
  return null;
}

function Cell({ reward, reached, claimed, locked, premium, busy, onClaim }: { reward: PassReward; reached: boolean; claimed: boolean; locked: boolean; premium?: boolean; busy: boolean; onClaim: () => void }) {
  const t = useT();
  const can = reached && !claimed && !locked;
  return (
    <button disabled={!can || busy} onClick={onClaim} title={[t(reward.label), rewardDesc(reward) && t(rewardDesc(reward)!)].filter(Boolean).join(" — ")}
      className={`relative flex h-32 w-32 flex-col items-center justify-center gap-1 rounded-lg p-2 text-center text-[11px] transition
        ${premium ? "bg-gradient-to-b from-fuchsia-900/50 to-black/40" : "bg-black/40"}
        ${can ? "ring-2 ring-gold hover:-translate-y-0.5" : ""} ${claimed ? "opacity-40" : ""} ${!reached ? "opacity-60" : ""}`}>
      {reward.icon ? <Image src={reward.icon} alt="" width={44} height={44} className="rounded" /> : <span className="text-2xl">{reward.cosmetic ? "🖼️" : "🪙"}</span>}
      <span className="leading-tight">{t(reward.label)}</span>
      {rewardDesc(reward) && <span className="text-[9px] leading-tight text-white/60">{t(rewardDesc(reward)!)}</span>}
      {claimed && <span className="absolute right-1 top-1 text-emerald-300">✔</span>}
      {locked && <span className="absolute right-1 top-1">🔒</span>}
    </button>
  );
}
