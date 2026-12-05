import { random } from "remotion";
import { Burst, C, Fx, lerp, p, pulse, Ring, Rise, Stroke } from "./kit";

const Arrow = ({ x, y, rot, color, size = 1 }: { x: number; y: number; rot: number; color: string; size?: number }) => (
  <g transform={`translate(${x} ${y}) rotate(${rot}) scale(${size})`}>
    <line x1={-60} y1={0} x2={0} y2={0} stroke="#e7e5e4" strokeWidth={4} />
    <path d="M 0 -7 L 14 0 L 0 7 Z" fill={color} />
    <path d="M -60 0 L -70 -8 M -60 0 L -70 8" stroke={color} strokeWidth={3} />
  </g>
);

/** Flecha Enfeitiçada: flecha com rastro verde e uma nuvem de veneno no impacto. */
export const EFlecha = () => (
  <Fx glow="#4ade80">{(f) => (<>
    <line x1={0} y1={C} x2={lerp(-20, C, p(f, 0, 6))} y2={C} stroke="#86efac" strokeWidth={3} opacity={0.6 * (1 - p(f, 6, 10))} />
    <g opacity={1 - p(f, 7, 9)}><Arrow x={lerp(-20, C + 10, p(f, 0, 6))} y={C} rot={0} color="#22c55e" /></g>
    {Array.from({ length: 6 }, (_, i) => (
      <circle key={i} cx={C + (random(`ef${i}`) - 0.5) * 70} cy={C + (random(`eg${i}`) - 0.5) * 50 - p(f, 6, 20) * 20}
        r={14 + p(f, 6, 18) * 14} fill="#65a30d" opacity={pulse(f, 6, 10, 20) * 0.45} />
    ))}
    <Burst f={f} a={6} b={16} n={8} seed="efb" color="#bef264" dist={50} />
  </>)}</Fx>
);

/** Passo Silencioso: três sombras surgem em volta e um corte em X rápido, sem aviso. */
export const EPasso = () => (
  <Fx glow="#2dd4bf">{(f) => (<>
    {[-60, 0, 60].map((dx, i) => (
      <ellipse key={i} cx={C + dx} cy={C} rx={18} ry={46} fill="#134e4a" opacity={pulse(f, i * 2, i * 2 + 3, 10) * 0.7} />
    ))}
    <Stroke d="M 70 70 L 186 186" f={f} a={8} b={11} color="#ccfbf1" w={7} opacity={1 - p(f, 13, 18)} />
    <Stroke d="M 186 70 L 70 186" f={f} a={10} b={13} color="#ccfbf1" w={7} opacity={1 - p(f, 14, 19)} />
    <Burst f={f} a={11} b={19} n={8} seed="ep" color="#5eead4" dist={55} shape="diamond" r={3} />
  </>)}</Fx>
);

/** Comunhão com Sylvandell: folhas sobem em espiral dentro de uma coluna de luz verde. */
export const EComunhao = () => (
  <Fx glow="#86efac" fadeIn={3}>{(f) => (<>
    <rect x={C - 40} y={20} width={80} height={200} rx={40} fill="#bbf7d0" opacity={pulse(f, 2, 8, 22) * 0.25} />
    <Rise f={f} a={0} b={24} n={14} seed="ec" color="#4ade80" shape="leaf" r={5} x0={80} x1={176} />
    <Rise f={f} a={4} b={24} n={6} seed="ec2" color="#dcfce7" shape="plus" r={2} />
  </>)}</Fx>
);

/** Chuva de Flechas: três flechas caem do alto, uma após a outra. */
export const EChuva = () => (
  <Fx glow="#a3e635">{(f) => (<>
    {[0, 1, 2].map((i) => {
      const a = i * 3, x = 80 + i * 48, t = p(f, a, a + 5);
      return (<g key={i}>
        <g opacity={1 - p(f, a + 5, a + 7)}><Arrow x={lerp(x - 70, x, t)} y={lerp(-20, 150, t)} rot={68} color="#a3e635" size={1.6} /></g>
        <Ring f={f} a={a + 5} b={a + 12} r0={4} r1={30} ry={0.35} cx={x} cy={160} color="#d9f99d" w={4} />
      </g>);
    })}
  </>)}</Fx>
);

/** Vínculo Primevo: vinhas espirituais se enrolam no alvo sobre um círculo de runas. */
export const EVinculo = () => (
  <Fx glow="#34d399">{(f) => (<>
    <g style={{ transformOrigin: "128px 128px", rotate: `${f * 6}deg` }} opacity={pulse(f, 0, 4, 22)}>
      <circle cx={C} cy={C} r={82} fill="none" stroke="#6ee7b7" strokeWidth={2} strokeDasharray="6 10" />
    </g>
    {[0, 1, 2].map((i) => (
      <Stroke key={i} d={`M ${60 + i * 68} 220 C ${20 + i * 60} 160, ${220 - i * 50} 140, ${90 + i * 40} 90 S ${150} 40, ${120 + i * 10} 60`}
        f={f} a={i * 2} b={i * 2 + 10} color="#22c55e" w={6} />
    ))}
    <Burst f={f} a={10} b={20} n={10} seed="ev" color="#a7f3d0" dist={70} />
  </>)}</Fx>
);
