# Suggestions

Ideas for the level viewer and generator that came up but aren't built yet.
Each needs a placement rule and must not clip through anything before it counts as built: see "Adding something new" in [GENERATION_RULES.md](GENERATION_RULES.md).
New ones go under Open; when one is built or turned down, it moves to the list below with the date.

## Open

### Layout
- **Offset doorways that line up.** Routes stay clear of props, so lined-up doorways give views of 160 studs or more. Only the layout can break them. (2026-12-21, suggested next)
- **Grand staircases.** Make some corridors longer and straighter so they fit climbs of 8 to 12 studs; most only fit 4 now, and in 28 test levels no room got higher than 8 although galleries may ask for 12. (2026-12-21)
- **Stairs in every level.** 2 of 28 test levels got none, because their key corridors were too short. (2026-12-21)

### Props
- **Star paintings.** Give each gallery one big painting in the middle of its best wall, chosen before the props, with a bench facing it and no props between. (2026-12-21)
- **Hanging things in other rooms.** A whale skeleton or pterosaur in the Hall of Fossils, planets in the Planetarium or Discovery Room, banners in the Great Hall.
- **More small scenes.** Galleries have benches facing the centrepiece; other rooms could get scenes too, such as a desk with shelves behind it. (2026-12-21)
- **Pacing.** Make some rooms dense and tense, others open and calm. (2026-12-21)
- **Cover in small rooms with several doors.** 63% of cabinets can still be seen from a doorway, and a few rooms have no cover at all, such as the Security Room in seed 225599. (2026-12-21)

### 3D view
- **Real models in place of the placeholders.** Three.js can load glTF files, so a prop's own model could stand where its box is now. The lights would need to reach the models too. (2026-12-21)
- **Faster redraw with Lighting on.** Making the shadows again takes about 0.3 s after each edit; only the lights near the change need it. (2026-12-21)

### Textures
- **Textures on props.** Wood, stone and metal on the placeholder boxes, if they are staying for long. (2026-12-21)
- **Choose a room's floor and walls by hand.** A menu in the side panel, as suggested for roofs. (2026-12-21)

### Trim and detail
- **Wear and damage.** Cracks, water stains, peeling paint and dusty corners, heavier in the back rooms than the galleries. (2026-12-21)
- **Museum fittings.** Rope barriers round the centrepieces, labels beside the paintings, air vents, fire extinguishers and security cameras. (2026-12-21)
- **Actual doors.** Double doors in some doorways, open, ajar or shut. (2026-12-21)
- **Lined doorways.** The inside faces of an opening in the frame's wood or stone; they show the wall's own finish now. (2026-12-21)

### Frames
- **Frames that suit the art.** Lean each set towards fitting families, such as gilt for the Old Masters and plain oak or lacquer for Hiroshige; any painting can get any frame now. (2026-12-21)

### Roofs
- **Choose a room's roof by hand.** The seed picks it now; a menu in the side panel would let you change it. (2026-12-21)

### Lights
- **Hanging lights under glass roofs.** Long cords from the ribs in the Atrium, Greenhouse and Sculpture Garden, which only have standing lamps now.
- **Stair lights.** A small light at the foot and top of each flight. (2026-12-21)
- **Moonlight and lightning.** Pale light on the floor through windows and glass roofs, and the storm's flashes that the game already has; the game is set at night, so this replaces the daylight idea. (2026-12-21)
- **Flickering lamps and light switches.** The game has a switch per room, and rooms start dark; the viewer shows every light on. (2026-12-21)

### Sound
- **Announcements over the PA.** The chapter's start, closing time, or a distorted voice when the monster is near. Real recordings only, none made with AI. (2026-12-21)
- **Speakers in long corridors.** So an announcement can follow players everywhere; they were left silent on purpose. (2026-12-21)
- **A broken speaker.** One that crackles or cuts out, in a back room. (2026-12-21)

### Windows
- **Windows in long corridors.** A view out, and somewhere for the moon or lightning to come in; the game's design notes ask for this on the bridge. (2026-12-21)

### Ball monster proving grounds
Things the viewer shows about the game's own test level; fixing them means changing the game:
- **Climb routes that keep the ball out of the walls.** All but the 4 hand-made routes take its body 2 to 3 studs into the foot or the inner corners of a wall. The builder could start and end each climb further out, as the hand-made ones do. (2026-12-22, suggested next)
- **A higher tunnel, or a crouch.** The Tunnel's ceiling is 7.5 studs, but on its raised legs the ball is 7.8 tall. (2026-12-22)
- **Move the Pillars pad.** The ball spawns 0.5 studs into a pillar; 2 studs north would clear it. (2026-12-22)
- **Stations for what isn't tested yet.** A closed door, moving things to dodge, and a hiding spot. (2026-12-22)
- **Edit the stations in the viewer.** Move walls and pads, and see the routes and sight change. (2026-12-22)

For developing the monster in the viewer:
- **Sliders for its settings.** Change speeds, ranges and timings while it runs, and save them to the viewer's copy of `NavCrawlerConfig`. (2026-12-22, suggested next)
- **The real limbs and meat.** Read the donor meshes and the RawMeat texture from Studio once, when the place is open. (2026-12-22)
- **Tune Hunt by playing.** All its numbers are first guesses, since the sources give almost none. (2026-12-22, suggested next)
- **Fire or a weapon against it,** with hit-and-run and wariness afterwards. The game has nothing to hurt it with yet. (2026-12-22)
- **Prowl round objectives** such as levers and keys, in a ring. The search can already leave out the middle; the test level has no objectives. (2026-12-22)
- **Smoke or bad air that hides you** from its sight. (2026-12-22)
- **Simpler thinking when far away** from every player, if several hunt at once. (2026-12-22)
- **Cage Escape handing over to Hunt** once it is out. (2026-12-22)
- **An arm that follows you, then grabs.** Reach's follow and Grapple's hold as one move. (2026-12-22)
- **A stand-in player that runs away and hides,** to test how fair a chase is. The one that walks about never flees, so it is caught often. (2026-12-22)
- **More to hear:** doors, cabinet doors and dropped things calling `HuntSenses.Make`. Only the viewer's button makes a loud noise so far. (2026-12-22)
- **Chain behaviors.** Pick an order, such as Cage Escape then Reach then Grapple: a first step to the behavior tree. (2026-12-22)
- **Slow motion and one step at a time**, to study a grab or the gait. (2026-12-22)
- **Sirens and camera shake** in the lab during the breakout. (2026-12-22)

### Bringing a level into the game
The game's level builder can't make these yet:
- Shaped rooms (cut corners)
- Flat angled walls
- Floor heights and stairs
- Roofs
- Props placed the way the viewer places them
- Room lights, spotlights and floodlights
- Planes and spacecraft hanging from the ceiling
- A generated frame for each painting (planned as `FrameGen.lua`; the design rules in `walls.js` can be carried over). Its texture is drawn by the viewer's 3D code, so the game needs an image of each, or a smaller set to share
- The textures of rooms the game doesn't have yet, and the 19 new images (not uploaded to Roblox)
- Trim: skirting, cornices, frames, rugs and the rest
- Door signs
- PA speakers in any room (it has 8, in 7 fixed rooms), and several playing the same sound in sync
- Windows in a new layout (the old level builder has them), and the glass labels for rain and lightning on windows and roofs

## Done
- **Fully 3D sight cones.** Each has a height too, and the monster looks up and down. (2026-12-22)
- **A monster that hunts.** Two brains after Alien: Isolation: it sees, hears, feels, searches, checks cabinets, learns and lets up. (2026-12-22)
- **The real ball monster in the proving grounds.** The viewer runs the game's own Luau: body, limbs, climbing, the arm, the grabs and the whole breakout. (2026-12-22)
- **Paintings clear of door frames.** They also keep away from a doorway on the wall theirs runs into, and the clipping check tests it. (2026-12-22)
- **No flickering surfaces.** Ceilings over doorways and door signs, wall tops, frames and trim no longer share a plane, and the clipping check finds it if any do. (2026-12-22)
- **A unique texture on every frame.** Finish, wear and carved pattern, different for each painting. (2026-12-21)
- **Clipping check.** `check_clipping.js` tests everything in a level against everything else. (2026-12-21)
- **PA speakers.** One to four on every room's ceiling, with an Audio locations view. (2026-12-21)
- **Lamps clear of door signs.** Nothing that hangs covers a sign, in any level. (2026-12-21)
- **Door signs.** A hanging board in every doorway that names the room beyond on each side, in lettering that glows. (2026-12-21)
- **Trim.** Skirting, cornices, door and window frames, panelling, curtains, rugs, floor inlays, pilasters, beams, pipes and handrails, in a style for each room. (2026-12-21)
- **Textures.** Floors, walls, ceilings, roofs and glass, matched to each room; colour images only. (2026-12-21)
- **Three.js.** The 3D view is drawn with it, on the `level-viewer-threejs` branch; it looks the same as before. (2026-12-21)
- **Glass labels.** Every window and glass roof, with the tag and Kind the game's storm uses. (2026-12-21)
- **Floodlights.** On the Flight Hall's floor, one aimed up at each plane and spacecraft. (2026-12-21)
- **Hanging planes and spacecraft.** Placeholders on wires in the Flight Hall. (2026-12-21)
- **Themed light layouts.** Rows, pairs, rings, lines and more, to suit each room, with 5 new hanging lights. (2026-12-21)
- **Spotlights.** On each room's centrepiece and star painting and an exhibit, up to 3 a room. (2026-12-21)
- **A unique frame for every painting.** From the "Frame concepts" plan. (2026-12-21)
- **The downloaded paintings.** Hung in the 3D view by room, from the art review's list, with titles when you walk up to them. (2026-12-21)
- **Themed props and arrangement.** Named placeholder blocks for every kind of room; galleries mirrored round a centrepiece, work rooms in rows. Covers most of the groupings idea. (2026-12-21)
- **Painting views.** Paintings fit round cabinets, shelves and standing lamps, which keep to the ends of walls. (2026-12-21)
- **Windows.** The game's sash windows in outside walls with a clear view, paintings and tall props kept off them. (2026-12-21)
- **Real-time lights and shadows.** In the 3D view's Lighting mode, every light casts shadows from walls, doors, stairs and props. (2026-12-21)
- **Room lights.** Just enough to light the ways between doors, with a Lighting view in 3D. (2026-12-21)
- **Roofs.** A style for each kind of room, following any shape. (2026-12-21)
- **Sightline layer.** Heatmap of how exposed each tile is, used to place cover, cabinets and centrepieces. (2026-12-21)

## Turned down
- **EXIT signs.** Only room names on the door signs. (2026-12-21)
