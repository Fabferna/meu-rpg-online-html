import { random } from "remotion";
import { Burst, C, Dizzy, Fx, lerp, p, poly, pt, pulse, Ring, Rise, star, Stroke } from "./kit";

/** Defender: um escudo azul surge e pulsa. */
export const Defend = () => (
  <Fx glow="#60a5fa" fadeIn={3}>{(f) => (<>
    <path d="M 128 40 L 196 66 Q 196 160 128 210 Q 60 160 60 66 Z" fill="#1e3a8a" fillOpacity={0.35} stroke="#bfdbfe" strokeWidth={6}
      style={{ transformOrigin: "128px 128px", scale: String(lerp(0.5, 1, p(f, 0, 6)) + pulse(f, 6, 9, 13) * 0.08) }} opacity={pulse(f, 0, 4, 18)} />
    <Ring f={f} a={6} b={16} r0={60} r1={110} color="#93c5fd" w={4} />
  </>)}</Fx>
);

/** Esquiva: o alvo some num borrão, com linhas de velocidade e um vulto ao lado. */
export const Dodge = () => (
  <Fx glow="#e2e8f0">{(f) => (<>
    {Array.from({ length: 6 }, (_, i) => {
      const y = 60 + i * 26, x = 40 + random(`dg${i}`) * 60;
      return <line key={i} x1={x + p(f, i * 0.5, 8) * 40} y1={y} x2={x + 70 + p(f, i * 0.5, 8) * 60} y2={y} stroke="#f1f5f9" strokeWidth={4} strokeLinecap="round" opacity={pulse(f, i * 0.5, 3, 12)} />;
    })}
    <ellipse cx={lerp(C, C + 50, p(f, 0, 8))} cy={C} rx={22} ry={56} fill="#e2e8f0" opacity={pulse(f, 0, 3, 12) * 0.3} />
  </>)}</Fx>
);

/** Veneno (por turno): bolhas verdes que estouram e escorrem. */
export const Poison = () => (
  <Fx glow="#84cc16">{(f) => (<>
    {Array.from({ length: 7 }, (_, i) => {
      const a = random(`po${i}`) * 8, x = 70 + random(`px${i}`) * 116, y = 110 + random(`py${i}`) * 70;
      return (<g key={i}>
        <circle cx={x} cy={y - p(f, a, a + 8) * 20} r={lerp(3, 12, p(f, a, a + 6))} fill="none" stroke="#bef264" strokeWidth={3} opacity={pulse(f, a, a + 5, a + 8)} />
        <Burst f={f} a={a + 7} b={a + 12} n={4} seed={`pb${i}`} color="#a3e635" dist={16} cx={x} cy={y - 20} r={2} />
      </g>);
    })}
  </>)}</Fx>
);

/** Atordoado (perde o turno): estrelas amarelas girando sobre a cabeça. */
export const Stun = () => (
  <Fx glow="#fde047" fadeIn={3}>{(f) => (<>
    <ellipse cx={C} cy={70} rx={50} ry={14} fill="none" stroke="#fef9c3" strokeWidth={2} opacity={pulse(f, 0, 4, 22) * 0.7} />
    <Dizzy f={f} a={0} b={24} color="#fde047" n={4} rx={50} />
  </>)}</Fx>
);

/** Derrota: o lutador vira pó que sobe, com um anel apagando. */
export const KO = () => (
  <Fx glow="#94a3b8" fadeIn={4}>{(f) => (<>
    <Ring f={f} a={0} b={14} r0={30} r1={110} color="#cbd5e1" w={5} />
    <Rise f={f} a={2} b={28} n={18} seed="ko" color="#e2e8f0" r={3} y0={210} y1={30} x0={50} x1={206} />
  </>)}</Fx>
);

/** Subiu de nível: pilar dourado, setas subindo e brilho. */
export const LevelUp = () => (
  <Fx glow="#facc15" fadeIn={3}>{(f) => (<>
    <rect x={C - 34} y={lerp(240, 10, p(f, 0, 10))} width={68} height={240} rx={34} fill="#fde68a" opacity={0.35 * pulse(f, 0, 8, 30)} />
    {[0, 1, 2].map((i) => {
      const y = lerp(220, 40, p(f, i * 4, i * 4 + 14));
      return <path key={i} d={`M ${C - 30} ${y + 24} L ${C} ${y} L ${C + 30} ${y + 24}`} fill="none" stroke="#fef08a" strokeWidth={8} strokeLinecap="round" strokeLinejoin="round" opacity={pulse(f, i * 4, i * 4 + 4, i * 4 + 14)} />;
    })}
    <path d={star(4, 50, 10)} fill="#fffbeb" style={{ transformOrigin: "128px 128px", scale: String(pulse(f, 14, 18, 26)), rotate: `${f * 4}deg` }} />
    <Burst f={f} a={14} b={28} n={14} seed="lu" color="#fde047" dist={110} shape="diamond" r={3} />
  </>)}</Fx>
);

/** Golpe de habilidade genérico (PvP e chefes, onde o servidor não diz qual poder foi): estrela de energia dourada. */
export const SkillStrike = () => (
  <Fx glow="#c084fc">{(f) => (<>
    <path d={star(6, 70, 20)} fill="#faf5ff" style={{ transformOrigin: "128px 128px", scale: String(pulse(f, 0, 5, 14)), rotate: `${f * 8}deg` }} />
    <Ring f={f} a={2} b={12} r0={20} r1={100} color="#e9d5ff" w={6} />
    <Burst f={f} a={3} b={14} n={10} seed="ss" color="#fde68a" dist={90} shape="line" r={3} />
  </>)}</Fx>
);

/** Pets ─────────────────────────────────────────────────────────────── */

/** Lobo (Mordida Espiritual): presas azul-espectrais mordem. */
export const PetLobo = () => (
  <Fx glow="#38bdf8">{(f) => {
    const c = p(f, 0, 5) * 34;
    return (<>
      {[-1, 1].map((s) => (
        <path key={s} d={`M 74 ${C + s * (70 - c)} Q 128 ${C + s * (40 - c)} 182 ${C + s * (70 - c)} M 96 ${C + s * (58 - c)} l 8 ${-s * 26} l 8 ${s * 22} M 144 ${C + s * (58 - c)} l 8 ${-s * 22} l 8 ${s * 26}`}
          fill="none" stroke="#bae6fd" strokeWidth={5} strokeLinecap="round" strokeLinejoin="round" opacity={1 - p(f, 8, 13)} />
      ))}
      <Burst f={f} a={5} b={14} n={8} seed="pl" color="#7dd3fc" dist={60} r={3} />
    </>);
  }}</Fx>
);

/** Coruja (Olhar Arcano): um olho arcano se abre e dispara um raio violeta. */
export const PetCoruja = () => (
  <Fx glow="#a78bfa">{(f) => (<>
    <path d={`M 70 128 Q 128 ${128 - 40 * p(f, 0, 5)} 186 128 Q 128 ${128 + 40 * p(f, 0, 5)} 70 128 Z`} fill="#1e1b4b" stroke="#c4b5fd" strokeWidth={4} opacity={1 - p(f, 11, 15)} />
    <circle cx={C} cy={C} r={14 * p(f, 3, 6)} fill="#ddd6fe" opacity={1 - p(f, 11, 15)} />
    <Stroke d="M 128 128 L 128 230" f={f} a={6} b={9} color="#ede9fe" w={6} opacity={1 - p(f, 11, 15)} />
    <Ring f={f} a={7} b={16} r0={10} r1={50} ry={0.3} cy={225} color="#c4b5fd" w={4} />
  </>)}</Fx>
);

/** Tartaruga (Bênção de Cristal): cristais azul-turquesa brotam em volta e brilham. */
export const PetTartaruga = () => (
  <Fx glow="#2dd4bf" fadeIn={3}>{(f) => (<>
    {Array.from({ length: 6 }, (_, i) => {
      const [x] = pt(Math.PI + (i / 5) * Math.PI, 80);
      const h = 30 + (i % 2) * 20, g = p(f, i, i + 6);
      return <path key={i} d={`M ${x - 10} 200 L ${x} ${200 - h * g} L ${x + 10} 200 Z`} fill="#99f6e4" stroke="#ccfbf1" strokeWidth={2} opacity={pulse(f, i, i + 4, 22)} />;
    })}
    <Rise f={f} a={8} b={24} n={6} seed="pt" color="#ccfbf1" shape="plus" r={2} />
    <path d={poly(6, 24)} fill="none" stroke="#5eead4" strokeWidth={3} style={{ transformOrigin: "128px 128px", scale: String(pulse(f, 8, 13, 22) * 1.4) }} />
  </>)}</Fx>
);

/** Fênix (Chama Renascida): redemoinho de chamas que queima e devolve uma brasa. */
export const PetFenix = () => (
  <Fx glow="#f97316">{(f) => (<>
    {Array.from({ length: 3 }, (_, i) => (
      <Stroke key={i} d={`M 128 210 C ${40 + i * 30} 170, ${210 - i * 20} 120, 128 ${110 - i * 20} S ${80} 60, ${140} 40`} f={f} a={i * 2} b={i * 2 + 9}
        color={["#fde047", "#fb923c", "#ef4444"][i]} w={8 - i * 2} opacity={pulse(f, i * 2, i * 2 + 6, 18)} />
    ))}
    <Burst f={f} a={8} b={18} n={10} seed="pf" color="#fdba74" dist={70} r={3} />
  </>)}</Fx>
);
