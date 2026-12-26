// Contrato entre a coreografia (fx/useBattleFx.ts) e o palco 3D. Sem importar a biblioteca 3D.
export type Side = "player" | "enemy";
export type StageControls = {
  /** `k` = fator de tempo (1 normal, 0.5 rápido). */
  attack(side: Side, k: number): void;
  hit(side: Side, k: number): void;
  fall(side: Side, k: number): void;
  /** Sem movimento (prefers-reduced-motion ou Efeitos: Desligado). */
  setStill(v: boolean): void;
  dispose(): void;
};

/** Duração do ataque no palco e quando o golpe encosta (doll.ts: IMPACT_AT). */
export const ATTACK_MS = 760;
export const IMPACT_MS = 320;
