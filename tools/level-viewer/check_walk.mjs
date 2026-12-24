// Checks walking inside (walker.mjs, avatar.mjs) against what Roblox does:
//     node check_walk.mjs                 the level open in the viewer, and museums made for it; under a minute
//     node check_walk.mjs 1-6 15          these museums instead: their seeds, and how many rooms
// It walks at 16 studs a second and jumps 7.2 high. In every room of each museum it runs and jumps about for a while,
// and never gets into a wall or a prop, off the floor or out of the building; and it can go through every doorway.
// The R15's joints stay joined however it moves, its feet are on the floor, and its hand reaches what it holds.
import fs from 'node:fs'
import { createHold, EYE, HOLD_FILES, PARTS, pose } from './avatar.mjs'
import { drawing } from './drawing.mjs'
import { artList, museum } from './make_level.mjs'
import { V } from './roblox.mjs'
import { createWalker, JUMP, SPEED, STEP } from './walker.mjs'

let wrong = 0
const need = (ok, say) => { if (!ok) { wrong++; console.log(`WRONG: ${say}`) } }
const stood = (x, y, z) => ({ x, y, z, vx: 0, vy: 0, vz: 0, on: true }), TICK = 1 / 60

// ---- On a bare floor, with a step of 2 studs and one of 9
{
  const blocks = [{ l: 20, r: 40, b: -5, f: 5, low: 0, top: STEP }, { l: 60, r: 70, b: -5, f: 5, low: 0, top: 9.5 }], walker = createWalker({ walls: () => [[90, -50, 90, 50]], blocks: () => blocks, floor: () => 0 })
  for (const tick of [1 / 30, 1 / 60, 1 / 144]) {
    const body = stood(-60, 0, 20)
    for (let t = 0; t < 1; t += tick) walker.step(body, { x: 1, z: 0 }, tick)
    const from = body.x; let time = 0
    for (; time < 1 - 1e-9; time += tick) walker.step(body, { x: 1, z: 0 }, tick)
    need(Math.abs((body.x - from) / time - SPEED) < 0.05, `it walks ${(body.x - from) / time} studs a second at ${Math.round(1 / tick)} frames`)
    let top = 0
    walker.step(body, { x: 0, z: 0, jump: true }, tick)
    for (let k = 0; k < 2 / tick; k++) { top = Math.max(top, body.y); walker.step(body, { x: 0, z: 0 }, tick) }
    need(Math.abs(top - JUMP) < 0.3 && body.on && body.y === 0, `it jumps ${top.toFixed(2)} studs high at ${Math.round(1 / tick)} frames, and ends at ${body.y}`)
  }
  const body = stood(10, 0, 0)
  for (let k = 0; k < 90; k++) walker.step(body, { x: 1, z: 0 }, TICK)
  need(body.y === STEP, 'it does not step up 2 studs')
  for (let k = 0; k < 240; k++) walker.step(body, { x: 1, z: 0 }, TICK)
  need(body.y === 0 && Math.abs(body.x - 59) < 0.01, `it should stop a stud from the high block, and is at ${body.x.toFixed(2)}, ${body.y}`)
  need(Math.abs(walker.clear([80, 4, 0], [1, 0, 0], 50) - 9.5) < 0.01 && Math.abs(walker.clear([50, 4, 0], [1, 0, 0], 50) - 10) < 0.01 && Math.abs(walker.clear([0, 4, 20], [0, -1, 0], 50) - 4) < 0.01, 'it sees the wrong distance')
}

// ---- The body
const read = f => fs.readFileSync(new URL(`../../src/${f}`, import.meta.url), 'utf8'), hold = createHold(Object.fromEntries(HOLD_FILES.map(f => [f, read(f)])))
const gap = (parts, a, p, b, q) => parts[a].times(new V(...p)).plus(parts[b].times(new V(...q)).by(-1)).Magnitude
const tools = [{ grip: hold.fit(hold.flash.get('Grip')) }, ...['Red', 'Blue', 'Yellow', 'Green', 'Purple', 'White'].map(hold.key)]
need(Object.keys(PARTS).length === 16, 'an R15 has 15 parts and its HumanoidRootPart')
need(EYE === 4.5 && Math.abs(pose().Head.Y - 4.6) < 0.01, 'it is not as tall as an R15')
for (let k = 0; k < 400; k++) {
  const how = { time: k * 0.1, stride: k * 0.37, speed: k % 5 * 4, air: k % 7 === 0 ? 1 : k % 7 === 1 ? 0.5 : 0, rise: (k % 9 - 4) * 12 }, parts = pose(how), tool = tools[k % tools.length]
  if (!how.air) for (const x of [0]) { const low = Math.min(...['LeftFoot', 'RightFoot'].flatMap(f => [-0.5, 0.5].map(z => parts[f].times(new V(x, -0.15, z)).Y))); need(Math.abs(low) < 0.09, `its feet are ${low.toFixed(2)} studs off the floor`) }
  hold.reach(parts, tool)
  const joints = [['RightUpperArm', [0, -0.334, 0], 'RightLowerArm', [0, 0.259, 0]], ['RightLowerArm', [0, -0.501, 0], 'RightHand', [0, 0.125, 0]], ['UpperTorso', [1, 0.563, 0], 'RightUpperArm', [-0.5, 0.394, 0]],
    ['UpperTorso', [-1, 0.563, 0], 'LeftUpperArm', [0.5, 0.394, 0]], ['LeftUpperLeg', [0, -0.401, 0], 'LeftLowerLeg', [0, 0.379, 0]], ['RightLowerLeg', [0, -0.547, 0], 'RightFoot', [0, 0.1, 0]]]
  for (const [a, p, b, q] of joints) { const off = gap(parts, a, p, b, q); need(off < 0.002, `${a} and ${b} are ${off.toFixed(3)} studs apart, holding tool ${k % tools.length}`) }
  for (const [name, { x, y, z }] of Object.entries(parts)) need(Math.abs(x.Cross(y).Dot(z) - 1) < 1e-6, `${name} is out of shape`)
}
if (wrong) process.exit(console.log(`${wrong} wrong`) || 1)
console.log('ok    it walks, steps, jumps and holds as in Roblox')

// ---- In museums
const [first, rooms = 15] = process.argv.slice(2), [from, to = from] = first ? first.split('-').map(Number) : [], draw = await drawing(), art = await artList(), { view } = draw
const levels = from ? Array.from({ length: to - from + 1 }, (_, k) => [from + k, +rooms]) : [[new URL('draft.lua', import.meta.url), undefined], [3, 8], [5, 15], [7, 30]]
let dice = 7
const chance = () => (dice = dice * 16807 % 2147483647) / 2147483647
for (const [seed, size] of levels) {
  const L = museum(seed, size, art), T = L.tile, name = size ? `seed ${seed}, ${size} rooms` : 'the open level'
  draw(L)
  const { ground, cam } = view, walker = createWalker(ground), was = wrong
  let far = 0, high = 0, through = 0
  const well = (body, where) => {
    need(ground.floor(body.x, body.z) !== undefined && Number.isFinite(body.y), `${name}: out of the building from ${where}`)
    for (const [ax, az, bx, bz] of ground.walls()) {
      if (Math.min(ax, bx) > body.x + 2 || Math.max(ax, bx) < body.x - 2 || Math.min(az, bz) > body.z + 2 || Math.max(az, bz) < body.z - 2) continue
      const ux = bx - ax, uz = bz - az, t = Math.max(0, Math.min(1, ((body.x - ax) * ux + (body.z - az) * uz) / (ux * ux + uz * uz))), off = Math.hypot(body.x - ax - ux * t, body.z - az - uz * t)
      need(off > 0.8, `${name}: ${off.toFixed(2)} studs from the middle of a wall in ${where}, at ${body.x.toFixed(1)}, ${body.z.toFixed(1)}`)
    }
    for (const { l, r, b, f, top } of ground.blocks()) need(!(body.x > l && body.x < r && body.z > b && body.z < f && body.y < top - STEP - 0.01), `${name}: inside a prop in ${where}`)
  }
  for (const s of L.spaces) {
    view.walk(s.name)
    const body = stood(cam.x, cam.y - EYE, cam.z)
    let way = chance() * 7
    for (let k = 0; k < 15 / TICK; k++) {
      if (chance() < 0.02) way = chance() * 7
      const { x, z } = body
      walker.step(body, { x: Math.cos(way), z: Math.sin(way), jump: chance() < 0.02 }, TICK)
      far += Math.hypot(body.x - x, body.z - z)
      high = Math.max(high, body.y - (ground.floor(body.x, body.z) ?? 0))
      if (k % 6 === 0) well(body, s.name)
      if (wrong > 20) break
    }
  }
  const shut = new Set(L.locks.flatMap(l => l.doors.map(d => d.opening)))
  L.openings.forEach(({ axis, line, s0, s1, a, b }, n) => {
    if (shut.has(n)) return
    const mid = (s0 + s1) / 2 * T, l = line * T, x = axis === 'x', y = ground.floor(...(x ? [mid, l - 2] : [l - 2, mid])), body = stood(...(x ? [mid, y, l - 2] : [l - 2, y, mid]))
    for (let k = 0; k < 20; k++) walker.step(body, x ? { x: 0, z: 1 } : { x: 1, z: 0 }, TICK)
    if ((x ? body.z : body.x) > l + 1.5) through++; else need(false, `${name}: stuck in the doorway from ${a} to ${b}`)
  })
  console.log(`${wrong > was ? 'WRONG' : 'ok   '} ${name}: ${L.spaces.length} spaces, ran ${Math.round(far)} studs, up to ${high.toFixed(1)} over the floor, through ${through} doorways`)
}
if (wrong) console.log(`${wrong} wrong`)
process.exitCode = wrong ? 1 : 0
