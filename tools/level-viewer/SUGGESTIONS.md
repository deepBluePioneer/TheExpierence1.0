# Suggestions

Ideas for the level viewer and generator that came up but aren't built yet.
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

### Frames
- **Frames that suit the art.** Lean each set towards fitting families, such as gilt for the Old Masters and plain oak or lacquer for Hiroshige; any painting can get any frame now. (2026-12-21)

### Roofs
- **Choose a room's roof by hand.** The seed picks it now; a menu in the side panel would let you change it. (2026-12-21)

### Lights
- **Hanging lights under glass roofs.** Long cords from the ribs in the Atrium, Greenhouse and Sculpture Garden, which only have standing lamps now.
- **Stair lights.** A small light at the foot and top of each flight. (2026-12-21)
- **Moonlight and lightning.** Pale light on the floor through windows and glass roofs, and the storm's flashes that the game already has; the game is set at night, so this replaces the daylight idea. (2026-12-21)
- **Flickering lamps and light switches.** The game has a switch per room, and rooms start dark; the viewer shows every light on. (2026-12-21)

### Windows
- **Windows in long corridors.** A view out, and somewhere for the moon or lightning to come in; the game's design notes ask for this on the bridge. (2026-12-21)

### Bringing a level into the game
The game's level builder can't make these yet:
- Shaped rooms (cut corners)
- Flat angled walls
- Floor heights and stairs
- Roofs
- Props placed the way the viewer places them
- Room lights, spotlights and floodlights
- Planes and spacecraft hanging from the ceiling
- A generated frame for each painting (planned as `FrameGen.lua`; the design rules in `walls.js` can be carried over)
- Windows in a new layout (the old level builder has them), and the glass labels for rain and lightning on windows and roofs

## Done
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
None yet.
