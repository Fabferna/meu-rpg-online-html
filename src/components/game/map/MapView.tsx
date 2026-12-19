"use client";
// Aba 🧭 Mapa: quadro atual em imagem (sem canvas), avatares e criaturas por cima, minimapa,
// lista "Jogadores neste quadro", missões do mapa e o duelo ao vivo.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import type { GameCtx } from "../GameApp";
import { post, fmtTime } from "../api";
import { Panel } from "../ui";
import { play } from "../sfx";
import {
  FRAG_SHOP, MAP_REGION_BY_ID, MAP_RULES, SPOTS, STATUS_LABEL, ZONE_ICON, ZONE_LABEL, neighbor, regionTopic, spotOf,
  tileAt, tileImage, tileTopic, type Dir, type MapStatus, type Zone,
} from "@/lib/game/map";
import { REGION_BY_ID } from "@/lib/game/regions";
import { ITEM_BY_ID } from "@/lib/game/items";
import { useMapRealtime } from "./useMapRealtime";
import LiveDuel from "./LiveDuel";

type Card = {
  userId: string; name: string; level: number; raceName: string; portrait: string; title: string | null; guild: string | null;
  pet: { id: string; name: string; image: string | null; level: number } | null; status: MapStatus; online: boolean; hpPct: number;
  attackable: boolean; reason?: string;
};
type MapState = {
  me: {
    userId: string; name: string; level: number; hp: number; maxHp: number; energy: number; status: MapStatus; recoverInSec: number;
    carried: number; banked: number; shieldUntil: string | null; recoveringUntil: string | null; recallAt: string | null;
    recallReadyAt: string | null; duelId: string | null; huntsToday: number; huntLimit?: number;
  };
  pos: { region: string; x: number; y: number };
  tile: { name: string; zone: Zone; gateway: { to: string; x: number; y: number } | null; dungeon: string | null; boss: boolean };
  players: Card[];
  spawns: { slot: number; spot: number; enemyId: string; name: string; image: string; level: number }[];
  boss: { id: string; name: string; image: string; minLevel: number; maxHp: number; hp: number; open: boolean; here: boolean; tile: { x: number; y: number }; endsAt: string; nextAt: string } | null;
  counts: Record<string, number>;
  missions: { id: string; title: string; icon: string; target: number; progress: number; claimed: boolean; fragments: number; gold: number; gems: number }[];
  unlocked: string[];
  serverNow: string;
};

const EASE = [0.23, 1, 0.32, 1] as const;
const STATUS_STYLE: Record<MapStatus, string> = {
  free: "bg-emerald-400", combat: "bg-red-500 animate-pulse", recovering: "bg-amber-400", shielded: "bg-sky-400",
};
const ZONE_STYLE: Record<Zone, string> = {
  safe: "bg-emerald-500/20 text-emerald-200 ring-emerald-400/40", pve: "bg-lime-500/15 text-lime-200 ring-lime-400/30",
  pvp: "bg-red-500/20 text-red-200 ring-red-400/40", hardcore: "bg-fuchsia-600/25 text-fuchsia-200 ring-fuchsia-400/50",
};
const DIR_LABEL: Record<Dir, string> = { n: "Norte", s: "Sul", e: "Leste", w: "Oeste" };
const KEYS: Record<string, Dir> = { ArrowUp: "n", ArrowDown: "s", ArrowLeft: "w", ArrowRight: "e", w: "n", s: "s", a: "w", d: "e" };

export default function MapView({ ctx }: { ctx: GameCtx }) {
  const [m, setM] = useState<MapState | null>(null);
  const [skew, setSkew] = useState(0);
  const [now, setNow] = useState(() => Date.now());
  const [busy, setBusy] = useState(false);
  const [lastDir, setLastDir] = useState<Dir | null>(null);
  const [viaKeyboard, setViaKeyboard] = useState(false);
  const [sel, setSel] = useState<Card | null>(null);
  const [duelId, setDuelId] = useState<string | null>(null);
  const [nextStepAt, setNextStepAt] = useState(0);
  const reduce = useReducedMotion();

  const load = useCallback(async () => {
    try {
      const res = await fetch("/api/map/state", { cache: "no-store" });
      if (!res.ok) return;
      const s = (await res.json()) as MapState;
      setSkew(new Date(s.serverNow).getTime() - Date.now());
      setM(s);
      if (s.me.duelId) setDuelId(s.me.duelId);
    } catch { /* a próxima volta tenta de novo */ }
  }, []);

  useEffect(() => {
    void load();
    const iv = setInterval(() => void load(), 15_000);
    const clock = setInterval(() => setNow(Date.now()), 500);
    return () => { clearInterval(iv); clearInterval(clock); };
  }, [load]);

  useMapRealtime(
    m?.me.userId ?? null,
    m ? tileTopic(m.pos.region, m.pos.x, m.pos.y) : null,
    m ? regionTopic(m.pos.region) : null,
    { onChange: () => void load(), onDuel: (id) => { play("skill"); setDuelId(id); } },
  );

  const srvNow = now + skew;
  const until = (iso: string | null | undefined) => (iso ? Math.max(0, Math.ceil((new Date(iso).getTime() - srvNow) / 1000)) : 0);

  async function run<T>(fn: () => Promise<T>, okText?: string) {
    setBusy(true);
    try {
      const r = await fn();
      if (okText) ctx.toast(okText, "ok");
      await load();
      return r;
    } catch (e) {
      ctx.toast((e as Error).message, "error");
      void load();
      return null;
    } finally {
      setBusy(false);
    }
  }

  const move = useCallback(async (dir: Dir, keyboard = false) => {
    if (!m || busy || Date.now() < nextStepAt) return;
    if (!neighbor(m.pos.region, m.pos.x, m.pos.y, dir)) return;
    setLastDir(dir); setViaKeyboard(keyboard); setSel(null);
    setNextStepAt(Date.now() + MAP_RULES.moveCooldownMs);
    play("click");
    await run(() => post("/api/map/move", { dir }));
  }, [m, busy, nextStepAt]); // eslint-disable-line react-hooks/exhaustive-deps

  // Teclado: setas ou WASD (sem animação de deslize: troca rápida por opacidade).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const el = e.target as HTMLElement | null;
      if (el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.isContentEditable)) return;
      const d = KEYS[e.key];
      if (d && !duelId) { e.preventDefault(); void move(d, true); }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [move, duelId]);

  // Retorno à base: depois de canalizar, completa sozinho.
  const recallLeft = until(m?.me.recallAt);
  const recallFired = useRef<string | null>(null);
  useEffect(() => {
    if (m?.me.recallAt && recallLeft === 0 && recallFired.current !== m.me.recallAt) {
      recallFired.current = m.me.recallAt;
      void run(() => post("/api/map/recall"), "Você voltou para a base.");
    }
  }, [recallLeft, m?.me.recallAt]); // eslint-disable-line react-hooks/exhaustive-deps

  const pins = useMemo(() => {
    // Eu fico sempre no ponto central; os outros, num ponto fixo pelo nome (sem repetir).
    const taken = new Set<number>([0]);
    const me = m?.players.find((p) => p.userId === m.me.userId);
    const rest = (m?.players ?? []).filter((p) => p !== me).slice(0, MAP_RULES.maxPins - 1);
    return [...(me ? [{ p: me, spot: SPOTS[0] }] : []), ...rest.map((p) => ({ p, spot: SPOTS[spotOf(p.name, taken)] }))];
  }, [m]);

  if (!m) return <Panel className="p-6 text-center"><p className="text-sm text-white/60">Abrindo o mapa…</p></Panel>;

  const region = MAP_REGION_BY_ID[m.pos.region];
  const tileKeyStr = `${m.pos.region}:${m.pos.x}:${m.pos.y}`;
  const others = m.players.filter((p) => p.userId !== m.me.userId);
  const shieldLeft = until(m.me.shieldUntil);
  const recoverLeft = until(m.me.recoveringUntil);
  const offset = reduce || viaKeyboard || !lastDir ? 0 : 12;
  const enterFrom = lastDir ? { n: { y: `-${offset}%` }, s: { y: `${offset}%` }, e: { x: `${offset}%` }, w: { x: `-${offset}%` } }[lastDir] : {};

  return (
    <div className="space-y-3">
      {/* Cabeçalho do quadro */}
      <Panel className="flex flex-wrap items-center justify-between gap-2 p-3 sm:p-4">
        <div>
          <p className="text-xs text-white/50">{REGION_BY_ID[m.pos.region]?.name ?? region?.name} · quadro {m.pos.x + 1},{m.pos.y + 1}</p>
          <h2 className="font-display text-xl text-gold">{m.tile.name}</h2>
        </div>
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className={`rounded-full px-2.5 py-1 ring-1 ${ZONE_STYLE[m.tile.zone]}`}>{ZONE_ICON[m.tile.zone]} {ZONE_LABEL[m.tile.zone]}</span>
          <span className="rounded-full bg-white/5 px-2.5 py-1 ring-1 ring-white/10" title="Fragmentos carregados (podem ser perdidos em PvP) / guardados">
            💠 {m.me.carried} <span className="text-white/40">·</span> 🏦 {m.me.banked}
          </span>
          <span className="rounded-full bg-white/5 px-2.5 py-1 ring-1 ring-white/10">
            <span className={`mr-1 inline-block h-2 w-2 rounded-full ${STATUS_STYLE[m.me.status]}`} />{STATUS_LABEL[m.me.status]}
            {shieldLeft > 0 && ` · 🛡️ ${shieldLeft}s`}{recoverLeft > 0 && ` · ${fmtTime(recoverLeft)}`}
          </span>
        </div>
      </Panel>

      <div className="grid gap-3 lg:grid-cols-[1fr_300px]">
        {/* Quadro atual */}
        <div className="space-y-3">
          <div className="relative aspect-video w-full overflow-hidden rounded-2xl bg-black ring-1 ring-white/10">
            <AnimatePresence initial={false} mode="popLayout">
              <motion.div
                key={tileKeyStr}
                className="absolute inset-0"
                initial={{ opacity: 0, ...enterFrom }}
                animate={{ opacity: 1, x: 0, y: 0 }}
                exit={{ opacity: 0 }}
                transition={{ duration: viaKeyboard ? 0.08 : 0.2, ease: EASE }}
              >
                <TileImage region={m.pos.region} x={m.pos.x} y={m.pos.y} />
              </motion.div>
            </AnimatePresence>

            {/* Chefe de Região */}
            {m.boss?.here && m.boss.open && (
              <button
                className="group absolute left-1/2 top-[38%] z-10 -translate-x-1/2 -translate-y-1/2 text-center"
                onClick={() => run(async () => {
                  const r = await post<{ damage: number; killed: boolean; frags: number }>("/api/map/boss");
                  play(r.killed ? "victory" : "crit");
                  ctx.toast(r.killed ? `Você derrubou o ${m.boss!.name}! +${r.frags} 💠` : `Investida: ${r.damage} de dano. +${r.frags} 💠`, "reward");
                })}
                disabled={busy}
                aria-label={`Atacar ${m.boss.name}`}
              >
                <img src={m.boss.image} alt="" className="mx-auto h-24 w-20 rounded-xl object-cover ring-2 ring-amber-300/80 shadow-[0_0_24px_-2px_#fcd34d] transition-transform duration-150 ease-out group-active:scale-[0.97] sm:h-32 sm:w-28" />
                <span className="mt-1 block rounded bg-black/70 px-2 py-0.5 text-[11px] text-amber-200">👑 {m.boss.name}</span>
                <span className="mx-auto mt-0.5 block h-1.5 w-24 overflow-hidden rounded bg-white/15">
                  <span className="block h-full bg-red-500" style={{ width: `${(m.boss.hp / m.boss.maxHp) * 100}%` }} />
                </span>
              </button>
            )}

            {/* Criaturas */}
            {m.spawns.map((s) => {
              const [x, y] = SPOTS[s.spot];
              return (
                <button
                  key={s.slot}
                  className="group absolute z-10 -translate-x-1/2 -translate-y-1/2"
                  style={{ left: `${x}%`, top: `${y}%` }}
                  onClick={() => run(async () => {
                    // Some já da tela; o servidor confirma (e avisa os outros heróis do quadro).
                    setM((cur) => cur && { ...cur, spawns: cur.spawns.filter((x) => x.slot !== s.slot) });
                    await post("/api/map/hunt", { slot: s.slot });
                    play("skill");
                    await ctx.refresh();
                    ctx.go?.("battle");
                  })}
                  disabled={busy}
                  aria-label={`Caçar ${s.name} (Nv. ${s.level})`}
                >
                  <span className="relative block">
                    <img src={s.image} alt="" className="h-10 w-10 rounded-full object-cover ring-2 ring-red-400/70 transition-transform duration-150 ease-out group-active:scale-[0.97] sm:h-12 sm:w-12" />
                    <span className="absolute -bottom-1 left-1/2 -translate-x-1/2 rounded bg-black/75 px-1 text-[9px] text-red-200">Nv{s.level}</span>
                  </span>
                </button>
              );
            })}

            {/* Heróis */}
            {pins.map(({ p, spot: [x, y] }) => {
              const mine = p.userId === m.me.userId;
              return (
                <button
                  key={p.userId}
                  className="group absolute z-20 -translate-x-1/2 -translate-y-1/2"
                  style={{ left: `${x}%`, top: `${y}%` }}
                  onClick={() => !mine && setSel(p)}
                  aria-label={`${p.name}, Nv. ${p.level}, ${STATUS_LABEL[p.status]}`}
                >
                  <span className="relative block">
                    {mine && !reduce && <span className="absolute inset-0 animate-ping rounded-full bg-gold/40" aria-hidden />}
                    <img
                      src={p.portrait} alt=""
                      className={`relative h-9 w-9 rounded-full object-cover ring-2 transition-transform duration-150 ease-out group-active:scale-[0.97] sm:h-11 sm:w-11 ${mine ? "ring-gold" : p.attackable ? "ring-red-400" : "ring-white/60"} ${p.online ? "" : "opacity-60 grayscale"}`}
                    />
                    <span className={`absolute -right-0.5 -top-0.5 h-2.5 w-2.5 rounded-full ring-2 ring-black ${STATUS_STYLE[p.status]}`} />
                    <span className="pointer-events-none absolute left-1/2 top-full mt-0.5 -translate-x-1/2 whitespace-nowrap rounded bg-black/70 px-1 text-[9px]">
                      {mine ? "Você" : p.name} · {p.level}
                    </span>
                  </span>
                </button>
              );
            })}

            {/* Setas nas bordas */}
            {(["n", "s", "w", "e"] as Dir[]).map((d) => {
              const to = neighbor(m.pos.region, m.pos.x, m.pos.y, d);
              if (!to) return null;
              const pos = { n: "left-1/2 top-1 -translate-x-1/2", s: "left-1/2 bottom-1 -translate-x-1/2", w: "left-1 top-1/2 -translate-y-1/2", e: "right-1 top-1/2 -translate-y-1/2" }[d];
              const arrow = { n: "▲", s: "▼", w: "◀", e: "▶" }[d];
              return (
                <button
                  key={d}
                  onClick={() => move(d)}
                  disabled={busy || !!duelId || recoverLeft > 0}
                  className={`absolute z-30 flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-full bg-black/60 px-2 text-xs text-white/90 ring-1 ring-white/20 backdrop-blur transition-transform duration-100 ease-out active:scale-[0.97] disabled:opacity-40 [@media(hover:hover)_and_(pointer:fine)]:hover:bg-black/80 ${pos}`}
                  aria-label={`Ir para ${DIR_LABEL[d]}: ${to.name}`}
                  title={`${DIR_LABEL[d]}: ${to.name}`}
                >
                  <span aria-hidden>{arrow}</span>
                  <span className="hidden sm:inline">{to.name}</span>
                </button>
              );
            })}
          </div>

          {/* Ações do quadro */}
          <div className="flex flex-wrap gap-2">
            {m.tile.gateway && (
              <button className="btn-gold min-h-11 px-4 text-sm" disabled={busy || !m.unlocked.includes(m.tile.gateway.to)}
                onClick={() => { setLastDir(null); void run(() => post("/api/map/travel"), `Você chegou em ${REGION_BY_ID[m.tile.gateway!.to]?.name}.`); }}>
                🌀 Portal para {REGION_BY_ID[m.tile.gateway.to]?.name}
                {!m.unlocked.includes(m.tile.gateway.to) ? " (bloqueado)" : ` · ${MAP_RULES.travelEnergy} ⚡`}
              </button>
            )}
            {m.tile.zone === "safe" ? (
              <button className="rounded-lg bg-white/10 px-4 text-sm min-h-11 ring-1 ring-white/15 disabled:opacity-40" disabled={busy || m.me.carried === 0}
                onClick={() => run(async () => { const r = await post<{ banked: number }>("/api/map/bank"); play("coin"); ctx.toast(`Guardou ${r.banked} 💠`, "reward"); })}>
                🏦 Guardar {m.me.carried} fragmentos
              </button>
            ) : (
              <button className="rounded-lg bg-white/10 px-4 text-sm min-h-11 ring-1 ring-white/15 disabled:opacity-40"
                disabled={busy || !!m.me.recallAt || until(m.me.recallReadyAt) > 0}
                onClick={() => run(() => post("/api/map/recall"), `Canalizando o retorno (${MAP_RULES.recallChannelSec} s). Não ande!`)}>
                🏠 {m.me.recallAt ? `Retornando… ${recallLeft}s` : until(m.me.recallReadyAt) > 0 ? `Retorno em ${fmtTime(until(m.me.recallReadyAt))}` : "Retornar à base"}
              </button>
            )}
            {m.tile.dungeon && <button className="rounded-lg bg-white/10 px-4 text-sm min-h-11 ring-1 ring-white/15" onClick={() => ctx.go?.("world")}>🕳️ Masmorra (Mundo)</button>}
          </div>

          {m.tile.zone === "safe" && (
            <Panel className="p-3 sm:p-4">
              <h3 className="font-display text-gold">🏪 Loja do Bastião</h3>
              <p className="text-xs text-white/55">Troque fragmentos guardados por suprimentos.</p>
              <div className="mt-2 grid gap-2 sm:grid-cols-3">
                {FRAG_SHOP.map((o) => (
                  <button key={o.id} disabled={busy || m.me.banked < o.price}
                    className="min-h-11 rounded-lg bg-white/5 p-2 text-left text-xs ring-1 ring-white/10 transition-transform duration-100 ease-out active:scale-[0.97] disabled:opacity-40"
                    onClick={() => run(async () => { await post("/api/map/shop", { offer: o.id }); play("coin"); }, `Comprou ${o.qty}× ${ITEM_BY_ID[o.item]?.name ?? o.item}`)}>
                    {o.qty}× {ITEM_BY_ID[o.item]?.name ?? o.item} <span className="block text-gold">💠 {o.price}</span>
                  </button>
                ))}
              </div>
            </Panel>
          )}
        </div>

        {/* Lateral: minimapa, jogadores, missões */}
        <div className="space-y-3">
          <MiniMap m={m} onMove={(d) => move(d)} />

          <Panel className="p-3 sm:p-4">
            <h3 className="font-display text-gold">Jogadores neste quadro <span className="text-white/40 text-sm">({others.length})</span></h3>
            {others.length === 0 ? (
              <p className="mt-1 text-xs text-white/50">Ninguém por aqui agora.</p>
            ) : (
              <ul className="mt-2 max-h-72 space-y-1.5 overflow-y-auto">
                {others.map((p) => (
                  <li key={p.userId}>
                    <button className="flex w-full min-h-11 items-center gap-2 rounded-lg bg-white/5 p-1.5 text-left ring-1 ring-white/10 transition-transform duration-100 ease-out active:scale-[0.97] [@media(hover:hover)_and_(pointer:fine)]:hover:bg-white/10" onClick={() => setSel(p)}>
                      <img src={p.portrait} alt="" className={`h-9 w-9 rounded-full object-cover ${p.online ? "" : "grayscale opacity-60"}`} />
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-sm">{p.name} <span className="text-white/50">Nv. {p.level}</span></span>
                        <span className="block truncate text-[11px] text-white/50">{[p.title, p.guild, p.pet ? `🐾 ${p.pet.name}` : null].filter(Boolean).join(" · ") || p.raceName}</span>
                      </span>
                      <span className="flex items-center gap-1 text-[10px] text-white/70"><span className={`h-2 w-2 rounded-full ${STATUS_STYLE[p.status]}`} />{STATUS_LABEL[p.status]}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </Panel>

          <Panel className="p-3 sm:p-4">
            <h3 className="font-display text-gold">Missões do mapa</h3>
            <ul className="mt-2 space-y-1.5">
              {m.missions.map((q) => (
                <li key={q.id} className="flex items-center gap-2 text-xs">
                  <span aria-hidden>{q.icon}</span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate">{q.title}</span>
                    <span className="mt-0.5 block h-1 overflow-hidden rounded bg-white/10"><span className="block h-full bg-gold" style={{ width: `${(q.progress / q.target) * 100}%` }} /></span>
                  </span>
                  {q.claimed ? <span className="text-emerald-300">✔</span> : q.progress >= q.target ? (
                    <button className="btn-gold min-h-9 px-2 text-[11px]" disabled={busy}
                      onClick={() => run(async () => { await post("/api/map/claim", { mission: q.id }); play("coin"); await ctx.refresh(); }, "Recompensa resgatada!")}>Resgatar</button>
                  ) : <span className="tabular-nums text-white/50">{q.progress}/{q.target}</span>}
                </li>
              ))}
            </ul>
            <p className="mt-2 text-[11px] text-white/40">Caçadas no mapa hoje: {m.me.huntsToday}/{m.me.huntLimit ?? MAP_RULES.dailyMapHunts}</p>
          </Panel>

          {m.boss && !m.boss.here && (
            <Panel className="p-3 text-xs">
              <p>👑 <b>{m.boss.name}</b> {m.boss.open ? <>está acordado no quadro {m.boss.tile.x + 1},{m.boss.tile.y + 1} até {new Date(m.boss.endsAt).toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" })}.</> : <>acorda às {new Date(m.boss.nextAt).toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" })}.</>}</p>
            </Panel>
          )}
        </div>
      </div>

      {/* Ficha do herói clicado */}
      <AnimatePresence>
        {sel && (
          <motion.div className="fixed inset-0 z-40 grid items-end bg-black/50 sm:place-items-center" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }} onClick={() => setSel(null)}>
            <motion.div
              role="dialog" aria-modal="true" aria-label={`Ficha de ${sel.name}`}
              className="panel w-full p-4 sm:max-w-sm"
              initial={{ opacity: 0, y: 24 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: 24 }} transition={{ duration: 0.2, ease: EASE }}
              onClick={(e) => e.stopPropagation()}
            >
              <div className="flex items-center gap-3">
                <img src={sel.portrait} alt="" className="h-14 w-14 rounded-xl object-cover" />
                <div className="min-w-0">
                  <p className="font-display text-lg">{sel.name}</p>
                  <p className="text-xs text-white/60">Nv. {sel.level} · {sel.raceName}{sel.title ? ` · ${sel.title}` : ""}</p>
                  {sel.guild && <p className="text-xs text-white/60">🏰 {sel.guild}</p>}
                  {sel.pet && <p className="text-xs text-white/60">🐾 {sel.pet.name} (Nv. {sel.pet.level})</p>}
                </div>
              </div>
              <p className="mt-3 flex items-center gap-1.5 text-sm"><span className={`h-2.5 w-2.5 rounded-full ${STATUS_STYLE[sel.status]}`} />{STATUS_LABEL[sel.status]}{!sel.online && " · offline (vulnerável)"}</p>
              {sel.attackable ? (
                <button className="btn-gold mt-4 min-h-11 w-full" disabled={busy}
                  onClick={async () => {
                    const r = await run(() => post<{ duelId: string }>("/api/map/challenge", { target: sel.userId }));
                    if (r) { play("skill"); setDuelId(r.duelId); setSel(null); }
                  }}>
                  ⚔️ Desafiar para duelo ao vivo · {MAP_RULES.pvpEnergy} ⚡
                </button>
              ) : (
                <p className="mt-4 rounded-lg bg-white/5 p-2 text-xs text-white/60">{blockText(sel.reason)}</p>
              )}
              <button className="mt-2 min-h-11 w-full rounded-lg text-sm text-white/60" onClick={() => setSel(null)}>Fechar</button>
            </motion.div>
          </motion.div>
        )}
      </AnimatePresence>

      <AnimatePresence>
        {duelId && <LiveDuel key={duelId} ctx={ctx} duelId={duelId} onClose={() => { setDuelId(null); void load(); }} />}
      </AnimatePresence>
    </div>
  );
}

/** Imagem do quadro; enquanto a arte do quadro não existe, usa a arte da região. */
function TileImage({ region, x, y }: { region: string; x: number; y: number }) {
  const [fallback, setFallback] = useState(false);
  const src = fallback ? REGION_BY_ID[region]?.image ?? "" : tileImage(region, x, y);
  return (
    <img
      src={src} alt={tileAt(region, x, y)?.name ?? ""} draggable={false}
      onError={() => setFallback(true)}
      className="h-full w-full select-none object-cover"
      style={fallback ? { objectPosition: `${x * 50}% ${y * 50}%`, transform: "scale(1.6)" } : undefined}
    />
  );
}

function MiniMap({ m, onMove }: { m: MapState; onMove: (d: Dir) => void }) {
  const r = MAP_REGION_BY_ID[m.pos.region];
  if (!r) return null;
  const dirTo = (x: number, y: number): Dir | null => {
    const dx = x - m.pos.x, dy = y - m.pos.y;
    if (Math.abs(dx) + Math.abs(dy) !== 1) return null;
    return dx === 1 ? "e" : dx === -1 ? "w" : dy === 1 ? "s" : "n";
  };
  return (
    <Panel className="p-3 sm:p-4">
      <h3 className="font-display text-gold">{REGION_BY_ID[r.id]?.name ?? r.name}</h3>
      <div className="mt-2 grid gap-1" style={{ gridTemplateColumns: `repeat(${r.w}, minmax(0, 1fr))` }} role="grid" aria-label="Minimapa da região">
        {Array.from({ length: r.h }, (_, y) => Array.from({ length: r.w }, (_, x) => {
          const t = tileAt(r.id, x, y);
          if (!t) return <div key={`${x}${y}`} />;
          const here = x === m.pos.x && y === m.pos.y;
          const d = dirTo(x, y);
          const n = m.counts[`${x}:${y}`] ?? 0;
          return (
            <button
              key={`${x}${y}`} role="gridcell"
              onClick={() => d && onMove(d)}
              disabled={!d}
              title={`${t.name} · ${ZONE_LABEL[t.zone]}${n ? ` · ${n} herói(s)` : ""}`}
              className={`relative aspect-video overflow-hidden rounded-md ring-1 transition-transform duration-100 ease-out active:scale-[0.97] ${here ? "ring-2 ring-gold" : d ? "ring-white/30" : "ring-white/10 opacity-80"}`}
            >
              <img src={tileImage(r.id, x, y)} alt="" className="absolute inset-0 h-full w-full object-cover opacity-70" onError={(e) => { (e.currentTarget as HTMLImageElement).style.display = "none"; }} />
              <span className={`absolute inset-0 ${t.zone === "safe" ? "bg-emerald-500/25" : t.zone === "pvp" ? "bg-red-500/20" : t.zone === "hardcore" ? "bg-fuchsia-600/30" : "bg-lime-500/10"}`} />
              <span className="absolute left-0.5 top-0.5 text-[10px]">{ZONE_ICON[t.zone]}{t.gateway ? "🌀" : ""}{t.boss ? "👑" : ""}</span>
              {n > 0 && <span className="absolute bottom-0.5 right-0.5 rounded bg-black/70 px-1 text-[10px] tabular-nums">{n}</span>}
              {here && <span className="absolute inset-0 grid place-items-center text-base" aria-label="Você está aqui">📍</span>}
            </button>
          );
        }))}
      </div>
      <p className="mt-2 text-[11px] text-white/40">Setas ou WASD para andar. Portais 🌀 levam a outras regiões.</p>
    </Panel>
  );
}

function blockText(reason?: string) {
  switch (reason) {
    case "map_safe_zone": return "Zona segura: sem PvP aqui. Combates só nos quadros ⚔️ e ☠️.";
    case "map_newbie": return `PvP no mapa libera no Nv. ${MAP_RULES.newbieLevel}.`;
    case "map_target_newbie": return `Herói novato (abaixo do Nv. ${MAP_RULES.newbieLevel}): protegido.`;
    case "map_level_gap": return "Diferença de nível grande demais para esta zona.";
    case "map_target_busy": return "Em combate agora.";
    case "map_target_recovering": return "Recuperando-se de um nocaute.";
    case "map_target_shielded": return "Protegido pelo escudo anti-gank por alguns segundos.";
    case "map_target_offline": return "Saiu do jogo.";
    case "in_duel": return "Termine o seu duelo primeiro.";
    case "map_recovering": return "Você está se recuperando na base.";
    default: return "Não é possível desafiar agora.";
  }
}
