import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, fade } from "./shared";

/** Poção de Vida: o frasco sobe e inclina, bolhas sobem e um anel verde de cura se abre. */
export const Potion = () => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  return (
    <AbsoluteFill style={{ opacity: fade(frame, durationInFrames, 3, durationInFrames - 6) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ filter: "drop-shadow(0 0 8px #4ade80)" }}>
        <ellipse cx={128} cy={170} rx={interpolate(frame, [6, 20], [10, 100], { ...clamp, easing: easeOut })}
          ry={interpolate(frame, [6, 20], [4, 30], { ...clamp, easing: easeOut })} fill="none" stroke="#86efac"
          strokeWidth={4} opacity={interpolate(frame, [6, 10, 20], [0, 1, 0], clamp)} />
        <g style={{ transformOrigin: "128px 150px",
          translate: interpolate(frame, [0, 6], ["0px 30px", "0px 0px"], { ...clamp, easing: easeOut }),
          rotate: interpolate(frame, [4, 10, 16], ["0deg", "-28deg", "-10deg"], clamp),
          opacity: interpolate(frame, [12, 18], [1, 0], clamp) }}>
          <rect x={118} y={78} width={20} height={14} rx={3} fill="#a16207" />
          <rect x={120} y={90} width={16} height={22} fill="#d1fae5" opacity={0.7} />
          <circle cx={128} cy={140} r={32} fill="#d1fae5" opacity={0.35} stroke="#ecfdf5" strokeWidth={3} />
          <path d="M 98 146 A 32 32 0 0 0 158 146 Z" fill="#22c55e" />
          <circle cx={116} cy={128} r={6} fill="#ffffff" opacity={0.7} />
        </g>
        {Array.from({ length: 9 }, (_, i) => {
          const start = 6 + random(`s${i}`) * 6;
          const x = 80 + random(`x${i}`) * 96;
          const y = interpolate(frame, [start, start + 14], [170, 70 - random(`y${i}`) * 40], { ...clamp, easing: easeOut });
          const o = interpolate(frame, [start, start + 2, start + 14], [0, 1, 0], clamp);
          return i % 3 === 0
            ? <path key={i} d={`M${x - 6} ${y} h12 M${x} ${y - 6} v12`} stroke="#bbf7d0" strokeWidth={3} strokeLinecap="round" opacity={o} />
            : <circle key={i} cx={x} cy={y} r={3 + random(`r${i}`) * 4} fill="none" stroke="#86efac" strokeWidth={2} opacity={o} />;
        })}
      </svg>
    </AbsoluteFill>
  );
};
