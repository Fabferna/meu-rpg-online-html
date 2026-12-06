# Plano: Sistema de Mapa Interativo PvP/PvE

> Status: **proposta, aguardando aprovação.** Nada de código React ou SQL foi escrito ainda.
> Referência de gameplay: modo mapa do Naruto Game (vilas seguras, mapa aberto com PvP, presença online, risco depois da luta).
> Data: 06/12/2026.

---

## 0. Resumo

- **O que é:** uma nova aba **🧭 Mapa** no `/jogo`. O jogador anda quadro a quadro (tiles) pelas 7 regiões que já existem em `src/lib/game/regions.ts`, vê em tempo real quem está no mesmo quadro, ataca outros jogadores (PvP) e caça criaturas e Chefes de Região (PvE).
- **Visual:** uma imagem de alta resolução por quadro (`/public/maps/<regiao>/tile_<x>_<y>.webp`), servida por `next/image`, com transições em CSS. Não há canvas nem game loop: são só imagens, botões e posicionamento absoluto.
- **Tempo real:** um canal privado do Supabase Realtime por quadro. **Presence** diz quem está conectado agora. **Broadcast** disparado pelo banco avisa entradas, saídas e mudanças de status. A posição de verdade fica no banco (`player_locations`) e só muda pela API. É o mesmo modelo de segurança do resto do jogo: o cliente envia uma intenção e o servidor decide.
- **PvP no mapa:** reaproveita `simulateDuel` (a luta é resolvida no servidor, como na Arena), mas o defensor luta com a vida/mana/stamina **que tem naquele momento**. É isso que cria o risco depois de uma batalha. O plano inclui lock contra dois ataques simultâneos no mesmo alvo, escudo anti-gank de 5 s (configurável por região), modo hardcore e nocaute com volta à base.
- **PvE no mapa:** cada jogador vê suas próprias criaturas por quadro (sorteio determinístico, sem disputa por spawn). Os **Chefes de Região** têm vida compartilhada, no mesmo estilo do Chefe do Mundo. Há uma moeda nova, os **Fragmentos de Éter**, que você carrega consigo (e pode perder) até depositar numa zona segura.

---

## 1. Auditoria do projeto atual

### 1.1 Stack e arquitetura (o que já existe)

| Item | Estado atual | Impacto no mapa |
|---|---|---|
| Next.js | **15.5** App Router, React 19.3, Tailwind 4, `motion` 12, Zod 4 | Componentes client em `src/components/game/map/`, rotas em `src/app/api/map/*` |
| `/jogo` | SPA em abas (`GameApp.tsx`, array `TABS`) com `GameCtx` (`state`, `refresh`, `toast`, `go`) | Nova aba `map` entre "Mundo" e "Objetivos". Nenhuma rota nova de página |
| Escrita no banco | O cliente **não escreve em tabela nenhuma** (RLS + `REVOKE`). Toda escrita passa por `action()` em `src/lib/api.ts` (Zod `.strict()`, checagem de Origin, rate limit) e chama funções SQL com `service_role` | Mover, atacar e caçar viram rotas `action()` + RPCs SQL atômicas. **Esse padrão continua igual** |
| Regiões | `REGIONS_MAP`: valerion, sylvandell, deserto, agulhas, meria, ilhas, vazio, com `unlockChapter`, inimigos e masmorras | O mapa usa **esses mesmos ids**. Uma região só abre depois do capítulo exigido (`regionUnlocked`) |
| `characters.region` | É a **região de origem** do personagem (`sylvandell`/`agulhas_congeladas`/`deserto_ambar`), não onde ele está | Não reaproveitar: a posição fica numa tabela nova (`player_locations`) |
| PvP (Arena) | `/api/pvp/fight`: luta simulada no servidor, ±5 níveis, 10 de energia, limite diário, 3 ataques/h ao mesmo alvo, Elo da temporada. O defensor (offline) luta com tudo cheio | O PvP do mapa reaproveita `simulateDuel`, `heroCombatant`, `battleVitals` e `rateLimit`. Diferença: o defensor luta com os vitais atuais e o resultado **não mexe no Elo** (evita farm de ranking) |
| PvE | `battles` com índice único `battles_one_active` (1 luta ativa por usuário), turnos em `/api/battle/*` | As criaturas do mapa abrem uma luta PvE comum com `state.map = {region,x,y,bucket,slot}`. A vitória registra a morte e solta fragmentos |
| Vitais | HP +1 a cada 10 s (`HP_REGEN_SECONDS`). MP/SP +1 a cada 20 s (`vitals.ts`), gravados e derivados pelo relógio do servidor | O status "Recuperando" sai daí. Quem sai de uma luta ferido continua ferido |
| Presença | `player_presence(user_id,last_seen)` + `/api/presence` a cada 60 s, só para o contador "online" | O mesmo batimento passa a atualizar `player_locations.last_seen`. Não abre uma segunda conexão |
| Realtime | Só o chat usa (`postgres_changes` em canal **público** `chat-*`) | **Atenção:** não desligar "Allow public access" nas configurações do Realtime, senão o chat quebra. Os canais do mapa usam `private: true` e seguem as políticas RLS de `realtime.messages` mesmo com o acesso público ligado |
| Chefe do Mundo | `world_bosses` / `world_boss_hits`, vários jogadores atacando ao mesmo tempo (0042) | Molde para os Chefes de Região |
| Objetivos | `goals.ts` + `record_event(p_user, p_event, p_amount)` | As missões de mapa viram objetivos diários/semanais com eventos novos (`map_pvp_win`, `map_hunt`, ...) |
| Migrações | `supabase/migrations/0001…0049` + `todas_as_migracoes.sql` | O mapa ocupa **0050** (estrutura) e **0051** (chefes/fragmentos) |
| Testes | `scripts/dbtest/test-*.ts` contra Postgres real | Novo `test:db:map` |
| Imagens | `public/assets/**.webp`, prompts em `docs/PROMPTS-*.md` | As artes do mapa ficam em `public/maps/` (pedido seu). Os prompts estão neste documento (seção 7) |

### 1.2 Riscos encontrados na auditoria

1. **Payload de Presence pode ser forjado.** Qualquer cliente pode chamar `track({ level: 99 })`. Por isso o Presence serve só para saber quem está conectado. Nível, título, status e HP vêm do servidor (snapshot + broadcast do banco), e todo ataque é validado contra `player_locations`.
2. **Espiar quadros alheios.** Sem RLS, alguém poderia entrar no canal `map:meria:2:2` sem estar lá. A política de `realtime.messages` só deixa entrar no tópico do **seu quadro atual** (seção 3.4).
3. **Esconder-se dentro de uma luta PvE** para não poder ser atacado. Luta PvE iniciada no mapa e parada há mais de 3 min perde a proteção de "Em combate" (seção 4.6).
4. **Deslogar para fugir.** Quem fez PvP nos últimos 30 s continua visível e atacável como "Desconectado" por mais 30 s (configurável).
5. **Cota do Realtime.** Os planos do Supabase limitam conexões simultâneas e mensagens por segundo. Os números atuais estão em *Project Settings → Usage*. O desenho já economiza: só há mensagem quando alguém **troca de quadro ou de status** (dentro do quadro não existe movimento contínuo), e o socket só abre com a aba Mapa aberta.

### 1.3 Ferramentas usadas nesta etapa

- Leitura completa do repositório (rotas, regras, migrações, componentes).
- Pesquisa na web sobre Realtime (fontes no fim do documento).
- **Não usados:** o conector GitHub (falhou ao conectar nesta sessão, mas o repositório já estava clonado localmente) e o "Claude in Chrome" (não existe nesta sessão em nuvem). O **Canva está disponível**, e a proposta de uso está na seção 7.6. Não criei nada na sua conta antes da aprovação.

---

## 2. Lore, regiões e quadros

### 2.1 Regras gerais do mundo

- **Grade:** cada região tem **3×3 quadros** na v1 (63 quadros no total). O schema aceita qualquer tamanho, então regiões podem crescer para 4×4 depois sem migração.
- **Coordenadas:** `x` = coluna (0 = oeste) e `y` = linha (0 = norte), com origem no canto superior esquerdo.
- **Tipos de zona (por quadro):**

| Zona | Ícone | Regras |
|---|---|---|
| `safe` | 🛡️ | Sem combate nenhum. Cura acelerada (×3), loja de fragmentos, depósito de fragmentos, gerência de pet/guilda. Ponto de retorno |
| `pve` | 🌿 | Criaturas sim, PvP não (zona de aprendiz) |
| `pvp` | ⚔️ | PvP aberto dentro da faixa de nível. Escudo pós-luta de 5 s |
| `hardcore` | ☠️ | PvP aberto, **sem escudo**, faixa de nível ±8, perde 50% dos fragmentos carregados (nas outras zonas, 20%). Fragmentos ×1,5 |

- **Proteção de Novato:** abaixo do **Nv. 8** o jogador não ataca nem pode ser atacado em lugar nenhum.
- **Viagem entre regiões:** só pelos **quadros-portal** (marcados com ⛩️). Custa 2 de energia e só é possível com a região liberada pela história.
- **Retornar à base:** uma canalização de 8 s (interrompida se você for atacado) que leva ao quadro `safe` da região. Recarga de 5 min. Não funciona em combate.

### 2.2 Mapa-múndi (grafo de regiões)

```
Valerion ⇄ Sylvandell ⇄ Deserto Âmbar ⇄ Agulhas Congeladas ⇄ Reino de Meria ⇄ Ilhas Celestes ⇄ Fenda do Vazio
 (Cap.0)     (Cap.2)       (Cap.4)           (Cap.6)              (Cap.8)          (Cap.10)          (Cap.13)
```

### 2.3 Regiões

> Os inimigos de cada quadro são os que já existem em `enemies.ts`. Os **Chefes de Região** novos estão marcados com ✦ e precisam de arte (prompts na seção 7.5). Os que reaproveitam arte de raid estão marcados com ♻️.

#### R1 · Valerion — Capital Inicial · Nv. 1–5 · PvP: **desligado** (zona de aprendiz)
*A cidade-fortaleza onde todo herói começa. Do lado de fora das muralhas, o cemitério antigo nunca dorme.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | 🌿 Muralha Norte (vigias, `sombra_fraca`) | ⛩️🌿 Estrada do Rei (portal → Sylvandell) | 🌿 Moinhos Queimados (`culto_acolito`) |
| **1** | 🌿 Cemitério Antigo (`sombra_fraca`, `culto_acolito`) | 🛡️ **Cidadela de Valerion** | 🌿 Porto do Rio (`lobo_corrompido`) |
| **2** | 🌿 Bosque dos Uivos (`lobo_corrompido`) | 🌿 Portão Sul | 🌿 Fazendas Abandonadas (`sombra_fraca`) |

- **Chefe de Região ✦ Guardião do Cemitério:** um cavaleiro esqueleto com lanterna fantasma. Nasce no (0,1).
- **NPCs da Cidadela:** Kaelen (missões do mapa), Ferreiro, Curandeira.

#### R2 · Sylvandell — Floresta da Fronteira · Nv. 3–9 · PvP: **aberto a partir do Nv. 8**
*A floresta élfica onde as raízes guardam nomes esquecidos e as ruínas sussurram à noite.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ⚔️ Copas Ancestrais (`vulto_menor`) | ⚔️ Ruínas Sussurrantes (`vulto_menor`) | ⚔️ Lago da Lua (`javali_corrompido`) |
| **1** | ⚔️ Trilha dos Vultos (`vulto_menor`) | 🛡️ **Santuário de Lyra** | ⚔️ Carvalho Sagrado (`javali_corrompido`) |
| **2** | 🌿 Clareira Corrompida (`javali_corrompido`) | ⛩️🌿 Portal das Raízes (→ Valerion) | ⛩️⚔️ Ponte dos Druidas (→ Deserto) |

- **Chefe ✦ Javali Ancião do Carvalho:** nasce no (2,1).
- A fileira de baixo é 🌿 de propósito: quem chega de Valerion não cai direto no PvP.

#### R3 · Deserto Âmbar — Vale das Ruínas · Nv. 7–15 · PvP: **aberto**
*Dunas sem fim que escondem cidades soterradas e um culto em ascensão.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ⛩️⚔️ Passagem das Areias (→ Sylvandell) | ⚔️ Dunas Cantantes (`escorpiao_ambar`) | ⚔️ Templo do Culto (`lider_cultista`) |
| **1** | ⚔️ Caravana Perdida (`escorpiao_ambar`) | 🛡️ **Oásis de Kher** | ⚔️ Cidade Soterrada (`lider_cultista`) |
| **2** | ⚔️ Cânion Rubro (`escorpiao_ambar`) | ⚔️ Olho da Tempestade (`escorpiao_ambar`) | ⛩️⚔️ Trilha Gelada (→ Agulhas) |

- **Chefe ✦ Verme Âmbar Colossal:** nasce no (1,2).

#### R4 · Agulhas Congeladas — Montanha Sombria · Nv. 13–20 · PvP: **aberto**
*Montanhas de gelo eterno, lar dos anões e de colossos adormecidos.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ⚔️ Pico do Vento Branco (`golem_gelo`) | ⚔️ Coração de Gelo (`golem_gelo`) | ⛩️⚔️ Descida Abissal (→ Meria) |
| **1** | ⚔️ Glaciar Partido (`golem_gelo`) | 🛡️ **Forja de Khaz-Durim** | ⚔️ Minas Profundas (masmorra `minas`) |
| **2** | ⛩️⚔️ Sopé das Agulhas (→ Deserto) | ⚔️ Lago Congelado (`golem_gelo`) | ☠️ Trono do Colosso (`golem_gelo` elite) |

- **Chefe ♻️ Titã de Gelo** (`raids/tita_gelo.webp`): nasce no (2,2).

#### R5 · Reino Abissal de Meria · Nv. 19+ · PvP: **aberto + núcleo hardcore**
*O reino afundado de onde a escuridão nasceu.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ⛩️⚔️ Escadaria Submersa (→ Agulhas) | ⚔️ Recifes de Ossos (`serpente_abissal`) | ⚔️ Jardins de Coral Negro (`serpente_abissal`) |
| **1** | 🛡️ **Farol dos Exilados** | ⚔️ Ruas Afogadas (`serpente_abissal`) | ☠️ Fortaleza de Vorlag (masmorra `fortaleza`) |
| **2** | ⚔️ Fossa Bioluminescente (`serpente_abissal`) | ☠️ Trono Afundado (`lorde_vorlag`) | ⛩️☠️ Corrente Ascendente (→ Ilhas) |

- **Chefe ♻️ Kraken de Meria** (`raids/kraken.webp`): nasce no (1,2).

#### R6 · Ilhas Celestes · Nv. 26–34 · PvP: **aberto**
*Ilhas de pedra acima das nuvens, ligadas por pontes de cristal.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ⚔️ Ninho das Harpias (`harpia_tempestade`) | ⚔️ Pináculo do Éter (`sentinela_eter`) | ⛩️⚔️ Céu Partido (→ Vazio) |
| **1** | ⚔️ Ponte de Cristal (`sentinela_eter`) | 🛡️ **Templo das Nuvens** | ⚔️ Cascatas Invertidas (`harpia_tempestade`) |
| **2** | ⛩️⚔️ Âncora das Marés (→ Meria) | ⚔️ Jardim Suspenso (`harpia_tempestade`) | ☠️ Santuário de Aurion (masmorra `santuario`) |

- **Chefe ♻️ Dragão Celeste** (`raids/dragao.webp`): nasce no (2,2).

#### R7 · Fenda do Vazio — Santuário Final · Nv. 34+ · PvP: **hardcore**
*A borda do mundo, onde a escuridão engole até a luz das estrelas.*

| y\x | 0 | 1 | 2 |
|---|---|---|---|
| **0** | ☠️ Mar de Estrelas Mortas (`devorador_estrelas`) | ☠️ Olho que Tudo Vê (`avatar_nyx` elite) | ☠️ Coroa de Estilhaços (`espectro_vazio`) |
| **1** | ☠️ Ilhas à Deriva (`espectro_vazio`) | ☠️ Abismo (masmorra `abismo`) | ☠️ Nebulosa Sangrenta (`devorador_estrelas`) |
| **2** | ⛩️🛡️ **Último Bastião** (→ Ilhas) | ☠️ Ponte do Fim (`espectro_vazio`) | ☠️ Cemitério de Heróis (`espectro_vazio`) |

- **Chefe ✦ Eco de Nyx:** nasce no (1,0).

---

## 3. Banco de dados e tempo real (Supabase)

### 3.1 Onde fica cada dado

- **Configuração estática** (nomes, imagens, zonas, spawns, pontos onde os avatares aparecem): `src/lib/game/map.ts`, na mesma linha de `regions.ts` e `enemies.ts`. É a fonte para a interface.
- **Espelho em SQL** (`map_regions`, `map_tiles`): só o que as RPCs precisam validar (zona, tamanho da grade, portais, regras de PvP). É preenchido pela migração. O `test:db:map` confere se o TS e o SQL batem.
- **Estado dinâmico:** `player_locations`, `map_pvp_log`, `map_npc_kills`, `map_boss_spawns`, `map_boss_hits`.

### 3.2 Migração `0050_map_system.sql` (esboço para revisão)

```sql
-- 0050: Sistema de Mapa (regiões em quadros, posição dos jogadores, PvP/PvE no mapa).

create table if not exists public.map_regions (
  id              text primary key,                     -- = REGIONS_MAP.id (valerion, sylvandell, ...)
  grid_w          smallint not null check (grid_w between 1 and 8),
  grid_h          smallint not null check (grid_h between 1 and 8),
  unlock_chapter  int      not null default 0,
  min_level       int      not null default 1,
  pvp_level_gap   smallint not null default 5,          -- hardcore usa 8
  shield_seconds  smallint not null default 5 check (shield_seconds between 0 and 30),
  frag_loss_pct   smallint not null default 20 check (frag_loss_pct between 0 and 100),
  sort            smallint not null
);

create table if not exists public.map_tiles (
  region_id   text     not null references public.map_regions (id) on delete cascade,
  x           smallint not null,
  y           smallint not null,
  zone        text     not null check (zone in ('safe','pve','pvp','hardcore')),
  gateway_to  text     references public.map_regions (id),   -- portal para outra região (null = não é portal)
  gateway_x   smallint, gateway_y smallint,                  -- quadro de chegada
  primary key (region_id, x, y)
);

create table if not exists public.player_locations (
  user_id           uuid primary key references auth.users (id) on delete cascade,
  region_id         text     not null default 'valerion',
  tile_x            smallint not null default 1,
  tile_y            smallint not null default 1,
  last_seen         timestamptz not null default now(),
  moved_at          timestamptz not null default now(),
  in_combat_until   timestamptz,          -- lock de combate (PvP no mapa / PvE do mapa)
  combat_with       uuid,                 -- oponente atual (log/replay)
  pvp_shield_until  timestamptz,          -- escudo anti-gank / proteção ao entrar
  recovering_until  timestamptz,          -- nocauteado: não pode sair da base nem atacar
  recall_at         timestamptz,          -- canalização de "Retornar à base" em andamento
  recall_ready_at   timestamptz,          -- recarga do retorno
  vulnerable_until  timestamptz,          -- continua visível/atacável mesmo offline (saída em combate)
  fragments_carried int not null default 0 check (fragments_carried >= 0),
  foreign key (region_id, tile_x, tile_y) references public.map_tiles (region_id, x, y)
);
create index if not exists player_locations_tile_idx on public.player_locations (region_id, tile_x, tile_y, last_seen desc);

create table if not exists public.map_pvp_log (
  id          bigserial primary key,
  attacker    uuid not null references auth.users (id) on delete cascade,
  defender    uuid not null references auth.users (id) on delete cascade,
  winner      uuid not null,
  region_id   text not null, tile_x smallint not null, tile_y smallint not null,
  fragments   int  not null default 0,
  battle_id   uuid,                                   -- registro em battles (replay)
  created_at  timestamptz not null default now()
);
create index if not exists map_pvp_pair_idx on public.map_pvp_log (attacker, defender, created_at desc);
create index if not exists map_pvp_def_idx  on public.map_pvp_log (defender, created_at desc);

-- Criaturas do mapa: instância pessoal. O spawn é determinístico (quadro + janela de 5 min + slot);
-- aqui só se registra o que o jogador já matou.
create table if not exists public.map_npc_kills (
  user_id   uuid not null references auth.users (id) on delete cascade,
  region_id text not null, tile_x smallint not null, tile_y smallint not null,
  bucket    int  not null,          -- floor(epoch / 300)
  slot      smallint not null,
  primary key (user_id, region_id, tile_x, tile_y, bucket, slot)
);

alter table public.wallets add column if not exists fragments int not null default 0 check (fragments >= 0);

-- RLS: o cliente não lê nem escreve direto. Tudo passa pela API (service_role).
alter table public.map_regions      enable row level security;
alter table public.map_tiles        enable row level security;
alter table public.player_locations enable row level security;
alter table public.map_pvp_log      enable row level security;
alter table public.map_npc_kills    enable row level security;
revoke all on public.map_regions, public.map_tiles, public.player_locations,
              public.map_pvp_log, public.map_npc_kills from anon, authenticated;
```

### 3.3 Funções SQL (todas `security definer`, só `service_role` executa)

| Função | O que faz (tudo atômico) |
|---|---|
| `map_enter(p_user)` | Cria a posição se não existir (Cidadela de Valerion) e dá escudo de entrada de 5 s |
| `map_move(p_user, p_region, p_x, p_y)` | `select … for update` na linha do jogador. Valida: destino **adjacente** (4 direções) ou portal; região liberada (o capítulo é passado pela API); fora de combate; fora de `recovering_until` (o nocauteado só sai da base quando acaba); `moved_at + 1,2 s <= now()` (cadência no relógio do banco); sem recall ativo. Grava a posição, zera o escudo se entrou em zona PvP vindo de zona segura e dá escudo de entrada de 3 s. Retorna a nova posição |
| `map_begin_pvp(p_attacker, p_defender, p_lock_sec)` | Trava **as duas linhas em ordem de `user_id`** (evita deadlock). Valida: mesmo quadro; zona `pvp`/`hardcore`; ambos ≥ Nv. 8; nenhum dos dois em combate; defensor sem escudo e online (ou `vulnerable_until > now()`); atacante sem `recovering_until`. Grava `in_combat_until = now() + p_lock_sec` nos dois e **remove o escudo do atacante** (quem ataca perde a proteção). Se falhar, devolve um código: `target_busy`, `target_shielded`, `not_same_tile`, `safe_zone`... |
| `map_end_pvp(p_winner, p_loser, p_region, p_frag_pct, p_shield_sec, p_knockout)` | Move `fragments_carried` do perdedor para o vencedor (pela %), dá escudo ao vencedor, grava `map_pvp_log` e `vulnerable_until` (+30 s) para os dois. Se `p_knockout`, manda o perdedor ao quadro `safe` da região com `recovering_until = now() + 60 s` |
| `map_bank_fragments(p_user)` | Só num quadro `safe`: zera `fragments_carried` e credita em `wallets.fragments` (com registro em `ledger`) |
| `map_recall_start` / `map_recall_finish` | Canalização do retorno: `recall_at` + validação de 8 s no relógio do banco. Ser atacado zera `recall_at` |
| `map_touch(p_user)` | Chamada dentro do `presence_ping` existente: atualiza `last_seen` |

### 3.4 Estratégia de Realtime (latência mínima, sem confiar no cliente)

**Tópicos**
- `map:<regiao>:<x>:<y>`: um por quadro. Usa **Presence** (quem está conectado) e **Broadcast** (eventos do servidor).
- `map:<regiao>`: um por região. Usa só **Broadcast**: chefe nasceu ou morreu, contagem por quadro.

**Autorização: canais privados com RLS em `realtime.messages`**

```sql
-- Tópicos que este usuário pode ouvir agora: o próprio quadro e a própria região.
create or replace function public.my_map_topics() returns text[]
language sql stable security definer set search_path = public as $$
  select array['map:' || region_id || ':' || tile_x || ':' || tile_y, 'map:' || region_id]
  from public.player_locations where user_id = auth.uid()
$$;
revoke execute on function public.my_map_topics() from public, anon;
grant  execute on function public.my_map_topics() to authenticated;

-- Ouvir presence/broadcast só do próprio quadro/região.
create policy "map listen own tile" on realtime.messages for select to authenticated
  using ( realtime.topic() like 'map:%'
          and realtime.messages.extension in ('presence', 'broadcast')
          and realtime.topic() = any (public.my_map_topics()) );

-- Anunciar presença (track) só no próprio quadro. Broadcast pelo cliente: NÃO (só o banco envia).
create policy "map track own tile" on realtime.messages for insert to authenticated
  with check ( realtime.topic() like 'map:%:%:%'
               and realtime.messages.extension = 'presence'
               and realtime.topic() = any (public.my_map_topics()) );
```

No cliente: `supabase.channel(topic, { config: { private: true, presence: { key: characterName } } })`, com `await supabase.realtime.setAuth()` antes. A autorização é checada **ao entrar no canal**. Por isso, em toda troca de quadro, o cliente sai do canal antigo e entra no novo **depois** que o servidor confirmou o movimento.

**Broadcast vindo do banco (fonte da verdade)**

Um trigger `after update on player_locations` chama `realtime.send(payload, 'loc', topic, true)` para o **tópico antigo** (se mudou de quadro: `{ t:'leave', name }`) e para o **novo** (`{ t:'upsert', card }`). O mesmo trigger dispara em mudanças de status (`in_combat_until`, `pvp_shield_until`, `recovering_until`). O `card` só tem dados públicos:

```ts
type MapCard = {
  name: string; level: number; title: string | null; guildTag: string | null;
  portrait: string; frame: string | null; pet: string | null;
  status: "free" | "combat" | "recovering" | "shielded";
  combatUntil?: string; shieldUntil?: string;
  /** Quando deixa de estar "Recuperando" (a vida passa de 30%). O HP exato nunca é exposto. */
  recoverAt?: string;
};
```

As lutas no mapa também disparam `realtime.send(..., 'pvp', tileTopic)` com `{ attacker, defender, winner, battleId }`. O defensor recebe e abre o replay.

**O que o cliente desenha**

```
jogadores visíveis = snapshot(/api/map/tile)  ∪ broadcasts 'loc'      (dados confiáveis do servidor)
                     ∩ presence keys            (cai em ~1–2 s quando a aba fecha / socket cai)
                     ∪ vulnerable_until > now()  (continua atacável mesmo sem presença)
```

- Uma chave de presença falsa só pode fazer aparecer alguém que **já está** naquele quadro segundo o banco. Não dá para injetar jogadores.
- Volume de mensagens: com 30 pessoas num quadro, cada troca de quadro gera 1 leave + 1 upsert. Não há broadcast de "andar dentro do quadro" (os avatares ficam em pontos fixos), então o custo vem só das transições.
- Ao sair da aba Mapa (ou ao perder o foco por mais de 2 min), o canal fecha. O batimento de 60 s continua e segura o `last_seen`.
- Se o Realtime cair, o cliente consulta `/api/map/tile` a cada 10 s, como o chat já faz.

### 3.5 API (todas `action()` com Zod `.strict()` e rate limit)

| Rota | Corpo | Notas |
|---|---|---|
| `GET /api/map/state` | – | Minha posição, status, escudo, fragmentos, recall, e o snapshot do quadro |
| `GET /api/map/tile?r=&x=&y=` | – | Só do **próprio** quadro: cards dos presentes (`last_seen < 90 s` ou `vulnerable_until`) e spawns PvE do bucket atual (sem os já mortos por mim) |
| `GET /api/map/region?r=` | – | Contagem por quadro + lista resumida (cache de 10 s no servidor). Alimenta o radar e o minimapa |
| `POST /api/map/move` | `{ region, x, y }` | `map_move`. Limite de 60/min |
| `POST /api/map/travel` | `{ to }` | Portal entre regiões: 2 de energia e região liberada |
| `POST /api/map/challenge` | `{ target }` | Fluxo PvP (seção 4). Limite de 10/min |
| `POST /api/map/hunt` | `{ slot }` | Abre uma luta PvE comum (reaproveita a criação de `/api/battle/start`) |
| `POST /api/map/boss/attack` | `{ spawnId }` | Molde do `world-boss/attack` |
| `POST /api/map/recall` | `{ action: 'start'|'finish' }` | Retornar à base |
| `POST /api/map/bank` | – | Depositar fragmentos (só em `safe`) |

---

## 4. Fluxo de batalha no mapa

### 4.1 PvP: sequência

> **Atualizado:** o PvP aprovado é **ao vivo em turnos** (seção 8.1). A sequência abaixo vale para as checagens e travas; a luta em si não é mais simulada de uma vez.

```
Jogador A clica no avatar de B ─► ChallengeSheet (nível, status, risco: "Você está com 34% de vida")
   └─► POST /api/map/challenge { target: "B" }
        1. rateLimit pvp-target A→B (3/h) · limite diário de "Confrontos no mapa" (20/dia, separado da Arena)
        2. loadPlayer(A), loadPlayer(B) · A.hp ≥ 15% · nenhum dos dois com luta PvE ativa (battles_one_active)
        3. map_begin_pvp(A, B, lock = 8 s)   ◄── ponto de exclusão mútua (2 atacantes no mesmo alvo: só 1 passa)
        4. spend_energy(A, 5)
        5. simulateDuel(A com vitais atuais, B com vitais ATUAIS)   ◄── diferente da Arena (lá B luta cheio)
        6. set_hp/set_vitals para A **e** B
        7. map_end_pvp(vencedor, perdedor, frag%, escudo, knockout = hp_perdedor == 0)
        8. battles: registro para A e para B (replay) · record_event('map_pvp' / 'map_pvp_win')
        9. grant_rewards(vencedor): XP/ouro na escala do nível do PERDEDOR, com retorno decrescente por par
       10. realtime.send('pvp', tópico do quadro)
   ◄── resposta: log + resultado → o mesmo modal de replay da Arena
```

- **Lock de 8 s:** cobre a animação do replay. Durante esse tempo os dois aparecem como **⚔️ Em combate** para todos no quadro, e ninguém mais pode atacar nenhum dos dois.
- **Bloqueio de alvo em combate:** feito no passo 3 (banco). A interface já mostra o card desabilitado pelo status do broadcast, mas quem decide é o servidor.

### 4.2 Depois da luta (o risco)

| Situação | Efeito |
|---|---|
| Vencedor | Fica no quadro com a vida que sobrou. **Escudo de 5 s** (0 s no hardcore). Se HP < 30%, aparece como 🩹 **Recuperando**, ou seja, é um alvo convidativo. Para se salvar, precisa andar até a base (cadência de 1,2 s por quadro) ou canalizar o retorno (8 s, interrompido por ataque) |
| Perdedor com HP > 0 | Fica no quadro, sem escudo, e também pode aparecer como "Recuperando" |
| Perdedor nocauteado (HP 0) | Vai para o quadro 🛡️ da região com 10% de vida e fica 60 s em `recovering_until` (não sai da base) |
| Fragmentos | O perdedor entrega **20%** dos fragmentos carregados (**50%** no hardcore) ao vencedor. O que está depositado nunca se perde |
| Deslogar | Os dois ficam atacáveis por mais 30 s (`vulnerable_until`) mesmo offline |
| Vingança | Por 10 min, o perdedor pode atacar quem o venceu ignorando o limite 3/h (a faixa de nível continua valendo) |

### 4.3 Configuração (sem mexer em código)

- Por região, em `map_regions`: `shield_seconds` (0–30), `pvp_level_gap`, `frag_loss_pct`.
- Global, em `src/lib/game/map.ts`: `MAP_RULES = { moveCooldownMs: 1200, pvpLockSec: 8, pvpEnergy: 5, dailyMapDuels: 20, newbieLevel: 8, knockoutRecoverSec: 60, vulnerableSec: 30, recallChannelSec: 8, recallCooldownSec: 300, safeRegenMult: 3 }`.
- **Modo hardcore global** (evento de fim de semana, por exemplo): uma linha em `game_events`, que já existe, sobrescreve `shield_seconds = 0` e `frag_loss_pct = 50`.

### 4.4 Anti-abuso

- O PvP no mapa **não mexe no Elo** da temporada. O ranking continua sendo da Arena.
- Retorno decrescente por par: a partir da 3ª vitória sobre o mesmo alvo no dia, a recompensa cai para 25% e não entra nas missões (evita farm entre contas parceiras).
- Mesma guilda: não pode atacar.
- Tudo é validado no servidor: mesmo quadro, nível, zona, escudo e combate.

### 4.5 PvE no mapa

- **Criaturas (instância pessoal):** para cada quadro e janela de 5 min (`bucket = floor(epoch/300)`), um RNG com semente `hash(region,x,y,bucket)` sorteia de 2 a 4 criaturas da tabela de spawn do quadro. Todo mundo vê o mesmo sorteio, mas cada um mata as suas (`map_npc_kills`). Não tem disputa nem roubo de presa, e não precisa de tabela de spawn.
- **Caçar:** `POST /api/map/hunt {slot}` valida o slot e abre a **luta por turnos já existente**, com `state.map`. Na vitória, `/api/battle/action` (uma pequena extensão) grava a morte, credita de 1 a 3 fragmentos **carregados** e chama `record_event('map_hunt')`. O custo de energia é o mesmo da Caçada, e o limite diário é separado (30 caçadas no mapa).
- **Errantes** (`encounters.ts`): a mesma chance de 4% vale aqui. Um Errante no mapa aparece como um card dourado.
- **Chefes de Região (vida compartilhada):** tabela `map_boss_spawns` (0051) com o mesmo desenho de `world_bosses`/`world_boss_hits`. Um chefe nasce a cada 2 h no quadro marcado e dura 30 min, com aviso por broadcast no tópico da região. Recompensas por faixa de dano: fragmentos (×10), baú e chance de item do conjunto da região. Atacar o chefe **não protege contra PvP**: brigar perto do chefe faz parte do jogo.

### 4.6 Status do jogador (visto por todos)

| Status | Regra (calculada no servidor, com o horário de expiração enviado ao cliente) |
|---|---|
| 🟢 Livre | Nenhum dos abaixo |
| ⚔️ Em combate | `in_combat_until > now()`, **ou** luta PvE do mapa ativa e com ação nos últimos 3 min |
| 🩹 Recuperando | Vida < 30% (`recoverAt` calculado com o regen de 10 s) **ou** `recovering_until > now()` |
| 🛡️ Protegido | `pvp_shield_until > now()` **ou** quadro `safe` **ou** nível < 8 |

### 4.7 Missões de mapa

Entram no sistema de Objetivos (`goals.ts` + `record_event`), sem tela nova. O tracker do mapa mostra só as missões ligadas ao mapa.

| Tipo | Missão | Evento | Recompensa |
|---|---|---|---|
| Diária | Derrote 5 jogadores no mapa | `map_pvp_win` | 30 fragmentos + 💎 |
| Diária | Cace 15 criaturas no mapa | `map_hunt` | 20 fragmentos + XP |
| Diária | Explore 6 quadros diferentes | `map_tile_visit` (distintos por dia) | 10 fragmentos |
| Diária | Cause dano a um Chefe de Região | `map_boss_hit` | Baú |
| Semanal | Deposite 300 fragmentos | `map_bank` | Título "Andarilho" |
| Semanal | Vença 3 jogadores em zona ☠️ | `map_pvp_win_hc` | Moldura cosmética |
| Conquista | Visite os 63 quadros | `map_tile_visit` | Título "Cartógrafo de Aethelgard" |

**Loja do Bastião** (em todo quadro 🛡️): troca fragmentos depositados por poções, materiais de forja, baús e cosméticos exclusivos do mapa.

---

## 5. UI/UX do mapa

### 5.1 Layout

**Desktop (≥ 1024 px)**
```
┌────────────────────────────────────────────────────────────────────────────┐
│ 🧭 Sylvandell · Carvalho Sagrado (2,1)   ⚔️ PvP ABERTO   🟢 Livre  🛡️ 3s    │
│ ❤️▬▬▬▬▬▭ 82%   ⚡ 34/50   💠 Fragmentos: 12 (carregados)   [⟲ Base]       │
├───────────────────────────────────────────────────┬────────────────────────┤
│                    ▲  (borda norte: Lago da Lua)  │  MINIMAPA 3×3           │
│   ┌───────────────────────────────────────────┐  │  ┌──┬──┬──┐ • = gente   │
│ ◄ │   IMAGEM DO QUADRO 16:9 (next/image)       │ ►│  │  │ •│  │ ★ = chefe   │
│   │     (◉ Kael Nv12)   (◉ Lia Nv10 ⚔️)        │  │  ├──┼──┼──┤ 🛡️ = base   │
│   │          (🐗 Javali)  (★ VOCÊ)             │  │  │  │🛡️│◉ │             │
│   │   (🐗 Javali)              (◉ Bran 🩹)      │  │  ├──┼──┼──┤             │
│   └───────────────────────────────────────────┘  │  │  │⛩️│⛩️│             │
│                    ▼                              │  └──┴──┴──┘             │
├───────────────────────────────────────────────────┤ [Este quadro][Região]   │
│ Registro: "Lia derrotou Bran (−3 💠)" · "Chefe nasceu em (2,1)!"            │  ◉ Kael  Nv12 [GLD] 🟢 ⚔️│
│                                                    │  ◉ Lia   Nv10 🐺  ⚔️     │
│                                                    │  ◉ Bran  Nv11    🩹 ⚔️   │
│                                                    ├────────────────────────┤
│                                                    │ MISSÕES DO MAPA        │
│                                                    │ ▸ Derrote 5 jog. 2/5   │
│                                                    │ ▸ Cace 15 criat. 9/15  │
└───────────────────────────────────────────────────┴────────────────────────┘
```

**Celular (< 768 px)**
- Quadro em largura total, proporção 4:5, `object-cover` com o foco na "área segura" central (seção 7.1). Os pontos dos avatares ficam sempre dentro dela, então nada importante é cortado.
- Navegação: **toque nas bordas** (faixas de 56 px com chevron) e **deslize** (swipe) na imagem. Não usar D-pad flutuante: ele cobriria o mapa.
- Abaixo do quadro, uma gaveta com abas **Jogadores · Mapa · Missões**. "Jogadores" vem aberta e mostra a lista do quadro em cards com 44 px de altura mínima.
- Toque num avatar abre uma folha inferior com o card e o botão "⚔️ Desafiar".

### 5.2 Componentes (`src/components/game/map/`)

| Componente | Responsabilidade |
|---|---|
| `MapView.tsx` | Container da aba: junta os hooks, o layout responsivo e as transições |
| `TileViewport.tsx` | Imagem do quadro atual + transição. **Pré-carrega os 4 vizinhos** com `new Image()` + `decode()`, então a troca é instantânea |
| `EdgeNav.tsx` | 4 bordas clicáveis. O chevron **pulsa** quando o vizinho tem jogadores ou chefe. Destino travado (região bloqueada) mostra 🔒 + tooltip |
| `PlayerPin.tsx` | Avatar (componente `Avatar` existente) + anel de status + tag de nível. O ponto vem de `hash(name) % spots.length` no `spots` do quadro, então não pula entre renders |
| `NpcPin.tsx` / `BossPin.tsx` | Criaturas e chefe (barra de vida compartilhada) |
| `MiniMap.tsx` | Grade CSS da região sobre `master.webp` desfocado. Marca bases, portais, contagem por quadro, chefe e **névoa** nos quadros nunca visitados (`localStorage` + objetivo de exploração) |
| `WorldMap.tsx` | Mapa-múndi das 7 regiões (botão no minimapa), com o total online em cada uma |
| `RegionRoster.tsx` | Abas "Este quadro" / "Região". Cada linha mostra avatar, nome, Nv., [TAG], pet, título e status. Botão de desafio inline |
| `ChallengeSheet.tsx` | Confirmação: comparação de nível, status do alvo, **sua vida atual** e o risco de fragmentos na zona |
| `MapQuestTracker.tsx` | Missões filtradas de `/api/goals` |
| `MapLog.tsx` | Eventos do quadro e da região (lutas, chefe), com `aria-live="polite"` |
| `hooks/useMapState.ts` | Posição + movimento **otimista**: a transição começa no clique e volta atrás se o servidor recusar (< 200 ms na prática) |
| `hooks/useMapRealtime.ts` | Entra e sai do canal privado do quadro e da região, junta snapshot + broadcast + presence, faz polling de reserva |

### 5.3 Movimento e animação (`emil-design-eng` + `web-design-guidelines`)

- **Troca de quadro:** um deslize de 12% na direção do movimento + opacidade, com **200 ms** e `cubic-bezier(0.23, 1, 0.32, 1)` (ease-out forte). Só `transform`/`opacity` (GPU), via `transform: "translateX(...)"` em string, não `x`, para não perder quadros enquanto a imagem decodifica. É interrompível: cliques rápidos redirecionam a animação em vez de enfileirar.
- **Navegação por teclado (setas/WASD):** sem deslize, só um fade de 80 ms. Ação repetida centenas de vezes não deve ter animação lenta.
- **Pulso nas bordas:** `opacity` 0.4↔1 em 1,6 s, só quando há algo no vizinho. Desligado com "menos movimento" (`settings.ts` + `prefers-reduced-motion`).
- **Hover** só com `@media (hover: hover) and (pointer: fine)`: brilho na borda e um leve aumento de escala no pin. Nada de hover em toque.
- **Avatares entrando:** escala de `0.95` para `1` + opacidade em 180 ms, com stagger de 40 ms. Saindo: 120 ms (a saída é mais rápida que a entrada).
- **Botões:** `:active { transform: scale(0.97) }`.
- **Acessibilidade:** o quadro é uma `<section aria-label="Carvalho Sagrado, Sylvandell, zona PvP">`. Os pins são `<button>` com `aria-label="Lia, nível 10, em combate"`. As bordas são `<button>` com o nome do destino. Há foco visível em tudo, e o `MapLog` anuncia entradas, saídas e lutas.

### 5.4 Performance

- **Imagens:** o arquivo-fonte tem 1920×1080 em WebP com qualidade ~85 (cerca de 180–300 KB). O `next/image` entrega AVIF/WebP no tamanho do aparelho com `sizes="(min-width:1024px) 70vw, 100vw"`. O vizinho só é pré-carregado depois que o quadro atual termina de carregar (`fetchPriority="low"`).
- No máximo **24 pins** desenhados. O resto vira "+N" e aparece na lista.
- Sem polling de alta frequência: o Realtime é o caminho normal e o polling de 10 s só entra se ele cair.
- **Enquanto as artes não chegam:** cada quadro usa a arte da região que já existe, recortada por CSS (`background-size: 300% 300%; background-position: x*50% y*50%`). A aba pode ir para o ar antes de gerar as 63 imagens.

---

## 6. Plano de implementação (depois da aprovação)

| Fase | Entrega | Arquivos principais |
|---|---|---|
| **F1 · Base** | Migração 0050 (tabelas, RPCs de mover/entrar/recall/depósito, espelho dos quadros), `map.ts`, rotas `state/tile/region/move/travel/recall/bank`, batimento → `last_seen`, `test:db:map` | `supabase/migrations/0050_map_system.sql`, `src/lib/game/map.ts`, `src/lib/game/mapServer.ts`, `src/app/api/map/**` |
| **F2 · Interface** | Aba 🧭 Mapa, viewport com placeholder recortado, bordas, minimapa, mapa-múndi, teclado/swipe, versão celular | `src/components/game/map/*`, `GameApp.tsx` (TABS) |
| **F3 · Tempo real** | Políticas de `realtime.messages`, trigger de broadcast, `useMapRealtime`, radar do quadro e da região | migração 0050 (parte RLS), hooks |
| **F4 · PvP** | `map_begin_pvp`/`map_end_pvp`, `/api/map/challenge`, escudo, nocaute, fragmentos, vingança, saída em combate, replay para o defensor | rota + RPCs + `ChallengeSheet` |
| **F5 · PvE** | Spawn determinístico, `/api/map/hunt` + extensão de `battle/action`, Chefes de Região (0051), missões no `goals.ts`, Loja do Bastião | `mapSpawns.ts`, `0051_map_bosses.sql` |
| **F6 · Arte e polimento** | Troca das artes geradas, `spots` por quadro, balanceamento (`sim:map`), revisão de acessibilidade | `public/maps/**` |

**Testes antes de cada entrega:** `npm run typecheck`, `npm run lint:security` e `npm run test:db:map`. Este último cobre: adjacência, cadência, região bloqueada, zona segura, **dois ataques simultâneos no mesmo alvo (só um vence)**, escudo, nocaute e transferência de fragmentos. Também um teste manual com dois navegadores (Playwright) para presence e broadcast.

---

## 7. Pacote de prompts de imagem (Gemini / Canva)

### 7.1 Especificação técnica

- **Arquivo:** `/public/maps/<regiao>/tile_<x>_<y>.webp`, 1920×1080 (16:9), qualidade 85. Mais um `/public/maps/<regiao>/master.webp` por região (minimapa e tela de carregamento).
- **Área segura:** os 70% centrais da imagem (horizontal e vertical) devem ter **chão aberto e caminhável**. É ali que os avatares aparecem, e no celular as bordas são cortadas.
- **Saídas:** estradas, rios e trilhas saem pelo **meio** das bordas que têm vizinho. Assim o jogador vê de verdade para onde está indo. As emendas não precisam ser perfeitas, porque os quadros aparecem um de cada vez com deslize e vinheta.
- **Luz igual em tudo:** sol baixo vindo do **canto superior esquerdo**, sombras longas e suaves para baixo e para a direita. Isso deixa os pins (com sombra para a direita) coerentes com o cenário.
- **Ângulo igual em tudo:** vista de cima em 3/4 (câmera a ~60°, quase de cima), sem perspectiva de horizonte.

### 7.2 Como gerar com consistência no Gemini

1. Gere primeiro o **master** da região (7.4) e escolha a melhor versão.
2. Para cada quadro, **anexe o master** e escreva: *"Use the attached image only as style, palette and lighting reference."* Depois cole o PREFIXO + o prompt do quadro + o SUFIXO.
3. Para quadros vizinhos, anexe também o vizinho já pronto: *"The attached second image is the tile to the WEST of this one; continue the road and terrain so the left edge matches its right edge."*
4. Se a saída vier abaixo de 1920 px, amplie 2× (Upscayl, ou o upscale do Higgsfield, que está conectado aqui) e converta: `npx sharp-cli -i in.png -o tile_1_1.webp -f webp -q 85`.

**PREFIXO (colar no começo de todos os quadros):**
```
Seamless game map tile for a 2D fantasy RPG, top-down three-quarter view (camera at about 60 degrees, almost bird's-eye, no horizon, no sky visible), hand-painted digital painting, rich painterly textures, soft late-afternoon sunlight coming from the top-left with long soft shadows toward the bottom-right, large open walkable ground in the central 70% of the image,
```
**SUFIXO (colar no fim de todos os quadros):**
```
no characters, no people, no creatures, no text, no letters, no UI, no icons, no frame, no border, no watermark, 16:9 landscape, 1920x1080, highly detailed, consistent art style.
```

> Em cada prompt, `EXITS:` diz por quais bordas o caminho continua. O prompt cobre só a paisagem: personagens e criaturas são desenhados pela interface.

### 7.3 Prompts por quadro

#### R1 · Valerion: paleta de pedra cinza-azulada, telhados terracota, grama verde-oliva, luz dourada de fim de tarde
| Arquivo | Prompt (entre PREFIXO e SUFIXO) |
|---|---|
| `valerion/tile_0_0.webp` | Northern outer wall of a medieval fortress city, thick grey-blue stone ramparts running along the top edge, two watchtowers with dim torches, a grassy patrol path below the wall, scattered barrels and wooden barricades. EXITS: east and south paths. |
| `valerion/tile_1_0.webp` | The King's Road, a wide cobblestone road running north to south through green meadows, an old stone milestone and a weathered banner pole, a wooden waystation shed at the roadside. EXITS: road continues to the north edge (to the forest) and south edge; side paths east and west. |
| `valerion/tile_2_0.webp` | Burned windmills on a hill, charred wooden blades, scorched wheat fields, small ritual circles of black candles on the ground, smoke wisps. EXITS: west and south paths. |
| `valerion/tile_0_1.webp` | Ancient cemetery outside the city walls, mossy tombstones, a crumbling mausoleum with a broken iron gate, twisted dead trees, low pale-green mist between graves, faint ghostly glow. EXITS: east and north and south paths. |
| `valerion/tile_1_1.webp` | Central citadel plaza of a fortified medieval city, wide circular cobblestone square, a large fountain with a knight statue, market stalls with colorful awnings, a healer's tent with herbs, a blacksmith forge with glowing coals, guild banners, warm and safe atmosphere. EXITS: streets leaving through the middle of all four edges. |
| `valerion/tile_2_1.webp` | River port district, wooden docks on a calm blue river along the east side, moored fishing boats, stacked crates and nets, a stone warehouse. EXITS: west and north and south paths. |
| `valerion/tile_0_2.webp` | Howling woods, dense dark pine forest with a winding dirt trail, broken wagon wheel, claw marks on tree trunks, scattered bones, blue-grey dusk shadows. EXITS: north and east trails. |
| `valerion/tile_1_2.webp` | Southern city gate, a massive stone gatehouse with an open portcullis along the top edge, a dirt road heading south into open plains, guard braziers. EXITS: north (through gate), east, west. |
| `valerion/tile_2_2.webp` | Abandoned farmlands, overgrown crop fields, an empty farmhouse with a collapsed roof, rotting scarecrow, wooden fences, shadowy purple corruption creeping on the soil. EXITS: north and west paths. |

#### R2 · Sylvandell: verdes profundos, prata-lunar, raízes gigantes, ruínas élficas brancas com runas ciano suaves
| Arquivo | Prompt |
|---|---|
| `sylvandell/tile_0_0.webp` | Ancient canopy forest floor, colossal tree trunks with silver bark, giant roots forming natural arches, glowing blue mushrooms, shafts of light through leaves. EXITS: east and south trails. |
| `sylvandell/tile_1_0.webp` | Whispering elven ruins, broken white marble columns overgrown with ivy, a cracked circular stone floor with faint cyan runes, fallen statue head. EXITS: west, east, south. |
| `sylvandell/tile_2_0.webp` | Moon Lake, a calm silver lake in a forest clearing reflecting the light, stepping stones, white lotus flowers, an elven stone pier. EXITS: west and south paths along the shore. |
| `sylvandell/tile_0_1.webp` | Trail of the Wraiths, a narrow mossy path between leaning trees, hanging veils of grey moss, faint purple wisps floating, abandoned lanterns. EXITS: north, east, south. |
| `sylvandell/tile_1_1.webp` | Sanctuary of Lyra, a serene elven sanctuary built around a giant sacred tree, white stone terraces, a moon-shaped healing pool glowing softly, wooden elven pavilions with silver roofs, hanging crystal lanterns, peaceful and safe. EXITS: paths through the middle of all four edges. |
| `sylvandell/tile_2_1.webp` | Sacred oak grove, an enormous ancient oak in the north-east corner with dark corruption veins on its bark, trampled earth, uprooted bushes, tusk marks. EXITS: west, north, south. |
| `sylvandell/tile_0_2.webp` | Corrupted clearing, a circle of withered grey grass, twisted black thorn bushes, a small dark pool, healthy forest at the edges. EXITS: north and east. |
| `sylvandell/tile_1_2.webp` | Gate of Roots, giant intertwined roots forming a natural archway at the bottom edge leading out of the forest, glowing green runes on the roots, a dirt road going south. EXITS: north, east, west, south (archway to Valerion). |
| `sylvandell/tile_2_2.webp` | Druids' Bridge, an old stone bridge crossing a forest stream toward the east edge where the trees thin into sandy dry land, druid standing stones. EXITS: west, north, east (toward the desert). |

#### R3 · Deserto Âmbar: âmbar, ocre, areia dourada, pedra arenito vermelha, céu sem nuvens (não aparece), calor tremulante
| Arquivo | Prompt |
|---|---|
| `deserto/tile_0_0.webp` | Sand Passage, the last dry shrubs and forest trees at the west edge giving way to golden dunes, a half-buried stone road, a wooden signpost. EXITS: west (to forest), east, south. |
| `deserto/tile_1_0.webp` | Singing dunes, rippled amber sand dunes with wind streaks, a giant ribcage skeleton half-buried, wind-blown sand trails. EXITS: west, east, south. |
| `deserto/tile_2_0.webp` | Cult temple, a sandstone ziggurat with a hollow-eye symbol carved above the entrance, purple banners torn by wind, ritual braziers with violet flames. EXITS: west and south. |
| `deserto/tile_0_1.webp` | Lost caravan, overturned wooden wagons and torn canvas, spilled spice sacks and pottery, camel saddles, footprints in the sand. EXITS: north, east, south. |
| `deserto/tile_1_1.webp` | Oasis of Kher, a lush desert oasis with a turquoise pond and palm trees, colorful merchant tents and rugs, a sandstone well, hanging lanterns, caravan camels' troughs, safe and welcoming. EXITS: paths through the middle of all four edges. |
| `deserto/tile_2_1.webp` | Buried city, tops of ancient sandstone buildings and domes emerging from the sand, a collapsed archway, stairs leading down into darkness. EXITS: west, north, south. |
| `deserto/tile_0_2.webp` | Red canyon, narrow red sandstone canyon floor with layered rock walls at the edges, dry riverbed, scorpion burrows. EXITS: north and east. |
| `deserto/tile_1_2.webp` | Eye of the storm, a wide flat area with a swirling sandstorm wall around the edges, calm center with cracked earth, a buried giant worm tunnel crater in the middle. EXITS: north, west, east. |
| `deserto/tile_2_2.webp` | Frozen trail, desert sand on the west side turning into rocky foothills with patches of snow toward the east edge, a mountain path climbing east. EXITS: west, north, east (toward the mountains). |

#### R4 · Agulhas Congeladas: branco-azulado, gelo turquesa, rocha cinza escura, brasas laranja das forjas anãs
| Arquivo | Prompt |
|---|---|
| `agulhas/tile_0_0.webp` | White Wind Peak, a snowy mountain plateau with sharp ice spires at the edges, wind-swept snow drifts, frozen banners of an old outpost. EXITS: east and south. |
| `agulhas/tile_1_0.webp` | Heart of Ice, a huge glowing turquoise ice crystal embedded in the ground at the center-top, frozen shards around it, blue light reflecting on the snow. EXITS: west, east, south. |
| `agulhas/tile_2_0.webp` | Abyssal descent, a mountain ledge with stone stairs going down the east edge into dark teal mist, icicles, chains anchored to rock. EXITS: west, south, east (down to Meria). |
| `agulhas/tile_0_1.webp` | Broken glacier, cracked blue glacier surface with deep crevasses, ice bridges, a frozen waterfall at the west edge. EXITS: north, east, south. |
| `agulhas/tile_1_1.webp` | Forge-hold of Khaz-Durim, a dwarven mountain fortress courtyard carved in stone, great forges with glowing orange fire and smoke, anvils, rune-carved pillars, warm braziers melting the snow, safe and sturdy. EXITS: roads through the middle of all four edges. |
| `agulhas/tile_2_1.webp` | Deep mines entrance, a dwarven mine portal carved in the mountainside on the east, mine carts on rails, wooden supports, piles of ore with blue crystals. EXITS: west, north, south. |
| `agulhas/tile_0_2.webp` | Foothills of the Needles, rocky foothills where snow fades into dry sand at the west edge, a winding mountain path, a dwarven waystone. EXITS: west (to desert), north, east. |
| `agulhas/tile_1_2.webp` | Frozen lake, a perfectly flat frozen lake with cracks and trapped bubbles, snowy shore, an ice fishing hut. EXITS: north, west, east. |
| `agulhas/tile_2_2.webp` | Throne of the Colossus, a colossal stone throne carved into the mountain at the south-east, broken giant chains, huge frozen footprints, ominous dark atmosphere, hostile and dangerous. EXITS: west and north. |

#### R5 · Reino Abissal de Meria: azul-petróleo profundo, bioluminescência ciano e violeta, coral negro, ruínas afogadas
| Arquivo | Prompt |
|---|---|
| `meria/tile_0_0.webp` | Submerged stairway, ancient stone stairs descending from the north-west into a sunken kingdom, shallow dark water, seaweed on the steps, floating bubbles. EXITS: north-west (up to the mountains), east, south. |
| `meria/tile_1_0.webp` | Reef of bones, a field of giant sea creature bones covered in coral, glowing cyan anemones, sand of the sea floor. EXITS: west, east, south. |
| `meria/tile_2_0.webp` | Black coral gardens, tall black and violet coral formations, bioluminescent jellyfish-like lights, sunken statues. EXITS: west and south. |
| `meria/tile_0_1.webp` | Lighthouse of the Exiles, a ruined stone lighthouse on a small rock island emitting a warm protective golden light bubble, makeshift camp of tents and crates, rescued lanterns, safe haven in the abyss. EXITS: paths through the middle of all four edges. |
| `meria/tile_1_1.webp` | Drowned streets, flooded avenues of a sunken city, collapsed arches, street lamps glowing teal, debris and kelp. EXITS: all four edges. |
| `meria/tile_2_1.webp` | Fortress of Vorlag gate, a massive dark iron fortress gate on the east side with jagged spikes and a hollow-eye emblem glowing purple, dark water pools, dangerous. EXITS: west, north, south. |
| `meria/tile_0_2.webp` | Bioluminescent trench, a deep sea trench edge with glowing blue plankton, giant clams, steep drop at the south edge. EXITS: north and east. |
| `meria/tile_1_2.webp` | Sunken throne, a huge throne room of a drowned palace open to the water, broken crown on the floor, giant tentacle marks on pillars, purple glow, menacing. EXITS: north, west, east. |
| `meria/tile_2_2.webp` | Ascending current, a vertical whirlpool of glowing water rising toward the east edge like a pillar of light, swirling debris, open area. EXITS: west, north, east (upward to the sky islands). |

#### R6 · Ilhas Celestes: branco-pérola, ouro, céu e nuvens douradas visíveis *entre* as ilhas (de cima), cristais ciano
| Arquivo | Prompt |
|---|---|
| `ilhas/tile_0_0.webp` | Harpy nests, a rocky floating island seen from above with giant woven nests of branches and feathers, storm-grey clouds below, scattered feathers. EXITS: east and south via stone bridges. |
| `ilhas/tile_1_0.webp` | Ether pinnacle, a floating island with a tall white spire topped by a glowing cyan crystal, floating rune stones orbiting. EXITS: west, east, south via bridges. |
| `ilhas/tile_2_0.webp` | Broken sky, the edge of a floating island where the air cracks into a dark purple rift toward the east edge, unstable floating rocks. EXITS: west, south, east (toward the void). |
| `ilhas/tile_0_1.webp` | Crystal bridge, a long glowing crystal bridge spanning between two floating islands across the tile, golden clouds far below. EXITS: all four edges. |
| `ilhas/tile_1_1.webp` | Temple of the Clouds, a white and gold temple complex on the largest floating island, gardens with white trees, a reflecting pool, golden domes, wind chimes, peaceful and safe. EXITS: bridges through the middle of all four edges. |
| `ilhas/tile_2_1.webp` | Inverted waterfalls, a floating island with waterfalls flowing upward into the sky, rainbows in the mist, mossy rocks. EXITS: west, north, south. |
| `ilhas/tile_0_2.webp` | Anchor of the tides, a giant ancient chain anchoring a floating island downward through the clouds at the south-west, glowing teal water vapor rising from below. EXITS: north, east, south-west (down to Meria). |
| `ilhas/tile_1_2.webp` | Hanging garden, a floating garden island with blooming white and gold flowers, broken marble benches, ivy hanging off the edges into the sky. EXITS: north, west, east. |
| `ilhas/tile_2_2.webp` | Sanctuary of Aurion, a grand ruined dragon sanctuary on a floating island, enormous claw marks on golden tiles, scattered pearl-white scales, corrupted violet cracks, dangerous. EXITS: west and north. |

#### R7 · Fenda do Vazio: preto profundo, violeta, magenta escuro, poeira estelar, rochas flutuando no vazio, sem chão "normal"
| Arquivo | Prompt |
|---|---|
| `vazio/tile_0_0.webp` | Sea of dead stars, floating dark rock platforms over an endless black void filled with dim dying stars, stardust bridges connecting platforms. EXITS: east and south. |
| `vazio/tile_1_0.webp` | The all-seeing eye, a large circular obsidian platform with a giant faint violet eye shape glowing in the void beneath it, shattered pillars. EXITS: west, east, south. |
| `vazio/tile_2_0.webp` | Crown of shards, a platform surrounded by huge black crystal shards forming a crown shape, magenta light leaking from cracks. EXITS: west and south. |
| `vazio/tile_0_1.webp` | Drifting islands, small rock islands drifting apart in the void, broken ruins of a city floating, chains of light holding them together. EXITS: north, east, south. |
| `vazio/tile_1_1.webp` | The abyss, a massive spiraling hole in the center of a broken platform leading to absolute darkness, rings of floating debris, swirling violet energy. EXITS: all four edges around the rim. |
| `vazio/tile_2_1.webp` | Bleeding nebula, a platform under a crimson and violet nebula cloud, red dust on the ground, glowing star fragments embedded in rock. EXITS: west, north, south. |
| `vazio/tile_0_2.webp` | The Last Bastion, a fortified stone outpost with a glowing golden barrier dome holding back the void, campfires, banners of all kingdoms, tents of heroes, a crystal waypoint, safe last refuge. EXITS: north, east, and a glowing portal at the west edge (back to the sky islands). |
| `vazio/tile_1_2.webp` | Bridge of the end, a narrow ancient bridge of light crossing the void, broken in places with floating segments. EXITS: west, east, north. |
| `vazio/tile_2_2.webp` | Graveyard of heroes, a platform full of broken swords and shields planted in the ground like gravestones, faded banners, ghostly blue light, melancholic. EXITS: west and north. |

### 7.4 Masters das regiões (`/public/maps/<regiao>/master.webp`)

Use o PREFIXO, mas troque "Seamless game map tile" por **"Complete overview map of a single region"** e "1920x1080" por **"2048x2048 square"**. Depois acrescente:

> *"Divided naturally into a 3 by 3 layout of distinct areas: [as 9 áreas da tabela da região, em ordem da esquerda para a direita, de cima para baixo], connected by roads and paths."*

Exemplo (Valerion):
```
Complete overview map of a single region for a 2D fantasy RPG, top-down three-quarter view, hand-painted digital painting, soft late-afternoon sunlight from the top-left, square 2048x2048, a fortress city region divided naturally into a 3 by 3 layout of distinct areas: top row northern wall with watchtowers, the King's Road, burned windmills; middle row ancient cemetery, central citadel plaza with fountain, river port; bottom row howling pine woods, southern gate, abandoned farmlands; all connected by cobblestone roads and dirt paths, no characters, no text, no labels, no UI, no border, no watermark.
```

### 7.5 Chefes de Região novos (vertical 3:4, no mesmo padrão de `docs/PROMPTS-INIMIGOS.md`)
Final: `vertical 3:4 portrait, creature centered, dark fantasy digital painting, painterly, cinematic, highly detailed, no text, no watermark, no border.`

| Arquivo (`public/assets/enemies/`) | Prompt |
|---|---|
| `guardiao_cemiterio.webp` | A towering undead knight in rusted plate armor covered in moss, holding a ghostly green lantern and a broken greatsword, hollow glowing eyes, standing among tombstones in mist, |
| `javali_anciao.webp` | A colossal ancient boar with bark-like hide and moss, huge cracked tusks wrapped in dark corruption veins, glowing purple eyes, sacred oak roots tangled around its legs, |
| `verme_ambar.webp` | A gigantic amber sand worm erupting from the dunes, circular maw with rings of crystal teeth, segmented armored body, sand pouring off, |
| `eco_nyx.webp` | A shattered reflection of a cosmic goddess made of broken mirror shards and night sky, one huge glowing violet eye, fragments orbiting her body, void background, |

### 7.6 Uso do Canva (disponível, aguardando sua aprovação)

O conector do Canva está ativo nesta sessão. Depois da aprovação, posso:
1. Criar uma pasta **"Aethelgard · Mapa"** com uma subpasta por região.
2. Gerar com o *generate-image* do Canva rascunhos de baixa resolução dos **7 masters**. Eles servem para validar a composição 3×3 antes de gastar tempo no Gemini em alta.
3. Montar um design-guia 1920×1080 com a **sobreposição da área segura** (retângulo central de 70%) e as marcas de saída nas bordas, para conferir cada quadro gerado antes de salvar.

---

## 8. Decisões aprovadas e implementação

Aprovadas pelo dono do jogo:

1. **PvP em turnos ao vivo entre dois jogadores** (substitui a luta simulada da v1). Ver 8.1.
2. **Perda de fragmentos carregados:** 20% normal, 50% hardcore.
3. **Escudo anti-gank de 5 s** como padrão; 0 s no hardcore.
4. **Valerion sem PvP** e **Proteção de Novato até o Nv. 8**.
5. **Grade 3×3 por região** (63 quadros). Arte gerada no Canva; enquanto um quadro não tem arte, a tela usa um recorte da arte da região.
6. **Aba própria "🧭 Mapa"**, com o botão "Explorar no mapa" em cada card do Mundo.
7. Uso liberado do Canva e das demais ferramentas.

### 8.1 Duelo ao vivo (como ficou)

- **Rodadas simultâneas** de 15 s (`MAP_RULES.turnSec`). Cada lado escolhe uma ação: atacar, defender, uma das 3 habilidades da barra ou uma poção (vida/mana/stamina).
- A rodada fecha quando **as duas ações chegam** ou quando **o tempo acaba**. Quem não escolheu, defende. **3 rodadas seguidas sem escolher = derrota por W.O.**; máximo de 20 rodadas (vence quem tiver mais % de vida).
- Ordem dentro da rodada: preparações (defesa, poções, custo das habilidades) dos dois lados, depois golpes por agilidade, pets, venenos, recuperação de mana/stamina. Regras puras em `src/lib/game/liveDuel.ts`, reaproveitando `strike`/`petAct` do combate.
- **Sem corrida:** `map_duel_start` trava as duas posições em ordem de `user_id`; `map_duel_act` grava uma ação por lado e por rodada; `map_duel_commit` confere a versão (só uma gravação vence, mesmo com os dois clientes fechando a rodada ao mesmo tempo).
- **Tempo real:** canal privado `duel:<id>` (eventos `acted`, `round`, `end`) e `me:<user_id>` (aviso de desafio). Com o Realtime fora do ar, a tela sincroniza a cada 3 s e quando o relógio zera.
- **Fim:** vida/mana/stamina gravadas; nocauteado volta para a base com 10% da vida e 60 s "Recuperando"; vencedor leva os fragmentos (×1,5 no hardcore) + 3 de bônus (25% contra o mesmo alvo depois de 2 vitórias no dia) e 5 s de escudo; os dois ficam vulneráveis por 30 s mesmo se saírem.

### 8.2 Arquivos

| Parte | Arquivos |
|---|---|
| Banco | `supabase/migrations/0050_map_system.sql` (tabelas, funções, políticas do Realtime) |
| Regras | `src/lib/game/map.ts`, `liveDuel.ts`, `mapServer.ts`, `mapDuel.ts` |
| API | `src/app/api/map/{state,move,travel,recall,bank,shop,claim,challenge,duel,hunt,boss}` + gancho em `battle/action` (fragmentos da caçada) |
| Tela | `src/components/game/map/{MapView,LiveDuel,useMapRealtime}.tsx` e a aba em `GameApp.tsx` |
| Testes | `npm run test:db:map` (catálogo SQL × `map.ts`, movimento, portal, base, corrida de dois ataques, rodadas, W.O., nocaute, fragmentos, caçada, missões, retorno, chefe) |

---

## Fontes consultadas

- [Supabase: Realtime Authorization](https://supabase.com/docs/guides/realtime/authorization) (canais privados, políticas em `realtime.messages`, extensões `presence`/`broadcast`)
- [Supabase blog: Broadcast and Presence Authorization](https://supabase.com/blog/supabase-realtime-broadcast-and-presence-authorization)
- [Supabase blog: Realtime Broadcast from Database](https://supabase.com/blog/realtime-broadcast-from-database) e [Broadcast docs](https://supabase.com/docs/guides/realtime/broadcast) (`realtime.send` / `broadcast_changes` por trigger)
- [Supabase: Migrate to Broadcast Changes](https://supabase.com/docs/guides/realtime/migrate-from-postgres-changes) (limites de escala do `postgres_changes`)
- [Supabase: Realtime messages not arriving](https://supabase.com/docs/guides/troubleshooting/realtime-messages-not-arriving) (presence some em silêncio sem `private` + política)
- [Exploring Supabase Realtime by building a game](https://www.aleksandra.codes/supabase-game) (padrão de sync/join/leave de Presence em React)
- [Supabase: Flutter real-time multiplayer game](https://supabase.com/blog/flutter-real-time-multiplayer-game) (Broadcast para estado de jogo)
- [Multiplayer features com Presence para posição](https://www.mintlify.com/lukethesamo/Chapter-iOS/game/multiplayer-features) (o `track()` sobrescreve o estado anterior, sem acumular no banco)
