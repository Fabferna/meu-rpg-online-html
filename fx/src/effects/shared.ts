import { Easing, interpolate } from "remotion";

/** Todos os efeitos: quadro quadrado, fundo transparente, desenhado no centro do alvo. */
export const FX_SIZE = 256;
export const FX_FPS = 30;

export const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
export const easeOut = Easing.bezier(0.16, 1, 0.3, 1);

/** Opacidade padrão: entra rápido, some no fim. */
export const fade = (frame: number, total: number, inEnd = 2, outStart = total - 6) =>
  interpolate(frame, [0, inEnd, outStart, total - 1], [0, 1, 1, 0], clamp);

/** Cores por elemento (mesmas famílias do jogo: src/lib/game/elements.ts). */
export const ELEMENT_COLORS = {
  neutro: { main: "#f1f5f9", glow: "#cbd5e1" },
  fogo: { main: "#fb923c", glow: "#f97316" },
  agua: { main: "#7dd3fc", glow: "#0ea5e9" },
  terra: { main: "#fcd34d", glow: "#b45309" },
  ar: { main: "#6ee7b7", glow: "#10b981" },
  luz: { main: "#fef08a", glow: "#facc15" },
  sombra: { main: "#c4b5fd", glow: "#7c3aed" },
} as const;
export type ElementKey = keyof typeof ELEMENT_COLORS;
