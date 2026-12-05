"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useAnimate } from "motion/react";
import { fxDuration, type FxId } from "./fxMap";
import { timeScale, useFxSpeed } from "./settings";

// Coreografia de um turno, igual em todas as telas de luta (Caçada, PvP, chefes):
// antecipação (o atacante recua) → investida → impacto no alvo (efeito + tremor + número) → retorno.
// É só visual: recebe o que o servidor JÁ decidiu e nunca atrasa nem muda o estado da luta.

export type Side = "player" | "enemy";
export type FxCue = {
  /** Quem recebe (onde o efeito e o número aparecem). */
  target: Side;
  /** Quem age (faz a investida). Sem valor = nada se move (veneno, atordoamento). */
  actor?: Side;
  sprite?: FxId;
  float?: { text: string; color: string };
  /** Tremor no alvo (levou dano). */
  shake?: boolean;
  /** Chamado no impacto (som). */
  onImpact?: () => void;
};
export type FxFloat = { id: number; side: Side; text: string; color: string };
export type FxSpriteOn = { key: number; side: Side; id: FxId; scale: number };

/** Intervalo entre eventos do mesmo turno (era o espaçamento dos sons). */
const GAP_MS = 260;
const WINDUP_MS = 110;

export function useBattleFx() {
  const [playerRef, animatePlayer] = useAnimate<HTMLDivElement>();
  const [enemyRef, animateEnemy] = useAnimate<HTMLDivElement>();
  const [floats, setFloats] = useState<FxFloat[]>([]);
  const [sprites, setSprites] = useState<FxSpriteOn[]>([]);
  const { speed, chosen } = useFxSpeed();
  const timers = useRef<number[]>([]);
  const seq = useRef(0);

  useEffect(() => () => { timers.current.forEach(clearTimeout); }, []);

  const later = (ms: number, fn: () => void) => { timers.current.push(window.setTimeout(fn, ms)); };

  /** Toca a sequência e devolve quanto tempo (ms) ela leva até o último efeito sumir. */
  const play = useCallback((cues: FxCue[]): number => {
    const anim = speed !== "off";
    const k = timeScale(speed);
    let end = 0;
    cues.forEach((c, i) => {
      const t0 = i * GAP_MS * k;
      const impact = anim && c.actor ? t0 + WINDUP_MS * k : t0;
      if (anim && c.actor) {
        const ref = c.actor === "player" ? playerRef : enemyRef;
        const fn = c.actor === "player" ? animatePlayer : animateEnemy;
        // O herói fica à esquerda e o inimigo à direita: a investida vai em direção ao outro.
        const dir = c.actor === "player" ? 1 : -1;
        later(t0, () => { if (ref.current) fn(ref.current, { x: [0, -6 * dir, 18 * dir, 0] }, { duration: 0.32 * k, times: [0, 0.3, 0.55, 1], ease: "easeOut" }); });
      }
      end = Math.max(end, impact + (anim && c.sprite ? fxDuration(c.sprite) * 1000 * k : 0));
      later(impact, () => {
        c.onImpact?.();
        const key = ++seq.current;
        if (c.float) {
          const f = { id: key, side: c.target, ...c.float };
          setFloats((x) => [...x, f]);
          later(1200, () => setFloats((x) => x.filter((y) => y !== f)));
        }
        if (anim && c.sprite) {
          const s = { key, side: c.target, id: c.sprite, scale: k };
          setSprites((x) => [...x, s]);
          later(fxDuration(c.sprite) * 1000 * k + 50, () => setSprites((x) => x.filter((y) => y !== s)));
        }
        if (anim && c.shake) {
          const ref = c.target === "player" ? playerRef : enemyRef;
          const fn = c.target === "player" ? animatePlayer : animateEnemy;
          if (ref.current) fn(ref.current, { x: [0, -10, 10, -6, 6, 0] }, { duration: 0.35 * k });
        }
      });
    });
    return end;
  }, [speed, playerRef, enemyRef, animatePlayer, animateEnemy]);

  return { play, playerRef, enemyRef, floats, sprites, speed, chosen };
}
