// Checks the Map tool's floor plan (src/ReplicatedStorage/Shared/MapPlan.lua), as the game sends and draws it.
//     node check_map.mjs              6 museums: 8, 15 and 31 rooms; a few seconds each
//     node check_map.mjs 3 9 31       seeds 3 to 9, of 31 rooms
// In each museum:
//   - every floor tile of the layout is on the plan exactly once, as its own kind (room, corridor, stairs and which
//     way they climb), whole or cut as the layout cuts it; nothing else is on it;
//   - every wall edge and angled wall is covered by a wall of the plan, and no doorway is;
//   - all of it lies inside the plan, a tile of margin all round;
//   - a place in the world lands on its own tile of the map, and comes back to where it was;
//   - the picture made of it (MapPicture.lua) has the middle of every whole floor tile in that tile's colour, and is
//     clear outside the museum; the sheet the level viewer holds is the game's (MapModel.lua);
//   - every room has its name on it once, as RoomName spells it, at each size the map is shown at; no two names lie
//     over each other, and one larger than the smallest lettering lies on its own room's floor, wholly;
//   - packed for the way to the client and unpacked, nothing has moved by more than 1/32 of a tile.
import fs from 'node:fs'
import { Many, table } from './luau.mjs'
import { createRoblox } from './roblox.mjs'
import { museum } from './make_level.mjs'
import { createHold, HOLD_FILES } from './avatar.mjs'
import { mapMaths, MAP_FILES } from './map_view.mjs'

const here = new URL('.', import.meta.url), FILE = 'ReplicatedStorage/Shared/MapPlan.lua'
const read = files => Object.fromEntries(files.map(f => [f, fs.readFileSync(new URL(`../../src/${f}`, here), 'utf8')])), maths = mapMaths(read(MAP_FILES)), colour = name => maths.config.get(name).arr.join()
const { load } = createRoblox({ sources: read(MAP_FILES) }), Plan = load(FILE), RoomName = load('ReplicatedStorage/Shared/RoomName.lua')
const args = process.argv.slice(2).map(Number)
const jobs = args.length ? Array.from({ length: args[1] - args[0] + 1 }, (_, k) => [args[0] + k, args[2] || 15]) : [[1, 8], [2, 8], [3, 15], [4, 15], [5, 31], [7, 31]]

// The layout as the Luau sees it in the game: only what MapPlan reads.
const lua = L => table([], [
  ['tile', L.tile],
  ['spaces', table(L.spaces.map(s => table([], [['name', s.name], ['kind', s.kind]])))],
  ['floors', table([], [...L.floors].map(([name, list]) => [name, table(list.map(t => table([], [['i', t.i], ['j', t.j], ['y', t.y === null ? false : t.y], ['shape', t.shape ? table(t.shape.map(p => table(p))) : undefined]])))]))],
  ['stairs', table(L.stairs.map(s => table([], Object.entries(s).filter(([, v]) => typeof v !== 'object'))))],
  ['walls', table([], [
    ['edges', table([...L.walls.edges.values()].map(e => table([], [['axis', e.axis], ['i', e.i], ['j', e.j], ['door', e.door ? true : undefined]])))],
    ['slants', table(L.walls.slants.map(s => table([], [['a', table(s.a)], ['b', table(s.b)]])))]])]])
const numbers = (plan, name) => plan.get(name).arr, many = v => v instanceof Many ? v.all : [v]

let failed = 0
const sheet = createHold(read(HOLD_FILES)).sheet(), [w, , long] = maths.config.get('Sheet').arr
if (sheet.hold !== 'Map' || !sheet.parts.some(p => p.name === 'Handle' && p.size[0] === w && p.size[2] === long)) { failed++; console.log('WRONG the sheet in the hand is not the one MapConfig says') }
for (const [seed, rooms] of jobs) {
  const L = museum(seed, rooms, []), wrong = [], say = (bad, text) => { if (bad && wrong.length < 8) wrong.push(text) }
  const plan = Plan.get('Of')(lua(L)), T = plan.get('Tile'), I = plan.get('I'), J = plan.get('J'), wide = plan.get('Wide'), high = plan.get('High')
  const runs = numbers(plan, 'Runs'), cuts = numbers(plan, 'Cuts'), walls = numbers(plan, 'Walls')
  say(T !== L.tile, `a tile is ${T} studs, not ${L.tile}`)

  // What the layout has: every tile's kind, and the cut ones' shapes.
  const want = new Map(), kindOf = s => s.kind === 'Corridor' ? 2 : 1
  for (const s of L.spaces) for (const t of L.floors.get(s.name) || []) {
    let kind = kindOf(s)
    if (t.y === null) {
      const on = L.stairs.find(st => st.name === s.name && (st.axis === 'x' ? t.i >= st.a0 && t.i <= st.a1 && t.j >= st.b0 && t.j <= st.b1 : t.j >= st.a0 && t.j <= st.a1 && t.i >= st.b0 && t.i <= st.b1))
      say(!on, `the stair tile ${t.i},${t.j} of ${s.name} is on no stairs of the layout`)
      kind = on?.axis === 'x' ? 3 : 4
    }
    const key = `${t.i},${t.j},${s.name}`
    say(want.has(key), `the layout has tile ${key} twice`)
    want.set(key, { kind, shape: t.shape, i: t.i, j: t.j })
  }
  // What the plan has. A tile that two spaces share is cut in both, so tiles are counted by kind and shape.
  const whole = new Map(), cut = []
  for (let k = 0; k < runs.length; k += 4) {
    const [j, i0, i1, kind] = runs.slice(k, k + 4)
    say(i1 < i0, `a run of row ${j} goes backwards`)
    for (let i = i0; i <= i1; i++) { const key = `${i},${j}`; say(whole.has(key), `tile ${key} is on the plan twice`); whole.set(key, kind) }
    say(i0 < I + 1 || i1 > I + wide - 2 || j < J + 1 || j > J + high - 2, `a run of row ${j} is outside the plan or in its margin`)
  }
  for (let k = 0; k < cuts.length;) {
    const [i, j, kind, n] = cuts.slice(k, k + 4), points = []
    for (let p = 0; p < n; p++) points.push([cuts[k + 4 + 2 * p], cuts[k + 5 + 2 * p]])
    say(n < 3, `the cut tile ${i},${j} has ${n} points`)
    say(points.some(([x, z]) => x < i - 1e-6 || x > i + 1 + 1e-6 || z < j - 1e-6 || z > j + 1 + 1e-6), `the cut tile ${i},${j} reaches outside its tile`)
    say(i < I + 1 || i > I + wide - 2 || j < J + 1 || j > J + high - 2, `the cut tile ${i},${j} is outside the plan or in its margin`)
    cut.push({ i, j, kind, points })
    k += 4 + 2 * n
  }
  let wholeWanted = 0, cutWanted = 0
  for (const [key, t] of want) {
    if (t.shape) {
      cutWanted++
      const same = cut.find(c => !c.used && c.i === t.i && c.j === t.j && c.kind === t.kind && c.points.length === t.shape.length && c.points.every((p, k) => Math.abs(p[0] - t.shape[k][0]) < 1e-9 && Math.abs(p[1] - t.shape[k][1]) < 1e-9))
      say(!same, `the cut tile ${key} is not on the plan as the layout cuts it`)
      if (same) same.used = true
    } else {
      wholeWanted++
      const kind = whole.get(`${t.i},${t.j}`)
      say(kind === undefined, `tile ${key} is missing from the plan`)
      say(kind !== undefined && kind !== t.kind, `tile ${key} is kind ${kind} on the plan, not ${t.kind}`)
    }
  }
  say(whole.size !== wholeWanted, `the plan has ${whole.size} whole tiles, the layout ${wholeWanted}`)
  say(cut.length !== cutWanted, `the plan has ${cut.length} cut tiles, the layout ${cutWanted}`)

  // Walls: unit edges the plan covers, against the layout's.
  const covered = new Set(), lines = []
  for (let k = 0; k < walls.length; k += 4) {
    const [x0, z0, x1, z1] = walls.slice(k, k + 4)
    lines.push([x0, z0, x1, z1])
    say([x0, x1].some(x => x < I + 1 || x > I + wide - 1) || [z0, z1].some(z => z < J + 1 || z > J + high - 1), `a wall from ${x0},${z0} is outside the plan or in its margin`)
    if (z0 === z1 && Number.isInteger(z0)) for (let i = Math.min(x0, x1); i < Math.max(x0, x1); i++) { say(covered.has(`x,${i},${z0}`), `two walls of the plan lie on x,${i},${z0}`); covered.add(`x,${i},${z0}`) }
    else if (x0 === x1 && Number.isInteger(x0)) for (let j = Math.min(z0, z1); j < Math.max(z0, z1); j++) { say(covered.has(`z,${x0},${j}`), `two walls of the plan lie on z,${x0},${j}`); covered.add(`z,${x0},${j}`) }
  }
  let solid = 0, doors = 0
  for (const e of L.walls.edges.values()) {
    const key = `${e.axis},${e.i},${e.j}`
    if (e.door) { doors++; say(covered.has(key), `the doorway at ${key} is walled up on the plan`) } else { solid++; say(!covered.has(key), `the wall at ${key} is missing from the plan`) }
  }
  say(covered.size !== solid, `the plan walls ${covered.size} edges, the layout ${solid}`)
  for (const s of L.walls.slants) say(!lines.some(l => l[0] === s.a[0] && l[1] === s.a[1] && l[2] === s.b[0] && l[3] === s.b[1]), `the angled wall from ${s.a} to ${s.b} is missing from the plan`)
  say(![...L.walls.edges.values()].some(e => e.door), 'this museum has no doorway to test')

  // The world on the map, and back.
  const point = Plan.get('Point'), world = Plan.get('World')
  let n = 0
  for (const t of want.values()) {
    if (n++ % 37) continue
    const x = (t.i + 0.3) * T, z = (t.j + 0.7) * T, [u, v] = many(point(plan, x, z))
    say(!(u > 0 && u < 1 && v > 0 && v < 1), `tile ${t.i},${t.j} is off the map at ${u}, ${v}`)
    say(Math.floor(u * wide) + I !== t.i || Math.floor(v * high) + J !== t.j, `tile ${t.i},${t.j} lands on tile ${Math.floor(u * wide) + I},${Math.floor(v * high) + J} of the map`)
    const back = many(world(plan, u, v))
    say(Math.hypot(back[0] - x, back[1] - z) > 1e-6, `${x}, ${z} comes back from the map as ${back}`)
  }

  // Its picture, as the game and the level viewer draw it.
  const pic = maths.picture(plan), at = (x, y) => [...pic.bytes.slice((y * pic.wide + x) * 4, (y * pic.wide + x) * 4 + 4)], P = pic.pixels
  say(pic.wide !== wide * P || pic.high !== high * P, `the picture is ${pic.wide} by ${pic.high} pixels for ${wide} by ${high} tiles of ${P}`)
  for (const [key, kind] of whole) {
    const [i, j] = key.split(',').map(Number), got = at((i - I) * P + (P >> 1), (j - J) * P + (P >> 1)), ink = kind === 1 ? ['Room'] : kind === 2 ? ['Corridor'] : ['Stairs', 'Corridor']
    say(got[3] !== 255 || !ink.some(name => colour(name) === got.slice(0, 3).join()), `tile ${key} is ${got} in the picture, not ${ink.join(' or ')}`)
  }
  for (let i = 0; i < wide; i++) for (const j of [0, high - 1]) say(at(i * P + 1, j ? pic.high - 1 : 0)[3] !== 0, `the picture's margin is not clear at tile ${i}`)

  // The rooms' names: on the flat map (tiles), and on screens from a phone's to a large one's (pixels a tile).
  const LEAST = maths.config.get('NameLeast'), MOST = maths.config.get('NameMost'), named = L.spaces.filter(s => s.kind !== 'Corridor'), shown = []
  for (const [scale, least, most] of [[1, 1.7, 3], [2.7, LEAST, MOST], [5.5, LEAST, MOST], [9, LEAST, MOST]]) {
    const labels = maths.labels(plan, scale, least, most), here = `at ${scale} a tile`
    shown.push(labels.length)
    for (const s of named) say(labels.filter(l => l.name === s.name).length !== 1, `${here} ${s.name} is named ${labels.filter(l => l.name === s.name).length} times`)
    labels.forEach((l, k) => {
      say(l.lines.join(' ') !== many(RoomName(l.name))[0] || /[a-z][A-Z]/.test(l.lines.join(' ')), `${here} ${l.name} is written "${l.lines.join(' / ')}"`)
      say(l.size < least || l.size > most, `${here} ${l.name} is ${l.size} large`)
      const [x0, x1, z0, z1] = [l.x - l.wide / scale / 2, l.x + l.wide / scale / 2, l.z - l.high / scale / 2, l.z + l.high / scale / 2]
      for (const o of labels.slice(k + 1)) say(Math.abs(l.x - o.x) * scale < (l.wide + o.wide) / 2 - 1e-6 && Math.abs(l.z - o.z) * scale < (l.high + o.high) / 2 - 1e-6, `${here} ${l.name} and ${o.name} lie over each other`)
      if (l.size > least) for (let i = Math.floor(x0 + 1e-6); i < x1 - 1e-6; i++) for (let j = Math.floor(z0 + 1e-6); j < z1 - 1e-6; j++) say(!want.has(`${i + I},${j + J},${l.name}`), `${here} ${l.name} reaches off its floor at ${i + I},${j + J}`)
    })
  }

  // Packed and unpacked.
  const packed = Plan.get('Pack')(plan), again = Plan.get('Unpack')(packed)
  say(!again, 'the packed plan does not unpack')
  if (again) {
    for (const name of ['Tile', 'I', 'J', 'Wide', 'High']) say(again.get(name) !== plan.get(name), `${name} is ${again.get(name)} after packing, not ${plan.get(name)}`)
    for (const name of ['Runs', 'Cuts', 'Walls']) {
      const a = numbers(plan, name), b = numbers(again, name)
      say(a.length !== b.length, `${name} has ${b.length} numbers after packing, not ${a.length}`)
      say(a.some((v, k) => Math.abs(v - b[k]) > 1 / 64 + 1e-9), `${name} moved by more than 1/64 of a tile in packing`)
    }
  }
  if (again) {
    const list = p => p.get('Names').arr.map(n => [n.get('Name'), n.get('Fits').arr.map(f => f.arr)])
    const a = list(plan), b = list(again)
    say(a.length !== b.length || a.some(([name, fits], k) => name !== b[k][0] || fits.length !== b[k][1].length || fits.some((f, n) => f.some((v, c) => Math.abs(v - b[k][1][n][c]) > 1 / 64 + 1e-9))), 'the names are not the same after packing')
  }
  say(Plan.get('Unpack')(new DataView(new ArrayBuffer(7))) != null, 'a broken packed plan is taken as one')

  failed += wrong.length ? 1 : 0
  console.log(`${wrong.length ? 'WRONG' : 'ok   '} seed ${seed}, ${rooms} rooms: ${wide} by ${high} tiles, ${whole.size} whole and ${cut.length} cut floor tiles in ${runs.length / 4} runs, ${solid} wall edges in ${walls.length / 4} walls, ${doors} doorway edges open; ${packed.byteLength} bytes packed; ${named.length} rooms, names at four sizes: ${shown.join(' ')}`)
  for (const text of wrong) console.log('      ' + text)
}
console.log(failed ? `${failed} museums have a wrong map` : 'the map shows every museum as it is')
process.exit(failed ? 1 : 0)
