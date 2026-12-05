import type { ReactNode } from "react";
import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, fade } from "./shared";

// Peças reutilizáveis para desenhar efeitos (cada efeito combina as suas de um jeito próprio).
// Quadro 256×256, centro em (128,128). `f` = quadro atual.

export const C = 128;

/** Moldura: SVG com brilho e opacidade de entrada/saída. */
export const Fx = ({ glow, children, fadeIn = 2 }: { glow: string; children: (f: number, total: number) => ReactNode; fadeIn?: number }) => {
  const f = useCurrentFrame();
  const { durationInFrames: total } = useVideoConfig();
  return (
    <AbsoluteFill style={{ opacity: fade(f, total, fadeIn) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ overflow: "visible", filter: `drop-shadow(0 0 5px ${glow}) drop-shadow(0 0 12px ${glow})` }}>
        {children(f, total)}
      </svg>
    </AbsoluteFill>
  );
};

/** 0→1 entre dois quadros, com easing de saída. */
export const p = (f: number, a: number, b: number) => interpolate(f, [a, b], [0, 1], { ...clamp, easing: easeOut });
/** Pulso: 0 → 1 → 0. */
export const pulse = (f: number, a: number, m: number, b: number) => interpolate(f, [a, m, b], [0, 1, 0], clamp);
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
export const pt = (a: number, r: number, cx = C, cy = C) => [cx + Math.cos(a) * r, cy + Math.sin(a) * r] as const;

/** Traço que se desenha do início ao fim (strokeDashoffset). */
export const Stroke = ({ d, f, a, b, color, w, opacity = 1 }: { d: string; f: number; a: number; b: number; color: string; w: number; opacity?: number }) => (
  <path d={d} fill="none" stroke={color} strokeWidth={w} strokeLinecap="round" strokeLinejoin="round"
    pathLength={1} strokeDasharray={1} strokeDashoffset={1 - p(f, a, b)} opacity={opacity} />
);

/** Partículas saindo de um ponto. */
export const Burst = ({ f, a, b, n, seed, color, dist, r = 3, cx = C, cy = C, shape = "dot", spread = Math.PI * 2, angle = 0 }:
  { f: number; a: number; b: number; n: number; seed: string; color: string; dist: number; r?: number; cx?: number; cy?: number; shape?: "dot" | "diamond" | "line"; spread?: number; angle?: number }) => (
  <g>
    {Array.from({ length: n }, (_, i) => {
      const ang = angle - spread / 2 + random(`${seed}a${i}`) * spread;
      const d = p(f, a, b) * dist * (0.5 + random(`${seed}d${i}`) * 0.6);
      const [x, y] = pt(ang, d, cx, cy);
      const o = pulse(f, a, a + 2, b);
      if (shape === "line") { const [x2, y2] = pt(ang, d + 10, cx, cy); return <line key={i} x1={x} y1={y} x2={x2} y2={y2} stroke={color} strokeWidth={r} strokeLinecap="round" opacity={o} />; }
      if (shape === "diamond") return <rect key={i} x={x - r} y={y - r} width={r * 2} height={r * 2} fill={color} opacity={o} transform={`rotate(45 ${x} ${y})`} />;
      return <circle key={i} cx={x} cy={y} r={r} fill={color} opacity={o} />;
    })}
  </g>
);

/** Anel que se expande. */
export const Ring = ({ f, a, b, r0, r1, color, w, ry, cx = C, cy = C }: { f: number; a: number; b: number; r0: number; r1: number; color: string; w: number; ry?: number; cx?: number; cy?: number }) => {
  const t = p(f, a, b);
  const r = lerp(r0, r1, t);
  return <ellipse cx={cx} cy={cy} rx={r} ry={ry ? r * ry : r} fill="none" stroke={color} strokeWidth={w * (1 - t * 0.8)} opacity={pulse(f, a, a + 2, b)} />;
};

/** Partículas que sobem (cura, aura). */
export const Rise = ({ f, a, b, n, seed, color, y0 = 200, y1 = 50, x0 = 70, x1 = 186, r = 3, shape = "dot" }:
  { f: number; a: number; b: number; n: number; seed: string; color: string; y0?: number; y1?: number; x0?: number; x1?: number; r?: number; shape?: "dot" | "plus" | "leaf" | "ring" }) => (
  <g>
    {Array.from({ length: n }, (_, i) => {
      const st = a + random(`${seed}s${i}`) * (b - a) * 0.4;
      const t = p(f, st, st + (b - a) * 0.6);
      const x = lerp(x0, x1, random(`${seed}x${i}`)) + Math.sin((f + i * 5) * 0.4) * 4;
      const y = lerp(y0, y1 - random(`${seed}y${i}`) * 30, t);
      const o = pulse(f, st, st + 2, st + (b - a) * 0.6);
      if (shape === "plus") return <path key={i} d={`M${x - r * 2} ${y}h${r * 4}M${x} ${y - r * 2}v${r * 4}`} stroke={color} strokeWidth={r} strokeLinecap="round" opacity={o} />;
      if (shape === "leaf") return <ellipse key={i} cx={x} cy={y} rx={r * 2.2} ry={r} fill={color} opacity={o} transform={`rotate(${(f * 12 + i * 40) % 360} ${x} ${y})`} />;
      if (shape === "ring") return <circle key={i} cx={x} cy={y} r={r * 1.6} fill="none" stroke={color} strokeWidth={2} opacity={o} />;
      return <circle key={i} cx={x} cy={y} r={r} fill={color} opacity={o} />;
    })}
  </g>
);

/** Estrela de N pontas (caminho). */
export const star = (n: number, rOut: number, rIn: number, cx = C, cy = C, rot = -Math.PI / 2) =>
  Array.from({ length: n * 2 }, (_, i) => { const [x, y] = pt(rot + (i * Math.PI) / n, i % 2 ? rIn : rOut, cx, cy); return `${i ? "L" : "M"}${x.toFixed(1)} ${y.toFixed(1)}`; }).join(" ") + " Z";

/** Polígono regular (hexágono etc.). */
export const poly = (n: number, r: number, cx = C, cy = C, rot = 0) =>
  Array.from({ length: n }, (_, i) => { const [x, y] = pt(rot + (i * 2 * Math.PI) / n, r, cx, cy); return `${i ? "L" : "M"}${x.toFixed(1)} ${y.toFixed(1)}`; }).join(" ") + " Z";

/** Raio em zigue-zague entre dois pontos. */
export const bolt = (x1: number, y1: number, x2: number, y2: number, seed: string, segs = 5, jag = 14) =>
  Array.from({ length: segs + 1 }, (_, i) => {
    const t = i / segs, j = i === 0 || i === segs ? 0 : (random(`${seed}${i}`) - 0.5) * jag * 2;
    const nx = -(y2 - y1), ny = x2 - x1, len = Math.hypot(nx, ny) || 1;
    return `${i ? "L" : "M"}${(lerp(x1, x2, t) + (nx / len) * j).toFixed(1)} ${(lerp(y1, y2, t) + (ny / len) * j).toFixed(1)}`;
  }).join(" ");

/** Estrelinhas de atordoamento girando numa elipse. */
export const Dizzy = ({ f, a, b, color, cy = 70, n = 3, rx = 46 }: { f: number; a: number; b: number; color: string; cy?: number; n?: number; rx?: number }) => (
  <g opacity={pulse(f, a, a + 3, b)}>
    {Array.from({ length: n }, (_, i) => {
      const ang = f * 0.5 + (i * Math.PI * 2) / n;
      return <path key={i} d={star(5, 9, 4, C + Math.cos(ang) * rx, cy + Math.sin(ang) * rx * 0.3)} fill={color} />;
    })}
  </g>
);
