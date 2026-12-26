// Caçada da demonstração: luta de mentira, só no navegador, para experimentar a tela de batalha.
// Não são as regras do jogo (essas rodam no servidor: lib/game/combat.ts); os números são aproximados.
import type { BattleState, LogEntry, PlayerAction } from "@/lib/game/combat";
import type { PlayerState } from "@/lib/game/state";
import { ENEMY_BY_ID, enemyAt, huntLevel } from "@/lib/game/enemies";
import { skillCost, spCost, RES } from "@/lib/game/resources";
import { SKILL_BY_ID, skillPower } from "@/lib/game/skills";

let battle: BattleState | null = null;
let equipped: string[] = [], levels: Record<string, number> = {}, level = 1;

const rand = (a: number, b: number) => Math.round(a + Math.random() * (b - a));
export const demoBattle = () => (battle ? { id: "demo", state: battle } : null);
export const demoFlee = () => { battle = null; };

export function demoStart(enemyId: string, s: PlayerState) {
  const base = ENEMY_BY_ID[enemyId] ?? ENEMY_BY_ID.sombra_fraca;
  const c = s.character;
  level = c.level;
  equipped = c.loadout.eq;
  levels = c.loadout.lv;
  const lvl = huntLevel(base, level), e = enemyAt(base, lvl);
  battle = {
    enemyId: base.id, enemy: { name: e.name, image: e.image, hp: e.maxHp, maxHp: e.maxHp, boss: e.boss }, lvl, rare: e.rare,
    player: { hp: c.maxHp, maxHp: c.maxHp, mp: c.maxMp, maxMp: c.maxMp, sp: c.maxSp, maxSp: c.maxSp }, turn: 0, skillCooldown: 0, cds: {}, log: [],
  };
  return { ok: true };
}

export function demoAct(action: PlayerAction) {
  if (!battle) return null;
  const b: BattleState = structuredClone(battle);
  const e = enemyAt(ENEMY_BY_ID[b.enemyId], b.lvl ?? 1), p = b.player;
  const turn = ++b.turn;
  const log = (l: Omit<LogEntry, "turn">) => b.log.push({ turn, ...l });
  const heal = (n: number) => { const h = Math.min(p.maxHp - p.hp, Math.round(n)); p.hp += h; return h; };
  const strike = (mult: number, extra: Partial<LogEntry> & Pick<LogEntry, "action">) => {
    if (!extra.skillId && Math.random() < 0.08) return log({ actor: "player", ...extra, dmg: 0, miss: true });
    const crit = Math.random() < 0.15;
    const dmg = Math.max(1, Math.round(rand(e.maxHp * 0.1, e.maxHp * 0.15) * mult * (crit ? 1.6 : 1)));
    b.enemy.hp = Math.max(0, b.enemy.hp - dmg);
    log({ actor: "player", ...extra, dmg, crit });
  };
  for (const id of Object.keys(b.cds ?? {})) b.cds![id] = Math.max(0, b.cds![id] - 1);
  if (action === "defend") log({ actor: "player", action: "defend", heal: heal(p.maxHp * 0.05) });
  else if (action === "potion") log({ actor: "player", action: "potion", potion: "hp", heal: heal(60) });
  else if (action === "potion_mp") { p.mp = Math.min(p.maxMp ?? 0, (p.mp ?? 0) + 30); log({ actor: "player", action: "potion", potion: "mp", mp: 30 }); }
  else if (action === "potion_sp") { p.sp = Math.min(p.maxSp ?? 0, (p.sp ?? 0) + 30); log({ actor: "player", action: "potion", potion: "sp", sp: 30 }); }
  else if (action === "attack") { p.sp = Math.max(0, (p.sp ?? 0) - spCost(RES.attackSp, level)); strike(1, { action: "attack" }); }
  else {
    const id = equipped[Number(action[1])], sk = SKILL_BY_ID[id];
    if (!sk) return null;
    const cost = skillCost(sk);
    p[cost.res] = Math.max(0, (p[cost.res] ?? 0) - cost.amount);
    b.cds![id] = skillPower(sk, levels[id] ?? 1).cooldown;
    if (sk.mult) strike(sk.mult, { action: "skill", skillId: id });
    else log({ actor: "player", action: "skill", skillId: id, heal: heal(p.maxHp * ((sk.healPct ?? 10) / 100)) });
  }
  let outcome: "won" | "lost" | "active" = "active";
  if (b.enemy.hp <= 0) {
    outcome = "won";
    b.rewards = { xp: e.xp, gold: e.gold, item: null, levelUps: 0 };
  } else {
    if (Math.random() < 0.12) log({ actor: "enemy", action: "attack", dmg: 0, miss: true });
    else {
      const crit = Math.random() < 0.08;
      const dmg = Math.max(1, Math.round(rand(...e.atk) * (action === "defend" ? RES.defend : 0.6) * (crit ? 1.6 : 1)));
      p.hp = Math.max(0, p.hp - dmg);
      log({ actor: "enemy", action: "attack", dmg, crit });
    }
    if (p.hp <= 0) outcome = "lost";
  }
  p.mp = Math.min(p.maxMp ?? 0, Math.round((p.mp ?? 0) + (p.maxMp ?? 0) * RES.regenMp));
  p.sp = Math.min(p.maxSp ?? 0, Math.round((p.sp ?? 0) + (p.maxSp ?? 0) * RES.regenSp));
  battle = outcome === "active" ? b : null;
  return { outcome, state: b };
}
