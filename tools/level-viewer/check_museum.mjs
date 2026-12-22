// Checks the ball monster and the player in museums (museum.mjs, NavHunt.lua):
//     node check_museum.mjs                  12 museums generated for it, of 8, 15 and 30 rooms; under a minute
//     node check_museum.mjs a.json b.json    saved copies of /layout.json
// In each: the solid parts are where the museum's floors and walls are, both can walk to every room and every
// cabinet, and three minutes of hunting a player who walks about, without going through anything or getting stuck.
// Then it grabs someone on the stairs, and no arm goes through a step.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFile } from 'node:child_process'
import { createRequire } from 'node:module'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { createMonster, FILES } from './monster.mjs'
import { museumLevel } from './museum.mjs'
import * as rules from './proving_rules.mjs'
import { V } from './roblox.mjs'

const here = new URL('.', import.meta.url), W = createRequire(import.meta.url)('./walls.js')
const read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
const TICK = 1 / 60, SECONDS = 180, flat = (a, b) => Math.hypot(a[0] - b[0], a[2] - b[2])
// A museum as the server would send it, from its own draft file, so the open level is not touched.
const MAKE = `import sys, json
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import server, generate, levels
server.DRAFT, seed, rooms = sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
flat = generate.to_lua(open(server.GAME).read(), seed, rooms)
server.write_draft(flat)
server.write_draft(levels.write(flat, levels.Levels(server.plan()).choose(seed, generate.ZONE)))
print(json.dumps(server.layout()))`

// Someone half way up the first stairs, and the ball on the floor by either end: its arms go over the steps.
function onStairs(L, data, solid, floors) {
  const { axis, a0, a1, b0, b1, y0, y1 } = L.stairs[0], T = L.tile, sources = Object.fromEntries(FILES.map(f => [f, read(f)]))
  const at = (a, y) => axis === 'x' ? [a * T, y, (b0 + b1) / 2 * T] : [(b0 + b1) / 2 * T, y, a * T], mid = at((a0 + a1) / 2, Math.max(y0, y1) + 3), stood = [mid[0], mid[1] - 20 * rules.cast(floors, mid, [0, -20, 0]).t, mid[2]]
  const near = solid.filter(part => rules.away(part, mid) < 40)
  let deepest = 0, held = 0
  for (const from of [at(a0 - 1.5, y0 + 5), at(a1 + 1.5, y1 + 5)]) {
    const m = createMonster({ data, sources, behavior: 'Hunt', at: data.stations[0].at, player: stood, limbs: true, seed: 5 })
    m.teleport(from)
    m.hunt().config.set('FakeChance', 0)
    for (let n = 0; n < 10 * 60 && m.health() === 100; n++) {
      if (!['Chase', 'Grab'].includes(m.hunt().job)) { const ball = m.ball.props.CFrame.Position.all, to = m.at().map((v, k) => v + (k === 1 ? 3 : 0) - ball[k]), long = Math.hypot(...to); m.brain().set('Look', new V(...to.map(v => v / long))) }
      m.step(TICK)
      deepest = Math.max(deepest, rules.armsInside(m.drawn(), near))
    }
    if (m.health() < 100) held++
  }
  return { wrong: deepest > 0.3 ? [`an arm goes ${deepest.toFixed(1)} studs into something`] : [], text: `grabbed someone on them ${held} of 2 times, arms at most ${deepest.toFixed(1)} into anything` }
}

function check({ L, stairs }) {
  L.walls = W.wallsOf(L); L.windows = W.windowsOf(L); L.floors = W.floorsOf(L.walls); L.roofs = W.roofsOf(L)
  const { spots, way } = W.propGrid(L, L.walls, L.floors)
  Object.assign(L, { props: spots, way, signs: W.signsOf(L) })
  L.lights = W.roomLights(L, true)
  L.examples = W.exampleProps(L).props
  const data = museumLevel(L, W.PROPS, W.CRAFTS), solid = [...data.parts.filter(p => !p.hanging), ...data.cabinets], floors = data.parts.filter(p => p.floor), wrong = [], T = L.tile
  const say = (bad, text) => { if (bad) wrong.push(text) }

  if (stairs) return onStairs(L, data, solid, floors)

  // Under the middle of every tile, its floor; and nothing standing in a doorway.
  let off = 0, eg
  for (const [name, tiles] of L.floors) for (const { i, j, y, shape } of tiles) {
    if (y === null) continue
    const mid = shape ? [0, 1].map(k => shape.reduce((s, p) => s + p[k], 0) / shape.length) : [i + 0.5, j + 0.5], found = rules.cast(floors, [mid[0] * T, y + 3, mid[1] * T], [0, -10, 0])
    if (!found || Math.abs(3 - found.t * 10) > 0.01) { off++; eg = `${name} at ${mid.map(v => v * T)}, ${y}` }
  }
  say(off, `${off} tiles without their floor, as ${eg}`)
  const rooms = L.spaces.filter(s => s.kind === 'Room')
  say(data.stations.length < rooms.length, `no space for the ball in ${rooms.filter(r => !data.stations.some(s => s.name === r.name)).map(r => r.name)}`)

  const sources = Object.fromEntries(FILES.map(f => [f, read(f)])), start = data.stations[0], far = data.stations.reduce((a, b) => Math.abs(flat(a.at, start.at) - 120) <= Math.abs(flat(b.at, start.at) - 120) ? a : b)
  const m = createMonster({ data, sources, behavior: 'Hunt', at: far.at, player: start.at, limbs: false, seed: 5 })
  m.goTo(start.at) // makes the grid it finds its ways on
  const nav = [...data.navs.values()].at(-1), lift = rules.stands(Object.fromEntries(m.config.entries()))
  const BALL = { radius: rules.RADIUS + m.config.get('AgentPadding'), height: rules.RADIUS * 2 + m.config.get('SurfaceGap'), spacing: 4, cost: 1e9 }, PLAYER = { radius: 1.5, height: 5, spacing: 12, cost: 1e9 }
  // The grid must have the walls in it: no way straight through one is found.
  const across = [...L.walls.edges.values()].filter(e => !e.door && e.p && e.q && e.floors[0] === e.floors[1] && e.floors[0] !== null).filter((_, k) => k % 7 === 0).filter(e => {
    const x = e.axis === 'x', mid = [(e.i + (x ? 0.5 : 0)) * T, e.floors[0], (e.j + (x ? 0 : 0.5)) * T], side = k => mid.map((v, c) => v + (c === (x ? 2 : 0) ? 3 * k : 0)), way = nav(PLAYER, side(-1), side(1))
    return way && way.reduce((sum, w, k) => k ? sum + flat(w.p, way[k - 1].p) : 0, 0) < 8
  })
  say(across.length, `${across.length} walls it can walk through, as at ${across[0]?.i * T}, ${across[0]?.j * T}`)
  for (const [who, agent] of [['the ball', BALL], ['the player', PLAYER]]) {
    const cut = data.stations.filter(s => !nav(agent, start.at, s.at)), shut = data.cabinets.filter(c => !nav(agent, start.at, c.exit))
    say(cut.length, `${who} can't get to ${cut.map(s => s.name)}`)
    say(shut.length, `${who} can't get to ${shut.length} of ${data.cabinets.length} cabinets, as the ${shut[0]?.kind} in ${shut[0]?.wall} at ${shut[0]?.exit.map(v => v.toFixed(0))}`)
  }

  m.roam(true)
  const jobs = new Set(), where = p => L.walls.owner.get(`${Math.floor(p[0] / T)},${Math.floor(p[2] / T)}`)
  let deep = 0, at = '', low = 0, still = 0, stuck = 0, stay = '', stood = m.ball.props.CFrame.Position.all, lost = 0, walked = 0, last = m.at(), through = 0, caught = 0, health = 100, ups = 0, hung = 0, before = {}, around, middle = [1e9, 0, 0]
  for (let n = 0; n < SECONDS * 60; n++) {
    m.step(TICK)
    const ball = m.ball.props.CFrame.Position.all, h = m.hunt(), p = m.at()
    jobs.add(h.job)
    if (h.ceiling === 'Up' && before.ceiling !== 'Up') ups++
    if (h.dangling && !before.dangling) hung++
    before = h
    if (h.going && Math.hypot(...ball.map((v, k) => v - stood[k])) < 1) still += TICK; else { still = 0; stood = ball }
    if (still > stuck) { stuck = still; stay = `${h.job} in ${where(ball)} at ${ball.map(v => v.toFixed(0))}` }
    if (p && m.health() > 0 && health > 0 && flat(p, last) < 2) walked += flat(p, last)
    if (m.health() === 0 && health > 0) caught++
    health = m.health()
    last = p
    if (n % 10) continue
    if (!where(ball)) lost++
    if (!m.hidden() && solid.some(o => !o.floor && rules.away(o, [p[0], p[1] + 3, p[2]]) < 0.3)) through++
    if (flat(ball, middle) > 8) { middle = ball; around = solid.filter(o => [0, 2].every(k => Math.abs(o.at[k] - ball[k]) < 16 + (o.turn ? Math.hypot(...o.size) : o.size[k]) / 2)) }
    if (h.job !== 'Grab') for (const part of around) { const into = rules.RADIUS - rules.away(part, ball); if (into > deep) { deep = into; at = `${part.name} in ${where(ball)} at ${ball.map(v => v.toFixed(0))}, ${h.ceiling}` } }
  }
  say(deep > 1, `the ball goes ${deep.toFixed(1)} studs into a ${at}`)
  say(stuck > 4, `stuck ${stuck.toFixed(1)} s: ${stay}`)
  say(lost, `outside the building for ${lost / 6} s`)
  say(through > 2, `the player is in something ${through} times`)
  say(walked < 300, `the player walked only ${walked.toFixed(0)} studs`)
  return { wrong, text: `${data.stations.length} rooms, ${data.parts.length} parts, ${data.cabinets.length} cabinets; ${[...jobs].join(', ')}; caught ${caught}, up to the ceiling ${ups} times, dangled ${hung}, player walked ${walked.toFixed(0)}, at most ${deep.toFixed(1)} into something, stuck ${stuck.toFixed(1)} s` }
}

if (isMainThread) {
  const files = process.argv.slice(2), started = performance.now(), temp = files.length ? null : fs.mkdtempSync(path.join(os.tmpdir(), 'museum-'))
  const jobs = files.length ? files.map(f => ({ name: f, get: async () => fs.readFileSync(f, 'utf8') })) : Array.from({ length: 12 }, (_, k) => ({ name: `seed ${k + 1}, ${[30, 15, 8][k % 3]} rooms`, get: () => new Promise((done, fail) => execFile('python3', ['-c', MAKE, new URL('.', import.meta.url).pathname, path.join(temp, `${k}.lua`), k + 1, [30, 15, 8][k % 3]], { maxBuffer: 1e8 }, (e, out) => e ? fail(e) : done(out))) }))
  let bad = 0
  await Promise.all(Array.from({ length: 7 }, async () => {
    for (let job; job = jobs.shift();) try {
      const layout = await job.get()
      if (!job.stairs && JSON.parse(layout).stairs.length) jobs.push({ name: `${job.name}, on its stairs`, get: async () => layout, stairs: true })
      const { wrong, text } = await new Promise((done, fail) => new Worker(new URL(import.meta.url), { workerData: { layout, stairs: job.stairs } }).on('message', done).on('error', fail))
      if (wrong.length) bad++
      console.log(`${wrong.length ? 'WRONG' : 'ok   '} ${job.name}: ${text}${wrong.map(w => `\n        ${w}`).join('')}`)
    } catch (e) { bad++; console.log(`WRONG ${job.name}: ${e.stack}`) }
  }))
  if (temp) fs.rmSync(temp, { recursive: true })
  console.log(bad ? `${bad} wrong` : 'it hunts in every museum', `(${Math.round((performance.now() - started) / 1000)} s)`)
  process.exitCode = bad ? 1 : 0
} else parentPort.postMessage(check({ L: JSON.parse(workerData.layout), stairs: workerData.stairs }))
