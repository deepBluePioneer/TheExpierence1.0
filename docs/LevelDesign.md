# Level design log

Each `/level-iterate` pass audits the chase level against Mike Barclay's level design guidelines ([My Level Design Guidelines](https://mikebarclay.co.uk/my-level-design-guidelines/), 2016), adapted for a chase/horror game against the tentacle ball. It then builds the three highest-value changes in `src/ServerStorage/Level/LevelBuilder.lua` and records the result here.

Scores: 0 missing, 1 weak, 2 fine, 3 strong. To measure the level, run in Studio's command bar (two separate calls):

```lua
require(game.ServerStorage.Source.Level.LevelBuilder:Clone()).Build("AuditPrep") -- door panels non-solid
local B = require(game.ServerStorage.Source.Level.LevelBuilder:Clone()) return B.Build("Check") .. "\n" .. B.Build("Audit")
```

---

## Pass 1 (2026-12-16, no focus)

**Theme:** a haunted after-hours museum. Gallery rooms, a lobby, back-of-house offices and a warehouse, joined by long service corridors.

### Scorecard

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme | 2 | 2 | The museum reads clearly in the Lobby, Great Hall and Atrium. The Offices and the corridors have little sub-theme. |
| Pacing | 2 | 2 | Tight corridors alternate with big rooms. The alcoves' dying sconces add small dark beats. |
| Signposting | 1 | **2** | The Lobby and Warehouse had no landmark. Every main room now has one: the clock island and the container under its cold lamp. |
| Boundaries | 3 | 3 | Closed building. No void edges. |
| Vistas | 2 | 2 | The Atrium mezzanine overlooks the floor. The bridge is an enclosed tube with no view. |
| Visual language | 2 | 2 | Red and green buttons, gold glint, warm lamps. The new cold lamp is used only for the Warehouse landmark. |
| Telegraphing | 2 | 2 | Lamps flicker harder near the ball. There are no physical traces (marks, knocked props) yet. |
| Set pieces | 2 | 2 | Swaying chandeliers and dropping paintings. Nothing added. |
| Gates | 2 | 2 | 5 button doors. All are clear hard gates, and none leads to a dead end. |
| Objectives and rewards | 2 | 2 | 16 gold bars across 5 spaces. None in the Lobby, the loops or the bridge. |
| Non-linearity and loops | 3 | 3 | 15 spaces, 17 links, 3 loops, no dead ends. Every main room has 2–4 exits. |
| Verticality | 3 | 3 | The ball reaches every room, both mezzanines and both bridge legs. No player-only spots. |
| Linear sections | 1 | **2** | Corridors ran 65–153 studs with no reason to be linear. 14 alcoves now break them up, 1–2 per corridor and loop. |
| Hiding (cover) | 1 | **2** | Full/half hiding spots: Lobby 4/4 → 6/4 (plus the desk ring, which the audit misses because the segments are under 2 studs thick), Warehouse 3/0 → 10/4, corridors 0 → 14 alcoves. |
| Interiors | 2 | 2 | Every room has 2+ exits and is reachable by the ball. The Offices are reached through button doors. |
| Mechanics | 2 | 2 | Paths through every new piece work for both the player and the ball (island ring, alcove, Warehouse door to mezzanine). |

Check stayed at 34 of 34 paintings OK. Reachability, the loop count and the dead-end count are unchanged.

### Changes

1. **Lobby clock island** (`Landmarks` section, `lobbyIsland`).
   - A stopped clock column (four faces at ten to two) under a warm downlight, ringed by four half-height reception desks.
   - The east and west sides are left open, wide enough for the ball.
   - It gives the Lobby a landmark (signposting), half-height hiding, and breaks the straight sightlines between its four doors (denial).
2. **Warehouse yard** (`Landmarks` section, `warehouseYard`).
   - A rusted shipping container under a cold work lamp: the hero prop, and the only cold light in the level.
   - Eight crates in three clusters: north-west, under the mezzanine, and near the ramp foot (`WAREHOUSE_CLUSTERS`), with ball-sized gaps.
   - The west door, ramp foot and north door are left clear.
   - Fixes signposting and hiding in the emptiest room.
3. **Corridor alcoves** (`Alcoves` section, `ALCOVE_SPOTS`).
   - 14 recesses (8 × 10, 4 deep), cut by CSG into the corridor and loop walls.
   - Each sits outside the 14-wide corridor, so the "nothing in corridors" standard holds.
   - Each has a dim Stutter or Dying sconce tagged `FlickerLight`.
   - They give chased players somewhere to duck out of a long straight run.
   - The cuts are permanent: `Build("Alcoves")` skips if the alcoves already exist.

Also added: read-only `AuditPrep` / `Audit` sections in LevelBuilder. They report:
- exits and dead ends;
- loop count;
- reachability for the player and the ball, plus player-only spots;
- corridor sightlines and alcove counts;
- hiding spots and landmarks per room;
- gold per space.

### Left over / next passes
- **The bridge:** a 153-stud enclosed straight with no hiding and no view. Add windows (a vista onto the Warehouse or Atrium) or a side bay. It sits on the upper slab, so check the supports.
- **Offices sub-theme:** plain desks only. Add filing cabinets, a records-room feel and a landmark.
- **Rewards:** no gold in the Lobby, the loops or the bridge. Extend `PAINTING_SPOTS` with nooks there, then re-run `Check`.
- **Telegraphing:** physical traces of the ball (scratch decals, knocked-over stanchions) along the loops.
- **Audit:** count thin cover such as the desk ring segments (merge adjacent parts before applying the footprint test).
- **Untested in play:** the crawler's corridor sense may briefly read an alcove as a wider space (its Context could flick from Corridor to Room). Watch for it in the next playtest.
- **`/new-feature` follow-up:** ambient audio telegraphing, meaning distant wet crawling sounds that grow as the ball approaches. That needs a runtime system, so it isn't a layout change.

---

## Pass 2 (2026-12-17, focus: the new CC0 museum props)

The 20 CC0 props uploaded on 2026-12-17 (`assets/models/museum/CREDITS.md`) were inserted into the place's prop library, `ReplicatedStorage.Assets.MuseumProps`, next to the existing statues and vases. They were unlinked from their packages and tagged with `AssetId` and `Licence` attributes. The Poly Pizza pieces had come in default grey, so their glTF material colours were reapplied: marble column, brass bell, gold chalice, slate statues. Every one of the 20 is now used in the level.

### Scorecard

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme | 2 | **3** | The Offices now read as the curator's study and the Warehouse as the museum's deaccessioned store, so every main room has its own museum sub-theme. Corridors are still plain. |
| Pacing | 2 | 2 | Unchanged. |
| Signposting | 2 | 2 | The Offices' landmark is now the curator's desk, not a lone bust. It sits in the west office, so it is not visible from the east door. The Atrium gains the bronze court. |
| Boundaries | 3 | 3 | Unchanged. |
| Vistas | 2 | 2 | The bronze court is laid out to read from the Atrium mezzanine. |
| Visual language | 2 | 2 | The green banker's lamp is used only on the curator's desk. Uplights stay warm brass. |
| Telegraphing | 2 | 2 | One knocked-over statue beside its empty pallet in the Warehouse. A static trace, not a runtime cue. |
| Set pieces | 2 | 2 | None added. |
| Gates | 2 | 2 | Unchanged. |
| Objectives and rewards | 2 | 2 | Unchanged. |
| Non-linearity and loops | 3 | 3 | 15 spaces, 17 links, 3 loops, no dead ends. |
| Verticality | 3 | 3 | The ball still reaches every room, both mezzanines and both bridge legs. No player-only spots. |
| Linear sections | 2 | 2 | Unchanged. |
| Hiding (cover) | 2 | 2 | Full/half: Atrium 4/0 → 7/1, Offices 2/4 → 3/5, Warehouse 10/4 → 12/6. Clustered, with gaps of 8+ studs for the ball. |
| Interiors | 2 | 2 | Unchanged. |
| Mechanics | 2 | 2 | Statue meshes never collide. Plinths, pallets and invisible colliders are the solid parts, so props behave as they look. |

Check stayed at 34 of 34 paintings OK. Reachability, the loop count and the dead-end count are unchanged. All 7 door panels were restored after the audit.

### Changes

New section `Exhibits`, built after `Landmarks`, with helpers `exhibitBase`, `collider`, `clipLamp`, `palletStatue` and `toppledStatue`:

1. **Offices: the curator's study** (`curatorStudy`).
   - A 12 × 5 desk island in the west office (half-height, `Landmark`) under a green banker's lamp.
   - On the desk: a standing frame, the bell, the chalice and the wooden elephant.
   - The bull and horse heads stand on tall wooden plinths by the west wall, with uplights.
   - The desk replaces the Greek bust that stood at (-190, 0). It stays clear of the crawlspace and both partition doors.
   - Guidelines: theme (room sub-theme), landmark, half-height hiding.
2. **Atrium: the bronze sculpture court** (`bronzeCourt`).
   - The ray, whale and shark on low slate plinths with uplights (`Landmark`), between the north-door lane and the ramp rail.
   - The ceramic vase on the round column under the mezzanine.
   - Guidelines: landmark visible from the door, and clustered hiding with ball-sized gaps (the Atrium had no half-height cover).
3. **Warehouse: the deaccessioned store** (`deaccessionStore`).
   - The stag and the horse on shipping pallets, with invisible colliders (full-height cover).
   - A crate with two framed paintings leaning on it.
   - The fox knocked over beside its empty pallet.
   - Two small brass clip lamps.
   - Guidelines: theme (the warehouse belongs to the museum), cover, and a physical trace of the ball for telegraphing.

Also in `Museum`:
- The second Great Hall bust is now `Bust_Marble`.
- The Great Hall's fourth case and the Atrium case hold the brass vases.
- The Lobby's south-west plinth holds the concrete cat.

### Left over / next passes
- **Offices signposting:** the desk can't be seen from the east door. A glimpse through the partition doors (a light spilling through, or a plaque on the partition) would signpost it.
- **Warehouse lighting:** in the edit view the Warehouse is almost black. The clip lamps and room lamps are on, but the store has not been checked under in-game lighting. Check it at the next playtest and raise the clip lamps (Brightness 2.5) if it doesn't read.
- **Telegraphing:** the toppled fox is static. A `/new-feature` follow-up could let the ball knock exhibits over as it passes (props tagged and unanchored on contact), which would make the trace real.
- **Still open from pass 1:** the bridge (no hiding, no view), gold in the Lobby and loops, and the audit undercounting thin cover.
- **Studio:** the prop library and the rebuilt sections live in the open place. Save the place to keep them.

## Pass 3 (2026-12-18): era wings, wave 1, the Hall of Fossils

Focus: the museum read as one Classical collection. New wings, one per era, so each part of the level has its own identity (theme, signposting, landmarks). Wave 1 adds the Natural History set and the Hall of Fossils, plus the shells of the next two wings so the new loops exist now.

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme (sub-themes) | 2 | 3 | A natural-history wing with its own palette (bone stone walls, slate floor) and its own sign |
| Signposting | 2 | 3 | "Hall of Fossils" sign over the Great Hall's north door; the T-Rex is framed through the doorway from the hall |
| Landmarks | 2 | 3 | T-Rex, triceratops, mammoth and Irish elk on lit daises (`Landmark`) |
| Non-linearity and loops | 2 | 3 | Audit: 23 spaces, 27 links, 5 loops, no dead ends; every wing has 2+ exits |
| Cover → hiding | 2 | 2 | Hall of Fossils 10 full / 1 half; 2 cabinets and 1 crawlspace added. The two shell wings have none yet |

### Changes
- **Assets:** 13 Sketchfab models (CC0 + CC-BY, `assets/models/fossils/CREDITS.md`), decimated to ≤ 20k triangles, uploaded, normalised and published as packages in a new `NaturalHistory` set. A `Plaque` template (LevelObjects) whose text LevelBuilder fills from each exhibit's `DisplayName` and `Flavor`.
- **LevelBuilder:**
  - exhibits are looked up across `EXHIBIT_SETS` (one set per era), so `placeProp` finds props in any era set;
  - new section `Wings` (after `Exhibits`): `HallOfFossils` (x -60..60, z -250..-184, 30 tall) with `FOSSIL_EXHIBITS` (daises, plinths, wall cases, a plaque each), `FossilCorridor` to the Great Hall's new north door, and the shells of `ArmsArmour` (west) and `EastAsianGallery` (east), each joined to the Hall of Fossils and to its loop corridor (new north doors on LoopWestB and LoopEastA at x ∓150);
  - helpers `plaque`, `wingSign`, `dais`, `placeExhibits`;
  - the loop-west alcove moved from x -150 to -168 (the new door), and the Great Hall drone dock from x 0 to 26 (the sign);
  - `MAIN_ROOMS` and `AMBIENCE_ROOMS` list the new wings.
- Playtest: `level built in 5.6s (64 latest packages, 0 saved copies)`; Check 34/34.

### Left over / next waves
- **Arms & Armour** and the **East Asian Gallery** are empty shells (no landmark, no hiding): waves 2 and 3. Then the Egyptian wing (off the Atrium and Offices) and Space & Science (off the Atrium and Warehouse).
- Left out of the set: the printable dinosaur skeleton and the Morasko meteorite (meshes stay over 20k triangles).
- The build now takes ~5.6 s, so clients print "Infinite yield possible" for Knit services while it runs (harmless, but noisy). Load the packages in parallel batches or raise the clients' wait if it grows.
- The skeleton uplights are dim under in-game lighting; check them at the next playtest.
- An in-game credits list for the CC-BY authors is a `/new-feature` follow-up.

## Pass 4 (2026-12-18): wall art in many sizes, and murals

Focus: the walls were mostly bare, with 34 frames in two sizes. The new `Art` section fills the free wall space of every room with public-domain art chosen for the room's era, in five sizes, plus a mural high on each big wall.

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme (sub-themes) | 3 | 3 | Each wing hangs its own era: ukiyo-e in the East Asian Gallery, medieval panels and the Bayeux Tapestry in Arms & Armour, natural-history plates and Knight's *Leaping Laelaps* in the Hall of Fossils |
| Signposting / landmarks | 3 | 3 | 9 murals (the Great Wave, *Hunters in the Snow*, Bayeux panels and others) give big rooms a far wall to read |
| Objectives and rewards | 2 | 3 | 6 more gold nooks behind art frames (Nook101–106), 1–3 bars each; 40 pull-off paintings in all |
| Non-linearity and loops | 3 | 3 | Audit unchanged: 23 spaces, 27 links, 5 loops, no dead ends; every room reachable by player and ball with the doors open |

### Changes
- **Art:** 76 public-domain images (Art Institute of Chicago CC0, plus Wikimedia Commons for the murals), ≤ 1024 px, uploaded as Images. Credits are in `assets/art/CREDITS.md`, and the catalogue is `src/ServerStorage/Level/ArtCatalog.lua` (sets OldMasters, Landscapes, StillLife, Medieval, EastAsian, Nature).
- **LevelBuilder:**
  - `frameArt` builds a procedural frame (gilt, dark wood or black) around a canvas with the image's aspect ratio. Frames from M up get a brass title plate, and frames from 12 studs wide get a picture light.
  - The new section `Art` runs after `Cameras`. A frame goes only where raycasts find flat wall behind all four corners and nothing but the room shell stands within 3 studs in front.
    - Great Hall and Lobby: salon walls with two staggered rows.
    - Other rooms: one row of S/M/L/XL frames, with a mural above it (bottom at y 13.5) on walls 40+ studs long.
    - Corridors: a light row, one frame every 15–20 studs.
  - Within a room, a piece only repeats once its set runs out, and never twice in a row.
  - Gold art frames use the existing `Painting` tag, `HidesNook` and `NookId`, with an inner `Painting` model and a `PromptLocation` at the canvas centre. `PaintingService` needs no change.
  - The original 34 paintings now scale ×0.8 / 1 / 1.3 / 1.6 (`PAINTING_SCALES`, own seed); a hiding painting is never the small one.
  - `Check` ignores the art folder when it raycasts for walls.
- **Result:** about 345 frames (94 S, 182 M, 64 L, 5 XL) and 9 murals. Check 40/40. The playtest build takes 2.9 s, and pulling a gold art frame opens its nook with 3 bars.

### Left over
- The new images were still in moderation ("Reviewing") at build time, so playtests print "No asset content representation" for some of them until they are approved. Recheck later and drop any that are rejected.
- Title-plate text is small at a distance; a larger font or a shorter credit line is an easy tweak.

## Pass 5 (2026-12-18): era wings, wave 3, the East Asian Gallery

The East Asian Gallery shell (x 75..190, z -250..-165) now holds a Japan & China collection. Its layout mirrors Arms & Armour.

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme (sub-themes) | 2 | 3 | Lacquer-red walls, a red runner, and ukiyo-e on the walls (Art section) |
| Landmarks | 0 | 3 | Seated Buddha on a dais facing the loop door down the runner; the terracotta horse, warrior and archer; samurai armour (Audit lists 7 landmark daises) |
| Cover → hiding | 1 | 2 | Audit: 17 full / 2 half; added a cabinet on the north wall, one on the east wall and a crawlspace by the runner |
| Non-linearity and loops | 3 | 3 | Unchanged: 23 spaces, 27 links, 5 loops, no dead ends; player and ball reach the gallery |

### Changes
- **Assets:** 16 models (14 CC-BY, 2 CC0; `assets/models/eastasian/CREDITS.md`), decimated to ≤ 18k triangles, uploaded, normalised and published as packages in a new `EastAsian` set. The untextured samurai armour was painted black lacquer with red and gold in Studio.
- **LevelBuilder:**
  - `EAST_EXHIBITS`: the Buddha flanked by two sakura bonsai, the terracotta group, the two samurai armours and the war drummer on the east wall, guardian lions inside the loop door, stone lanterns at the link door, the katana and its display stand, and the mask, Buddha head and two vases by the south wall. Each exhibit has a plaque (kicker "Japan & China").
  - A red runner from the loop door to the Buddha.
  - `CABINET_SPOTS` and `CRAWL_SPOTS` entries for the gallery.

### Left over
- The bonsai is 295 small mesh parts (about 900 instances per copy, two copies). Merge it in Blender if instance count matters.
- Not yet playtested with the gallery: a playtest was already running when the code landed.
- Next waves: Egyptian (off the Atrium and Offices), Space & Science (off the Atrium and Warehouse).

## Pass 6 (2026-12-17): era wings, wave 4, the Egyptian Hall

A new room, the Egyptian Hall (x -190..-75, z 100..190, 30 tall, sandstone walls), fills the empty corner south of the Offices and west of the Atrium.

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme (sub-themes) | 3 | 3 | A fourth era wing: sandstone walls, a sand runner, Egyptian plaques |
| Landmarks | 3 | 3 | The gilded coffin at the end of the runner, between two more coffins; Thutmose III, the colossal head, the sphinx and seated Anubis on daises (Audit lists 11) |
| Non-linearity and loops | 3 | 3 | 26 spaces, 31 links, 6 loops (was 5), no dead ends; player and ball reach the hall |
| Cover → hiding | 2 | 2 | Audit: 20 full / 0 half; two cabinets and a crawlspace added (HidingSpots 35 of 35) |

### Changes
- **Assets:** 18 models (17 CC-BY, 1 CC0; `assets/models/egyptian/CREDITS.md`), uploaded, normalised and published as packages in a new `Egyptian` set. The Amenhotep head and the heart scarab came untextured and were painted (granite, green stone).
- **LevelBuilder:**
  - `SECTIONS.Wings`: the hall, `EgyptLinkCorridor` to a new west door in the Atrium (z 150), `EgyptLoopCorridor` to a new south door in the east office (x -150), wing signs on both, a sand runner, and `EGYPT_EXHIBITS` (kicker "Ancient Egypt").
  - Registered in `MAIN_ROOMS`, `AMBIENCE_ROOMS` (Great Hall bed, hall reverb) and `ART_ROOM_SETS` (OldMasters for now).
  - The Atrium painting at z 150 was removed for the door. The south corridor painting moved from z 75 to z 80, because the size reshuffle made it touch the elevator door.

### Left over
- The walls show Old Masters portraits. An Egyptian art set (CC0 museum tomb-painting facsimiles) would suit the room better.
- No playtest yet with the hall.
- Next: the Hall of Flight & Space, then the Greenhouse (plan agreed 2026-12-17).

## Pass 7 (2026-12-17): era wings, wave 5, the Hall of Flight & Space

A new room, the Hall of Flight & Space (x 62..200, z 62..121.5, 44 tall, steel-grey walls, a dark floor at the space end), fills the empty block east of the Atrium and south of the east corridor, under the upper bridge's west end.

| Group | Before | After | Evidence |
|---|---|---|---|
| Theme (sub-themes) | 3 | 3 | A fifth wing with its own read: aircraft and spacecraft hanging overhead, regolith daises |
| Landmarks | 3 | 3 | The uplit Saturn V at the east end, visible from both doors, with the gold Lunar Module in front; the Shuttle hangs over the centre |
| Non-linearity and loops | 3 | 3 | 29 spaces, 35 links, 7 loops (was 6), no dead ends; player and ball reach the hall |
| Cover → hiding | 2 | 2 | Audit: 18 full / 0 half; two cabinets and a crawlspace added (HidingSpots 38) |
| Verticality | 2 | 3 | Nine craft hang between y 18 and 41 on cables; you look up as you cross the floor |

### Changes
- **Assets:** 18 models (10 CC-BY, 5 CC0, 3 NASA; `assets/models/space/CREDITS.md`) in a new `Space` set. Seven came untextured and were painted. The "P-12" file was really two Stearman trainers, so one was kept as `Plane_Stearman`.
- **LevelBuilder:**
  - `SECTIONS.Wings`: the hall, `FlightLinkCorridor` to a new ground door in the Atrium's east wall (z 116), `FlightNorthCorridor` to a new south door in the east corridor (x 115), wing signs on both, `SPACE_EXHIBITS` (floor) and `SPACE_HANGING` (aircraft and spacecraft).
  - New helper `hangFromCeiling`: places the craft, its plaque by a wall, and 2–4 cables from where a ray from above meets the craft. The cables are added after the folder is in Workspace so the rays can land.
  - Registered in `MAIN_ROOMS`, `AMBIENCE_ROOMS` (Atrium bed, hall reverb) and `ART_ROOM_SETS` (Landscapes for now).
  - Signs and plaques name missions and craft only, never NASA (its insignia must not suggest endorsement).
- **Tools:** `soupweld.sh` (weld + simplify, reads Draco and quantised meshes, sloppy fallback) is now in the opencloud-upload skill.

### Left over
- The planned Warehouse south-wall door didn't fit (the ramp runs along that wall), so the second exit goes north to the east corridor instead.
- Seventeen of the new textures logged "no content representation" during the build. They are probably still processing on Roblox. Check them again, the astronaut in particular, and republish if any stays blank.
- The astronaut is a cartoon figure. A realistic suit would fit the hall better.
- No playtest yet with the hall.
- Next: the prop and label pass, then lighting, audio, the Greenhouse, the Hall of Legends, and the ball AI.

## Pass 8 (2026-12-17): props and labels

The user asked that every prop be positioned correctly and every museum label make sense and face the visitor, not a wall.

Audit before: 93 placed exhibit props, none clipping a wall, floating, facing a wall or blocking a doorway (the toppled fox in the Warehouse floats on purpose). Of 62 plaques, 4 faced a wall about 1 stud away: the Anubis guardians and the guardian lions face their doors from just inside, so the plaque landed between exhibit and wall. 21 exhibit groups in the original galleries had no plaque.

| Group | Before | After | Evidence |
|---|---|---|---|
| Signposting | 3 | 3 | Every exhibit is labelled (101 plaques, was 80) |
| Readable, consistent mechanics | 2 | 3 | PropCheck: 0 issues (was 4 wall-facing plaques, 22 unlabelled groups) |

### Changes
- **New section `Plaques`** (after Wings, the whole level in Workspace):
  - Any plaque whose text faces something solid within 4 studs, sits on another prop, or stands within 3 studs of a doorway moves to the first good spot around its exhibit. It tries the front, then the front corners, then the sides, taking whichever side of a pair has more open floor ahead.
  - Exhibit groups without a plaque get one, with a kicker by room: Classical Antiquities (Great Hall), Decorative Arts (Lobby), Bronze Court (Atrium), Curiosities (Offices). Storage props stay unlabelled.
- **New read-only `Build("PropCheck")`**, to run with Check after every new room. It reports plaques facing a wall or in a doorway, props clipping walls, floating, facing a wall or blocking a doorway, and exhibit groups without a plaque.
- Result: the Anubis plaques face the sand runner from either side, and the lion plaques flank the red runner. 21 new plaques. The plaque's only solid part is a 0.12-high foot, so nothing narrows a path.

### Left over
- None from this pass. Next: the lighting pass.

## Pass 9 (2026-12-18): lighting

Focus: intentional, themed lighting with darker, exhibit-led contrast (the user: "lighting is very important").

| Group | Before | After | Evidence |
|---|---|---|---|
| Signposting | 2 | 3 | Every room reads by its light: red paper lanterns (East Asian), oil lamps (Egypt), candle rings (Arms & Armour), cool track spots on the exhibits (Fossils, Flight), sodium cages (Warehouse), flickering tubes (Offices). 27 green exit signs over room-to-corridor openings. |
| Pacing | 2 | 3 | Fills dropped to low, short pools with dark gaps between; corridors are dim and cold with red emergency lamps every 30 studs, so rooms feel like arrivals. |
| Telegraphing | 2 | 2 | Unchanged system (flicker near the ball); now 112 of 152 lamps can misbehave, and the Offices tubes mostly do. |
| Cover / hiding | 2 | 3 | The dark gaps between pools are new soft cover. |

### Changes
- **New `LightingFixtures` set** (10 packages, `assets/models/lighting/CREDITS.md`): three CC0 brass chandeliers, a CC0 wall lamp and ceiling dome, three CC-BY sconces, a caged pendant and an exit sign. Each carries a `Lamp` part (or `LightCore` + `Mount` for chandeliers) so the flicker and sway code works unchanged.
- **`ROOM_LIGHTING` recipes** in `SECTIONS.Lighting` re-dress every `addLights` grid point with the room's fixture, colour, fill and a cap on shadow-casting fills. Built fixtures: `Lantern`, `OilLamp`, `IronRing`, `Track` (two heads aimed at the nearest plinth, case or dais), `Tube`.
- **Wall sconces** on clear wall spots (`wallSpots`: the wall must be there, no doorway within 3 studs, nothing in front) in the Great Hall, Lobby, Atrium, Arms & Armour and Egypt; 22 in all.
- **Exit signs** over each doorway between a room and a corridor, on the room side; **emergency lamps** along corridor walls.
- **Chandeliers**: the Great Hall and Lobby use the brass ones; the Atrium keeps its long-chain chandelier. Chandelier parts no longer cast shadows (their arms hid the light core).
- **Grade** (`GRADE`, applied by the Lighting section): darker OutdoorAmbient and diffuse, more specular, tuned Bloom and Atmosphere, a new `LevelGrade` ColorCorrection (slight contrast, cool tint).
- Rooms now carry `RoomMin` / `RoomMax` attributes (set by `room()`), which the lighting pass uses to find a point's room.

Lights: before 174 point, 139 spot, 0 surface, 236 casting shadows; after 225 point, 171 spot, 27 surface, 131 casting shadows. Check, PropCheck (0 issues) and Audit (7 loops, no dead ends, no player-only spots) unchanged.

### Left over
- Studio's `screen_capture` with a camera override showed dark patches where lights had not updated around its temporary camera; the editor camera's own view renders them correctly. Judge lighting in a playtest.
- No playtest yet. Tune `ROOM_LIGHTING` brightness and range there.
- Next: the PBR materials pass, then audio.

## Pass 10 (2026-12-18): PBR materials

Focus: real surface materials and more variety between rooms (the user: "include more PBR materials for variety").

### Changes
- **Nine CC0 MaterialVariants** (`assets/materials/CREDITS.md`), created in MaterialService by a new `Materials` section (built after Art, before Lighting): marble, medieval stone, tatami, sandstone blocks, herringbone parquet, garage concrete, steel plate, plaster and dark planks.
- **`ROOM_FINISH`**: each room gets a floor finish and a wall skin. Marble and plaster in the Great Hall, Lobby and Atrium; stone floor and walls in Arms & Armour; tatami in the East Asian gallery; sandstone floor and walls in Egypt; concrete in Fossils and the Warehouse; steel plate and concrete in Flight & Space; parquet in the Offices; darker concrete and plaster in the corridors. Walls keep their colour, which tints the variant.
- Floors are a 0.04-stud overlay per room with collisions, queries and touch off, so the Ground stays the physics and raycast floor (pathfinding, PropCheck and footsteps unchanged).
- Plinths and exhibit bases use the marble variant, and display cabinets the dark wood one (107 parts).

Check (39 paintings) and PropCheck (0 issues) unchanged; no geometry changed.

### Left over
- Two roughness maps (tatami, sandstone) were still in moderation review at upload; Studio logged nine "asset not found" texture loads right after upload. Recheck in a playtest.
- `StudsPerTile` values are first guesses; tune them in a playtest.
- Next: the audio pass.

## Pass 11: audio (room music, new beds, spark fix), 2026-12-18

- **Ceiling speakers** (`SECTIONS.Audio`, `ROOM_MUSIC`): 8 round grille speakers, tagged `Speaker` with `Room` and `SoundKey` attributes and an `Emitter` attachment. There is one per themed room, plus two in the Flight Hall (a vinyl piano at the aviation end, a space drone at the space end). Warehouse, Offices and the corridors stay music-free, so the service areas feel tense.
- **`SpeakerController`** (client): fades a room's speakers in while you're in that room (`AmbienceController:CurrentRoom()`), so music never bleeds through walls. It ducks the music as the ball comes within 70 to 25 studs. Iris section "Room music", with speaker gizmos.
- **New beds:** desert wind in the Egyptian Hall, a cave bed in the Hall of Fossils.
- **Spark fix:** Light.Spark and Light.Crackle used a 30-second recording, so every flicker started half a minute of crackle, and about 18 overlapped in a playtest. New SoundConfig one-shot fields `Length`, `RandomStart` and `MaxVoices` now cut them to 1.2 s and 2 s random slices, with at most 3 and 2 at once, at lower volumes.
- **Moderation:** 4 of 12 music uploads were rejected (the CC0 Goldberg recordings, a 1922 public-domain jazz 78 and a shakuhachi take), probably by audio matching. They were replaced with original Freesound CC0 works (see `assets/audio/CREDITS.md`).

## Pass 12: the Greenhouse, 2026-12-18

- **Room** (`SECTIONS.Wings`, `GH` table): 160 × 80 at x −110..50, z 200..280, 30 tall, south of the Atrium and the Egyptian Hall. It has brick walls to 6 studs, glass with iron mullions above, and a glass roof with iron ribs. Three cool "moonlight" spots shine through the roof.
- **Doors:** Atrium south wall at x 40 (under the mezzanine; the ramp fills that wall from x −30 to 30) and Egyptian Hall south wall at x −92. Two short link corridors join them. Atrium → Greenhouse → Egypt → Atrium is a new loop (7 → 8).
- **Beds:** three raised brick beds with seeded planting.
  - Centre: three palms, the room's landmark, seen from both doors.
  - West: money trees and ferns.
  - East: flowers.
  - Dressing: planter boxes along the north wall, plus pots, compost bags and the hose along the others.
  - Plants never collide, so nothing snags, but they still block sight rays. Bushes on the 1.2 bed edges hide a crouching player.
- **Hiding:** two crawlspaces under potting benches on the south wall and a potting-shed cabinet (41 spots, up from 38). One Atrium cabinet moved off the new door, to the east wall.
- **Assets:** 25 CC0 plants (Poly Haven and Quaternius), packaged as the `Greenhouse` set. Several source files held multiple plant variants and were split into separate models. Quaternius leaf cards needed a SurfaceAppearance with `AlphaMode.Transparency`, because a plain MeshPart TextureID ignores alpha and drew the cards as white squares.
- **Also:**
  - The art pass now seeds each room by its name, so adding a room no longer reshuffles the art (and the sconces in its gaps) everywhere else.
  - The Greenhouse table is one local (`GH`): LevelBuilder is at Luau's 200-local limit.
- **Checks:** Check passes 39/39; PropCheck 0 issues; Audit has 8 loops, no dead ends, player and ball reach everywhere, and no player-only spots.
- **Playtest:** 161 latest packages with 0 saved copies; spawn in the elevator.
- **Follow-up:** the server build now takes about 6 s, so clients log Knit "infinite yield possible" warnings while they wait. These are harmless, but worth silencing later.

## Pass 13: the Hall of Legends, 2026-12-18

- **Room** (`SECTIONS.Wings`): x 62..160, z 150..230, 26 tall, south of the Flight Hall and east of the Greenhouse. It's the darkest room: charcoal walls, a stone floor and a blood-red runner.
- **Doors:** the Flight Hall south wall at x 115 (the link runs under the upper bridge, between its supports at x 100 and 130) and the Greenhouse east wall at z 215. Flight → Legends → Greenhouse → Atrium → Flight is a new loop (8 → 9). One Greenhouse pot moved off the new door.
- **Exhibits:** nine folklore and public-domain figures (the new `Legends` set, added to `EXHIBIT_SETS`).
  - **Centre:** Krampus on a dais, the landmark seen from both doors.
  - **Flight door:** two gargoyles on plinths guard it.
  - **West wall:** Plague Doctor, Scarecrow.
  - **East wall:** Werewolf, Wendigo.
  - **South wall:** Mothman, Grim Reaper, Headless Horseman.
  - The plaques are written as folklore. The Wendigo is told as a story of winter famine.
- **Light:** red emergency pendants (brightness 0.35, 90% flicker), no sconces or art (ART_SKIP), cold uplights on each dais, and one narrow cold ceiling spot per exhibit.
  - Studio's edit camera can render a black frame right after jumping into the room before its lighting catches up. The playtest view is fine.
- **Sound:** Warehouse bed with room reverb, extra creaks, no music.
- **Hiding:** cabinets on the east (156, 213) and west (66, 157) walls, and a crawlspace in the south-west corner (44 spots, up from 41).
- **Assets:**
  - Uploaded and published: 9 CC-BY models, credited in `assets/models/legends/CREDITS.md`.
  - Swapped or dropped:
    - The Grim Reaper A pick was 13M triangles, so Falibu's replaced it.
    - Dropped: the Vampire (an empty coat, then an unsuitable figure), the Banshee (a blob) and the Jersey Devil (its origin couldn't be checked).
  - Fixes:
    - The Grim Reaper and Mothman came untextured and were painted.
    - Decimation scrambled Krampus's texture, so it is now a stone statue.
    - The Sketchfab node hierarchy was flattened, so PropCheck doesn't count nested "Base" models as props.
- **Checks:** Check passes 39/39; PropCheck 0 issues; Audit has 9 loops, no dead ends, player and ball reach everywhere, and no player-only spots. Playtest: 170 latest packages, 0 saved copies, no errors.
- **Next wave:** Frankenstein's creature (as in the novel), Baba Yaga, a 1922-style vampire, a banshee.

## Pass 14: relayout on the British Museum plan, 2026-12-18

- **Approach** (`SECTIONS.Relayout`, data in `src/ServerStorage/Level/MuseumPlan.lua`): the old level still builds first. Then each gallery is lifted whole into its British Museum position (turned in steps of 90° where needed), with its walls, exhibits, paintings, gold nooks and hiding spots. Doorways that are no longer used are walled up, new ones are cut with CSG, and anything left outside a room is dropped.
- **Plan:** the Front Hall (`Lobby`) is to the south, with the lifts (the spawn) behind it. The Great Court (`Atrium`) has a glass roof, and the round Reading Room drum (`HallOfLegends`) stands in its middle. Twin ramps lead up to an upper ring.
  - **West:** Egypt, then the Assyrian and Greek rooms (new, with exhibits), then the Parthenon gallery (`GreatHall`) and the Greenhouse in the forecourt.
  - **North:** Asia, the Flight Hall to its north-west, and the Warehouse, Offices and staff corridor behind.
  - **East:** the Enlightenment gallery (`HallOfFossils`) and Arms & Armour.
- **Changes from the approved drawing:** rooms keep their current sizes. The lifts sit behind the Front Hall rather than north of the east corridor, which was too narrow for the cab. A few doors moved off exhibits. The court's west wall moved in 2 studs, off the Flight Hall's wall plane.
- **Paintings:** all 386 have a plate with a unique title (`ArtTitles.lua`). The catalog has 76 works, so a work hung a second time becomes a "Workshop of …" piece with an invented title. Gold-hiding template paintings are only chosen from walls that survive the relayout (24 bars).
- **Light:** every wall that carries art gets a gallery wash: one warm SurfaceLight (84 in total) on an invisible strip near the ceiling, angled at the frames. Frames from size L up also get a picture light.
- **Z-fighting fixed:**
  - side walls no longer fill the corners the end walls already fill;
  - court roof ribs no longer share faces where they cross;
  - ring and landing floors sit at staggered heights;
  - the drum floor disc sits under the plaque bases;
  - sills under walled-up doorways are removed;
  - the Flight Hall's west door no longer runs past the room's corner.
  - Still open: the lift cab ceiling touches the Front Hall wall's opening (it's inside the package).
- **Audit fix:** the audit now reads each room's stored box (`RoomMin`/`RoomMax`) instead of its bounding box, which is wrong for turned rooms.
- **Checks:** Check 26/26 (the 13 corridor paintings went with the old corridors); PropCheck 0 issues (125 props, 117 plaques); Audit has 8 loops, 1 component, no dead ends, player and ball reach everywhere, no player-only spots, no `AuditWasCollide` left; 47 hiding spots. Playtest: built in 6.9 s, 170 latest packages, 0 saved copies, no errors, spawn in the lifts.
- **Follow-ups:**
  - `docs/MuseumPlan.svg` still shows the drawing as approved; redraw it to the as-built sizes.
  - Three planned hiding tables (one in the court, two in the drum) were blocked by exhibits and were taken out of the plan. Find them new spots.

## Pass 15: doorways, wall trim and fixes, 2026-12-18

- **Portals** (`SECTIONS.Portals`, after Relayout): every ground-floor doorway gets a surround on each face, styled by the room on that side:
  - Front Hall and Great Court: Portland stone with a keystone.
  - Parthenon and Greek rooms: marble with a pediment.
  - Enlightenment: oak and gilt.
  - Egypt: sandstone with a cavetto cornice and a blue and gold band.
  - Assyria: clay with crenellations.
  - Asia: a red lacquer torii.
  - Arms & Armour: granite quoins with iron studs.
  - Flight Hall: steel with hazard stripes and rivets.
  - Staff areas: steel with yellow bump guards.
  - Glasshouse: green iron.
  - Reading Room: basalt and oxblood with red lamps.
  - Link corridors: a wood architrave.
  - The opening is lined in the same material, and the band over each door names the room beyond it, looking through a link corridor when needed (73 of 88 bands). Corridor sides as narrow as the doorway get no surround: their walls simply continue the opening. Pieces never cut through a fixture (buttons, drone docks), and exit signs hang above the surrounds.
- **Wall trim:** skirting with a bead, a stepped cornice under every ceiling, and a frieze band in rooms 30+ tall (582 runs). Runs follow the real wall, so they break at doorways.
  - No coplanar faces: every layer has its own depth and height, pieces sink 0.05 into the wall, N/S runs butt against E/W runs at corners, and runs end 0.1 inside a doorway's jamb.
  - Murals now stop under the cornice.
- **Thresholds:** marble sills under 47 doorways; the floor finishes used to stop at the walls and show the baseplate.
- **Gaps closed:**
  - the north-west corridor's open end beside the Flight Hall (wall stubs: `fills` in `MuseumPlan`);
  - the Reading Room doors: whole drum segments came out, so flat piers now narrow each opening to 14.
- **Relayout:** doors only match an existing opening within 0.25 studs, so a moved door is walled up and cut again. New openings use precise collision, so their edges are solid exactly where they look. This fixed the Flight Hall's west door, which was 12.5 wide with its lintel past the corner.
- **Paintings:** unique titles on every plate; a wall wash on every wall with art.
- **Checks:** Check 26/26; PropCheck 0 issues; Audit has 8 loops, no dead ends, and full reach for player and ball. Playtest: built in 6.5 s, no errors.

## Pass 16: windows and the storm (2026-12-18)

- **Windows** (LevelBuilder `Windows`, after Relayout): 24 sash windows in the main rooms' outside walls (a ray out of the wall meets nothing for 120 studs), clear of doorways and of anything at the wall. CSG opening, tinted glass (tag `StormWindow`), iron frame and bars, stone sill, a `RainEmitter` outside. Each flash light sits on its own invisible `FlashSource` part (linked by an ObjectValue): a light attached to the glass is shadowed by the glass. Glass roofs (Greenhouse, Great Court) get 4 sky points each, aimed down.
- Art keeps off windows (artFits checks the wall plane for `WindowGlass`).
- **Grounds**: the baseplate is wet tarmac; an iron railing and 34 sodium street lamps ring the museum 30 studs out; 36 dark city blocks stand in the fog.
- **Storm** (`StormService` + `StormController`, `Shared/StormConfig`): seeded strikes every 15–45 s on Workspace attributes; every client flashes the windows together (nearest 6 cast shadows: the bars fall across the floor), flashes the outdoor ambient, then plays thunder near/far/muffled after 0.3–4 s. Rain loops at the 6 nearest windows (rain on the roof under glass roofs) and a distant bed. Debug window section "Storm".
- Checks: Audit unchanged (34 spaces, 8 loops, no dead ends), Check and PropCheck clean, no window behind art. Playtest: a strike lit 14 windows (6 shadowed), 5 rain emitters running, no client errors.
- Follow-ups: storm sounds are silent `SoundConfig` slots until picked; rooms with no outside wall reachable by the ray (Front Hall, Egyptian Hall, Greek rooms) have no windows.

## Painting restoration replaces the theft, 2026-12-19

The getaway truck, its Warehouse bay, the gold bars and the nooks behind paintings are gone (older passes above still describe them). The crew now restores the museum's paintings, which the spiders have webbed over.

- **Goal:** every painting in the museum, in one night. Nothing carries over.
- **Loop:** lift a webbed painting, throw or drop it at an easel (each has a zone round it; a webbed painting entering it lands there by itself), wipe the web off, throw it back at its own spot. Paintings have no prompts: clicking a webbed one already standing on an easel cleans it. Its title, artist and fee show only while you clean it.
- **Paintings:** 504, all carryable. Nothing is wider than 12 studs, so the old fixed murals became large framed works.
- **Easels** (`SECTIONS.Easels`): 22, in every room with big paintings.
- **Ending:** hold "Leave for the night" in the elevator, or restore everything.
- **Check** now also reports paintings that can't be carried and rooms with big paintings but no easel.
