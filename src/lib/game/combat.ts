import "server-only";
import { RES, maxMana, maxStamina, skillCost, spCost } from "./resources";
import { NO_TALENTS, type TalentMods } from "./talents";
import { elementMult, type Element } from "./elements";
import type { LootResult } from "./loot";
import { chance, roll } from "./rng";
import type { Attributes, RaceId } from "./data";
import { SKILL_BY_ID, skillPower, type SkillLoadout } from "./skills";
import type { Enemy } from "./enemies";
import { heroStats, type ItemBonus, type Piece } from "./gear";
import { PET_ABILITY, PET_RULES, petChance, petDamageMult, petHealPct } from "./pets";
import { potionAmount, type PotionKind } from "./vitals";

export type { ItemBonus } from "./gear";

export type Combatant = {
  name: string;
  hp: number;
  maxHp: number;
  atk: [number, number];
  magic: [number, number];
  def: number;
  agility: number;
  /** Bônus de esquiva/crítico vindos do peso das peças (0.02 = +2 p.p.). */
  dodge?: number;
  crit?: number;
  /** Elemento (elements.ts): +15% contra quem ele vence, −10% contra quem o vence. */
  element?: Element | null;
  /** Mana e stamina máximas (só o herói; resources.ts). */
  maxMp?: number;
  maxSp?: number;
  /** Nível do herói (custos de stamina escalam com ele). */
  level?: number;
  /** Pet ativo do herói: age sozinho na luta (pets.ts). */
  pet?: PetRef | null;
};

export type PetRef = { id: string; level: number };

export type LogEntry = {
  turn: number;
  actor: "player" | "enemy";
  /** "pet": ação automática do pet de `actor` (petId diz qual). */
  action: "attack" | "skill" | "defend" | "potion" | "racial" | "poison" | "stunned" | "pet";
  petId?: string;
  /** Habilidade usada (id). */
  skillId?: string;
  /** Quem recebe o efeito (para veneno/atordoamento). */
  target?: "player" | "enemy";
  dmg?: number;
  heal?: number;
  /** Poção usada (vida, mana ou stamina) e quanto de mana/stamina ela devolveu. */
  potion?: PotionKind;
  mp?: number;
  sp?: number;
  crit?: boolean;
  miss?: boolean;
  /** Efeito aplicado por este golpe. */
  effect?: "poison" | "stun" | "stone" | "rage" | "weak";
};

/** eWeak: inimigo enfraquecido pelo pet (o próximo ataque dele causa menos dano). */
export type Effects = { pPoison?: number; pStun?: number; pStone?: number; ePoison?: number; eStun?: number; eWeak?: number };

export type BattleState = {
  enemyId: string;
  enemy: { name: string; image: string; hp: number; maxHp: number; boss?: boolean };
  /** mp/sp: mana e stamina na luta (resources.ts). Lutas antigas sem esses campos começam cheias. */
  player: { hp: number; maxHp: number; mp?: number; maxMp?: number; sp?: number; maxSp?: number };
  turn: number;
  skillCooldown: number;
  racialCooldown?: number;
  /** Recarga de cada habilidade (id → turnos). */
  cds?: Record<string, number>;
  effects?: Effects;
  log: LogEntry[];
  rewards?: { xp: number; gold: number; item: string | null; levelUps: number; loot?: LootResult[] };
  /** História: número do capítulo e, ao vencer, a recompensa entregue. */
  story?: number;
  storyResult?: { xp: number; gold: number; gems: number; item?: string; cosmetic?: string; levelUps: number };
  /** Trecho da história (luta antes do chefe): capítulo e número do trecho (1 ou 2). */
  storyTrail?: { chapter: number; step: number };
  /** Nível em que o monstro luta (escala por nível da Caçada/Errantes). Sem o campo = nível dele. */
  lvl?: number;
  /** Luta contra um Errante (encontro raro). */
  rare?: boolean;
  /** Ao vencer a caçada, um Errante apareceu (id do inimigo, só para a tela avisar). */
  rareSpawn?: string;
  /** Masmorra: estágio atual (0 = primeira luta) e total de estágios. */
  dungeon?: { id: string; name: string; stage: number; total: number; chest?: { gold: number; gems: number; item: string | null } };
  /** Caçada no mapa: quadro e criatura (janela + posição); ao vencer, fragmentos carregados ganhos. */
  map?: { region: string; x: number; y: number; bucket: number; slot: number; frags?: number };
};

export type PlayerAction = "attack" | "defend" | "potion" | "potion_mp" | "potion_sp" | "s0" | "s1" | "s2";

/** Poção de cada ação de poção (a ação "potion" é a Poção de Vida). */
export const POTION_ACTION: Partial<Record<PlayerAction, PotionKind>> = { potion: "hp", potion_mp: "mp", potion_sp: "sp" };

export const SKILL_COOLDOWN = 3;
export const POTION_ITEM = "pocao_vida";

/**
 * Herói em combate. Com `race` e `pieces`, aplica a escala das armas e o peso das peças (gear.ts);
 * sem eles, usa só os bônus somados (compatível com chamadas antigas).
 */
export function playerCombatant(
  name: string, a: Attributes, level: number, hp: number, maxHp: number, gear: ItemBonus[], race?: RaceId, pieces: Piece[] = [], element?: Element | null,
  tal: TalentMods = NO_TALENTS, pet: PetRef | null = null,
): Combatant {
  const h = heroStats(a, level, gear, race, pieces, tal);
  // Mana e stamina usam os atributos com bônus dos equipamentos.
  let intel = a.intel, con = a.con, dex = a.dex;
  for (const g of gear) { intel += g.intel ?? 0; con += g.con ?? 0; dex += g.dex ?? 0; }
  return {
    name, hp, maxHp, atk: h.atk, magic: h.magic, def: h.def, agility: h.agility, dodge: h.dodge, crit: h.crit, element: element ?? null,
    maxMp: maxMana({ intel, wis: a.wis }, level), maxSp: maxStamina({ con, dex }, level), level, pet,
  };
}

export function enemyCombatant(e: Enemy, hp = e.maxHp): Combatant {
  return { name: e.name, hp, maxHp: e.maxHp, atk: e.atk, magic: e.atk, def: e.def, agility: e.agility, element: e.element ?? null };
}

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

export function strike(att: Combatant, def: Combatant, kind: "attack" | "skill", defending: boolean, mult = 1, sure = false, defendMult = RES.defend) {
  const dodge = clamp(0.04 + (def.agility - att.agility) * 0.01 + (def.dodge ?? 0), 0.02, 0.3);
  if (kind === "attack" && !sure && chance(dodge)) return { dmg: 0, miss: true, crit: false };
  const crit = chance(clamp(0.05 + att.agility * 0.004 + (att.crit ?? 0), 0.05, 0.4));
  const base = (kind === "skill" ? roll(...att.magic) * 1.8 : roll(...att.atk)) * mult;
  const armor = kind === "skill" ? def.def * 0.3 : def.def * 0.6;
  let dmg = Math.max(1, Math.round((base - armor) * (crit ? 1.6 : 1) * elementMult(att.element, def.element)));
  if (defending) dmg = Math.max(1, Math.round(dmg * defendMult));
  return { dmg, miss: false, crit };
}

/**
 * Ação automática do pet no turno: sorteia se ele age e calcula o efeito (pets.ts).
 * Devolve null quando o pet não age. Não altera nada: quem chama aplica dano, cura e enfraquecimento.
 */
export function petAct(owner: Combatant, foe: Combatant): { petId: string; dmg: number; heal: number; weak: boolean } | null {
  const pet = owner.pet;
  const ab = pet ? PET_ABILITY[pet.id] : undefined;
  if (!pet || !ab || !chance(petChance(pet.level))) return null;
  let dmg = 0, heal = 0;
  if (ab.dmg) {
    const base = roll(...(ab.dmg === "magic" ? owner.magic : owner.atk)) * petDamageMult(pet.level) * (ab.power ?? 1);
    dmg = Math.max(1, Math.round(base - foe.def * 0.3));
  }
  if (ab.heal) heal += Math.round(owner.maxHp * petHealPct(pet.level) / 100);
  if (ab.drain && dmg) heal += Math.round(dmg * PET_RULES.drainPct / 100);
  return { petId: pet.id, dmg, heal, weak: !!ab.weak };
}
export const weakened = (dmg: number) => Math.max(1, Math.round(dmg * (1 - PET_RULES.weakPct / 100)));

export type EnemyTraits = { poison?: number; stun?: number };

/**
 * Resolve um turno de PVE. O cliente só informa a ação; tudo o resto é calculado aqui.
 * `hasPotion`: a poção da ação foi consumida do inventário. `alchemy`: nível de Alquimia (vitals.ts).
 */
export function resolveTurn(
  state: BattleState, action: PlayerAction, p: Combatant, e: Combatant, hasPotion: boolean,
  loadout: SkillLoadout, traits: EnemyTraits = {}, alchemy = 1,
) {
  const s: BattleState = structuredClone(state);
  const fx: Effects = (s.effects ??= {});
  const cds = (s.cds ??= {});
  s.turn += 1;
  let defending = false;
  let potionUsed = false;
  const log = (l: Omit<LogEntry, "turn">) => s.log.push({ turn: s.turn, ...l });
  // Mana e stamina (resources.ts): vêm gravadas do herói (vitals.ts); lutas antigas sem os campos começam cheias.
  const P = s.player;
  P.maxMp = p.maxMp ?? P.maxMp ?? 0; P.maxSp = p.maxSp ?? P.maxSp ?? 0;
  P.mp = Math.min(P.maxMp, P.mp ?? P.maxMp); P.sp = Math.min(P.maxSp, P.sp ?? P.maxSp);
  let defendMult = RES.defend;
  const lv = p.level ?? 1;
  const atkSp = spCost(RES.attackSp, lv), dodgeSp = spCost(RES.dodgeSp, lv), defSp = spCost(RES.defendSp, lv);

  // Habilidade da barra (s0/s1/s2): precisa estar equipada, fora de recarga e com mana/stamina suficiente.
  let skillId: string | undefined;
  if (action === "s0" || action === "s1" || action === "s2") {
    skillId = loadout.eq[Number(action[1])];
    const sk = skillId ? SKILL_BY_ID[skillId] : undefined;
    const cost = sk ? skillCost(sk) : null;
    if (!sk || (cds[skillId!] ?? 0) > 0 || !cost || (P[cost.res] ?? 0) < cost.amount) { action = "attack"; skillId = undefined; }
    else P[cost.res] = (P[cost.res] ?? 0) - cost.amount;
  }
  const potionKind = POTION_ACTION[action];
  if (potionKind && !hasPotion) action = "defend";

  // ── Turno do jogador ──
  if (fx.pStun) {
    fx.pStun -= 1;
    log({ actor: "player", action: "stunned", target: "player" });
  } else if (action === "attack") {
    // Ataque básico gasta stamina; sem stamina sai "cansado" (menos dano).
    const tired = P.sp < atkSp;
    if (!tired) P.sp -= atkSp;
    const r = strike({ ...p, hp: s.player.hp }, e, "attack", false, tired ? RES.tiredMult : 1);
    s.enemy.hp = Math.max(0, s.enemy.hp - r.dmg);
    log({ actor: "player", action, ...r });
  } else if (skillId) {
    const sk = SKILL_BY_ID[skillId];
    const pw = skillPower(sk, loadout.lv[skillId] ?? 1);
    cds[skillId] = pw.cooldown + 1;
    let effect: LogEntry["effect"];
    let dmg = 0, crit = false, miss = false, heal = 0;
    if (pw.mult) {
      for (let i = 0; i < (sk.hits ?? 1) && s.enemy.hp > 0; i++) {
        const r = strike({ ...p, hp: s.player.hp }, e, sk.type === "magic" ? "skill" : "attack", false, pw.mult, sk.sure);
        s.enemy.hp = Math.max(0, s.enemy.hp - r.dmg);
        dmg += r.dmg; crit ||= r.crit; miss = (sk.hits ?? 1) === 1 && r.miss;
      }
    }
    if (!miss) {
      if (sk.poison) { fx.ePoison = sk.poison; effect = "poison"; }
      if (sk.stun) { fx.eStun = sk.stun; effect = "stun"; }
    }
    if (sk.lifesteal && dmg) heal += Math.round(dmg * sk.lifesteal);
    if (pw.healPct) heal += Math.round(s.player.maxHp * pw.healPct / 100);
    if (sk.stone) { fx.pStone = sk.stone; effect ??= "stone"; }
    if (heal) s.player.hp = Math.min(s.player.maxHp, s.player.hp + heal);
    if (sk.selfHpPct) { effect = "rage"; s.player.hp = Math.max(1, s.player.hp - Math.round(s.player.maxHp * sk.selfHpPct / 100)); }
    log({ actor: "player", action: "skill", skillId, ...(pw.mult ? { dmg, crit, miss } : {}), ...(heal ? { heal } : {}), effect });
  } else if (action === "defend") {
    defending = true;
    // Defender gasta um pouco de stamina (sem ela protege menos) e recupera mana.
    if (P.sp >= defSp) P.sp -= defSp; else defendMult = RES.defendTired;
    P.mp = Math.min(P.maxMp, P.mp + Math.round(P.maxMp * RES.defendMp));
    const heal = Math.round(s.player.maxHp * 0.05);
    s.player.hp = Math.min(s.player.maxHp, s.player.hp + heal);
    log({ actor: "player", action, heal });
  } else {
    potionUsed = true;
    const kind = potionKind ?? "hp";
    if (kind === "hp") {
      const heal = Math.min(potionAmount("hp", alchemy, s.player.maxHp), s.player.maxHp - s.player.hp);
      s.player.hp += heal;
      log({ actor: "player", action: "potion", potion: kind, heal });
    } else {
      const max = (kind === "mp" ? P.maxMp : P.maxSp) ?? 0;
      const got = Math.max(0, Math.min(potionAmount(kind, alchemy, max), max - (P[kind] ?? 0)));
      P[kind] = (P[kind] ?? 0) + got;
      log({ actor: "player", action: "potion", potion: kind, [kind]: got });
    }
  }

  // ── Pet ativo: age sozinho depois do dono (mesmo com o dono atordoado) ──
  if (s.enemy.hp > 0 && s.player.hp > 0) {
    const pa = petAct({ ...p, maxHp: s.player.maxHp }, e);
    if (pa) {
      if (pa.dmg) s.enemy.hp = Math.max(0, s.enemy.hp - pa.dmg);
      const heal = Math.min(pa.heal, s.player.maxHp - s.player.hp);
      if (heal > 0) s.player.hp += heal;
      if (pa.weak && s.enemy.hp > 0) fx.eWeak = 1;
      log({ actor: "player", action: "pet", petId: pa.petId, ...(pa.dmg ? { dmg: pa.dmg } : {}), ...(heal > 0 ? { heal } : {}), ...(pa.weak && s.enemy.hp > 0 ? { effect: "weak" as const } : {}) });
    }
  }

  // Veneno no inimigo.
  if (s.enemy.hp > 0 && fx.ePoison) {
    const dmg = Math.max(3, Math.round(s.enemy.maxHp * 0.04));
    s.enemy.hp = Math.max(0, s.enemy.hp - dmg);
    fx.ePoison -= 1;
    log({ actor: "player", action: "poison", target: "enemy", dmg });
  }

  // ── Turno do inimigo ──
  if (s.enemy.hp > 0) {
    if (fx.eStun) {
      fx.eStun -= 1;
      log({ actor: "enemy", action: "stunned", target: "enemy" });
    } else {
      // Esquivar gasta stamina: sem stamina o golpe do inimigo não pode ser esquivado.
      const r = strike(e, { ...p, hp: s.player.hp }, "attack", defending, 1, P.sp < dodgeSp, defendMult);
      if (r.miss) P.sp = Math.max(0, P.sp - dodgeSp);
      if (fx.pStone && !r.miss) r.dmg = Math.max(1, Math.round(r.dmg * 0.5));
      // Enfraquecido pelo pet: este ataque sai mais fraco (o efeito dura um ataque).
      if (fx.eWeak) { if (!r.miss) r.dmg = weakened(r.dmg); fx.eWeak = 0; }
      s.player.hp = Math.max(0, s.player.hp - r.dmg);
      let effect: LogEntry["effect"];
      if (!r.miss && traits.poison && !fx.pPoison && chance(traits.poison)) { fx.pPoison = 3; effect = "poison"; }
      else if (!r.miss && traits.stun && chance(traits.stun)) { fx.pStun = 1; effect = "stun"; }
      log({ actor: "enemy", action: "attack", ...r, effect });
    }
  }

  // Veneno no jogador.
  if (s.player.hp > 0 && fx.pPoison) {
    const dmg = Math.max(2, Math.round(s.player.maxHp * 0.04));
    s.player.hp = Math.max(0, s.player.hp - dmg);
    fx.pPoison -= 1;
    log({ actor: "enemy", action: "poison", target: "player", dmg });
  }

  // Recuperação de mana e stamina no fim do turno.
  P.mp = Math.min(P.maxMp, P.mp + Math.round(P.maxMp * RES.regenMp));
  P.sp = Math.min(P.maxSp, P.sp + Math.round(P.maxSp * RES.regenSp));

  if (fx.pStone) fx.pStone -= 1;
  for (const k of Object.keys(cds)) if (cds[k] > 0) cds[k] -= 1;

  s.log = s.log.slice(-30);
  const outcome: "won" | "lost" | "active" = s.enemy.hp <= 0 ? "won" : s.player.hp <= 0 ? "lost" : "active";
  return { state: s, outcome, potionUsed };
}

/** Mana gasta pelo golpe de habilidade do duelo (a cada 3º turno); sem mana, ataque comum. */
export const DUEL_SKILL_MP = 15;

/**
 * PVP assíncrono: simulação completa no servidor (máx. 30 turnos).
 * `startA`: vida/mana/stamina atuais de quem desafia (sem isso, começa cheio). O defensor sempre luta cheio.
 * Ataque gasta stamina (sem ela sai cansado), o golpe de habilidade gasta mana, esquivar gasta stamina,
 * e os dois recuperam um pouco a cada turno, como na Caçada (resources.ts).
 */
export function simulateDuel(a: Combatant, b: Combatant, startA?: { hp: number; mp: number; sp: number }) {
  const A = { ...a, hp: startA ? Math.max(1, Math.min(a.maxHp, startA.hp)) : a.maxHp };
  const B = { ...b, hp: b.maxHp };
  const R = {
    a: { mp: Math.min(a.maxMp ?? 0, startA?.mp ?? a.maxMp ?? 0), sp: Math.min(a.maxSp ?? 0, startA?.sp ?? a.maxSp ?? 0), maxMp: a.maxMp ?? 0, maxSp: a.maxSp ?? 0, lv: a.level ?? 1 },
    b: { mp: b.maxMp ?? 0, sp: b.maxSp ?? 0, maxMp: b.maxMp ?? 0, maxSp: b.maxSp ?? 0, lv: b.level ?? 1 },
  };
  const log: (LogEntry & { side: "a" | "b" })[] = [];
  const first = A.agility >= B.agility ? "a" : "b";
  // Enfraquecido pelo pet do adversário: o próximo ataque deste lado causa menos dano.
  const weak = { a: false, b: false };
  for (let turn = 1; turn <= 30 && A.hp > 0 && B.hp > 0; turn++) {
    for (const side of first === "a" ? (["a", "b"] as const) : (["b", "a"] as const)) {
      const [att, def] = side === "a" ? [A, B] : [B, A];
      if (att.hp <= 0 || def.hp <= 0) continue;
      const me = R[side], foe = R[side === "a" ? "b" : "a"];
      const kind: "attack" | "skill" = turn % 3 === 0 && me.mp >= DUEL_SKILL_MP ? "skill" : "attack";
      let mult = 1;
      if (kind === "skill") me.mp -= DUEL_SKILL_MP;
      else {
        const cost = spCost(RES.attackSp, me.lv);
        if (me.sp >= cost) me.sp -= cost; else mult = RES.tiredMult;
      }
      const dodgeSp = spCost(RES.dodgeSp, foe.lv);
      const r = strike(att, def, kind, false, mult, foe.sp < dodgeSp);
      if (r.miss) foe.sp = Math.max(0, foe.sp - dodgeSp);
      if (weak[side]) { if (!r.miss) r.dmg = weakened(r.dmg); weak[side] = false; }
      def.hp = Math.max(0, def.hp - r.dmg);
      const actor = side === "a" ? "player" : "enemy";
      log.push({ turn, side, actor, action: kind, ...r });
      // O pet de quem atacou age em seguida.
      const pa = def.hp > 0 ? petAct(att, def) : null;
      if (pa) {
        if (pa.dmg) def.hp = Math.max(0, def.hp - pa.dmg);
        const heal = Math.min(pa.heal, att.maxHp - att.hp);
        if (heal > 0) att.hp += heal;
        const w = pa.weak && def.hp > 0;
        if (w) weak[side === "a" ? "b" : "a"] = true;
        log.push({ turn, side, actor, action: "pet", petId: pa.petId, ...(pa.dmg ? { dmg: pa.dmg } : {}), ...(heal > 0 ? { heal } : {}), ...(w ? { effect: "weak" as const } : {}) });
      }
    }
    for (const x of [R.a, R.b]) {
      x.mp = Math.min(x.maxMp, x.mp + Math.round(x.maxMp * RES.regenMp));
      x.sp = Math.min(x.maxSp, x.sp + Math.round(x.maxSp * RES.regenSp));
    }
  }
  // Empate por tempo: vence quem tiver mais % de vida.
  const aWins = B.hp <= 0 || (A.hp > 0 && A.hp / A.maxHp >= B.hp / B.maxHp);
  return { aWins, log, hpA: A.hp, hpB: B.hp, mpA: R.a.mp, spA: R.a.sp };
}

/** Elo simplificado. */
export function eloDelta(winner: number, loser: number, k = 32) {
  const expected = 1 / (1 + 10 ** ((loser - winner) / 400));
  return Math.max(1, Math.round(k * (1 - expected)));
}

/** Chefe de guilda: N rodadas de golpes (sem contra-ataque). A cada 3ª rodada, habilidade. */
export function raidDamage(p: Combatant, bossDef: number, bossAgility: number, rounds = 6, bossElement?: Element) {
  const boss: Combatant = { name: "boss", hp: 1, maxHp: 1, atk: [0, 0], magic: [0, 0], def: bossDef, agility: bossAgility, element: bossElement ?? null };
  const hits: { dmg: number; crit: boolean; miss: boolean; skill: boolean }[] = [];
  for (let i = 1; i <= rounds; i++) {
    const skill = i % 3 === 0;
    const r = strike(p, boss, skill ? "skill" : "attack", false);
    hits.push({ ...r, skill });
  }
  return { total: hits.reduce((a, h) => a + h.dmg, 0), hits };
}
