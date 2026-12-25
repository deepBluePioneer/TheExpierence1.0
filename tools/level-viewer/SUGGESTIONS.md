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
- **Playing it for real.** Keys lie in their alcoves instead of all being in your hand from the start, and open their doors when you hold them there.
- **The crew as R15s.** The players of the night simulator walk with the same animated body in its 3D view.
- **The game's flashlight model.** Saved out of Studio as a file, to take the place of the stand-in in your hand.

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

### Locked rooms and keys
- **A reason to open them.** Paintings in a locked room pay more, or it holds something special. It would then be worth taking the risk to look for its key. (2026-12-22, suggested next)
- **Shut doors as shelter.** The monster can't get in either: lock yourself in for a while, until it learns to break the door or to wait outside. (2026-12-22)
- **Doors that slide open with a noise,** so opening one calls the monster. (2026-12-22)
- **Shut doors in the monster's own 3D mode.** They are open there now; its map would have to be made again when one opens. (2026-12-22)
- **A key you can see being carried,** on a player's belt, so the others know who to protect. (2026-12-22)

### Ball monster proving grounds
Things the viewer shows about the game's own test level; fixing them means changing the game:
- **Climb routes that keep the ball out of the walls.** All but the 4 hand-made routes take its body 2 to 3 studs into the foot or the inner corners of a wall. The builder could start and end each climb further out, as the hand-made ones do. (2026-12-22, suggested next)
- **A higher tunnel, or a crouch.** The Tunnel's ceiling is 7.5 studs, but on its raised legs the ball is 7.8 tall. (2026-12-22)
- **Move the Pillars pad.** The ball spawns 0.5 studs into a pillar; 2 studs north would clear it. (2026-12-22)
- **Stations for what isn't tested yet.** A closed door, moving things to dodge, and a hiding spot. (2026-12-22)
- **Edit the stations in the viewer.** Move walls and pads, and see the routes and sight change. (2026-12-22)

For developing the monster in the viewer:
- **Take two fixes back to the game early.** The ball circling a door frame (`LINK_END_TOLERANCE` in `NavCrawler`) and the lighter limb maths (`Verlet`) help every behavior, not only Hunt. (2026-12-22, suggested next)
- **A setting for less flashing.** Lamps near the monster switch up to 18 times a second, which can be a danger to players with photosensitive epilepsy. A slower, softer flicker as an option in the game. (2026-12-22)
- **Sliders for its settings.** Change speeds, ranges and timings while it runs, and save them to the viewer's copy of `NavCrawlerConfig`. (2026-12-22, suggested next)
- **The real limbs and meat.** Read the donor meshes and the RawMeat texture from Studio once, when the place is open. (2026-12-22)
- **Tune Hunt by playing.** All its numbers are first guesses, since the sources give almost none. (2026-12-22, suggested next)
- **Fire or a weapon against it,** with hit-and-run and wariness afterwards. The game has nothing to hurt it with yet. (2026-12-22)
- **Prowl round objectives** such as levers and keys, in a ring. The search can already leave out the middle; the test level has no objectives. (2026-12-22)
- **Smoke or bad air that hides you** from its sight. (2026-12-22)
- **Simpler thinking when far away** from every player, if several hunt at once. (2026-12-22)
- **Cage Escape handing over to Hunt** once it is out. (2026-12-22)
- **An arm that follows you, then grabs.** Reach's follow and Grapple's hold as one move. (2026-12-22)
- **Sounds for the chase.** A scrape as it rushes, silence as it stops dead, a crack as its limbs rear, so the warning is heard as well as seen. Real recordings only. (2026-12-22)
- **A stand-in player that runs away and hides,** to test how fair a chase is. The one that walks about never flees, so it is caught often. (2026-12-22)
- **More to hear:** doors, cabinet doors and dropped things calling `HuntSenses.Make`. Only the viewer's button makes a loud noise so far. (2026-12-22)
- **Chain behaviors.** Pick an order, such as Cage Escape then Reach then Grapple: a first step to the behavior tree. (2026-12-22)
- **Slow motion and one step at a time**, to study a grab or the gait. (2026-12-22)
- **Sirens and camera shake** in the lab during the breakout. (2026-12-22)

For the monster in the museum:
- **Climb links for any museum.** Made by rule on its walls, pillars and ceilings, clear of paintings, windows and lamps, so it climbs there too. They would become navmesh links in Roblox. (2026-12-22, suggested next)
- **Choose where they start,** by clicking a room for the monster. (2026-12-22)
- **The other behaviors in the museum.** Only Hunt runs there now. (2026-12-22)
- **Check the 7 stud doorways on Roblox's navmesh.** They leave the ball no room to spare; if the navmesh refuses them, two-tile doorways need widening. (2026-12-22)

### Simulating a whole night
After [Machinations](https://www.gamedeveloper.com/design/the-designer-s-notebook-machinations-a-new-way-to-design-game-mechanics): the game as things that flow between pools, played thousands of times at once. In this order:
- **Fairer nights for one player.** On average they take home $2,110 against $3,668 each for two, and get away from 30% of chases, not 43% (36 nights each). A longer breather (100 s) or a slower build-up (15 min) alone doesn't clearly change that. (2026-12-23)
- **A reason to look for keys.** Crews open 0.4 locked rooms a night, as the simulated players find keys only by chance. `check_night.mjs` fails its "locked rooms" check for that: 3 of 28 opened, where it wants 4. Hints, or better paintings behind the doors. (2026-12-23)
- **"Save to the game" in the night simulator.** Writes the changed numbers into the game's own files (`HuntConfig`, `HuntMoves`, `HuntPacing`, `LivesConfig`), so that Rojo brings them to Studio. Shows old and new first, takes only known numbers within their slider's range, and can be undone. Now they can only be copied. Its "Not in the game yet" notes are out of date too. (2026-12-23, suggested next)
- **The rules of the night as one Luau file,** run by the simulator and the game: lives, pay, fees lost when caught, when the night ends. Now they are written twice, in `night.mjs` and in the services. (2026-12-23)
- **The rest of the balanced rules in the game.** 25% of the fees lost per catch. (3 lives, the quiet start, the build-up and the 60-second breather are in.) (2026-12-22, suggested next)
- **Keep the museum while anyone escapes.** Save the seed and the restored paintings for the crew. In the simulator four players then need about 5 nights for a museum and nearly always finish it. If everyone has to escape, they lose 6 in 10 museums, mostly to one player running out of lives. With a new one every day (2 nights a day) they never finish one. (2026-12-22, decided: this is the rule; not in the game yet)
- **A museum of the day as an extra**, next to the crew's own: the same seed for everybody for 24 hours, with a bonus and a list of the best crews. (2026-12-22)
- **Everyone escapes: a bonus** on the pay, so it still matters to bring the last one home. (2026-12-22)
- **Watching in 3D, from behind the player or the monster**, as it would be in the game. The simulator does it on the map. (2026-12-22)
- **Signs of the monster before its first chase.** Chases start around minute 7: distant sounds, a flicker, a limb going round a corner from minute 2 on, so the calm feels tense and not empty. (2026-12-22)
- **For Roblox's Creator Rewards** (https://create.roblox.com/docs/creator-rewards, read 2026-12-22). It pays 5 Robux a day for each active spender who plays 10 minutes or more in total that day, if this is one of their first three games. For new and returning players it pays 35% of their first $100 spent on Roblox in 60 days, if they came by a share link, a direct link or a search for the name, and stayed 10 minutes that first time.
  - A reason to come back every day: a new museum each day, a daily job. More minutes on the same day earn nothing more.
  - Something to do when out of lives, besides watching: help the others a little. And "play again together" at the end.
  - Invite friends with a Roblox share link, from the elevator before a night.
  - An easier first night for someone new: a longer quiet start and the Calm monster.
  - Never pad the night with waiting, and nothing that rewards standing idle.
- **Running out of lives costs something, in the simulator too.** The game pays nothing if nobody makes it back to the elevator (2026-12-23); the simulator still pays everyone, so its balance doesn't show it yet. With lives alone, never leaving pays best there (99% of nights with three players and three lives).
- **Respawn in a room you know, without the monster, in the game too.** The simulator says it cuts being caught again within 30 seconds from about 8 times to 3 for two players on Normal, and from 17 to 5 on Relentless. The game brings everyone back in the elevator now. (2026-12-22, suggested next)
- **Fewer webbed paintings a night.** The open museum has 498; two players would need over two hours. Web only some of them, or choose how many by crew size. (2026-12-22)
- **Something to buy with cash.** Cash is saved but never spent; upgrades would link one night to the next. The simulator plays single nights only so far. (2026-12-22)
- **Big paintings that make noise.** Only slowing you down can be tried so far. (2026-12-22)
- **Time a few real players.** Wiping a web, finding the next painting and how long they play are guesses in the simulator. (2026-12-22)
- **A sound for what lurks overhead.** A creak or drip from the ceiling (bought sounds only) as someone comes near, so that looking up is a skill and pays off. (2026-12-23)
- **Know where the player's camera points.** The monster only knows which way their body faces; with the camera's own direction, looking up at it on a ceiling would count too. The game has to send it to the server. (2026-12-23)
- **More terror behaviors.** Scratching or a dragging sound from the next room (bought sounds only); lamps going out one by one towards them. (2026-12-22)
- **Random scares by the museum itself,** also while the monster is far away. Aaron asked for more random events, then put it off. (2026-12-24)
  - Lamps going out one by one towards someone, a short power cut, a flashlight that fails, a painting that slips crooked behind them, a slam on a locked door, a lamp or plane that starts to swing. Later: a shape in the lightning, a cabinet that rattles.
  - About 1 in 4 is real: the monster is in the next room. Never in a chase, just after a catch, in the elevator, or twice running. No strobing.
  - A tilt or swing goes only as far as it stays clear of everything, and a crooked painting says nothing about keys.
  - Rows in `HuntMoves` in a group of their own, picked by one Luau director that the simulator and the game both run. Silent until there are sounds.
- **Do it now.** A button beside each move that makes the monster do it at once, to look at it. (2026-12-23)
- **A log of its choices.** What it picked, what else it could have, and why. (2026-12-23)
- **Reacting to events.** A move set off by something players do: a key found, a room opened, the 50th painting. (2026-12-23)
- **A mood each night.** Tonight it is patient, or it loves ceilings: the shares of its moves change from night to night. (2026-12-23)
- **Better pay in fierce and wild rooms,** so that there is a reason to go there. The same goes for locked ones. (2026-12-23)
- **A sign of fierce and wild rooms in the game:** scratched walls, colder light, webs. Now only the simulator's map tells. (2026-12-23)
- **Its colour in the game.** The viewer tints the raw meat purple while it only scares; in Roblox players would learn to read it. Or keep it a secret there, and give it a sound instead. (2026-12-22)
- **More directors.** One for sound, one that picks which lights fail, one that opens or shuts a way; `HuntDirector` would say whose turn it is. (2026-12-22)
- **Players who act on what they see.** Their cone is only drawn; they could turn back when the monster walks into it, before the lights tell them. (2026-12-22)
- **Players who warn each other.** Each one in the simulator only knows what the lights near them tell; with voice or a marker the whole crew would. (2026-12-22)
- **See the night through a player's eyes.** The 3D view beside the simulator follows from above; the camera could sit in the watched player's head instead. (2026-12-22)

- **Night checks that hold in any museum.** Four parts of `check_night.mjs` have limits that fit the six museums it plays (seeds 21 to 26). A new room in the list changes every seed's museum, and they fall outside: the Dart is seen 1 to 3 times in 4 nights, the monster stands about for 43 s with people who stay together, a scare from the next room, and solo play where never leaving pays most. The same four fail with no eggs laid, and pass on the old room list. Either measure over more museums, or tune the monster to the new ones with `sim.mjs`. (2026-12-24)

### In the game
- **What a Hatchling does to you.** It shrieks and the ball monster comes; or it leaps at whoever stands too long by its egg, and slows them or costs a life; or fire and the flashlight drive it back. (2026-12-24)
- **Hatchlings built from the limb library,** as the ball monster is: an avatar's head on six arms. (2026-12-24)
- **Hatchling legs that go round the eggs.** Only its body and the feet it stands on keep clear; a leg in mid-step passes through an egg now and then. Lift a stepping foot over what is in its way, or bend the knee outwards past an egg. (2026-12-24)
- **Hatchlings in the night simulator,** so that what they do to a night can be compared with `sim.mjs` once they do something to players. (2026-12-24)
- **Hatchlings that leave the Hatchery** after a while, through its doors, and wander the rooms next to it. (2026-12-24)
- **The minimap in the level viewer** while walking inside, from the same `MapPlan.lua`. (2026-12-24)
- **Frustum Streaming with a smaller radius** (`Player.FrustumStreaming`, set on the server). The museum streams in whole now (target radius 1024 studs, the museum is about 700 across). To use it as culling: bring the radius down to about 150 and let the view cone load what is ahead. It doesn't know walls, so rooms behind the wall in front load too, and a fast turn has to load what is behind you again. Try it on a 30-room museum and count instances and memory before keeping it. (2026-12-24)
- **Upright roof glass less clear than the roof's own,** so the lantern reads as glass by day too; it is 75% clear like the rest. (2026-12-24)
- **Faster checks, what is left** (2026-12-25):
  - **A switch that sends the monster at a player at once,** for developers. Seeing one grab in a Studio playtest takes 5 to 6 minutes of waiting now. Game code, so it needs its design first.
  - **The night check is most of a full run** (about 3,200 of 5,500 seconds of processor time). Its nights are played by the monster's real code; quicker only by making that code or the viewer's Luau runner quicker. The runner is 30 to 40% of every check: table reads, writes and loops.
  - **A made museum can't be kept between checks:** it holds live Luau tables and functions. Each check makes its own, 3 to 6 seconds each.
- **From the code audit, not done yet** (2026-12-24):
  - **No easels in the generated museum:** no part carries the `Easel` tag, so paintings can't be stood up and cleaned there. The hand-made level had them; the generator needs a rule for where they stand.
  - **Culling still to add:** security cameras and spiders (none in the museum now), dust motes behind walls, hiding spots' prompts further than 20 studs.
  - **Wasted work each frame:** `CarryController` lists a painting's parts again every frame while you aim at or carry it; `HidingController` builds the list of who hides every frame.
  - **The monster's thinking on the `timer` package:** left as it is, counted from the step's time, because the night simulator runs the same code many times faster than a clock.
  - **Its path searches** (`NavHunt`, `TerrorDirector`, `HuntDirector`) can finish after the monster is gone. Harmless and bounded; owning them with a Trove also needs the viewer's Trove to forget finished ones.
  - **Rooms by hand-written box maths** instead of a Zone: `SpiderCrawler`, `SpiderService`, `HuntSearch`'s ignore boxes.
  - **Tuning remotes with one wide range for every key:** Door, GameFlow, Key, Restoration, Spider, SecurityCamera, TentacleBall, Carry. Map, Egg, Hatchling, Hiding and Lives check each key's own range.
  - **Numbers still in the code:** about 22 of the monster's movement in `NavCrawler`, 10 of its hanging limbs in `TentacleBall`, the lift's rumble, `AmbienceController`'s and `SpeakerController`'s whole tables.
  - **Big files that could shed a piece:** `AudioController` (its debug window), `RestorationService` (the end of the night and the way home), `TentacleBall` (its debug drawing).
  - **Eight debug sections without one "Draw gizmos" switch** of their own (their groups start off): Audio, Ambience, Dust, Elevator, Flamethrower, Hold, Lives, Speaker. Spectating has no section; its sliders are under "Lives".
- **Only the rooms you have been in** on the map, the rest greyed out or blank (`RoomService` already knows which). (2026-12-24)
- **A large map** on a key, over the middle of the screen, with the rooms' names. (2026-12-24)
- **More on the map:** locked doors in their key's colour, the lift, the easels; the monster only as a scare, for a moment. (2026-12-24)
- **A map you have to find,** in the Lobby or the Offices, instead of one in every backpack. (2026-12-24)
- **Paintings in the Hatchery.** It has none now, as easels would stand among the eggs; a reason to go in once easels have a rule. (2026-12-24)
- **A real egg model** in place of the round stand-in parts, with a skin that looks wet. (2026-12-24)
- **Eggs that light the viewer's floor as in the game,** in place of the pool of light drawn under each. (2026-12-24)
- **Eggs and the rest of the night:** the monster keeps to the Hatchery when it is sent away, fire shrivels eggs shut, and an opened egg tells the others where someone has been. (2026-12-24)
- **Sounds for the eggs:** a wet creak as one opens, a low hum in the room. Free, not AI-made files, picked by Aaron. (2026-12-24)
- **Rumble for the flamethrower** on a gamepad or phone, with Roblox's `HapticEffect`. (2026-12-24)
- **Fire that does something.** It burns webs off paintings, and the monster shies away from it for a while: a way to buy time, not to win. It would need a wall to stop it first. (2026-12-24)
- **Fire that meets walls.** It spreads over what it hits and leaves a scorch that fades. (2026-12-24)
- **Fuel.** A small tank, with a refill to find, so that it is worth saving. The gauge is on the tool already. (2026-12-24)
- **Heat shimmer** over the flamethrower's stream. (2026-12-24)
- **A real flamethrower model, held in two hands,** and its sounds: catching, roaring, stopping, the pilot's hiss. The code plays them once `SoundConfig` has them. (2026-12-24)
- **Easels.** The generator places none, so a painting can be taken down but not restored yet. They need a rule: how many, in which rooms, clear of the ways. (2026-12-23, suggested next)
- **Build this museum in Studio.** The one open in the viewer, hand edits too, instead of only a seed. (2026-12-23)
- **Generate on another thread in the browser.** The page stands still while it makes a museum; a Web Worker would keep it going. (2026-12-23)
- **Light switches,** with a rule for where: beside a door, clear of paintings, trim and signs. (2026-12-23)
- **Climb links in the museum,** so the monster can climb over walls in a chase. (2026-12-23)
- **Images for the other 304 paintings,** which hang as a blank canvas now. Uploading them is up to Aaron. (2026-12-23)
- **Real models** for the props, planes and lamps.
- **Hands on a carried painting.** It hangs about 5 studs ahead, out of an arm's reach (2.25), so holding it nearer comes first. (2026-12-23)
- **Night in the generated museum.** It sets no lighting, so it plays in the place's default afternoon (14:30, full sun), not in the old level's night. (2026-12-23, suggested next)
- **Others' torches point where they look.** Their arms and beams stay level on your screen; the server would have to share how far up or down each player looks. (2026-12-23)

## Done
- **Faster checks:** one command for all of them (`check_all.mjs`: quick, changed, full), Studio's repeat jobs as one call each (`tools/studio-checks`), and museums made about a quarter faster (the rain rule), in Roblox too. (2026-12-25)
- **A frame round upright roof glass:** the Lobby's raised lantern (and sawtooth roofs) looked open at the sides in Roblox; rails and posts now, in the viewer too. (2026-12-24)
- **The monster's grab in Roblox:** what each shot caught could not be written (the ball held too many attributes) and its step stopped; its limbs' state is on children of the ball now (`BallState.lua`). (2026-12-24)
- **Camera culling:** eggs, Hatchlings, lamps, lamp shadows, the ball monster's limbs and other players' arms are no longer moved while the camera can't see them (`ViewCull`, F4 "Culling"). (2026-12-24)
- **Code audit against the house rules:** long arm and feeler routes no longer error; one developer check for all tuning remotes; leaks with every respawn and streamed-in painting closed; hide sounds come from the hiding spot. (2026-12-24)
- **A Map tool** in the game: held in the hand it shows the whole museum in the lower right corner, with your arrow turned where you look and a dot for each other player. The plan is made from the layout and checked against it (`check_map.mjs`). (2026-12-24)
- **The Hatchling:** a head on six jointed legs that climbs out of 1 egg in 10 when someone stands by it, walks by IK over the eggs, follows the nearest player at 8 studs and darts off when walked at. It only looks and moves. One copy for the game and the viewer, with sliders in both; its look is ours, plain stand-in parts for now. (2026-12-24)
- **An egg room, the Hatchery:** a dark, round staff room whose open floor is filled with up to 150 eggs, clear of the ways, the walls and the props. Each shivers and opens its four flaps, glowing, when someone comes near, and closes again. One set of numbers and one model for the game and the viewer, with sliders in both, and `check_eggs.mjs`. They only open. (2026-12-24, branch `museum-egg-room`)
- **A punchier flamethrower:** it catches with a bang, surges, its flames are drawn out over a white-hot root, sparks linger, the nozzle glows and cools with a wisp of smoke, the edges of your view glow and its light wanders. All with sliders. (2026-12-24)
- **A flamethrower,** in the game and walking inside the viewer: seven layers of particles, light on the room and your arm, shake and kick, from one set of numbers, with sliders in both. It touches nothing yet. (2026-12-24)
- **Walking inside as in the game.** First person with the mouse locked, a reticle, Roblox's walk and jump, an animated R15, and the game's own arm holding the flashlight or a key. (2026-12-24)
- **A page for the monster's behavior** ("Monster", or `#monster`): its behavior tree as it runs, how much of the night each behavior takes, and every one of its numbers and moves to change, those in lists too. The flow diagram can be hidden. `sim.mjs` reports the same time per behavior. (2026-12-24)
- **Comparing variations from the command line** (`sim.mjs`): pacing, difficulty and economy of two or more sets of rules on the same museums with the same luck, how sure each difference is, goals, odd nights, and a link that plays any of them live in the viewer. Nights take 40% less time, and finished museums are kept in files. (2026-12-23)
- **Three lives and spectating in the game** (`LivesService`, `SpectateController`, `LivesHud`): you come back after 5 seconds in a room you know, away from the monster; out of lives you watch the others, then the monster. If nobody makes it back, the night pays nothing. (2026-12-23)
- **One answer to "which room is this?"** (`RoomService`): ZoneRoot zones cut from the real floors, for the monster, the paintings and coming back. (2026-12-23)
- **Arms that hold the flashlight and keys,** by IK, with your forearm in view, drawn over the world in a ViewportFrame so that walls never cut into it. Poses are in `HoldConfig`. (2026-12-23)
- **No references to assets the game may not load:** package ids, old sound ids, one painting, the spiders. (2026-12-23)
- **Rain that stays outside,** fitted to the space at each pane. (2026-12-23)
- **The generator and the monster in Roblox,** as one shared copy in Luau that the viewer runs too. (2026-12-23)
- **Steadier way over stepped ceilings:** where one comes down towards a wall, the ball hangs lower. (2026-12-23)
- **One list of moves,** with a panel to switch, weigh and time each. (2026-12-23)
- **Never the same twice, and it learns habits:** hiding, ways out, looking up. (2026-12-23)
- **Three new scares:** a dart across a doorway, a limb round the door frame, following overhead. (2026-12-23)
- **Simulated players who do odd things,** such as looking for the monster or teasing it. (2026-12-23)
- **Pay by what each restored, and a monster that goes for who did the most or the least.** Both off until chosen. (2026-12-23)
- **Harder in more ways as the night goes on:** more scares, further senses, sight all round at the end. (2026-12-23)
- **Fierce and wild groups of rooms, and a monster bolder with every room discovered.** (2026-12-23)
- **Faster the stronger it gets:** its speed grows with the night and with every painting; its slow spells don't. (2026-12-23)
- **Chased while it only scares, it runs** until they lose sight of it, by ways they can't cut off. (2026-12-23)
- **Lying in wait on a ceiling** in the next room: it drops on whoever comes in, or scurries off, always if they look its way. (2026-12-23)
- **Hauling and climbing only where a player sees it.** (2026-12-22)
- **Watch a simulated night in 3D,** beside the map, as it happens. (2026-12-22)
- **Terror only scares:** purple while it does, and whoever comes into its sight makes it scurry away. (2026-12-22)
- **Terror: a director of its own.** It shows itself from the next room and scurries off when looked at, or makes the lights flicker from there; first of all in the night, before it hunts. (2026-12-22)
- **Away means on the move,** to other parts of the museum. (2026-12-22)
- **A vision cone for each player** on the simulator's map. (2026-12-22)
- **No idling when sent away, and a wider search round a hint.** (2026-12-22)
- **A monster that doesn't walk in straight lines.** It drifts, and swings wide round corners. (2026-12-22)
- **A crew that keeps clear of the monster** in the simulator: flickering lights make them leave, and they work where it isn't. (2026-12-22)
- **A monster that keeps moving.** It remembers what it has looked at, prowls while it is away, and no longer looks back and forth in an empty room. (2026-12-22)
- **The real monster in the night simulator**, with its eyes, ears and plans on the map and sliders for its numbers; it no longer goes straight at people. (2026-12-22)
- **Locked rooms with coloured keys**, each hidden in an alcove behind a painting in a room next door; on the plan, in 3D and in the simulator. (2026-12-22)
- **A monster you see coming.** It grabs only from in front and never stays long on your heels: it runs past, goes round or stops. In the simulator too. (2026-12-22)
- **Watching the others when out of lives, and rules for keeping the museum**, in the simulator. (2026-12-22)
- **3 lives at most, pacing and 10-minute nights in the simulator**, with a chart of how the night builds. (2026-12-22)
- **Balanced rules in the simulator**, by crew size, and everyone kept to the floor at the game's speeds. (2026-12-22)
- **Respawn in a discovered room without the monster**, in the simulator. (2026-12-22)
- **A legend for the simulator**, on the map and in the diagram. (2026-12-22)
- **Player lives in the simulator.** Each catch costs one; out of lives, a player doesn't come back. (2026-12-22)
- **A night simulator.** A live map and a Machinations diagram of the night, with 200 nights of each plan played at once. (2026-12-22)
- **Pretend players with a plan.** Greedy, careful, and one who leaves after a set number of paintings. (2026-12-22)
- **Rules to try before building them.** Fees lost when caught, a monster that gets bolder, big paintings that slow you down. (2026-12-22)
- **Dangling like a jellyfish.** From a ceiling it lets a few limbs hang to just above the floor and waits for someone to walk into them. (2026-12-22)
- **Ceilings.** It hauls itself up to one, goes along it, and drops to carry on below; it passes through lamps and hanging models. (2026-12-22)
- **Hauling itself along walls.** Now and then it stops at a long straight, grapples the walls and pulls itself down it. (2026-12-22)
- **A longer grab.** From 24 studs, was 16. (2026-12-22)
- **Faster limbs and sight cones.** About 40% less work a step in the museum, and no more hitch each time the cones are redrawn. (2026-12-22)
- **Lights flicker from further off.** 60 studs, was 35. (2026-12-22)
- **Lights that flicker near the monster,** in both levels, with the game's own flicker. (2026-12-22)
- **More limbs that move it.** Twice the legs, front limbs that grab and haul, and the rest rowing in waves. (2026-12-22)
- **Momentum.** Rushing, it is clumsy: it runs on, skids, swings wide of turns into other rooms and bounces off what it hits; walking, it keeps to its path. (2026-12-22)
- **It reacts the moment it sees you,** resting or not. No filling up. (2026-12-22)
- **No more standing still while away.** It comes back even if someone stays near it. (2026-12-22)
- **Arms that go over steps and ledges** instead of through them, when the player is higher or lower. (2026-12-22)
- **A faster, less predictable monster.** Rushes and slow spells, snap turns, dead stops, climbs in a chase, a grab on the run and fake grabs. (2026-12-22)
- **A view of the navmesh.** Where the monster can go, where only the player fits, what is closed off, and the climb links, in both levels. (2026-12-22)
- **The ball monster in the museum.** Hunt and a player you send about with a click, in the open level or any new one. (2026-12-22)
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
- **Taking the proving grounds out of the viewer.** It stays, with its checks, but new monster work happens in the museum and the simulator. (2026-12-22)
- **A hint at the painting that hides a key** (a crooked frame, a scratch in the key's colour, a hollow sound). Keys stay secret: they are found by taking paintings down. (2026-12-22)
- **EXIT signs.** Only room names on the door signs. (2026-12-21)
