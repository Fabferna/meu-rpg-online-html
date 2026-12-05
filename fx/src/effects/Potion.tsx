import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, fade } from "./shared";

/** Cores de cada poção: líquido, brilho/anel e partículas. */
export type PotionColors = { liquid: string; glow: string; ring: string; glass: string; spark: string; glyph: "plus" | "drop" | "bolt" };
const HP: PotionColors = { liquid: "#22c55e", glow: "#4ade80", ring: "#86efac", glass: "#d1fae5", spark: "#bbf7d0", glyph: "plus" };
/** Poção de Mana: azul, gotas no lugar das cruzes. */
export const MANA: PotionColors = { liquid: "#4f5bff", glow: "#818cf8", ring: "#a5b4fc", glass: "#e0e7ff", spark: "#c7d2fe", glyph: "drop" };
/** Poção de Stamina: verde-limão (cor da barra de stamina), faíscas em zigue-zague. */
export const STAMINA: PotionColors = { liquid: "#84cc16", glow: "#a3e635", ring: "#d9f99d", glass: "#f7fee7", spark: "#ecfccb", glyph: "bolt" };

const glyph = (kind: PotionColors["glyph"], x: number, y: number) =>
  kind === "plus" ? `M${x - 6} ${y} h12 M${x} ${y - 6} v12`
    : kind === "drop" ? `M${x} ${y - 7} Q${x + 6} ${y + 1} ${x} ${y + 5} Q${x - 6} ${y + 1} ${x} ${y - 7} Z`
      : `M${x + 2} ${y - 7} L${x - 4} ${y + 1} L${x + 1} ${y + 1} L${x - 2} ${y + 7}`;

/** Poção: o frasco sobe e inclina, bolhas sobem e um anel colorido se abre (verde = Vida). */
export const Potion = ({ colors = HP }: { colors?: PotionColors }) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  return (
    <AbsoluteFill style={{ opacity: fade(frame, durationInFrames, 3, durationInFrames - 6) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ filter: `drop-shadow(0 0 8px ${colors.glow})` }}>
        <ellipse cx={128} cy={170} rx={interpolate(frame, [6, 20], [10, 100], { ...clamp, easing: easeOut })}
          ry={interpolate(frame, [6, 20], [4, 30], { ...clamp, easing: easeOut })} fill="none" stroke={colors.ring}
          strokeWidth={4} opacity={interpolate(frame, [6, 10, 20], [0, 1, 0], clamp)} />
        <g style={{ transformOrigin: "128px 150px",
          translate: interpolate(frame, [0, 6], ["0px 30px", "0px 0px"], { ...clamp, easing: easeOut }),
          rotate: interpolate(frame, [4, 10, 16], ["0deg", "-28deg", "-10deg"], clamp),
          opacity: interpolate(frame, [12, 18], [1, 0], clamp) }}>
          <rect x={118} y={78} width={20} height={14} rx={3} fill="#a16207" />
          <rect x={120} y={90} width={16} height={22} fill={colors.glass} opacity={0.7} />
          <circle cx={128} cy={140} r={32} fill={colors.glass} opacity={0.35} stroke="#ffffff" strokeOpacity={0.8} strokeWidth={3} />
          <path d="M 98 146 A 32 32 0 0 0 158 146 Z" fill={colors.liquid} />
          <circle cx={116} cy={128} r={6} fill="#ffffff" opacity={0.7} />
        </g>
        {Array.from({ length: 9 }, (_, i) => {
          const start = 6 + random(`s${i}`) * 6;
          const x = 80 + random(`x${i}`) * 96;
          const y = interpolate(frame, [start, start + 14], [170, 70 - random(`y${i}`) * 40], { ...clamp, easing: easeOut });
          const o = interpolate(frame, [start, start + 2, start + 14], [0, 1, 0], clamp);
          return i % 3 === 0
            ? <path key={i} d={glyph(colors.glyph, x, y)} stroke={colors.spark} fill={colors.glyph === "drop" ? colors.spark : "none"} strokeWidth={3} strokeLinecap="round" strokeLinejoin="round" opacity={o} />
            : <circle key={i} cx={x} cy={y} r={3 + random(`r${i}`) * 4} fill="none" stroke={colors.ring} strokeWidth={2} opacity={o} />;
        })}
      </svg>
    </AbsoluteFill>
  );
};
