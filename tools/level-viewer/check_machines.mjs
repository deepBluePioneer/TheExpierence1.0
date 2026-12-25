// Checks the game's machine figures against the teardown page they are made from (tools/animatronic).
//     node check_machines.mjs            every figure; about 20 seconds
//     node check_machines.mjs spider     only these
// The game's side is Luau, run here as the viewer runs it: Shared/Machines/Machine.lua (the machine), Figure.lua (the
// plain model) and a file of data for each figure, which tools/animatronic/export.mjs writes. For every figure:
//   - its file is what export.mjs would write now, so a change to a model or a tape was exported;
//   - its copy, posed at random, is where the model's own groups are;
//   - every tape: the Luau machine's table is the page's: every joint, how far it walks, turns and rises, when it
//     leaves the floor, takes hold, lets go and lands;
//   - Figure.Parts gives every part where the data, posed here, has it, and what it stands on where the page's
//     machine has its feet.
import fs from 'node:fs'
import * as THREE from './vendor/three/three.module.js'
import { table } from './luau.mjs'
import { createRoblox } from './roblox.mjs'
import { FIGURES, GAME, makePlain } from '../animatronic/plain.js'

const here = new URL('.', import.meta.url), only = process.argv.slice(2)
const plain = makePlain(THREE), wrong = [], say = (bad, text) => { if (bad && wrong.length < 40) wrong.push(text) }
const names = ['Machine', 'Figure', ...FIGURES.map(F => GAME[F.id].file)], path = name => `ReplicatedStorage/Shared/Machines/${name}.lua`
const { load } = createRoblox({ sources: Object.fromEntries(names.map(n => [path(n), fs.readFileSync(new URL(`../../src/${path(n)}`, here), 'utf8')])) })
const Machine = load(path('Machine')), Figure = load(path('Figure'))
const told = [], SOON = 0.015
let tapes = 0, frames = 0

for (const F of FIGURES) {
  if (only.length && !only.includes(F.id)) continue
  const K = F.kin, file = GAME[F.id].file, S = plain.study(F), data = plain.dataOf(S)
  say(plain.fileOf(S, data) !== fs.readFileSync(new URL(`../../src/${path(file)}`, here), 'utf8'), `${file}.lua is not what the model gives now: run node tools/animatronic/export.mjs`)
  const off = plain.worst(S, data)
  say(off > 2e-4, `${F.id}: its copy is ${(off * 1000).toFixed(2)} mm off its model`)

  const def = load(path(file)), M = Machine.get('Of')(def), nJ = K.JOINTS.length, nC = K.CH.length, NI = nJ + nC + 2
  say(M.get('Inputs') !== NI, `${F.id}: ${M.get('Inputs')} inputs, not ${NI}`)
  const input = table(Array(NI).fill(0))
  let worstAng = 0, worstRoot = 0
  for (const id of K.CLIP_IDS) {
    const C = K.CLIPS[id], L = M.get('Clip')(id)
    tapes++
    say(!L, `${F.id} ${id}: the game has no such tape`)
    if (!L) continue
    say(Math.abs(L.get('Len') - C.len) > 1e-9, `${F.id} ${id}: ${L.get('Len')} s long, not ${C.len}`)
    say(Math.abs(L.get('Stride') - C.stride) > 0.012 + 0.02 * Math.abs(C.stride), `${F.id} ${id}: walks ${L.get('Stride').toFixed(3)} m a run, the page ${C.stride.toFixed(3)}`)
    if (K.FLY) {
      say(Math.abs(L.get('Turn') - C.turn) > 0.03, `${F.id} ${id}: turns ${L.get('Turn').toFixed(3)} a run, the page ${C.turn.toFixed(3)}`)
      say(Math.abs(L.get('High') - C.high) > 0.02, `${F.id} ${id}: rises ${L.get('High').toFixed(3)} m, the page ${C.high.toFixed(3)}`)
      // when the page's leaves the floor, holds on and lands
      const first = (from, test) => { for (let i = from; i <= C.N; i++) if (test(C.mode[i])) return i; return -1 }
      const up = first(0, m => m !== 0), held = first(0, m => m === 2), down = up < 0 ? -1 : (() => { let last = -1; for (let i = up; i <= C.N; i++) if (C.mode[i] !== 0) last = i; return last + 1 })()
      const sec = i => i < 0 ? undefined : i * C.len / C.N, near = (a, b) => a === undefined ? b === undefined : b !== undefined && Math.abs(a - b) < 0.05
      say(!near(L.get('Launch'), sec(up)), `${F.id} ${id}: leaves the floor at ${L.get('Launch')} s, the page at ${sec(up)}`)
      say(!near(L.get('Catch'), sec(held)), `${F.id} ${id}: takes hold at ${L.get('Catch')} s, the page at ${sec(held)}`)
      say(!near(L.get('Land'), sec(down)), `${F.id} ${id}: lands at ${L.get('Land')} s, the page at ${sec(down)}`)
    }
    const times = Array.from({ length: 40 }, (_v, k) => (k + 0.37) / 40 * C.len * (C.loop ? 2.2 : 1))
    for (const t of times) {
      frames++
      const P = K.poseAt(id, t), got = M.get('Pose')(id, t, input).all
      // The game keeps a tape at 60 steps a second, the page at 240, and a valve may move a step of the machine
      // apart: a joint in mid-swing is held against the page's just before and after as well (SOON seconds).
      const before = K.poseAt(id, Math.max(0, t - SOON)), after = K.poseAt(id, C.loop ? t + SOON : Math.min(C.len, t + SOON))
      let ang = 0
      K.JOINTS.forEach((j, k) => {
        const all = [before.ang[j.id], P.ang[j.id], after.ang[j.id]], v = input.arr[k]
        ang = Math.max(ang, v - Math.max(...all), Math.min(...all) - v)
      })
      say(ang > 0.03, `${F.id} ${id} at ${t.toFixed(2)} s: a joint is ${ang.toFixed(3)} rad off the page`)
      worstAng = Math.max(worstAng, ang)
      const [x, z, yaw, air] = got, R = P.root
      const root = Math.max(Math.abs(z - R.z), Math.abs(x - (R.x ?? 0)), Math.abs(input.arr[nJ + nC] - R.y))
      say(root > 0.03 + 0.03 * Math.abs(R.z), `${F.id} ${id} at ${t.toFixed(2)} s: it is ${root.toFixed(3)} m from where the page has it`)
      say(Math.abs(yaw - (R.yaw ?? 0)) > 0.06 || Math.abs(input.arr[nJ + nC + 1] - (R.pitch ?? 0)) > 0.35, `${F.id} ${id} at ${t.toFixed(2)} s: turned ${yaw.toFixed(2)} and pitched ${input.arr[nJ + nC + 1].toFixed(2)}, the page ${(R.yaw ?? 0).toFixed(2)} and ${(R.pitch ?? 0).toFixed(2)}`)
      worstRoot = Math.max(worstRoot, root)
      say([...input.arr, ...got].some(v => !Number.isFinite(v)), `${F.id} ${id} at ${t.toFixed(2)} s: not a number`)
      void air
    }
  }
  // its parts: the Luau's, in the world, against the data posed here
  const place = Figure.get('Place')(3, 1, -2, 0.7), scale = 1 / data.Stud, to = new THREE.Matrix4().makeBasis(new THREE.Vector3(Math.sin(0.7), 0, -Math.cos(0.7)), new THREE.Vector3(0, 1, 0), new THREE.Vector3(Math.cos(0.7), 0, Math.sin(0.7))).setPosition(3, 1, -2)
  let far = 0, list
  for (const T of S.tries.slice(0, 6)) {
    list = Figure.get('Parts')(def, table([...T.u]), place, scale, 0, list)
    const mine = plain.partsAt(data, T.u)
    say(list.arr.length !== mine.length, `${F.id}: ${list.arr.length} parts, not ${mine.length}`)
    mine.forEach((p, k) => {
      const q = list.arr[k], at = p.at.clone().multiplyScalar(scale).applyMatrix4(to)
      far = Math.max(far, at.distanceTo(new THREE.Vector3(...q.get('At').arr)), 0.05 * p.up.clone().transformDirection(to).distanceTo(new THREE.Vector3(...q.get('Up').arr)), 0.05 * p.right.clone().transformDirection(to).distanceTo(new THREE.Vector3(...q.get('Right').arr)), Math.abs(p.size[1] * scale - q.get('Size').arr[1]))
      say(q.get('Shape') !== p.shape, `${F.id}: part ${k + 1} is a ${q.get('Shape')}, not a ${p.shape}`)
    })
  }
  say(far > 1e-3, `${F.id}: a part is ${far.toFixed(4)} studs from where its data has it`)
  if (K.feetOf) {
    const out = table([]), T = S.tries[2], th = T.u.slice(0, nJ), feet = K.feetOf(Object.fromEntries(K.JOINTS.map((j, k) => [j.id, th[k]])))
    Figure.get('Contacts')(def, table(th), out)
    let gap = 0
    feet.forEach((f, k) => { gap = Math.max(gap, Math.hypot(f[0] - out.arr[3 * k], f[1] - out.arr[3 * k + 1], f[2] - out.arr[3 * k + 2])) })
    say(gap > 1e-4, `${F.id}: what it stands on is ${(gap * 1000).toFixed(2)} mm from the page's feet`)
  }
  told.push(`${F.id} (${data.Bones.length} bones, ${data.Parts.length + data.Spans.length} parts, ${K.CLIP_IDS.length} tapes; joints within ${worstAng.toFixed(3)} rad, its place within ${(worstRoot * 1000).toFixed(0)} mm)`)
}

if (wrong.length) { console.log(`WRONG: the game's machines\n  ${wrong.join('\n  ')}`); process.exit(1) }
console.log(`ok: the game's machines through ${tapes} tapes and ${frames} frames: ${told.join('; ')}`)
