# Aethelgard Online — Design System

> Regra nº 1: **não invente cor, fonte ou componente novo** se um daqui resolver. Se precisar de algo novo, adicione aqui e em `src/app/globals.css` no mesmo PR.

Tema: **fantasia sombria e nobre** — fundo roxo‑noite quase preto, painéis escuros com borda dourada, títulos em letra de pedra entalhada (Cinzel), texto limpo (Inter).

---

## 1. Tokens (fonte: `src/app/globals.css` → bloco `@theme`)

### 1.1 Cores da marca
| Token | Hex | Classe Tailwind | Uso |
|---|---|---|---|
| `ink` | `#0d0b14` | `bg-ink` `text-ink` | Fundo da página, texto sobre botão dourado |
| `panel` | `#17131f` | `bg-panel` | Fundo de painel (parte de baixo) |
| `panel-2` | `#221b2e` | `bg-panel-2` | Fundo de painel (parte de cima), cartões internos |
| `gold` | `#e5b453` | `text-gold` `border-gold` | Títulos, destaque, ação principal, foco |
| `gold-dim` | `#9c7a35` | `text-gold-dim` | Dourado secundário, bordas discretas |
| `ember` | `#d9572b` | `text-ember` | Perigo moderado, fogo, alertas quentes |
| `arcane` | `#7b5cff` | `text-arcane` | Magia, itens especiais, links mágicos |

Fundo do `body`: gradiente radial `#2a1f3d → ink` no topo. Texto padrão `#ece6f5`. `color-scheme: dark` — **não existe tema claro**.

### 1.2 Cores das barras (vitais)
| Token | Hex | Barra |
|---|---|---|
| `life` | `#c9364b` | Vida (`bg-life`) |
| `energy` | `#3fb8d8` | Energia (`bg-energy`) |
| `mana` | `#5b6cff` | Mana (`bg-mana`) |
| `stamina` | `#8fc93a` | Stamina (`bg-stamina`) |
| XP | `bg-gold` | Experiência |

### 1.3 Raridade (sempre estas, em todo o jogo)
| Raridade | Texto | Borda / anel |
|---|---|---|
| Comum | `text-white/80` | `white/30` |
| Raro | `text-sky-300` | `sky-400` |
| Épico | `text-fuchsia-300` | `fuchsia-400` |
| Lendário | `text-amber-300` | `amber-300` |

Mapas prontos: `RARITY_LABEL` e anéis em `src/components/game/api.ts`; textos em `Titles.tsx`. Reaproveite, não redeclare.

### 1.4 Elementos (`src/lib/game/elements.ts` → `ELEMENT_INFO`)
🔥 Fogo `text-orange-300` · 💧 Água `text-sky-300` · 🪨 Terra `text-amber-300` · 🌪️ Ar `text-emerald-300` · ✨ Luz `text-yellow-200` · 🌑 Sombra `text-violet-300`.

### 1.5 Cores de estado
| Estado | Texto | Fundo |
|---|---|---|
| Sucesso / ganho | `text-emerald-300` | `bg-emerald-500/15` |
| Aviso / custo | `text-amber-300` | `bg-amber-500/15` |
| Erro / perda | `text-red-300` | `bg-red-500/15` |
| Info | `text-sky-300` | `bg-sky-500/15` |

### 1.6 Hierarquia de texto (branco com transparência)
| Nível | Classe | Uso |
|---|---|---|
| Principal | `text-white` / `text-white/90` | Nomes, valores importantes |
| Normal | `text-white/80` – `/70` | Corpo |
| Secundário | `text-white/60` – `/50` | Descrições, legendas |
| Desabilitado / dica | `text-white/40` | Notas, contadores |

Superfícies internas: `bg-white/5` (cartão), `bg-white/10` (hover/selecionado), `bg-black/30`–`/40` (poço/caixa rebaixada), bordas `border-white/10`, anéis `ring-white/10`.

---

## 2. Tipografia
| Papel | Fonte | Classe | Tamanhos comuns |
|---|---|---|---|
| Títulos, botões principais, números de destaque | **Cinzel** 500/700/900 | `font-display` | `text-2xl`–`text-4xl` (tela), `text-lg`–`text-xl` (painel) |
| Corpo, rótulos, tabelas | **Inter** 400/500/600 | `font-sans` (padrão) | `text-sm` (padrão), `text-xs`, `text-[11px]` (notas) |

Regras: títulos de painel em `font-display text-gold`; nunca Cinzel em parágrafos; no máximo 2 pesos por bloco.

---

## 3. Espaçamento, forma e sombra
- Escala de 4 px do Tailwind: `gap-2`, `gap-3`, `p-3`, `p-4`, `p-6`. Evite valores soltos (`p-[13px]`).
- Raios: painel **14 px** (`.panel`), botão/input **10 px**, chips `rounded-md`/`rounded-full`.
- Sombra de painel já vem na classe `.panel`; não empilhe outras sombras.
- Toque: em telas de toque, todo botão tem **mínimo 44×44 px** (regra global no CSS).

---

## 4. Componentes base

| Componente | Onde | Quando usar |
|---|---|---|
| `.panel` / `<Panel>` | `globals.css`, `components/game/ui.tsx` | Toda seção/cartão de tela. `<Panel>` já entra com fade‑up |
| `.btn-gold` | `globals.css` | **Uma** ação principal por painel (Atacar, Comprar, Confirmar) |
| Botão secundário | `rounded-lg bg-white/10 px-3 py-2 text-sm hover:bg-white/20` | Ações secundárias |
| `.input` | `globals.css` | Campos de texto e selects |
| `<Bar>` | `ui.tsx` | Vida/energia/mana/stamina/XP. `inside` mostra o número dentro |
| `<RankBadge>` | `ui.tsx` | Rank D/C/B/A/S |
| `GearCard` | `components/game/GearCard.tsx` | Qualquer item de equipamento |
| `BuyConfirm` | `components/game/BuyConfirm.tsx` | Toda compra com gemas/ouro (sempre confirmar) |
| `Avatar` | `components/game/Avatar.tsx` | Retrato de herói |

### Exemplo de tela
```tsx
<Panel className="p-4">
  <h2 className="font-display text-xl text-gold">⚔️ Caçada</h2>
  <p className="mt-1 text-sm text-white/60">Enfrente criaturas para ganhar XP e ouro.</p>
  <Bar label="Vida" value={hp} max={maxHp} color="bg-life" />
  <button className="btn-gold mt-4 w-full">Atacar</button>
</Panel>
```

---

## 5. Layout
- Largura máxima do jogo centralizada; conteúdo em grade `grid gap-3 md:grid-cols-2` ou `lg:grid-cols-3`.
- Celular primeiro: tudo deve funcionar em **375 px** sem rolagem horizontal.
- Cabeçalho do jogo com barras `inside`; abas com ícone + rótulo (ícones do GDD §7).
- Modais: fundo `bg-black/70`, conteúdo em `.panel`, fecha com Esc e clique fora.

## 6. Ícones e imagens
- Ícones de interface: **emoji** (consistência entre plataformas). Um emoji fixo por conceito: 💎 gemas, 🪙 ouro, 💠 fragmentos, ⚡ energia, ❤️ vida, 🧭 mapa, ⚔️ combate.
- Arte em `public/assets/*.webp`. Inimigos 768×1024 (retrato 3:4), quadros de mapa 1920×1080 (16:9), sempre **WebP**.
- Estilo de arte: pintura digital de fantasia sombria, luz dramática, paleta roxo/dourado. Prompts de referência em `docs/PROMPTS-*.md`.

## 7. Movimento
- Biblioteca: `motion` (`motion/react`). Entradas: `fade-up` 0,5 s; barras com mola (stiffness 140, damping 22).
- Animar só `transform` e `opacity`. Duração 150–300 ms em interações, até 600 ms em feedback.
- **Sempre** respeitar `prefers-reduced-motion` (`useReducedMotion()` ou a media query).

- **Palco 3D** (`components/game/battle3d`): só na Caçada/PvE. A biblioteca (`three`) entra por `import()` quando a luta abre; nunca importe `three` fora de `scene.ts`, `doll.ts` e `glb.ts`. Com "menos movimento" ou Efeitos desligados, o palco fica parado.

## 8. Texto e idioma
- Todo texto visível passa por `t("...")` (i18n em pt/en/es/zh). Escreva em português; adicione a chave nos dicionários.
- Botões com verbo: "Atacar", "Guardar fragmentos", "Voltar ao mapa" — nunca "OK"/"Enviar".
- Erros explicam e dizem o que fazer: "Energia insuficiente — espere ou use uma poção."

## 9. Acessibilidade
- Contraste mínimo AA: texto importante nunca abaixo de `text-white/60` sobre painel.
- Foco visível: `.input:focus` usa anel dourado; botões customizados devem ter `focus-visible:ring-2 ring-gold`.
- Cor nunca é a única informação (raridade também tem rótulo; elementos têm ícone).

## 10. Checklist de PR de interface
- [ ] Usei só tokens/classes deste documento
- [ ] Testei em 375 px e em desktop
- [ ] Textos com `t()` e verbos nos botões
- [ ] Compras passam por `BuyConfirm`
- [ ] Animações respeitam "menos movimento"
