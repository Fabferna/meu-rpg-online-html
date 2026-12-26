"use client";
import { useEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import Image from "next/image";
import { enemyFighter, heroFighter } from "./looks";
import type { StageControls } from "./controls";

type Props = {
  hero: { race: string; gender: string; image: string };
  enemy: { id: string; image: string; boss?: boolean };
  /** Muda a cada inimigo novo (estágios da masmorra podem repetir o mesmo monstro). */
  fightKey: string;
  background?: string;
  still: boolean;
  controls: RefObject<StageControls | null>;
  /** Sem suporte a 3D ou modelo com defeito: a batalha volta para as imagens. */
  onFail: () => void;
  /** Camadas sobre cada lado: efeitos, números, estados. */
  left: ReactNode;
  right: ReactNode;
};

/** Palco 3D: baixa a biblioteca só ao montar e mostra as imagens 2D enquanto carrega. */
export function BattleStage({ hero, enemy, fightKey, background, still, controls, onFail, left, right }: Props) {
  const host = useRef<HTMLDivElement>(null);
  const [ready, setReady] = useState(false);
  const latest = useRef({ still, onFail });
  useEffect(() => { latest.current = { still, onFail }; });

  useEffect(() => {
    let stage: StageControls | null = null, gone = false;
    setReady(false);
    (async () => {
      try {
        const { createStage } = await import("./scene");
        if (gone || !host.current) return;
        const s = await createStage(host.current, { player: heroFighter(hero.race, hero.gender), enemy: enemyFighter(enemy.id) }, latest.current.still, () => latest.current.onFail());
        if (gone) return s.dispose();
        stage = s;
        s.setStill(latest.current.still);
        controls.current = s;
        setReady(true);
      } catch (e) {
        console.warn("Batalha 3D indisponível, usando imagens.", e);
        if (!gone) latest.current.onFail();
      }
    })();
    return () => { gone = true; controls.current = null; stage?.dispose(); };
  }, [fightKey, hero.race, hero.gender, enemy.id, controls]);

  // A lista de monstros é comprida: ao entrar na luta, mostra o palco logo abaixo do cabeçalho.
  useEffect(() => { host.current?.parentElement?.scrollIntoView({ block: "start" }); }, []);

  useEffect(() => { controls.current?.setStill(still); }, [still, controls]);

  return (
    <div data-stage3d={ready ? "ready" : "loading"} className={`panel relative aspect-[4/3] scroll-mt-24 overflow-hidden sm:aspect-auto sm:h-[clamp(260px,42dvh,460px)] sm:scroll-mt-32 ${enemy.boss ? "ring-2 ring-ember/70" : ""}`}>
      {background && <Image src={background} alt="" fill sizes="(max-width: 640px) 100vw, 1100px" className="object-cover opacity-45" />}
      <div className="absolute inset-0 bg-gradient-to-t from-ink via-ink/30 to-ink/50" />
      <div ref={host} className={`absolute inset-0 transition-opacity duration-300 motion-reduce:transition-none ${ready ? "opacity-100" : "opacity-0"}`} />
      {[hero.image, enemy.image].map((src, i) => (
        <div key={i} aria-hidden className={`absolute inset-y-0 w-1/2 transition-opacity duration-300 motion-reduce:transition-none ${i ? "right-0" : "left-0"} ${ready ? "opacity-0" : "opacity-100"}`}>
          <Image src={src} alt="" fill sizes="(max-width: 640px) 50vw, 550px" className="object-cover object-top" />
        </div>
      ))}
      <div className="pointer-events-none absolute inset-y-0 left-0 w-1/2">{left}</div>
      <div className="pointer-events-none absolute inset-y-0 right-0 w-1/2">{right}</div>
    </div>
  );
}
