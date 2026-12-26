"use client";
import { useT } from "@/lib/i18n/client";

/** Liga/desliga o palco 3D. Se falhou neste aparelho, um toque tenta de novo. */
export function Toggle3D({ on, failed, onToggle }: { on: boolean; failed: boolean; onToggle: () => void }) {
  const t = useT();
  return (
    <button type="button" onClick={onToggle} aria-pressed={on && !failed}
      title={failed ? t("Este aparelho não conseguiu abrir o 3D. Toque para tentar de novo.") : t("Batalha em 3D")}
      className="min-h-9 rounded-md bg-white/5 px-2 text-[11px] text-white/70 ring-gold hover:bg-white/10 focus-visible:ring-2">
      🎲 3D: {failed ? t("Indisponível") : on ? t("Ligado") : t("Desligado")}
    </button>
  );
}
