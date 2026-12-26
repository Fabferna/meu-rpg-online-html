# Modelos 3D da batalha

O palco 3D (Caçada/PvE) usa arquivos **GLB** em `public/models/`. Sem arquivo, aparece um boneco provisório; se o arquivo tiver defeito ou o aparelho não abrir 3D, volta a imagem 2D. É só visual: nenhuma regra de combate passa por aqui.

## 1. Nome do arquivo
| Quem | Arquivo | Exemplo |
|---|---|---|
| Herói | `<raça>_<male ou female>.glb` | `humano_male.glb` |
| Inimigo | `<id do inimigo>.glb` | `culto_acolito.glb` |

- Raças: `humano`, `elfo`, `anao`, `gronar`, `aetheliano`. Só letras minúsculas, números e `_`.
- Os inimigos da Caçada, da história e os Errantes usam **17 artes**. Quem não tem GLB próprio usa o do monstro da Caçada com a mesma arte: `lobo_corrompido.glb` já serve para os 6 lobos.
- Total para cobrir tudo: 10 heróis + 17 monstros = **27 modelos**.
- A pasta é lida ao iniciar ou compilar: depois de pôr um arquivo, reinicie `npm run dev` ou faça o deploy.
- As skins ainda não mudam o modelo 3D.

## 2. Meta por modelo
GLB · 5 a 15 mil triângulos · textura de 1024 px · 0,5 a 2 MB · de pé, olhando para a frente.

Animações no mesmo arquivo, reconhecidas pelo nome (`battle3d/glb.ts`):
| Movimento | O nome contém |
|---|---|
| Parado | idle, parado, stand, breath |
| Atacar | attack, atacar, slash, punch, swing, strike, bite, thrust, combo |
| Golpe | hit, hurt, react, damage, golpe, impact |
| Cair | fall, die, death, dead, dying, cair, morr, knock down |

O que faltar o jogo faz movendo o modelo inteiro (investida, recuo, tombo). Serve para quem não aceita esqueleto: sombras, serpentes, escorpião.

## 3. Passo a passo no site do Meshy
1. **Image to 3D** → envie a imagem de referência. Pose **A** ou **T**, simetria ligada, textura ligada.
2. **Remesh** → triângulos, 10.000 (até 15.000 para chefes).
3. **Rig** → *Humanoid*, ou *Quadruped* para lobo e javali. Ajuste os pontos do corpo.
4. **Animate** → adicione 4: *Idle*, um ataque, *Hit Reaction*, *Dying/Dead*.
5. **Download → Animation → All Added → Single File → GLB**.
6. **Não publique na Community**: o que vai para lá fica sob CC0 (uso livre por qualquer pessoa).

### Herói: `humano_male`
O retrato `public/assets/guerreiro_fantastico_determinado.webp` só vai até a coxa; o Meshy precisa do corpo inteiro. Gere antes uma imagem de corpo inteiro usando o retrato como referência:

> Full body character sheet of the same man, front view, A-pose, arms slightly away from the body, empty hands, feet visible. Short dark brown hair, stubble, serious look. Loose beige linen tunic with leather lacing at the neck and rolled sleeves, wide brown leather belt with brass buckle, leather pouch, dark trousers, worn leather boots. Dark fantasy digital painting, muted earthy palette. Plain light gray background, even lighting, no cast shadow, no weapon.

### Monstro: `culto_acolito`
Referência: `public/assets/enemies/culto_acolito-hd.webp`. Limpe a cena antes:

> Full body of the same hooded cultist, front view, A-pose, arms away from the body, empty hands, feet visible. Black layered robe split at the front so both legs are readable, silver eye symbol embroidered on chest and shoulders, wrapped forearms, cloth mask, face in shadow. Dark fantasy digital painting. Plain light gray background, even lighting, no candles, no smoke, no weapon.

### Texto de textura (os dois)
> Hand-painted dark fantasy, matte cloth and leather, muted colors, soft purple shadows, no baked highlights, no text.

## 4. Comprimir
```bash
npx @gltf-transform/cli@4.5.1 optimize entrada.glb public/models/humano_male.glb --compress quantize --texture-compress webp --texture-size 1024
```
Use `quantize`, não `draco` nem `meshopt`: esses dois precisam de WebAssembly ou worker, que a Content-Security-Policy do site bloqueia.

## 5. Conferir
`/demo` → ⚔️ Caçada → escolha o monstro. A demonstração usa um herói humano masculino de nível 6.
