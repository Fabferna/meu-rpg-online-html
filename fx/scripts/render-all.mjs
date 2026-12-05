// Renderiza todas as composições do /fx como folhas de quadros WebP transparentes em ../public/fx/
// e escreve o manifesto (quadros por efeito) usado pelo jogo.
// Uso: cd fx && npm run render:all            (todas)
//      cd fx && npm run render:all -- slash   (só as que contêm "slash" no id)
import { bundle } from "@remotion/bundler";
import { getCompositions, renderFrames } from "@remotion/renderer";
import sharp from "sharp";
import fs from "node:fs/promises";
import path from "node:path";
import os from "node:os";

const root = path.resolve(import.meta.dirname, "..");
const outDir = path.resolve(root, "../public/fx");
const manifestPath = path.resolve(root, "../src/components/game/fx/manifest.json");
const filter = process.argv[2];
// Opcional: FX_BROWSER=/caminho/do/chrome usa um navegador já instalado (ex.: sem acesso ao download do Remotion).
// Tamanho final de cada quadro na folha (renderiza em 256 e reduz: arquivo bem menor, ainda nítido na tela).
const OUT = 160;
const browserExecutable = process.env.FX_BROWSER || null;

await fs.mkdir(outDir, { recursive: true });
const serveUrl = await bundle({ entryPoint: path.join(root, "src/index.ts") });
const comps = (await getCompositions(serveUrl, { browserExecutable })).filter((c) => !filter || c.id.includes(filter));
let manifest = {};
try { manifest = JSON.parse(await fs.readFile(manifestPath, "utf8")); } catch { /* primeiro render */ }

for (const comp of comps) {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), `fx-${comp.id}-`));
  await renderFrames({
    composition: comp, serveUrl, inputProps: comp.defaultProps, imageFormat: "png", outputDir: tmp,
    onStart: () => {}, onFrameUpdate: () => {}, licenseKey: "free-license", browserExecutable,
  });
  const files = (await fs.readdir(tmp)).filter((f) => f.endsWith(".png")).sort();
  const frames = await Promise.all(files.map((f) => sharp(path.join(tmp, f)).resize(OUT, OUT).png().toBuffer()));
  const sheet = sharp({ create: { width: OUT * files.length, height: OUT, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite(frames.map((input, i) => ({ input, left: i * OUT, top: 0 })));
  const file = path.join(outDir, `${comp.id}.webp`);
  await sharp(await sheet.png().toBuffer()).webp({ quality: 70, alphaQuality: 70, effort: 6 }).toFile(file);
  await fs.rm(tmp, { recursive: true, force: true });
  const kb = ((await fs.stat(file)).size / 1024).toFixed(1);
  manifest[comp.id] = { frames: files.length, fps: comp.fps };
  console.log(`✓ ${comp.id}: ${files.length} quadros, ${kb} KB`);
}
const sorted = Object.fromEntries(Object.entries(manifest).sort(([a], [b]) => a.localeCompare(b)));
await fs.mkdir(path.dirname(manifestPath), { recursive: true });
await fs.writeFile(manifestPath, JSON.stringify(sorted, null, 2) + "\n");
console.log(`Manifesto: ${Object.keys(sorted).length} efeitos`);
