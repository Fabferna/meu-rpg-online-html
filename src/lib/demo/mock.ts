"use client";
// Modo demonstração: dados falsos e API simulada NO NAVEGADOR, para mostrar
// o jogo sem backend. Nada aqui afeta contas reais.
import type { PlayerState } from "@/lib/game/state";
import { COSMETICS, CONVENIENCE, todaysDeals, secondsToUtcMidnight } from "@/lib/shop/catalog";
import { ACHIEVEMENTS, DAILY_BONUS, DAILY_GOALS } from "@/lib/game/goals";
import { collectorOrders } from "@/lib/game/collector";
import { guildPerks, guildPerms } from "@/lib/game/guilds";
import { ITEM_BY_ID } from "@/lib/game/items";
import { demoAct, demoBattle, demoFlee, demoStart } from "./battle";

export function demoState(): PlayerState {
  return {
    character: {
      name: "Kaelen", race: "humano", raceName: "Humano", region: "sylvandell", regionName: "Sylvandell", gender: "male",
      portrait: "/assets/guerreiro_fantastico_determinado.webp", level: 6, xp: 80, xpToNext: 175, attributePoints: 3,
      attributes: { str: 14, dex: 12, con: 12, intel: 10, wis: 10, cha: 10 }, hp: 170, maxHp: 196, energy: 41, maxEnergy: 74, nextEnergyInSec: 120,
      mp: 34, maxMp: 52, sp: 41, maxSp: 47, nextMpInSec: 12, nextSpInSec: 7, alchemy: 2,
      pvpRating: 1048, pvpWins: 5, pvpLosses: 2, pveWins: 23, frame: "frame_arcano", title: "Caçador de Sombras", skin: null, loadout: { lv: { h_adaptavel: 2, h_demolidor: 1, h_estandarte: 1 }, eq: ["h_adaptavel", "h_demolidor"] }, xpBoostUntil: null, element: "fogo", talents: { f_lamina: 4, b_ferro: 2 }, storyTrail: 1, storyChapter: 3,
    },
    wallet: { gold: 1840, gems: 120 },
    quest: null,
    battle: null,
    inventory: [
      { id: "i1", itemId: "espada_curta", qty: 1, equipped: true, slot: "weapon", upgrade: 4, name: "Espada Curta Funcional", kind: "weapon", rarity: "common", data: { atk: 4, image: "/assets/espada_curta_funcional.webp" } },
      { id: "i2", itemId: "peitoral_anao", qty: 1, equipped: true, slot: "armor", upgrade: 0, name: "Peitoral de Placas Anão", kind: "armor", rarity: "epic", data: { def: 8, con: 2, image: "/assets/peitoral_de_placas_anao.webp" } },
      { id: "i3", itemId: "arco_elfico", qty: 1, equipped: false, slot: "weapon", upgrade: 0, name: "Arco Élfico Elegante", kind: "weapon", rarity: "rare", data: { atk: 7, dex: 2, image: "/assets/arco_elfico_elegante.webp" } },
      { id: "i4", itemId: "amuleto_serpente", qty: 1, equipped: false, slot: "accessory", upgrade: 0, name: "Amuleto da Serpente Sinistra", kind: "accessory", rarity: "legendary", data: { atk: 4, def: 3, intel: 3, image: "/assets/amuleto_da_serpente_sinistra.webp" } },
      { id: "i5", itemId: "pocao_vida", qty: 6, equipped: false, slot: null, upgrade: 0, name: "Poção de Vida", kind: "consumable", rarity: "common", data: { heal: 60, image: "/assets/shop/potion_hp.webp" } },
      { id: "i5m", itemId: "pocao_mana", qty: 3, equipped: false, slot: null, upgrade: 0, name: "Poção de Mana", kind: "consumable", rarity: "common", data: { restore: "mp", image: "/assets/shop/potion_mp.webp" } },
      { id: "i5s", itemId: "pocao_stamina", qty: 2, equipped: false, slot: null, upgrade: 0, name: "Poção de Stamina", kind: "consumable", rarity: "common", data: { restore: "sp", image: "/assets/shop/potion_sp.webp" } },
      { id: "i8", itemId: "bau_cripta", qty: 1, equipped: false, slot: null, upgrade: 0, name: "Baú da Cripta", kind: "consumable", rarity: "rare", data: { image: "/assets/items/tier/bau_masmorra.webp" } },
      { id: "i9", itemId: "elixir_xp_2h", qty: 1, equipped: false, slot: null, upgrade: 0, name: "Elixir da Sabedoria (2h)", kind: "consumable", rarity: "epic", data: { image: "/assets/items/tier/elixir_sabedoria.webp" } },
    ],
    guild: { id: "g1", name: "Ordem da Chama", tag: "ODC", level: 3, role: "leader" },
    pet: { petId: "lobo", level: 3 },
    daily: { hunts: 12, quests: 3, huntRefills: 0, huntLimit: 30, questRefills: 0, questLimit: 30, duels: 4, duelRefills: 0, duelLimit: 15, rareFights: 1, rareLimit: 5, rarePending: "rare_lobo_corrompido", blessedUntil: new Date(Date.now() + 15 * 3600_000).toISOString(), blessChance: 0.1, blessRolled: true },
    serverTime: new Date().toISOString(),
  };
}

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

export function installDemoFetch() {
  if ((window as unknown as { __demo?: boolean }).__demo) return;
  (window as unknown as { __demo?: boolean }).__demo = true;
  const real = window.fetch.bind(window);
  window.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = typeof input === "string" ? input : input instanceof URL ? input.pathname : input.url;
    if (!url.startsWith("/api/")) return real(input, init);
    // Caçada jogável na demonstração (simulada aqui; nada é salvo).
    if (url === "/api/battle/start") return json(demoStart(JSON.parse(String(init?.body ?? "{}")).enemyId, demoState()));
    if (url === "/api/rare/start") return json(demoStart(demoState().daily.rarePending ?? "", demoState()));
    if (url === "/api/battle/action") { const r = demoAct(JSON.parse(String(init?.body ?? "{}")).action); return r ? json(r) : json({ error: "demo" }, 403); }
    if (url === "/api/battle/flee") { demoFlee(); return json({ ok: true }); }
    if ((init?.method ?? "GET") !== "GET") return json({ error: "demo" }, 403);
    if (url === "/api/stats") return json({ registered: 12480, online: 137 });
    if (url === "/api/characters") return json({
      active: { name: "Kaelen", raceName: "Humano", level: 6, portrait: "/assets/aventureiro_de_aethelgard.webp" },
      stashed: [{ id: "demo", name: "Lyra", raceName: "Elfo de Sylvandell", level: 3, portrait: "/assets/elfo_de_sylvandell_mulher.webp" }],
      slots: 2, maxSlots: 5, slotPrice: 200,
    });
    if (url === "/api/state") return json({ ...demoState(), battle: demoBattle(), serverTime: new Date().toISOString() });
    if (url === "/api/map/state") return json(demoMap());
    if (url === "/api/pvp/opponents") return json({ opponents: [
      { name: "Lyra", level: 7, rating: 1102, wins: 9, losses: 3, raceName: "Elfo de Sylvandell", portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_dragao", title: "Lenda de Aethelgard" },
      { name: "Gromak", level: 5, rating: 1010, wins: 4, losses: 4, raceName: "Gronar", portrait: "/assets/retratodegronar.webp", frame: null, title: null },
      { name: "Thorin", level: 6, rating: 990, wins: 3, losses: 5, raceName: "Anão das Montanhas", portrait: "/assets/anaodasrochosas.webp", frame: "frame_bronze", title: "O Destemido" },
    ] });
    if (url === "/api/ranking?scope=week") return json({
      week: "", endsInSec: 3 * 86400 + 5000,
      rows: [
        { pos: 1, name: "Lyra", raceName: "Elfo de Sylvandell", level: 7, score: 214, portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_dragao", title: "Lenda de Aethelgard" },
        { pos: 2, name: "Kaelen", raceName: "Humano", level: 6, score: 168, portrait: "/assets/guerreiro_fantastico_determinado.webp", frame: "frame_arcano", title: "Caçador de Sombras" },
        { pos: 3, name: "Gromak", raceName: "Gronar", level: 5, score: 97, portrait: "/assets/retratodegronar.webp", frame: null, title: null },
        { pos: 4, name: "Thorin", raceName: "Anão das Montanhas", level: 6, score: 54, portrait: "/assets/anaodasrochosas.webp", frame: "frame_bronze", title: "O Destemido" },
      ],
      me: { pos: 2, score: 168, reward: { maxRank: 3, label: "2º–3º", gems: 50, gold: 1000 } },
      lastWeek: { week: "", pos: 4, score: 120, reward: { maxRank: 10, label: "4º–10º", gems: 20, gold: 500 }, claimed: false },
    });
    if (url.startsWith("/api/ranking")) return json({ rows: [
      { pos: 1, name: "Lyra", raceName: "Elfo de Sylvandell", level: 7, pvp_rating: 1102, pvp_wins: 9, pvp_losses: 3, portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_dragao", title: "Lenda de Aethelgard" },
      { pos: 2, name: "Kaelen", raceName: "Humano", level: 6, pvp_rating: 1048, pvp_wins: 5, pvp_losses: 2, portrait: "/assets/guerreiro_fantastico_determinado.webp", frame: "frame_arcano", title: "Caçador de Sombras" },
      { pos: 3, name: "Gromak", raceName: "Gronar", level: 5, pvp_rating: 1010, pvp_wins: 4, pvp_losses: 4, portrait: "/assets/retratodegronar.webp", frame: null, title: null },
    ], season: "2026-11-30", endsInSec: 6 * 86400 + 3600, minDuels: 5,
    me: { pos: 2, rating: 1048, duels: 7, reward: { maxRank: 3, label: "2º–3º", gems: 75, gold: 1500 } },
    lastSeason: { season: "2026-11-16", pos: 4, rating: 1066, reward: { maxRank: 10, label: "4º–10º", gems: 30, gold: 700 }, claimed: false } });
    if (url === "/api/pass") {
      const now = new Date(); const y = now.getUTCFullYear(), m = now.getUTCMonth();
      return json({ season: { id: "", name: new Date(Date.UTC(y, m, 1)).toLocaleDateString("pt-BR", { month: "long", year: "numeric", timeZone: "UTC" }), endsInSec: Math.floor((Date.UTC(y, m + 1, 1) - now.getTime()) / 1000) },
        points: 1260, tier: 12, premium: false, claimed: ["1:free", "2:free", "3:free", "4:free", "5:free", "6:free", "7:free", "8:free", "9:free"] });
    }
    if (url === "/api/pets") return json({ pets: [{ pet_id: "lobo", level: 3, active: true }, { pet_id: "coruja", level: 1, active: false }] });
    if (url === "/api/dungeons") return json({ limit: 1, premium: false, left: { cripta: 1, minas: 1, fortaleza: 1 } });
    if (url === "/api/events") return json({ events: [{ id: "fim_de_semana_xp", name: "Fim de Semana Heroico", description: "XP em dobro todo sábado e domingo!", kind: "xp", multiplier: 2, endsAt: new Date(Date.now() + 30 * 3600_000).toISOString() }] });
    if (url.startsWith("/api/profile")) return json({
      name: "Lyra", level: 7, raceName: "Elfo de Sylvandell", portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_dragao", title: "Lenda de Aethelgard", online: true,
      pvpRating: 1102, pvpWins: 9, pvpLosses: 3, pveWins: 41, storyChapter: 4, bossesSlain: 3, questsDone: 12,
      gear: [{ item_id: "arco_elfico", slot: "weapon", upgrade: 2 }], pet: { pet_id: "coruja", level: 2 },
      guild: { name: "Ordem da Chama", tag: "ODC", role: "officer" }, me: false, friend: "none" });
    if (url === "/api/world-boss") {
      const n = new Date(); const start = new Date(n.getTime() - 20 * 60_000), end = new Date(n.getTime() + 40 * 60_000);
      return json({ day: "", open: true, startsAt: start.toISOString(), endsAt: end.toISOString(), nextStartsAt: new Date(n.getTime() + 86_400_000).toISOString(),
        boss: { id: "behemoth", name: "Behemoth Rubro", image: "/assets/raids/world_behemoth-v2.webp", lore: "Uma fera colossal de carapaça rachada por lava. Cada passo seu abre fendas de fogo pelo reino." },
        hp: 41250, maxHp: 96000, defeated: false, participants: 38, myDamage: 1840, myAttacks: 2, myPos: 6, claimed: false, attacksLeft: 3, canClaim: false,
        ranking: [{ pos: 1, name: "Lyra", damage: 4210, me: false }, { pos: 2, name: "Thorin", damage: 3980, me: false }, { pos: 3, name: "Gromak", damage: 3120, me: false },
          { pos: 4, name: "Mirelle", damage: 2650, me: false }, { pos: 5, name: "Aldric", damage: 2210, me: false }, { pos: 6, name: "Kaelen", damage: 1840, me: true }] });
    }
    if (url === "/api/guild-boss") return json({ guild: true, attacksLeft: 2, previous: null, current: {
      week: "", boss: { id: "dragao", name: "Dragão Ancestral", image: "/assets/raids/dragao-v2.webp", lore: "Desperto sob as ruínas de Valerion, cospe fogo que derrete muralhas." },
      hp: 9420, maxHp: 20000, defeated: false, myDamage: 3120, claimed: false, isTop: true,
      ranking: [{ pos: 1, name: "Kaelen", damage: 3120, attacks: 4, me: true }, { pos: 2, name: "Lyra", damage: 2980, attacks: 4, me: false },
        { pos: 3, name: "Thorin", damage: 2650, attacks: 3, me: false }, { pos: 4, name: "Mirelle", damage: 1830, attacks: 2, me: false }] } });
    if (url === "/api/guild-war") return json({ endsInSec: 3 * 86400 + 4000, claimable: { pos: 2, gems: 20, gold: 600 },
      mine: { pos: 2, name: "Ordem da Chama", tag: "ODC", level: 3, score: 412, mine: true },
      rows: [{ pos: 1, name: "Lâminas do Deserto", tag: "LDD", level: 5, score: 688, mine: false }, { pos: 2, name: "Ordem da Chama", tag: "ODC", level: 3, score: 412, mine: true },
        { pos: 3, name: "Filhos da Montanha", tag: "FDM", level: 2, score: 230, mine: false }] });
    if (url === "/api/guild-expeditions") {
      const at = (min: number) => new Date(Date.now() + min * 60000).toISOString();
      return json({ guild: true, level: 6, treasury: 8650, canOrganize: true, myPower: 412, myRace: "humano", busy: true, activeCount: 2, serverTime: new Date().toISOString(),
        ready: [{ id: "x3", key: "trilha_lobos", strategy: "balanced", phase: "done", cost: 600, createdAt: at(-40), departsAt: at(-35), endsAt: at(-20), organizer: "Lyra", mine: false, joined: true, claimed: false, reward: null,
          outcome: "triumph", power: 980, report: ["O grupo pegou {foe} de surpresa e não deu chance de reação.", "No caminho de volta ainda acharam um esconderijo cheio de suprimentos."],
          members: [{ name: "Lyra", race: "elfo", level: 7, power: 520, me: false, claimed: true }, { name: "Kaelen", race: "humano", level: 6, power: 412, me: true, claimed: false }] }],
        open: [
          { id: "x1", key: "caravana_ambar", strategy: "bold", phase: "lobby", cost: 2800, createdAt: at(-2), departsAt: at(3.2), endsAt: at(63.2), organizer: "Lyra", mine: false, joined: false, claimed: false, reward: null, outcome: null, power: null, report: [],
            members: [{ name: "Lyra", race: "elfo", level: 7, power: 520, me: false, claimed: false }, { name: "Thorin", race: "anao", level: 6, power: 465, me: false, claimed: false }, { name: "Gromak", race: "gronar", level: 5, power: 390, me: false, claimed: false }] },
          { id: "x2", key: "ninho_harpias", strategy: "cautious", phase: "running", cost: 1400, createdAt: at(-17), departsAt: at(-12), endsAt: at(18), organizer: "Kaelen", mine: true, joined: true, claimed: false, reward: null, outcome: null, power: null, report: [],
            members: [{ name: "Kaelen", race: "humano", level: 6, power: 412, me: true, claimed: false }, { name: "Mirelle", race: "aetheliano", level: 5, power: 380, me: false, claimed: false }] },
        ],
        history: [{ id: "x0", key: "trilha_lobos", strategy: "balanced", phase: "done", cost: 600, createdAt: at(-300), departsAt: at(-295), endsAt: at(-280), organizer: "Kaelen", mine: true, joined: true, claimed: true,
          reward: { xp: 120, gold: 90, levelUps: 0, items: [{ item: "pocao_vida", qty: 2, name: "Poção de Vida", image: ITEM_BY_ID.pocao_vida.image, rarity: "common" }] }, outcome: "success", power: 412, report: [],
          members: [{ name: "Kaelen", race: "humano", level: 6, power: 412, me: true, claimed: true }] }] });
    }
    if (url.startsWith("/api/guilds/mine")) return json({ guild: {
      id: "g1", name: "Ordem da Chama", tag: "ODC", description: "Caçadores de sombras de Valerion. Ativos todo dia, foco em chefes e Arena!", level: 3, xp: 1240, treasury: 8650, limit: guildPerks(3).memberLimit, myRole: "leader", private: true,
      perms: guildPerms("leader"), perks: guildPerks(3), nextPerks: guildPerks(4),
      vault: {
        slots: guildPerks(3).vaultSlots, lockedUntil: null,
        items: [
          { id: "v1", itemId: "elmo_ferro", qty: 1, upgrade: 3, name: "Elmo de Ferro", kind: "armor", rarity: "rare", image: ITEM_BY_ID.elmo_ferro.image, slot: "helmet", fee: 149 },
          { id: "v2", itemId: "espada_capitao", qty: 1, upgrade: 0, name: "Espada do Capitão", kind: "weapon", rarity: "epic", image: ITEM_BY_ID.espada_capitao.image, slot: "weapon", fee: 550 },
          { id: "v3", itemId: "pocao_vida", qty: 12, upgrade: 0, name: "Poção de Vida", kind: "consumable", rarity: "common", image: ITEM_BY_ID.pocao_vida.image, slot: null, fee: 10 },
        ],
        log: [
          { id: 3, name: "Lyra", action: "withdraw", item: "Arco Longo", qty: 1, upgrade: 2, fee: 180, at: new Date(Date.now() - 3600_000).toISOString() },
          { id: 2, name: "Thorin", action: "deposit", item: "Elmo de Ferro", qty: 1, upgrade: 3, fee: 0, at: new Date(Date.now() - 2 * 3600_000).toISOString() },
          { id: 1, name: "Kaelen", action: "deposit", item: "Poção de Vida", qty: 12, upgrade: 0, fee: 0, at: new Date(Date.now() - 5 * 3600_000).toISOString() },
        ],
      },
      requests: [
        { name: "Gromak", level: 5, message: "Jogo todo dia à noite e quero ajudar no Chefe do Mundo!", at: new Date().toISOString(), portrait: "/assets/retratodegronar.webp", frame: null },
        { name: "Aria", level: 4, message: "", at: new Date().toISOString(), portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_bronze" },
      ],
      members: [
        { name: "Kaelen", level: 6, role: "leader", contributed: 4200, me: true, portrait: "/assets/guerreiro_fantastico_determinado.webp", frame: "frame_arcano", active: true },
        { name: "Lyra", level: 7, role: "officer", contributed: 2900, me: false, portrait: "/assets/elfo_de_sylvandell_mulher.webp", frame: "frame_dragao", active: true },
        { name: "Thorin", level: 6, role: "squad_leader", contributed: 1050, me: false, portrait: "/assets/anaodasrochosas.webp", frame: "frame_bronze", active: false },
        { name: "Mirelle", level: 5, role: "member", contributed: 500, me: false, portrait: "/assets/retrato_aetheliana.webp", frame: null, active: true },
      ] } });
    if (url.startsWith("/api/guilds")) return json({ guilds: [
      { id: "g1", name: "Ordem da Chama", tag: "ODC", description: "Caçadores de sombras de Valerion.", level: 3, limit: 20, members: 4, private: true, requested: true },
      { id: "g2", name: "Lâminas do Deserto", tag: "LDD", description: "PVP todo dia às 21h.", level: 5, limit: 20, members: 17, private: true, requested: false },
      { id: "g3", name: "Filhos da Montanha", tag: "FDM", description: "Anões e amigos. Iniciantes bem-vindos!", level: 2, limit: 20, members: 9, private: false, requested: false },
    ] });
    if (url.startsWith("/api/chat")) {
      const guild = url.includes("channel=guild");
      const now = Date.now();
      const m = (id: number, name: string, body: string, ago: number, extra: object = {}) => ({ id, channel: guild ? "guild:g1" : "global", name, body, created_at: new Date(now - ago * 60000).toISOString(), tag: null, title: null, frame: null, ...extra });
      return json({ messages: guild ? [
        m(11, "Lyra", "Bora derrubar o Mestre dos Rituais hoje?", 14, { tag: "ODC", frame: "frame_dragao" }),
        m(12, "Thorin", "Tô dentro, só terminar a missão", 12, { tag: "ODC", frame: "frame_bronze" }),
        m(13, "Kaelen", "Doei 1000 pro cofre, falta pouco pro nível 4 da guilda!", 5, { tag: "ODC", frame: "frame_arcano" }),
      ] : [
        m(1, "Gromak", "alguém sabe onde dropa o Amuleto da Serpente?", 30),
        m(2, "Lyra", "Chefes de nível alto, tipo o Lorde Vorlag", 28, { tag: "ODC", title: "title_lenda", frame: "frame_dragao" }),
        m(3, "Bran", "valeu! e qual raça vocês acham melhor pra PVP?", 9),
        m(4, "Thorin", "Anão com Pele de Pedra aguenta tudo 😄", 7, { tag: "ODC", frame: "frame_bronze" }),
      ] });
    }
    if (url === "/api/referrals") return json({ code: "Kaelen", paid: 1, maxPaid: 10, invited: [
      { idx: 0, name: "Thorin", level: 6, claimed: true, ready: true },
      { idx: 1, name: "Mirelle", level: 5, claimed: false, ready: true },
      { idx: 2, name: "Bran", level: 2, claimed: false, ready: false },
    ] });
    if (url === "/api/goals") {
      const prog: Record<string, number> = { quests: 2, hunts: 3, arena: 1, energy: 60 };
      const stats: Record<string, number> = { level: 6, pve_wins: 23, pvp_wins: 5, quests_done: 14, bosses_slain: 0 };
      return json({
        day: new Date().toISOString().slice(0, 10),
        daily: DAILY_GOALS.map((g) => ({ ...g, progress: Math.min(g.target, prog[g.id] ?? 0), claimed: g.id === "quests" })),
        bonus: { ...DAILY_BONUS, ready: false, claimed: false },
        achievements: ACHIEVEMENTS.map((a) => ({ ...a, progress: Math.min(a.target, stats[a.stat] ?? 0), claimed: a.id === "level_5" })),
        collector: collectorOrders(new Date().toISOString().slice(0, 10), stats.level).map((o) => ({ ...o, claimed: false })),
      });
    }
    if (url === "/api/cosmetics") return json({
      owned: ["frame_arcano", "frame_bronze", "title_cacador", "title_fiel", "title_matador", "skin_kaelen"],
      equipped: { frame: "frame_arcano", title: "title_cacador", skin: null },
    });
    if (url === "/api/shop") return json({
      owned: ["frame_arcano", "title_cacador"], equipped: { frame: "frame_arcano", title: "title_cacador", skin: null }, xpBoostUntil: null, energyRefillPrice: 10,
      convenience: CONVENIENCE.map((d) => ({ ...d, boughtToday: 0 })),
      daily: { deals: todaysDeals().map((d) => ({ ...d, boughtToday: 0 })), resetsInSec: secondsToUtcMidnight() },
      limited: [
        { id: "o1", cosmetic: COSMETICS.find((c) => c.id === "frame_dragao"), priceGems: 400, stockLeft: 137, stockTotal: 500, endsAt: new Date(Date.now() + 4.3 * 86400000).toISOString(), mine: 0, perUser: 1 },
        { id: "o2", cosmetic: COSMETICS.find((c) => c.id === "skin_vorlag"), priceGems: 900, stockLeft: 22, stockTotal: 200, endsAt: new Date(Date.now() + 4.3 * 86400000).toISOString(), mine: 0, perUser: 1 },
      ],
      starterAvailable: true, firstPurchaseBonus: true, login: { claimedToday: false, streak: 2 }, providers: { stripe: true, mercadopago: true, dev: false },
    });
    return json({ error: "demo" }, 403);
  }) as typeof fetch;
}

/** Mapa da demonstração: Trilha dos Vultos (PvP) com alguns heróis e criaturas. */
function demoMap() {
  const p = (userId: string, name: string, level: number, raceName: string, portrait: string, extra: Record<string, unknown> = {}) => ({
    userId, name, level, raceName, portrait, title: null, guild: null, pet: null, status: "free", online: true, hpPct: 1, attackable: true, ...extra,
  });
  return {
    me: { userId: "demo", name: "Kaelen", level: 9, hp: 180, maxHp: 220, energy: 40, status: "free", recoverInSec: 0, carried: 12, banked: 35,
      shieldUntil: null, recoveringUntil: null, recallAt: null, recallReadyAt: null, duelId: null, huntsToday: 4 },
    pos: { region: "sylvandell", x: 0, y: 1 },
    tile: { name: "Trilha dos Vultos", zone: "pvp", gateway: null, dungeon: null, boss: false },
    players: [
      p("demo", "Kaelen", 9, "Humano", "/assets/guerreiro_fantastico_determinado.webp", { attackable: false, reason: "self" }),
      p("d1", "Lyra", 10, "Elfo de Sylvandell", "/assets/elfo_de_sylvandell_mulher.webp", { title: "Lenda de Aethelgard", guild: "[LUA] Guardiões da Lua", pet: { id: "coruja", name: "Coruja Arcana", image: null, level: 3 } }),
      p("d2", "Gromak", 11, "Gronar", "/assets/retratodegronar.webp", { status: "combat", attackable: false, reason: "map_target_busy" }),
      p("d3", "Thorin", 8, "Anão das Montanhas", "/assets/anaodasrochosas.webp", { status: "recovering", hpPct: 0.2, title: "O Destemido" }),
    ],
    spawns: [
      { slot: 0, spot: 3, enemyId: "vulto_menor", name: "Vulto Menor", image: "/assets/enemies/vulto_menor-hd.webp", level: 9 },
      { slot: 1, spot: 18, enemyId: "vulto_menor", name: "Vulto Menor", image: "/assets/enemies/vulto_menor-hd.webp", level: 9 },
    ],
    boss: { id: "javali_anciao", name: "Javali Ancião do Carvalho", image: "/assets/enemies/javali_anciao.webp", minLevel: 6, maxHp: 15000, hp: 9200,
      open: true, here: false, tile: { x: 2, y: 2 }, endsAt: new Date(Date.now() + 18 * 60_000).toISOString(), nextAt: new Date(Date.now() + 2 * 3600_000).toISOString() },
    counts: { "0:1": 4, "1:1": 7, "2:0": 1 },
    missions: [
      { id: "map_pvp", title: "Derrote 5 jogadores no mapa", icon: "⚔️", target: 5, progress: 2, claimed: false, fragments: 30, gold: 0, gems: 5 },
      { id: "map_hunt", title: "Cace 15 criaturas no mapa", icon: "🐾", target: 15, progress: 15, claimed: false, fragments: 20, gold: 200, gems: 0 },
      { id: "map_explore", title: "Ande 20 quadros pelo mapa", icon: "🧭", target: 20, progress: 20, claimed: true, fragments: 10, gold: 100, gems: 0 },
    ],
    unlocked: ["valerion", "sylvandell"],
    rules: {},
    serverNow: new Date().toISOString(),
  };
}
