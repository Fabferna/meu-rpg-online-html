import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, ELEMENT_COLORS, fade, type ElementKey } from "./shared";

export type ClawProps = { readonly element: ElementKey };

/** Ataque básico do inimigo: três garras rasgando em sequência, na cor do elemento dele. */
export const Claw = ({ element }: ClawProps) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const c = ELEMENT_COLORS[element];
  return (
    <AbsoluteFill style={{ opacity: fade(frame, durationInFrames) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ filter: `drop-shadow(0 0 5px ${c.glow}) drop-shadow(0 0 12px ${c.glow})` }}>
        {[0, 1, 2].map((i) => {
          const start = i * 2;
          const off = interpolate(frame, [start, start + 4], [1, 0], { ...clamp, easing: easeOut });
          const x = 70 + i * 40;
          return <path key={i} d={`M ${x} 50 Q ${x - 10} 128 ${x - 34} 206`} fill="none" stroke={c.main} strokeLinecap="round"
            strokeWidth={interpolate(frame, [start, start + 3, start + 12], [2, 10, 3], clamp)}
            pathLength={1} strokeDasharray={1} strokeDashoffset={off} />;
        })}
        {Array.from({ length: 8 }, (_, i) => {
          const a = random(`c${i}`) * Math.PI * 2;
          const d = interpolate(frame, [5, 15], [0, 30 + random(`e${i}`) * 50], { ...clamp, easing: easeOut });
          return <rect key={i} x={128 + Math.cos(a) * d} y={128 + Math.sin(a) * d} width={4} height={4} fill={c.main}
            opacity={interpolate(frame, [5, 8, 15], [0, 1, 0], clamp)} style={{ rotate: "45deg", transformBox: "fill-box", transformOrigin: "center" }} />;
        })}
      </svg>
    </AbsoluteFill>
  );
};
