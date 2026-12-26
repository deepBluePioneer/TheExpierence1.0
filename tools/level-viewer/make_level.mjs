// Museums for checks and measurements in Node, made by the same Luau as the viewer's "New level" (generator.mjs).
//   const L = museum(seed, rooms, art)       whole; art: await artList(), or left out for bare walls
//   const L = museum(file, undefined, art)   the one in a draft
import { execFile } from 'node:child_process'
import fs from 'node:fs'
import { createGenerator } from './generator.mjs'

const HERE = new URL('.', import.meta.url), SRC = new URL('../../src/', HERE), FOLDER = 'ServerStorage/Museum/'
const files = [...fs.readdirSync(new URL(FOLDER, SRC)).filter(f => f.endsWith('.lua')).map(f => FOLDER + f), 'ReplicatedStorage/Shared/GridConfig.lua', 'ReplicatedStorage/Shared/EggConfig.lua', 'ReplicatedStorage/Shared/EggModel.lua', 'ReplicatedStorage/Shared/EggFeel.lua', 'ReplicatedStorage/Shared/HatchlingConfig.lua', 'ReplicatedStorage/Shared/SwarmMind.lua', 'ReplicatedStorage/Shared/WebStruggle.lua', 'ReplicatedStorage/Shared/WebVeil.lua', 'ReplicatedStorage/Shared/HelmetConfig.lua', 'ReplicatedStorage/Shared/HelmetShape.lua', 'ReplicatedStorage/Shared/HelmetPaint.lua', 'ReplicatedStorage/Shared/HelmetSway.lua', 'ReplicatedStorage/Shared/HelmetReadout.lua', 'ReplicatedStorage/Shared/HatchlingPose.lua', 'ReplicatedStorage/Shared/SwarmWire.lua', 'ReplicatedStorage/Shared/MapPlan.lua', 'ReplicatedStorage/Shared/RoomName.lua', 'ReplicatedStorage/Shared/MascotConfig.lua', 'ReplicatedStorage/Shared/CastMind.lua', 'ReplicatedStorage/Shared/FlameConfig.lua', 'ReplicatedStorage/Shared/BurnConfig.lua', 'ReplicatedStorage/Shared/BurnFeel.lua', 'ReplicatedStorage/Shared/Scorch.lua', 'ReplicatedStorage/Shared/Machines/Machine.lua', 'ReplicatedStorage/Shared/Machines/Figure.lua', 'ReplicatedStorage/Shared/Machines/EggFigure.lua', 'ReplicatedStorage/Shared/Machines/SpiderFigure.lua']
const sources = Object.fromEntries(files.map(f => [f, fs.readFileSync(new URL(f, SRC), 'utf8')]))
// SWAP='[["SwarmMind", "text", "instead"], ...]' changes the game's files for this run only, on no disk: to see a check catch what breaks its rule.
for (const [name, from, to] of JSON.parse(process.env.SWAP || '[]')) {
  const file = files.find(f => f.endsWith(`/${name}.lua`))
  if (!sources[file]?.includes(from)) throw new Error(`SWAP: ${name} has no ${from}`)
  sources[file] = sources[file].replaceAll(from, to)
}
export const G = createGenerator(sources)

export const museum = (from, rooms, art) => G.fitOut(G.layout(typeof from === 'number' ? G.plan(from, rooms) : G.read(fs.readFileSync(from, 'utf8'))), art)
export const artList = () => new Promise((done, fail) => execFile('python3', ['-c', 'import sys, json\nsys.dont_write_bytecode = True\nsys.path.insert(0, sys.argv[1])\nimport server\nprint(json.dumps(server.art()))', HERE.pathname], { maxBuffer: 1e8 }, (e, out) => e ? fail(e) : done(JSON.parse(out))))
