import { random } from "remotion";
import { Burst, C, Dizzy, Fx, lerp, p, pt, pulse, Ring, star, Stroke } from "./kit";

/** Fúria Selvagem: um X vermelho brutal e fumaça escura de fúria. */
export const GFuria = () => (
  <Fx glow="#ef4444">{(f) => (<>
    {Array.from({ length: 5 }, (_, i) => (
      <circle key={i} cx={C + (random(`gf${i}`) - 0.5) * 90} cy={C + 40 - p(f, 4, 20) * 60} r={18 + p(f, 4, 18) * 12} fill="#450a0a" opacity={pulse(f, 4, 9, 20) * 0.5} />
    ))}
    <Stroke d="M 60 60 L 196 196" f={f} a={0} b={4} color="#fecaca" w={14} opacity={1 - p(f, 10, 16)} />
    <Stroke d="M 196 60 L 60 196" f={f} a={2} b={6} color="#fecaca" w={14} opacity={1 - p(f, 11, 17)} />
    <Burst f={f} a={5} b={15} n={12} seed="gfb" color="#f87171" dist={85} r={4} />
  </>)}</Fx>
);

/** Rugido Intimidador: uma explosão de espinhos vermelhos e o alvo fica tonto. */
export const GRugido = () => (
  <Fx glow="#dc2626">{(f) => (<>
    <path d={star(12, 110, 40)} fill="none" stroke="#fca5a5" strokeWidth={5} strokeLinejoin="round"
      style={{ transformOrigin: "128px 128px", scale: String(lerp(0.2, 1, p(f, 0, 8))) }} opacity={pulse(f, 0, 3, 14)} />
    <path d={star(12, 70, 30)} fill="#7f1d1d" opacity={pulse(f, 1, 5, 12) * 0.6} style={{ transformOrigin: "128px 128px", rotate: "15deg" }} />
    <Dizzy f={f} a={10} b={24} color="#fca5a5" n={3} />
  </>)}</Fx>
);

/** Golpe Demolidor (Gronar): um porrete afunda o alvo num círculo de impacto com estilhaços laranja. */
export const GDemolidor = () => (
  <Fx glow="#f97316">{(f) => (<>
    <circle cx={C} cy={C} r={lerp(10, 60, p(f, 0, 4))} fill="#fdba74" opacity={pulse(f, 0, 3, 9)}
      style={{ transformOrigin: "128px 128px", scale: `1 ${lerp(1, 0.6, p(f, 3, 8))}` }} />
    <Ring f={f} a={3} b={12} r0={40} r1={110} color="#fb923c" w={9} />
    <Burst f={f} a={3} b={14} n={10} seed="gd" color="#ea580c" dist={95} shape="diamond" r={5} />
    <Dizzy f={f} a={9} b={22} color="#fdba74" />
  </>)}</Fx>
);

/** Instinto Primevo: mandíbulas fecham sobre o alvo e o sangue volta ao Gronar. */
export const GVinculo = () => (
  <Fx glow="#f43f5e">{(f) => {
    const close = p(f, 0, 6) * 40;
    const teeth = (y: number, dir: number) => Array.from({ length: 6 }, (_, i) => `M ${60 + i * 24} ${y} l 12 ${dir * 26} l 12 ${-dir * 26}`).join(" ");
    return (<>
      <g opacity={1 - p(f, 9, 13)}>
        <path d={teeth(60 + close, 1)} fill="#fff1f2" stroke="#fda4af" strokeWidth={2} />
        <path d={teeth(196 - close, -1)} fill="#fff1f2" stroke="#fda4af" strokeWidth={2} />
      </g>
      {Array.from({ length: 8 }, (_, i) => {
        const t = p(f, 7 + i * 0.6, 18 + i * 0.6);
        const [sx, sy] = pt((i / 8) * Math.PI * 2, 30);
        return <circle key={i} cx={lerp(sx, -30, t)} cy={lerp(sy, C + Math.sin(i) * 30, t)} r={5} fill="#e11d48" opacity={pulse(f, 7 + i * 0.6, 9 + i * 0.6, 20)} />;
      })}
    </>);
  }}</Fx>
);

/** Massacre: três cortes vermelho-escuros em ângulos diferentes, um atrás do outro. */
export const GMassacre = () => (
  <Fx glow="#b91c1c">{(f) => (<>
    {[["M 40 90 L 216 120", 0], ["M 60 200 L 200 50", 4], ["M 30 160 L 226 150", 8]].map(([d, a], i) => (
      <g key={i}>
        <Stroke d={d as string} f={f} a={a as number} b={(a as number) + 3} color="#fee2e2" w={11} opacity={1 - p(f, (a as number) + 5, (a as number) + 10)} />
        <Stroke d={d as string} f={f} a={a as number} b={(a as number) + 3} color="#7f1d1d" w={22} opacity={0.4 * (1 - p(f, (a as number) + 5, (a as number) + 10))} />
      </g>
    ))}
    <Burst f={f} a={9} b={20} n={14} seed="gm" color="#dc2626" dist={90} r={3} />
  </>)}</Fx>
);
