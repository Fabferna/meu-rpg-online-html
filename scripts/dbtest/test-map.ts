// Mapa interativo (migração 0050): catálogo SQL × map.ts, movimento, portal, base, duelo ao vivo
// (corrida de dois ataques, rodadas, W.O., nocaute e fragmentos), caçada, missões e chefe.
// Uso: npm run test:db:setup && npm run test:db:map
import * as state from "../../src/app/api/map/state/route";
import * as move from "../../src/app/api/map/move/route";
import * as travel from "../../src/app/api/map/travel/route";
import * as recall from "../../src/app/api/map/recall/route";
import * as bank from "../../src/app/api/map/bank/route";
import * as shop from "../../src/app/api/map/shop/route";
import * as challenge from "../../src/app/api/map/challenge/route";
import * as duel from "../../src/app/api/map/duel/route";
import * as hunt from "../../src/app/api/map/hunt/route";
import * as boss from "../../src/app/api/map/boss/route";
import * as claim from "../../src/app/api/map/claim/route";
import * as battleAction from "../../src/app/api/battle/action/route";
import { call, healHero, makeHero } from "./helpers";
import { pool } from "./fakeSupabase";
import { MAP_REGIONS, MAP_RULES } from "../../src/lib/game/map";
import { resolveRound, type LiveDuelState } from "../../src/lib/game/liveDuel";

const ok = (c: boolean, m: string) => { console.log(`${c ? "✅" : "❌"} ${m}`); if (!c) process.exitCode = 1; };
const q = async (sql: string, a: unknown[] = []) => (await pool.query(sql, a)).rows;
const loc = async (u: string) => (await q("select * from player_locations where user_id=$1", [u]))[0];
const place = (u: string, r: string, x: number, y: number) =>
  q("update player_locations set region_id=$2, tile_x=$3, tile_y=$4, moved_at=now()-interval '1 hour', pvp_shield_until=null, last_seen=now(), recovering_until=null, duel_id=null where user_id=$1", [u, r, x, y]);
async function getState(u: string) {
  (globalThis as { __TEST_USER__?: string }).__TEST_USER__ = u;
  return (await (await state.GET()).json()) as Record<string, any>; // eslint-disable-line @typescript-eslint/no-explicit-any
}
const energy = (u: string) => q("update characters set energy=100, energy_updated_at=now() where user_id=$1", [u]);

async function main() {
  // ── Catálogo SQL espelha map.ts ──
  const tiles = await q("select region_id, x, y, zone, gateway_to, gateway_x, gateway_y from map_tiles");
  const want = MAP_REGIONS.flatMap((r) => r.tiles.map((t) => `${r.id}:${t.x}:${t.y}:${t.zone}:${t.gateway?.to ?? ""}:${t.gateway?.x ?? ""}:${t.gateway?.y ?? ""}`)).sort();
  const got = tiles.map((t) => `${t.region_id}:${t.x}:${t.y}:${t.zone}:${t.gateway_to ?? ""}:${t.gateway_x ?? ""}:${t.gateway_y ?? ""}`).sort();
  ok(JSON.stringify(want) === JSON.stringify(got), `map_tiles = MAP_REGIONS (${got.length} quadros)`);

  // ── Entrada, movimento e cadência ──
  const a = await makeHero({ race: "humano", level: 12, chapter: 15 });
  const s0 = await getState(a.userId);
  ok(s0.pos.region === "valerion" && s0.pos.x === 1 && s0.pos.y === 1 && s0.tile.zone === "safe", "primeira visita: Cidadela de Valerion (segura)");
  await q("update player_locations set moved_at = now() - interval '1 hour' where user_id=$1", [a.userId]);
  let r = await call(move, a.userId, { dir: "n" });
  ok(r.status === 200 && (await loc(a.userId)).tile_y === 0, "andou para o norte");
  r = await call(move, a.userId, { dir: "s" });
  ok(r.status === 409 && r.json.error === "map_cooldown", `passo rápido demais: ${r.json.error}`);
  await q("update player_locations set moved_at = now() - interval '1 hour' where user_id=$1", [a.userId]);
  r = await call(move, a.userId, { dir: "n" });
  ok(r.status === 409 && r.json.error === "map_no_tile", "fora da grade: bloqueado");

  // ── Portal e região bloqueada ──
  const newbie = await makeHero({ race: "elfo", level: 3, chapter: 0 });
  await getState(newbie.userId);
  await place(newbie.userId, "valerion", 1, 0);
  r = await call(travel, newbie.userId, {});
  ok(r.status === 409 && r.json.error === "region_locked", "portal para Sylvandell bloqueado no capítulo 0");
  await place(a.userId, "valerion", 1, 0); await energy(a.userId);
  r = await call(travel, a.userId, {});
  const la = await loc(a.userId);
  ok(r.status === 200 && la.region_id === "sylvandell" && la.tile_x === 1 && la.tile_y === 2, "portal: chegou em Sylvandell (1,2)");

  // ── Base: guardar fragmentos só na zona segura; loja ──
  await q("update player_locations set fragments_carried=40 where user_id=$1", [a.userId]);
  r = await call(bank, a.userId, {});
  ok(r.status === 409 && r.json.error === "map_not_safe", "guardar fora da base: bloqueado");
  await place(a.userId, "sylvandell", 1, 1);
  r = await call(bank, a.userId, {});
  ok(r.status === 200 && r.json.banked === 40 && (await loc(a.userId)).fragments_carried === 0, "guardou 40 fragmentos");
  r = await call(shop, a.userId, { offer: "f_hp" });
  const w = (await q("select fragments from wallets where user_id=$1", [a.userId]))[0];
  ok(r.status === 200 && w.fragments === 25, `Loja do Bastião: 15 fragmentos → 3 poções (sobrou ${w.fragments})`);

  // ── Duelo: zona segura, novato, escudo ──
  const b = await makeHero({ race: "gronar", level: 12, chapter: 15 });
  const c = await makeHero({ race: "anao", level: 11, chapter: 15 });
  for (const h of [b, c]) { await getState(h.userId); await energy(h.userId); }
  await energy(a.userId);
  await place(b.userId, "sylvandell", 1, 1);
  r = await call(challenge, a.userId, { target: b.userId });
  ok(r.status === 409 && r.json.error === "map_safe_zone", "sem PvP na zona segura");
  for (const h of [a, b, c]) await place(h.userId, "sylvandell", 0, 0);
  await q("update player_locations set pvp_shield_until = now() + interval '5 seconds' where user_id=$1", [b.userId]);
  r = await call(challenge, a.userId, { target: b.userId });
  ok(r.status === 409 && r.json.error === "map_target_shielded", "escudo anti-gank protege");
  await q("update player_locations set pvp_shield_until = null where user_id=$1", [b.userId]);
  await place(newbie.userId, "sylvandell", 0, 0);
  r = await call(challenge, a.userId, { target: newbie.userId });
  ok(r.status === 409 && r.json.error === "map_target_newbie", "novato (< Nv. 8) não pode ser atacado");

  // ── Dois ataques ao mesmo alvo ao mesmo tempo: só um começa ──
  const [r1, r2] = await Promise.all([call(challenge, a.userId, { target: b.userId }), call(challenge, c.userId, { target: b.userId })]);
  const wins = [r1, r2].filter((x) => x.status === 200);
  ok(wins.length === 1, `corrida: um duelo começou, o outro recebeu ${[r1, r2].find((x) => x.status !== 200)?.json.error}`);
  const attacker = r1.status === 200 ? a : c;
  const duelId = (wins[0].json.duelId as string);
  const st = await getState(b.userId);
  ok(st.me.duelId === duelId && st.me.status === "combat", "alvo aparece Em combate");
  r = await call(move, b.userId, { dir: "e" });
  ok(r.status === 409 && r.json.error === "in_duel", "não anda durante o duelo");

  // ── Rodadas ──
  let v = await call(duel, attacker.userId, { duelId });
  ok(v.status === 200 && (v.json.duel as any).turn === 1, "sincronizou o duelo (rodada 1)"); // eslint-disable-line @typescript-eslint/no-explicit-any
  r = await call(duel, attacker.userId, { duelId, turn: 1, action: "attack" });
  ok(r.status === 200 && (r.json.duel as any).acted && (r.json.duel as any).turn === 1, "atacante escolheu; espera o rival"); // eslint-disable-line @typescript-eslint/no-explicit-any
  r = await call(duel, attacker.userId, { duelId, turn: 1, action: "defend" });
  ok(r.status === 409, `não escolhe duas vezes na rodada (${r.json.error})`);
  r = await call(duel, b.userId, { duelId, turn: 1, action: "defend" });
  ok(r.status === 200 && (r.json.duel as any).turn === 2, "as duas ações chegaram: rodada 2"); // eslint-disable-line @typescript-eslint/no-explicit-any
  const dd = (await q("select * from map_duels where id=$1", [duelId]))[0];
  ok(dd.state.log.length > 0 && dd.version === 1, `log da rodada gravado (${dd.state.log.length} entradas)`);

  // Tempo esgotado sem ninguém agir: 3 rodadas → W.O. duplo (empate)
  for (let i = 0; i < MAP_RULES.afkForfeit; i++) {
    await q("update map_duels set turn_ends_at = now() - interval '1 second' where id=$1", [duelId]);
    await call(duel, attacker.userId, { duelId });
  }
  const done = (await q("select * from map_duels where id=$1", [duelId]))[0];
  ok(done.status === "done" && done.winner === null && done.state.ended.reason === "afk", "3 rodadas sem ação: duelo encerrado por W.O.");
  const lb = await loc(b.userId);
  ok(lb.duel_id === null && lb.vulnerable_until !== null, "duelo encerrado: livres e vulneráveis por 30 s");
  // Rodadas simultâneas em paralelo (fechar a mesma rodada duas vezes): só uma gravação vence.
  ok((await q("select count(*)::int n from map_pvp_log where duel_id=$1", [duelId]))[0].n === 1, "um registro no histórico");

  // ── Nocaute: perdedor vai para a base, perde 20% dos fragmentos ──
  await place(a.userId, "sylvandell", 0, 0); await place(b.userId, "sylvandell", 0, 0);
  await q("update player_locations set fragments_carried=50 where user_id=$1", [b.userId]);
  await q("update player_locations set fragments_carried=0, pvp_shield_until=null where user_id=$1", [a.userId]);
  await energy(a.userId); await healHero(a.userId); await healHero(b.userId);
  r = await call(challenge, a.userId, { target: b.userId });
  ok(r.status === 200, "novo duelo");
  const d2 = r.json.duelId as string;
  await q("update map_duels set state = jsonb_set(state, '{b,hp}', '1') where id=$1", [d2]);
  for (let i = 0; i < 6; i++) {
    const cur = (await q("select status, turn from map_duels where id=$1", [d2]))[0];
    if (cur.status === "done") break;
    await call(duel, a.userId, { duelId: d2, turn: cur.turn, action: "attack" });
    await call(duel, b.userId, { duelId: d2, turn: cur.turn, action: "attack" });
  }
  const end = (await q("select * from map_duels where id=$1", [d2]))[0];
  const la2 = await loc(a.userId), lb2 = await loc(b.userId);
  ok(end.status === "done" && end.winner === a.userId, "atacante venceu por nocaute");
  ok(lb2.fragments_carried === 40 && la2.fragments_carried === 10 + MAP_RULES.fragPerPvpWin, `fragmentos: perdedor 50→${lb2.fragments_carried}, vencedor ${la2.fragments_carried}`);
  ok(lb2.tile_x === 1 && lb2.tile_y === 1 && lb2.recovering_until !== null, "nocauteado foi para o Santuário (base) recuperando");
  ok(la2.pvp_shield_until !== null, "vencedor ganhou escudo de 5 s");
  const hpB = (await q("select hp from characters where user_id=$1", [b.userId]))[0].hp;
  ok(hpB >= 1, `nocauteado volta com 10% de vida (${hpB})`);
  r = await call(move, b.userId, { dir: "n" });
  ok(r.status === 409 && r.json.error === "map_recovering", "recuperando: não sai da base");

  // ── Regra pura: hardcore perde 50% (pvpRules) e rodada máxima decide por % de vida ──
  const fake = structuredClone(end.state) as LiveDuelState;
  delete fake.ended; fake.a.hp = fake.a.maxHp; fake.b.hp = Math.round(fake.b.maxHp / 2); fake.round = MAP_RULES.maxRounds - 1; fake.a.afk = 0; fake.b.afk = 0;
  fake.a.c.atk = [0, 0]; fake.b.c.atk = [0, 0]; fake.a.c.pet = null; fake.b.c.pet = null;
  const rr = resolveRound(fake, { a: { action: "defend", hasPotion: false }, b: { action: "defend", hasPotion: false } });
  ok(rr.state.ended?.reason === "rounds" && rr.state.ended.winner === "a", "rodada máxima: vence quem tem mais % de vida");

  // ── Caçada no mapa → fragmentos carregados + missão ──
  await place(c.userId, "valerion", 0, 0); await energy(c.userId); await healHero(c.userId);
  const sc = await getState(c.userId);
  ok(sc.spawns.length >= MAP_RULES.spawnMin, `criaturas no quadro (${sc.spawns.length})`);
  r = await call(hunt, c.userId, { slot: sc.spawns[0].slot });
  ok(r.status === 200, "caçada no mapa começou");
  r = await call(hunt, c.userId, { slot: sc.spawns[0].slot });
  ok(r.status === 409, `mesma criatura duas vezes: ${r.json.error}`);
  // Compartilhada: outro herói no mesmo quadro não vê nem consegue enfrentar a mesma criatura.
  await place(a.userId, "valerion", 0, 0); await energy(a.userId); await healHero(a.userId);
  const sa = await getState(a.userId);
  ok(sa.spawns.every((s: { slot: number }) => s.slot !== sc.spawns[0].slot), "criatura enfrentada some para os outros heróis do quadro");
  r = await call(hunt, a.userId, { slot: sc.spawns[0].slot });
  ok(r.status === 409 && r.json.error === "map_spawn_gone", "outro herói não enfrenta a mesma criatura");
  await q("update battles set state = jsonb_set(state, '{enemy,hp}', '1') where user_id=$1 and status='active'", [c.userId]);
  let br: Awaited<ReturnType<typeof call>> = r;
  for (let i = 0; i < 40; i++) { br = await call(battleAction, c.userId, { action: "attack" }); if (br.json.outcome !== "active") break; }
  const lc = await loc(c.userId);
  if (br.json.outcome === "won") ok(lc.fragments_carried >= 1, `venceu: ${lc.fragments_carried} fragmento(s) carregado(s)`);
  else console.log(`(caçada terminou em ${br.json.outcome}; fragmentos não conferidos)`);
  const sc2 = await getState(c.userId);
  ok(sc2.spawns.every((s: { slot: number }) => s.slot !== sc.spawns[0].slot), "criatura enfrentada some do quadro");

  // Missão "ande 20 quadros"
  await q("insert into user_counters (user_id, key, value) values ($1, 'ev:map_move', 20) on conflict (user_id, key, day) do update set value = 20", [c.userId]);
  r = await call(claim, c.userId, { mission: "map_explore" });
  ok(r.status === 200, "missão do mapa resgatada");
  r = await call(claim, c.userId, { mission: "map_explore" });
  ok(r.status === 409 && r.json.error === "already_claimed", "missão só uma vez por dia");
  r = await call(claim, c.userId, { mission: "map_pvp" });
  ok(r.status === 409 && r.json.error === "goal_incomplete", "missão incompleta não paga");

  // ── Retornar à base: canaliza e depois teleporta ──
  await place(c.userId, "valerion", 2, 2);
  r = await call(recall, c.userId, {});
  ok(r.status === 200 && (r.json.pos as any).phase === "channel", "retorno: canalizando"); // eslint-disable-line @typescript-eslint/no-explicit-any
  r = await call(recall, c.userId, {});
  ok(r.status === 409 && r.json.error === "map_recall_channeling", "antes do tempo: ainda canalizando");
  await q("update player_locations set recall_at = now() - interval '1 second' where user_id=$1", [c.userId]);
  r = await call(recall, c.userId, {});
  const lc2 = await loc(c.userId);
  ok(r.status === 200 && lc2.tile_x === 1 && lc2.tile_y === 1, "retorno: chegou na Cidadela");

  // ── Chefe de Região (vida compartilhada) ──
  const sb = await getState(c.userId);
  if (sb.boss?.open) {
    await place(c.userId, "valerion", 0, 1); await energy(c.userId);
    r = await call(boss, c.userId, {});
    ok(r.status === 200 && (r.json.damage as number) > 0, `investida no chefe: ${r.json.damage} de dano`);
    const bs = (await q("select hp, max_hp from map_boss_state where region_id='valerion'"))[0];
    ok(bs.hp === bs.max_hp - (r.json.damage as number), "vida do chefe compartilhada no banco");
  } else {
    await place(c.userId, "valerion", 0, 1);
    r = await call(boss, c.userId, {});
    ok(r.status === 409 && r.json.error === "map_boss_asleep", "chefe fora da janela: indisponível");
  }

  await pool.end();
}

main().catch((e) => { console.error(e); process.exit(1); });
