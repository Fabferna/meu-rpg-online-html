"use client";
// Tempo real do mapa (Supabase Realtime, canais privados — políticas na migração 0050).
// O servidor avisa (enter/leave/move/status/boss/duel); a tela só recarrega o estado oficial.
// Se o Realtime cair, a aba continua funcionando pelo recarregamento periódico.
import { useEffect, useRef } from "react";

type Sb = ReturnType<typeof import("@/lib/supabase/client").createClient>;
type Channel = ReturnType<Sb["channel"]>;

export type MapSignals = {
  /** Algo mudou no quadro ou na região: recarregar o estado. */
  onChange: () => void;
  /** Fui desafiado (ou meu desafio começou). */
  onDuel: (duelId: string) => void;
};

export function useMapRealtime(userId: string | null, tileTopic: string | null, regionTopic: string | null, sig: MapSignals) {
  const sigRef = useRef(sig);
  sigRef.current = sig;

  useEffect(() => {
    if (!userId || !tileTopic || !regionTopic) return;
    let sb: Sb | null = null;
    const chans: Channel[] = [];
    let alive = true;
    let t: ReturnType<typeof setTimeout> | null = null;
    // Vários avisos juntos (um grupo chegando) viram um recarregamento só.
    const changed = () => { if (t) clearTimeout(t); t = setTimeout(() => sigRef.current.onChange(), 250); };

    import("@/lib/supabase/client").then(async ({ createClient }) => {
      if (!alive) return;
      try { sb = createClient(); } catch { return; } // sem Supabase (demo): só o recarregamento periódico
      // Canais privados precisam do token do usuário no socket.
      const rt = sb!.realtime as unknown as { setAuth?: (t?: string) => Promise<void> | void };
      try { await rt.setAuth?.(); } catch { /* segue: o recarregamento periódico cobre */ }
      if (!alive) return;

      const tile = sb!.channel(tileTopic, { config: { private: true, presence: { key: userId } } })
        .on("broadcast", { event: "enter" }, changed)
        .on("broadcast", { event: "leave" }, changed)
        .on("broadcast", { event: "status" }, changed)
        .on("broadcast", { event: "spawn" }, changed)
        .on("presence", { event: "sync" }, changed)
        .subscribe((status) => { if (status === "SUBSCRIBED") void tile.track({ at: Date.now() }); });
      const region = sb!.channel(regionTopic, { config: { private: true } })
        .on("broadcast", { event: "move" }, changed)
        .on("broadcast", { event: "boss" }, changed)
        .subscribe();
      const me = sb!.channel(`me:${userId}`, { config: { private: true } })
        .on("broadcast", { event: "duel" }, ({ payload }) => {
          const id = (payload as { duelId?: string })?.duelId;
          if (id) sigRef.current.onDuel(id);
        })
        .subscribe();
      chans.push(tile, region, me);
    });

    return () => {
      alive = false;
      if (t) clearTimeout(t);
      for (const c of chans) void sb?.removeChannel(c);
    };
  }, [userId, tileTopic, regionTopic]);
}

/** Avisos do duelo (ação do rival, rodada nova, fim). */
export function useDuelRealtime(duelId: string | null, onSignal: () => void) {
  const ref = useRef(onSignal);
  ref.current = onSignal;
  useEffect(() => {
    if (!duelId) return;
    let sb: Sb | null = null;
    let ch: Channel | null = null;
    let alive = true;
    import("@/lib/supabase/client").then(async ({ createClient }) => {
      if (!alive) return;
      try { sb = createClient(); } catch { return; }
      const rt = sb!.realtime as unknown as { setAuth?: (t?: string) => Promise<void> | void };
      try { await rt.setAuth?.(); } catch { /* polling cobre */ }
      if (!alive) return;
      ch = sb!.channel(`duel:${duelId}`, { config: { private: true } })
        .on("broadcast", { event: "acted" }, () => ref.current())
        .on("broadcast", { event: "round" }, () => ref.current())
        .on("broadcast", { event: "end" }, () => ref.current())
        .subscribe();
    });
    return () => { alive = false; if (ch) void sb?.removeChannel(ch); };
  }, [duelId]);
}
