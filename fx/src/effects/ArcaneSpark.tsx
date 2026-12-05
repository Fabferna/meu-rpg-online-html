import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { clamp, easeOut, fade } from "./shared";

/** Centelha Arcana: estrela roxa que gira e explode em raios curtos, com faíscas orbitando (lembra o atordoamento). */
export const ArcaneSpark = () => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  return (
    <AbsoluteFill style={{ opacity: fade(frame, durationInFrames) }}>
      <svg viewBox="0 0 256 256" width={256} height={256} style={{ filter: "drop-shadow(0 0 6px #c084fc) drop-shadow(0 0 16px #7c3aed)" }}>
        <circle cx={128} cy={128} r={interpolate(frame, [0, 6, 14], [4, 46, 70], { ...clamp, easing: easeOut })}
          fill="none" stroke="#e9d5ff" strokeWidth={interpolate(frame, [0, 14], [6, 0.5], clamp)} opacity={interpolate(frame, [0, 4, 14], [0, 0.9, 0], clamp)} />
        <g style={{ transformOrigin: "128px 128px",
          rotate: interpolate(frame, [0, durationInFrames], ["0deg", "200deg"], clamp),
          scale: interpolate(frame, [0, 5, 9, durationInFrames - 1], [0.2, 1.2, 0.9, 0.5], { ...clamp, easing: easeOut }) }}>
          <path d="M128 64 L140 116 L192 128 L140 140 L128 192 L116 140 L64 128 L116 116 Z" fill="#f5d0fe" />
          <circle cx={128} cy={128} r={14} fill="#ffffff" />
        </g>
        {Array.from({ length: 8 }, (_, i) => {
          const a = (i / 8) * Math.PI * 2 + random(`r${i}`) * 0.3;
          const on = frame >= 4 && frame <= 12 && (frame + i) % 3 !== 0;
          const r1 = 40, r2 = 70 + random(`l${i}`) * 30;
          const mid = (r1 + r2) / 2, jag = (random(`j${i}`) - 0.5) * 18;
          return on ? <polyline key={i} fill="none" stroke="#f0abfc" strokeWidth={3} strokeLinejoin="round"
            points={`${128 + Math.cos(a) * r1},${128 + Math.sin(a) * r1} ${128 + Math.cos(a) * mid + jag},${128 + Math.sin(a) * mid - jag} ${128 + Math.cos(a) * r2},${128 + Math.sin(a) * r2}`} /> : null;
        })}
        {Array.from({ length: 5 }, (_, i) => {
          const a = (i / 5) * Math.PI * 2 + frame * 0.35;
          return <circle key={i} cx={128 + Math.cos(a) * 58} cy={128 + Math.sin(a) * 22 - 50} r={4} fill="#fde68a"
            opacity={interpolate(frame, [8, 12, durationInFrames - 1], [0, 1, 0], clamp)} />;
        })}
      </svg>
    </AbsoluteFill>
  );
};
