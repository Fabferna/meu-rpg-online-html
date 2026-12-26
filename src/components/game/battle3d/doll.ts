import {
  BoxGeometry, CapsuleGeometry, ConeGeometry, CylinderGeometry, DodecahedronGeometry, Group, IcosahedronGeometry, Mesh, MeshStandardMaterial, TorusGeometry,
  type BufferGeometry, type Object3D,
} from "three";
import type { Look, Weapon } from "./looks";

// Boneco provisório feito de formas simples (não baixa nada). Olha para +Z, pés em y = 0,
// construído com ~1,8 de altura; o palco ajusta para a altura de cada personagem.

export type Move = "idle" | "attack" | "hit" | "fall";
/** Posiciona braços, pernas e cauda. `p` vai de 0 a 1 dentro do movimento. */
export type Pose = (move: Move, p: number, time: number) => void;
export type Doll = { body: Object3D; pose: Pose };

/** Momento do impacto dentro do ataque (fração): o golpe "encosta" aqui. */
export const IMPACT_AT = 0.42;

/** 0 → 1 (preparar) → 2 (golpear) → 0 (voltar). */
function swing(p: number) {
  if (p < 0.25) return p / 0.25;
  if (p < IMPACT_AT) return 1 + (p - 0.25) / (IMPACT_AT - 0.25);
  return 2 * (1 - (p - IMPACT_AT) / (1 - IMPACT_AT));
}
/** Ângulo do golpe: neutro → braço erguido → braço à frente. */
function strikeAngle(p: number, rest: number, up: number, down: number) {
  const s = swing(p);
  if (p < 0.25) return rest + (up - rest) * s;
  if (p < IMPACT_AT) return up + (down - up) * (s - 1);
  return rest + (down - rest) * (s / 2);
}
const bump = (p: number) => Math.sin(Math.PI * Math.min(1, p));

export function buildDoll(look: Look): Doll {
  const body = new Group();
  const mat = (color: string, glow = 0) => new MeshStandardMaterial({ color, roughness: 0.8, flatShading: true, emissive: glow ? color : "#000000", emissiveIntensity: glow });
  const main = mat(look.main), accent = mat(look.accent), steel = mat("#aab0bd"), wood = mat("#5a3b22"), bone = mat("#e6dcc0"), dark = mat("#1b1622");
  const eye = look.eye ? mat(look.eye, 2.2) : dark;
  const add = (parent: Object3D, geo: BufferGeometry, m: MeshStandardMaterial, x: number, y: number, z: number, sx = 1, sy = sx, sz = sx) => {
    const o = new Mesh(geo, m);
    o.position.set(x, y, z);
    o.scale.set(sx, sy, sz);
    parent.add(o);
    return o;
  };
  const pivot = (parent: Object3D, x: number, y: number, z: number) => {
    const g = new Group();
    g.position.set(x, y, z);
    parent.add(g);
    return g;
  };
  const eyes = (parent: Object3D, gap: number, y: number, z: number, s: number) => {
    for (const k of [-1, 1]) add(parent, new IcosahedronGeometry(s), eye, k * gap, y, z);
  };
  const wings = (parent: Object3D, y: number, z: number, size: number) => [-1, 1].map((k) => {
    const w = pivot(parent, k * 0.1, y, z);
    const m = add(w, new ConeGeometry(0.5, 1.5, 3), main, k * 0.6 * size, 0.25 * size, 0, size, size, 0.12 * size);
    m.rotation.z = k * -1.1;
    return w;
  });
  const b = look.bulk ?? 1;

  if (look.kind === "beast") {
    const torso = pivot(body, 0, 0.75, 0);
    add(torso, new CapsuleGeometry(0.3, 0.75, 3, 8), main, 0, 0, 0, b, b * 0.95, 1).rotation.x = Math.PI / 2;
    add(torso, new DodecahedronGeometry(0.36), accent, 0, 0.08, 0.35, b, b, 1);
    const head = pivot(torso, 0, 0.2, 0.72);
    add(head, new DodecahedronGeometry(0.25), main, 0, 0.05, 0.05, Math.sqrt(b));
    add(head, new ConeGeometry(0.15, 0.4, 6), accent, 0, -0.02, 0.32).rotation.x = Math.PI / 2;
    eyes(head, 0.12, 0.12, 0.24, 0.045);
    if (look.stinger) for (const k of [-1, 1]) add(head, new TorusGeometry(0.16, 0.06, 5, 8, 4.4), accent, k * 0.42, -0.1, 0.35).rotation.x = Math.PI / 2;
    else for (const k of [-1, 1]) add(head, new ConeGeometry(0.08, 0.24, 4), accent, k * 0.15, 0.3, -0.02);
    if (look.tusks) for (const k of [-1, 1]) add(head, new ConeGeometry(0.045, 0.26, 5), bone, k * 0.13, 0.02, 0.42).rotation.x = 0.5;
    const pairs = look.stinger ? [-0.4, -0.1, 0.2] : [-0.38, 0.38];
    const legs = pairs.flatMap((z) => [-1, 1].map((k) => {
      const l = pivot(torso, k * 0.24 * b, -0.1, z);
      if (look.stinger) l.rotation.z = k * 0.6;
      add(l, new CylinderGeometry(0.09, 0.05, 0.7, 6), accent, 0, -0.32, 0);
      return l;
    }));
    const tail = pivot(torso, 0, 0.12, -0.6);
    if (look.stinger) {
      for (let i = 0; i < 6; i++) add(tail, new DodecahedronGeometry(0.13 - i * 0.008), main, 0, Math.sin(i * 0.42) * 0.85, -Math.sin(i * 0.62) * 0.4);
      add(tail, new ConeGeometry(0.08, 0.35, 5), eye, 0, 0.78, 0.25).rotation.x = 2;
    } else add(tail, new ConeGeometry(0.11, 0.7, 5), accent, 0, 0.05, -0.3).rotation.x = -1.9;
    const wing = look.wings ? wings(torso, 0.25, 0, 0.9) : [];
    return { body, pose(move, p, t) {
      const lunge = move === "attack" ? strikeAngle(p, 0, -0.35, 0.3) : move === "hit" ? -0.3 * bump(p) : 0;
      torso.rotation.x = lunge;
      torso.position.y = 0.75 + Math.sin(t * 2.2) * 0.02 + (move === "attack" ? 0.18 * bump(p) : 0);
      head.rotation.x = move === "attack" ? strikeAngle(p, 0, -0.5, 0.5) : Math.sin(t * 1.4) * 0.07;
      legs.forEach((l, i) => { l.rotation.x = move === "attack" ? (i < legs.length / 2 ? 0.6 : -0.6) * bump(p) : 0; });
      tail.rotation.x = look.stinger && move === "attack" ? strikeAngle(p, 0, -0.3, 0.7) : Math.sin(t * 2.6) * 0.1;
      wing.forEach((w, i) => { w.rotation.z = (i ? 1 : -1) * (0.15 + Math.sin(t * 3) * 0.25); });
    } };
  }

  if (look.kind === "serpent") {
    // Corpo em "S": anéis no chão e pescoço erguido.
    const rings: Object3D[] = [];
    const N = 15;
    for (let i = 0; i < N; i++) {
      const u = i / (N - 1), g = pivot(body, 0, 0, 0);
      const up = Math.max(0, (u - 0.4) / 0.6);
      g.position.set(Math.cos(u * 9) * 0.42 * (1 - up), 0.2 + up * 1.35, Math.sin(u * 9) * 0.42 * (1 - up) - Math.sin(up * Math.PI) * 0.22);
      g.userData.base = g.position.clone();
      add(g, new DodecahedronGeometry(0.15 + 0.1 * Math.sin(Math.PI * Math.min(1, u * 1.1))), i % 2 ? main : accent, 0, 0, 0, b);
      rings.push(g);
    }
    const head = pivot(body, 0, 1.62, 0.08);
    add(head, new DodecahedronGeometry(0.24), main, 0, 0, 0, b, b * 0.8, b * 1.25);
    for (const k of [-1, 1]) {
      add(head, new ConeGeometry(0.06, 0.32, 5), accent, k * 0.16 * b, 0.2, -0.12).rotation.x = -0.6;
      add(head, new ConeGeometry(0.03, 0.18, 4), bone, k * 0.08, -0.2, 0.24 * b).rotation.x = Math.PI;
    }
    eyes(head, 0.13 * b, 0.07, 0.22 * b, 0.05);
    return { body, pose(move, p, t) {
      const reach = move === "attack" ? strikeAngle(p, 0, -0.25, 0.6) : move === "hit" ? -0.3 * bump(p) : 0;
      rings.forEach((r, i) => {
        const base = r.userData.base as { x: number; z: number };
        const up = Math.max(0, (i / (N - 1) - 0.4) / 0.6);
        r.position.x = base.x + Math.sin(t * 1.8 + i * 0.5) * 0.05;
        r.position.z = base.z + reach * up * up;
      });
      head.position.set(Math.sin(t * 1.8 + N * 0.5) * 0.06, 1.62 - Math.max(0, reach) * 0.3, 0.08 + reach);
      head.rotation.x = reach * 0.6;
    } };
  }

  const floats = look.kind === "wraith";
  const hips = pivot(body, 0, 0.85, 0);
  const chest = pivot(hips, 0, 0.05, 0);
  add(chest, new CylinderGeometry(0.29, 0.2, 0.55, 7), main, 0, 0.3, 0, b, 1, 0.75 * b);
  if (!floats) add(chest, new CylinderGeometry(0.22, 0.24, 0.1, 7), wood, 0, 0.02, 0, b, 1, 0.8 * b);
  const head = pivot(chest, 0, 0.66, 0.02);
  add(head, new DodecahedronGeometry(0.17), floats ? main : accent, 0, 0.12, 0, 1, 1.15, 1);
  eyes(head, 0.065, 0.14, 0.15, look.eye ? 0.035 : 0.022);
  if (look.hood || floats) {
    add(head, new ConeGeometry(0.25, 0.5, 7), main, 0, 0.24, -0.06).rotation.x = -0.25;
    if (look.hood) add(chest, new ConeGeometry(0.36, 1.25, 8, 1, true), main, 0, -0.25, -0.02, b, 1, 0.8 * b);
  } else if (look.hair) {
    add(head, new DodecahedronGeometry(0.18), dark.clone(), 0, 0.19, -0.05, 1.02, 0.85, 1).material.color.set(look.hair);
    if (look.longHair) add(head, new ConeGeometry(0.15, 0.5, 6), dark.clone(), 0, -0.08, -0.13).material.color.set(look.hair);
    if (look.beard) {
      const m = add(head, new ConeGeometry(0.14, 0.36, 6), dark.clone(), 0, -0.1, 0.1);
      m.material.color.set(look.hair);
      m.rotation.x = Math.PI;
    }
  } else for (const k of [-1, 1]) add(chest, new DodecahedronGeometry(0.19), accent, k * 0.33 * b, 0.6, 0, 1, 1, 0.9);
  if (look.tusks) for (const k of [-1, 1]) add(head, new ConeGeometry(0.025, 0.12, 4), bone, k * 0.07, 0.06, 0.15);
  if (look.wings) wings(chest, 0.45, -0.15, 0.8);

  const arm = (k: number) => {
    const a = pivot(chest, k * 0.33 * b, 0.52, 0);
    a.rotation.z = k * 0.16;
    add(a, new CapsuleGeometry(0.075, 0.26, 2, 6), main, 0, -0.16, 0, Math.sqrt(b));
    const fore = pivot(a, 0, -0.33, 0);
    fore.rotation.x = -0.45;
    add(fore, new CapsuleGeometry(0.062, 0.24, 2, 6), accent, 0, -0.14, 0, Math.sqrt(b));
    const hand = pivot(fore, 0, -0.32, 0);
    if (floats) for (const c of [-1, 0, 1]) add(hand, new ConeGeometry(0.03, 0.26, 4), accent, c * 0.06, -0.08, 0.02).rotation.x = Math.PI;
    else add(hand, new DodecahedronGeometry(0.075), accent, 0, 0, 0, b);
    return { a, fore, hand };
  };
  // Olhando para +Z, a mão direita do personagem fica em −X.
  const right = arm(-1), left = arm(1);
  if (look.weapon) buildWeapon(look.weapon, look.weapon === "bow" ? left.hand : right.hand, add, { steel, wood, glow: mat(look.eye ?? "#7b5cff", 1.6) });

  const legs = floats ? [] : [-1, 1].map((k) => {
    const l = pivot(hips, k * 0.13 * b, 0, 0);
    add(l, new CapsuleGeometry(0.09, 0.55, 2, 6), look.weapon || look.hair ? dark : main, 0, -0.38, 0, b, 1, b);
    add(l, new BoxGeometry(0.15, 0.12, 0.27), wood, 0, -0.79, 0.05, b, 1, b);
    return l;
  });
  const wisp = floats ? add(hips, new ConeGeometry(0.27, 1, 7), main, 0, -0.35, 0, b, 1, 0.8 * b) : null;
  if (wisp) wisp.rotation.x = Math.PI;

  return { body, pose(move, p, t) {
    const breathe = Math.sin(t * 2);
    const s = move === "attack" ? swing(p) : 0, h = move === "hit" ? bump(p) : 0;
    hips.position.y = 0.85 + (floats ? 0.12 + Math.sin(t * 1.7) * 0.06 : breathe * 0.008);
    chest.rotation.x = move === "attack" ? strikeAngle(p, 0, -0.15, 0.3) : -0.35 * h;
    chest.rotation.y = move === "attack" ? strikeAngle(p, 0, -0.5, 0.45) : 0;
    head.rotation.x = -0.3 * h;
    const rest = floats ? -0.9 : -0.1;
    right.a.rotation.x = move === "attack" ? strikeAngle(p, rest, -2.7, -0.75) : rest + breathe * 0.05 + 0.5 * h;
    left.a.rotation.x = move === "attack" ? (floats ? strikeAngle(p, rest, -2.4, -0.7) : rest - 0.35 * s) : rest - breathe * 0.05 + 0.5 * h;
    legs.forEach((l, i) => { l.rotation.x = (i ? -0.3 : 0.25) * s; });
    if (wisp) wisp.rotation.z = Math.sin(t * 2.3) * 0.12;
  } };
}

type Add = (parent: Object3D, geo: BufferGeometry, m: MeshStandardMaterial, x: number, y: number, z: number, sx?: number, sy?: number, sz?: number) => Mesh<BufferGeometry, MeshStandardMaterial>;

/** A arma aponta para a frente (+Z) quando o antebraço está dobrado. */
function buildWeapon(w: Weapon, hand: Object3D, add: Add, m: { steel: MeshStandardMaterial; wood: MeshStandardMaterial; glow: MeshStandardMaterial }) {
  const g = new Group();
  g.rotation.x = Math.PI / 2 - 0.35;
  hand.add(g);
  if (w === "sword" || w === "dagger") {
    const len = w === "sword" ? 0.85 : 0.4;
    add(g, new BoxGeometry(0.07, len, 0.025), m.steel, 0, 0.1 + len / 2, 0);
    add(g, new BoxGeometry(0.24, 0.05, 0.06), m.wood, 0, 0.09, 0);
    add(g, new CylinderGeometry(0.025, 0.025, 0.2, 5), m.wood, 0, -0.02, 0);
  } else if (w === "bow") {
    add(g, new TorusGeometry(0.48, 0.025, 5, 14, Math.PI), m.wood, 0, 0, 0).rotation.set(Math.PI / 2, Math.PI / 2, 0);
  } else {
    add(g, new CylinderGeometry(0.03, 0.03, w === "staff" ? 1.4 : 0.85, 6), m.wood, 0, 0.25, 0);
    if (w === "staff") add(g, new IcosahedronGeometry(0.1), m.glow, 0, 1.02, 0);
    if (w === "hammer") add(g, new BoxGeometry(0.4, 0.22, 0.22), m.steel, 0, 0.68, 0);
    if (w === "axe") add(g, new CylinderGeometry(0.24, 0.24, 0.04, 10, 1, false, 0, Math.PI), m.steel, 0.02, 0.58, 0).rotation.x = Math.PI / 2;
  }
}
