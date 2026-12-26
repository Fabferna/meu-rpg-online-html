"use client";

import { useEffect, useState } from "react";
import { skillCost } from "@/lib/game/resources";
import { ELEMENT_INFO, matchup, type Element } from "@/lib/game/elements";
import Image from "next/image";
import { AnimatePresence, motion } from "motion/react";
import type { GameCtx } from "./GameApp";
import { PET_ABILITY, PET_BY_ID } from "@/lib/game/pets";
import type { BattleState, LogEntry, PlayerAction } from "@/lib/game/combat";
import type { TFn } from "@/lib/i18n/translate";
import { ENEMIES, ENEMY_BY_ID, enemyAt, huntLevel } from "@/lib/game/enemies";
import { HUNT_REFILL, PVE_ENERGY_COST, xpRate } from "@/lib/game/rules";
import { SKILL_BY_ID, skillPower } from "@/lib/game/skills";
import Dungeons from "./Dungeons";
import { ITEM_BY_ID } from "@/lib/game/items";
import { gearAllowed, topDrops, type LootResult } from "@/lib/game/loot";
import { pctText } from "./GearCard";
import { REGION_BY_ID, REGION_OF_ENEMY, regionUnlocked } from "@/lib/game/regions";
import { post, RARITY_LABEL, RARITY_STYLE } from "./api";
import { play } from "./sfx";
import { Bar, Panel } from "./ui";
import { useT } from "@/lib/i18n/client";
import { battleFxIds, fxFor, preloadFx } from "./fx/fxMap";
import { FxSprite } from "./fx/FxSprite";
import { FxToggle } from "./fx/FxToggle";
import { useBattleFx, type FxCue, type FxFloat, type FxSpriteOn } from "./fx/useBattleFx";
import { BattleStage } from "./battle3d/BattleStage";
import { Toggle3D } from "./battle3d/Toggle3D";
import { set3d, use3d } from "./battle3d/settings";
import { artFamily } from "./battle3d/looks";
import { POTION_IMAGE, POTION_KINDS, POTION_LABEL, POTIONS, type PotionKind } from "@/lib/game/vitals";

/** Ação de cada poção (o servidor gasta a poção e aplica a Alquimia: combat.ts). */
const POTION_ACT: Record<PotionKind, PlayerAction> = { hp: "potion", mp: "potion_mp", sp: "potion_sp" };
const POTION_BG: Record<PotionKind, string> = { hp: "bg-life/40", mp: "bg-mana/40", sp: "bg-stamina/30" };

type Result = { outcome: "won" | "lost"; state: BattleState };

export default function Battle({ ctx }: { ctx: GameCtx }) {
  const t = useT();
  const { state } = ctx;
  const [battle, setBattle] = useState<BattleState | null>(state.battle?.state ?? null);
  const [result, setResult] = useState<Result | null>(null);
  const [busy, setBusy] = useState(false);
  const [mode, setMode] = useState<"hunt" | "dungeon">("hunt");
  const [potMenu, setPotMenu] = useState(false);
  const bfx = useBattleFx();
  // Palco 3D: preferência do jogador e se falhou neste aparelho (aí ficam as imagens).
  const want3d = use3d();
  const [failed3d, setFailed3d] = useState(false);
  const show3d = want3d && !failed3d;
  const enemyElement = battle ? ENEMY_BY_ID[battle.enemyId]?.element ?? null : null;
  const fxCtx = { enemyElement, race: state.character.race, petId: state.pet?.petId ?? null };
  const loadoutKey = state.character.loadout.eq.join(",");
  // Pré-carrega os efeitos desta luta (raça, habilidades equipadas, elemento do inimigo).
  useEffect(() => {
    if (battle) preloadFx(battleFxIds(loadoutKey.split(","), fxCtx));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [battle?.enemyId, loadoutKey, enemyElement, fxCtx.petId]);

  async function start(enemyId: string | null) {
    setBusy(true);
    try {
      // null = enfrentar o Errante que está esperando (encontro raro).
      if (enemyId) await post("/api/battle/start", { enemyId });
      else await post("/api/rare/start");
      await ctx.refresh();
      const res = await fetch("/api/state", { cache: "no-store" }).then((r) => r.json());
      setBattle(res.battle?.state ?? null);
    } catch (e) {
      ctx.toast((e as Error).message, "error");
    } finally {
      setBusy(false);
    }
  }

  function showFloats(entries: LogEntry[], after?: BattleState): number {
    const cues: FxCue[] = entries.map((l) => {
      const target = l.target ?? (l.action === "defend" || l.action === "potion" || ((l.action === "racial" || l.action === "skill" || l.action === "pet") && l.heal && !l.dmg) ? l.actor : l.actor === "player" ? "enemy" : "player");
      const text = l.action === "pet" ? (l.dmg ? `🐾 -${l.dmg}` : `🐾 +${l.heal ?? 0}`) : l.action === "potion" && l.potion === "mp" ? `+${l.mp ?? 0} 💧` : l.action === "potion" && l.potion === "sp" ? `+${l.sp ?? 0} 💪` : l.action === "stunned" ? t("Atordoado!") : l.miss ? t("Esquivou!") : l.heal ? `+${l.heal}` : l.action === "poison" ? `☠️ -${l.dmg}` : `${l.crit ? `${t("CRÍTICO")} ` : ""}-${l.dmg}`;
      const color = l.action === "pet" ? (l.dmg ? "text-orange-300" : "text-emerald-300") : l.action === "potion" && l.potion === "mp" ? "text-sky-300" : l.action === "potion" && l.potion === "sp" ? "text-lime-300" : l.action === "poison" ? "text-lime-300" : l.action === "stunned" ? "text-sky-300" : l.heal ? "text-emerald-300" : l.crit ? "text-amber-300 text-3xl" : l.miss ? "text-white/70" : "text-red-400";
      // Investida só para quem golpeia o outro lado (não para veneno, atordoamento, poção, defesa ou cura própria).
      const strikes = target !== l.actor && l.action !== "poison" && l.action !== "stunned" && l.action !== "pet";
      return {
        target, actor: strikes ? l.actor : undefined, sprite: fxFor(l, fxCtx), float: { text, color },
        shake: !!l.dmg && !l.miss && l.action !== "poison",
        onImpact: () => {
          if (l.action === "stunned") play("miss");
          else if (l.action === "poison") play("hurt");
          else if (l.action === "pet") play(l.dmg ? "hit" : "heal");
          else if (l.action === "racial") play(l.heal ? "defend" : "skill");
          else if (l.action === "defend") play("defend");
          else if (l.action === "potion") play("heal");
          else if (l.miss) play("miss");
          else if (l.actor === "player") play(l.action === "skill" ? "skill" : l.crit ? "crit" : "hit");
          else play(l.crit ? "crit" : "hurt");
        },
      };
    });
    // Quem caiu neste turno vira pó (só visual; o resultado já veio do servidor).
    if (after && after.enemy.hp <= 0) cues.push({ target: "enemy", sprite: "ko" });
    if (after && after.player.hp <= 0) cues.push({ target: "player", sprite: "ko" });
    return bfx.play(cues);
  }

  async function act(action: PlayerAction) {
    if (!battle) return;
    setBusy(true);
    try {
      const res = await post<{ outcome: "won" | "lost" | "active"; state: BattleState; stageCleared?: { stage: number; rewards?: { xp: number; gold: number; loot?: LootResult[] } } }>("/api/battle/action", { action });
      if (res.stageCleared) {
        play("victory");
        ctx.toast(t("🗝️ Estágio {n} vencido! +{xp} XP · +{gold} 🪙 — você descansa (+25% de vida) e segue!", { n: res.stageCleared.stage, xp: res.stageCleared.rewards?.xp ?? 0, gold: res.stageCleared.rewards?.gold ?? 0 }), "reward");
        for (const l of res.stageCleared.rewards?.loot ?? []) ctx.toast(lootToast(t, l), "reward");
        setBattle(res.state);
        ctx.refresh();
        return;
      }
      const fxMs = showFloats(res.state.log.filter((l) => l.turn === res.state.turn), res.state);
      setBattle(res.state);
      if (res.outcome !== "active") {
        setTimeout(() => {
          setResult({ outcome: res.outcome as "won" | "lost", state: res.state });
          play(res.outcome === "won" ? "victory" : "defeat");
        }, Math.max(600, fxMs + 150));
        await ctx.refresh();
      } else if (action === "potion" || action === "potion_mp" || action === "potion_sp") {
        await ctx.refresh();
      }
    } catch (e) {
      ctx.toast((e as Error).message, "error");
      // A tela pode ter ficado para trás (outra aba, clique duplo, luta já encerrada): busca o estado real.
      await resync();
    } finally {
      setBusy(false);
    }
  }

  async function resync() {
    try {
      const res = await fetch("/api/state", { cache: "no-store" }).then((r) => r.json());
      setBattle(res.battle?.state ?? null);
      await ctx.refresh();
    } catch { /* sem rede: mantém a tela */ }
  }

  async function refill() {
    if (!confirm(t("Gastar 💎 {g} para ganhar +{n} caçadas hoje?", { g: HUNT_REFILL.gems, n: HUNT_REFILL.hunts }))) return;
    setBusy(true);
    try {
      await post("/api/battle/refill");
      play("coin");
      ctx.toast(t("+{n} caçadas liberadas para hoje!", { n: HUNT_REFILL.hunts }), "reward");
      await ctx.refresh();
    } catch (e) {
      ctx.toast((e as Error).message, "error");
    } finally {
      setBusy(false);
    }
  }

  async function flee() {
    setBusy(true);
    try {
      const fromMap = !!battle?.map;
      await post("/api/battle/flee");
      setBattle(null);
      ctx.toast(t("Você fugiu da batalha."));
      await ctx.refresh();
      if (fromMap) ctx.go?.("map");
    } catch (e) {
      ctx.toast((e as Error).message, "error");
      await resync();
    } finally {
      setBusy(false);
    }
  }

  if (result) {
    const r = result.state.rewards;
    return (
      <Panel className="mx-auto max-w-md p-8 text-center">
        <motion.h2 initial={{ scale: 0.5, opacity: 0 }} animate={{ scale: 1, opacity: 1 }} transition={{ type: "spring" }}
          className={`font-display text-4xl font-black ${result.outcome === "won" ? "text-gold" : "text-red-400"}`}>
          {result.outcome === "won" ? t("VITÓRIA!") : t("DERROTA")}
        </motion.h2>
        {r ? (
          <div className="mt-6 space-y-2">
            <p>✨ +{r.xp} XP</p>
            <p>🪙 +{r.gold} {t("ouro")}</p>
            {r.loot && r.loot.length > 0 ? <LootList loot={r.loot} onBag={() => { setResult(null); setBattle(null); ctx.go?.("inventory"); }} />
              : r.item && <p className="text-amber-300">🎁 {t(ITEM_BY_ID[r.item]?.name ?? "Item encontrado!")}</p>}
            {result.state.rareSpawn && ENEMY_BY_ID[result.state.rareSpawn] && (
              <div className="mt-3 rounded-lg bg-amber-500/15 p-3 ring-1 ring-amber-400/50">
                <p className="font-display text-amber-200">{t("⭐ Um Errante apareceu: {x}!", { x: t(ENEMY_BY_ID[result.state.rareSpawn].name) })}</p>
                <p className="text-xs text-white/70">{t("Ele espera por você na Caçada até o fim do dia: 3× XP e ouro, equipamento garantido e sem gastar energia.")}</p>
              </div>
            )}
            {result.state.storyResult && (
              <div className="mt-3 rounded-lg bg-gold/10 p-3">
                <p className="font-display text-gold">{t("📖 Capítulo {n} concluído!", { n: result.state.story ?? 0 })}</p>
                <p>✨ {result.state.storyResult.xp} XP · 🪙 {result.state.storyResult.gold}{result.state.storyResult.gems ? ` · 💎 ${result.state.storyResult.gems}` : ""}</p>
                {result.state.storyResult.item && <p className="text-amber-300">✨ {t(ITEM_BY_ID[result.state.storyResult.item]?.name ?? "")}</p>}
                <p className="mt-1 text-xs text-white/60">{t("Veja a continuação na aba 🗺️ Mundo.")}</p>
              </div>
            )}
            {result.state.dungeon?.chest && (
              <div className="mt-3 flex items-center gap-3 rounded-lg bg-gold/10 p-3 text-left ring-1 ring-gold/50">
                <Image src="/assets/items/tier/bau_masmorra.webp" alt="" width={56} height={56} className="shrink-0" />
                <div className="min-w-0">
                  <p className="font-display text-gold">{t("🎁 {x} foi para o seu inventário!", { x: t(ITEM_BY_ID[result.state.dungeon.chest.item ?? ""]?.name ?? result.state.dungeon.name) })}</p>
                  <p className="text-xs text-white/70">{t("Abra quando quiser: ouro, gemas e chance de item raro.")}</p>
                  <button className="mt-1 text-xs text-gold underline" onClick={() => { setResult(null); setBattle(null); ctx.go?.("inventory"); }}>{t("🎒 Ir para o inventário")}</button>
                </div>
              </div>
            )}
            {r.levelUps > 0 && (
              <div className="relative">
                {bfx.speed !== "off" && <span className="pointer-events-none absolute left-1/2 top-1/2 h-40 w-40 -translate-x-1/2 -translate-y-1/2"><FxSprite id="levelup" /></span>}
                <p className="relative font-display text-xl text-arcane">{t("⭐ Subiu de nível!")}</p>
              </div>
            )}
          </div>
        ) : (
          <p className="mt-4 text-white/60">{t("Recupere sua vida e tente novamente.")}</p>
        )}
        {result.outcome === "won" && result.state.map?.frags ? (
          <p className="mt-3 text-sm text-sky-200">{t("💠 +{n} fragmentos carregados", { n: result.state.map.frags })}</p>
        ) : null}
        {/* Caçada do mapa: volta para o quadro onde estava. */}
        <button className="btn-gold mt-8 w-full" onClick={() => { const fromMap = !!result.state.map; setResult(null); setBattle(null); if (fromMap) ctx.go?.("map"); }}>
          {result.state.map ? t("🧭 Voltar ao mapa") : t("Continuar")}
        </button>
      </Panel>
    );
  }

  if (battle) {
    // Luta decidida: trava os botões enquanto a queda é mostrada, até abrir o resultado.
    const locked = busy || battle.enemy.hp <= 0 || battle.player.hp <= 0;
    const potQty = (k: PotionKind) => state.inventory.find((i) => i.itemId === POTIONS[k])?.qty ?? 0;
    const pot = POTION_KINDS.reduce((n, k) => n + potQty(k), 0);
    const last = battle.log.slice(-8).reverse();
    const fx = battle.effects ?? {};
    const lo = state.character.loadout;
    // Pet ativo: aparece ao lado do herói e "pula" no turno em que agiu.
    const petDef = state.pet ? PET_BY_ID[state.pet.petId] : undefined;
    const petActed = battle.log.some((l) => l.turn === battle.turn && l.action === "pet");
    const enemyImage = ENEMY_BY_ID[battle.enemyId]?.image ?? battle.enemy.image;
    const heroFx: FighterFxProps = {
      floats: bfx.floats.filter((f) => f.side === "player"), sprites: bfx.sprites.filter((f) => f.side === "player"),
      pet: petDef && state.pet ? { name: petDef.name, image: petDef.image, level: state.pet.level, ability: PET_ABILITY[petDef.id]?.name, acted: petActed, turn: battle.turn } : undefined,
      badges: [fx.pPoison ? `☠️ ${t("Veneno")} ${fx.pPoison}` : "", fx.pStun ? `💫 ${t("Atordoado")}` : "", fx.pStone ? `🪨 ${t("Pele de Pedra")} ${fx.pStone}` : ""],
    };
    const enemyFx: FighterFxProps = {
      floats: bfx.floats.filter((f) => f.side === "enemy"), sprites: bfx.sprites.filter((f) => f.side === "enemy"),
      badges: [fx.ePoison ? `☠️ ${t("Veneno")} ${fx.ePoison}` : "", fx.eStun ? `💫 ${t("Atordoado")}` : "", fx.eWeak ? `📉 ${t("Enfraquecido")}` : ""],
    };
    return (
      <div className="space-y-3 pb-40 sm:space-y-4 sm:pb-0">
        {battle.dungeon && (
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg bg-black/30 px-3 py-2 text-sm sm:px-4">
            <span className="font-display text-gold">🗝️ {battle.dungeon.name}</span>
            <span className="flex gap-1">{Array.from({ length: battle.dungeon.total }, (_, i) => (
              <span key={i} className={`h-2 w-8 rounded-full ${i < battle.dungeon!.stage ? "bg-emerald-500" : i === battle.dungeon!.stage ? "bg-gold animate-pulse" : "bg-white/10"}`} />
            ))}</span>
            <span className="text-white/50">{t("Estágio {a}/{b}", { a: battle.dungeon.stage + 1, b: battle.dungeon.total })}{battle.dungeon.stage === battle.dungeon.total - 1 ? ` · ${t("Guardião!")}` : ""}</span>
          </div>
        )}
        {show3d && (
          <BattleStage hero={{ race: state.character.race, gender: state.character.gender, image: state.character.portrait }} enemy={{ id: battle.enemyId, image: enemyImage, boss: battle.enemy.boss }}
            fightKey={`${battle.enemyId}-${battle.dungeon?.stage ?? 0}`} background={(REGION_OF_ENEMY[artFamily(battle.enemyId)] ?? REGION_BY_ID[state.character.region])?.image}
            still={bfx.speed === "off"} controls={bfx.stage} onFail={() => setFailed3d(true)}
            left={<FighterFx {...heroFx} stage="left" />} right={<FighterFx {...enemyFx} stage="right" />} />
        )}
        <div className="grid grid-cols-2 gap-3 sm:gap-6">
          <Fighter refEl={bfx.playerRef} name={state.character.name} image={state.character.portrait} hp={battle.player.hp} max={battle.player.maxHp} hideImage={show3d} {...heroFx}
            mp={battle.player.mp} maxMp={battle.player.maxMp} sp={battle.player.sp} maxSp={battle.player.maxSp} />
          <Fighter refEl={bfx.enemyRef} name={battle.lvl ? `${t(battle.enemy.name)} · ${t("Nv. {n}", { n: battle.lvl })}` : t(battle.enemy.name)} image={enemyImage} hp={battle.enemy.hp} max={battle.enemy.maxHp} boss={battle.enemy.boss} hideImage={show3d} {...enemyFx} />
        </div>
        {/* Celular: ações fixas no rodapé, sempre ao alcance do polegar. */}
        <div className="fixed inset-x-0 bottom-0 z-40 space-y-1.5 rounded-t-2xl border-t border-white/10 bg-ink/95 p-2 shadow-[0_-8px_24px_#0008] backdrop-blur sm:static sm:z-auto sm:rounded-xl sm:border sm:bg-panel/60 sm:p-4 sm:shadow-none"
          style={{ paddingBottom: "max(0.5rem, env(safe-area-inset-bottom))" }}>
          {lo.eq.length > 0 && (
            <div className={`grid gap-1.5 sm:gap-2 ${lo.eq.length === 1 ? "grid-cols-1" : lo.eq.length === 2 ? "grid-cols-2" : "grid-cols-3"}`}>
              {lo.eq.map((id, i) => {
                const sk = SKILL_BY_ID[id];
                if (!sk) return null;
                const cd = battle.cds?.[id] ?? 0;
                const lv = lo.lv[id] ?? 1;
                const cost = skillCost(sk);
                const have = (cost.res === "mp" ? battle.player.mp ?? battle.player.maxMp : battle.player.sp ?? battle.player.maxSp) ?? 999;
                const short = have < cost.amount;
                return (
                  <motion.button key={id} whileTap={{ scale: 0.94 }} onClick={() => act(`s${i}` as PlayerAction)} disabled={locked || cd > 0 || short} title={t(sk.description)}
                    className="flex min-h-11 min-w-0 items-center gap-1.5 rounded-lg bg-gradient-to-r from-arcane/80 to-fuchsia-700/70 px-2 py-1.5 text-left font-display text-xs transition hover:brightness-110 disabled:opacity-40 sm:gap-2 sm:px-3 sm:text-sm">
                    <Image src={sk.icon} alt="" width={28} height={28} className="shrink-0 rounded" />
                    <span className="min-w-0 leading-tight">
                      <span className="block truncate">{t(sk.name)}</span>
                      <span className="block text-[10px] font-sans text-white/70">
                        {cd > 0 ? t("Recarga ({n})", { n: cd }) : `${t("Nv.")} ${lv} · ⏳${skillPower(sk, lv).cooldown}`}
                        {" · "}<span className={short ? "text-red-300" : cost.res === "mp" ? "text-sky-300" : "text-lime-300"}>{cost.res === "mp" ? "💧" : "💪"}{cost.amount}</span>
                      </span>
                    </span>
                  </motion.button>
                );
              })}
            </div>
          )}
          <div className="grid grid-cols-4 gap-1.5 sm:gap-2">
            <ActBtn disabled={locked} onClick={() => act("attack")} label={t("⚔️ Atacar")} />
            <ActBtn disabled={locked} onClick={() => act("defend")} label={t("🛡️ Defender")} />
            <ActBtn disabled={locked || !pot} onClick={() => setPotMenu((v) => !v)} label={t("🧪 Poção ({n})", { n: pot })} />
            <ActBtn disabled={locked} onClick={flee} label={t("🏃 Fugir")} muted />
          </div>
          {potMenu && pot > 0 && (
            <div className="grid grid-cols-3 gap-1.5 sm:gap-2" role="group" aria-label={t("Escolha a poção")}>
              {POTION_KINDS.map((k) => (
                <button key={k} disabled={locked || !potQty(k)} onClick={() => { setPotMenu(false); act(POTION_ACT[k]); }}
                  className={`flex min-h-11 items-center justify-center gap-1.5 rounded-lg px-2 py-1.5 text-xs ring-1 ring-white/10 transition hover:brightness-110 disabled:opacity-40 sm:text-sm ${POTION_BG[k]}`}>
                  <Image src={POTION_IMAGE[k]} alt="" width={24} height={24} className="shrink-0" />
                  <span>{t(POTION_LABEL[k])} ({potQty(k)})</span>
                </button>
              ))}
            </div>
          )}
          {fx.pStun ? <p className="text-center text-[11px] text-sky-300">{t("💫 Você está atordoado: a próxima ação será perdida (a poção não é gasta).")}</p> : null}
        </div>
        <Panel className="p-3 text-sm sm:p-4">
          <div className="mb-2 flex items-center justify-between gap-2"><p className="font-display text-gold">{t("Turno {n}", { n: battle.turn })}</p><div className="flex gap-1.5"><Toggle3D on={want3d} failed={want3d && failed3d} onToggle={() => { if (want3d && failed3d) setFailed3d(false); else set3d(!want3d); }} /><FxToggle speed={bfx.speed} /></div></div>
          <ul className="max-h-36 space-y-1 overflow-y-auto pr-1 text-white/70 sm:max-h-none" aria-live="polite">
            {last.map((l, i) => (
              <li key={`${l.turn}-${i}`} className={l.action === "pet" ? "text-orange-200" : undefined}>{describe(t, l, state.character.name, t(battle.enemy.name))}</li>
            ))}
          </ul>
        </Panel>
      </div>
    );
  }

  const huntsOut = state.daily.hunts >= state.daily.huntLimit;
  const refillLeft = state.daily.huntRefills < HUNT_REFILL.perDay;
  // Mesmas travas do servidor (battle/start): sem isso o jogador só descobre pelo erro depois de clicar.
  const lowHp = state.character.hp < Math.ceil(state.character.maxHp * 0.15);
  const noEnergy = state.character.energy < PVE_ENERGY_COST;
  const cantHunt = huntsOut || lowHp || noEnergy || !!state.quest;
  const tabs = (
    <div className="mb-4 flex gap-2">
      {([["hunt", "⚔️ Caçada"], ["dungeon", "🗝️ Masmorras"]] as const).map(([k, l]) => (
        <button key={k} onClick={() => setMode(k)} className={`rounded-lg px-4 py-2 text-sm font-display ${mode === k ? "bg-gold text-ink" : "bg-white/5 text-white/70"}`}>{t(l)}</button>
      ))}
    </div>
  );
  if (mode === "dungeon") {
    return <div>{tabs}<Dungeons ctx={ctx} onEnter={async () => { const r = await fetch("/api/state", { cache: "no-store" }).then((x) => x.json()); setBattle(r.battle?.state ?? null); }} /></div>;
  }

  return (
    <div>
      {tabs}
      <p className="mb-4 text-sm text-white/60">{t("Cada caçada custa ⚡ {e} de energia. Sua vida atual: {hp}/{max}", { e: PVE_ENERGY_COST, hp: state.character.hp, max: state.character.maxHp })}
        {" · "}<span className={huntsOut ? "text-amber-300" : ""}>{t("Caçadas hoje: {a}/{b}", { a: state.daily.hunts, b: state.daily.huntLimit })}</span></p>
      {(lowHp || noEnergy) && !huntsOut && (
        <p className="mb-4 rounded-lg bg-amber-500/10 px-4 py-3 text-sm text-amber-200 ring-1 ring-amber-400/30">
          {lowHp ? t("❤️ Vida baixa demais para caçar. Descanse um pouco (a vida volta sozinha) ou beba uma poção no Inventário.") : t("⚡ Sem energia para caçar. A energia volta com o tempo, ou recarregue na Loja.")}
        </p>
      )}
      {huntsOut && (
        <div className="mb-4 flex flex-wrap items-center gap-3 rounded-lg bg-sky-500/10 px-4 py-3 text-sm ring-1 ring-sky-400/30">
          <span className="flex-1">{refillLeft
            ? t("Acabaram as caçadas de hoje. Renove agora: +{n} caçadas por 💎 {g} (1 vez por dia).", { n: HUNT_REFILL.hunts, g: HUNT_REFILL.gems })
            : t("Você já renovou as caçadas hoje. Volte amanhã!")}</span>
          {refillLeft && (
            <button className="btn-gold min-h-11 px-4" disabled={busy || state.wallet.gems < HUNT_REFILL.gems} onClick={refill}>
              {state.wallet.gems < HUNT_REFILL.gems ? t("Gemas insuficientes") : t("Renovar · 💎 {g}", { g: HUNT_REFILL.gems })}
            </button>
          )}
        </div>
      )}
      <RareBanner ctx={ctx} busy={busy} onFight={() => start(null)} />
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-5">
        {ENEMIES.filter((e) => !e.story).map((e, i) => {
          const region = REGION_OF_ENEMY[e.id];
          const regionLocked = !regionUnlocked(region, state.character.storyChapter);
          const locked = state.character.level < e.minLevel || regionLocked;
          // Como o monstro vai lutar contra você (escala por nível): mesmos números que o servidor usa.
          const lv = locked ? e.minLevel : huntLevel(e, state.character.level);
          const sc = enemyAt(e, lv);
          return (
            <motion.button key={e.id} disabled={busy || locked || cantHunt} onClick={() => start(e.id)}
              initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: i * 0.05 }}
              className={`panel group flex flex-col justify-start overflow-hidden text-left transition hover:-translate-y-1 disabled:cursor-not-allowed ${locked ? "opacity-50 grayscale" : ""} ${e.boss ? "ring-2 ring-ember/70" : ""}`}>
              <div className="relative aspect-[3/4] w-full shrink-0">
                <Image src={e.image} alt="" fill sizes="300px" className="object-cover transition duration-500 group-hover:scale-105" />
                {e.boss && <span className="absolute right-2 top-2 rounded bg-ember px-2 py-0.5 text-xs font-bold">{t("CHEFE")}</span>}
                <ElementBadge enemy={e.element} hero={state.character.element} />
              </div>
              <div className="p-3">
                <p className="font-display text-sm">{t(e.name)}</p>
                <p className="text-xs text-white/50">{regionLocked ? `🔒 ${t(region!.name)} · ${t("Capítulo {n}", { n: region!.unlockChapter })}` : locked ? t("Requer nível {n}", { n: e.minLevel }) : `${t("Nv. {n}", { n: lv })} · ❤️ ${sc.maxHp} · ✨ ${xpRate(sc.xp)} XP · 🪙 ${sc.gold}`}</p>
                {!locked && lv > e.minLevel && <p className="text-[10px] text-sky-300/80" title={t("Monstros abaixo do seu nível ficam mais fortes e dão mais XP e ouro.")}>⤴ {t("acompanha seu nível")}</p>}
                <DropHint enemyId={e.id} level={state.character.level} />
              </div>
            </motion.button>
          );
        })}
      </div>
      {state.quest && <p className="mt-4 text-center text-sm text-amber-300">{t("Você está em uma missão. Termine-a para caçar.")}</p>}
    </div>
  );
}

/** Encontro raro esperando: o Errante (versão de elite) que apareceu depois de uma caçada. */
function RareBanner({ ctx, busy, onFight }: { ctx: GameCtx; busy: boolean; onFight: () => void }) {
  const t = useT();
  const d = ctx.state.daily;
  const e = d.rarePending ? ENEMY_BY_ID[d.rarePending] : null;
  if (!e) return d.rareFights > 0 ? <p className="mb-3 text-xs text-white/50">{t("⭐ Errantes enfrentados hoje: {a}/{b}", { a: d.rareFights, b: d.rareLimit })}</p> : null;
  const left = d.rareFights < d.rareLimit;
  return (
    <motion.div initial={{ opacity: 0, y: -8 }} animate={{ opacity: 1, y: 0 }} className="panel mb-4 flex flex-wrap items-center gap-3 p-3 ring-2 ring-amber-400/70">
      <div className="relative h-16 w-16 shrink-0 overflow-hidden rounded-lg ring-2 ring-amber-300">
        <Image src={e.image} alt="" fill sizes="64px" className="object-cover" />
      </div>
      <div className="min-w-0 flex-1">
        <p className="font-display text-amber-200">⭐ {t("Encontro raro!")} {t(e.name)}</p>
        <p className="text-xs text-white/70">{t("Nv. {n}+ · 3× XP e ouro · equipamento garantido (raro ou melhor) · sem gastar energia", { n: e.minLevel })}{e.element ? ` · ${ELEMENT_INFO[e.element].icon}` : ""}</p>
        <p className="text-[11px] text-white/50">{t("Errantes hoje: {a}/{b} · some na virada do dia (UTC)", { a: d.rareFights, b: d.rareLimit })}</p>
      </div>
      <button className="btn-gold min-h-11 w-full px-5 sm:w-auto" disabled={busy || !left || !!ctx.state.quest} onClick={onFight}>⚔️ {t("Enfrentar")}</button>
    </motion.div>
  );
}

/** Elemento do inimigo e se o seu elemento é forte (+15%) ou fraco (−10%) contra ele. */
function ElementBadge({ enemy, hero }: { enemy?: Element | null; hero: Element | null }) {
  const t = useT();
  if (!enemy) return null;
  const m = matchup(hero, enemy);
  return (
    <span className={`absolute left-2 top-2 rounded bg-black/70 px-1.5 py-0.5 text-[11px] ${m === "forte" ? "ring-1 ring-emerald-400" : m === "fraco" ? "ring-1 ring-red-400" : ""}`}
      title={t(ELEMENT_INFO[enemy].label)}>
      {ELEMENT_INFO[enemy].icon}{m === "forte" ? ` ${t("Vantagem")}` : m === "fraco" ? ` ${t("Desvantagem")}` : ""}
    </span>
  );
}

/** "Pode deixar cair": os 3 itens mais prováveis da tabela de saque (a mesma do servidor). */
function DropHint({ enemyId, level }: { enemyId: string; level: number }) {
  const t = useT();
  const e = ENEMY_BY_ID[enemyId];
  if (!e) return null;
  const noGear = !gearAllowed(e, level);
  const top = topDrops(e).filter((d) => !noGear || d.kind !== "gear");
  return (
    <div className="mt-2 border-t border-white/10 pt-1.5">
      <p className="text-[10px] uppercase tracking-wider text-white/40">{t("Pode deixar cair:")}</p>
      <ul className="mt-1 space-y-0.5">
        {top.map((d) => {
          const it = ITEM_BY_ID[d.item];
          if (!it) return null;
          return (
            <li key={d.item} className="flex items-center gap-1.5 text-[11px] leading-tight">
              <span className={`relative h-6 w-6 shrink-0 rounded bg-black/40 ring-1 ${RARITY_STYLE[it.rarity]}`}>
                <Image src={it.image} alt="" fill sizes="24px" className="object-contain p-0.5" />
              </span>
              <span className="line-clamp-2 min-w-0 flex-1 break-words text-white/75">{t(it.name)}</span>
              <span className="shrink-0 text-white/45">{pctText(d.chance, t.locale)}</span>
            </li>
          );
        })}
      </ul>
      {noGear && <p className="mt-1 text-[10px] text-amber-300/80">{t("Seu nível é alto demais: sem equipamento aqui.")}</p>}
    </div>
  );
}

const GLOW: Record<string, string> = {
  common: "", rare: "from-sky-400/25", epic: "from-fuchsia-400/30", legendary: "from-amber-300/40",
};

function lootToast(t: TFn, l: LootResult) {
  const name = t(ITEM_BY_ID[l.item]?.name ?? l.item);
  return l.gold > 0 ? t("🎒 Bolsa cheia: {x} virou {g} de ouro", { x: name, g: l.gold }) : `🎁 ${name}${l.qty > 1 ? ` ×${l.qty}` : ""}`;
}

/** Itens da vitória: imagem, raridade, brilho por raridade e aviso de bolsa cheia. */
function LootList({ loot, onBag }: { loot: LootResult[]; onBag: () => void }) {
  const t = useT();
  const full = loot.filter((l) => l.gold > 0);
  return (
    <div className="mt-3 rounded-lg bg-black/25 p-3">
      <p className="font-display text-gold">{t("🎁 Itens encontrados")}</p>
      <ul className="mt-2 grid grid-cols-2 gap-2 sm:grid-cols-3">
        {loot.map((l, i) => {
          const it = ITEM_BY_ID[l.item];
          if (!it) return null;
          return (
            <motion.li key={`${l.item}-${i}`} initial={{ opacity: 0, y: 12, scale: 0.85 }} animate={{ opacity: 1, y: 0, scale: 1 }} transition={{ delay: 0.25 + i * 0.18, type: "spring" }}
              className={`relative overflow-hidden rounded-lg bg-black/40 p-2 ring-1 ${RARITY_STYLE[it.rarity]} ${l.gold > 0 ? "opacity-70" : ""}`}>
              {GLOW[it.rarity] && <span aria-hidden className={`pointer-events-none absolute inset-0 bg-gradient-to-t ${GLOW[it.rarity]} to-transparent ${it.rarity === "legendary" ? "animate-pulse" : ""}`} />}
              <div className="relative mx-auto h-14 w-14">
                <Image src={it.image} alt="" fill sizes="56px" className="object-contain" />
                {l.qty > 1 && <span className="absolute -right-1 -top-1 rounded-full bg-gold px-1.5 text-xs font-bold text-ink">x{l.qty}</span>}
              </div>
              <p className="relative mt-1 line-clamp-2 text-xs leading-tight">{t(it.name)}</p>
              <p className="relative text-[10px] text-white/50">{t(RARITY_LABEL[it.rarity])}</p>
              {l.gold > 0 && <p className="relative text-[10px] text-amber-300">→ 🪙 {l.gold}</p>}
            </motion.li>
          );
        })}
      </ul>
      {full.length > 0 && (
        <p className="mt-2 text-xs text-amber-300">{t("🎒 Sua bolsa está cheia: {n} item(ns) viraram ouro (preço de venda). Venda ou use itens para abrir espaço.", { n: full.length })}</p>
      )}
      {full.length < loot.length && (
        <button onClick={onBag} className="mt-3 min-h-11 w-full rounded-lg bg-white/10 px-3 text-sm hover:bg-white/15">{t("🎒 Ver no inventário")}</button>
      )}
    </div>
  );
}

type FighterFxProps = {
  floats: FxFloat[]; sprites?: FxSpriteOn[]; badges?: string[];
  pet?: { name: string; image: string; level: number; ability?: string; acted: boolean; turn: number };
};

/** Camadas sobre o lutador (estados, pet, efeitos e números), iguais na imagem 2D e no palco 3D. */
function FighterFx({ floats, sprites, badges, pet, stage }: FighterFxProps & { stage?: "left" | "right" }) {
  const t = useT();
  const fx = sprites?.map((s) => <FxSprite key={s.key} id={s.id} scale={s.scale} />);
  const numbers = (
    <AnimatePresence>
      {floats.map((f) => (
        <motion.span key={f.id} initial={{ y: 0, opacity: 1, scale: 0.6 }} animate={{ y: -60, opacity: 0, scale: 1.2 }} exit={{ opacity: 0 }} transition={{ duration: 1.1 }}
          className={`pointer-events-none absolute inset-x-0 z-20 text-center font-display text-2xl font-black drop-shadow-[0_2px_4px_#000] ${stage ? "top-[35%]" : "top-1/2"} ${f.color}`}>
          {f.text}
        </motion.span>
      ))}
    </AnimatePresence>
  );
  return (
    <>
      <div className="absolute left-1 top-1 flex flex-col gap-1 sm:left-2 sm:top-2">
        {badges?.filter(Boolean).map((b) => <span key={b} className="rounded bg-black/70 px-1.5 py-0.5 text-[10px] sm:px-2 sm:text-[11px]">{b}</span>)}
      </div>
      {pet && (
        <motion.div key={pet.acted ? `act-${pet.turn}` : "idle"} title={`${t(pet.name)} · ${t("Nv.")} ${pet.level}`}
          initial={pet.acted ? { y: 0, scale: 1 } : false} animate={pet.acted ? { y: [0, -14, 0], scale: [1, 1.18, 1] } : {}} transition={{ duration: 0.5 }}
          className={`absolute bottom-1 h-12 w-12 overflow-hidden rounded-full bg-black/60 ring-2 sm:bottom-2 ${stage ? "left-1 sm:left-2 sm:h-16 sm:w-16" : "right-1 sm:right-2 sm:h-20 sm:w-20"} ${pet.acted ? "ring-orange-300 shadow-[0_0_16px_#fdba74]" : "ring-gold/60"}`}>
          <Image src={pet.image} alt={t(pet.name)} fill sizes="80px" className="object-cover" />
        </motion.div>
      )}
      {/* No palco o efeito segue a posição do personagem (--fighter-shift) num quadrado central, para não invadir o outro lado. */}
      {stage
        ? <div className="absolute inset-0" style={{ transform: `translateX(calc(var(--fighter-shift, 0px) * ${stage === "left" ? 1 : -1}))` }}>
            <div className="absolute inset-x-0 top-[55%] mx-auto aspect-square max-w-72 -translate-y-1/2">{fx}</div>{numbers}
          </div>
        : <>{fx}{numbers}</>}
    </>
  );
}

function Fighter(props: FighterFxProps & { refEl: React.Ref<HTMLDivElement>; name: string; image: string; hp: number; max: number; boss?: boolean;
  mp?: number; maxMp?: number; sp?: number; maxSp?: number;
  /** Com o palco 3D aberto, o cartão mostra só nome e barras. */
  hideImage?: boolean }) {
  const t = useT();
  const pet = props.pet;
  return (
    <div ref={props.refEl} className={`panel relative overflow-hidden p-2 sm:p-3 ${props.boss ? "ring-2 ring-ember/70" : ""}`}>
      {!props.hideImage && (
        <div className="relative aspect-[4/3] overflow-hidden rounded-lg sm:aspect-square">
          <Image src={props.image} alt="" fill sizes="(max-width: 640px) 50vw, 400px" className={`object-cover ${props.hp <= 0 ? "grayscale" : ""}`} />
          <FighterFx floats={props.floats} sprites={props.sprites} badges={props.badges} pet={pet} />
        </div>
      )}
      <p className="mt-1.5 truncate font-display text-xs sm:mt-2 sm:text-sm">{props.name}</p>
      {pet && <p className="truncate text-[10px] text-orange-200/90 sm:text-[11px]">🐾 {t(pet.name)} · {t("Nv.")} {pet.level}{pet.ability ? <span className="hidden text-white/50 sm:inline"> · {t(pet.ability)}</span> : null}</p>}
      <Bar value={props.hp} max={props.max} color="bg-life" label={t("Vida")} />
      {/* Herói: mana (habilidades mágicas/suporte) e stamina (ataque, esquiva, defesa, habilidades físicas). */}
      {!!props.maxMp && <div className="mt-1"><Bar value={props.mp ?? props.maxMp} max={props.maxMp} color="bg-mana" label={t("Mana")} /></div>}
      {!!props.maxSp && <div className="mt-1"><Bar value={props.sp ?? props.maxSp} max={props.maxSp} color="bg-stamina" label={t("Stamina")} /></div>}
    </div>
  );
}

function ActBtn({ label, onClick, disabled, accent, muted }: { label: string; onClick: () => void; disabled?: boolean; accent?: boolean; muted?: boolean }) {
  return (
    <motion.button whileTap={{ scale: 0.94 }} onClick={onClick} disabled={disabled}
      className={`min-h-11 rounded-lg px-1 py-2 font-display text-[11px] leading-tight transition disabled:opacity-40 sm:px-3 sm:py-3 sm:text-sm ${accent ? "bg-arcane/70 hover:bg-arcane" : muted ? "bg-white/5 hover:bg-white/10" : "bg-gold/90 text-ink hover:bg-gold"}`}>
      {label}
    </motion.button>
  );
}

function describe(t: TFn, l: LogEntry, me: string, foe: string) {
  const who = l.actor === "player" ? me : foe;
  const other = l.actor === "player" ? foe : me;
  const target = l.target === "player" ? me : foe;
  if (l.action === "pet") {
    const pet = t(PET_BY_ID[l.petId ?? ""]?.name ?? "Pet");
    const ab = t(PET_ABILITY[l.petId ?? ""]?.name ?? "");
    const parts = [
      l.dmg ? t("causa {d} de dano em {b}", { d: l.dmg, b: other }) : "",
      l.effect === "weak" ? t("enfraquece o próximo ataque de {b}", { b: other }) : "",
      l.heal ? t("cura {h} de vida de {a}", { h: l.heal, a: who }) : "",
    ].filter(Boolean).join(` ${t("e")} `);
    return `🐾 ${t("{p} de {a}", { p: pet, a: who })}${ab ? ` [${ab}]` : ""}: ${parts || t("protege {a}", { a: who })}.`;
  }
  if (l.action === "stunned") return t("💫 {a} está atordoado e perde o turno.", { a: target });
  if (l.action === "poison") return t("☠️ O veneno causa {d} de dano em {a}.", { d: l.dmg ?? 0, a: target });
  const sk = l.skillId ? SKILL_BY_ID[l.skillId] : undefined;
  if (sk && !l.dmg && !l.miss) {
    const parts = [l.heal ? t("recupera {h} de vida", { h: l.heal }) : "", l.effect === "stun" ? t("atordoa {b}", { b: other }) : "", l.effect === "stone" ? t("reduz o dano recebido") : ""].filter(Boolean).join(" · ");
    return `✨ ${who}: ${t(sk.name)}${parts ? ` — ${parts}` : ""}.`;
  }
  if (l.action === "racial" && l.effect === "stone") return t("🪨 {a} ativa Pele de Pedra e recupera {h} de vida.", { a: who, h: l.heal ?? 0 });
  if (l.action === "defend") return t("🛡️ {a} se defende e recupera {h} de vida.", { a: who, h: l.heal ?? 0 });
  if (l.action === "potion" && l.potion === "mp") return t("🧪 {a} bebe uma Poção de Mana (+{h} 💧).", { a: who, h: l.mp ?? 0 });
  if (l.action === "potion" && l.potion === "sp") return t("🧪 {a} bebe uma Poção de Stamina (+{h} 💪).", { a: who, h: l.sp ?? 0 });
  if (l.action === "potion") return t("🧪 {a} bebe uma poção (+{h}).", { a: who, h: l.heal ?? 0 });
  if (l.miss) return t("💨 {b} esquiva do ataque de {a}.", { a: who, b: other });
  const icon = l.action === "racial" ? "🔥" : l.action === "skill" ? "✨" : "⚔️";
  const base = l.crit ? t("{a} causa {d} de dano CRÍTICO em {b}", { a: who, d: l.dmg ?? 0, b: other }) : t("{a} causa {d} de dano em {b}", { a: who, d: l.dmg ?? 0, b: other });
  const extra = l.effect === "poison" ? t(" e o envenena") : l.effect === "stun" ? t(" e o atordoa") : l.effect === "rage" ? t(" em fúria") : "";
  const name = sk ? ` [${t(sk.name)}]` : "";
  const heal = sk && l.heal ? ` (+${l.heal} ❤️)` : "";
  return `${icon}${name} ${base}${extra}${heal}.`;
}
