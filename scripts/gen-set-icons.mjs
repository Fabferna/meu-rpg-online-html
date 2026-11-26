// Gera ícones 256×256 (HTML Canvas, no Chromium do Playwright) para os itens dos conjuntos de classe
// que ainda não têm arte do Canva em public/assets/items/sets/. Não sobrescreve artes existentes.
// Uso: NODE_PATH=$(npm root -g) npx tsx scripts/gen-set-icons.mjs   (--force redesenha tudo)
// Precisa do Playwright (local ou global, achado via NODE_PATH).
import { existsSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { CLASS_SET_ITEMS } from "../src/lib/game/classSets.ts";

// Paleta de cada tema: [metal principal, detalhe, brilho].
const PALETTE = {
  leao_rubro: ["#c9ccd2", "#b3202a", "#f2c14e"], coroa_solar: ["#f4d27a", "#fff6dc", "#ffcf4a"], imperador_dourado: ["#e9b93a", "#6b2a9e", "#ffd86b"],
  guarda_prateada: ["#d8dde5", "#2a4fa8", "#9fc0ff"], juramento_sagrado: ["#eef1f6", "#d4a93c", "#8fd0ff"], paladino_eterno: ["#f4f6fb", "#2457d6", "#fff2b0"],
  falcao_verde: ["#4f7a3a", "#6b4a2b", "#b6e07a"], luar_prateado: ["#25345e", "#c9d3e6", "#cfe0ff"], estrela_cadente: ["#4b2a7a", "#d9dcef", "#e6c8ff"],
  bosque_antigo: ["#6f5134", "#4f8f3a", "#f0b54a"], raiz_sagrada: ["#5a4228", "#2f8f5b", "#6bffb0"], arvore_mae: ["#efe2b8", "#3fae6a", "#b8ffd0"],
  bigorna_rubra: ["#4a4a50", "#b46a2a", "#ff5a2a"], forja_profunda: ["#7d828c", "#b8862f", "#ff9a2e"], magma_eterno: ["#1f1c22", "#ff5a1a", "#ff7a2a"],
  rocha_viva: ["#80848a", "#5d7a3e", "#c4c9cf"], granito_runico: ["#6e7178", "#3b4048", "#3fe6ff"], trono_de_pedra: ["#8b8f96", "#e0b23c", "#5aa8ff"],
  lobo_sangrento: ["#5b5f66", "#8f1d1d", "#ff4040"], furia_tribal: ["#6c7078", "#5a3a22", "#ff3a2a"], senhor_da_guerra: ["#25252b", "#a01818", "#ff4a1a"],
  urso_ancestral: ["#a8702f", "#5a3d26", "#f1d7a0"], totem_espiritual: ["#7a5530", "#b07a3a", "#3ff0d8"], mamute_lendario: ["#efe6cf", "#d4a93c", "#8fe3ff"],
  cristal_arcano: ["#2b4aa8", "#c9d3e6", "#5ab8ff"], veu_astral: ["#2a2468", "#e2b84a", "#a99bff"], supernova: ["#f6eed2", "#e04ad0", "#4af0ff"],
  mare_runica: ["#2f8f86", "#c9d3e6", "#5affe0"], tempestade_eterea: ["#5d6470", "#c9d3e6", "#b06bff"], leviata_celeste: ["#167a7a", "#e2b84a", "#8ff0ff"],
};
const NOUN_SHAPE = {
  espada: "sword", gladio: "gladius", arco: "bow", martelo: "hammer", machado: "axe", machado_duplo: "daxe", cajado: "staff", tridente: "trident",
  elmo: "helm", capuz: "hood", tiara: "tiara", mascara: "mask", diadema: "tiara", coroa: "crown",
  couraca: "chest", gibao: "vest", manto: "robe", peitoral: "chest", armadura: "chest", vestes: "robe",
  botas: "boots", sandalias: "sandals", grevas: "boots", sapatilhas: "sandals",
  brasao: "badge", medalhao: "medallion", anel: "ring", pingente: "pendant", runa: "rune", amuleto: "pendant", colar: "fangs", totem: "totem", orbe: "orb", talisma: "pendant",
};

const force = process.argv.includes("--force");
const todo = CLASS_SET_ITEMS.map((i) => {
  const theme = Object.keys(PALETTE).find((k) => i.id.endsWith(`_${k}`));
  const noun = i.id.slice(0, i.id.length - theme.length - 1);
  return { id: i.id, file: `public/assets/items/sets/${i.id}.webp`, shape: NOUN_SHAPE[noun], pal: PALETTE[theme], rarity: i.rarity };
}).filter((x) => force || !existsSync(x.file));
if (!todo.length) { console.log("Nada a gerar: todas as artes existem."); process.exit(0); }
for (const x of todo) if (!x.shape) throw new Error(`sem forma para ${x.id}`);

// Desenho (roda no navegador).
function draw(spec) {
  const c = document.createElement("canvas"); c.width = c.height = 256;
  const g = c.getContext("2d");
  const [metal, accent, glow] = spec.pal;
  const legendary = spec.rarity === "legendary", epic = spec.rarity === "epic";
  let seed = [...spec.id].reduce((h, ch) => (h * 31 + ch.charCodeAt(0)) >>> 0, 7);
  const rnd = () => ((seed = (seed * 1103515245 + 12345) >>> 0) / 4294967296);
  // Fundo escuro com halo.
  g.fillStyle = "#0b0b10"; g.fillRect(0, 0, 256, 256);
  const halo = g.createRadialGradient(128, 128, 10, 128, 128, 130);
  halo.addColorStop(0, glow + (legendary ? "66" : epic ? "40" : "22")); halo.addColorStop(1, "#0b0b1000");
  g.fillStyle = halo; g.fillRect(0, 0, 256, 256);

  const shade = (hex, f) => { const n = parseInt(hex.slice(1), 16); const ch = (s) => Math.max(0, Math.min(255, Math.round(((n >> s) & 255) * f))); return `rgb(${ch(16)},${ch(8)},${ch(0)})`; };
  const metalGrad = (x0, y0, x1, y1, base = metal) => { const gr = g.createLinearGradient(x0, y0, x1, y1); gr.addColorStop(0, shade(base, 1.35)); gr.addColorStop(0.45, base); gr.addColorStop(0.55, shade(base, 0.75)); gr.addColorStop(1, shade(base, 1.15)); return gr; };
  const fillStroke = (fill, line = shade(metal, 0.35), w = 3) => { g.fillStyle = fill; g.fill(); g.lineWidth = w; g.strokeStyle = line; g.stroke(); };
  const gem = (x, y, r, col = accent) => { const gr = g.createRadialGradient(x - r / 3, y - r / 3, 1, x, y, r); gr.addColorStop(0, "#ffffff"); gr.addColorStop(0.35, col); gr.addColorStop(1, shade(col, 0.4)); g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fillStyle = gr; g.fill(); g.lineWidth = 2; g.strokeStyle = shade(metal, 0.4); g.stroke(); };
  const glowOn = (blur) => { g.shadowColor = glow; g.shadowBlur = blur; };
  const glowOff = () => { g.shadowBlur = 0; };
  const P = (pts) => { g.beginPath(); g.moveTo(pts[0][0], pts[0][1]); for (const [x, y] of pts.slice(1)) g.lineTo(x, y); g.closePath(); };

  g.save();
  glowOn(legendary ? 26 : epic ? 16 : 8);
  switch (spec.shape) {
    case "sword": case "gladius": {
      g.translate(128, 128); g.rotate(-Math.PI / 4);
      const wd = spec.shape === "gladius" ? 15 : 11, len = spec.shape === "gladius" ? 78 : 96;
      P([[-wd, 30], [-wd, -len + 18], [0, -len - 8], [wd, -len + 18], [wd, 30]]); fillStroke(metalGrad(-wd, 0, wd, 0));
      glowOff(); g.beginPath(); g.moveTo(0, 26); g.lineTo(0, -len + 10); g.strokeStyle = shade(metal, 0.55); g.lineWidth = 2; g.stroke(); glowOn(10);
      P([[-40, 30], [40, 30], [44, 40], [-44, 40]]); fillStroke(metalGrad(-40, 30, 40, 40, accent));
      g.beginPath(); g.rect(-6, 40, 12, 40); fillStroke(shade(accent, 0.7));
      gem(0, 88, 9); gem(0, 35, 6, glow);
      break;
    }
    case "bow": {
      g.translate(128, 128); g.rotate(-Math.PI / 4);
      g.beginPath(); g.moveTo(-6, -100); g.quadraticCurveTo(-75, 0, -6, 100); g.lineWidth = 14; g.strokeStyle = shade(metal, 0.4); g.stroke();
      g.lineWidth = 9; g.strokeStyle = metalGrad(-60, 0, 0, 0); g.stroke();
      glowOff(); g.beginPath(); g.moveTo(-4, -98); g.lineTo(-4, 98); g.lineWidth = 1.5; g.strokeStyle = "#e8e8e8"; g.stroke(); glowOn(10);
      g.beginPath(); g.rect(-50, -14, 16, 28); fillStroke(shade(accent, 0.8));
      gem(-42, 0, 7, glow); gem(-6, -100, 6); gem(-6, 100, 6);
      break;
    }
    case "hammer": case "axe": case "daxe": {
      g.translate(128, 128); g.rotate(-Math.PI / 5);
      g.beginPath(); g.rect(-6, -70, 12, 160); fillStroke(metalGrad(-6, 0, 6, 0, "#6b4a2b"));
      if (spec.shape === "hammer") { g.beginPath(); g.roundRect(-52, -100, 104, 50, 8); fillStroke(metalGrad(-52, -100, 52, -50)); g.beginPath(); g.rect(-56, -92, 8, 34); fillStroke(accent); g.beginPath(); g.rect(48, -92, 8, 34); fillStroke(accent); gem(0, -75, 10); }
      else {
        const blade = (s) => { g.beginPath(); g.moveTo(6 * s, -92); g.quadraticCurveTo(70 * s, -110, 72 * s, -60); g.quadraticCurveTo(70 * s, -20, 6 * s, -38); g.closePath(); fillStroke(metalGrad(0, -100, 70 * s, -40)); };
        blade(1); if (spec.shape === "daxe") blade(-1);
        gem(0, -65, 8);
      }
      g.beginPath(); g.rect(-8, 50, 16, 30); fillStroke(shade(accent, 0.7)); gem(0, 92, 7, glow);
      break;
    }
    case "staff": case "trident": {
      g.translate(128, 128); g.rotate(-Math.PI / 6);
      g.beginPath(); g.rect(-5, -60, 10, 170); fillStroke(metalGrad(-5, 0, 5, 0, spec.shape === "staff" ? "#6b4a2b" : metal));
      if (spec.shape === "staff") {
        g.beginPath(); g.moveTo(-26, -60); g.quadraticCurveTo(-30, -100, 0, -112); g.quadraticCurveTo(30, -100, 26, -60); g.lineWidth = 6; g.strokeStyle = metalGrad(-26, 0, 26, 0); g.stroke();
        glowOn(30); P([[0, -112], [18, -84], [0, -56], [-18, -84]]); fillStroke((() => { const gr = g.createLinearGradient(0, -112, 0, -56); gr.addColorStop(0, "#ffffff"); gr.addColorStop(0.5, glow); gr.addColorStop(1, accent); return gr; })(), shade(glow, 0.5), 2);
      } else {
        for (const x of [-26, 0, 26]) { P([[x - 5, -60], [x - 5, -96], [x, -116 + Math.abs(x) * 0.4], [x + 5, -96], [x + 5, -60]]); fillStroke(metalGrad(x - 5, 0, x + 5, 0)); }
        g.beginPath(); g.roundRect(-32, -66, 64, 12, 6); fillStroke(metalGrad(-32, -66, 32, -54, accent)); gem(0, -60, 7, glow);
      }
      gem(0, 100, 6);
      break;
    }
    case "helm": case "mask": {
      g.beginPath(); g.moveTo(58, 190); g.lineTo(58, 110); g.quadraticCurveTo(60, 40, 128, 38); g.quadraticCurveTo(196, 40, 198, 110); g.lineTo(198, 190); g.quadraticCurveTo(128, 214, 58, 190); fillStroke(metalGrad(58, 40, 198, 200));
      glowOff();
      if (spec.shape === "mask") { g.fillStyle = "#120c0c"; P([[78, 112], [118, 118], [112, 132], [80, 126]]); g.fill(); P([[178, 112], [138, 118], [144, 132], [176, 126]]); g.fill(); g.fillStyle = accent; for (let i = 0; i < 4; i++) { P([[92 + i * 22, 160], [100 + i * 22, 182], [108 + i * 22, 160]]); g.fill(); } P([[60, 70], [36, 22], [84, 58]]); fillStroke(shade(accent, 0.9)); P([[196, 70], [220, 22], [172, 58]]); fillStroke(shade(accent, 0.9)); }
      else { g.fillStyle = "#0d0d12"; g.beginPath(); g.roundRect(80, 108, 96, 16, 6); g.fill(); g.beginPath(); g.roundRect(122, 108, 12, 70, 4); g.fill(); glowOn(12); g.beginPath(); g.moveTo(128, 38); g.quadraticCurveTo(128, 10, 150, 6); g.quadraticCurveTo(140, 30, 140, 40); fillStroke(accent); }
      glowOn(8); g.beginPath(); g.roundRect(66, 92, 124, 8, 4); fillStroke(accent); gem(128, 74, 9, glow);
      break;
    }
    case "hood": {
      g.beginPath(); g.moveTo(40, 220); g.quadraticCurveTo(50, 120, 90, 70); g.quadraticCurveTo(128, 20, 166, 70); g.quadraticCurveTo(206, 120, 216, 220); g.quadraticCurveTo(128, 196, 40, 220); fillStroke(metalGrad(40, 40, 216, 220));
      glowOff(); g.beginPath(); g.ellipse(128, 132, 44, 56, 0, 0, Math.PI * 2); g.fillStyle = "#08080b"; g.fill();
      glowOn(14); g.fillStyle = glow; g.beginPath(); g.arc(112, 128, 4, 0, 7); g.arc(144, 128, 4, 0, 7); g.fill();
      g.beginPath(); g.moveTo(60, 200); g.quadraticCurveTo(128, 182, 196, 200); g.lineWidth = 6; g.strokeStyle = accent; g.stroke(); gem(128, 190, 9);
      break;
    }
    case "tiara": case "crown": {
      const tall = spec.shape === "crown";
      g.beginPath(); g.ellipse(128, 160, 88, 30, 0, 0, Math.PI * 2); g.lineWidth = 16; g.strokeStyle = metalGrad(40, 150, 216, 170); g.stroke();
      const peaks = tall ? 5 : 3;
      for (let i = 0; i < peaks; i++) { const x = 128 + (i - (peaks - 1) / 2) * (tall ? 34 : 44); const h = tall ? 70 : i === 1 ? 70 : 40; P([[x - 14, 150], [x, 150 - h], [x + 14, 150]]); fillStroke(metalGrad(x - 14, 150 - h, x + 14, 150)); gem(x, 150 - h + 18, i === Math.floor(peaks / 2) ? 10 : 6, i === Math.floor(peaks / 2) ? glow : accent); }
      break;
    }
    case "chest": case "vest": case "robe": {
      if (spec.shape === "robe") { g.beginPath(); g.moveTo(96, 40); g.lineTo(160, 40); g.lineTo(200, 90); g.lineTo(220, 232); g.lineTo(36, 232); g.lineTo(56, 90); g.closePath(); fillStroke(metalGrad(36, 40, 220, 232)); glowOff(); g.beginPath(); g.moveTo(128, 60); g.lineTo(128, 232); g.lineWidth = 8; g.strokeStyle = accent; g.stroke(); glowOn(10); g.beginPath(); g.moveTo(96, 40); g.quadraticCurveTo(128, 80, 160, 40); g.lineWidth = 8; g.stroke(); gem(128, 120, 10, glow); }
      else {
        g.beginPath(); g.moveTo(84, 36); g.quadraticCurveTo(128, 64, 172, 36); g.lineTo(214, 66); g.lineTo(196, 120); g.lineTo(188, 210); g.quadraticCurveTo(128, 236, 68, 210); g.lineTo(60, 120); g.lineTo(42, 66); g.closePath(); fillStroke(metalGrad(42, 36, 214, 230, spec.shape === "vest" ? metal : metal));
        glowOff(); g.lineWidth = 3; g.strokeStyle = shade(metal, 0.55); for (const y of [160, 186]) { g.beginPath(); g.moveTo(72, y); g.quadraticCurveTo(128, y + 18, 184, y); g.stroke(); }
        glowOn(10); g.beginPath(); g.ellipse(52, 70, 26, 18, -0.5, 0, 7); fillStroke(metalGrad(26, 52, 78, 88, accent)); g.beginPath(); g.ellipse(204, 70, 26, 18, 0.5, 0, 7); fillStroke(metalGrad(178, 52, 230, 88, accent));
        gem(128, 104, 12, glow);
      }
      break;
    }
    case "boots": case "sandals": {
      const boot = (x) => { g.beginPath(); g.moveTo(x, 40); g.lineTo(x + 46, 40); g.lineTo(x + 48, 160); g.lineTo(x + 80, 180); g.quadraticCurveTo(x + 90, 210, x + 70, 214); g.lineTo(x - 4, 214); g.closePath(); fillStroke(metalGrad(x, 40, x + 90, 214)); g.beginPath(); g.rect(x - 4, 40, 54, 14); fillStroke(accent); if (spec.shape === "sandals") { glowOff(); g.strokeStyle = accent; g.lineWidth = 4; for (let y = 70; y < 200; y += 26) { g.beginPath(); g.moveTo(x, y); g.lineTo(x + 46, y + 14); g.stroke(); } glowOn(8); } gem(x + 23, 100, 7, glow); };
      boot(46); boot(122);
      break;
    }
    case "ring": { g.beginPath(); g.ellipse(128, 150, 70, 54, 0, 0, Math.PI * 2); g.lineWidth = 22; g.strokeStyle = metalGrad(58, 100, 198, 200); g.stroke(); glowOn(28); gem(128, 92, 26, glow); break; }
    case "orb": { glowOn(40); const gr = g.createRadialGradient(108, 100, 6, 128, 120, 74); gr.addColorStop(0, "#ffffff"); gr.addColorStop(0.3, glow); gr.addColorStop(0.8, accent); gr.addColorStop(1, shade(accent, 0.3)); g.beginPath(); g.arc(128, 120, 72, 0, 7); g.fillStyle = gr; g.fill(); glowOn(8); g.beginPath(); g.moveTo(70, 200); g.quadraticCurveTo(128, 170, 186, 200); g.lineTo(170, 228); g.lineTo(86, 228); g.closePath(); fillStroke(metalGrad(70, 170, 186, 228)); break; }
    case "badge": { P([[60, 50], [196, 50], [196, 140], [128, 220], [60, 140]]); fillStroke(metalGrad(60, 50, 196, 220)); g.beginPath(); P([[76, 64], [180, 64], [180, 136], [128, 198], [76, 136]]); fillStroke(accent); gem(128, 120, 16, glow); break; }
    case "medallion": case "pendant": case "rune": case "fangs": case "totem": {
      glowOff(); g.beginPath(); g.moveTo(70, 20); g.quadraticCurveTo(128, 100, 186, 20); g.lineWidth = 4; g.strokeStyle = shade(metal, 0.8); g.stroke(); glowOn(16);
      if (spec.shape === "medallion") { g.beginPath(); g.arc(128, 140, 70, 0, 7); fillStroke(metalGrad(58, 70, 198, 210)); g.beginPath(); g.arc(128, 140, 50, 0, 7); fillStroke(accent); gem(128, 140, 20, glow); }
      else if (spec.shape === "pendant") { P([[128, 64], [180, 130], [128, 230], [76, 130]]); fillStroke(metalGrad(76, 64, 180, 230)); gem(128, 140, 24, glow); }
      else if (spec.shape === "rune") { g.beginPath(); g.roundRect(78, 64, 100, 150, 30); fillStroke(metalGrad(78, 64, 178, 214, "#6e7178")); glowOn(24); g.strokeStyle = glow; g.lineWidth = 7; g.beginPath(); g.moveTo(128, 88); g.lineTo(128, 190); g.moveTo(128, 110); g.lineTo(156, 136); g.moveTo(128, 150); g.lineTo(100, 176); g.stroke(); }
      else if (spec.shape === "fangs") { for (let i = 0; i < 5; i++) { const x = 72 + i * 28, h = 60 + (i === 2 ? 40 : 18 - Math.abs(i - 2) * 6); P([[x - 10, 80 + Math.abs(i - 2) * 8], [x + 10, 80 + Math.abs(i - 2) * 8], [x, 80 + h]]); fillStroke("#efe6cf", "#6b5a40"); } gem(128, 78, 12, accent); }
      else { g.beginPath(); g.roundRect(92, 60, 72, 170, 14); fillStroke(metalGrad(92, 60, 164, 230, "#8a5a30")); glowOff(); g.fillStyle = "#1a0f08"; g.fillRect(104, 92, 16, 10); g.fillRect(136, 92, 16, 10); g.fillRect(110, 130, 36, 8); glowOn(18); gem(128, 186, 12, glow); P([[92, 70], [60, 50], [92, 96]]); fillStroke(accent); P([[164, 70], [196, 50], [164, 96]]); fillStroke(accent); }
      break;
    }
  }
  g.restore();
  // Brilhos (épico e lendário).
  if (epic || legendary) { for (let i = 0; i < (legendary ? 22 : 10); i++) { const x = 20 + rnd() * 216, y = 20 + rnd() * 216, r = 0.8 + rnd() * (legendary ? 2.4 : 1.6); g.fillStyle = glow; g.globalAlpha = 0.5 + rnd() * 0.5; g.beginPath(); g.arc(x, y, r, 0, 7); g.fill(); } g.globalAlpha = 1; }
  return c.toDataURL("image/webp", 0.85);
}

const { chromium } = createRequire(import.meta.url)("playwright");
const browser = await chromium.launch();
const page = await browser.newPage();
for (const spec of todo) {
  const url = await page.evaluate(draw, spec);
  writeFileSync(spec.file, Buffer.from(url.split(",")[1], "base64"));
}
await browser.close();
console.log(`${todo.length} ícones gerados (Canvas).`);
