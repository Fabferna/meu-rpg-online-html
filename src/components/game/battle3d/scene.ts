import {
  ACESFilmicToneMapping, CircleGeometry, Color, DirectionalLight, Group, HemisphereLight, Mesh, MeshBasicMaterial, MeshStandardMaterial, PerspectiveCamera, RingGeometry, Scene, Texture, Vector3, WebGLRenderer,
  type AnimationAction, type Material, type Object3D,
} from "three";
import { buildDoll, IMPACT_AT, type Doll, type Move } from "./doll";
import type { Fighter3D } from "./looks";
import type { Model } from "./glb";
import { ATTACK_MS, type Side, type StageControls } from "./controls";

// Palco 3D da batalha. Só visual: recebe ordens (atacar, golpe, cair) de useBattleFx, que lê o resultado do servidor.

const DUR: Record<Exclude<Move, "idle">, number> = { attack: ATTACK_MS / 1000, hit: 0.45, fall: 0.9 };
const X = 1.15;
const ease = (p: number) => 1 - (1 - p) ** 3;

class Actor {
  readonly root = new Group();
  private readonly turn = new Group();
  private readonly tilt = new Group();
  private readonly shadow: Mesh<CircleGeometry, MeshBasicMaterial>;
  private readonly skins: { m: MeshStandardMaterial; color: Color; power: number }[] = [];
  private move: Move = "idle";
  private at = 0;
  private k = 1;
  private current?: AnimationAction;

  constructor(private readonly side: Side, private readonly spec: Fighter3D, private readonly doll: Doll | null, private readonly model: Model | null) {
    const dir = side === "player" ? 1 : -1;
    this.root.position.x = -X * dir;
    this.turn.rotation.y = dir * 1.0; // de frente para o rival, virado um pouco para a câmera
    this.shadow = new Mesh(new CircleGeometry(0.55, 24), new MeshBasicMaterial({ color: "#000000", transparent: true, opacity: 0.45, depthWrite: false }));
    this.shadow.rotation.x = -Math.PI / 2;
    this.shadow.position.y = 0.012;
    this.root.add(this.turn, this.shadow);
    this.turn.add(this.tilt);
    const body = (doll ?? model)!.body;
    this.tilt.add(body);
    body.traverse((o) => {
      if (!(o instanceof Mesh)) return;
      for (const m of Array.isArray(o.material) ? o.material : [o.material]) {
        if (m instanceof MeshStandardMaterial && !this.skins.some((s) => s.m === m)) this.skins.push({ m, color: m.emissive.clone(), power: m.emissiveIntensity });
      }
    });
    this.clip("idle");
  }

  play(move: Move, k: number) {
    if (this.move === "fall") return;
    this.move = move;
    this.at = 0;
    this.k = k;
    this.clip(move);
  }

  /** Sem animação: parado, ou já caído. */
  freeze() {
    if (this.move === "fall") this.at = DUR.fall;
    else { this.move = "idle"; this.clip("idle"); }
    this.update(0, 0);
    if (this.move === "fall" && this.current && this.model?.actions.fall === this.current) { this.current.time = this.current.getClip().duration; this.model.mixer.update(0); }
  }

  private clip(move: Move) {
    const next = this.model?.actions[move];
    if (!next) return;
    next.reset();
    if (move !== "idle") next.setDuration((move === "fall" ? 1.4 : DUR[move]) * this.k);
    if (this.current && this.current !== next) next.crossFadeFrom(this.current, 0.12, false);
    next.play();
    this.current = next;
  }

  update(dt: number, time: number) {
    if (this.move !== "idle") {
      this.at += dt / this.k;
      if (this.move !== "fall" && this.at >= DUR[this.move]) { this.move = "idle"; this.clip("idle"); }
    }
    const p = this.move === "idle" ? 0 : Math.min(1, this.at / DUR[this.move]);
    const dir = this.side === "player" ? 1 : -1;
    // Investida: recua um pouco, avança até o impacto e volta.
    let x = 0, lean = 0, roll = 0, squash = 1;
    if (this.move === "attack") {
      x = p < 0.2 ? -0.12 * (p / 0.2) : p < IMPACT_AT ? -0.12 + 0.97 * ease((p - 0.2) / (IMPACT_AT - 0.2)) : 0.85 * (1 - ease((p - IMPACT_AT) / (1 - IMPACT_AT)));
      if (this.model && !this.model.actions.attack) lean = 0.35 * Math.sin(Math.PI * p);
    } else if (this.move === "hit") {
      x = -0.22 * Math.sin(Math.PI * p);
      if (this.model && !this.model.actions.hit) lean = -0.3 * Math.sin(Math.PI * p);
    } else if (this.move === "fall" && !this.model?.actions.fall) {
      const e = p * p * (3 - 2 * p), kind = this.spec.look.kind;
      if (kind === "humanoid") { lean = e * 1.5; x = -0.3 * e; }
      else if (kind === "beast") roll = e * 1.45;
      else squash = 1 - 0.82 * e; // sombras e serpentes se desfazem no chão
    }
    this.root.position.x = dir * (-X + x);
    this.tilt.rotation.set(lean, 0, roll);
    this.tilt.position.y = this.move === "fall" ? 0.12 * p : 0;
    this.tilt.scale.set(1 + (1 - squash) * 0.35, squash, 1 + (1 - squash) * 0.35);
    // Clarão vermelho ao levar golpe.
    const flash = this.move === "hit" ? Math.max(0, 1 - p * 2.2) : 0;
    for (const s of this.skins) {
      s.m.emissive.copy(s.color).lerp(RED, flash);
      s.m.emissiveIntensity = s.power + (0.5 - s.power) * flash;
    }
    this.doll?.pose(this.move, p, time);
    this.model?.mixer.update(dt);
  }
}
const RED = new Color("#ff2a3c");

export async function createStage(host: HTMLElement, fighters: Record<Side, Fighter3D>, still: boolean, onLost: () => void): Promise<StageControls> {
  // Se o aparelho não tem WebGL2, o construtor lança erro e a tela volta para o 2D.
  const renderer = new WebGLRenderer({ antialias: true, alpha: true });
  const scene = new Scene();
  const canvas = renderer.domElement;
  let raf = 0, ratio = Math.min(window.devicePixelRatio || 1, 2), frozen = still, visible = true, dead = false;
  const lost = (e: Event) => { e.preventDefault(); onLost(); };
  canvas.addEventListener("webglcontextlost", lost);
  const observers: { disconnect(): void }[] = [];

  function dispose() {
    if (dead) return;
    dead = true;
    cancelAnimationFrame(raf);
    observers.forEach((o) => o.disconnect());
    canvas.removeEventListener("webglcontextlost", lost);
    release(scene);
    renderer.dispose();
    renderer.forceContextLoss(); // celulares limitam quantos contextos 3D ficam abertos
    canvas.remove();
  }

  try {
    renderer.toneMapping = ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.25;
    renderer.setPixelRatio(ratio);
    const camera = new PerspectiveCamera(30, 1, 0.1, 50);

    scene.add(new HemisphereLight("#cdbdf2", "#2a1f1a", 1.7));
    const key = new DirectionalLight("#ffe2ae", 2.6);
    key.position.set(2, 5, 5);
    const rim = new DirectionalLight("#7b5cff", 3);
    rim.position.set(-2, 3, -5);
    scene.add(key, rim);

    const floor = new Mesh(new CircleGeometry(2.45, 48), new MeshStandardMaterial({ color: "#120e1a", roughness: 1, transparent: true, opacity: 0.85 }));
    floor.rotation.x = -Math.PI / 2;
    const ring = new Mesh(new RingGeometry(2.38, 2.42, 96), new MeshBasicMaterial({ color: "#9c7a35" }));
    ring.rotation.x = -Math.PI / 2;
    ring.position.y = 0.006;
    scene.add(floor, ring);

    const build = async (side: Side) => {
      const spec = fighters[side];
      const glb = spec.url ? await import("./glb") : null;
      const model = glb && spec.url ? await glb.loadModel(spec.url) : null;
      const doll = model ? null : buildDoll(spec.look);
      if (model) {
        // Mede na pose "parado" (a pose de origem costuma ser em T, mais larga).
        if (model.actions.idle) { model.actions.idle.play(); model.mixer.update(0); }
        glb!.fit(model.body, spec.look.height);
      } else doll!.body.scale.setScalar(spec.look.height / 1.8);
      const actor = new Actor(side, spec, doll, model);
      scene.add(actor.root);
      return actor;
    };
    const [player, enemy] = await Promise.all([build("player"), build("enemy")]);
    const actors: Record<Side, Actor> = { player, enemy };

    const draw = () => renderer.render(scene, camera);
    const resize = () => {
      const w = host.clientWidth, h = host.clientHeight;
      if (!w || !h) return;
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      // Afasta a câmera até caber a arena na largura e o maior monstro na altura.
      const tan = Math.tan((camera.fov * Math.PI) / 360);
      const dist = Math.max(2.05 / (tan * camera.aspect), 1.55 / tan) + 0.6;
      camera.position.set(0, 1.15 + dist * 0.16, dist);
      camera.lookAt(0, 1.02, 0);
      camera.updateProjectionMatrix();
      camera.updateMatrixWorld();
      // Os efeitos 2D ficam no centro de cada metade; desloca-os até onde o personagem aparece.
      const px = ((new Vector3(-X, 1, 0).project(camera).x + 1) / 2 - 0.25) * w;
      host.parentElement?.style.setProperty("--fighter-shift", `${Math.round(px)}px`);
      draw();
    };
    const still3d = () => { player.freeze(); enemy.freeze(); draw(); };

    let time = 0, slow = 0, frames = 0, last = 0;
    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      const raw = (now - last) / 1000;
      last = now;
      const dt = Math.min(Math.max(raw, 0), 0.1);
      time += dt;
      player.update(dt, time);
      enemy.update(dt, time + 1.3);
      draw();
      // Aparelho lento: desenha em resolução menor (uma vez).
      if (ratio > 1 && ++frames <= 60) {
        if (raw > 0.04) slow++;
        if (slow > 30) { ratio = 1; renderer.setPixelRatio(1); resize(); }
      }
    };
    const run = () => {
      cancelAnimationFrame(raf);
      raf = 0;
      if (dead) return;
      if (frozen) still3d();
      else if (visible) { last = performance.now(); raf = requestAnimationFrame(loop); }
    };

    canvas.className = "absolute inset-0 h-full w-full";
    canvas.setAttribute("aria-hidden", "true");
    host.appendChild(canvas);
    player.update(0, 0);
    enemy.update(0, 1.3);
    resize();
    const ro = new ResizeObserver(resize);
    ro.observe(host);
    const io = new IntersectionObserver(([e]) => { visible = e.isIntersecting; run(); });
    io.observe(host);
    observers.push(ro, io);
    run();

    return {
      attack: (side, k) => { if (!frozen) actors[side].play("attack", k); },
      hit: (side, k) => { if (!frozen) actors[side].play("hit", k); },
      fall: (side, k) => { actors[side].play("fall", k); if (frozen) still3d(); },
      setStill: (v) => { if (v !== frozen) { frozen = v; run(); } },
      dispose,
    };
  } catch (e) {
    dispose();
    throw e;
  }
}

function release(root: Object3D) {
  root.traverse((o) => {
    if (!(o instanceof Mesh)) return;
    o.geometry.dispose();
    for (const m of (Array.isArray(o.material) ? o.material : [o.material]) as Material[]) {
      for (const v of Object.values(m)) if (v instanceof Texture) v.dispose();
      m.dispose();
    }
  });
}
