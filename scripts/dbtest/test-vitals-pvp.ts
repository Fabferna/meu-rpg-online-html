// Mana/stamina persistentes, poções novas + Alquimia, e a temporada do ranking PvP (migração 0049).
// Uso: npm run test:db:setup && npm run test:db:vitals
import * as battleStart from "../../src/app/api/battle/start/route";
import * as battleAction from "../../src/app/api/battle/action/route";
import * as battleFlee from "../../src/app/api/battle/flee/route";
import * as useItem from "../../src/app/api/inventory/use/route";
import * as alchemy from "../../src/app/api/alchemy/upgrade/route";
import * as pvp from "../../src/app/api/pvp/fight/route";
import * as pvpClaim from "../../src/app/api/ranking/pvp-claim/route";
import * as ranking from "../../src/app/api/ranking/route";
import { call, healHero, makeHero } from "./helpers";
import { pool } from "./fakeSupabase";
import { previousSeasonStart, seasonStart } from "../../src/lib/game/weekly";
import { ALCHEMY, currentRes, potionAmount } from "../../src/lib/game/vitals";
import { pickPotion } from "../../src/lib/game/loot";

const ok = (c: boolean, m: string) => { console.log(`${c ? "✅" : "❌"} ${m}`); if (!c) process.exitCode = 1; };
const q = async (sql: string, a: unknown[] = []) => (await pool.query(sql, a)).rows;
const ch = async (u: string) => (await q("select *, pvp_season::text as pvp_season from characters where user_id=$1", [u]))[0];
const qty = async (u: string, item: string) => Number((await q("select coalesce(sum(qty),0) n from inventory where user_id=$1 and item_id=$2", [u, item]))[0].n);
async function rankingGet(u: string) {
  (globalThis as { __TEST_USER__?: string }).__TEST_USER__ = u;
  return (await (await ranking.GET(new Request("http://localhost:3000/api/ranking"))).json()) as Record<string, never>;
}

async function main() {
  // ── Regras puras ──
  ok(currentRes(null, null, 50).value === 50, "mana null = cheia");
  const at = new Date(Date.now() - 65_000).toISOString();
  ok(currentRes(10, at, 50).value === 13, "mana recupera 1 a cada 20 s (65 s → +3)");
  ok(potionAmount("hp", 1, 100) === 60 && potionAmount("hp", 1, 1000) === 200 && potionAmount("hp", 5, 1000) === 400, "Poção de Vida: 20% (mín. 60) e 40% na Alquimia 5");
  ok(potionAmount("mp", 3, 80) === 24, "Poção de Mana: 30% na Alquimia 3");
  const n = { pocao_vida: 0, pocao_mana: 0, pocao_stamina: 0 } as Record<string, number>;
  for (let i = 0; i < 20000; i++) n[pickPotion({ chance: (p) => Math.random() < p })]++;
  ok(Math.abs(n.pocao_vida / 20000 - 0.6) < 0.02 && Math.abs(n.pocao_mana / 20000 - 0.2) < 0.02, `drop de poção: 60/20/20 (${n.pocao_vida}/${n.pocao_mana}/${n.pocao_stamina})`);

  // ── Mana/stamina gastas na caçada continuam gastas ──
  const h = await makeHero({ race: "aetheliano", level: 6, skills: { lv: { t_centelha: 1 }, eq: ["t_centelha"] } });
  ok((await call(battleStart, h.userId, { enemyId: "sombra_fraca" })).status === 200, "caçada: começou");
  const st0 = (await q("select state from battles where user_id=$1 and status='active'", [h.userId]))[0].state;
  ok(st0.player.mp === st0.player.maxMp && st0.player.maxMp > 0, `luta começa com a mana do herói (${st0.player.mp}/${st0.player.maxMp})`);
  let r = await call(battleAction, h.userId, { action: "s0" });
  ok(r.status === 200, "usou habilidade");
  const midMp = (r.json.state as { player: { mp: number } }).player.mp;
  await call(battleFlee, h.userId, {});
  const c1 = await ch(h.userId);
  ok(c1.mp === midMp && c1.mp < st0.player.maxMp, `fugiu: mana gravada (${c1.mp}/${st0.player.maxMp})`);
  ok(c1.sp !== null, `fugiu: stamina gravada (${c1.sp})`);
  await q("update characters set energy=100, energy_updated_at=now() where user_id=$1", [h.userId]);
  await healHero(h.userId);
  await call(battleStart, h.userId, { enemyId: "sombra_fraca" });
  const st1 = (await q("select state from battles where user_id=$1 and status='active'", [h.userId]))[0].state;
  ok(st1.player.mp === c1.mp, `próxima luta começa com a mana gasta (${st1.player.mp}), não cheia`);
  // Vence/perde até acabar: a mana do fim fica gravada.
  for (let i = 0; i < 40; i++) {
    r = await call(battleAction, h.userId, { action: "attack" });
    if (r.json.outcome !== "active") break;
  }
  const endState = (r.json.state as { player: { mp: number; sp: number } }).player;
  const c2 = await ch(h.userId);
  ok(r.json.outcome !== "active" && c2.mp === endState.mp && c2.sp === endState.sp, `fim da luta (${r.json.outcome}): mana/stamina gravadas (${c2.mp}/${c2.sp})`);

  // ── Poções de mana e stamina no inventário ──
  await q("update characters set mp=0, mp_updated_at=now(), sp=0, sp_updated_at=now() where user_id=$1", [h.userId]);
  await q("select public.give_item($1,'pocao_mana',2)", [h.userId]);
  await q("select public.give_item($1,'pocao_stamina',1)", [h.userId]);
  r = await call(useItem, h.userId, { itemId: "pocao_mana" });
  const c3 = await ch(h.userId);
  ok(r.status === 200 && r.json.kind === "mp" && c3.mp === r.json.restored && Number(r.json.restored) > 0, `Poção de Mana: +${r.json.restored} de mana`);
  r = await call(useItem, h.userId, { itemId: "pocao_stamina" });
  ok(r.status === 200 && (await ch(h.userId)).sp === r.json.restored, `Poção de Stamina: +${r.json.restored} de stamina`);
  ok((await call(useItem, h.userId, { itemId: "pocao_stamina" })).json.error === "no_item", "sem poção de stamina: recusado");
  await q("update characters set mp=null where user_id=$1", [h.userId]);
  ok((await call(useItem, h.userId, { itemId: "pocao_mana" })).json.error === "res_full", "mana cheia: poção recusada e não gasta");
  ok(await qty(h.userId, "pocao_mana") === 1, "a poção recusada continua no inventário");

  // ── Poção de mana dentro da luta ──
  await q("update characters set mp=0, mp_updated_at=now(), energy=100 where user_id=$1", [h.userId]);
  await healHero(h.userId);
  await call(battleStart, h.userId, { enemyId: "sombra_fraca" });
  r = await call(battleAction, h.userId, { action: "potion_mp" });
  const log = (r.json.state as { log: { action: string; potion?: string; mp?: number }[] }).log.find((l) => l.action === "potion");
  ok(r.status === 200 && log?.potion === "mp" && (log.mp ?? 0) > 0 && await qty(h.userId, "pocao_mana") === 0, `luta: Poção de Mana (+${log?.mp} 💧) gasta do inventário`);
  await call(battleFlee, h.userId, {});

  // ── Alquimia ──
  const al = await makeHero({ race: "humano", level: 4, gold: 10000 });
  ok((await call(alchemy, al.userId, {})).json.error === "level_too_low", "Alquimia 2 pede herói nível 5");
  await q("update characters set level=20 where user_id=$1", [al.userId]);
  for (let i = 0; i < 4; i++) await call(alchemy, al.userId, {});
  const gold = Number((await q("select gold from wallets where user_id=$1", [al.userId]))[0].gold);
  ok((await ch(al.userId)).alchemy === 5 && gold === 10000 - ALCHEMY.cost.reduce((a, b) => a + b, 0), `Alquimia 1→5 cobrou ${10000 - gold} de ouro`);
  ok((await call(alchemy, al.userId, {})).json.error === "alchemy_max", "Alquimia 5: não passa do máximo");
  await q("update characters set hp=10, hp_updated_at=now() where user_id=$1", [al.userId]);
  await q("select public.give_item($1,'pocao_vida',1)", [al.userId]);
  r = await call(useItem, al.userId, { itemId: "pocao_vida" });
  const maxHp = (await ch(al.userId)).hp - 10 === r.json.heal;
  ok(r.status === 200 && Number(r.json.heal) > 60 && maxHp, `Poção de Vida com Alquimia 5 curou ${r.json.heal} (antes: 60)`);

  // ── PvP: quem desafia gasta vida/mana/stamina; temporada e prêmio ──
  const a = await makeHero({ race: "gronar", level: 8 });
  const b = await makeHero({ race: "humano", level: 8 });
  await q("update characters set energy=100 where user_id in ($1,$2)", [a.userId, b.userId]);
  await q("update characters set hp=5, hp_updated_at=now() where user_id=$1", [a.userId]);
  ok((await call(pvp, a.userId, { opponent: (await ch(b.userId)).name })).json.error === "hp_too_low", "PvP: vida baixa demais para desafiar");
  await healHero(a.userId);
  const cur = seasonStart(), prev = previousSeasonStart();
  const fight = await call(pvp, a.userId, { opponent: (await ch(b.userId)).name });
  const ca = await ch(a.userId), cb = await ch(b.userId);
  ok(fight.status === 200, `PvP: duelo ${fight.json.won ? "vencido" : "perdido"}`);
  ok(ca.hp < (fight.json.me as { maxHp: number }).maxHp && ca.sp !== null, `PvP: desafiante sai com vida/stamina gastas (vida ${ca.hp}, stamina ${ca.sp})`);
  ok(cb.mp === null && cb.sp === null, "PvP: o defensor não perde mana/stamina");
  ok(ca.pvp_season === cur && cb.pvp_season === cur && ca.pvp_season_wins + ca.pvp_season_losses === 1, "PvP: os dois entram na temporada atual");

  // Temporada anterior: c terminou em 1º com 6 duelos; d tem só 3 (não ganha prêmio).
  const c = await makeHero({ race: "elfo", level: 8 });
  const d = await makeHero({ race: "anao", level: 8 });
  await q("update characters set pvp_season=$2, pvp_rating=1400, pvp_season_wins=5, pvp_season_losses=1 where user_id=$1", [c.userId, prev]);
  await q("update characters set pvp_season=$2, pvp_rating=1500, pvp_season_wins=3, pvp_season_losses=0 where user_id=$1", [d.userId, prev]);
  const board = await rankingGet(c.userId) as { rows: { name: string }[]; lastSeason: { pos: number; reward: { gems: number } | null; claimed: boolean } | null; me: unknown };
  ok(board.lastSeason?.pos === 1 && board.lastSeason.reward?.gems === 150 && !board.lastSeason.claimed, "temporada passada: 1º lugar (quem tem < 5 duelos não conta)");
  ok(!board.rows.some((x) => x.name === (c as unknown as { name?: string }).name) && board.me === null, "temporada nova: quem não lutou ainda não aparece");
  const dBoard = await rankingGet(d.userId) as { lastSeason: unknown };
  ok(dBoard.lastSeason === null, "3 duelos: sem prêmio");

  // c luta na temporada nova: o registro antigo vai para o arquivo e o rating volta a 1000 (± o duelo).
  await healHero(c.userId);
  await q("update characters set energy=100 where user_id=$1", [c.userId]);
  await call(pvp, c.userId, { opponent: (await ch(d.userId)).name });
  const cc = await ch(c.userId), cd = await ch(d.userId);
  const arch = await q("select * from pvp_season_results where season=$1 and user_id in ($2,$3)", [prev, c.userId, d.userId]);
  ok(cc.pvp_season === cur && Math.abs(cc.pvp_rating - 1000) <= 32 && cc.pvp_season_wins + cc.pvp_season_losses === 1, `virada: rating de volta a ~1000 (${cc.pvp_rating})`);
  ok(arch.length === 2 && arch.some((x) => x.user_id === c.userId && x.rating === 1400) && Math.abs(cd.pvp_rating - 1000) <= 32, "virada: resultados antigos arquivados");
  const after = await rankingGet(c.userId) as { lastSeason: { pos: number } | null };
  ok(after.lastSeason?.pos === 1, "depois da virada o 1º lugar da temporada passada continua valendo");

  r = await call(pvpClaim, c.userId, {});
  const gems = Number((await q("select gems from wallets where user_id=$1", [c.userId]))[0].gems);
  const title = await q("select 1 from owned_cosmetics where user_id=$1 and cosmetic_id='title_gladiador'", [c.userId]);
  ok(r.status === 200 && gems >= 150 && title.length === 1, "prêmio do 1º: 💎150 + título Gladiador de Aethelgard");
  ok((await call(pvpClaim, c.userId, {})).json.error === "already_claimed", "prêmio não sai duas vezes");
  ok((await call(pvpClaim, d.userId, {})).json.error === "goal_incomplete", "sem duelos suficientes: sem prêmio");
  await pool.end();
}
main().catch((e) => { console.error(e); process.exit(1); });
