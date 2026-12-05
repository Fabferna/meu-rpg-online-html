# Efeitos de batalha (Remotion)

Cada efeito é uma `<Composition>` em `src/Root.tsx` (componentes em `src/effects/`).
O script renderiza cada uma como **folha de quadros WebP transparente** em `../public/fx/<id>.webp`
e atualiza `../src/components/game/fx/manifest.json` (quadros e fps). O jogo só toca a imagem — não carrega o Remotion.

```bash
npm install
npm run dev                    # Remotion Studio: pré-visualizar e ajustar
npm run render:all             # renderiza todos
npm run render:all -- claw     # só os ids que contêm "claw"
```

Sem acesso ao download do navegador do Remotion, aponte um Chrome já instalado: `FX_BROWSER=/caminho/do/chrome npm run render:all`.

## Adicionar um poder novo
1. Crie o componente em `src/effects/` e registre `<Composition id="meu-poder" ... width={256} height={256} />` em `src/Root.tsx` (0,5–0,8 s a 30 fps).
2. `npm run render:all -- meu-poder`
3. Em `src/components/game/fx/fxMap.ts`, ligue a habilidade: `SKILL_FX.<id_da_habilidade> = "meu-poder"`.
