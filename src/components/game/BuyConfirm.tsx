"use client";

import Image from "next/image";
import { AnimatePresence, motion } from "motion/react";
import { RACES, type RaceId } from "@/lib/game/data";
import { RACE_PROFILE, WEAPON_TYPES, WEIGHT_LABEL, weightMatches } from "@/lib/game/gear";
import type { ItemDef } from "@/lib/game/items";
import type { TFn } from "@/lib/i18n/translate";
import { useT } from "@/lib/i18n/client";

export type BuyWarnings = { level: number | null; classText: string | null };

/**
 * Por que este item pode não servir para o herói (comprar continua permitido, só avisamos):
 * • nível: o item exige nível maior que o atual (não dá para equipar ainda);
 * • classe: o item é feito para outra raça (afinidade), ou é uma arma/peça que a raça não aproveita.
 */
export function buyWarnings(t: TFn, def: ItemDef, race: RaceId, level: number): BuyWarnings {
  const need = def.minLevel ?? 1;
  let classText: string | null = null;
  if (def.affinity?.length) {
    if (!def.affinity.includes(race))
      classText = t("Feito para: {x}. Você não recebe o bônus de afinidade (+20%).", { x: def.affinity.map((r) => t(RACES[r as RaceId]?.name ?? r)).join(", ") });
  } else if (def.weapon && !RACE_PROFILE[race].prefers.includes(def.weapon)) {
    classText = t("{x} não é a arma preferida da sua raça: o dano escala menos.", { x: t(WEAPON_TYPES[def.weapon].label) });
  } else if (def.weight && !weightMatches(def, race)) {
    classText = t("Peça de peso {x}: sua raça não ganha o bônus de peso com ela.", { x: t(WEIGHT_LABEL[def.weight]).toLowerCase() });
  }
  return { level: level < need ? need : null, classText };
}

export const hasWarnings = (w: BuyWarnings) => w.level !== null || w.classText !== null;

/** Janela de confirmação: aparece antes de comprar um item de outro nível ou de outra classe. */
export function BuyConfirm({ item, warnings, price, busy, onConfirm, onClose }: {
  item: ItemDef | null; warnings: BuyWarnings | null; price: string; busy: boolean; onConfirm: () => void; onClose: () => void;
}) {
  const t = useT();
  return (
    <AnimatePresence>
      {item && warnings && (
        <motion.div className="fixed inset-0 z-50 grid place-items-center bg-black/75 p-4" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={() => !busy && onClose()}>
          <motion.div initial={{ scale: 0.92 }} animate={{ scale: 1 }} className="panel max-h-[90dvh] w-full max-w-sm overflow-y-auto p-5" role="alertdialog" aria-modal="true" aria-labelledby="buy-warn-title" aria-describedby="buy-warn-body" onClick={(e) => e.stopPropagation()}>
            <h2 id="buy-warn-title" className="font-display text-lg text-amber-300">⚠️ {t("Tem certeza?")}</h2>
            <div className="mt-3 flex items-center gap-3">
              <div className="relative h-16 w-16 shrink-0 overflow-hidden rounded-lg bg-black/40">
                <Image src={item.image} alt="" fill sizes="64px" className="object-contain" />
              </div>
              <p className="font-display">{t(item.name)}</p>
            </div>
            <div id="buy-warn-body" className="mt-3 space-y-2 text-sm">
              {warnings.level !== null && (
                <p className="rounded-md bg-red-950/50 p-2 text-red-100 ring-1 ring-red-400/30">
                  🔒 <b>{t("Este equipamento não é do seu nível.")}</b> {t("Ele exige nível {n}: você poderá comprar agora, mas só vai conseguir equipar quando chegar lá.", { n: warnings.level })}
                </p>
              )}
              {warnings.classText && (
                <p className="rounded-md bg-amber-950/50 p-2 text-amber-100 ring-1 ring-amber-400/30">
                  🧭 <b>{t("Este equipamento não é da sua classe.")}</b> {warnings.classText}
                </p>
              )}
              <p className="text-white/70">{t("Deseja mesmo assim efetuar a compra?")}</p>
            </div>
            <div className="mt-4 grid grid-cols-2 gap-2">
              <button className="min-h-11 rounded-lg bg-white/10 text-sm hover:bg-white/15" disabled={busy} onClick={onClose} autoFocus>{t("Cancelar")}</button>
              <button className="btn-gold min-h-11 text-sm" disabled={busy} onClick={onConfirm}>{t("Comprar")} · {price}</button>
            </div>
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}
