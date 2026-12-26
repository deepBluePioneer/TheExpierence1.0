// The game's plain figures as they are seen up close (src/ReplicatedStorage/Shared/Machines: Figure, Shell), without a browser:
// nothing hangs in the air on the cast with their shells off; a spider has no gap in it, in any pose, nor when it is drawn larger
// on a face; shells burn away evenly; only the two eyes glow, green when calm and red when angry.
// And their smooth skins (Skin): sound meshes of no more triangles than they may have, that burn away evenly down to what stays; a
// spider holds together in its own, and an egg's petals meet edge to edge.
//     node check_shells.mjs
import fs from 'node:fs'
import { createRoblox } from './roblox.mjs'
import { table, R } from './luau.mjs'

const CAST = ['DodoFigure', 'OwlFigure', 'MaestroFigure'], AIR = 0.12 // studs: more than this between two pieces is seen
const path = name => `ReplicatedStorage/Shared/${name}.lua`
const names = [...['Machine', 'Figure', 'Shell', 'Skin', 'SpiderFigure', 'EggFigure', ...CAST].map(n => `Machines/${n}`), 'HatchlingPose', 'HatchlingConfig', 'EggConfig', 'MascotConfig'].map(path)
const { load } = createRoblox({ sources: Object.fromEntries(names.map(n => [n, fs.readFileSync(new URL(`../../src/${n}`, import.meta.url), 'utf8')])) })
const get = name => load(path(name)), first = (o, f, ...a) => R.first(o.get(f)(...a))
const [Machine, Figure, Shell, Pose, mascot] = [get('Machines/Machine'), get('Machines/Figure'), get('Machines/Shell'), get('HatchlingPose'), get('MascotConfig')]
const wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }

// Points all over a part.
const STEPS = [-1, -0.75, -0.5, -0.25, 0, 0.25, 0.5, 0.75, 1]
function cloud(p) {
  const [s, a, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => p.get(k).arr), b = [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]], out = []
  for (const x of STEPS) for (const y of STEPS) for (const z of [-1, 0, 1]) {
    const long = p.get('Shape') === 'Ball' ? Math.max(1, Math.hypot(x, y, z)) : 1
    out.push([0, 1, 2].map(c => a[c] + (x * s[0] * r[c] + y * s[1] * u[c] + z * s[2] * b[c]) / 2 / long))
  }
  return out
}
// The pieces that lie more than `air` from all others: lists of part numbers, the largest first.
function pieces(list, air) {
  const parts = list.arr.map((p, k) => [k + 1, p]).filter(([, p]) => !p.get('Gone')).map(([k, p]) => [k, cloud(p), p.get('At').arr, Math.hypot(...p.get('Size').arr) / 2])
  const near = ([, p, a, ra], [, q, b, rb]) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) < ra + rb + air && p.some(m => q.some(n => (m[0] - n[0]) ** 2 + (m[1] - n[1]) ** 2 + (m[2] - n[2]) ** 2 < air * air))
  const left = new Set(parts), out = []
  while (left.size) {
    const piece = [left.values().next().value]
    left.delete(piece[0])
    for (const one of piece) for (const two of [...left]) if (near(one, two)) { left.delete(two); piece.push(two) }
    out.push(piece.map(p => p[0]))
  }
  return out.sort((a, b) => b.length - a.length)
}
const told = []

// ---- the cast
for (const name of CAST) {
  const def = get(`Machines/${name}`), input = table(Array(first(Figure, 'Inputs', def)).fill(0)), spot = first(Figure, 'Place', 0, 0, 0, 0), scale = 1 / def.get('Stud')
  for (const [tape, t] of [['show', 1], ['run', 0.4], ['stunned', 1.9]]) {
    first(Machine, 'Of', def).get('Pose')(tape, t, input)
    // (The post it is docked to, parts 1 to 3, stands by itself.)
    for (const piece of pieces(first(Figure, 'Parts', def, input, spot, scale, Shell.get('HIDES')), AIR).slice(1)) say(!piece.includes(1), `${name}, bare, ${tape}: part ${piece.join(', ')} hangs in the air`)
  }
  const shell = first(Shell, 'Of', def, mascot.get('Burn')), scales = first(Figure, 'Parts', shell.get('Skin'), input, spot, scale, 0), all = scales.arr.length
  const left = burn => { Shell.get('Wear')(shell, mascot.get('Burn'), scales, burn, 1); return scales.arr.filter(p => !p.get('Gone')).length / all }
  let was = left(0)
  say(was !== 1 || left(1) !== 0, `${name}: ${left(0) * all} of ${all} scales there whole, ${left(1) * all} burnt`)
  for (let burn = 0.05; burn < 1; burn += 0.05) { const now = left(burn); say(now > was || was - now > 0.2, `${name}: at a burn of ${burn.toFixed(2)} its shell goes from ${was.toFixed(2)} to ${now.toFixed(2)}`); was = now }
  const lit = shell.get('Lit').arr, eyes = new Set(def.get('Parts').arr.filter(p => p.arr[1] === 1 && Math.abs(p.arr[14] - 0.957) < 0.01).map(p => p.arr[0]))
  say(lit.length !== 2 || lit.some(k => !eyes.has(def.get('Parts').arr[k - 1].arr[0])), `${name}: what glows is part ${lit.join(', ')}, not its two eyes`)
  told.push(`${name} ${all} scales`)
}
const glow = mascot.get('Glow'), shine = first(Shell, 'Shine')
for (const [state, on] of [['Show', 'G'], ['Hunt', 'R'], ['Patrol', 'G'], ['Attack', 'R'], ['Off', undefined]]) {
  for (let k = 0; k < 60; k++) Shell.get('Ease')(glow, shine, state, 1 / 30)
  say(on ? shine.get('Much') < 1 || shine.get(on) < 0.9 || shine.get(on === 'R' ? 'G' : 'R') > 0.2 : shine.get('Much') > 0, `${state}: eyes ${['R', 'G', 'B', 'Much'].map(k => shine.get(k).toFixed(2))}`)
}

// ---- the spider, and drawn larger from the same list
const grow = get('HatchlingConfig').get('CoverGrow'), spot = table([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]), input = table(Array(first(Pose, 'Inputs')).fill(0))
for (const detail of [1, 2]) {
  let list
  for (const [phase, since, moving, size] of [['Idle', 0, false, 1.4], ['Walk', 0.07, true, 1.4], ['Walk', 0.15, true, 1.4], ['Leap', 0, true, 1.4], ['Leap', 0.2, true, 1.4], ['Hold', 0.3, false, 1.4 * grow], ['Hold', 1, false, 1.4 * grow], ['Dead', 2, false, 1.4]]) {
    Pose.get('Fill')(phase, since, moving, since, 3, input)
    list = first(Pose, 'Parts', detail, input, spot, size, 0, list)
    const loose = pieces(list, AIR * size / 2.66).slice(1)
    say(loose.length, `spider, detail ${detail}, ${phase} ${since}: ${loose.length} pieces apart from it (part ${loose[0]?.join(', ')})`)
  }
}
// ---- the smooth skins
const Skin = get('Machines/Skin'), eggs = get('EggConfig'), swarm = get('HatchlingConfig'), burn = mascot.get('Burn'), flat = first(Figure, 'Place', 0, 0, 0, 0)
// The points of each mesh, in the world.
const points = (skin, input, place, scale) => first(Figure, 'Parts', skin.get('Boxes'), input, place, scale, 0).arr.map((box, n) => {
  const [a, r, u] = ['At', 'Right', 'Up'].map(k => box.get(k).arr), b = [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]], P = skin.get('Meshes').arr[n].get('P').arr, out = []
  for (let k = 0; k < P.length; k += 3) out.push([0, 1, 2].map(c => a[c] + scale * (P[k] * r[c] + P[k + 1] * u[c] + P[k + 2] * b[c])))
  return out
})
const skins = [...CAST.map(name => [name, get(`Machines/${name}`), mascot.get('Skin'), 8000, 20]), ...[[1, 15000, 20], [2, 5000, 1]].map(([d, most, meshes]) => [`spider, detail ${d}`, Pose.get('Defs').arr[d - 1], first(Pose, 'Skin', d, swarm), most, meshes]), ['EggFigure', get('Machines/EggFigure'), eggs.get('Skin'), 4000, 6]]
for (const [name, def, settings, most, meshes] of skins) {
  const skin = first(Skin, 'Of', def, settings, burn.get('First')), all = skin.get('Meshes').arr, count = all.reduce((sum, m) => sum + m.get('Falls').arr.length, 0)
  say(count > most || all.length > meshes, `${name}: its skin is ${count} triangles in ${all.length} meshes, and may be ${most} in ${meshes}`)
  for (const m of all) {
    const [P, N, C, F] = ['P', 'N', 'C', 'F'].map(k => m.get(k).arr)
    say([P, N, C].some(l => l.some(v => !Number.isFinite(v))) || P.length !== N.length || P.length !== C.length || F.some(k => k < 1 || k > P.length / 3), `${name}: a mesh has a bad point`)
    say(P.length / 3 > 60000 || F.length / 3 > 20000, `${name}: a mesh is larger than Roblox allows`)
  }
  for (const k of def.get('SkinToo').arr) say(!def.get('Parts').arr[k - 1], `${name}: its skin draws part ${k} as well, which it has not`)
  if (CAST.includes(name)) {
    const worn = all.map(m => first(Skin, 'Whole', m)), stay = all.reduce((sum, m) => sum + m.get('Falls').arr.filter(f => f > 1).length, 0)
    const left = at => { all.forEach((m, n) => Skin.get('Burn')(m, worn[n], burn, at, 1)); return worn.reduce((sum, w) => sum - w.get('Dead'), count) }
    let was = left(0)
    say(was !== count, `${name}: ${count - was} triangles are gone from a whole one`)
    for (let at = 0.05; at < 1; at += 0.05) { const now = left(at); say(now > was || was - now > count * 0.2, `${name}: at a burn of ${at.toFixed(2)} its skin goes from ${was} to ${now} triangles`); was = now }
    was = left(1)
    say(was !== stay || stay > count * 0.35, `${name}: ${was} triangles are left of it burnt, and ${stay} stay`)
  }
  told.push(`${name} ${count} triangles`)
}
for (const detail of [1, 2]) for (const [phase, since, moving] of [['Idle', 0, false], ['Walk', 0.15, true], ['Leap', 0.2, true], ['Hold', 0.3, false]]) {
  const def = Pose.get('Defs').arr[detail - 1], size = 1.4
  Pose.get('Fill')(phase, since, moving, since, 3, input)
  const list = first(Pose, 'Parts', detail, input, spot, size, Shell.get('HIDES'))
  Skin.get('Bare')(def, list)
  // (Each mesh as one more part; a piece is all that is within the gap of one another.)
  const gap = AIR * size / 2.66, clouds = [...list.arr.filter(p => !p.get('Gone')).map(cloud), ...points(first(Skin, 'Of', def, undefined, 0), input, spot, first(Pose, 'Scale', size))], cells = new Map(), root = clouds.map((_, n) => n), top = n => root[n] === n ? n : (root[n] = top(root[n]))
  clouds.forEach((c, n) => c.forEach(p => { const key = p.map(v => Math.floor(v / gap)).join(); if (!cells.has(key)) cells.set(key, new Set()); cells.get(key).add(n) }))
  for (const [key, here] of cells) { const [x, y, z] = key.split(',').map(Number); for (let k = 0; k < 27; k++) for (const n of cells.get([x + k % 3 - 1, y + Math.floor(k / 3) % 3 - 1, z + Math.floor(k / 9) - 1].join()) || []) for (const m of here) root[top(m)] = top(n) }
  const loose = new Set(clouds.map((_, n) => top(n))).size
  say(loose !== 1, `spider, detail ${detail}, smooth, ${phase}: it is ${loose} pieces`)
}
{
  const def = get('Machines/EggFigure'), skin = first(Skin, 'Of', def, undefined, 0), shut = table(Array(first(Figure, 'Inputs', def)).fill(0)), all = points(skin, shut, flat, 1)
  const petals = skin.get('Boxes').get('Parts').arr.map((p, n) => [p.arr[0], all[n]]).slice(-4)
  petals.forEach(([, mine], n) => {
    // Its two edges are the points furthest round to either side, at each height.
    const others = petals.flatMap(([, p], k) => k === n ? [] : p), touching = mine.filter(p => others.some(q => Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]) < 1e-4)).length
    say(touching < 8, `egg: petal ${n + 1} touches the others at ${touching} points only`)
  })
}

if (wrong.length) { console.log(`WRONG: figures up close\n  ${wrong.slice(0, 30).join('\n  ')}`); process.exit(1) }
console.log(`ok: figures up close: nothing hangs loose, shells burn evenly, only the eyes glow (${told.join(', ')}); the spider holds together at any size, smooth too, and an egg's petals meet`)
