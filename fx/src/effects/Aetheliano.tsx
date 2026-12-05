import { random } from "remotion";
import { bolt, Burst, C, Fx, lerp, p, poly, pt, pulse, Ring, Rise, star, Stroke } from "./kit";

/** Canalização de Magia: um feixe azul-violeta contínuo atravessa o alvo, com núcleo cintilante. */
export const TCanalizar = () => (
  <Fx glow="#818cf8">{(f) => (<>
    <rect x={-20} y={C - 14} width={lerp(0, 170, p(f, 0, 5))} height={28} rx={14} fill="#a5b4fc" opacity={0.5 * (1 - p(f, 12, 18))} />
    <rect x={-20} y={C - 5} width={lerp(0, 170, p(f, 0, 5))} height={10} rx={5} fill="#eef2ff" opacity={1 - p(f, 12, 18)} />
    <circle cx={C + 20} cy={C} r={18 + Math.sin(f) * 5} fill="#eef2ff" opacity={pulse(f, 4, 7, 18)} />
    <Burst f={f} a={5} b={18} n={12} seed="tc" color="#c7d2fe" dist={70} shape="line" r={2} cx={C + 20} />
  </>)}</Fx>
);

/** Manifestação Etérea: uma barreira hexagonal translúcida aparece e partículas flutuam. */
export const TEterea = () => (
  <Fx glow="#67e8f9" fadeIn={3}>{(f) => (<>
    <path d={poly(6, 96, C, C, Math.PI / 6)} fill="#cffafe" fillOpacity={0.12} stroke="#a5f3fc" strokeWidth={4}
      style={{ transformOrigin: "128px 128px", scale: String(lerp(0.4, 1, p(f, 0, 8))) }} opacity={pulse(f, 0, 6, 24)} />
    <path d={poly(6, 70, C, C, 0)} fill="none" stroke="#e0f2fe" strokeWidth={2} strokeDasharray="4 8"
      style={{ transformOrigin: "128px 128px", rotate: `${f * 4}deg` }} opacity={pulse(f, 4, 10, 24)} />
    <Rise f={f} a={4} b={24} n={10} seed="te" color="#a5f3fc" shape="ring" r={3} />
  </>)}</Fx>
);

/** Maldição Arcana: um selo escuro gira sob o alvo e fumaça violeta-verde sobe. */
export const TMaldicao = () => (
  <Fx glow="#a21caf">{(f) => (<>
    <g transform={`translate(0 ${190 * 0.65}) scale(1 0.35)`} opacity={pulse(f, 0, 5, 22)}>
      <g transform={`rotate(${f * 5} ${C} 190)`}>
        <circle cx={C} cy={190} r={80} fill="none" stroke="#d946ef" strokeWidth={4} />
        <path d={star(5, 76, 30, C, 190)} fill="none" stroke="#f0abfc" strokeWidth={3} />
      </g>
    </g>
    <ellipse cx={C} cy={110} rx={34} ry={16} fill="none" stroke="#f5d0fe" strokeWidth={4} opacity={pulse(f, 4, 9, 18)} />
    <circle cx={C} cy={110} r={8} fill="#4ade80" opacity={pulse(f, 5, 9, 18)} />
    {Array.from({ length: 7 }, (_, i) => (
      <Stroke key={i} d={`M ${60 + i * 22} 200 q ${random(`tm${i}`) * 30 - 15} -40 0 -80 t 0 -60`} f={f} a={4 + i} b={14 + i}
        color={i % 2 ? "#86198f" : "#4d7c0f"} w={5} opacity={pulse(f, 4 + i, 10 + i, 22)} />
    ))}
  </>)}</Fx>
);

/** Explosão Primordial: núcleo branco que explode em anéis de várias cores e raios. */
export const TPrimordial = () => (
  <Fx glow="#f0abfc">{(f) => (<>
    <circle cx={C} cy={C} r={lerp(4, 50, p(f, 0, 5))} fill="#ffffff" opacity={pulse(f, 0, 4, 10)} />
    {["#f0abfc", "#93c5fd", "#fde68a", "#86efac"].map((c, i) => <Ring key={c} f={f} a={3 + i * 2} b={14 + i * 2} r0={20} r1={125 - i * 10} color={c} w={8} />)}
    {Array.from({ length: 8 }, (_, i) => {
      const [x, y] = pt((i / 8) * Math.PI * 2 + 0.3, 115);
      return <Stroke key={i} d={bolt(C, C, x, y, `tp${i}`, 4, 10)} f={f} a={4} b={9} color="#ffffff" w={3} opacity={pulse(f, 4, 7, 13)} />;
    })}
    <Burst f={f} a={4} b={18} n={16} seed="tpb" color="#fef9c3" dist={120} r={3} />
  </>)}</Fx>
);
