// The Theater's cast (mascot_view.mjs, tools/animatronic): for each figure, does the model the viewer draws keep to
// the room the clip check gives it, does it fit on the stage beside the others, and does every one of its tapes (a
// tape to a behavior, and an attack to each) hold together? And does the game stand each where this page does?
//   node check_mascot.mjs
// Its stage stands in the middle of the Theater, and each figure is larger than a player and fits through a doorway.
// Each is built here as the viewer builds it and played through every tape, a frame at a time.
import * as THREE from './vendor/three/three.module.js'
import fs from 'node:fs'
import { G, museum } from './make_level.mjs'
import { createRoblox } from './roblox.mjs'
import { CAST } from '../animatronic/cast.js'
import { CAST_STUD as STUD } from '../animatronic/machine.js' // the cast's own: it stands larger than it is modelled

const PLAYER = 5 // studs tall
const wrong = [], said = [], WHOLE = { shell: { head: 1, body: 1, legs: 1 }, explode: 0 }
const [across, deep, , top] = G.PROPS.stage.parts[0]
let frames = 0
for (const F of CAST) {
const { ATTACK_OF, BEHAVIOURS, CH, CLIPS, CLIP_IDS, HEIGHT, HIP, JOINTS, REST, STAGE_CLIPS, legsOf, poseAt, rowsOf } = F.kin, { DAMAGE, REACH } = F
const need = (ok, what) => { if (!ok) wrong.push(`${F.id}: ${what}`) }
const dodo = F.build(THREE, { flat: true })
const size = (pose, part = dodo.root) => { dodo.update(pose, WHOLE); dodo.root.updateMatrixWorld(true); return new THREE.Box3().setFromObject(part, true) }

// At rest it is as tall as it says, and stands on the stage.
const rest = size(REST)
need(Math.abs(rest.max.y - HEIGHT) < 0.06, `at rest it is ${(rest.max.y / STUD).toFixed(2)} studs tall, not ${+(HEIGHT / STUD).toFixed(1)}`)
need(Math.abs(rest.min.y) < 0.002, `its dock is ${rest.min.y.toFixed(3)} m off the stage`)

// Through the tapes it plays on its stage it keeps inside its reach, and uses most of it (a reach far too big wastes
// the stage).
const all = new THREE.Box3()
for (const id of STAGE_CLIPS) {
  need(!CLIPS[id].moves, `${id} is played on the stage, and walks ${CLIPS[id].stride.toFixed(2)} m off its spot`)
  for (let t = 0; t < CLIPS[id].len; t += 1 / 30) { all.union(size(poseAt(id, t))); frames++ }
}
const got = { side: Math.max(-all.min.x, all.max.x), back: -all.min.z, front: all.max.z, high: all.max.y }
for (const [way, most] of Object.entries(REACH)) {
  need(got[way] <= most + 1e-6, `it reaches ${got[way].toFixed(3)} m to the ${way}, past its ${most}`)
  need(got[way] >= most - 0.05, `its reach to the ${way} is ${most} m, and it only gets ${got[way].toFixed(3)}`)
}

// Every tape: its rows are one length; a loop meets its own start; a tape played once ends with every valve shut and
// names the tape that follows; the planted foot never slides, no foot goes through the floor, and the legs the
// figure is built with stand where the tape's sums say.
for (const id of CLIP_IDS) {
  const C = CLIPS[id], rows = rowsOf(id)
  need(CH.every(c => rows[c.id].length === C.steps && /^[x.]*$/.test(rows[c.id])), `${id}: its rows are not all ${C.steps} steps of x and .`)
  need(C.phases[0][0] === 0 && C.phases.every(([from]) => from < C.steps), `${id}: its phases do not start at step 0, or run past its end`)
  if (C.loop) {
    const [a, b] = [poseAt(id, 0), poseAt(id, C.len - 1e-4)]
    for (const j of JOINTS) need(Math.abs(a.ang[j.id] - b.ang[j.id]) < 0.004, `${id}: ${j.name} jumps where the tape loops`)
  } else {
    need(CH.every(c => rows[c.id].at(-1) === '.'), `${id}: it plays once, and ends with a valve still open`)
    need(!!CLIPS[C.next], `${id}: it plays once, and no tape follows it`)
  }
  need(C.moves ? C.stride > 0 : true, `${id}: it walks backward, ${C.stride.toFixed(2)} m a loop`)
  let before, slid = 0, sunk = 0, off = 0
  for (let i = 0; i <= C.N; i++) {
    const p = poseAt(id, Math.min(C.len - 1e-9, i / C.N * C.len)), feet = legsOf(p.ang), on = feet[p.root.planted]
    if (before && before.planted === p.root.planted) slid = Math.max(slid, Math.abs(p.root.z + on.z - before.z))
    before = { planted: p.root.planted, z: p.root.z + on.z }
    for (const f of feet) sunk = Math.max(sunk, f.reach - HIP - p.root.y)
    if (i % 8 === 0) { off = Math.max(off, Math.abs(size(p, dodo.walk).min.y - 0.002)); frames++ } // its soles are 2 mm thick air over the floor
  }
  need(slid < 2e-4, `${id}: its planted foot slides ${(slid * 1000).toFixed(2)} mm between samples`)
  need(sunk < 1e-5, `${id}: a foot goes ${(sunk * 1000).toFixed(2)} mm into the floor`)
  need(off < 0.004, `${id}: the built legs stand ${(off * 1000).toFixed(1)} mm from where the tape's sums put them`)
}

// What it can be doing, and an attack to each: played once on the spot, back to the behavior it came from, and no two
// the same.
for (const id of ['show', 'after', 'search', 'roam', 'run', 'stunned']) need(BEHAVIOURS.includes(id), `it has no ${id} tape`)
const attacks = Object.values(ATTACK_OF)
need(attacks.length === CLIP_IDS.length - BEHAVIOURS.length, 'two attacks are from the same behavior')
BEHAVIOURS.forEach((from, n) => {
  const id = ATTACK_OF[from], C = CLIPS[id]
  if (!C) return need(false, `${from} has no attack`)
  need(!C.loop && !C.moves && C.next === from, `${id}: the attack from ${from} must play once, on the spot, and go back to ${from}`)
  for (const other of BEHAVIOURS.slice(0, n)) need(JSON.stringify(rowsOf(id)) !== JSON.stringify(rowsOf(ATTACK_OF[other])), `${id} is the same attack as ${ATTACK_OF[other]}`)
})
for (const id of STAGE_CLIPS) need(CLIPS[id] && STAGE_CLIPS.includes(CLIPS[id].from ?? id), `${id} is played on the stage, and is not a stage tape or an attack from one`)
need(CLIPS.roam.moves && CLIPS.run.moves && CLIPS.run.pace > CLIPS.roam.pace, `it runs at ${(CLIPS.run.pace / STUD).toFixed(2)} studs a second and roams at ${(CLIPS.roam.pace / STUD).toFixed(2)}`)
const stages = new Set(dodo.pieces.map(p => p.stage))
for (let s = 1; s < DAMAGE.length; s++) need(stages.has(s), `no piece of its costume comes off at stage ${s} of damage`)

// Its stage (PropKinds.lua) holds all of that where it stands, clear of the figures beside it.
const [left, ahead] = F.place
need(Math.abs(left) + REACH.side / STUD <= across / 2, `it reaches ${(Math.abs(left) + REACH.side / STUD).toFixed(1)} studs from the middle of a stage ${across} across`)
need(ahead + REACH.front / STUD <= deep / 2 && REACH.back / STUD - ahead <= deep / 2, `it reaches ${(ahead + REACH.front / STUD).toFixed(1)} studs forward and ${(REACH.back / STUD - ahead).toFixed(1)} back from the middle of a stage ${deep} deep`)
for (const other of CAST) if (other !== F) need(Math.abs(left - other.place[0]) >= (REACH.side + other.REACH.side) / STUD, `it and the ${other.id} can touch: ${Math.abs(left - other.place[0])} studs apart, reaching ${((REACH.side + other.REACH.side) / STUD).toFixed(1)}`)
for (const p of F.PARTS) need(!!dodo.anchors[p.at], `its label ${p.name} points at nothing`)
need(CH.length <= 20 && JOINTS.length <= 17, `${CH.length} valves and ${JOINTS.length} joints are more than the console has rows for (20 and 17)`)
said.push(`the ${F.id} (${+(HEIGHT / STUD).toFixed(1)} studs, ${CH.length} valves, ${JOINTS.length} joints, ${CLIP_IDS.length} tapes with ${attacks.length} attacks) roams at ${(CLIPS.roam.pace / STUD).toFixed(2)} and runs at ${(CLIPS.run.pace / STUD).toFixed(2)} studs a second and reaches ${[got.side * 2, got.back + got.front, got.high].map(v => (v / STUD).toFixed(1)).join(' x ')} studs`)
}
// The show and after hours are one length for the whole cast, so the figures on a stage keep time.
for (const id of ['show', 'after']) { const lens = CAST.map(F => F.kin.CLIPS[id].len); if (Math.max(...lens) - Math.min(...lens) > 1e-9) wrong.push(`the cast's ${id} tapes are not one length: ${lens.map(l => l.toFixed(2)).join(', ')} s`) }
if (!(top > 0)) wrong.push('the stage has no top')

// The game stands them where this page does: its list of the cast (MascotConfig.lua), and a museum's stage (Museum/Cast.lua).
const path = 'ReplicatedStorage/Shared/MascotConfig.lua', members = createRoblox({ sources: { [path]: fs.readFileSync(new URL(`../../src/${path}`, import.meta.url), 'utf8') } }).load(path).get('Cast').arr
if (members.length !== CAST.length) wrong.push(`the game has a cast of ${members.length}, the page of ${CAST.length}`)
for (const member of members) {
  const name = member.get('Figure'), F = CAST.find(F => F.id === name.toLowerCase())
  if (!F) { wrong.push(`the game's ${name} is not in the page's cast`); continue }
  if (member.get('Left') !== F.place[0] || member.get('Ahead') !== F.place[1]) wrong.push(`the game stands the ${F.id} at ${member.get('Left')}, ${member.get('Ahead')} on its stage, the page at ${F.place}`)
  if (!fs.existsSync(new URL(`../../src/ReplicatedStorage/Shared/Machines/${name}Figure.lua`, import.meta.url))) wrong.push(`the game has no ${name}Figure.lua`)
}
// The stage: in the middle of its Theater, with all the ways between the doors joined up round it and a tile clear of it. A
// plain one, one with a doorway in every wall, and a keyhole, whose middle is its neck: there it is in the round part.
const T = 4
let lowest = Infinity // studs from a doorway's floor to its sign, or to its top
for (const [seed, rooms, keyhole] of [[1, 31], [6, 30], [25, 15, true]]) {
  const L = museum(seed, rooms, []), stages = L.examples.filter(e => e.kind === 'stage'), bare = L.spaces.filter(s => s.name === 'Theater' && !stages.some(e => e.room === s.name)), here = `museum ${seed}:`
  if (!stages.length || bare.length) wrong.push(`${here} the Theater has no stage`)
  if (L.cast.length !== stages.length * CAST.length) wrong.push(`${here} ${L.cast.length} figures stand on ${stages.length} stages`)
  for (const s of stages) {
    const room = L.spaces.find(r => r.name === s.room), [x0, x1, z0, z1] = room.box, off = Math.hypot(s.x - (x0 + x1) / 2 * T, s.z - (z0 + z1) / 2 * T), half = s.turned ? [deep / 2, across / 2] : [across / 2, deep / 2]
    if (!keyhole && off > 1.5 * T) wrong.push(`${here} the stage stands ${off.toFixed(1)} studs off the Theater's middle`)
    if (keyhole) {
      const own = new Set(L.floors.get(s.room).filter(t => !t.shape).map(t => `${t.i},${t.j}`)), free = (di, dj) => { let n = 0; while (own.has(`${Math.floor(s.x / T + di * (n + 0.5))},${Math.floor(s.z / T + dj * (n + 0.5))}`)) n++; return n }
      if (off < 2 * T) wrong.push(`${here} this Theater is no longer a keyhole: pick another museum for it`)
      if (Math.min(free(1, 0), free(-1, 0)) * T < half[0] + 2 * T || Math.min(free(0, 1), free(0, -1)) * T < half[1] + 2 * T) wrong.push(`${here} the stage stands too near a wall`)
    }
    const seats = L.examples.filter(e => e.room === s.room && e.kind === 'seat row')
    if (!seats.length) wrong.push(`${here} nobody can sit down before the stage`)
    if (seats.some(e => (s.x - e.x) * e.face[0] + (s.z - e.z) * e.face[1] <= 0)) wrong.push(`${here} a seat row looks away from the stage`)
    const way = L.way.filter(w => w.room === s.room), tiles = new Set(way.map(w => `${w.i},${w.j}`)), doors = way.filter(w => w.door), reached = new Set([`${doors[0].i},${doors[0].j}`])
    for (const k of reached) { const [i, j] = k.split(',').map(Number); for (let di = -1; di <= 1; di++) for (let dj = -1; dj <= 1; dj++) { const next = `${i + di},${j + dj}`; if (tiles.has(next)) reached.add(next) } }
    if (doors.some(d => !reached.has(`${d.i},${d.j}`))) wrong.push(`${here} the ways round the stage do not join the Theater's doors`)
    const near = Math.min(...way.map(w => Math.max(Math.abs((w.i + 0.5) * T - s.x) - half[0], Math.abs((w.j + 0.5) * T - s.z) - half[1])))
    if (near < 1.5 * T) wrong.push(`${here} a way passes ${near} studs from the stage`)
  }
  for (const s of L.signs) if (!s.sides.some(({ room }) => room === 'Elevator')) for (const { n, room } of s.sides) {
    const i = Math.floor((s.x + n[0] * 2) / T), j = Math.floor((s.z + n[1] * 2) / T), floor = L.floors.get(room)?.find(t => t.i === i && t.j === j)?.y
    if (typeof floor === 'number') lowest = Math.min(lowest, s.y0 - floor)
  }
  for (const s of stages) for (const F of CAST) {
    const [left, ahead] = F.place, want = [s.x + s.face[1] * left + s.face[0] * ahead, s.y + top, s.z - s.face[0] * left + s.face[1] * ahead]
    const at = L.cast.find(c => c.figure.toLowerCase() === F.id && c.room === s.room && Math.hypot(c.x - want[0], c.y - want[1], c.z - want[2]) < 1e-6)
    if (!at) wrong.push(`${here} the ${F.id} does not stand at its place on the stage in the ${s.room}`)
    else if (Math.abs(at.fx - s.face[0]) + Math.abs(at.fz - s.face[1]) > 1e-9 || Math.abs(at.face - Math.atan2(s.face[1], s.face[0])) > 1e-9) wrong.push(`${here} the ${F.id} does not face the way its stage does`)
  }
}

// Larger than a player, and yet walking or running they fit through every doorway but the elevator's: 16 studs wide, under the lowest sign.
for (const F of CAST) {
  const figure = F.build(THREE, { flat: true }), all = new THREE.Box3()
  for (const id of ['roam', 'run']) for (let t = 0; t < F.kin.CLIPS[id].len; t += 1 / 15) { figure.update(F.kin.poseAt(id, t), WHOLE); figure.root.updateMatrixWorld(true); all.union(new THREE.Box3().setFromObject(figure.root, true)); frames++ }
  const wide = (all.max.x - all.min.x) / STUD, high = all.max.y / STUD
  if (F.kin.HEIGHT / STUD < 1.5 * PLAYER) wrong.push(`the ${F.id} is ${(F.kin.HEIGHT / STUD).toFixed(1)} studs tall, less than one and a half players`)
  if (wide > 16 - 2 || high > lowest) wrong.push(`the ${F.id} is ${wide.toFixed(1)} wide and ${high.toFixed(1)} high on the move: a doorway is 16 wide and ${lowest.toFixed(1)} high under its sign`)
}

for (const line of wrong) console.log(`WRONG ${line}`)
console.log(`${wrong.length ? `${wrong.length} wrong` : 'ok'}: the cast through ${frames} frames, on a stage ${across} x ${deep} studs: ${said.join('; ')}`)
process.exitCode = wrong.length ? 1 : 0
