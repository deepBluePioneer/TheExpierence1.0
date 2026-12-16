# Level design log

Each `/level-iterate` pass audits the chase level against Mike Barclay's level design guidelines ([My Level Design Guidelines](https://mikebarclay.co.uk/my-level-design-guidelines/), 2016), adapted for a chase/horror game against the tentacle ball. It then builds the three highest-value changes in `src/ServerStorage/Dev/LevelBuilder.lua` and records the result here.

Scores: 0 missing, 1 weak, 2 fine, 3 strong. To measure the level, run in Studio's command bar (two separate calls):

```lua
require(game.ServerStorage.Source.Dev.LevelBuilder:Clone()).Build("AuditPrep") -- door panels non-solid
local B = require(game.ServerStorage.Source.Dev.LevelBuilder:Clone()) return B.Build("Check") .. "\n" .. B.Build("Audit")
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
