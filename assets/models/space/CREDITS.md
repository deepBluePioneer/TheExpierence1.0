# Space set (Hall of Flight & Space)

These models were downloaded through AssetHub on 2026-12-17 (Sketchfab, plus three from NASA's 3D Resources repository). Each was simplified to at most 18,000 triangles with 1024 px textures (`decimate-model.sh`). The Shuttle, Wright Flyer, Voyager and GOES were welded first with `soupweld.sh`, and the Shuttle needed the sloppy pass, which broke its UVs: its texture was removed and it is painted white. Each was uploaded to Roblox through Open Cloud as the TwinBowGames group and published as a package in the Assets place set `Space`. The package ids are also in `src/ServerStorage/Level/LevelAssets.lua`. The `raw/` and `ready/` folders are not in git.

CC-BY models need this credit wherever the game lists its credits.

**NASA material:** NASA's models and imagery are generally not copyrighted, but NASA's name, insignia ("meatball") and logotype may not be used to suggest endorsement. The hall's signs and plaques name missions and craft only; never add the NASA name or insignia to signs, plaques or marketing.

| File (ready/) | Prop (in game) | Author | Source | Licence | Roblox id | Package id |
|---|---|---|---|---|---|---|
| Capsule_Apollo11.glb | Capsule_Apollo11 | The Smithsonian Institution | [Sketchfab](https://sketchfab.com/3d-models/bf46ddbfb76b42d2af57d20625b1b603) | CC0 | 110137720905032 | 83931942787426 |
| Craft_GOES.glb | Craft_GOES | NASA | [NASA 3D Resources](https://github.com/nasa/NASA-3D-Resources/blob/master/3D%20Models/Geostationary%20Operational%20Environmental%20Satellites/Geostationary%20Operational%20Environmental%20Satellites.glb) | NASA media guidelines | 76743021733591 | 121077048599338 |
| Craft_Hubble.glb | Craft_Hubble | Cybertron B-127 | [Sketchfab](https://sketchfab.com/3d-models/e22236fab9634c959c0525c7ab9c83d7) | CC-BY | 91368252389639 | 88410969915925 |
| Craft_LunarModule.glb | Craft_LunarModule | NASA | [NASA 3D Resources](https://github.com/nasa/NASA-3D-Resources/blob/master/3D%20Models/Apollo%20Lunar%20Module/Apollo%20Lunar%20Module.glb) | NASA media guidelines | 93189965129722 | 122678717117110 |
| Craft_Shuttle.glb | Craft_Shuttle | The Smithsonian Institution | [Sketchfab](https://sketchfab.com/3d-models/5f7176a2ae284d6b99fc970c9d265c04) | CC0 | 109123038963920 | 91023476568048 |
| Craft_Sputnik.glb | Craft_Sputnik | uperesito | [Sketchfab](https://sketchfab.com/3d-models/a9ae7f57c7cf4c0ca9119cf3b6ef4c2f) | CC-BY | 117601091065219 | 91202907171140 |
| Craft_Voyager.glb | Craft_Voyager | NASA | [NASA 3D Resources](https://github.com/nasa/NASA-3D-Resources/blob/master/3D%20Models/Voyager%20Probe%20(A)/Voyager%20Probe%20(A).glb) | NASA media guidelines | 111167370820481 | 135595516502738 |
| Figure_Astronaut.glb | Figure_Astronaut | Ali Raza | [Sketchfab](https://sketchfab.com/3d-models/4221cf7fea944ae6852d752514b5b4bb) | CC-BY | 87841320300462 | 79785013790599 |
| Gloves_Apollo11.glb | Gloves_Apollo11 | Andriano Milanovic | [Sketchfab](https://sketchfab.com/3d-models/f7df16f14b6a44b49753ce349c2d646e) | CC-BY | 133616984229067 | 129718005220099 |
| Helmet_Space.glb | Helmet_Space | bluoppVR | [Sketchfab](https://sketchfab.com/3d-models/7b095c71ce844118bf5fc9af2f3accd0) | CC-BY | 101993788035732 | 95947091804780 |
| Plane_BellX1.glb | Plane_BellX1 | helijah | [Sketchfab](https://sketchfab.com/3d-models/64bb42f3c35b48c3a051cc02573c7794) | CC-BY | 98485231550366 | 101738504735524 |
| Plane_BoeingP12.glb | Plane_Stearman | Sabit Hasan | [Sketchfab](https://sketchfab.com/3d-models/1c9568bbebe446ff985013c7df5354ce) | CC-BY | 107407781885907 | 89777336734941 |
| Plane_SpiritStLouis.glb | Plane_SpiritStLouis | manilov.ap | [Sketchfab](https://sketchfab.com/3d-models/4ec1e035c2b64ef3a6e91da1679783c8) | CC-BY | 126656886848846 | 90452452368296 |
| Plane_WrightFlyer.glb | Plane_WrightFlyer | The Smithsonian Institution | [Sketchfab](https://sketchfab.com/3d-models/c91467735c6743af872e65107a79beda) | CC0 | 85639316210506 | 73389029306860 |
| Rock_Lunar10022.glb | Rock_Lunar10022 | NASA Astromaterials 3D | [Sketchfab](https://sketchfab.com/3d-models/0650d0ed3e3944438638f58f9534f2a9) | CC0 | 114126436020880 | 96489862687431 |
| Rock_Lunar12019.glb | Rock_Lunar12019 | NASA Astromaterials 3D | [Sketchfab](https://sketchfab.com/3d-models/83174f6e838a40afa1b4bf0b2718676f) | CC0 | 130061629841126 | 82765594662175 |
| Rocket_SaturnV.glb | Rocket_SaturnV | dannzjs | [Sketchfab](https://sketchfab.com/3d-models/9b61dbd396334aca8faac51f9ef63f2e) | CC-BY | 83355151596982 | 124758648922780 |
| Rover_Curiosity.glb | Rover_Curiosity | issem01 | [Sketchfab](https://sketchfab.com/3d-models/556158770106412f93447f89a5f3f2f9) | CC-BY | 91123884451559 | 97652468488435 |

Notes:
- `Plane_BoeingP12.glb` holds two Boeing-Stearman Kaydet trainers, not a P-12. Only the yellow one is kept, and the prop is named `Plane_Stearman`.
- Painted because they came untextured: Saturn V (white), Lunar Module (gold foil), Curiosity, Voyager and Sputnik (metal), GOES (foil), Wright Flyer (muslin).
