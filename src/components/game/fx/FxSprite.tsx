import { FX_MANIFEST, fxUrl, type FxId } from "./fxMap";

/** Toca uma folha de quadros (gerada pelo Remotion) uma vez, centralizada sobre o alvo. Só visual. */
export function FxSprite({ id, scale = 1 }: { id: FxId; scale?: number }) {
  const m = FX_MANIFEST[id];
  const dur = (m.frames / m.fps) * scale;
  return (
    <span aria-hidden className="pointer-events-none absolute left-1/2 top-1/2 z-10 aspect-square h-[92%] max-h-full -translate-x-1/2 -translate-y-1/2"
      style={{
        backgroundImage: `url(${fxUrl(id)})`,
        backgroundSize: `${m.frames * 100}% 100%`,
        backgroundRepeat: "no-repeat",
        animation: `fx-sheet ${dur}s steps(${m.frames}, jump-none) forwards`,
      }} />
  );
}
