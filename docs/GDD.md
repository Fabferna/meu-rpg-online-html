# Aethelgard Online — Game Design Document (GDD)

> Documento vivo. Quando uma regra mudar no código, atualize aqui no mesmo PR.
> Fonte da verdade dos números: `src/lib/game/rules.ts` (e o espelho em SQL nas migrações). Este documento explica **o porquê**; o código diz **quanto**.

---

## 1. Visão geral

| | |
|---|---|
| **Gênero** | RPG de navegador (PWA), fantasia sombria, progressão por turnos |
| **Plataformas** | Navegador desktop e celular; instalável como app (PWA) |
| **Idiomas** | Português (base), inglês, espanhol, chinês |
| **Público** | Jogadores de sessões curtas e diárias (5–20 min), que gostam de evoluir um herói e competir em ranking |
| **Modelo** | Grátis para jogar; gemas compram conveniência e cosméticos, nunca poder exclusivo |
| **Stack** | Next.js (App Router) + React + Tailwind + Supabase (Postgres, Auth, Realtime), deploy na Vercel |

### 1.1 Pilares de design
1. **Sessões curtas com propósito** — energia, cotas diárias e missões com tempo fazem cada visita valer a pena sem exigir maratona.
2. **Justo por padrão** — o servidor é a fonte da verdade. O cliente só exibe; toda escrita passa por funções SQL `security definer`. Relógio do navegador não acelera nada.
3. **Mundo vivo e compartilhado** — mapa interativo com outros jogadores, chefes de mundo, guildas e chat.
4. **Evolução visível** — cada nível, item e talento muda números que o jogador vê na tela.

### 1.2 Fantasia do jogador
"Sou um aventureiro de Aethelgard que sai de Valerion, atravessa reinos cada vez mais perigosos, junta uma guilda e enfrenta o Vazio."

---

## 2. Mundo e narrativa

### 2.1 Regiões (ordem de progressão)
| # | Região | Faixa de nível | Tom | PvP no mapa |
|---|---|---|---|---|
| 1 | Valerion (capital inicial) | 1–5 | Cidade medieval, tutorial | Desligado |
| 2 | Sylvandell (floresta élfica) | 3–9 | Ruínas, magia antiga | A partir do Nv. 8 |
| 3 | Deserto Âmbar | 7–15 | Areias, ruínas, rainha | Aberto |
| 4 | Agulhas Congeladas | 13–20 | Montanha, colossos | Aberto |
| 5 | Reino Abissal de Meria | 19+ | Abismo, serpente primordial | Aberto + núcleo hardcore |
| 6 | Ilhas Celestes | 26–34 | Ilhas flutuantes, dragão | Aberto |
| 7 | Fenda do Vazio | 34+ | Santuário final | Hardcore |

Detalhes de quadros, portais e chefes do mapa: `docs/PLANO_SISTEMA_MAPA.md`.

### 2.2 História (capítulos)
A campanha tem capítulos sequenciais (`src/lib/game/story.ts`), cada um com nível mínimo, região e um chefe de história. Capítulos liberam regiões do mapa.

Exemplos: 1 "Sombras em Valerion" → 2 "O Uivo na Estrada" → 3 "Sussurros nas Ruínas" → … → 10 "Meria, a Serpente Primordial" → 13 "Aurion, o Dragão Celeste" → 14 "A Fenda do Vazio" → final "Nyx, o Olho Vazio".

---

## 3. Personagem

### 3.1 Raças
| Raça | Força | Destreza | Constituição | Inteligência | Sabedoria | Carisma | Traço |
|---|---|---|---|---|---|---|---|
| Humano | 10 | 10 | 10 | 10 | 10 | 10 | +1 atributo à escolha a cada 5 níveis |
| Elfo de Sylvandell | 9 | 12 | 9 | 11 | 10 | 9 | Visão no escuro, resiste a encantamentos |
| Anão das Montanhas | 12 | 8 | 13 | 9 | 10 | 8 | Resiste a venenos, maestria em metais |
| Gronar | 13 | 9 | 12 | 7 | 8 | 7 | Fúria de Batalha |
| Aetheliano | 8 | 10 | 8 | 13 | 12 | 9 | Regenera mana mais rápido |

Cada raça tem retrato masculino e feminino e uma árvore própria de **habilidades** (5 por raça, liberadas por nível, com recarga em turnos).

### 3.2 Atributos e vitais
- **Vida máxima** = 50 + Constituição × 8 + (nível − 1) × 10. Regenera 1 ponto a cada 10 s.
- **Energia máxima** = 50 + Destreza × 2 + 5 a cada 5 níveis. Regenera 1 ponto por minuto.
- **3 pontos de atributo** por nível.
- **XP para o próximo nível** = 50 + 12 × nível^2,7 (curva íngreme), multiplicada pela taxa global `XP_RATE` (0,75).

### 3.3 Elementos
Fogo › Ar › Terra › Água › Fogo; Luz ⇄ Sombra. Vantagem ×1,15, desvantagem ×0,9. A 1ª escolha é grátis; trocar custa 50 gemas.

### 3.4 Progressão extra
Talentos, títulos, mascotes (pets), conjuntos de equipamento, cosméticos e até 5 heróis por conta (2 grátis, outros por 200 gemas).

---

## 4. Loop de jogo

```
Entrar ──► Recompensa diária ──► Objetivos do dia
   │
   ├─► Missões (tempo real)  ──► XP, ouro, itens
   ├─► Caçada (PvE em turnos) ──► XP, ouro, saque
   ├─► Mapa (explorar, caçar, duelar, fragmentos)
   ├─► Arena (PvP assíncrono) ──► ranking da temporada
   ├─► Guilda (chefe, expedições, guerra, cofre)
   └─► Forja/Ferraria ──► melhorar equipamento ──► voltar mais forte
```

### 4.1 Limites diários (reset 00:00 UTC)
| Atividade | Custo | Limite/dia | Renovação (1×/dia) |
|---|---|---|---|
| Caçada (PvE) | 3 energia | 30 | +30 por 150 gemas — vale também para o mapa |
| Caçada no mapa | 3 energia | 30 | Mesma renovação acima |
| Missões | tempo | 30 | +30 por 150 gemas |
| Duelos na Arena | 10 energia | 15 | +15 por 150 gemas |

---

## 5. Sistemas

### 5.1 Combate PvE (Caçada / Masmorras)
Turnos: atacar, habilidade (com recarga), poção, fugir. Efeitos: atordoar, veneno, roubo de vida, escudo, golpe certeiro. Inimigos escalam com o nível do jogador. Chefes têm marcação `boss`. O palco 3D (liga/desliga na própria luta) é só visual; modelos em `docs/MODELOS_3D.md`.

### 5.2 Mapa interativo
Grade de quadros por região com movimento, criaturas compartilhadas (quem ataca primeiro leva), chefes com janela de horário, portais entre regiões, fragmentos carregados × guardados no banco, escudo PvP de 5 s, proteção de novato até o Nv. 8 e **duelo ao vivo** em rodadas de 15 s. Ao terminar uma luta iniciada no mapa, o jogador volta ao mesmo quadro.

### 5.3 Arena (PvP)
Duelos contra heróis de outros jogadores, temporadas com ranking e recompensas.

### 5.4 Guildas
Chefe de guilda, expedições, guerra de guildas, cofre compartilhado e chat.

### 5.5 Itens
Raridades: **Comum → Raro → Épico → Lendário**. Espaços de equipamento, armas com tipo e peso, conjuntos com bônus, forja e ferraria para melhorar.

### 5.6 Eventos e metas
Chefe de mundo, eventos com faixa no topo, objetivos diários/semanais, passe de temporada (trilha grátis e premium), login diário e convites.

---

## 6. Economia

| Moeda | Como ganha | Gasta em |
|---|---|---|
| **Ouro** | Caçadas, missões, venda de itens | Forja, ferraria, reset/exclusão de herói (500 depois da 1ª vez) |
| **Gemas** 💎 | Compra, passe, eventos | Renovações de cota, espaços de herói, troca de elemento, cosméticos |
| **Fragmentos** 💠 | Caçadas e chefes no mapa | Loja do Bastião; perdidos parcialmente ao cair no PvP (20% / 50% no hardcore) se não forem guardados |

Regra de ouro: **gemas não compram atributo nem item exclusivo de poder**. Elas compram tempo, conforto e visual.

---

## 7. Interface (resumo)
Abas do jogo, nesta ordem: 🛡️ Herói · 🗺️ Mundo · 🧭 Mapa · 🎯 Objetivos · 📜 Missões · ⚔️ Caçada · 🏟️ Arena · 🏰 Guilda · ✨ Habilidades · 🎒 Inventário · ⚒️ Forja · 👑 Passe · 💎 Loja · 🏆 Ranking.

Padrão visual completo: `docs/DESIGN_SYSTEM.md`.

---

## 8. Regras técnicas que afetam o design
- O cliente nunca grava em tabelas; toda ação passa por `/api/*` → `action()` → função SQL.
- Toda cota usa `user_counters` por dia UTC.
- Tempo real (mapa, duelos, chefes) via canais privados do Supabase Realtime.
- Modo demonstração em `/demo` com dados falsos, para testar telas sem conta. A Caçada é jogável lá (luta simulada no navegador, com números aproximados).

## 9. Como propor uma mudança
1. Descreva o problema do jogador (o quê e por quê).
2. Mude os números em `rules.ts` (e a migração SQL espelho, se houver).
3. Atualize as tabelas deste GDD.
4. Rode os testes (`npm run test:db:*`) e abra um PR.
