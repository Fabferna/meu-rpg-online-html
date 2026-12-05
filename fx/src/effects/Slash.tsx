import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, fade } from "./shared";

export type SlashProps = { readonly crit: boolean };

/** Ataque básico do herói: um corte em arco que cruza o alvo; no crítico, mais grosso, dourado e com estrela. */
export const Slash = ({ crit }: SlashProps) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const color = crit ? "#fde68a" : "#ffffff";
  const glow = crit ? "#f59e0b" : "#93c5fd";
  const draw = interpolate(frame, [0, 5], [1, 0], { ...clamp, easing: easeOut });
  const tail = interpolate(frame, [4, 11], [0, 1], { ...clamp, easing: easeOut });
  return (
    <AbsoluteFill style={{ opacity: fade(frame, durationInFrames) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ filter: `drop-shadow(0 0 6px ${glow}) drop-shadow(0 0 14px ${glow})` }}>
        <path d="M 214 36 Q 150 150 40 214" fill="none" stroke={color} strokeLinecap="round"
          strokeWidth={crit ? 14 : 9} pathLength={1} strokeDasharray={1}
          strokeDashoffset={draw} style={{ opacity: 1 - tail * 0.9 }} />
        <path d="M 214 36 Q 150 150 40 214" fill="none" stroke={glow} strokeLinecap="round"
          strokeWidth={crit ? 30 : 20} pathLength={1} strokeDasharray={1} strokeDashoffset={draw}
          style={{ opacity: 0.25 - tail * 0.25 }} />
        {Array.from({ length: crit ? 10 : 6 }, (_, i) => {
          const a = random(`a${i}`) * Math.PI * 2;
          const d = interpolate(frame, [3, 14], [0, 40 + random(`d${i}`) * 50], { ...clamp, easing: easeOut });
          return <circle key={i} cx={128 + Math.cos(a) * d} cy={128 + Math.sin(a) * d} r={crit ? 3.5 : 2.5}
            fill={color} opacity={interpolate(frame, [3, 6, 14], [0, 1, 0], clamp)} />;
        })}
        {crit && (
          <path d="M128 70 L138 118 L186 128 L138 138 L128 186 L118 138 L70 128 L118 118 Z" fill="#fff7d6"
            style={{
              transformOrigin: "128px 128px",
              scale: interpolate(frame, [3, 7, 14], [0, 1.15, 0.6], clamp),
              rotate: interpolate(frame, [3, 14], ["0deg", "45deg"], clamp),
              opacity: interpolate(frame, [3, 6, 15], [0, 1, 0], clamp),
            }} />
        )}
      </svg>
    </AbsoluteFill>
  );
};
