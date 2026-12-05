"use client";
import { useEffect, useState } from "react";

// Preferência do jogador para os efeitos de batalha (salva no navegador).
// "reduced" vem do sistema (prefers-reduced-motion) quando o jogador não escolheu nada.
export type FxSpeed = "normal" | "fast" | "off";
const KEY = "aethelgard:fx";
const EVT = "aethelgard:fx-change";

function read(): FxSpeed | null {
  try { const v = localStorage.getItem(KEY); return v === "normal" || v === "fast" || v === "off" ? v : null; } catch { return null; }
}

export function setFxSpeed(v: FxSpeed) {
  try { localStorage.setItem(KEY, v); } catch { /* ignora */ }
  window.dispatchEvent(new Event(EVT));
}

/** Velocidade efetiva: escolha do jogador; sem escolha, "off" se o sistema pede menos movimento. */
export function useFxSpeed(): { speed: FxSpeed; chosen: FxSpeed | null } {
  const [chosen, setChosen] = useState<FxSpeed | null>(null);
  const [reduced, setReduced] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => { setChosen(read()); setReduced(mq.matches); };
    sync();
    mq.addEventListener("change", sync);
    window.addEventListener(EVT, sync);
    return () => { mq.removeEventListener("change", sync); window.removeEventListener(EVT, sync); };
  }, []);
  return { speed: chosen ?? (reduced ? "off" : "normal"), chosen };
}

/** Fator de tempo: 1 = normal, 0.5 = rápido. */
export const timeScale = (s: FxSpeed) => (s === "fast" ? 0.5 : 1);
