"use client";
import { useT } from "@/lib/i18n/client";
import { setFxSpeed, type FxSpeed } from "./settings";

const NEXT: Record<FxSpeed, FxSpeed> = { normal: "fast", fast: "off", off: "normal" };
const LABEL: Record<FxSpeed, string> = { normal: "Normal", fast: "Rápido", off: "Desligado" };

/** Botão pequeno: Efeitos Normal → Rápido → Desligado. */
export function FxToggle({ speed }: { speed: FxSpeed }) {
  const t = useT();
  return (
    <button type="button" onClick={() => setFxSpeed(NEXT[speed])} title={t("Animações da batalha")}
      className="min-h-9 rounded-md bg-white/5 px-2 text-[11px] text-white/70 hover:bg-white/10">
      ✨ {t("Efeitos")}: {t(LABEL[speed])}
    </button>
  );
}
