// New museums for checks and measurements in Node, made as the viewer's "New level" does.
//   const L = fitOut(await makeLevel(seed, rooms), W, art)   W: walls.js; art: await artList(), or left out for bare walls
import { execFile } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const HERE = new URL('.', import.meta.url).pathname
const python = (code, ...args) => new Promise((done, fail) => execFile('python3', ['-c', `import sys, json\nsys.dont_write_bytecode = True\nsys.path.insert(0, sys.argv[1])\nimport server, generate, levels\n${code}`, HERE, ...args], { maxBuffer: 1e8 }, (e, out) => e ? fail(e) : done(out)))

export async function makeLevel(seed, rooms) { // -> the layout, as text; the open draft isn't touched
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'museum-'))
  try {
    return await python(`server.DRAFT, seed, rooms = sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
flat = generate.to_lua(open(server.GAME).read(), seed, rooms)
server.write_draft(flat)
server.write_draft(levels.write(flat, levels.Levels(server.plan()).choose(seed, generate.ZONE)))
print(json.dumps(server.layout()))`, path.join(temp, 'draft.lua'), String(seed), String(rooms))
  } finally { fs.rmSync(temp, { recursive: true }) }
}
export const artList = async () => JSON.parse(await python('print(json.dumps(server.art()))'))
export function fitOut(L, W, art) {
  L.walls = W.wallsOf(L); L.windows = W.windowsOf(L); L.floors = W.floorsOf(L.walls); L.roofs = W.roofsOf(L)
  const { spots, way } = W.propGrid(L, L.walls, L.floors)
  Object.assign(L, { props: spots, way, signs: W.signsOf(L) })
  L.lights = W.roomLights(L, true)
  L.examples = W.exampleProps(L).props
  if (art) { L.hung = W.hangArt(L, art); L.locks = W.locksOf(L) }
  return L
}
