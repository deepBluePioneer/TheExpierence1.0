# LightingFixtures set (lighting pass)

Downloaded through AssetHub on 2026-12-17 (Poly Haven, Poly Pizza, Sketchfab). Each was simplified to at most 18,000 triangles with 1024 px textures (`decimate-model.sh`), uploaded to Roblox through Open Cloud as the TwinBowGames group, and published as a package in the Assets place set `LightingFixtures`. The package ids are also in `src/ServerStorage/Level/LevelAssets.lua`. The `raw/` and `ready/` folders are not in git.

Each package carries a light the builder can find: ceiling and wall fixtures have a glowing part named `Lamp` with a PointLight (the flicker system picks from these), the chandeliers have a fixed `Mount` (for the sway) and a `LightCore` PointLight, and the exit sign has a `Lamp` panel with a SurfaceLight.

CC-BY models need this credit wherever the game lists its credits.

| File (ready/) | Prop (in game) | Author | Source | Licence | Roblox id | Package id |
|---|---|---|---|---|---|---|
| Chandelier_Brass01.glb | Chandelier_Brass01 | Kirill Sannikov | [Poly Haven](https://polyhaven.com/a/Chandelier_01) | CC0 | 131295651291117 | 106446766799584 |
| Chandelier_Brass02.glb | Chandelier_Brass02 | Kirill Sannikov | [Poly Haven](https://polyhaven.com/a/Chandelier_02) | CC0 | 81755142313062 | 129219664025016 |
| Chandelier_Brass03.glb | Chandelier_Brass03 | Kirill Sannikov | [Poly Haven](https://polyhaven.com/a/Chandelier_03) | CC0 | 83284381000702 | 103558444096211 |
| Lamp_Wall.glb | Lamp_Wall | Kenney | [Poly Pizza](https://poly.pizza/m/74FEuNrLJ5) | CC0 | 94023286637977 | 140021335318198 |
| Lamp_Ceiling.glb | Lamp_Ceiling | Quaternius | [Poly Pizza](https://poly.pizza/m/sRNcgQFbLB) | CC0 | 100807470078378 | 104335732331707 |
| Sconce_Arandela.glb | Sconce_Arandela | mismeirart | [Sketchfab](https://sketchfab.com/3d-models/e5f4ecbf0bd24bc09a61e4a586be5aeb) | CC-BY 4.0 | 76486534527363 | 81321888307183 |
| Sconce_Candle.glb | Sconce_Candle | DanSilva | [Sketchfab](https://sketchfab.com/3d-models/65cbbefb7774468e80ea4d815ce3cfd0) | CC-BY 4.0 | 116430658316440 | 132238778962590 |
| Sconce_Brass.glb | Sconce_Brass | Mark Peters | [Sketchfab](https://sketchfab.com/3d-models/487c69d1748c46d2b3cc433fe6885a5e) | CC-BY 4.0 | 91472128046307 | 114486116935262 |
| Pendant_Caged.glb | Pendant_Caged | Mostly Quads | [Sketchfab](https://sketchfab.com/3d-models/4d5b4f8785bc43ad88cb7dbea94c0622) | CC-BY 4.0 | 116763867252335 | 103714933577472 |
| Sign_Exit.glb | Sign_Exit | JeffK | [Sketchfab](https://sketchfab.com/3d-models/5f0889c3f49544ac86080148d423b943) | CC-BY 4.0 | 114465162205275 | 74900097506937 |

Built in code (no asset): paper lanterns (East Asian), bronze oil lamps (Egyptian), iron candle rings (Arms & Armour), track spots (Fossils, Flight & Space), fluorescent tubes (Offices), red emergency lamps (corridors).
