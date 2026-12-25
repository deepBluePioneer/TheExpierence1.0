// The Hatchery's spider and its egg (tools/animatronic/hatchery): do the machines and the models built from them
// hold together, does the leap reach a face, does the dead one end on its back, and does the brood fit its egg?
//   node check_hatchery.mjs
// Both are built here as their teardown page builds them and played through every tape, a frame at a time.
import * as THREE from './vendor/three/three.module.js'
import { STUD } from '../animatronic/machine.js'
import { BODY, FACE, LEGS, PERCH, SPIDER, legAt } from '../animatronic/hatchery/spider-kin.js'
import { FIGURE as S } from '../animatronic/hatchery/spider.js'
import { DECK, EGG, EGGK, RIM_R, radiusAt, tipAt, wakes } from '../animatronic/hatchery/egg-kin.js'
import { FIGURE as E } from '../animatronic/hatchery/egg.js'

const wrong = [], WHOLE = { shell: { head: 1, body: 1, legs: 1 }, explode: 0 }
const need = (ok, what) => { if (!ok) wrong.push(what) }
const deg = (r) => r * 180 / Math.PI
let frames = 0

// ------------------------------------------------------------ the spider
{
  const { CLIPS, CLIP_IDS, BEHAVIOURS, ATTACK_OF, CH, JOINTS, REST, poseAt, feetOf, FLY } = SPIDER
  need(['idle', 'roam', 'hatch', 'dead'].every((id) => BEHAVIOURS.includes(id)), 'spider: it needs a tape for idle, roam, hatch and dead')
  need(Object.keys(ATTACK_OF).length >= 1, 'spider: it has no attack')
  const sp = S.build(THREE, { flat: true })
  const at = new THREE.Vector3()
  for (const id of CLIP_IDS) {
    const C = CLIPS[id]
    need(Object.values(C.rows).every((r) => r.length === C.steps), `spider ${id}: its rows are not one length`)
    for (const k of Object.keys(C.rows)) need(CH.some((c) => c.id === k), `spider ${id}: no valve is called ${k}`)
    if (C.loop) {
      const [a, b] = [poseAt(id, 0), poseAt(id, C.len - 1e-6)]
      for (const j of JOINTS) need(Math.abs(a.ang[j.id] - b.ang[j.id]) < 0.02, `spider ${id}: ${j.id} jumps ${deg(Math.abs(a.ang[j.id] - b.ang[j.id])).toFixed(1)} degrees where the loop meets`)
    } else need(C.next || id === 'dead', `spider ${id}: it plays once and names no tape to follow`)
    // the model stands where the machine says: every foot it draws is where the machine's sums put it, and none is under the floor
    for (let t = 0; t < C.len; t += 1 / 30) {
      const p = poseAt(id, t)
      frames++
      if (p.root.pitch) continue // turned over or nose up: the feet are checked the right way up
      sp.update(p, WHOLE)
      sp.root.updateMatrixWorld(true)
      const feet = feetOf(p.ang)
      LEGS.forEach((_l, k) => {
        sp.feet[k].getWorldPosition(at)
        const [x, y, z] = feet[k]
        const off = Math.hypot(at.x - x, at.y - (y + p.root.y), at.z - z)
        if (off > 0.003) need(false, `spider ${id} at ${t.toFixed(2)} s: foot ${k + 1} is drawn ${(off * 1000).toFixed(1)} mm from where the machine has it`)
        if (!p.root.air && at.y < (C.perch && p.root.y > C.perch / 2 ? C.perch : 0) - 0.004) need(false, `spider ${id} at ${t.toFixed(2)} s: foot ${k + 1} is ${(-at.y * 1000).toFixed(1)} mm under the floor`)
      })
      if (wrong.length > 12) break
    }
  }
  // it walks: roaming and running go forward, straight
  for (const id of ['roam', 'run']) {
    const C = CLIPS[id]
    if (!C) continue
    need(C.pace / STUD > 0.5, `spider ${id}: it only makes ${(C.pace / STUD).toFixed(2)} studs a second`)
    need(Math.abs(C.side) < 0.01 && Math.abs(C.turn) < 0.02, `spider ${id}: it drifts ${(C.side * 1000).toFixed(0)} mm sideways and turns ${deg(C.turn).toFixed(1)} degrees a loop`)
  }
  // every attack: off the floor, legs spread on the way up, its middle at the face at the top with its nose up, it
  // shuts and holds on, lets go and lands on its feet
  for (const [from, id] of Object.entries(ATTACK_OF)) {
    const C = CLIPS[id]
    let top = null, held = 0, spread = 0
    for (let i = 0; i <= C.N; i++) {
      const [y, m] = [C.y[i], C.mode[i]]
      if (m === 2) { held += C.len / C.N; top ??= i }
      if (m === 1 && top === null) spread = Math.max(spread, poseAt(id, (i / C.N) * C.len).ang.open / SPIDER.J.open.theta)
    }
    need(top !== null, `spider ${id}: it never takes hold`)
    if (top === null) continue
    const p = poseAt(id, (top / C.N) * C.len + 0.05)
    const start = poseAt(id, (C.kickAt ?? 0))
    const fwd = p.root.z - poseAt(id, Math.max(0, (C.mode.indexOf(1) / C.N) * C.len - 0.01)).root.z
    need(Math.abs(fwd - FACE[0]) < 0.08, `spider ${id}: it takes hold ${fwd.toFixed(2)} m on, not ${FACE[0]}`)
    need(Math.abs(p.root.y + BODY.centre - FACE[1]) < 0.08, `spider ${id}: its middle takes hold ${(p.root.y + BODY.centre).toFixed(2)} m up, not ${FACE[1]}`)
    need(p.root.pitch > 1, `spider ${id}: its nose is only ${deg(p.root.pitch).toFixed(0)} degrees up as it takes hold`)
    need(spread > 0.9, `spider ${id}: its legs are only ${(spread * 100).toFixed(0)}% open on the way up`)
    need(p.ang.open / SPIDER.J.open.theta < 0.5, `spider ${id}: its legs are not shut round what it holds`)
    need(held > 0.5, `spider ${id}: it holds on for only ${held.toFixed(2)} s`)
    const end = poseAt(id, C.len)
    need(!end.root.air && Math.abs(end.root.pitch) < 0.01 && Math.abs(end.root.y) < 0.01, `spider ${id}: it does not end on its feet on the floor`)
    void start; void from
  }
  // dead: on its back, on the floor, legs curled in, every valve shut, and it stays
  {
    const C = CLIPS.dead, end = poseAt('dead', C.len)
    need(Math.abs(end.root.pitch - Math.PI) < 0.01, `spider dead: it ends turned ${deg(end.root.pitch).toFixed(0)} degrees, not on its back`)
    need(!end.root.air, 'spider dead: it ends in the air')
    need(end.ang.open / SPIDER.J.open.theta < 0.05, `spider dead: its legs end ${(end.ang.open / SPIDER.J.open.theta * 100).toFixed(0)}% open`)
    need(end.bits.every((b) => !b), 'spider dead: a valve is still open at the end')
    need(!C.loop && !C.next, 'spider dead: it should play once and stay')
    sp.update(end, WHOLE); sp.root.updateMatrixWorld(true)
    const box = new THREE.Box3().setFromObject(sp.root, true)
    need(box.min.y > -0.004, `spider dead: it lies ${(-box.min.y * 1000).toFixed(0)} mm into the floor`)
    need(Math.max(box.max.x, -box.min.x) < 0.8 * (S.wide * STUD) / 2, `spider dead: its legs reach ${Math.max(box.max.x, -box.min.x).toFixed(3)} m out, not drawn in`)
  }
  // hatch: from its egg's deck to the floor, over the open petals
  {
    const C = CLIPS.hatch
    need(C.perch === PERCH, 'spider hatch: it does not start on the deck')
    need(Math.abs(poseAt('hatch', 0).root.y - PERCH) < 0.02, `spider hatch: it starts ${poseAt('hatch', 0).root.y.toFixed(2)} m up, not on the deck at ${PERCH}`)
    const [tipR, tipY] = tipAt(EGG.swing * Math.PI / 180)
    let clear = Infinity
    // an open petal, where it is highest (along its middle): a point that was y up the cap is now that far out
    const petal = (r) => EGG.rim + RIM_R - radiusAt(EGG.rim + r - RIM_R)
    for (let i = 0; i <= C.N; i++) if (C.mode[i] === 1 && EGG.ring + C.z[i] >= RIM_R && EGG.ring + C.z[i] < tipR + 0.02) clear = Math.min(clear, C.y[i] - petal(EGG.ring + C.z[i]))
    void tipY
    need(clear > 0.05, `spider hatch: it clears the open petals by only ${(clear * 1000).toFixed(0)} mm`)
    const end = poseAt('hatch', C.len)
    need(!end.root.air && Math.abs(end.root.y) < 0.01 && EGG.ring + end.root.z > tipR + 0.15, 'spider hatch: it does not end on the floor clear of its egg')
    need(FLY.speed > 3, 'spider: its ram is too weak')
  }
  // curled, it is small enough for three on the deck
  sp.update(REST, WHOLE); sp.root.updateMatrixWorld(true)
  const curled = new THREE.Box3().setFromObject(sp.root, true)
  var CURLED = curled
  // how far from an egg's middle its furthest part is, curled on the deck: part by part
  var FAR = 0
  sp.root.traverse((m) => {
    if (!m.isMesh) return
    const b = new THREE.Box3().setFromObject(m, true)
    FAR = Math.max(FAR, Math.hypot(Math.min(Math.abs(b.min.x), Math.abs(b.max.x)), EGG.ring + b.max.z), Math.hypot(Math.max(Math.abs(b.min.x), Math.abs(b.max.x)), EGG.ring + b.min.z))
  })
}

// ------------------------------------------------------------ the egg
{
  const { CLIPS, CLIP_IDS, CH, JOINTS, J, poseAt, BEHAVIOURS } = EGGK
  need(['sealed', 'open', 'gapes', 'hatch', 'empty', 'close'].every((id) => BEHAVIOURS.includes(id)), 'egg: it needs sealed, open, gapes, hatch, empty and close')
  const egg = E.build(THREE, { flat: true })
  for (const id of CLIP_IDS) {
    const C = CLIPS[id]
    need(Object.values(C.rows).every((r) => r.length === C.steps), `egg ${id}: its rows are not one length`)
    for (const k of Object.keys(C.rows)) need(CH.some((c) => c.id === k), `egg ${id}: no valve is called ${k}`)
    if (C.loop) {
      const [a, b] = [poseAt(id, 0), poseAt(id, C.len - 1e-6)]
      for (const j of JOINTS) need(Math.abs(a.ang[j.id] - b.ang[j.id]) < 0.02, `egg ${id}: ${j.id} jumps where the loop meets`)
    } else {
      need(C.next, `egg ${id}: it plays once and names no tape to follow`)
      // it hands over without a jump: where it ends is where the next tape starts
      const [a, b] = [poseAt(id, C.len), poseAt(C.next, 0)]
      for (const j of JOINTS) if (j.id !== 'rock') need(Math.abs(a.ang[j.id] - b.ang[j.id]) < 0.05, `egg ${id}: ${j.id} jumps ${deg(Math.abs(a.ang[j.id] - b.ang[j.id])).toFixed(0)} degrees as ${C.next} takes over`)
    }
    for (let t = 0; t < C.len; t += 1 / 15) { egg.update(poseAt(id, t), WHOLE); frames++ }
  }
  need(Math.abs(deg(J.petal1.theta) - EGG.swing) < 0.5, `egg: a petal opens ${deg(J.petal1.theta).toFixed(1)} degrees, not ${EGG.swing}`)
  // shut it is as tall as it says; open it keeps inside a 4-stud tile, at the size the game lays it
  egg.update(poseAt('sealed', 0), WHOLE); egg.root.updateMatrixWorld(true)
  const shut = new THREE.Box3().setFromObject(egg.walk, true)
  need(Math.abs(shut.max.y - EGG.top) < 0.01, `egg: shut it is ${(shut.max.y / STUD).toFixed(2)} studs tall, not ${EGG.top / STUD}`)
  need(Math.max(shut.max.x, -shut.min.x, shut.max.z, -shut.min.z) <= EGG.foot / 2 + 0.01, 'egg: shut, something sticks out past its foot')
  const reach = tipAt(EGG.swing * Math.PI / 180)[0] / STUD
  need(reach * 2 * 1.05 < 4, `egg: open it is ${(reach * 2).toFixed(2)} studs across; at 1.05 times that it leaves its 4-stud tile`)
  // the lift: down, the deck is under the rim; up, it is where a spider wakes; and it is up from before the first wakes
  // until the last has sprung
  const liftRow = CH.findIndex((c) => c.id === 'lift')
  need(Math.abs(DECK + CH[liftRow].s - PERCH) < 1e-6 && DECK < EGG.rim, 'egg: the lift does not bring the deck from under the rim to where a spider wakes')
  const H = CLIPS.hatch, w = wakes('hatch').slice(0, EGG.brood.length), spring = SPIDER.CLIPS.hatch.mode.indexOf(1) / SPIDER.CLIPS.hatch.N * SPIDER.CLIPS.hatch.len
  need(w.every((t) => t < Infinity), 'egg hatch: a spider is never woken')
  w.forEach((t, k) => {
    for (const at of [t, t + spring]) need(poseAt('hatch', at).x[liftRow] > 0.999, `egg hatch: the lift is not up ${at === t ? 'as spider ' + (k + 1) + ' wakes' : 'when spider ' + (k + 1) + ' springs'} (${at.toFixed(2)} s)`)
    if (k) need(t - w[k - 1] > spring - 1.0, `egg hatch: spider ${k + 1} unfolds before spider ${k} has sprung`)
    for (const p of [1, 2, 3, 4]) need(poseAt('hatch', t).ang[`petal${p}`] > J.petal1.theta * 0.98, `egg hatch: petal ${p} is not open as spider ${k + 1} wakes`)
  })
  need(w.at(-1) + spring + 0.3 < H.len, 'egg hatch: the tape ends before the last spider has sprung')
  // the burst: six puffs of air, one after another, each with every petal well open and the lift nearly up; the lift
  // down again before it ends
  const U = CLIPS.burst, puffs = wakes('burst')
  need(puffs.length === EGG.cups.length && puffs.every((t) => t < Infinity), 'egg burst: a coupler never gets its air')
  puffs.forEach((t, k) => {
    need(poseAt('burst', t).x[liftRow] > 0.8, `egg burst: the lift is only ${(poseAt('burst', t).x[liftRow] * 100).toFixed(0)}% up as spider ${k + 1} comes`)
    for (const p of [1, 2, 3, 4]) need(poseAt('burst', t).ang[`petal${p}`] > J.petal1.theta * 0.85, `egg burst: petal ${p} is not open as spider ${k + 1} comes`)
    need(!k || t > puffs[k - 1], `egg burst: spider ${k + 1} does not come after spider ${k}`)
  })
  need(puffs[4] < 2.6, `egg burst: the fifth spider only comes after ${puffs[4].toFixed(1)} s`)
  need(poseAt('burst', U.len).x[liftRow] < 0.01, 'egg burst: its lift is not down as it ends')
  // the brood, curled on the deck with the lift down: inside the staves, and clear of each other
  const far = FAR
  need(far < radiusAt(DECK + 0.03) - 0.006, `egg: a curled spider reaches ${far.toFixed(3)} m from the middle; the staves are ${(radiusAt(DECK + 0.03) - 0.006).toFixed(3)} m out there`)
  need(DECK + CURLED.max.y < EGG.top - 0.14, 'egg: a curled spider on the deck does not fit under the petals')
  const round = Math.hypot(Math.max(CURLED.max.x, -CURLED.min.x), CURLED.max.z)
  const apart = 2 * EGG.ring * Math.sin(Math.PI / EGG.brood.length)
  need(apart > 2 * round * 0.92, `egg: the brood's middles are ${apart.toFixed(3)} m apart, and a curled spider is ${(2 * round).toFixed(3)} m across its front`)
  need(EGG.ring + CURLED.min.z > 0.005, `egg: the brood's tails cross at the middle (${(EGG.ring + CURLED.min.z).toFixed(3)} m)`)
}

if (wrong.length) { console.log(`WRONG: ${wrong.length}\n  ${wrong.slice(0, 30).join('\n  ')}`); process.exit(1) }
const sc = SPIDER.CLIPS
console.log(`ok: the Hatchery through ${frames} frames: the spider (${S.wide} studs across, ${SPIDER.CH.length} valves, ${SPIDER.JOINTS.length} joints, ${SPIDER.CLIP_IDS.length} tapes with ${Object.keys(SPIDER.ATTACK_OF).length} attacks) roams at ${(sc.roam.pace / STUD).toFixed(2)} and runs at ${(sc.run.pace / STUD).toFixed(2)} studs a second, leaps ${(FACE[0] / STUD).toFixed(1)} studs to a face ${(FACE[1] / STUD).toFixed(1)} studs up and ends dead on its back; the egg (${EGG.top / STUD} studs, ${EGGK.CH.length} valves, ${EGGK.CLIP_IDS.length} tapes) opens to ${(2 * tipAt(Math.PI / 2)[0] / STUD).toFixed(2)} studs across and springs a brood of ${EGG.brood.length} from ${(PERCH / STUD).toFixed(1)} studs up`)
