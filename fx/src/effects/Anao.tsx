import { random } from "remotion";
import { bolt, Burst, C, Dizzy, Fx, lerp, p, poly, pt, pulse, Ring, Rise, Stroke } from "./kit";

/** Pele de Pedra: placas hexagonais de pedra se fecham em volta, formando uma casca. */
export const APele = () => (
  <Fx glow="#a8a29e" fadeIn={3}>{(f) => (<>
    {Array.from({ length: 8 }, (_, i) => {
      const a = (i / 8) * Math.PI * 2;
      const [x, y] = pt(a, lerp(140, 70, p(f, i, i + 8)));
      return <path key={i} d={poly(6, 22, x, y)} fill="#78716c" stroke="#d6d3d1" strokeWidth={3} opacity={pulse(f, i, i + 4, 24)} />;
    })}
    <circle cx={C} cy={C} r={92} fill="none" stroke="#e7e5e4" strokeWidth={3} opacity={pulse(f, 12, 15, 24)} />
  </>)}</Fx>
);

/** Martelo Rúnico: runas azuis acendem em círculo, o martelo cai e solta faíscas de forja. */
export const AMartelo = () => (
  <Fx glow="#38bdf8">{(f) => (<>
    {Array.from({ length: 6 }, (_, i) => {
      const [x, y] = pt((i / 6) * Math.PI * 2, 70);
      return <path key={i} d={`M ${x - 7} ${y - 9} L ${x + 7} ${y - 9} L ${x} ${y + 9} Z M ${x} ${y - 9} V ${y + 9}`} fill="none" stroke="#7dd3fc" strokeWidth={3} opacity={pulse(f, i, i + 3, 16)} />;
    })}
    <g transform={`translate(0 ${-80 + p(f, 4, 8) * 80})`} opacity={1 - p(f, 9, 12)}>
      <rect x={C - 30} y={90} width={60} height={34} rx={4} fill="#94a3b8" stroke="#e0f2fe" strokeWidth={3} />
      <rect x={C - 5} y={30} width={10} height={60} fill="#78350f" />
    </g>
    <Burst f={f} a={8} b={18} n={12} seed="am" color="#fb923c" dist={80} shape="line" r={2} />
    <Dizzy f={f} a={11} b={22} color="#7dd3fc" />
  </>)}</Fx>
);

/** Rugido da Montanha: anéis de poeira largos e pedrinhas caindo do alto. */
export const ARugido = () => (
  <Fx glow="#d6a35c">{(f) => (<>
    {[0, 3, 6].map((a) => <Ring key={a} f={f} a={a} b={a + 12} r0={20} r1={120} ry={0.5} color="#e7c79a" w={10} />)}
    {Array.from({ length: 7 }, (_, i) => (
      <path key={i} d={poly(5, 6 + random(`ar${i}`) * 5, 40 + random(`ax${i}`) * 176, lerp(-10, 210, p(f, 4 + i, 14 + i)))} fill="#a8a29e" opacity={pulse(f, 4 + i, 6 + i, 16 + i)} />
    ))}
    <Dizzy f={f} a={12} b={24} color="#fcd34d" rx={40} />
  </>)}</Fx>
);

/** Sangue de Ferro: gotas vermelho-metálicas convergem e formam um coração brilhante. */
export const ASangue = () => (
  <Fx glow="#ef4444" fadeIn={3}>{(f) => (<>
    {Array.from({ length: 10 }, (_, i) => {
      const [x, y] = pt((i / 10) * Math.PI * 2, lerp(110, 0, p(f, 0, 10)));
      return <ellipse key={i} cx={x} cy={y} rx={5} ry={7} fill="#dc2626" stroke="#e5e7eb" strokeWidth={1.5} opacity={1 - p(f, 9, 11)} />;
    })}
    <path d="M 128 170 C 60 120, 90 70, 128 100 C 166 70, 196 120, 128 170 Z" fill="#b91c1c" stroke="#e5e7eb" strokeWidth={4}
      style={{ transformOrigin: "128px 128px", scale: String(pulse(f, 9, 13, 24) * 1.1) }} />
    <Rise f={f} a={12} b={24} n={6} seed="as" color="#fecaca" shape="plus" r={2} />
  </>)}</Fx>
);

/** Golpe Sísmico: rachaduras sobem do chão, pedras saltam e uma onda de poeira se espalha. */
export const ASismico = () => (
  <Fx glow="#f59e0b">{(f) => (<>
    {Array.from({ length: 5 }, (_, i) => <Stroke key={i} d={bolt(C, 230, 30 + i * 49, 120 + (i % 2) * 40, `as${i}`, 5, 12)} f={f} a={i} b={i + 7} color="#fbbf24" w={5} />)}
    {Array.from({ length: 6 }, (_, i) => {
      const x = 50 + i * 32, h = pulse(f, 5 + i, 10 + i, 18 + i) * (50 + random(`sh${i}`) * 40);
      return <path key={i} d={poly(5, 10, x, 200 - h, i)} fill="#a16207" stroke="#fde68a" strokeWidth={2} opacity={pulse(f, 5 + i, 7 + i, 18 + i)} />;
    })}
    <Ring f={f} a={6} b={18} r0={20} r1={130} ry={0.25} cy={210} color="#fcd34d" w={12} />
  </>)}</Fx>
);
