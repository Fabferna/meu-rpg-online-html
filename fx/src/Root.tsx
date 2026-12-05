import { Composition, Folder } from "remotion";
import { ArcaneSpark } from "./effects/ArcaneSpark";
import { Claw } from "./effects/Claw";
import { Potion } from "./effects/Potion";
import { Slash } from "./effects/Slash";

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
      <Folder name="Itens">
        <Composition id="potion" component={Potion} durationInFrames={22} fps={30} width={256} height={256} />
      </Folder>
    </>
  );
};
