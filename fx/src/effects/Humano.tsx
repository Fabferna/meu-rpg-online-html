import { bolt, Burst, C, Dizzy, Fx, p, pulse, Ring, Rise, star, Stroke } from "./kit";

/** Ataque Adaptável: mira que se fecha sobre o alvo e uma estocada reta e precisa. */
export const HAdaptavel = () => (
  <Fx glow="#38bdf8">{(f) => (<>
    <g opacity={pulse(f, 0, 2, 9)} style={{ transformOrigin: "128px 128px", scale: String(1.6 - p(f, 0, 6) * 0.8), rotate: `${p(f, 0, 6) * 45}deg` }}>
      <circle cx={C} cy={C} r={40} fill="none" stroke="#e0f2fe" strokeWidth={3} />
      {[0, 90, 180, 270].map((r) => <line key={r} x1={C} y1={C - 58} x2={C} y2={C - 30} stroke="#e0f2fe" strokeWidth={4} transform={`rotate(${r} ${C} ${C})`} />)}
    </g>
    <Stroke d="M 20 128 L 150 128" f={f} a={6} b={9} color="#ffffff" w={7} opacity={1 - p(f, 10, 15)} />
    <path d={star(4, 36, 7)} fill="#bae6fd" style={{ transformOrigin: "128px 128px", scale: String(pulse(f, 8, 10, 15)) }} />
    <Burst f={f} a={8} b={16} n={8} seed="ha" color="#e0f2fe" dist={60} shape="line" r={2} />
  </>)}</Fx>
);

/** Golpe Demolidor: uma pancada vertical pesada, poeira no chão e estrelas de atordoamento. */
export const HDemolidor = () => (
  <Fx glow="#f59e0b">{(f) => (<>
    <rect x={C - 16} y={20 + p(f, 0, 5) * 70} width={32} height={60} rx={6} fill="#fde68a" opacity={1 - p(f, 6, 9)} />
    <Ring f={f} a={5} b={14} r0={10} r1={100} ry={0.28} cy={170} color="#fcd34d" w={8} />
    <Burst f={f} a={5} b={14} n={10} seed="hd" color="#d6a35c" dist={80} cy={170} spread={Math.PI} angle={-Math.PI / 2} r={4} />
    <Dizzy f={f} a={9} b={22} color="#fde047" />
  </>)}</Fx>
);

/** Estandarte Inspirador: um estandarte sobe e tremula; uma cúpula dourada protege. */
export const HEstandarte = () => (
  <Fx glow="#facc15" fadeIn={3}>{(f) => {
    const up = p(f, 0, 8);
    const wave = Math.sin(f * 0.6) * 8;
    return (<>
      <path d="M 40 200 A 88 88 0 0 1 216 200" fill="#fef08a" opacity={pulse(f, 6, 12, 22) * 0.25} stroke="#fde68a" strokeWidth={3} />
      <g transform={`translate(0 ${(1 - up) * 90})`}>
        <rect x={C - 3} y={50} width={6} height={150} fill="#a16207" />
        <path d={`M ${C + 3} 56 Q ${C + 40} ${62 + wave} ${C + 70} 56 L ${C + 70} 116 Q ${C + 40} ${122 + wave} ${C + 3} 116 Z`} fill="#dc2626" stroke="#fcd34d" strokeWidth={3} />
        <path d={star(5, 14, 6, C + 36, 86)} fill="#fcd34d" />
      </g>
      <Rise f={f} a={8} b={22} n={8} seed="he" color="#fde68a" shape="plus" r={2} />
    </>);
  }}</Fx>
);

/** Voz de Comando: ondas de comando em ">" que atravessam o alvo e o deixam tonto. */
export const HComando = () => (
  <Fx glow="#60a5fa">{(f) => (<>
    {[0, 1, 2, 3].map((i) => {
      const x = 20 + p(f, i * 2, i * 2 + 10) * 140;
      return <path key={i} d={`M ${x} 80 L ${x + 30} 128 L ${x} 176`} fill="none" stroke="#bfdbfe" strokeWidth={6} strokeLinecap="round" strokeLinejoin="round" opacity={pulse(f, i * 2, i * 2 + 3, i * 2 + 12)} />;
    })}
    <Dizzy f={f} a={10} b={24} color="#93c5fd" n={4} />
  </>)}</Fx>
);

/** Lâmina do Campeão: uma grande espada dourada desce sobre o alvo; a vida volta em fios vermelhos. */
export const HCampeao = () => (
  <Fx glow="#fbbf24">{(f) => {
    const y = -60 + p(f, 0, 6) * 140;
    return (<>
      <g opacity={1 - p(f, 9, 13)} transform={`translate(0 ${y})`}>
        <path d={`M ${C} 150 L ${C - 10} 40 L ${C} 10 L ${C + 10} 40 Z`} fill="#fef3c7" stroke="#f59e0b" strokeWidth={2} />
        <rect x={C - 26} y={36} width={52} height={7} rx={3} fill="#b45309" />
        <rect x={C - 4} y={0} width={8} height={36} fill="#78350f" transform="translate(0 -36)" />
      </g>
      <Ring f={f} a={6} b={14} r0={10} r1={90} color="#fde68a" w={6} />
      {Array.from({ length: 5 }, (_, i) => <Stroke key={i} d={bolt(C, C, 10, 60 + i * 30, `hc${i}`, 4, 10)} f={f} a={10 + i} b={18 + i} color="#f87171" w={3} opacity={pulse(f, 10 + i, 14 + i, 24)} />)}
    </>);
  }}</Fx>
);
