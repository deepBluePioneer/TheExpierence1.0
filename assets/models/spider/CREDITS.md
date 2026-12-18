# Spider (monster)

Rigged spider with no animations. The game animates it procedurally (`SpiderBody.lua`: IK legs that step over floors, walls and ceilings).

| File (ready/) | Model | Author | Licence | Tris | Roblox id | Package |
|---|---|---|---|---|---|---|
| Spider.fbx | Monster Spider (45 bones) | the game's developer | Original, owned by the developer | 7200 | 125647733584764 | 123791060626580 (SB Monsters Spider) |
| SpiderTexture.jpg | Monster Spider Texture | the game's developer | Original, owned by the developer | n/a | 138000192412029 | n/a |

How it was made ready: `Spider.blend` (raw/) was opened headless in Blender 5.3.1. The IK bones and constraints were removed, and it was exported as FBX with deform bones only and no leaf bones. In the Assets place it was turned so +Y is up and the fangs face −Z, then scaled to about 7.6 studs across the legs.

Package versions:
- v1: the first import.
- v2: an invisible `Root` part (Floor mount, pivot on the feet plane under the body bone, front −Z). It's added by hand, not by `normalize.luau` `Apply`: the MeshPart's box is its bind pose (3.8 × 1.6 × 10, upright), not the flat spider you see, so box-based checks such as Report's "pivot on bottom" don't fit a skinned model.

LevelService puts the newest version in `ReplicatedStorage.Assets.Monsters` at server start, so clients use it. The saved copy is only the fallback.
