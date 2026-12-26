// Checks that the browser and Roblox make the same museums from the same Luau (src/ServerStorage/Museum).
//   node tools/level-viewer/check_port.mjs [first seed] [last seed] [rooms]   a line for every museum
// In Studio's command bar, with the same seeds, this gives the same lines:
//   local F = require(game.ServerStorage.Source.Museum.Fingerprint) for seed = 1, 3 do print(F.Line(seed, 15)) end
// Put Studio's lines in a file and add its name: then it says which parts of which museums differ.
import fs from 'node:fs'
import { createRoblox } from './roblox.mjs'
import { artList } from './make_level.mjs'

const [first = 1, last = 3, rooms = 15] = process.argv.slice(2, 5).map(Number), file = process.argv[5]
const SRC = new URL('../../src/', import.meta.url), FOLDER = 'ServerStorage/Museum/'
await artList() // brings Artworks.lua up to date
const names = [...fs.readdirSync(new URL(FOLDER, SRC)).filter(f => f.endsWith('.lua')).map(f => FOLDER + f), 'ReplicatedStorage/Shared/GridConfig.lua', 'ReplicatedStorage/Shared/EggConfig.lua', 'ReplicatedStorage/Shared/EggModel.lua', 'ReplicatedStorage/Shared/EggFeel.lua', 'ReplicatedStorage/Shared/HatchlingConfig.lua', 'ReplicatedStorage/Shared/SwarmMind.lua', 'ReplicatedStorage/Shared/WebStruggle.lua', 'ReplicatedStorage/Shared/WebVeil.lua', 'ReplicatedStorage/Shared/HelmetConfig.lua', 'ReplicatedStorage/Shared/HelmetShape.lua', 'ReplicatedStorage/Shared/HelmetPaint.lua', 'ReplicatedStorage/Shared/HelmetSway.lua', 'ReplicatedStorage/Shared/HelmetReadout.lua', 'ReplicatedStorage/Shared/MascotConfig.lua', 'ReplicatedStorage/Shared/Machines/Machine.lua', 'ReplicatedStorage/Shared/Machines/Figure.lua', 'ReplicatedStorage/Shared/Machines/EggFigure.lua', 'ReplicatedStorage/Shared/Machines/SpiderFigure.lua']
const { load } = createRoblox({ sources: Object.fromEntries(names.map(f => [f, fs.readFileSync(new URL(f, SRC), 'utf8')])) })
const Line = load(`${FOLDER}Fingerprint.lua`).get('Line')
const studio = file && fs.readFileSync(file, 'utf8'), parts = line => line.match(/[a-z]+ \d+/g).slice(1)
let wrong = 0
for (let seed = first; seed <= last; seed++) {
  const line = [Line(seed, rooms)].flat()[0]
  if (!file) { console.log(line); continue }
  const theirs = studio.split('\n').find(l => l.includes(`seed ${seed}, ${rooms} rooms`))
  const other = theirs ? parts(line).filter(p => !parts(theirs).includes(p)).map(p => p.split(' ')[0]) : ['not in the file']
  wrong += other.length > 0
  console.log(`seed ${seed}, ${rooms} rooms: ${other.length ? `DIFFERENT: ${other.join(', ')}` : 'the same'}`)
}
process.exitCode = wrong ? 1 : 0
