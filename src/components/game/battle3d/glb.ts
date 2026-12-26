import { AnimationMixer, Box3, LoopOnce, LoopRepeat, MeshStandardMaterial, Mesh, TextureLoader, Vector3, type AnimationAction, type AnimationClip, type Object3D } from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import type { Move } from "./doll";

// Só é baixado quando existe algum GLB em public/models.

// Nomes de animação aceitos (o Meshy exporta em inglês e com prefixos/sufixos próprios).
const CLIP: Record<Move, RegExp> = {
  fall: /fall|die|death|dead|dying|cair|morr|knock.?down/i,
  hit: /hit|hurt|react|damage|golpe|impact/i,
  attack: /attack|atacar|slash|punch|swing|strike|bite|thrust|combo/i,
  idle: /idle|parado|stand|breath/i,
};

export type Model = { body: Object3D; mixer: AnimationMixer; actions: Partial<Record<Move, AnimationAction>> };

export async function loadModel(url: string): Promise<Model> {
  const loader = new GLTFLoader();
  // Texturas por <img> em vez de fetch(blob:): assim a Content-Security-Policy não precisa mudar.
  loader.register((parser) => {
    parser.textureLoader = new TextureLoader(parser.options.manager);
    return { name: "aethelgard-csp-textures" };
  });
  const gltf = await loader.loadAsync(url);
  const body = gltf.scene;
  body.traverse((o) => {
    if (!(o instanceof Mesh)) return;
    o.frustumCulled = false; // a animação pode sair da caixa original
    for (const m of Array.isArray(o.material) ? o.material : [o.material]) {
      // Sem mapa de ambiente, metal puro fica preto.
      if (m instanceof MeshStandardMaterial) m.metalness = Math.min(m.metalness, 0.35);
    }
  });
  const mixer = new AnimationMixer(body);
  const actions: Model["actions"] = {};
  const left = [...gltf.animations];
  for (const move of ["fall", "hit", "attack", "idle"] as Move[]) {
    const i = left.findIndex((c) => CLIP[move].test(c.name));
    if (i < 0) continue;
    const [clip] = left.splice(i, 1);
    const a = mixer.clipAction(inPlace(clip));
    a.setLoop(move === "idle" ? LoopRepeat : LoopOnce, Infinity);
    a.clampWhenFinished = move === "fall";
    actions[move] = a;
  }
  return { body, mixer, actions };
}

/** Tira o deslocamento horizontal do quadril: quem move o personagem no palco é a cena. */
function inPlace(clip: AnimationClip): AnimationClip {
  for (const t of clip.tracks) {
    if (!/hips?\.position$|root\.position$/i.test(t.name)) continue;
    for (let i = 3; i < t.values.length; i += 3) { t.values[i] = t.values[0]; t.values[i + 2] = t.values[2]; }
  }
  return clip;
}

/** Coloca os pés em y = 0, centraliza e ajusta a altura. */
export function fit(body: Object3D, height: number) {
  body.updateMatrixWorld(true);
  const box = new Box3().setFromObject(body);
  const size = box.getSize(new Vector3()), c = box.getCenter(new Vector3());
  if (!Number.isFinite(size.y) || size.y <= 0) throw new Error("modelo vazio");
  // Bichos compridos: limita também a largura para caber na metade do palco.
  const k = Math.min(height / size.y, 2.2 / Math.max(size.x, size.z));
  body.scale.multiplyScalar(k);
  body.position.set(body.position.x - c.x * k, body.position.y - box.min.y * k, body.position.z - c.z * k);
}
