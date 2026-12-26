"use client";
import { useEffect, useState } from "react";

// Preferência "batalha em 3D" (salva no navegador). Sem escolha: ligado, menos em economia de dados.
const KEY = "aethelgard:3d";
const EVT = "aethelgard:3d-change";

function read(): boolean {
  try {
    const v = localStorage.getItem(KEY);
    if (v) return v === "on";
  } catch { /* sem armazenamento: usa o padrão */ }
  return !(navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
}

export function set3d(on: boolean) {
  try { localStorage.setItem(KEY, on ? "on" : "off"); } catch { /* ignora */ }
  window.dispatchEvent(new Event(EVT));
}

/** Falso no primeiro render (servidor) para não baixar nada antes de saber a preferência. */
export function use3d(): boolean {
  const [on, setOn] = useState(false);
  useEffect(() => {
    const sync = () => setOn(read());
    sync();
    window.addEventListener(EVT, sync);
    return () => window.removeEventListener(EVT, sync);
  }, []);
  return on;
}
