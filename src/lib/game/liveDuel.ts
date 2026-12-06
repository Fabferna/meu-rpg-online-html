import "server-only";
// Duelo ao vivo no mapa: rodadas simultâneas entre dois jogadores.
// Cada lado escolhe uma ação por rodada (15 s). Quando as duas chegam, ou o tempo acaba
// (quem não escolheu defende), o servidor resolve a rodada aqui. Função pura: quem chama grava.
import { RES, skillCost, spCost } from "./resources";
import { POTION_ACTION, petAct, strike, weakened, type Combatant, type LogEntry, type PlayerAction } from "./combat";
import { SKILL_BY_ID, skillPower, type SkillLoadout } from "./skills";
import { potionAmount } from "./vitals";
import { MAP_RULES } from "./map";

export type Side = "a" | "b";
export const other = (s: Side): Side => (s === "a" ? "b" : "a");

export type DuelFighter = {
  userId: string;
  name: string;
  level: number;
  race: string;
  title: string | null;
  /** Atributos de combate congelados no início (equipamento, pet, talentos). */
  c: Combatant;
  hp: number; maxHp: number; mp: number; maxMp: number; sp: number; maxSp: number;
  loadout: SkillLoadout;
  alchemy: number;
  cds: Record<string, number>;
  fx: { poison?: number; stun?: number; stone?: number; weak?: number };
  /** Rodadas seguidas sem escolher ação. */
  afk: number;
};

export type DuelLog = LogEntry & { side: Side };

export type LiveDuelState = {
  a: DuelFighter;
  b: DuelFighter;
  round: number;
  zone: string;
  log: DuelLog[];
  ended?: { winner: Side | null; reason: "ko" | "afk" | "rounds" };
};

export type DuelAction = PlayerAction;
export const DUEL_ACTIONS: DuelAction[] = ["attack", "defend", "s0", "s1", "s2", "potion", "potion_mp", "potion_sp"];

/** Ação que precisa de poção do inventário (o servidor consome ao resolver). */
export const POTION_ITEM_OF: Partial<Record<DuelAction, string>> = { potion: "pocao_vida", potion_mp: "pocao_mana", potion_sp: "pocao_stamina" };

export type RoundInput = { action: DuelAction | null; hasPotion: boolean };

/**
 * Resolve uma rodada. Ordem: preparações (defender, poções, custo das habilidades) para os dois,
 * depois os golpes por agilidade (empate: quem desafiou). Quem cai antes de agir não age.
 * Venenos e recuperação de mana/stamina no fim. Devolve o novo estado e as poções gastas.
 */
export function resolveRound(prev: LiveDuelState, input: Record<Side, RoundInput>) {
  const s: LiveDuelState = structuredClone(prev);
  s.round += 1;
  const turn = s.round;
  const used: Side[] = [];
  const log = (side: Side, l: Omit<LogEntry, "turn">) => s.log.push({ turn, side, ...l });
  const defending: Record<Side, boolean> = { a: false, b: false };
  const defMult: Record<Side, number> = { a: RES.defend, b: RES.defend };
  const act: Record<Side, { kind: "attack" | "skill" | null; skillId?: string; tired?: boolean }> = { a: { kind: null }, b: { kind: null } };

  // Ausente: defende no lugar. 3 rodadas seguidas = perde por W.O.
  for (const side of ["a", "b"] as const) {
    const f = s[side];
    if (input[side].action == null) f.afk += 1; else f.afk = 0;
  }
  const afkA = s.a.afk >= MAP_RULES.afkForfeit, afkB = s.b.afk >= MAP_RULES.afkForfeit;
  if (afkA || afkB) {
    s.ended = { winner: afkA && afkB ? null : afkA ? "b" : "a", reason: "afk" };
    return { state: s, used };
  }

  // ── Fase 1: preparação ──
  for (const side of ["a", "b"] as const) {
    const f = s[side];
    let a: DuelAction = input[side].action ?? "defend";
    if (f.fx.stun) { f.fx.stun -= 1; log(side, { actor: actor(side), action: "stunned", target: actor(side) }); continue; }
    if (a === "s0" || a === "s1" || a === "s2") {
      const id = f.loadout.eq[Number(a[1])];
      const sk = id ? SKILL_BY_ID[id] : undefined;
      const cost = sk ? skillCost(sk) : null;
      if (!sk || (f.cds[id!] ?? 0) > 0 || !cost || f[cost.res] < cost.amount) a = "attack";
      else { f[cost.res] -= cost.amount; act[side] = { kind: "skill", skillId: id }; continue; }
    }
    const pk = POTION_ACTION[a];
    if (pk && !input[side].hasPotion) a = "defend";
    if (a === "attack") {
      const cost = spCost(RES.attackSp, f.level);
      const tired = f.sp < cost;
      if (!tired) f.sp -= cost;
      act[side] = { kind: "attack", tired };
    } else if (a === "defend") {
      defending[side] = true;
      const cost = spCost(RES.defendSp, f.level);
      if (f.sp >= cost) f.sp -= cost; else defMult[side] = RES.defendTired;
      f.mp = Math.min(f.maxMp, f.mp + Math.round(f.maxMp * RES.defendMp));
      const heal = Math.min(Math.round(f.maxHp * 0.05), f.maxHp - f.hp);
      f.hp += heal;
      log(side, { actor: actor(side), action: "defend", heal });
    } else if (pk) {
      used.push(side);
      if (pk === "hp") {
        const heal = Math.min(potionAmount("hp", f.alchemy, f.maxHp), f.maxHp - f.hp);
        f.hp += heal;
        log(side, { actor: actor(side), action: "potion", potion: pk, heal });
      } else {
        const max = pk === "mp" ? f.maxMp : f.maxSp;
        const got = Math.max(0, Math.min(potionAmount(pk, f.alchemy, max), max - f[pk]));
        f[pk] += got;
        log(side, { actor: actor(side), action: "potion", potion: pk, [pk]: got });
      }
    }
  }

  // ── Fase 2: golpes por agilidade ──
  const order: Side[] = s.a.c.agility >= s.b.c.agility ? ["a", "b"] : ["b", "a"];
  for (const side of order) {
    const f = s[side], o = s[other(side)];
    if (f.hp <= 0 || o.hp <= 0) continue;
    const me = { ...f.c, hp: f.hp, maxHp: f.maxHp }, foe = { ...o.c, hp: o.hp, maxHp: o.maxHp };
    const dodgeSp = spCost(RES.dodgeSp, o.level);
    const A = act[side];
    if (A.kind === "attack") {
      const r = strike(me, foe, "attack", defending[other(side)], A.tired ? RES.tiredMult : 1, o.sp < dodgeSp, defMult[other(side)]);
      hit(f, o, r);
      if (r.miss) o.sp = Math.max(0, o.sp - dodgeSp);
      log(side, { actor: actor(side), action: "attack", ...r });
    } else if (A.kind === "skill" && A.skillId) {
      const sk = SKILL_BY_ID[A.skillId];
      const pw = skillPower(sk, f.loadout.lv[A.skillId] ?? 1);
      f.cds[A.skillId] = pw.cooldown + 1;
      let dmg = 0, crit = false, miss = false, heal = 0;
      let effect: LogEntry["effect"];
      if (pw.mult) {
        for (let i = 0; i < (sk.hits ?? 1) && o.hp > 0; i++) {
          const r = strike(me, foe, sk.type === "magic" ? "skill" : "attack", defending[other(side)], pw.mult, sk.sure, defMult[other(side)]);
          hit(f, o, r);
          dmg += r.dmg; crit ||= r.crit; miss = (sk.hits ?? 1) === 1 && r.miss;
        }
      }
      if (!miss) {
        if (sk.poison) { o.fx.poison = sk.poison; effect = "poison"; }
        if (sk.stun) { o.fx.stun = sk.stun; effect = "stun"; }
      }
      if (sk.lifesteal && dmg) heal += Math.round(dmg * sk.lifesteal);
      if (pw.healPct) heal += Math.round(f.maxHp * pw.healPct / 100);
      if (sk.stone) { f.fx.stone = sk.stone; effect ??= "stone"; }
      if (heal) f.hp = Math.min(f.maxHp, f.hp + heal);
      if (sk.selfHpPct) { effect = "rage"; f.hp = Math.max(1, f.hp - Math.round(f.maxHp * sk.selfHpPct / 100)); }
      log(side, { actor: actor(side), action: "skill", skillId: A.skillId, ...(pw.mult ? { dmg, crit, miss } : {}), ...(heal ? { heal } : {}), effect });
    }
    // Pet de quem agiu (mesmo defendendo ou bebendo poção).
    if (o.hp > 0 && f.hp > 0) {
      const pa = petAct({ ...f.c, hp: f.hp, maxHp: f.maxHp }, foe);
      if (pa) {
        if (pa.dmg) o.hp = Math.max(0, o.hp - pa.dmg);
        const heal = Math.min(pa.heal, f.maxHp - f.hp);
        if (heal > 0) f.hp += heal;
        const w = pa.weak && o.hp > 0;
        if (w) o.fx.weak = 1;
        log(side, { actor: actor(side), action: "pet", petId: pa.petId, ...(pa.dmg ? { dmg: pa.dmg } : {}), ...(heal > 0 ? { heal } : {}), ...(w ? { effect: "weak" as const } : {}) });
      }
    }
  }

  // ── Fim da rodada: veneno, recuperação, recargas ──
  for (const side of ["a", "b"] as const) {
    const f = s[side];
    if (f.hp > 0 && f.fx.poison) {
      const dmg = Math.max(2, Math.round(f.maxHp * 0.04));
      f.hp = Math.max(0, f.hp - dmg);
      f.fx.poison -= 1;
      log(other(side), { actor: actor(other(side)), action: "poison", target: actor(side), dmg });
    }
    f.mp = Math.min(f.maxMp, f.mp + Math.round(f.maxMp * RES.regenMp));
    f.sp = Math.min(f.maxSp, f.sp + Math.round(f.maxSp * RES.regenSp));
    if (f.fx.stone) f.fx.stone -= 1;
    for (const k of Object.keys(f.cds)) if (f.cds[k] > 0) f.cds[k] -= 1;
  }
  s.log = s.log.slice(-40);

  if (s.a.hp <= 0 || s.b.hp <= 0) {
    s.ended = { winner: s.a.hp <= 0 && s.b.hp <= 0 ? null : s.a.hp <= 0 ? "b" : "a", reason: "ko" };
  } else if (s.round >= MAP_RULES.maxRounds) {
    const pa = s.a.hp / s.a.maxHp, pb = s.b.hp / s.b.maxHp;
    s.ended = { winner: pa === pb ? null : pa > pb ? "a" : "b", reason: "rounds" };
  }
  return { state: s, used };
}

function actor(side: Side): "player" | "enemy" { return side === "a" ? "player" : "enemy"; }

/** Aplica um golpe: pedra (metade do dano) e enfraquecimento do pet (o próximo golpe sai mais fraco). */
function hit(att: DuelFighter, def: DuelFighter, r: { dmg: number; miss: boolean }) {
  if (r.miss) return;
  if (def.fx.stone) r.dmg = Math.max(1, Math.round(r.dmg * 0.5));
  if (att.fx.weak) { r.dmg = weakened(r.dmg); att.fx.weak = 0; }
  def.hp = Math.max(0, def.hp - r.dmg);
}

/** O que cada lado pode ver do duelo: os próprios números completos, os do rival sem mana/stamina exatas. */
export function duelView(s: LiveDuelState, me: Side) {
  const pub = (f: DuelFighter, full: boolean) => ({
    userId: f.userId, name: f.name, level: f.level, race: f.race, title: f.title, hp: f.hp, maxHp: f.maxHp,
    ...(full ? { mp: f.mp, maxMp: f.maxMp, sp: f.sp, maxSp: f.maxSp, cds: f.cds, skills: f.loadout.eq } : {}),
    pet: f.c.pet ?? null, effects: f.fx, afk: f.afk,
  });
  return { me, round: s.round, zone: s.zone, you: pub(s[me], true), foe: pub(s[other(me)], false), log: s.log.slice(-12), ended: s.ended ?? null };
}
