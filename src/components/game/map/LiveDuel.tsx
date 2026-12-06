"use client";
// Duelo ao vivo: os dois escolhem ao mesmo tempo, a rodada fecha quando as duas ações chegam
// ou o relógio zera (quem não escolheu defende; 3 rodadas assim = derrota por W.O.).
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import type { LogEntry } from "@/lib/game/combat";
import { SKILL_BY_ID } from "@/lib/game/skills";
import { PET_BY_ID } from "@/lib/game/pets";
import { MAP_RULES } from "@/lib/game/map";
import type { GameCtx } from "../GameApp";
import { post } from "../api";
import { Bar } from "../ui";
import { play } from "../sfx";
import { useDuelRealtime } from "./useMapRealtime";

type Fighter = {
  userId: string; name: string; level: number; race: string; title: string | null; hp: number; maxHp: number;
  mp?: number; maxMp?: number; sp?: number; maxSp?: number; cds?: Record<string, number>; skills?: string[];
  pet: { id: string; level: number } | null; effects: { poison?: number; stun?: number; stone?: number }; afk: number;
};
type Duel = {
  id: string; status: "active" | "done"; turn: number; turnEndsAt: string; acted: boolean; foeActed: boolean; won?: boolean | null;
  me: "a" | "b"; round: number; zone: string; you: Fighter; foe: Fighter; log: (LogEntry & { side: "a" | "b" })[];
  ended: { winner: "a" | "b" | null; reason: "ko" | "afk" | "rounds" } | null;
};

const EASE = [0.23, 1, 0.32, 1] as const;

export default function LiveDuel({ ctx, duelId, onClose }: { ctx: GameCtx; duelId: string; onClose: () => void }) {
  const [d, setD] = useState<Duel | null>(null);
  const [skew, setSkew] = useState(0);
  const [now, setNow] = useState(() => Date.now());
  const [busy, setBusy] = useState(false);
  const inflight = useRef(false);

  const sync = useCallback(async (body: Record<string, unknown> = {}) => {
    if (inflight.current && !body.action) return;
    inflight.current = true;
    try {
      const r = await post<{ duel: Duel; serverNow: string }>("/api/map/duel", { duelId, ...body });
      setSkew(new Date(r.serverNow).getTime() - Date.now());
      setD((prev) => {
        if (prev && r.duel.turn > prev.turn) play("hit");
        if (prev?.status === "active" && r.duel.status === "done") play(r.duel.won ? "victory" : "defeat");
        return r.duel;
      });
    } catch (e) {
      ctx.toast((e as Error).message, "error");
    } finally {
      inflight.current = false;
    }
  }, [duelId, ctx]);

  useEffect(() => { void sync(); }, [sync]);
  useDuelRealtime(duelId, () => void sync());

  // Relógio da rodada + reserva: sincroniza a cada 3 s e quando o tempo zera (fecha a rodada).
  useEffect(() => {
    const iv = setInterval(() => setNow(Date.now()), 250);
    const poll = setInterval(() => void sync(), 3000);
    return () => { clearInterval(iv); clearInterval(poll); };
  }, [sync]);
  const left = d ? Math.max(0, Math.ceil((new Date(d.turnEndsAt).getTime() - (now + skew)) / 1000)) : MAP_RULES.turnSec;
  const expiredAt = useRef<number | null>(null);
  useEffect(() => {
    if (d?.status === "active" && left === 0 && expiredAt.current !== d.turn) { expiredAt.current = d.turn; void sync(); }
  }, [left, d, sync]);

  async function act(action: string) {
    if (!d || d.acted || d.status !== "active") return;
    setBusy(true);
    play("click");
    await sync({ turn: d.turn, action });
    setBusy(false);
  }

  const done = d?.status === "done";
  const you = d?.you, foe = d?.foe;

  return (
    <motion.div className="fixed inset-0 z-50 grid place-items-center bg-black/75 p-3" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}>
      <motion.div
        role="dialog" aria-modal="true" aria-label="Duelo ao vivo"
        className="panel w-full max-w-lg max-h-[92vh] overflow-y-auto p-4"
        initial={{ opacity: 0, scale: 0.95 }} animate={{ opacity: 1, scale: 1 }} transition={{ duration: 0.2, ease: EASE }}
      >
        <div className="flex items-center justify-between gap-2">
          <h3 className="font-display text-lg text-gold">⚔️ Duelo ao vivo {d?.zone === "hardcore" && <span className="text-red-300 text-sm">☠️ Hardcore</span>}</h3>
          {d && !done && (
            <span className={`tabular-nums font-display text-lg ${left <= 5 ? "text-red-300" : "text-white/80"}`} aria-live="polite">
              {left}s · rodada {d.turn}/{MAP_RULES.maxRounds}
            </span>
          )}
        </div>

        {!d ? <p className="mt-4 text-sm text-white/60">Conectando ao duelo…</p> : (
          <>
            <div className="mt-3 grid grid-cols-2 gap-3">
              <FighterCard f={you!} me acted={d.acted} />
              <FighterCard f={foe!} acted={d.foeActed} />
            </div>

            {!done && (
              <div className="mt-4">
                <p className="text-xs text-white/60">
                  {d.acted ? (d.foeActed ? "Resolvendo a rodada…" : "Ação escolhida. Esperando o adversário…") : "Escolha sua ação. Se o tempo acabar, você defende."}
                </p>
                <div className="mt-2 grid grid-cols-3 gap-2">
                  <ActBtn label="Atacar" icon="🗡️" onClick={() => act("attack")} disabled={busy || d.acted} />
                  <ActBtn label="Defender" icon="🛡️" onClick={() => act("defend")} disabled={busy || d.acted} />
                  {(you!.skills ?? []).slice(0, 3).map((id, i) => {
                    const sk = SKILL_BY_ID[id];
                    if (!sk) return null;
                    const cd = you!.cds?.[id] ?? 0;
                    return <ActBtn key={id} label={cd > 0 ? `${sk.name} (${cd})` : sk.name} img={sk.icon} onClick={() => act(`s${i}`)} disabled={busy || d.acted || cd > 0} />;
                  })}
                  <ActBtn label="Poção de Vida" icon="❤️" onClick={() => act("potion")} disabled={busy || d.acted} />
                  <ActBtn label="Poção de Mana" icon="💧" onClick={() => act("potion_mp")} disabled={busy || d.acted} />
                  <ActBtn label="Poção de Stamina" icon="⚡" onClick={() => act("potion_sp")} disabled={busy || d.acted} />
                </div>
              </div>
            )}

            <AnimatePresence>
              {done && (
                <motion.div className="mt-4 rounded-xl bg-white/5 p-3 text-center" initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ duration: 0.2, ease: EASE }}>
                  <p className={`font-display text-xl ${d.won ? "text-gold" : d.won === false ? "text-red-300" : "text-white"}`}>
                    {d.won ? "Vitória!" : d.won === false ? "Derrota" : "Empate"}
                  </p>
                  <p className="mt-1 text-xs text-white/60">
                    {d.ended?.reason === "afk" ? "Decidido por ausência (W.O.)." : d.ended?.reason === "rounds" ? "Fim das rodadas: venceu quem tinha mais vida." : "Nocaute."}
                    {d.won ? " Você levou fragmentos do adversário e ganhou 5 s de escudo." : d.won === false && d.ended?.reason === "ko" ? " Você voltou para a base para se recuperar." : ""}
                  </p>
                  <button className="btn-gold mt-3 min-h-11 px-6" onClick={() => { void ctx.refresh(); onClose(); }}>Voltar ao mapa</button>
                </motion.div>
              )}
            </AnimatePresence>

            <ul className="mt-4 max-h-40 space-y-1 overflow-y-auto text-xs text-white/75" aria-label="Registro do duelo">
              {[...d.log].reverse().map((l, i) => (
                <li key={`${l.turn}-${i}-${l.side}`} className={l.side === d.me ? "text-sky-200" : "text-red-200"}>
                  <span className="text-white/40">R{l.turn}</span> {line(l, l.side === d.me ? you!.name : foe!.name, l.side === d.me ? foe!.name : you!.name)}
                </li>
              ))}
            </ul>
          </>
        )}
      </motion.div>
    </motion.div>
  );
}

function FighterCard({ f, me, acted }: { f: Fighter; me?: boolean; acted: boolean }) {
  const pet = f.pet ? PET_BY_ID[f.pet.id] : null;
  return (
    <div className={`rounded-xl p-2.5 ring-1 ${me ? "bg-sky-500/10 ring-sky-400/30" : "bg-red-500/10 ring-red-400/30"}`}>
      <div className="flex items-center justify-between gap-1">
        <p className="truncate font-display text-sm">{f.name}</p>
        <span className={`text-[10px] ${acted ? "text-emerald-300" : "text-white/40"}`}>{acted ? "✔ pronto" : "pensando…"}</span>
      </div>
      <p className="text-[11px] text-white/55">Nv. {f.level}{f.title ? ` · ${f.title}` : ""}{pet ? ` · ${pet.name}` : ""}</p>
      <div className="mt-1.5 space-y-1">
        <Bar value={f.hp} max={f.maxHp} color="bg-red-500" inside />
        {me && f.maxMp != null && <Bar value={f.mp ?? 0} max={f.maxMp} color="bg-sky-500" inside />}
        {me && f.maxSp != null && <Bar value={f.sp ?? 0} max={f.maxSp} color="bg-amber-500" inside />}
      </div>
      <p className="mt-1 text-[10px] text-white/50">
        {f.effects.stun ? "💫 Atordoado " : ""}{f.effects.poison ? "☠️ Envenenado " : ""}{f.effects.stone ? "🪨 Pele de pedra " : ""}
        {f.afk ? `⏳ ausente ${f.afk}/${MAP_RULES.afkForfeit}` : ""}
      </p>
    </div>
  );
}

function ActBtn({ label, icon, img, onClick, disabled }: { label: string; icon?: string; img?: string; onClick: () => void; disabled?: boolean }) {
  return (
    <button
      onClick={onClick} disabled={disabled}
      className="flex min-h-11 flex-col items-center justify-center gap-0.5 rounded-lg bg-white/8 px-1.5 py-2 text-[11px] leading-tight ring-1 ring-white/10 transition-transform duration-100 ease-out active:scale-[0.97] disabled:opacity-40 [@media(hover:hover)_and_(pointer:fine)]:hover:bg-white/15"
    >
      {img ? <img src={img} alt="" className="h-6 w-6 rounded" /> : <span aria-hidden className="text-base">{icon}</span>}
      <span className="line-clamp-2 text-center">{label}</span>
    </button>
  );
}

function line(l: LogEntry, me: string, foe: string) {
  const sk = l.skillId ? SKILL_BY_ID[l.skillId]?.name : null;
  switch (l.action) {
    case "attack": return l.miss ? `${foe} esquivou do ataque de ${me}.` : `${me} atacou: ${l.dmg}${l.crit ? " (crítico!)" : ""}.`;
    case "skill": return `${me} usou ${sk ?? "habilidade"}${l.dmg != null ? `: ${l.miss ? "errou" : l.dmg}` : ""}${l.heal ? ` (+${l.heal} vida)` : ""}.`;
    case "defend": return `${me} defendeu${l.heal ? ` (+${l.heal} vida)` : ""}.`;
    case "potion": return `${me} bebeu uma poção (${l.heal ? `+${l.heal} vida` : l.mp ? `+${l.mp} mana` : `+${l.sp ?? 0} stamina`}).`;
    case "pet": return `O pet de ${me} agiu${l.dmg ? `: ${l.dmg}` : ""}${l.heal ? ` (+${l.heal})` : ""}.`;
    case "poison": return `Veneno: ${l.dmg} em ${foe}.`;
    case "stunned": return `${me} está atordoado.`;
    default: return "";
  }
}
