# Level generation rules

How a museum is built, in the order it happens. The same seed and room count always give the same museum, in the browser and in Roblox.

**One copy of the code, in Luau:** the generator is `src/ServerStorage/Museum/`, and the monster is in `src/` too. The level viewer and the night simulator run those very files (`luau.mjs`, `roblox.mjs`), and Rojo brings them to Studio. A rule changed for one is changed for the other. JavaScript only draws, edits and plays the crew.
When a rule changes in the code, change it here too. Ideas for new rules go in [SUGGESTIONS.md](SUGGESTIONS.md).

| Steps | What | Code, in `src/ServerStorage/Museum/` |
|---|---|---|
| 1 to 8 | The plan: rooms, corridors, loops | `Rooms`, `Shapes`, `Plan` |
| 9 | Doors | `Tiles` |
| 10 | Floor heights and stairs | `Heights` |
| 11, 12, 16, 23 | Straight walls, windows, roofs, glass | `Walls`, `Windows`, `Roofs`, `Glass` |
| 13 to 15 | Where props go, sightlines, props | `PropGrid`, `Sight`, `Furnish`, `PropKinds`, `Props` |
| 17, 20 to 22 | Lamps, spotlights, planes, floodlights | `Fixtures`, `Lights`, `Spotlights`, `Crafts` |
| 18, 19 | Paintings and their frames | `PaintGrid`, `Art`, `Frames`, `Artworks` |
| 24 to 27 | Finishes, trim, signs, speakers | `Finishes`, `TrimStyles`, `Trim`, `Signs`, `Speakers` |
| 28 | Locked rooms and keys | `Locks` |
| all | In order; then as parts, in Roblox | `Museum`; `Builder/`, `Level` |

## Adding something new

Every new idea for the level follows these, whatever it is:
1. **It gets a rule here**, that works in any generated level: how many, where, and what it keeps clear of. Nothing is placed by hand for one room.
2. **Nothing clips through or overlaps anything else**: walls, roofs, props, paintings, lights, signs, trim, or whatever comes next.
3. **No two surfaces share a plane where they can be seen.** Faces of different colours in the same place flicker (z-fighting). One stands at least 0.01 studs in front of the other, or stops where the other starts.
4. **It is added to `check_clipping.mjs`**, which tests everything against everything. `node check_clipping.mjs` checks the level open in the viewer; run it on other levels too. It finds flicker by itself, in everything the 3D view draws, and rain that would fall indoors.

5. **Its check runs from `check_all.mjs`**, the one command for every check, which shares the Mac's cores between them:
   - `node check_all.mjs`: every check on a few museums and its cheaper parts, in about a minute and a half. While working.
   - `node check_all.mjs changed`: only the checks that the files changed since the last commit can break.
   - `node check_all.mjs full`: all of every check. Before a commit.
   - Words pick checks by name (`node check_all.mjs full walk map`). `studio=<file>` compares Studio's fingerprints too.
   - A new check gets a line in its `CHECKS`: what it reads, its quick run and its full run. One that makes many museums takes its number of workers from `CHECK_WORKERS`.
   - In Studio the repeat jobs are one call each (`tools/studio-checks`): `fingerprints.lua` (four museums' lines, for `studio=`), `rebuild.lua` (the preview from the code as it is now), and in a playtest `playtest_server.lua`, then `playtest_client.lua`.

What keeps things apart now:
- Props against a wall stand 1.15 studs from its middle, in front of the skirting, pilasters and curtains.
- Lamps hang at least 1.3 studs, from their rim, from the middle of a wall, and spotlights 1.4.
- Paintings on a wall that runs into a doorway stop 2 studs from the middle of the doorway's wall, so they never lie across its frame.
- Paintings stop 1 stud short of a corner where another could meet them.
- Timber beams keep clear of cords, speakers, spotlight beams, low door signs and walls that run along them.
- Roofs and ceilings are drawn 0.06 studs above the walls, so a doorway as high as its room's ceiling doesn't flicker over its sign. Round posts, angled walls and square posts end at heights of their own in between.
- A cornice stops at the frame of a doorway that reaches the ceiling.
- A spotlight's rod keeps 0.2 studs from the side of a step in the roof.
- A frame's name plate keeps off the edges of its moulding, and corner blocks stand 0.02 studs proud of the frame.
- An egg keeps 0.1 studs inside its own floor tile at its widest, through every tape it plays, and eggs keep a tile away from props.
- A Hatchling crawls only where the crawl map lets it (`CrawlMap`): on floors, stairs, walls, ceilings and roofs, never on a patch that holds a painting, a window, a sign, a lamp, a speaker, a prop or a door, and round eggs, not through them. Its middle and its feet are in nothing (0.14 studs at most), and it leaps and drops only through clear air.
- Each figure of the Theater's cast keeps to the room measured for it where it stands on its stage (the dodo 8.0 studs across, 8.0 deep and 11.4 high; the owl usher 6.5, 5.4 and 8.6; the maestro 8.6, 8.7 and 11.9), through everything it does there. Nothing else comes into that, and no figure reaches into another's.

## The grid

- One tile is **4 x 4 studs**. Every room, corridor and door sits on tile edges.
- Walls are 1 stud thick, on the tile edges.
- North is up on the map.

## The plan

### Step 1: Choose the rooms
1. The level has 8 to 31 rooms (15 by default). The **Lobby** and the **Atrium** are always two of them.
2. The rest are drawn from three zones, in proportion to how many each has:

| Zone | Rooms | Where they want to be |
|---|---|---|
| Gallery (14) | Egyptian Hall, Assyrian Rooms, Greek Rooms, Great Hall, East Asian Gallery, Flight Hall, Hall of Fossils, Arms & Armour, Greenhouse, Theater, Planetarium, Library, Discovery Room, Sculpture Garden | Round the Atrium |
| Front (5) | Cafeteria, Kitchen, Gift Shop, Coat Check, Restrooms | Near the Lobby |
| Staff (10) | Warehouse, Offices, Storage Vault, Restoration Lab, Specimen Room, Security Room, Boiler Room, Loading Dock, Archives, Hatchery | Together, across the Atrium from the Lobby |

3. A Kitchen only comes with a Cafeteria. Drawn without one, it becomes the Cafeteria.
4. The Hall of Legends and the lift come with every level and aren't counted.

### Step 2: Size and shape each room
1. Each room has its own range of widths and depths (`ZONES`). Sizes are even numbers of tiles, so a corridor can centre on a wall.
2. The ceiling is the room's usual height, or 4 lower, 4 higher or 8 higher. Never under 16 studs.
3. The shape is drawn from the room's list:
   - **Galleries:** L, T, U, H, cross, step, pinwheel, pyramid, octagon, hexagon, diamond, round, oval, quatrefoil, apse, keyhole, or a ring round a courtyard. The Theater and Planetarium have shorter lists.
   - **Staff rooms, Cafeteria, Kitchen, Gift Shop:** box, L, T, step, H, pinwheel, octagon.
   - **Coat Check, Restrooms, Security Room:** octagon, diamond, apse, oval.
4. The arms of L, T, U, H, cross and similar shapes are at least 6 tiles wide. A shape that doesn't suit the size is drawn again.
5. Rooms may be turned a quarter, except the Lobby and Atrium.

### Step 3: Place the Lobby
1. The Lobby goes first. The **lift** is on its south side, so no corridor uses that side.

### Step 4: Place the Atrium
1. The seed picks one of three openings:
   - **North:** the Atrium is north of the Lobby.
   - **Beside:** it is west or east of the Lobby.
   - **Beyond:** you go through a first gallery to reach it.
2. The **Hall of Legends** is a round room in the middle of the Atrium, at least 7 tiles in radius. It is as big as fits with about 6 tiles left to walk round it.

### Step 5: Place the other rooms
Front rooms go first, then galleries, then staff rooms. For each one:
1. Pick a free side of a room already placed, and put the new room at the end of a corridor from it.
2. Straight corridors here are 2 to 7 tiles long. 45% of tries use a curved one across a gap of 8 to 12 tiles, except for the Atrium and Kitchen.
3. Throw out spots where:
   - the room is less than 2 tiles from anything else,
   - the corridor is less than 1 tile from anything it doesn't join,
   - the room reaches more than 6 tiles south of the Lobby (16 for the Atrium).
4. Of 80 tries, keep the one nearest to where the room's zone wants it, with some randomness. The Kitchen goes to the Cafeteria.

### Step 6: Draw the corridors
1. Corridors are 4 tiles (16 studs) wide.
2. Each side of a room has **at most one corridor**, in the middle of that side's longest straight stretch of wall. It needs 4 tiles of straight wall.
3. Corridors can be straight, an L, a Z or an S, or bow out to one side.
4. A curved corridor of 12 tiles or more has a 60% chance of an extra: a wider stretch, or from 16 tiles also a round hall or alcoves.
5. A curve that doesn't fit loses its extra first, then becomes a square corridor. Where only a curve could work, the generator picks another spot.

### Step 7: Add loops
1. **Dead ends first.** While a room has only one way out, join it to another room, as long as a corridor fits.
2. **Then shortcuts.** Try 1 to 4 more, plus one for every 10 rooms, between rooms at least 3 corridors apart.
3. Choose the shortest corridor that saves the most walking. None is longer than 60 tiles.
4. 90% of these try to be curved.

### Step 8: Keep the best plan
1. Build 25 whole plans, and up to 100 if none is free of weak spots.
2. Keep the best, judged in this order:
   1. fewest dead ends,
   2. fewest rooms that are the only way into part of the museum,
   3. smallest area overall.

## Building it

### Step 9: Cut the doors
1. Where a corridor meets a room, its whole end is open: 4 tiles wide, 16 studs high. The pieces of a square L or Z corridor join the same way.
2. The Hall of Legends has two doors, north and south.
3. The lift door is 2 tiles wide and 12 studs high.

### Step 10: Set floor heights and stairs
1. Each room is flat. The Lobby, Atrium, Hall of Legends and lift are at 0.
2. The others ask for a height, in steps of 4 studs:

| Zone | Heights it may ask for |
|---|---|
| Gallery | -8, -4, 4, 8 (twice as likely), 12 |
| Front | 0 (twice as likely), 4 |
| Staff | -12, -8 (twice as likely), -4 |

3. A room gets the nearest height its corridors can reach. In 28 test levels none got higher than 8.
4. A corridor holds **one flight of stairs**, in its longest straight stretch, across its full width.
5. Stairs climb 2 studs per tile, up to 12 studs. So 4 studs of climb needs 2 tiles of straight corridor, and 12 needs 6.
6. Doorways are always level.
7. Of 8 sets of heights, keep the one with the most stairs.

### Step 11: Straighten the walls
1. Stepped diagonal walls become flat angled ones, each less than 1 tile from the steps it replaces.
2. Doors, square corners and walls beside stairs stay as they are.

### Step 12: Put in the windows
Tall sash windows with an iron frame and a stone sill, as in the game.
1. Only in rooms, in outside walls, and only where nothing else of the museum is within 120 studs outside.
2. Each is 6 studs wide in 2 tiles of wall, with 2 tiles or more between windows and 1 tile or more to a corner or door. They are spaced evenly from both ends of the wall. Angled walls get them too.
3. They start 4.5 studs above the floor and end at 16, or at 24 in rooms 32 studs high or more, and 4 studs under the ceiling at most. A window that would be under 8 studs tall is left out.
4. None in the Lift, Hall of Legends, Greenhouse, Planetarium, Theater, Storage Vault, Boiler Room, Security Room, Restrooms, Archives or corridors.
5. Nothing taller than the sill stands against the wall under one.

### Step 13: Mark where props can go
1. Find the shortest ways between all the doors of a room, away from the walls where possible.
2. Keep those ways clear, 3 tiles wide, and the foot and top of stairs too. In a room with a middle piece (the Theater's stage) that gets its place first, and the ways go round it.
3. Every other whole tile is **by a wall** or **open floor**. Tiles cut by an angled wall aren't used.

### Step 14: Work out the sightlines
1. From every tile along those ways, look all round at eye height (5.5 studs), up to 160 studs.
2. Walls, tall props, stairs and the tops of doorways block the view. Glass doesn't.
3. Each tile gets two results: how much of the ways can see it, and which of the room's doorways can.

### Step 15: Place the props
Props are **placeholders**: plain named blocks that mark where a kind of thing goes, to be swapped for models later. The colour says what it is for (star, exhibit, cover, hide, furniture, storage, machine, plant) and the dark band along the top marks its front. Kinds and sizes are in `KINDS`, each room's set in `FURNISH`, in `PropKinds` and `Furnish`.

Props on the open floor keep 2 free tiles between them. In each room, in this order:
1. **Centrepiece:** what the room is about, near its middle, where the most doorways see it. Galleries put a bench on each long side, facing it. **The Theater's stage always stands in the middle of the room,** along its longer side, its front to where most of the doors are. It is 28 by 12 studs. Its place is kept before anything else (Step 13), so the ways between the doors go round it, a tile clear of it at least. A keyhole's middle is its narrow neck: there the stage stands in the middle of the round part. Every Theater gets one (`check_mascot.mjs`).
2. **A pair beside a doorway:** in most galleries, matching statues, columns or lions on both sides of up to 2 doorways.
3. **Must-haves:** what the room isn't that room without, such as a stove in the Kitchen.
4. **Hiding places:** up to 3 a room, against a wall, within 10 tiles of a way, where the fewest doorways can see you step in; between equally good spots, the one nearest the end of its wall. Up to 3 pieces of tall cover each block the doorways that can. They are cabinets, except lockers in the Security Room and stalls in the Restrooms.
5. **The open floor:** tall cover for the room's share, smaller props for the rest, most exposed places first. The least exposed 15% gets nothing.
   - *Galleries* mirror each piece on both sides of the room's middle, where the shape and the ways allow.
   - *Work and store rooms, the Library, Archives and shops* stand in parallel rows, turned to block the most view.
   - *The Theater* puts its seat rows in lines before and behind the stage, the nearest first, wherever there is floor beside the ways; all face it. A small Theater with many doors has room for only one or two. Planetarium seats face the projector.
6. **Along the walls:** low props are tried at 40% of the free wall tiles. Props taller than 4 studs are tried at 50% within 2 tiles of a corner, door or window and 10% elsewhere, which leaves the middle of the wall to paintings.

| Room | Centrepiece | Around it |
|---|---|---|
| Great Hall | Grand statue | Screens, cases, statues |
| Greek Rooms | Grand statue | Friezes, pedestals, columns by the doors |
| Egyptian Hall | Obelisk | Hieroglyph walls, sarcophagi, upright coffins |
| Assyrian Rooms | Winged bull | Relief slabs, cases, guardian statues by the doors |
| East Asian Gallery | Buddha | Folding screens, samurai armour, stone lions by the doors |
| Arms & Armour | Mounted knight | Banner walls, suits of armour, weapon racks |
| Hall of Fossils | Skeleton | Fossil slabs, skull stands |
| Flight Hall | Aircraft | Info walls, engines, space capsules |
| Discovery Room | Globe | Info walls, hands-on tables |
| Hall of Legends | Creature | Screens, legend figures |
| Sculpture Garden | Grand statue | Hedges, statues, planters |
| Atrium | Info desk | Planters, statues, cases |
| Greenhouse | Tree | Planters, planting beds, potting benches |
| Lobby | Info desk | Planters, benches, counters |
| Theater | Stage | Seat rows |
| Planetarium | Projector | Seat rows |
| Boiler Room | Boiler | Pipe racks, water tanks, control panels |
| Other rooms | None | Their own furniture, such as bookcases, desks or pallet racks |

Corridors only get benches along the walls. The Lobby has no hiding places.

### Step 16: Put on the roofs
A roof starts at the room's ceiling height and rises from there. It follows the walls, whatever the room's shape.
1. The seed picks one of the room's own styles (`ROOF_OF`):

| Room | Roof |
|---|---|
| Atrium | Glass over the whole court, 14 studs up at the middle |
| Hall of Legends | Dome with a glass eye, kept at least 2 studs under the Atrium's ceiling height |
| Lobby | Dome or raised glass lantern |
| Egyptian Hall, Assyrian Rooms | Stepped stone |
| Greek Rooms | Coffers or lantern |
| Great Hall | Barrel vault or coffers |
| Flight Hall | Barrel vault |
| Hall of Fossils | Barrel vault or lantern |
| East Asian Gallery | Hipped roof or timber gable |
| Arms & Armour | Timber gable or coffers |
| Greenhouse | Glasshouse |
| Sculpture Garden | Glasshouse or lantern |
| Planetarium | Closed dome, dark inside |
| Theater | Acoustic waves |
| Library | Dome or coffers |
| Discovery Room, Offices | Lantern or sawtooth |
| Cafeteria | Sawtooth or barrel vault |
| Gift Shop | Lantern or timber gable |
| Warehouse, Loading Dock, Restoration Lab | Sawtooth, with the glass facing north |
| Lift | Flat |
| Any other room | Hipped roof or lantern |
| Corridors | Low vault; about 1 in 3 has a glass strip along the middle |

2. Barrel vaults, gables and glasshouses need a room that fills at least 80% of its box. Other shapes get the version that slopes in from every wall.
3. Domes rise 30 studs at most.
4. **Upright glass has a frame** (lanterns, sawtooths; `frame` in `Roofs.lua`), or the clear side reads as a gap under the roof:
   - a rail along its foot and along its top, the whole way round;
   - a post at each corner, at each end of a run, and where it crosses a line 8 studs apart, which is under the roof's own bars.
   - The frame lies on the glass's own edges, 0.25 studs thick round glass 0.2 thick, so no faces meet in one plane. Rails that lie in one line are joined into one bar, and a rail that falls on one of the roof's bars is the same bar. `check_clipping.mjs` looks for flicker.
   - In Roblox every rail and post is built; of the roof's own bars only those 8 studs apart.

### Step 17: Hang the room lights
Pools of light with dark gaps: the ways between doors are lit, some of the floor off them stays dark.
1. Rooms come first, then corridors, which borrow light from the rooms and corridors next to them.
2. A light reaches as far as its range, fading with distance. Walls stop it; tall props and door tops cast shadows.
3. **A room's lights are laid out to suit its theme** (the table), measured from the middle of the room and along its longer side. In the Theater, along the way the stage faces.
4. Each layout is tried closer and wider, with two sizes of pool. The best one lights the ways, keeps its shape in an odd-shaped room, uses few lights, lights no more than about 65% of the floor, and keeps 10 studs from cabinets where it can.
5. Lights that would hang outside the room, over stairs, by the stage or within 10 studs of another are left out. If more than 20% of the ways are still dark, up to 2 more are added where they light the most.
6. Lights hang on a cord from the roof, 12 to 22 studs above the floor by room, and at least 3 studs above any prop below where the roof allows.
7. Corridors: each light goes where it lights the most of a way still in the dark, up to one per 6 tiles of way. Every corridor with 8 tiles of way or more gets one; shorter ones may have none.
8. Nothing hangs from an all-glass roof or the Planetarium's dome. **Standing lamps** go there, by a wall where possible, off the ways, up to one per 900 square studs. They are placed before the props, which keep 2 free tiles from them.

| Room | Light | Layout |
|---|---|---|
| Lobby, Great Hall | Brass chandeliers | A great one in the middle, small ones at the ends or corners |
| Egyptian Hall, Assyrian Rooms | Oil lamps | Pairs down the length |
| Greek Rooms | Alabaster bowls | Pairs down the length |
| Arms & Armour | Rings of candles | Pairs down the length |
| Hall of Fossils, Flight Hall | Track lights, cool | Pairs down the length |
| Sculpture Garden (without a glass roof) | Glass globes | Pairs down the length |
| East Asian Gallery | Red paper lanterns | Scattered, high and low |
| Gift Shop | Glass globes | Scattered, high and low |
| Discovery Room | Glass globes, cool | A ring, with or without one in the middle |
| Hall of Legends | Caged pendants, red | A ring, with or without one in the middle |
| Library | Green reading pendants, low | Rows |
| Cafeteria | Enamel pendants, low | Rows |
| Theater | Alabaster bowls, dim | Down the sides, sometimes the aisle; none by the stage |
| Warehouse, Loading Dock, Storage Vault | Caged pendants, orange | Rows |
| Boiler Room | Caged pendants, orange | Pairs down the length |
| Offices, Restoration Lab, Specimen Room, Archives, Kitchen | Fluorescent tubes, cold | Rows |
| Restrooms, Security Room | Fluorescent tubes, cold | A line |
| Coat Check | Glass globes | A line |
| Elevator | Ceiling dome | One |
| Rooms with an all-glass roof, Planetarium | Standing lamps, warm | By the walls |
| Any other room | Ceiling domes, warm | Rows |
| Corridors | Ceiling domes, dim and cold | Along the way |

### Step 18: Lay out the paintings
1. Paintings hang from 4 to 16 studs above the floor, and never above the ceiling.
2. Each is 1 to 4 cells wide and 1 to 3 high (a cell is 4 x 4 studs), with a 0.25 stud gap at every edge.
3. None in the lift, on stairs, or in corridors shorter than 32 studs.
4. They come last, so they fit round what is there. None goes on the 4-stud stretches of wall that have a window, or anything taller than 4 studs within 6 studs of the wall: a cabinet, a shelf, a standing lamp. Benches and counters are low enough to stand under one.

### Step 19: Hang the art
The downloaded art goes into the grid from step 18. It is what the art review (`tools/art-review`) lets hang, read again each time the page loads: marking something "don't hang" there takes it off the walls here.
1. Each artwork hangs once, whole and in proportion, inside one slot of the grid.
2. Each set has its own rooms, in `HOMES` in `Art.lua`: Egyptian art in the Egyptian Hall, Hiroshige in the East Asian Gallery, Monet in the Sculpture Garden. If the level has none of a set's rooms, or they are full, it hangs in the corridors.
3. At most 60% of a room's slots are used, so walls keep some empty space.
4. The widest and tallest pictures choose first. Each takes the slot where it is biggest, fills it best, is nearest 7 studs up and furthest from the others, with some chance.
5. A frame's long side is from 4.5 to 12 studs. What finds no slot that size stays down: small levels can't hold all of it.
6. **Every painting has its own frame**, and no two match. The artwork's id decides its design, so it keeps its frame in every level:
   - a family: gilt, carved walnut, black lacquer, painted (green, oxblood, cream), aged silver or raw oak
   - 2 to 5 mouldings from the outside in: lip, flat, cove, bead, groove, sight edge
   - corners: mitred, blocks, rosettes or notched
   - sometimes a linen, velvet or cream liner, a row of beads, a crest on top, a brass name plate
   - a width from 0.22 to 0.9 studs, more for bigger pictures; the slot has to hold all of it, crest included
7. **Every frame has its own surface texture**, and no two match. The artwork's id decides this too:
   - a finish that suits the family: gold or silver leaf, rubbed, crackled, grain, burl, striped, chipped, brushed or speckled
   - what shows through where it is worn, such as red clay under gilt or wood under paint
   - a carved pattern along part of its width: rope, flutes, dentils, checks, leaves, eggs, scroll, zigzag, or none
   - how fine, how worn, how often the pattern repeats and where it runs
   - liners and name plates stay plain. The texture lies flat on the frame, so it can't clip into anything.

### Step 20: Aim the spotlights
Up to 3 a room, on things at least 16 studs apart, and none in corridors, so the dark gaps stay.
1. **The centrepiece**, if the room has one. The Boiler Room's boiler and the Planetarium's projector need none.
2. **The star painting:** the biggest one hung there, the more so where much of the ways sees it.
3. **An exhibit:** the most seen one, such as a statue or a glass case. If something is missing, another painting or exhibit takes its place.
4. No painting or exhibit within 10 studs of a hiding place gets one.
5. Each hangs from the roof, 14 studs up or more, a little to the side, where nothing blocks its beam and clear of the room lights. Where nothing hangs (all-glass roofs, the Planetarium), paintings get a lamp on an arm from the wall, and other things one on the floor shining up, off the ways.
6. The beam is just wide enough for what it lights, in warm white.
7. Two spotlights hang at least 2 studs apart, or one's rod would go through the other.

### Step 21: Hang planes and spacecraft
Only in the Flight Hall. **Placeholders** of a few blocks each, to be swapped for models later: propeller plane, space shuttle, biplane, satellite, jet, lunar lander. Their shapes are in `CRAFTS` and the rooms that get them in `HANGS`, in `PropKinds` and `Furnish`.
1. One per 1,500 square studs of floor, 6 at most: a plane, then a spacecraft, in turn. The seed picks which comes first. Where one doesn't fit, the next kind that does takes its place.
2. They hang in two staggered lines down the room, turned up to 20 degrees off its length, each on 4 wires to the roof.
3. The lowest part is 16 to 21 studs above the floor, level with the lamps. One that doesn't fit there goes above the lamps, or is left out.
4. They keep 8 studs from every wall, angled ones and the wall over doorways too, 5 from lamps at their height and 4 from each other, and stay clear of cords, spotlight beams and the roof.

### Step 22: Set the floodlights
One on the floor for each thing that hangs, aimed up at it, in cool white.
1. It stands off the ways and clear of the props, about 9 studs to the side of what it lights, best beside a wall or a prop.
2. Nothing on the floor or hanging blocks its beam. With no such place, that one goes without.
3. Floodlights keep 6 studs from each other, and 10 from a hiding place where they can.

### Step 23: Lay the Hatchery's eggs
Only in the **Hatchery**: a staff room of dark stone, 16 to 24 tiles each way, round, oval, eight- or six-sided or with an apse, under a dome, with no windows, dim green lamps, no props and no paintings. Its open floor is filled with eggs: the riveted machine from the teardown (`tools/animatronic/hatchery`), as plain parts built by code (73 to an egg). `Eggs.lua` lays them, last of all that stands on the floor.
1. **Only on open floor.** Never on the ways kept clear between the doors (3 tiles wide), never on the tiles along the walls.
2. **Clear of the rest:** none within a tile of a prop, none on a tile that a standing lamp or a floor spotlight is on.
3. **A tile each, and inside it.** An egg stays 0.1 studs inside its own tile through every tape it plays (shut, bursting, empty), leaning: so it can't touch another egg, a wall or a prop. How far it reaches is measured from its parts (`EggModel.Extent`): at every pose that is furthest out one way (32 ways round, straight up, and 8 ways tipped as far as an egg leans), found once from its tapes at 60 a second. One too big for its tile is made smaller. At full size it reaches 2.11 studs (a petal, 6.6 seconds into the hatch) and stands 3.3 high, so the largest laid is about 0.9 of that.
4. **Nothing is cut off.** No egg is laid where it would cut a doorway or a tile along the walls off from the others, walking from floor tile to floor tile.
5. **How many:** 4 of every 5 tiles left, 150 at most, in an order the seed picks. Each has its own size (0.7 to 1.05 times the model's, then made to fit), turn, lean (up to 6 degrees) and place in its tile.
6. **Every egg holds a brood** of five spiders. They climb out over its rim and down its side, so an egg needs no free corners and no set turn, lean or place for them.
7. **Check it:** `node check_eggs.mjs` measures every egg in six museums from its parts at the widest and highest poses, and some through every tape, 30 times a second; and walks from every doorway to every other and to every tile along the walls. `check_clipping.mjs` tests them against everything else.

### Step 24: Label the glass
Every window, and every stretch of glass in a roof, gets a label for the rain and lightning to use in Studio. The tag, `Room` and `Kind` are the ones the game's storm already reads (`Tags.StormWindow`, `StormController`).

| Label | What it is | Tag | Kind |
|---|---|---|---|
| `WindowGlass` | A window in a wall | `StormWindow` | `Window`: rain falls past it, the flash comes in from the side |
| `RoofGlass` | Glass in a roof, flat or sloping | `StormWindow` | `Roof`: rain lands on it, the flash comes down |
| `RoofSideGlass` | Upright glass in a roof: lanterns and sawtooths | `StormWindow` | `Window` |
| `IndoorGlass` | Glass under another roof: the Hall of Legends' eye, inside the Atrium | None | No rain or lightning of its own |

1. Names are the room, the label and a number, such as `Atrium_RoofGlass_1`.
2. Roof panes that touch share a label; each coffer has its own. Upright glass gets one for each way it faces, out of eight.
3. Each label also has its middle, the way it faces (outwards), its size, its area and the corners of its panes: `Glass.lua`.
4. **Rain never falls indoors.** Drops go through roofs and floors, so `Rain.lua` looks at what is under them:
   - Outside a window it falls only where there is no roof below: up to 9 studs past each side of the window and up to 16 deep, less where another wing is in the way.
   - Over a glass roof it stops just above the highest roof under it. In front of upright roof glass too, from 2 studs out, past the eaves.
   - Where not even 3 studs of depth fit, that pane has no rain of its own: about 1 in 200. It keeps its sound and its lightning.
   - A small stretch gets fewer drops than a wide one, so it is as thick everywhere (`Share`, `StormController`).

### Step 25: Put on the textures
Plain colour images: no bump, shine or roughness maps.
1. Every room has its own floor and wall texture, each tinted to a colour of its own (`FINISH_OF`). Corridors have granite floors and plaster walls; the outside is pale brick. Each side of a wall gets the finish of the space it faces.
2. Ceilings follow the roof (`ROOF_SKINS`): plaster under domes and vaults, cedar under timber roofs, coffers and waves, sandstone under stepped roofs, corrugated metal under sawtooth roofs. The planetarium's dome stays plain, dark blue.
3. Roof tops are slate, clay tile, corrugated metal or sandstone. Lead and copper stay plain.
4. Glass has faint waves and streaks. Window sills and stairs are marble.
5. The images and where they are from: `textures/CREDITS.md`. All are CC0.

### Step 26: Finish the rooms with trim
Placeholder shapes, one style for each room (`TRIM_OF`), with the "Trim" checkbox in the 3D view.
1. **Walls:** a skirting along the floor and a two-step cornice under the ceiling. Some rooms also get wood panelling, a painted lower wall or coloured bands, all under 4 studs so they stay below the paintings. Where the walls are over 21 studs high, some have a picture rail at 20.
2. **Doors:** a frame to suit the room, such as a pediment in the Greek Rooms, a heavy stone lintel in the Egyptian Hall, a timber beam in Arms & Armour and hazard stripes in the Loading Dock. A stone strip lies in each doorway that has the same floor height on both sides. Where the wall ends in a round post (beside an angled wall), the frame starts in the middle of the wall instead of on it, so that no gap shows behind it; `check_clipping.mjs` checks that.
3. **Windows:** a surround in most rooms, and curtains in the Lobby, Great Hall, Library and Gift Shop.
4. **Floors:** an inlaid border, a rug in the middle or a round star inlay, where there is clear floor for them.
5. **Rooms with something extra:** pilasters (at most one every 14 studs, never over a painting, window or door), beams under timber gable and hipped roofs (never through a lamp's cord or a spotlight's beam), and pipes in the plant rooms.
6. **Stairs:** a sloping skirting and a handrail on each side that has a wall.
7. **Outside:** a stone base, a cornice and window surrounds.
8. Nothing but a doorway's frame and strip stands in its opening. Paintings keep 1 stud clear of doorways on their own wall, 2 studs from the middle of a doorway's wall where theirs meets it, and 1.7 below the ceiling to leave room for trim.

### Step 27: Hang the door signs
1. Every doorway between two spaces gets one board, hung in the top of the opening on two rods and centred in it.
2. Each side names the room beyond. If the doorway leads into a corridor, it names the room at the corridor's far end; where corridors branch, the two nearest.
3. Boards are as wide as their longest name, up to 12 studs, and get smaller to fit narrow doorways. They leave at least 8 studs to walk under.
4. The lettering glows, so it can be read in the dark, but it lights nothing around it.
5. There are no EXIT signs.
6. **Nothing that hangs covers a sign.** Lamps, spotlights and speakers keep above or beside the view of it, from up to 40 studs away. Lamps are raised to do so, a room's all together, or go elsewhere.
7. **A lamp within 10 studs inside a doorway hangs higher still**, so that it doesn't show under the sign from the next room. The Elevator's ceiling is too low for this.

### Step 28: Put up the PA speakers
Every room has at least one audio location on its ceiling; corridors have none.
1. One speaker for every 5,000 square studs of floor, rounded, from 1 to 4.
2. They are spread so that no part of the floor is far from one.
3. They hang level with the tops of the walls, on a rod where the roof is higher.
4. They keep clear of lamps, spotlights and their beams, timber beams, door signs and hanging planes.
5. Each is named after its room (`GreatHall_Speaker_1`), and has the game's `Speaker` tag, the point its sound comes from (1 stud below it) and how far it is heard: in full up to 16 studs, and out to the farthest floor it covers with a quarter to spare.

In the game, a room's speakers must all play the same sound in sync. It has one track per speaker now, so it has never needed to.

### Step 29: Lock some rooms, and hide their keys
The code is `Locks.lua`; the sizes of leaves and alcoves are in `Sizes.lua`.
1. **How many:** about 1 room in 5 is locked, 6 at most. Which ones, and where their keys are, comes from the level's seed.
2. **Which rooms:** never the Elevator or the Lobby, a room with another inside it, or one inside another. It has at least 4 paintings, so that it is worth opening, and 3 doorways at most. If a small museum has none like that, one with fewer paintings or up to 5 doorways will do. Now and then there is still none.
3. **One colour and one shape to a room,** on all of its doors and on its key: red circle, blue square, yellow triangle, green hexagon, purple pentagon, white octagon. The shape is for those who can't tell the colours apart. One key opens every door of the room.
4. **The doors slide into the walls.** Each doorway has two leaves of two panels, 0.5 studs thick, and needs one tile (4 studs) of plain wall on both sides: no window, corner, angled wall or other doorway. A thin sheet closes the gap over them, inside the sign's board. So nothing swings, and nothing can be hit. Once its key has been used, a room's doors shut and open again from both sides, all of them together, with a press beside any one: a way to keep the Hatchlings out. A shut door keeps the ball monster out as well.
5. **The key is behind a random painting in a room next to the locked one,** along corridors only, never through another room. It is never in the locked room itself: with all of its doors shut, nobody could get to it there.
6. **Its alcove** is 2.2 studs square and 1.6 deep, 4.5 to 8 studs over the floor, in a straight wall with only outside behind it and no window in that tile. The painting covers it with at least 0.3 studs to spare on every side. Players find it by taking the painting down to clean it. Nothing gives it away: that painting hangs, looks and sounds like any other.
7. **Every museum can be finished.** The rooms are locked one by one, and each only if all the keys can still be had in some order: one may be in a locked room, but only if that room can be opened first. At least 60% of the paintings can be reached without any key (40% in the small museums of rule 2).
8. **Check it:** `node check_locks.mjs` walks 120 museums as players would, from the elevator, picking up keys and opening doors, and tests every rule above (about 50 seconds). `check_clipping.mjs` tests the doors, sheets and alcoves against everything else.

In 3D, "Locked doors" shows them, and they stop you when you walk inside. "Show keys" takes down the paintings with keys behind them. The ball monster's own mode in 3D opens them all, as its navmesh has no doors yet.

## Walking inside

"Walk inside" in 3D is the museum as someone in the game sees it.

1. **You are an R15**, with the 15 parts and joints of Roblox's, 4.5 studs up to the eye (`avatar.mjs`). It breathes, walks, falls and lands. From above, with the ball monster on, it is the player you send about. V shows you yourself, which the game does not do: it is first person only.
2. **You move as a Humanoid does** (`walker.mjs`): 16 studs a second and no running, jumps 7.2 studs high, steps up 2 studs. Walls, locked doors and standing lamps stop you a stud away; you can stand on a prop you can jump onto.
3. **The mouse is taken to the middle**, hidden, with the game's reticle there. Esc gives it back and a click takes it again. It turns you as far as it does in Roblox, up to 80 degrees up and down.
4. **What you hold is in your hand.** 1 is the flashlight, 2 the flamethrower, 3 the map, the rest the keys of this museum; the same number again puts it away. A click or F switches the flashlight, which only shines while you hold it. Its numbers are `FlashlightConfig.lua`'s, and it lights what is under the reticle. The flashlight itself is a stand-in: the game's model is only in Studio.
5. **The arm is the game's.** `HoldPose.lua` works out hand, elbow and forearm, for `HeldItem` and `HeldView` in Roblox and for `avatar.mjs` here, by the numbers of `HoldConfig.lua`. Change either and both change.
6. **It is drawn as in a ViewportFrame:** last, by its own camera, so no wall cuts into it. With "Lighting" on it is lit as `ViewLight.lua` does it, by the four strongest lamps with no wall between.
7. **Check it:** `node check_walk.mjs` runs and jumps about in every room of four museums and goes through every doorway that isn't locked: never in a wall or a prop, never without a floor. It also checks the speeds and heights above, that the joints stay joined, that the hand reaches what it holds, and that the fire is one Roblox can make.

### The flamethrower
Its look and feel; what it does to the museum is under "What fire does". The flames themselves are still drawn through walls, but burn nothing behind them.
1. **Hold the left button to fire.** It never runs out.
   - It catches with a bang: a flash and a ball of fire, the tool kicks up, your view widens for a moment, and its light flares and settles. Pressed again and again, a bang never grows past one.
   - The stream surges and weaves a few times a second. It is white-hot at the nozzle, red and sooty at its end, with flames drawn out along their way and sparks that drop.
   - Its light flickers and wanders, so that shadows dance (in Studio; the viewer's fire casts none), and the edges of your view glow.
   - Let go and there is one last lick at the nozzle. The sparks linger; the nozzle, which has heated up, cools with a wisp of smoke.
2. **One set of numbers.** `FlameConfig.lua` has every layer of the fire, its light and its feel, and `FlameFeel.lua` the maths. The game makes ParticleEmitters of it (`FlameEmitters.lua`); the viewer runs particles by the same rules (`flame.mjs`) and draws them (`flame_view.mjs`). Change either file and both change.
3. **Try numbers live.** The "Flamethrower" panel shows while you hold it: press Esc for the mouse, tick "Keep firing", move the sliders. They are kept in that browser only. "Copy changes" copies what differs, to put into `FlameConfig.lua`. In Studio the same sliders are under F4.
4. **Roblox draws a particle twice as wide as its Size**, so the viewer does too. The strength of its light on the walls (`FIRE_POWER` in `scene.js`) was measured in Studio.
5. **Its pictures are those every Roblox client has.** The viewer reads them from the Roblox Studio on this computer; without it, it draws a soft blob. None are kept in this repository.
6. **Its light keeps 1.5 studs off a wall,** measured straight from the nozzle to where it has wandered, so it never shines from inside one.

### What fire does
The game's own Luau runs in both: `BurnFeel.lua` (what burns) and `Scorch.lua` (the marks), with the numbers of `BurnConfig.lua`. In the game `FireService` and `ScorchService` run them; here `burning.mjs` does and `burn_view.mjs` draws them.
1. **A thing burns if the flame touches it with nothing solid between,** for long enough to catch: a painting 0.5 seconds, one of the Theater's cast 0.6, the ball monster 0.25. Out of the flame it burns on for 4 to 6 seconds, then goes out.
2. **Paintings char for good.** After 9 seconds alight the canvas has burnt away and only a black frame is left. It loses its worth as it burns, down to nothing, also once it is restored. One that is gone can't be taken down, and a key hidden behind it falls to the floor.
3. **The cast lose their costume** evenly over 13 seconds alight, down to the machine. Their costumes are smooth meshes made in code (`Shared/Machines/Skin.lua`; nothing is uploaded): fire chars them and eats ragged holes that glow at the edge. Beaks, shoes and the like only blacken. Where a device can't make such meshes, or with "Smooth skins" off, they are plain parts, and burn away in small scales (`Shell.lua`). Of the machine only the eyes glow: green when calm, red when it hunts, attacks or is stopped by fire, dark when off. `check_shells.mjs` holds that, and that nothing under the costume hangs loose. They never die: catching fire stops one for 3.5 seconds, then it goes on.
4. **The ball monster lets go and runs** from whoever burnt it, and leaves everyone be for 9 seconds or more.
5. **Spiders** in a flame die (rule of the swarm) and burn for 4 seconds; the 20 nearest are shown burning.
6. **Marks stay on walls, floors, stairs and ceilings all night,** the same for every player, also for one who joins later. A flame marks a few places in its cone; one within 1.5 studs of a mark darkens and grows that one instead. A mark is only as large as the flat surface round it, so it never hangs over an edge. Doors, glass, frames, eggs, the cast and all that moves keep none. 1,500 at most, then the oldest goes.
7. **Try it:** the panel "Fire" has its numbers, "Douse" and "Clean the marks". In Studio the same are under F4.
8. **Check it:** `node check_burn.mjs`. Anything new that can burn gets a line in `BurnConfig.Kinds` and `Fires`, and a check there.

### The Hatchery's eggs
The egg is a machine under flesh: eight staves the colour of skin under two dark red hoops, a green lamp showing through the seams, a cap of four petals each on its own cylinder, and inside a lift with a deck. Shut, the cap is sealed: the petals meet edge to edge and sit over the rim, cut to shape from blocks and wedges, two facets to a petal. `check_eggs.mjs` looks out from inside every way over the rim and fails if one meets no petal. Light shows only between the staves. Its shell is smooth meshes, as the cast's are, and so are the spiders' shell and legs; `check_shells.mjs` holds how many triangles each may have, and that a smooth egg's petals meet as well. It plays tapes, as the Theater's cast does. Its look is its own: no film's egg or creature is copied.
1. **An egg sleeps until someone is within 12 studs.** It waits a moment of its own (up to 1.4 seconds, so they go in a wave as you walk past), then bursts: a shiver, its four petals fly open, and its five spiders pour over the rim and down its sides, about 2.5 seconds from the first shiver to the last spider.
2. **Once.** Afterwards it is `empty`: open and dark, for the rest of the night.
3. **At the limit it still bursts.** No more than `Most` spiders (200) are alive in the museum. Room is made by taking away the furthest that are over 40 studs from everyone and in no room with a player; if too few are, that egg lets out fewer.
4. **Who counts:** whoever walks inside, the player with the ball monster on, and the players of a night that is being watched. In the game, every living player who isn't hidden, and the server decides: `HatchlingService` marks each egg that bursts with the server's time (attribute `Hatch`), and every client plays it from that, so all see the same. The monster doesn't wake them.
5. **One set of numbers, one machine.** `EggConfig.lua` has the numbers, `EggFeel.lua` when it plays which tape, `Machines/EggFigure.lua` the tapes and parts (written out of the teardown by `node tools/animatronic/export.mjs`; never edited by hand), `Machines/Machine.lua` and `Figure.lua` run and pose it, and `EggModel.lua` puts one where the generator laid it. The game builds the eggs shut (`Fittings`, tagged `Egg`, through `Machines/Body.lua`), and each client moves their parts (`EggController`, `Components/Egg`); the viewer runs the same files (`eggs.mjs`, drawn by `figure_view.mjs`). Change one and both change. `check_machines.mjs` needs the Luau machine to pose every figure as its teardown page does, through every tape.
6. **Try numbers live.** The "Hatchery eggs" panel shows in a museum that has eggs: sliders for when they burst and how they glow, kept in that browser only, with "Copy changes" for `EggConfig.lua`. In Studio the same sliders are under F4, with gizmos that start switched off; Range and Wave go to the server, the rest is your own screen. An attribute on one egg named as a slider changes that number for that egg only. How they are laid (how many, how big) is not on a slider: it changes the museum.
7. **Their light.** In the game the six eggs most open each light the room, and the ten biggest parts of an egg cast its shadow. In the viewer they light each other and a pool of light lies on the floor under each, which is close but not the same.
8. **You walk into an egg's body, not its petals,** in both: one block per egg, as wide as its foot (`Solid` in `EggConfig`) and as high as it stands. In the game it is a part of its own that never moves (`Collider`), so that the server and every client agree on what is solid; the parts a client moves only show. The ball monster goes round them.
9. **Sound** comes from each egg: `Egg.Burst` in `SoundConfig`, silent until a file is picked.

### The Hatchlings
Mechanical spiders, 1.1 to 1.4 studs across, five to every egg: eight legs, fangs, feelers, eight eye lamps and a ram in the tail. They come out as a swarm and hunt you through the whole museum, over floors, walls and ceilings. They take no lives: on your face they spin a web over it, and you shake them off or are stuck for a while (rule 13).
1. **Where they can go is worked out from the layout** (`Museum/CrawlMap.lua`): every floor, stair, wall and roof cut into patches of about a tile, joined along the surface, round corners, up from floor to wall to ceiling, and through doorways. A patch with something on it is left out (a painting, a window, a sign, a lamp, a speaker, a pilaster, a beam, a prop), or is narrower where the thing covers only its edge. In a room with eggs they go between them.
2. **They hunt whoever is nearest by way,** up to 150 studs of it. One route map is worked out for each player, about 3 times a second, and all spiders read it. Each likes floors, walls or ceilings best and keeps to its own lane, so they arrive from the sides and from above, not in a line. Few fit on one patch, so they spread.
3. **Pace:** 13 to 18 studs a second, each its own, in runs broken by split seconds of standing dead still. The further behind you one is, the faster and straighter it runs, up to 1.8 times (`CatchUp`), and it eases off as it nears: so running alone does not shake them. Without that their straying costs them half of their pace, and you lose them all in a few rooms.
4. **Within 13 studs they go round you:** circling on the floor and the walls, letting go of the ceiling beside you, and leaping at your face from 2 to 10 studs, from behind over your head, 0.8 seconds apart at the least, up to four in one struggle. They land on your face and stay until they are shaken off. On your own screen they crawl about right before your eyes (`HatchlingPose.Cover`); on others' they crawl round your head (`HatchlingPose.Round`).
5. **Hidden, or behind a shut door,** you are not hunted. They mill about the place for 6 seconds and then drift off; at a shut door they gather, and go round by another way if there is one. Only locked rooms (step 29) and the lift have doors.
6. **Fire kills them:** all in the flame within 28 studs, with nothing solid between. They curl up, fall off walls and ceilings, and are gone after 5 seconds. Those within 5 studs of the flame run from it.
7. **One copy.** `HatchlingConfig.lua` has the numbers, `SwarmMind.lua` what they do, in steps of 1/20 second with dice of their own, so it comes out the same at any frame rate or speed; `HatchlingPose.lua` how one stands and moves its legs, from `Machines/SpiderFigure.lua` (written out of the teardown). The viewer runs them (`hatchery.mjs`; `hatchlings.mjs` draws them).
8. **In the game** the server runs the swarm (`HatchlingService`) and makes no part for a spider. It sends each player where theirs are, ten times a second, in packets of 14 bytes a spider (`SwarmWire.lua`), about 19 KB a second for 200; a lost packet is put right by the next. Each client draws them from a pool of bodies (`HatchlingController`, `Components/Hatchling`): the 6 nearest whole (61 parts), the next 40 simply (19), the rest plainly (6), those over 28 studs off every other frame, and none the camera can't see.
9. **Try numbers live.** Its sliders, "Hatchlings", are under the eggs' in the viewer, and under F4 in Studio, with how many there are, what they do and what they cost, "Burst the nearest egg", "Burst all", "Kill the nearest one" and "Clear", and gizmos that start switched off.
10. **Sounds** come from the spiders: `Hatchling.Skitter` (from the three nearest places the swarm is at, louder the more there are), `Leap`, `Hold` and `Burn` in `SoundConfig`, silent until files are picked.
11. **Check it:** `node check_swarm.mjs` walks people through six museums: they stand, run, hide, burn them and shut doors, and every spider is looked at 20 times a second against rules 1 to 6, measured from the finished layout. `node check_wire.mjs` sends a full swarm with 1 packet in 10 lost and holds what a screen shows against where they really were. `node check_hatchlings.mjs` tests their poses and the viewer's Hatchery.
12. **Known:** with the viewer's finer roofs, a spider going from a wall's top onto a dome is for a moment over neither (1 to 4 looks in 300,000). A spider's legs may brush an egg's side.
13. **The web on your face** (`WebStruggle.lua` the rules, `WebVeil.lua` its threads; the viewer and the game run both). Every spider on your face spins: one alone would take 36 seconds to wrap you, four a quarter of that. A bar asks you to shake your head, left and right or up and down; the mark follows your view, and must go from one lit end to the other. Four shakes throw off the spider that has been on longest and tear 8% of the web, and then the other way is asked. A shake the wrong way, or a tremble, does not count. All off: the web comes away in 1.6 seconds and none leaps at you for 15. The web whole: you are **wrapped** for 6 seconds, unable to see, walk or fire while the monster can still find you, and then it falls off. No life is lost. In the game the server keeps the count and takes no more shakes than a head can make (`HatchlingService`); `FaceWebController` and `Components/FaceWeb` draw it. `node check_web.mjs` tests it: who never shakes is wrapped, who shakes twice a second gets free with web to spare. **Not the same:** in a night that is being watched the crew shake 2.5 times a second and are never held up if they are wrapped.
14. **The helmet you look out of** (`HelmetShape.lua` its form, `HelmetPaint.lua` its wear, `HelmetSway.lua` how it hangs behind your head, `HelmetReadout.lua` what its instruments say, `HelmetConfig.lua` the numbers; the viewer and the game run all five). It is not drawn on the screen: a glass sphere half a stud from your eye, in a worn metal frame with padding, on a neck ring with bolts, lit by the room. Its thick glass bends the room towards its edge. The web is spun on it, each life you lose cracks it, and never in the middle. Two instruments stand on the ring: your heart with a seal for each life, and the compass with the room and what is restored. The red lamp warns only of what hunts you already, never of what still creeps up on you. Everything is worked out in code as the game starts; nothing is uploaded. In the game: `HelmetController`, `Components/Helmet` and `HelmetHud`; it needs "Allow Mesh / Image APIs" switched on for the published game, and without it there is no helmet and the old counter stays. Roblox's own glass does not show fire or the lettering of signs through the bent part near the edge; the viewer's does. Here: `createHelmet` in `first_person.mjs`, with its sliders under "Helmet"; what is restored is only counted in a night. `node check_helmet.mjs` tests its shape on eight shapes of screen, where the instruments and cracks are, its sway at 30 and 144 frames a second, and what it says.

### The Theater's cast
Three pneumatic stage-show figures on one stage, a dodo (10.5 studs tall), an owl usher (8.3) and a maestro (12), that play their show tapes, here and in the game. They perform, patrol the museum and attack (rule 9). Nobody walks into them, and the ball monster's map does not know them. Their other tapes (after hours, searching, roaming, running, stunned, and an attack from each behavior) and their damage can be played from the debug window in Studio and on their teardown page.
1. **The cast on every stage.** The generator stands them (`Museum/Cast.lua`, the layout's `cast`): each figure of `MascotConfig.Cast` on the top of every `stage` prop, so many studs to its own left of the middle and forward of it. The dodo stands in the middle, the owl usher 7.6 studs to its left, the maestro 8.6 to its right and 1.8 back (his bow and his baton reach further forward than the others). All look the way the stage's front looks; the stage is in the middle of the room, so you can walk right round them. **Their size:** 1.5 times what they are modelled at (`CAST_SIZE` in `machine.js`, for all three), so that each stands well over a 5-stud player and still fits, walking or running, through a doorway: 16 studs wide and 14 high under its sign. Only the elevator's door is too low for the dodo and the maestro (10.2). `check_mascot.mjs` tests both. Some corridors are only 8 studs wide in places: the dodo and the maestro only just pass there. Every Theater has a stage, so it has the cast too. The places are the teardown's own (`place` of each figure in `tools/animatronic`), and `check_mascot.mjs` needs the two to agree. In the viewer they go with "Example props".
2. **One machine, one kit, a tape to every behavior.** The figures and their tapes are the teardown's own (`tools/animatronic`). `machine.js` runs any figure from time on a tape alone; a figure is its cylinders (one a tape row, at most 20), its joints (at most 17), its legs and its tapes (`kin.js` the dodo's, `owl-kin.js`, `maestro-kin.js`). `rig.js` is the kit they are built with in metres from code (a joint with its crank and cylinder, the air dock, the pelvis and legs, the waist, the neck, the eyes), and `dodo.js`, `owl.js` and `maestro.js` add each one's own frame and costume. Every move has two positions. A tape has its own tempo and length and either loops or plays once and names the tape that follows: the show, after hours, search, roam, run and stunned, and an attack from each of those six (`ATTACK_OF`), played once from what the behavior was doing and back to it. Changing tape only changes which valves are open; the cylinders go on from where they are, so nothing is blended. The stage plays `show`; the show and after hours are 8 bars at 96 beats a minute for every figure (20 seconds a loop), so the cast keeps time. `mascot_view.mjs` draws them here at 1 stud to 0.187 m (0.28 over their size); the teardown page (`node ~/.claude/skills/teardown/sims/build.mjs tools/animatronic`, one figure at a time, the others under THE CAST or `#owl` and `#maestro`) takes the same figures apart, plays every tape, edits them cell by cell and copies one out as a Luau table. Change a file there and both change.
3. **What each one is.** The dodo is the star: jaw, crest, wings, tail and a foot tap; it attacks with the bow (from the show), bite and shake (after hours), peck (search), snap (roam), ram (run) and by lashing out (stunned). The owl usher watches: its head turns 49 degrees either way and a second cylinder under that takes it 140 further, right round behind; ear tufts, a beak, a wing, and an usher's torch on its left wing that tips up at the wrist; it attacks with the torch, with its head coming round, the stare, talons, a swoop and a screech. The maestro covers ground: a shoulder and an elbow to each arm, a wrist that flicks his baton, brows, a jaw, and a bow of 25 degrees; he attacks with the downbeat, fortissimo, the cue, a lunge, the crescendo and da capo.
4. **They perform for a camera within 140 studs** and stand at rest further off, so a museum seen from far above is not redrawn all the time; in the game also only while their stage is in view (camera culling, out to 400 studs). All three play `show` from the server's time, so every player sees the same bar. With "Lighting" on, they stand in their stage's spotlight.
5. **Their room.** A figure's `REACH` is as far as any part of it gets through the tapes it plays on its stage (`STAGE_CLIPS`: the show, the one for after hours, and the attack from each). `check_clipping.mjs` tests a box of that size where each figure stands, on every stage, against everything else and the roof. `check_mascot.mjs` builds each figure, plays those tapes a frame at a time, and needs it inside that reach, using nearly all of it, as tall at rest as it says, on the stage where it stands, and out of reach of the figures beside it.
6. **Their legs and their walking.** A hip and a knee cylinder a side: a valve swings the thigh forward 30 degrees, another folds the shank back 50, and a sprung ankle keeps the foot level. The foot that reaches furthest down is the planted one: it stays where it is on the floor and the figure moves over it, sinking and rising as it goes, so how far a tape walks comes out of its valve rows and its legs' lengths, and its feet cannot slide. The owl on its short legs roams at 1.94 studs a second and runs at 2.95; the dodo at 2.72 and 3.79; the maestro at 4.17 and 6.01. Balance and sway are not worked out. `check_mascot.mjs` needs of every tape: rows of one length; a loop that meets its own start, or a tape played once that ends with every valve shut and names a tape to follow; a planted foot that does not slide and no foot through the floor; the built legs standing where the sums say; a walk that goes forward and a run faster than the roam; an attack from every behavior, no two the same, each played once on the spot and back to its behavior; and the show and after hours one length for the whole cast.
7. **Their damage.** Five stages each (a figure's `DAMAGE`), down to the dodo's beak, the owl's beak, eyes and torch, and the maestro's moustache and gloves. A stage's pieces of costume are thrown off and fall, and the frame, cylinders and valves under them show. Fire is what does it ("What fire does"), and it changes what a figure looks like and nothing else: its tapes are the same at every stage. `check_mascot.mjs` needs a piece to come off at every stage.
8. **In the game** each is about 150 plain parts built by code from its figure file (`Machines/DodoFigure.lua`, `OwlFigure.lua`, `MaestroFigure.lua`, written out of the teardown by `node tools/animatronic/export.mjs`): plainer than the page's models, and nothing is uploaded. The builder leaves an invisible part tagged `Mascot` where each stands (`Fittings`), and each client builds and moves the figure on it (`MascotController`, `Components/Mascot`, through `Machines/Machine`, `Figure` and `Body`). "Stage cast" under F4 has how far off they perform, a damage stage (pieces of costume are hidden, not thrown), a button for every behavior's tape and one for its attack; all on your own screen. This viewer still draws the teardown's detailed models, at the generator's places.
9. **What they do** (`CastMind.lua`, numbers in `MascotConfig.Mind`; the game's `CastService` and the viewer's `cast.mjs` run it):
   - **Off** until somebody comes within 34 studs of their marks, and off again 8 seconds after everyone has left.
   - **Performing** while somebody is there.
   - **Patrolling:** from 3 minutes into the night, and only once somebody has seen them perform, one at a time steps off the stage and goes from room to room for 2.5 minutes, with 90 seconds between one coming back and the next.
   - **Attacking:** it runs at whoever it sees (70 studs, 65 degrees to either side) at 11 studs a second, against a player's 16, and stops to strike from 5.5 studs. A hit takes 35 of 100 health and throws them back. It gives up after 5 seconds without seeing them; somebody hidden is not seen.
   - They never go into the elevator.
10. **Where they can walk** (`Museum/WalkMap.lua`): the floors and stairs of the crawl map, linked only where a body 3.8 studs wide and 8 high gets through past walls, posts, props, lamps, paintings and eggs. Doorways count as open; a shut door stops them. **A new prop or a new kind of room must leave them a way:** `node check_cast.mjs` needs every room but the Elevator to be reachable from the stage, and follows them about to see that they go through nothing.
11. **In the 3D view** they come for you when you walk inside. "Stage cast" has a button for each behavior and their numbers. The post each is docked to stays on its mark.

### The Hatchery's spider and its egg, as machines
The designs of the Hatchery's egg and Hatchling, taken apart: a mechanical spider about a stud across and the riveted egg its brood comes out of, on their own teardown page (`cd tools/animatronic && node ~/.claude/skills/teardown/sims/build.mjs hatchery`, `#egg` for the egg). The game and this viewer run plain copies of both, written out of these files (`node tools/animatronic/export.mjs`; `plain.html` on the viewer's server shows a copy). They are not part of the Theater's cast.
1. **Same machine, same kit.** `machine.js` runs both from their tapes and `rig.js` builds both; `hatchery/spider-kin.js` and `egg-kin.js` are the machines, `spider.js` and `egg.js` the models. The machine learnt four things for them: a figure on many feet (the feet that are down carry the body, so it goes where its legs take it), several cylinders on one valve, a cylinder with a spring for its way back, and a leap (a ram's work becomes speed; then it is a thrown thing).
2. **The spider's one idea: air opens a leg and a spring curls it.** So with every valve shut it is clenched: that is how it lies in its egg, how it holds on to what it has leapt at, and how it lies dead. Eight legs in two sets of four; each leg has a cylinder to open it (all eight on one valve) and one to lift it (four to a valve), and its knee folds by a tie rod as the leg closes. The two legs of a set on one side hang from a bar on two parallel links, so one cylinder rows both forward without turning them. Fangs, feelers, eight eye lamps and a ram in its tail: 11 valves, 9 joints, 26 cylinders.
3. **Its tapes:** idle, roam (0.95 studs a second), run (1.4), hatch, dead, and an attack from idle, roam and run. **The attack is a leap at a face:** it drops onto its belly with every leg raised, the tail ram throws it (177 N over 38 mm into 300 g: 5.8 m/s at most), its legs are spread on the way up, and at the top, 4.3 studs on and 4.5 up with its nose 80 degrees up, its valves shut and its legs close round what is there. It holds for a second, opens, drops and lands on its feet. The game aims each leap (`createPlayer().aim`); one too far falls short.
4. **Dead** is its last kick turning it over: it ends on its back on the floor with every valve shut and its legs curled in, and stays.
5. **The egg** is the size of the game's (a foot 2.3 studs across, 3 studs tall): eight dark staves under two brass hoops with a green lamp showing through the seams, and a cap of four plates, each on its own cylinder, that open 90 degrees to 3.74 studs across, inside a 4-stud tile at the largest size the game lays one. Inside, a lift holds three spiders curled on a deck under the rim. Its look is its own: no film's egg or creature is copied.
6. **Its tapes:** sealed, open (a shiver, then the petals one after another over 3 seconds), gapes, hatch, empty and close. **Hatching:** the lift brings the deck up to the rim (2.3 studs), and an air coupler wakes each spider in turn, 2.75 seconds apart. A woken spider plays its own hatch tape: it unfolds, shakes its legs out, drops low and springs out over the petals, lands about 4 studs from the egg's middle and walks off.
7. **Checked** by `check_hatchery.mjs` (in `check_all.mjs`): every tape's rows and loops; each foot the model draws is where the machine's sums put it; every leap takes hold at the face, shut, for over half a second and ends on its feet; dead ends on its back with its legs in; the hatch starts on the deck, clears the open petals and ends on the floor; the lift is up from before the first spider wakes until the last has sprung; and the curled brood fits inside the staves, under the petals and clear of each other.

## The other level: the ball monster's proving grounds

Not generated: it is the game's own test level, the same every time. Choose it at the top left of the viewer.
1. **The game's code is the only source.** `node build_proving_grounds.mjs` replays the 22 steps in `src/ServerStorage/ProvingGroundsArena`, and the climb route builder, into `proving_grounds.json`. Never edit that file by hand; run the builder again when the steps or `NavCrawlerConfig` change.
2. **Every number shown is from `NavCrawlerConfig`**: ranges, speeds, waits. None is typed into the viewer.
3. **The monster is the game's own code, running.** The viewer reads its Luau files (`FILES` in `monster.mjs`) and runs them: the server's brain and behaviors, and the client's limbs and cracks. Never rewrite any of it in JavaScript.
4. **Each behavior shows its reach at the station chosen**, and what to look for (`BEHAVIORS` in `proving_rules.mjs`). Hunt draws what it senses and remembers instead. The four cage behaviors only work at station 0.
5. **Something new in this level** goes into the game's steps first. Then `node check_proving_grounds.mjs` must show no station's parts in another's, and the ball standing clear on its pad with room over its head.

6. **Three cabinets to hide in, for Hunt only** (`cabinetsOf` in `proving_rules.mjs`). They aren't in the game's level. Each stands flat against a wall at least 24 studs long, one to a station, 12 studs or more from any pad, 6 from any other part, with floor in front for the ball. Every wall is covered in climb routes, so a cabinet goes where it closes the fewest, and never closes a hand-made one.

### How the monster hunts
After Alien: Isolation. The code is in `src/ServerStorage/Components/`: `NavHunt`, `HuntSenses`, `HuntSearch`, `HuntDirector`, `TerrorDirector` with one file for each scare in `Scares/`, `MoveDeck`, `HuntHabits`, `NavFeeler`, `NavSnatch`, `NavHaul`, `NavCeiling`, `CeilingWay` and `LooseWay`. It is one monster: all of these are its moves, and it picks among them. Every number is in `src/ReplicatedStorage/Shared/HuntConfig.lua`.
1. **A monster and its directors.** `HuntDirector` always knows where players are, but only sets the pace: it says when to hunt, when to go away, and when it is the turn of another director. `TerrorDirector` is the first of those (see "Terror"). The monster itself knows what it senses, plus the director's vague hints (at least 12 studs off).
2. **It sees at once.** A player in any of its three cones, with nothing in between, is seen that moment and attacked, whatever it is doing: standing, patrolling, resting or lying in wait. Close is 8 studs all round, Normal 60 studs ahead (70° wide, 45° high), Edge 25 studs to the sides (150° by 70°). They tilt with its look: up or down at what it attends to, slowly up and down as it stands, and down while it climbs. So being well above or below its gaze, behind it or behind something hides you. A flashlight is seen 1.5 times as far. It thinks 10 times a second, so "at once" is within 0.2 seconds. Hearing still fills up and fades: steps carry up to 35 studs, half as far through a wall; standing still is silent. Touch is certain at once.
3. **It attacks only when sight or touch is certain.** A noise makes it come and search.
4. **The first job that applies wins:** grab, leave when told, get ahead of them ("Flank"), chase, check a hiding spot, search, terror, go away, follow a hint, patrol.
5. **A search** is 6 to 9 spots in passes of 45, 32 and 20 studs. Round a director's hint, which is only a rough idea, it is 10 to 15 spots within 124, 88 and 55 studs (`HintArea`). At some spots it only looks; once in a search it may feel round a corner with an arm. Parts tagged `HuntIgnore` are left out.
6. **It always lets up.** After 8 seconds at full menace, 3 scares, or a finished patrol it is told to go at least 80 studs away, and it goes within 45 seconds. For its first 8 seconds of leaving it ignores whom it sees, so that it does get away, unless they come within 8 studs. After that it attacks on sight again, resting or not. A loud noise brings it back too. It waits for you to calm down at most 15 seconds past its break, so standing near it unseen can't keep it there.
7. **It learns from what players do, or in time, never from a death:** to check cabinets, double back, cut you off and lie in ambush. It picks up their habits too: see "One list of moves".
8. **It turns off or stops only on open floor,** 7 studs past the foot of a climb, never on top of a wall. It never takes a straight line through walls: with no path, it does something else.

#### One list of moves
Every move it picks at random is one line in `src/ReplicatedStorage/Shared/HuntMoves.lua`: its name, its words, on or off, how likely (`Share`), from what strength (`From`), how long it rests (`Rest`), and which habit changes it (`Learn`). `MoveDeck.lua` picks. Whether there is room for a move is up to the code that makes it. The simulator's "Its moves" is made from this list, so a new line shows up there by itself.
1. **Never the same twice.** Scares and surprises never come twice running if there is another. After one its share drops to a quarter and grows back over 3 minutes; one it hasn't used yet that night counts 1.5 times.
2. **It learns habits** (`HuntHabits.lua`), for the whole crew and one night long. Each fades by half every 4 minutes, so changing your ways pays off:
   - They hide: it checks cabinets up to 3 times as often.
   - Their way out: where it loses people twice or more, it cuts them off and lies in ambush by preference.
   - They look up: it waits on, climbs to and follows along ceilings down to 0.3 times as often.
3. **A new move:** a line in the list, and `deck:Pick` or `deck:May` where it is made.
4. **A new scare:** a line in the list, one file in `ServerStorage/Components/Scares/` (what it has to offer is at the top of `Show.lua`), its name in `FILES` in `monster.mjs`, words for its phases in `hunt_words.mjs`, and a check. It must follow the rules under "Terror": out of the next room, never an attack, gone when looked at.
5. **Check:** `check_night.mjs` ("the list of moves") fails if a move that is off, too early or resting happens, if shares don't come out as set, or if a scare comes twice running.

#### Fierce and wild rooms
1. **Groups of about 4 neighbouring rooms** are calm, fierce or wild. Where the crew starts is always calm, the group furthest from it fierce, the next wild.
2. **While it is in one** its numbers change (`HuntTempers.lua`): Fierce sees and hears further, is faster and stays on people longer; Wild darts, stops dead, fakes and strays far more. When it leaves they go back.
3. **On the map** they are hatched. `placeOf` in `night.mjs` makes the groups; in Roblox the game would have to say which room it is in.

#### How it chases and grabs
A ball has no front, so any side can lead, but it is heavy. All of these are in `HuntConfig`:
1. **Rushes and slow spells by turns:** 26 studs a second for 1 to 2 seconds, then 12 for 0.5 to 1. The player walks at 16. Calm rushes at 22, Relentless at 30. A chase starts with a rush straight at them.
   - **It has momentum** (`_carry` in `NavCrawler.lua`). The navmesh path is where it wants to be; the ball has a speed of its own that can only change so fast: `RushAccel` for speeding up and braking, `RushTurn` for turning. Walking, it stays on its path. Rushing, it is clumsy: it runs on 12 studs or more when they jump aside or behind it, swings up to about 11 studs wide of a sharp turn into another room, and wobbles back to its path. Lower `RushAccel` and `RushTurn` make it clumsier still. Below about 20 and 10 it runs so far past that it loses sight of them.
   - **It is calculated, not physics:** nothing collides, so what it runs into throws it back at half the speed and it slides along. Past a doorway with a wall in between for 0.3 seconds, it finds a new path from where it is. At an edge it catches itself, and on walls and ceilings it clings to its path.
2. **It darts aside** 35 to 70 degrees off the straight way, now and then back. Only over open floor with room for its whole body all the way; without that it comes straight.
3. **It skids to a stop** for 0.9 to 1.2 seconds, never twice within 3, then rushes again.
4. **Behind someone who runs** it does neither: it only weaves a little. And not for long: see "Seen coming".
5. **It goes over a wall or ceiling** when a climb route starts within 20 studs, passes within 12 studs of them and is at most 1.6 times as long. Once every 8 seconds at most. The museum has no climb routes yet.
6. **It grabs without stopping,** from 24 studs (`GrabFrom`); the arm still gets them up to 34 studs off (`SnatchReach`). Its limbs rear for 0.25 seconds first, always; then one arm flies at the chest, and once that holds, the rest follow. A miss costs it 1.2 seconds.
7. **Its arms never go through anything.** An arm that shoots, holds or falls goes over steps and ledges and round corners, and grows by the length of the detour (`_keepOut` in the viewer's copy of `TentacleBall.lua`). It is measured out from the line between the ball's middle and the player, which is always clear when it fires. `check_hunt.mjs` and `check_museum.mjs` fail if an arm is more than 0.3 studs into something.
8. **It moves with all its limbs** (`TentacleBall.lua`). About 16 walk as legs (`Legs`; the other behaviors keep 8). Limbs in front grab the floor or wall ahead and haul it along. The rest row, in waves from front to back, one side and then the other, faster and wider with its speed. `check_hunt.mjs` wants at least 12 legs and 4 hauling at a rush.
9. **One warning in four is a fake,** never two running.
10. **It stays fair:** out of its sight it knows only where it last saw them, and turning right round as the arm flies makes it miss. `check_hunt.mjs` fails if fewer than 1 in 5 who run for a corner get away, or more than 4 in 5.

#### Seen coming
Players see in first person, so what is behind them can't be seen or judged. All of these are in `HuntConfig`, under "Seen coming":
1. **It grabs only from in front of them:** within the 110 degrees they see (`GrabFront`), and not from steeply overhead. A dangling limb too.
2. **It may be right behind them for 1.5 to 3.5 seconds,** at random. Then it does one of these, never the same twice running unless there is no room for another:
   - **Pass:** it runs past them on one side, at 32 studs a second, and turns on them from the front. Needs open floor beside and ahead of them.
   - **Around:** it leaves, takes another way to a spot 32 to 60 studs ahead of them, and waits there 2 to 4 seconds.
   - **Pause:** it stops dead for 1.2 to 2.2 seconds and lets them run.
3. **It goes round someone who stands still,** to 13 studs in front of them.
4. **Standing still with your back to it is no way out.** After 4 seconds it grabs from the side too. After 8, or as soon as it is right on top of them in a corner, or just after it pulled them out of a cabinet, from any side.
5. **Of the director's hints** it gets the one most in front of the player.
6. **Checks:** `check_hunt.mjs` ("seen coming: …") fails if it grabs from behind, stays behind for 6 seconds, or never gets someone in a corner or a cabinet.

#### Hauling itself along walls
1. **When:** at least 36 studs of straight, level way ahead, at most every 6 to 12 seconds, and never within 34 studs of a player it is after. **Only where a player can see it:** a clear line to someone within 90 studs (`ShowRange`). Never while it only scares, as it would be too easy to follow.
2. **How:** it stops, shoots its arms at walls on both sides up to 48 studs ahead, and hauls itself along: about 36 studs a second in a chase, 24 otherwise. It shoots again while 26 studs of the straight are left, at most 5 times.
3. **It lets go 14 studs before the straight ends,** and an arm needs a clear line to its spot. With no wall in reach it walks on.

#### On ceilings
1. **Up:** where it stands under a ceiling at most 44 studs high that goes on for 20 studs or more, with room for its whole body all the way up. It stops, grapples the ceiling and hauls itself up. It stays 9 to 20 seconds, then 12 to 28 on the floor. **Only where a player can see it,** as with hauling. The one exception is climbing up to lie in wait (see "Terror"), which nobody may see.
2. **Along:** it goes the way it would walk, lifted up to the ceiling (`CeilingWay`), and patrols, searches and hunts as on the floor. In Roblox that way comes from the navmesh, so ceilings need no links of their own.
3. **At a doorway** it climbs down the wall, goes under the header and up again. A ledge too narrow for its body counts as part of the wall. On slopes and domes it hangs a little lower.
4. **Glass doesn't hold it.** It never goes up under a glass roof, nor along one.
5. **What hangs is no obstacle:** it passes through lamps, cords and hanging models. Anything new that hangs needs `hanging: true` in `museumLevel`; in Roblox, tag its folder or model `Hanging`. Walls, headers and roofs always stop it.
6. **Down:** it lets go only where its whole fall and its landing are clear. It lands, gathers itself for 0.35 seconds and carries on.
7. **Dangling:** 7 times in 10 that it rests on patrol or is about to drop with nothing going on, 14 to 30 studs up, it lets 4 to 6 limbs hang to 1 to 3 studs over the floor for 9 to 20 seconds. **It then waits for a touch, and leaves be whom it only sees.** Whoever comes within 3.5 studs of a tip is grabbed with no warning. A loud noise makes it pull them in and go to look. This is the one exception to "it sees at once".
8. **Checks:** `check_hunt.mjs` ("ceilings: …") and `check_museum.mjs` fail if its body is more than 1 stud into a wall, header or roof. `check_night.mjs` ("showing off") fails if it hauls or climbs with nobody there to see it.

#### Always on the move
1. **It remembers what it has looked at** (`HuntSearch.Look`): the squares of 10 studs that its eyes pass over, up to 45 studs ahead, as far as the first wall. For 60 seconds (`LookAgain`) it doesn't search or patrol there again. A noise, or losing someone, makes it forget what it saw round there.
2. **It stands only while there is something in sight that it hasn't looked at,** 1.4 seconds at most on patrol. It turns once round to those places, never back and forth, and goes on. An empty room gets one look.
3. **Patrol:** the nearest places it hasn't seen, within 45 studs of where it came in, then further and further away. It checks that there is a way before it picks a place.
4. **Sent away, it keeps going somewhere else:** from one part of the museum to another, at least 80 studs from everyone where there is such a place, by ways that keep 45 studs from them. Further than 150 studs off (`AwayFar`) it comes back nearer, so that in a big museum it is still about. It doesn't dangle there, as nobody would walk into it. It still stands still to lie in wait, to hang from a ceiling while it hunts, to feel with an arm and to grab. If every place left is too far off as well, it takes one of those: it never stands about for want of one. Every 6 to 12 seconds it looks over its shoulder, so following it is no safe trick.
5. **Check:** `check_night.mjs` ("keeps moving") fails if it is still more than a third of the time, stands longer than 30 seconds, is idle for 8 when it was sent away, or looks back and forth.

#### Terror
Behaviors that only scare: it never chases or grabs during them. `TerrorDirector.lua` picks whom, where and when; numbers under "Terror" in `HuntConfig`, sliders under "Terror: only to scare".
1. **Terror first.** After the quiet start it does nothing else for 3 minutes (`TerrorFirst`, "Then only terror" under pacing), whatever players do. Then it hunts, and does this only while it is away: often at first, less as the night builds up to its full strength.
2. **Whom:** someone whose menace is below 60, rather one who stands still, never one in a hiding place.
3. **Show:** it stands in the next room, 24 to 70 studs off, where they can see it through a doorway, best 45 degrees to the side of where they look. It stares at them for 6 to 11 seconds. If they never look, or walk off, it tries another spot, 3 more at most.
4. **Haunt:** it paces about in the next room for 7 to 14 seconds, out of their sight and at most 55 studs off, so that the lights flicker where they are. It often gets spotted on its way there.
5. **It scurries off** at 34 studs a second, to a place out of their sight (see 14), once they have looked its way for 0.2 seconds (within 35 degrees of straight ahead, nothing in between) or come within 18 studs.
6. **It sneaks there:** by a way that keeps 18 studs from everyone, and the lights stay steady round it until it is in place (`HuntQuiet` on the ball). The game's `LightingController` has to heed that when this is taken over.
7. **What is the next room:** there is wall between them 18 studs up (`TerrorLintel`), over the 16-stud doorways. It needs no list of rooms, so it works the same in Roblox. For Haunt it is also at most 100 studs to walk.
8. **Check:** `check_night.mjs` ("terror") fails if it attacks anyone meanwhile or in those first minutes, shows itself too seldom, or stands in their own room more than 3 times in 10 (they may walk in just then).
9. **If nobody got scared,** because someone came into its sight on the way or there was no moment for it, it tries again after a third of the usual pause (`TerrorVain`). A dart or a limb that waited in vain makes way for another scare.
10. **Scares put off its return once, not for ever:** by 18 seconds at most past the time it would have come back (`TerrorApartMin`). It doesn't start one with someone who has followed it and is looking at it.
11. **Whoever comes into its sight makes it scurry away** (`Startle`), all the time it is only out to scare: the first minutes, and any scare later on. Whoever comes after it in the open sets it off too, even from behind it. The exception is the one it is showing itself to: it stands there until they look its way or come within 18 studs. It has no targets then, hears no noises, checks no hiding places and lies in no ambush.
12. **Its colour tells:** purple while it is only out to scare, red while it hunts (pale red while it keeps away in between), on the map and in 3D, its sight too. The ball carries `HuntTerror` for that; in Roblox, `TentacleBall` still has to use it.
13. **Check:** `check_night.mjs` ("whoever comes into its sight") fails if it does anything of hunting meanwhile, keeps someone in its sight for more than half a second, or isn't further from them after it 3 times in 4.
14. **Chased, it runs until they lose sight of it.** It picks a place in another room, best 130 studs from everyone, whose way nobody can cut off (they are about half as fast), and picks the next one 24 studs before it gets there. It calms down only once nobody has seen it for a second and nobody is within 45 studs, or after 25 seconds. If every way is cut off it takes the best place all the same.
15. **Lurk:** it lies in wait. It climbs out of sight to the ceiling of the next room, 16 to 44 studs up, best one ahead of them where nobody has been yet. The lights stay steady round it. It waits 25 to 45 seconds, and gives up once everyone is more than 130 studs off. With no ceiling to hold it, it does another scare.
16. **Someone comes in under it,** within 24 studs. If they don't look its way, the lights flicker for 0.7 seconds, and then 7 times in 10 it drops and hunts them (`LurkAttack`); otherwise it scurries off. In the first minutes, when it only scares, it never attacks.
17. **If they are that close and look its way, it always scurries off, at once:** half the time along the ceiling (`LurkCling`), half the time it drops first. Where the ceiling ends it drops as well. Looking its way is within 35 degrees to either side, and no steeper than 42 degrees over them: above that it is over their head.
18. **Checks:** `check_night.mjs` ("lose sight of it") has a player run after it all the time: it fails if they are within 10 studs more than a tenth of the time, or see it for 7 seconds at a time on average. "Ceiling next door" fails if the lights give it away, if it attacks in the first minutes, or if it never does one of the things in 16 and 17.
19. **Dart:** it waits beside a doorway, out of their sight, 16 seconds at most (at 8 the player hardly ever looked in time). When they look that way it shoots across the opening and is gone. Rule: both ends out of their sight, the middle in plain sight, 24 to 70 studs off, a clear floor for its body all along.
20. **Limb round the door frame** (`Feel`): it stays beside the doorway, out of sight, and once they could see it one limb comes round the frame, 5.5 to 11 studs up, feels about for about 4 seconds and slips back. Fast, if they look at it for a second or come within 12 studs. Rule: every part of the limb is clear of walls, frames, signs and props (0.35 studs round it), it reaches 2.6 studs past the frame's corner, and it never grabs. The ball doesn't move meanwhile.
21. **Follow:** it climbs up out of sight and follows them from room to room along the ceiling, about 22 studs behind their back, 40 seconds at most. If they turn to it, it stops dead for up to 3 seconds; if they keep looking or come nearer, it scurries off. If they stand about, it creeps closer. Where the ceiling ends, so does it; only if it ends short of someone who stands about does it wait there first, up to 10 seconds (`FollowWait`). The lights stay steady: looking up is the only way to know.
22. **Check:** `check_night.mjs` ("new scares") plays each alone and fails if it attacks, leaves the floor plan, shows itself for too long, puts a limb through anything, or comes too near.

#### Never the shortest line
1. **Pathfinding still finds the way; `LooseWay` then loosens it.** It drifts up to 9 studs to either side, going over about every 26 studs, wobbles up to 5 more three times as quickly, and swings about 9 studs to the outside of a right-angled corner, now more and now less.
2. **Only where its body fits:** every 2 studs of the bent way must have floor at the same height and room for its body and 0.3 studs more. In doorways and on stairs it keeps to the way it was given.
3. **It isn't jitter:** the drift comes from the place and slowly changes over time, so a way asked for again on the run goes on smoothly, and the same room is crossed another way a minute later.
4. **In a chase it strays 75% as much, and not at all for the last 40 studs** (`RushStraight`): coming at an angle, its arms got nearly everyone who turned round in time. On ceilings it does the same as on the floor.
5. **In Roblox** it works on `PathfindingService`'s waypoints, with the same rays and overlap checks. Numbers: `StrayOff`, `StrayLength`, `StrayWobble`, `StrayTime`, `CornerOff`, `RushStray` in `HuntConfig`; sliders under "How it walks".
6. **Check:** `check_night.mjs` ("seldom walks a straight line"), and `check_museum.mjs` for walls.

#### Lights near it
1. **Every lamp within 90 studs of the ball flickers,** harder the nearer it is, walls or not, so it warns of what is next door. Past that it burns as before at once. This is for the museum's room lights, spotlights and floodlights, and the lab's light strips. Lit door signs stay steady.
2. **The maths and numbers are the game's own:** `LightFlicker` and `LightingConfig` (`BallRange`, `BallFlicker`), but for the range: 35 in the game, 90 in the viewer's copy. The viewer only asks them for each lamp (`lampAt` in `monster.mjs`).
3. **In Roblox** `LightingController` already does this, but only for lamps tagged `FlickerLight`. A new kind of lamp needs that tag. Those lamps also buzz faintly all the time, which the viewer leaves out.

**Never straight at them**
1. **From afar it picks how to come:** seeing someone more than 24 studs off, it goes at them 1 time in 6, darts aside first 3 in 6, or goes off to come from ahead of them 2 in 6, if there is such a way.
2. **It weaves behind a runner** too, by about half of a full dart.
3. **To a hint it takes another way** than the shortest 3 times in 4, when there is one of at most 2.2 times the length.
4. **It judges steps by ear only roughly:** off by up to 3 tenths of how far away they were. A loud noise it knows exactly.
5. **Hints are vaguer:** 20 to 45 studs from someone.
6. **On the ceiling it doesn't trail anyone for long either:** it drops, and then does something else.

### The monster in a museum
"Ball monster" in the museum's 3D view lets Hunt and a player into the level that is open, and into every new one made. It works from the layout alone (`museum.mjs`), so nothing is set by hand:
1. **What is solid:** floors at their heights, stairs, walls, the tops of doorways, props and standing lamps. A new kind of thing that stands on the floor needs a line in `museumLevel`. Ceilings and what hangs from them are in it too, marked `overhead`, so the floor's navmesh leaves them out. Trim is left out.
2. **Doorways are open.** At two tiles, with a post at each side, 7 studs are left. That is exactly what the ball asks for (3 of body and 0.5 to spare, each way), so no doorway may be narrower.
3. **Where they start:** the player in the Lobby, the monster in the room nearest to 120 studs away. Each stands nearest its room's middle where the ball has 0.8 studs to spare all round.
4. **Hiding places** are the museum's own cabinets, lockers and stalls.
5. **It has no climb links yet,** so it doesn't climb over walls in a chase. Ceilings need none: see "On ceilings".
6. **Check it:** `node check_museum.mjs` makes 12 museums, with stairs (about a minute). In each, both must be able to walk to every room and every hiding place, and three minutes of hunting must take nobody through a wall or leave the ball stuck. Then it grabs someone on the stairs, from below and from above.

### Keeping it fast
1. **A limb that only rows is worked out every second step,** taking turns, and is carried along with the body in between. Limbs that walk, grab, haul or dangle are worked out every step.
2. **The limbs' own maths is lighter** (`src/ReplicatedStorage/Verlet/`: `DistanceField` and `SpatialHash`). Same results, less work.
3. **A new move borrows limbs it has;** it adds none.
4. **A step in the biggest museum should stay near 3 ms,** and a whole frame under 16 ms.

### Developing the monster here
1. **Change the game's own file** in `src/`, then press "Load it again". The side panel shows the line of any mistake. Rojo brings the same file to Studio.
2. **A new behavior** is a new Luau file beside `NavCrawler`, added to its list, to `FILES` in `monster.mjs`, and to `BEHAVIORS`.
3. **Check it:** `node check_night.mjs` and `node check_museum.mjs` for Hunt; `node check_monster.mjs` runs every behavior and expects its phases in turn; `node check_hunt.mjs` plays each sense, chase, grab, search and hiding scene. A new behavior gets a line in `RUNS`. Then playtest it in Studio.
4. **How it builds up** over a night is in `HuntPacing.lua` (the simulator's balanced rules start from it, and Chapter 1 goes by it) and `HuntPace.lua` (what that does to it; used by both).

**What is only a stand-in**, so check it in Studio before trusting it:
- Limb, head and player shapes, and the meat colour. The real meshes are only in Studio.
- Paths over the floor. In Roblox they come from the navmesh and navmesh links; the monster's code already asks `PathfindingService` for them, with a cost for each kind of link. Here a 1 stud grid (`nav.mjs`) answers instead, joined by the climb routes, and may choose another way. The grid doesn't go to Roblox. "Navmesh" draws it in both levels: green where the monster's middle can go, blue where only the player fits, red for a floor closed off from the rest, and yellow lines for climb links.
- Physics: the body follows its AlignPosition closely, and shards only fall and slide.
- Random numbers: a seed gives other ones than in Roblox, so cracks have other shapes.
- Left out: sounds, camera shake, sirens and the lab's colour grade. The lab's lights do go red.

What the check says of the level as it is: see "Ball monster proving grounds" in [SUGGESTIONS.md](SUGGESTIONS.md).

## In Roblox
Chapter 1 makes a new museum as each server starts: `LevelConfig` with `Builder = "Generated"`, `Rooms` and `Seed` (0: another each time). To look at one in Studio without playing: `require(game.ServerStorage.Source.Museum.Level).Build(0, 15, true)` in the command bar, or the debug window's "Grid level" while playing.
1. **The same museum:** `node check_port.mjs` prints what the browser makes, `Fingerprint.lua` what Studio makes; every part of every line must be the same.
2. **A Model for each room,** tagged so that the game's own systems find it: lamps (`LightFixture`, `FlickerLight`), windows and glass roofs (`StormWindow`), cabinets (`HidingSpot`), paintings (`Carryable`), the Hatchery's eggs (`Egg`), locked doors, key alcoves, speakers and the lift.
3. **Lamps are steady** (`FlickerStyle` "Steady") until the monster is within 90 studs, and stay so while it stalks someone (`HuntQuiet`).
4. **The monster** (`HuntService`) comes in after the quiet start, in a room 80 to 200 studs from everyone if there is one, from where it can walk to the Lobby. It gets stronger as `HuntPacing` says. After it caught someone it stays away for the breather.
5. **Simpler than in the viewer,** to stay near 20,000 parts for 30 rooms (a Hatchery adds up to 1,200, eight an egg): round roofs in fewer, larger facets; plainer frames and trim; no trim outdoors; one cornice step in corridors; roofs with only their inside finish; Roblox's own materials, tinted.
6. **Paintings without an image on Roblox** hang as a framed blank canvas. Nothing is uploaded by itself. One that Roblox refuses to show ("not approved") has its id cleared in `new_art()` of `tools/art-review/server.py`, so it hangs blank too.
7. **No light switches,** so rooms are always lit.
8. **The place's `AuthorityMode` must be Server** for hiding and carrying. Rojo can't set it; it is saved with the place. In that mode a text in an attribute may be 50 bytes at most, or the build fails: cut titles as `Dressing` does.
9. **Coming back** (`LivesService`): on bare floor with 4 by 4 studs clear and 6 high, near the middle of a room the player has been in: never a corridor, never the monster's room, and the elevator only if they know no other. `RoomService` says which room is where, by zones cut from the floors.
10. **Hatchlings** aren't built with the museum: the server only keeps count of where each is, and each client draws them ("The Hatchlings"). Every doorway's marker has its number (`Opening`), by which the swarm knows which are shut. The map of where they can crawl is made once the museum stands, a little each frame.
11. **The Map tool** (`MapService`, `MapController`): every character gets a Map in the backpack. While it is in your hand the whole museum shows in the lower right corner, north (-Z) up, with an arrow where you are that points where you look, and a dot for every other player who is in. One tool is in the hand at a time, so the map puts the flashlight away.
    - **The plan is the layout's own** (`MapPlan.lua`): every floor tile once, as room, corridor or stairs, cut where an angled wall cuts it; every wall, with the doorways left open; a tile of margin all round. `node check_map.mjs` tests exactly that in six museums, and that packing it for the way to the client moves nothing by more than 1/32 of a tile.
    - **Drawn once per museum** as one picture on each client (`MapPicture`, up to 4 pixels a tile). A published game needs "Enable Mesh / Image APIs" switched on in Experience Settings; without it the paper, the arrow and the dots still show.
    - **Where the others are:** a far player's character isn't streamed to you, so the server writes every living player's place 5 times a second (Player attribute `MapAt`), only while someone holds a map. Your own arrow follows your character and camera every frame.
    - **Numbers** in `MapConfig.lua`, with sliders under F4, "Map". A number attribute on your own Map named as a slider changes it for you only. Sounds `Map.Open` and `Map.Close` come from the map in the hand, silent until files are picked.
    - **Every room is named on it** (`MapPlan.Labels`), spelled as on the door signs, on one to three lines: as few as let it be at its largest (14 pixels), else as many as let it be largest, never under 7. A name larger than that lies wholly on its own room's floor, as near its middle as it fits, and no two lie over each other. The room you are in is in red. The viewer's flat map writes its names by the same rule. `check_map.mjs` tests it at four sizes.
    - **The viewer has the same map** ("Walk inside", the Map in the bar at the bottom): the game's own sheet, plan, picture and numbers (`MapModel`, `MapPlan`, `MapPicture`, `MapConfig`), shown by `map_view.mjs`. The dots are the simulated crew while a night plays. `check_map.mjs` tests the picture as well.
12. **What the camera can't see isn't moved** (`Components/ViewCull`, numbers in `CullConfig.lua`, F4 "Culling"). Roblox already doesn't draw it; this saves the scripts' share.
    - **Asked each frame:** eggs, Hatchlings, lamps, which lamps cast shadows, the ball monster's limbs, other players' arms. `ViewCull.Sees(place, radius, far)` is true inside the screen widened by 10 degrees, or within 10 studs of the camera.
    - **Only looks are skipped.** Clocks, sounds and what the server decides go on, so a thing is right the frame it is seen again. A lamp is asked about with its light's reach as radius; the ball monster's limbs are always moved within 60 studs, for their shadows.
    - **Nothing is left standing in view:** what moves (Hatchling, ball monster) is also asked about at the place its parts were last put.
    - **Not in the viewer,** which draws from its own eye: its camera has no screen, so `Sees` is always true there.
13. **A route for the client** (an arm's, the feeler's) goes on the ball's `ProbeRoute` holder through `RouteHolder.lua`, 8 points to a child. An instance holds about 1024 bytes of attributes in a Server Authority place: 14 points. A longer route written straight onto the holder errors and the arm never comes.
14. **The ball's state for its limbs** sits on children of the ball, for the same reason (`BallState.lua`): the ball itself was at 1024 bytes with 41 attributes, so what a grab's shot caught could not be written and that step of the monster stopped. The server writes with `BallState.Set`, the client reads with `BallState.Get`, and neither names the child:
    - `ArmState`: `Arm...`, `Probe...`. `StrikeState`: `Strike...`, `GrabCaught`, `CapturedId`. `GrabShots`: `GrabHit<n>`, `GrabRip<n>`. `HaulState`: `Grapple...`, `Dangle...`.
    - Everything else (`Hunt...`, `Behavior`, `Room`, how it walks) stays on the ball: 18 attributes at most in a night, with room for 38 more numbers.
    - A new attribute of the monster's: through `BallState`, and a new family gets its own child. The browser has no limit, so only a Studio playtest shows an overflow: look for "Attribute total payload exceeds 1024 bytes" in the server's log.

## The night simulator
"Night simulator" in the museum's header plays the crew's night in the open museum as numbers, on the map and as a Machinations diagram. `night.mjs` is the night, `night_view.mjs` the page. It changes nothing in the level or the game. The monster and the crew are tried out here and in the museum in 3D; the proving grounds are no longer used for that.

**One monster everywhere:** the monster here is the one of the 3D view, with Hunt's own Luau files, so it sees, hears, searches, chases, grabs and climbs the same (`hunter.mjs` puts it in the night, `monster.mjs` runs it). Change a file in `src/` and both have it, and the game. A new behavior needs nothing more in the simulator. Only the crew is made up.

**The Hatchery and the stage, in the night:** the map shows every egg (whole, bursting, empty), every spider of the swarm (red while it leaps) and the Theater's cast by their first letters. "The Hatchery" and "The stage", after the players and the monster in the list of whom to watch, take the map and the 3D view there; "Hatch an egg" bursts one, and "Walk inside" then starts in that room, where the swarm comes for you and your flamethrower (2) kills them. `hatchery.mjs` runs the eggs and spiders with the game's own Luau on the night's clock, so the map and 3D show the same ones at any speed, and they stop when it is paused. They hurt nobody yet, so the night's numbers are the same without them, and the nights played by the hundred and by `sim.mjs` go without. The cast go about the same way (`cast.mjs`): their marks move over the map, grey when off and red when after somebody, and the line above counts whom they hit. The crew neither runs from them nor loses health to them, so the night's numbers are the same without them. Burning a painting while you walk inside does count: its fee goes. `check_hatchlings.mjs` plays it at 1, 4, 20 and 60 x and needs the same outcome.

**What it senses, on the map:** its eyes (red ahead, yellow for the corner of its eye), how far it hears steps, the way it means to go, where it last saw someone, and where it is searching. "What it senses" switches them off.

**3D beside it:** the button puts the 3D level under the map, playing the very same night (`createMirror` in `museum_view.mjs`). It has no monster or crew of its own: it draws the simulator's.
- It starts in real time (1 x) and follows the speed after that. Above 1 x the limbs are only worked out once a frame.
- It shows the monster in its colour, the crew, flickering lamps, webs and bare spots on the walls, paintings being carried, locked doors and keys that were found.
- Whoever the map follows, the 3D camera follows too. "Walk inside" lets you look round by yourself.
- **Drawing must never change the night.** `check_night.mjs` ("3D beside it") fails if a night goes differently with its limbs drawn. So nothing the 3D view does may call the monster's brain or use up its random numbers.

**Where players look, on the map:** a blue cone for each, 90° wide and 40 studs far, up to walls and props. It shows the way they last walked. They don't act on it, but the monster does: looked at while it only wants to scare, it scurries off.

**Tuning it:** under Monster, sliders change its numbers from `HuntConfig` while the night plays. What was changed is listed, with a button that copies it. To keep a value, put it in `src/ReplicatedStorage/Shared/HuntConfig.lua`. A new slider is a line in `TUNES` in `night.mjs`.

**Where its numbers come from**
- **Read from the game's settings:** fees by size, the shine after wiping, when the monster wakes, how far lights flicker, and all of Hunt's numbers for each preset.
- **From the open museum:** its paintings, hiding places, props and doorways. People walk on the real floor from doorway to doorway, round corners, holes and props.
- **Speeds:** players 16 studs a second, always. The monster goes as fast as it does in 3D.
- **Easels:** as many to a room as the game stands there, 1 for every 25 paintings and 3 at most, spread along the room. None in corridors: paintings from there go to the nearest free easel. The viewer has no easels of its own.
- **Lives:** the game has none, so 0 (no limit) is the game as it is. Each catch costs a life; out of them, a player doesn't come back, and the night ends when nobody is left. Everyone still gets their share of the fees, out or not. With lives, the careful crew goes home once someone is down to their last; the others play on.
- **Coming back after a catch:** after 5 seconds, in the middle of a room picked at random. It must be one that player has been in themselves (rooms only, not corridors; the elevator counts from the start) and not the one the monster is in at that moment. If there is none, they wait until the monster leaves. The game itself brings everyone back in the elevator, which can be picked instead. The night starts and ends in the elevator either way.
- **Locked rooms:** Step 29's, as many as the slider says (0 is the game as it is). Shut doors stop everyone, the monster too. Whoever takes down the right painting has the key, finishes that painting, and opens the nearest door of that room, which opens them all. Someone who is caught drops it where they were, for anyone to pick up. In a kept museum, opened rooms stay open, and a key nobody used lies where it was found. Nobody looks for keys on purpose.
- **Guesses about people:** how long wiping takes, lifting and looking for the next, how long they play. They are marked in the panel.

**Odd things people do** (`ODD` in `night.mjs`, 20% of their time by default): look for the monster on purpose, follow it, run right at it, tease it, freeze and stare at it, hide just in case, stick to someone, wander about. They break the rules below meanwhile; that is what they test. The map writes what they are up to.

**Pay and penalties** (off by default):
- **Paid for what they did themselves:** from equal shares (0%) to only for the paintings each restored (100%).
- **Whom the monster goes for:** above 0 rather whoever restored the most, below 0 whoever restored the least. The monster reads a number for each player (`HuntWorth`); the game would have to set it.

**How the crew keeps clear of the monster**
- **Flickering lights are the alarm.** After 0.5 to 1.5 seconds they leave for where the lights are steady, by a way that doesn't come nearer to the monster. They take a painting they hold along, and finish a wipe that needs less than 3 more seconds.
- **They remember where it was** for 25 seconds, and pick paintings, easels and doors away from there. After 45 seconds of waiting they risk it.
- **Careful** players hide instead, if there is a hiding place near.
- **When chased** they drop everything and run for the nearest hiding place, or else to somewhere the monster isn't nearer to, not past it. They stay hidden while it is within 40 studs.
- **When the lights start to flicker** someone who stands still looks round before they go. So they may catch sight of it.
- They only know where it is while the lights flicker round them. `check_night.mjs` ("the crew leaves") fails if they are within 45 studs of it more than 6% of the time.

**What it leaves out:** loud noises, throwing paintings, players helping each other, and what a real player learns. So trust it to compare rules and monster numbers, not to say what a night will really pay. The monster is worked out 30 times a second here, 60 in the 3D view's own hunt, and without its limbs unless the 3D view is open beside it.

**Pacing** (not in the game yet, where the monster wakes after 10 seconds at full strength):
- **Quiet start:** the monster isn't in the museum. It then comes in through the room furthest from everyone, or, to scare them first, within 200 studs.
- **Then only terror:** it shows itself and makes lights flicker, but attacks nobody.
- **Build-up:** from the end of the quiet start on, it starts at a quarter of its strength and grows evenly to all of it. While weak it sees and hears less far, moves slower, hunts for a shorter time and stays away longer.
- **Faster the stronger it is** ("Monster faster at full strength by", 20%): in a chase about 21 studs a second when it wakes and 32 at full strength; every painting adds a little, up to 1.4 times its normal speed. Patrols, searches and walks away speed up alike. **Its slow spells in a chase stay at 12 studs a second,** slower than people walk: they are what someone gets away in. Its scurrying doesn't change either.
- **Sharper the stronger it is:** at full strength it sees and hears 15% further, scares 60% more often, and its sight has widened from the three cones to all round: it is a ball. The cones on the map and in 3D widen with it.
- **Bolder with every room they discover:** 20% once they have been in all of them.
- **Breather:** after a catch it goes off, and nobody is chased for at least this long.

**Out of lives, they watch:** the players who are still in, one after the other, then the monster, 15 seconds each. In the page the arrows do the same for you: the map follows whoever you pick, and goes on to the next one if they are out too.

**Between nights:** a museum is its seed, so keeping one means keeping that number and which paintings are up. The same museum comes back with its restored paintings (they don't pay twice) and the rooms each player knows. The ways to try: new every night; same while all escape; same while anyone escapes (**the chosen rule**, and what it starts with); new every day. A finished museum always makes way for a new one. When nights are played in a row for the comparison, the "new" museum is the open one again with nothing restored.

**The balanced rules** (`balanced` in `night.mjs`) are what it starts with, for every crew size: 3 lives each (the most anyone gets), 2 minutes quiet, 3 of only terror, 10 minutes of build-up (the terror counts towards them), a 60-second breather, 25% of the fees lost per catch, a monster 10% bolder for every 10 paintings and 20% once every room is discovered, fierce and wild rooms, and all of the museum's locked rooms. Leaving in time pays best: after about 12 paintings alone, then 28, 44, 60, 80 and 100 for two to six players. "Back to the game as it is" switches them all off.

**Length:** a typical night has to take 10 minutes or more for every crew size and every plan, and at least 3 in 4 players have to get 10 minutes before they run out of lives. Roblox's daily Creator Reward needs 10 minutes.

**Checks:** `node check_night.mjs` (two to three minutes; add words from a check's name to run only those): no painting or dollar goes missing, everyone stays on the floor at the right speeds, the crew is where the monster has them, nobody gets into a locked room before its key does, the pacing holds, each rule and slider does what it says, and under the balanced rules no plan always wins, nights take ten minutes, and it is seldom long on anyone's heels.

**Legend:** every symbol on the map and in the diagram has a line in `legends()` in `night_view.mjs`; a new symbol needs one too. The level's lamps, windows and speakers are left off the map there.

**Adding a rule to try:** a line in `RULES` (0 is the game as it is), what it does in `createNight`, and a check in `check_night.mjs`.

**The monster's page** ("Monster" in the header, or `localhost:8766/#monster`; `monster_page.mjs`): the simulator's own night, with the monster's behavior tree and numbers in place of the crew's.
1. **The tree's rows come from the monster** (`ROOT` in `NavHunt.lua`), in the order it tries them; the lit one is what it does now. A new job shows up by itself, and needs a line in `WHAT` for its words, steps and numbers.
2. **Every number of `HuntConfig` and every move has exactly one place** on the page. A new one needs to be named in `WHAT` too. `node check_monster_page.mjs` tells what is missing, and tries each in the running monster.
3. **Its note is the comment behind it** in `HuntConfig.lua`. Name, unit and range are from `TUNES` in `night.mjs`; without a line there, from its key, and from a quarter to four times its value.
4. **What the night itself sets** (its strength, first minutes, whom it goes for) is only shown there: it is changed under Pacing.
5. A least can't go over its most: it takes that along.
6. "Copy as a comparison" gives the `sim.mjs` command that tries the changed numbers over many nights.

The flow diagram (Machinations) is hidden until "Flow diagram" is ticked; the browser remembers.

**Comparing variations** (`sim.mjs`, without the browser):
1. `node sim.mjs crew=2 vs SightRange=1.2 vs quiet=4 breather=90`: what comes before the first "vs" holds for all; each "vs" is a variation. `RushPace=2.75,3.25` after a "vs" makes one of each. `node sim.mjs keys` lists every number there is, with its note from the code; one in a list by its place: `Cones.2.Range`.
2. **It starts from the game as it is** (`asGame` in `night.mjs`): `HuntPacing`, `HuntConfig`, `HuntMoves`, the lives in `LivesConfig`, six locked rooms, nothing paid if nobody makes it back. A rule added to the game has to be added there too.
3. **Every variation plays the same nights:** the same museums, the same luck, and the three ways to play in turn. So a small difference shows after few nights. `*` marks one that is hardly chance.
4. **It stops when it knows enough,** after 48 to 120 nights each, or after `--nights`.
5. **Goals** are in `GOALS`: 10 minutes or more, and no catch in the first 5. `--goal='lost<=40'` tries others.
6. **What the monster spends its time on** is in every comparison: hunting, searching, patrolling, scaring, away. The same count as on its page.
7. **Odd nights,** where someone gets nowhere or something breaks, come with a link.
8. **To watch:** the link it prints, or `--watch`, plays that night live, on the map or in 3D, with a list to switch variations. It never touches the draft. The viewer has to be running.
9. Numbers are only tried out here. What is chosen is written into the game's own files by hand.

## Always true, or only aimed for

**Always true for a generated level**
- Rooms and corridors never overlap.
- Nothing clips through anything else, by more than 0.12 studs.
- Every room can be reached from the Lobby, the locked ones once their keys are found, and every key can be found.
- One corridor at most on each side of a room.
- No prop blocks the ways between doors.
- No artwork hangs twice, none is stretched or cropped, and no two frames are the same.
- No painting is behind a prop against its wall, a standing lamp or a window.
- Every room and corridor has a roof with no gaps in it.
- No spotlight's beam is blocked by a prop, or by anything hanging.
- Every pane of glass has one label, and no two labels share a name.
- No rain falls through a roof.
- No floodlight stands on a way or in a prop.
- No egg stands on a way between doors or on a tile along a wall, none reaches out of its tile, and none cuts a doorway or a wall tile off from the rest.
- Nothing that hangs in the Flight Hall is lower than 16 studs above its floor, or within 8 studs of a wall.
- Every room has a PA speaker, and all of its floor can hear one.
- No lamp, spotlight or speaker covers a door sign.
- Every room has a light, and no standing lamp blocks a way.

**Aimed for, but not promised**
- No dead ends, and no room that is the only way into part of the museum.
- Stairs: a level whose corridors are too short or curved can have few or none.
- Cabinets that no doorway can see.
- Every way fully lit: short corridors, and big rooms at their limit, can keep a dark stretch.
- Short views: lined-up doorways can still give 160 studs or more.

Editing a level by hand can break any of these. The viewer lists layout problems, such as overlaps, rooms you can't reach and corridors too short for their stairs, in the side panel.
