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

### The helmet
- **The suit on everyone else.** You only see your own helmet from inside; the other players still look like themselves. A suit and helmet on every body would match it. (2026-12-26)
- **Your tools on the neck ring.** Small lit marks for what you carry, in place of the tool bar at the bottom of the screen. (2026-12-26)
- **Wipe the glass.** Webs, breath and soot stay on it until you wipe it with your arm, which takes your light off the room for a moment. (2026-12-26)

### A night in acts
The order to play a night in, so that it has a goal, a build-up, a climax and a reward. Easels in the generated museum come first; nothing below works without them. (All 2026-12-25)
- **A work order.** Each night asks for a short list of paintings by crew size, not all of the museum. Filling it is winning the night; more is extra pay. Rule: its paintings hang in rooms that can be reached, most of them in open ones.
- **The ride as the briefing.** The elevator's ride shows tonight's order and the rooms it is in.
- **A first painting that teaches.** One of the order hangs in or next to the Lobby, with an easel by it, for the quiet start.
- **A star painting behind a locked door.** The last of the order hangs in a locked room, so that the key matters. Rule: its key is behind a painting of the order.
- **An escape.** Lifting the star painting sets off the alarm: lights fail, the monster is at full strength and the crew runs for the elevator. Never before the rest of the order is up.
- **Leave or stay.** Once the order is filled the lever pays in full; staying longer pays more, against a monster that keeps getting bolder.
- **Tools found, not given.** The flamethrower waits somewhere on the way to the star painting; the first use for it is the Hatchery.
- **Nights that add up.** The kept museum opens wing by wing over about five nights, each with a new threat or tool, and the last one restores its centrepiece.

### Puzzles
For all of them: made from the museum's seed and always solvable, about a minute each, can be left and picked up again in a chase, one player is enough, and a mistake makes a noise the monster hears. Nothing may be told by sound or color alone. (All 2026-12-25)
- **Signs under the webs.** Each painting of the work order shows one symbol once it is clean; together they open the star painting's room. Needs easels. Rule: the symbols hang in rooms that can be reached without that door. (suggested first)
- **The cast's routine.** The Theater's three figures play a few moves in turn, each with a light; repeat them on three levers by the stage. Uses their show tapes. Rule: the levers stand in sight of all three.
- **Power to a wing.** A dead wing needs fuses carried to its box, which light it room by room; the hum draws the monster. Rule: the fuses are outside the wing.
- **The mixed-up gallery.** The labels in one gallery are right and its paintings are not; hang each by its own label. Rule: one room, 3 to 5 paintings of one size, each with a title or artist that can be told from the picture.
- **A light for the statue.** Turn two or three mirrors so that a spotlight reaches a statue's eyes. Rule: checked for a clear line at one setting, clear of props and lamps.
- **Trap the swarm.** Something is needed from the Hatchery: wake the eggs, lead the spiders into a side room and shut the door on them. Rule: the Hatchery has a room with a door near it.
- **Two at once.** Two switches far apart, held together; alone, each stays on for a while. Rule: the way between them can be walked in that time.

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


### The Hatchery's spider and egg
- **Doors on more rooms.** Only locked rooms and the lift have doors that shut, so most of the museum has nowhere to keep the swarm out: a door on 1 in 3 staff rooms, say, or shutters on the Hatchery's own doorways. (2026-12-25)
- **The swarm draws the monster.** Its noise round a player brings the ball monster to look, so a woken egg room is a danger and not only a fright. (2026-12-25)
- **A dozen to an egg.** Five fit over the rim at once; twelve would come in two or three waves, off the lift. It makes the pouring last longer, not the swarm bigger (200 at most). (2026-12-25)
- **A shut door is not safe for ever.** An unlocked room can be shut from inside now, which keeps the ball monster out too: a safe room. The monster could batter it open after a while, or it could stay shut only for so long. (2026-12-25)
- **Fewer spiders on a phone.** How many are drawn whole and simply (`Near`, `Middle`) by what a device can do, or by its frame time. Not measured on a phone yet. (2026-12-25)
- **What the leap does to a player.** The spider takes hold of a face for a second and lets go; nothing happens to the player yet. A covered screen while it holds, a struggle to pull it off, a hit, or a noise that brings the ball monster. (2026-12-25)
- **A reason to go into the Hatchery.** In two simulated nights of three players (museums 12 and 38, 15 rooms, 23 minutes each) the crew spent 20 and 0 seconds in it and no egg hatched: it has nothing to work on. A painting or two inside, an easel, or a key among the eggs would send them past the broods. (2026-12-25)
- **A turn tape.** Every walking tape goes straight; each side's rowing bars are on their own valves so it could turn by rowing one side only, and no tape does yet. (2026-12-25)
- **Its feet scrub** while both sets of legs are down at once (about 14 mm a step): a shorter overlap in the gait, or a lift that clears the floor sooner. (2026-12-25)
- **A spider that misses.** A leap aimed at a player who has moved finds nothing to hold: it comes down open, a short stagger tape, and a window to step on it. (2026-12-25)
- **Eggs that refill.** An empty egg's lift goes down and a new brood comes up from under the floor after a while, with its lamp telling which are loaded. (2026-12-25)
- **The lamp as a warning.** The seams pulse faster the nearer a player is, and flash as the lift comes up, so a room of eggs can be read from the door. (2026-12-25)
- **Brood copies that are lighter to draw.** The egg's page draws three full spiders (about 450 meshes each); a plainer copy for the brood would keep the page fast on a laptop. (2026-12-25)

- **Sleeping eggs that pulse.** The `sealed` tape has the lamp breathing through the seams; the game and the viewer hold a shut egg still and dark, so a room of them only comes alive near a player. (2026-12-25)
- **Bigger eggs.** One petal swings out to 2.11 studs for a moment, 6.6 seconds into the hatch, which keeps every egg to about 0.9 of the model's size in a 4-stud tile. Trimming that one move on the tape would let them fill their tiles. (2026-12-25)
- **A brood that leaves the Hatchery.** They keep to the lines between whole tiles of their own room; the doorways and the rooms beyond have no lines yet. (2026-12-25)

### The Theater's cast
- **Hits in the night simulator.** The crew there neither runs from the cast nor loses health to them, so its numbers can't say yet how much harder they make a night. (2026-12-25, suggested next)
- **A sign that one has hit you, or is close:** the edges of the view red, or a tune that comes nearer, in the game as in the viewer. (2026-12-25)
- **Burning one on the stage makes it come for you,** instead of playing on. (2026-12-25)
- **They can't reach somebody who stands on the stage or a seat row.** A step up for them, or an attack that reaches. (2026-12-25)
- **The viewer drawing the game's plain copies of the cast.** It still draws the teardown's detailed models on the stage (at the generator's places); the game draws about 150 plain parts each from the figure files. `figure_view.mjs` could draw those here too, as it does the eggs and spiders, so the two look alike. (2026-12-25)
- **Colliders round the cast,** and their place in the ball monster's map: players and the monster go through them in the game. (2026-12-25)
- **The cast's damage as falling pieces in the game.** The debug window's damage stage hides a stage's costume; on the teardown page the pieces are thrown off and fall. (2026-12-25)
- **A shadow for each figure.** Their 150 parts cast none in the game, to keep the Theater cheap; a few big ones could, as the eggs' ten biggest do. (2026-12-25)
- **It runs out of air.** Every move costs air from its receiver (the show uses 14.8 litres a loop). After a burst of moves it stands still while the compressor fills it again: the players' window to get past, and something to hear. (2026-12-25)
- **A cast: The Late Greats.** A band of extinct animals on the one stage, the dodo out front, each with its own rows on the tape, such as a great auk, a thylacine and a mammoth. (2026-12-25)
- **Their names.** "Dodsworth" is only a working name for the dodo; the owl usher and the maestro have none. (2026-12-25)
- **A part for each in the game.** The owl usher as a sentry that does not chase: it watches from where it stands, its torch's beam is what finds a player, and being found calls the others. The maestro as the chaser (4 studs a second against the dodo's 2.5), and the dodo as the one that waits on its stage. (2026-12-25)
- **A torch that lights.** The owl's torch is a lamp on a wrist; a real spotlight from it in the viewer and in Roblox, and a relay row on its tape to switch it. (2026-12-25)
- **The cast plays one piece.** Their show tapes are one length and keep time but were written apart; the maestro's beat could cue the dodo's bars and the owl's hoots, and a figure that has left the stage would leave a hole in the number. (2026-12-25)
- **A tilt for the maestro's head and a tail for the owl:** each was left out to keep to 20 valves, the rows the page's tape has room for. (2026-12-25)
- **The page for all three at once:** the teardown page shows one figure at a time; a STAGE view with the whole cast performing together. It is 1015 KB now, 9 KB under the skill's limit. (2026-12-25)
- **It walks slowly: 1.8 studs a second roaming, 2.5 running.** That is what its cylinders and a 0.3 m thigh give, against a player's 16. The game can scale its stride, give it longer legs, or make it an ambusher that is only dangerous close up and leave the chasing to the ball monster. (2026-12-25)
- **Balance and sway.** Its walk plants a foot and moves over it, but nothing works out whether it would fall: no weight shift from side to side, no lean into a run. A sway cylinder at the hips would be one more tape row. (2026-12-25)
- **Damage that breaks things, not only uncovers them:** a valve that sticks open, a cylinder that leaks its air away, a limp from a knee that no longer straightens. Each is a row forced on or off, or a slower cylinder. (2026-12-25)
- **Pieces that stay where they fall,** as props on the Theater's floor, instead of vanishing. (2026-12-25)
- **Its air per tape against its receiver:** the attack from stunned takes 11.7 litres in 3 seconds; a check that every tape fits what its tank holds, once the tank has a size. (2026-12-25)
- **Turning.** Every walking tape goes straight ahead; a turn needs one leg to step shorter than the other, or the body turntable used under a planted foot. (2026-12-25)
- **An attack for each stage of damage as well:** the less costume it has left, the less it holds back. Built once by mistake and taken out again; a wing beat with the bare spar was the one move that found no behavior. (2026-12-25)
- **Attacks that keep moving:** the ram from a run plants and crouches first; an attack tape with the gait's rows under it would hit at a run. (2026-12-25)
- **A stage in every Theater.** 2 of the 8 Theaters tried got none (the one in the open draft, and seed 6 with 31 rooms), so the mascot has nowhere to stand there. (2026-12-25)
- **The cast as enemies in Roblox:** what picks between their tapes, what damages them, a block to walk into and a place in the monster's map. They stand on the stage and perform; nothing else. Doorways need checking for the dodo, 7 studs tall and 5.4 wide with its wings up, and for the maestro, 8 studs tall. (2026-12-25)
- **Solid in the viewer.** It is only drawn: whoever walks inside goes through it, and so would the ball monster. (2026-12-25)
- **A film of the teardown's tour,** recorded frame by frame as the skill does it. It needs Playwright's Chromium and `ffmpeg`, which are not installed. (2026-12-25)
- **Its sounds:** a valve's click, a cylinder's hiss and the compressor, recorded ones only. (2026-12-25)
- **Bolder show moves.** The tape is 8 bars written by hand; a second song, or a move where it leans out over the edge of the stage. (2026-12-25)

### In the game
- **What a Hatchling does to you.** It shrieks and the ball monster comes; or it leaps at whoever stands too long by its egg, and slows them or costs a life; or fire and the flashlight drive it back. (2026-12-24)
- **Hatchlings built from the limb library,** as the ball monster is: an avatar's head on six arms. (2026-12-24)
- **Hatchlings in the night simulator,** so that what they do to a night can be compared with `sim.mjs` once they do something to players. (2026-12-24)
- **Eggs, spiders and the stage on the held map.** The simulator's own map shows them; the Map tool shows only rooms, you and the other players, here and in the game. (2026-12-25)
- **A simulated crew that minds the spiders.** They walk past eggs and the swarm as if neither were there. (2026-12-25)
- **More seats in small Theaters.** With the stage in the middle and four doors, the ways take most of the floor: one to four seat rows. Chairs, or a larger least size for the Theater. (2026-12-25)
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
- **Flames that stop at walls.** They burn nothing behind one, but are still drawn through it. (2026-12-25)
- **Webs that burn off a painting** before the canvas does: quick, but it costs some of its worth. (2026-12-25)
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

### The web on a face
- **Pull it off a friend.** Someone beside you holds a key to tear the web off your face, faster than you can alone, so a group has a reason to stay together. (2026-12-25)
- **Burn it off, at a price.** A teammate's flamethrower clears your face at once but chars the paintings nearby. (2026-12-25)
- **The night's crew get stuck too.** In the simulator they are never held up when wrapped, so it can't yet say how much harder this makes a night. (2026-12-25)

## Done
- **Fire that does something:** paintings char and lose their worth, spiders burn, the ball monster runs, the Theater's cast lose their costume, and walls and floors keep the marks all night. In Chapter 1 and the level viewer, by the same Luau. (2026-12-25)
- **The Theater's cast as enemies:** off, performing, patrolling the museum and attacking, in Chapter 1, the 3D view and the night simulator's map. (2026-12-25)
- **Feature clips from Studio:** one command puts the player before a feature and films it (`tools/studio-checks/demo.md`). (2026-12-25)
- **The space suit's helmet:** you look out of a glass sphere in a worn frame that sways with your head, with a heart, a compass and a warning lamp on its neck ring; the web is spun on its glass, and lost lives crack it. In Chapter 1 and the level viewer, by the same Luau (`check_helmet.mjs`). (2026-12-26)
- **The swarm:** every egg bursts as you pass and lets out five spiders, up to 200, that hunt you through the whole museum over floors, walls and ceilings, in Chapter 1 and the level viewer. They only frighten. Fire kills them, and a shut door stops them; an unlocked room can be shut from inside. `check_swarm.mjs` and `check_wire.mjs`. (2026-12-25)
- **The cast, the spider and its egg in the game:** one Luau tape machine for all five figures (`Shared/Machines`), written out of the teardown and checked against it (`check_machines.mjs`); the riveted egg in place of the old one, a brood of three spiders in place of the Hatchling (they spring out, walk the lines between the tiles and leap at a face), and the cast of three on the Theater's stage, in Chapter 1 and the level viewer. Plain parts built by code; nothing uploaded. (2026-12-25)
- **The Theater's mascot, a pneumatic dodo:** a teardown page that runs its show tape and takes it apart (`tools/animatronic`), and the same figure on every stage in the viewer, with a check of its reach. Not in the game. (2026-12-25)
- **The rest of the cast: an owl usher and a maestro,** on the dodo's machine and kit (`machine.js`, `rig.js`): each with 20 valves, 17 joints, legs that walk, a tape to every behavior and an attack from each, and five stages of damage; all three on every stage in the viewer, and each on the teardown page under THE CAST. `check_mascot.mjs` covers all three, and `check_clipping.mjs` boxes each where it stands. (2026-12-25)
- **The mascot's tapes, legs and damage,** on its teardown page: a tape to every behavior (show, after hours, search, roam, run, stunned) and an attack from each, every one with its own tempo, looping or played once; hip and knee cylinders and feet that plant without sliding; costume that is knocked off in 5 stages over the frame; the tape edited cell by cell, kept in the browser, and copied out as a Luau table; `check_mascot.mjs` checks every tape. The viewer's stage still plays the show. Not in the game. (2026-12-25)
- **Faster checks:** one command for all of them (`check_all.mjs`: quick, changed, full), Studio's repeat jobs as one call each (`tools/studio-checks`), and museums made about a quarter faster (the rain rule), in Roblox too. (2026-12-25)
- **A frame round upright roof glass:** the Lobby's raised lantern (and sawtooth roofs) looked open at the sides in Roblox; rails and posts now, in the viewer too. (2026-12-24)
- **The monster's grab in Roblox:** what each shot caught could not be written (the ball held too many attributes) and its step stopped; its limbs' state is on children of the ball now (`BallState.lua`). (2026-12-24)
- **Camera culling:** eggs, Hatchlings, lamps, lamp shadows, the ball monster's limbs and other players' arms are no longer moved while the camera can't see them (`ViewCull`, F4 "Culling"). (2026-12-24)
- **Code audit against the house rules:** long arm and feeler routes no longer error; one developer check for all tuning remotes; leaks with every respawn and streamed-in painting closed; hide sounds come from the hiding spot. (2026-12-24)
- **Night checks that hold in any museum:** following overhead no longer stops when the player stands still, the Dart waits 16 seconds instead of 8, pay is compared by its mean, and the limits on scares and Darts fit what many museums give. (2026-12-25)
- **Room names on the maps:** on the Map tool, in the game and the 3D view, and larger on the flat map. (2026-12-25)
- **The Map tool in the 3D view:** number 3 while walking inside, the game's own sheet, plan, picture and numbers. (2026-12-25)
- **The Theater's cast half as large again, on a stage in the middle of the room,** with the ways and the seats round it. (2026-12-25)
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
- **Real skins for the animatronics.** Built: each costume is smooth meshes made in code (EditableMesh, nothing uploaded) from the teardown models' own shapes, and fire eats ragged holes in them. The spiders and the eggs have them too. A published game needs "Allow Mesh / Image APIs" switched on. (2026-12-25)

## Turned down
- **Taking the proving grounds out of the viewer.** It stays, with its checks, but new monster work happens in the museum and the simulator. (2026-12-22)
- **A hint at the painting that hides a key** (a crooked frame, a scratch in the key's colour, a hollow sound). Keys stay secret: they are found by taking paintings down. (2026-12-22)
- **EXIT signs.** Only room names on the door signs. (2026-12-21)
