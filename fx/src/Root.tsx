import { Composition, Folder } from "remotion";
import { ArcaneSpark } from "./effects/ArcaneSpark";
import { Claw } from "./effects/Claw";
import { MANA, Potion, STAMINA } from "./effects/Potion";
import { Slash } from "./effects/Slash";
import { HAdaptavel, HDemolidor, HEstandarte, HComando, HCampeao } from "./effects/Humano";
import { EFlecha, EPasso, EComunhao, EChuva, EVinculo } from "./effects/Elfo";
import { APele, AMartelo, ARugido, ASangue, ASismico } from "./effects/Anao";
import { GFuria, GRugido, GDemolidor, GVinculo, GMassacre } from "./effects/Gronar";
import { TCanalizar, TEterea, TMaldicao, TPrimordial } from "./effects/Aetheliano";
import { Defend, Dodge, Poison, Stun, KO, LevelUp, SkillStrike, PetLobo, PetCoruja, PetTartaruga, PetFenix } from "./effects/Events";


// Cada <Composition> vira public/fx/<id>.webp (folha de quadros) via `npm run render:all`.
// O id é o mesmo usado em src/components/game/fx/fxMap.ts no jogo.
export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Folder name="Ataques">
        <Composition id="slash" component={Slash} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ crit: false }} />
        <Composition id="slash-crit" component={Slash} durationInFrames={18} fps={30} width={256} height={256} defaultProps={{ crit: true }} />
        <Composition id="claw-neutro" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "neutro" as const }} />
        <Composition id="claw-fogo" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "fogo" as const }} />
        <Composition id="claw-agua" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "agua" as const }} />
        <Composition id="claw-terra" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "terra" as const }} />
        <Composition id="claw-ar" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "ar" as const }} />
        <Composition id="claw-luz" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "luz" as const }} />
        <Composition id="claw-sombra" component={Claw} durationInFrames={16} fps={30} width={256} height={256} defaultProps={{ element: "sombra" as const }} />
      </Folder>
      <Folder name="Habilidades">
        <Composition id="t-centelha" component={ArcaneSpark} durationInFrames={20} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Humano">
        <Composition id="h-adaptavel" component={HAdaptavel} durationInFrames={18} fps={30} width={256} height={256} />
        <Composition id="h-demolidor" component={HDemolidor} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="h-estandarte" component={HEstandarte} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="h-comando" component={HComando} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="h-campeao" component={HCampeao} durationInFrames={24} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Elfo">
        <Composition id="e-flecha" component={EFlecha} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="e-passo" component={EPasso} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="e-comunhao" component={EComunhao} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="e-chuva" component={EChuva} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="e-vinculo" component={EVinculo} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Anao">
        <Composition id="a-pele" component={APele} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="a-martelo" component={AMartelo} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="a-rugido" component={ARugido} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="a-sangue" component={ASangue} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="a-sismico" component={ASismico} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Gronar">
        <Composition id="g-furia" component={GFuria} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="g-rugido" component={GRugido} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="g-demolidor" component={GDemolidor} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="g-vinculo" component={GVinculo} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="g-massacre" component={GMassacre} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Aetheliano">
        <Composition id="t-canalizar" component={TCanalizar} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="t-eterea" component={TEterea} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="t-maldicao" component={TMaldicao} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="t-primordial" component={TPrimordial} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Eventos-e-pets">
        <Composition id="defend" component={Defend} durationInFrames={18} fps={30} width={256} height={256} />
        <Composition id="dodge" component={Dodge} durationInFrames={14} fps={30} width={256} height={256} />
        <Composition id="poison" component={Poison} durationInFrames={20} fps={30} width={256} height={256} />
        <Composition id="stun" component={Stun} durationInFrames={24} fps={30} width={256} height={256} />
        <Composition id="ko" component={KO} durationInFrames={28} fps={30} width={256} height={256} />
        <Composition id="levelup" component={LevelUp} durationInFrames={30} fps={30} width={256} height={256} />
        <Composition id="skill-strike" component={SkillStrike} durationInFrames={16} fps={30} width={256} height={256} />
        <Composition id="pet-lobo" component={PetLobo} durationInFrames={16} fps={30} width={256} height={256} />
        <Composition id="pet-coruja" component={PetCoruja} durationInFrames={18} fps={30} width={256} height={256} />
        <Composition id="pet-tartaruga" component={PetTartaruga} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="pet-fenix" component={PetFenix} durationInFrames={20} fps={30} width={256} height={256} />
      </Folder>
      <Folder name="Itens">
        <Composition id="potion" component={Potion} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="potion-mana" component={Potion} defaultProps={{ colors: MANA }} durationInFrames={22} fps={30} width={256} height={256} />
        <Composition id="potion-stamina" component={Potion} defaultProps={{ colors: STAMINA }} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
    </>
  );
};
