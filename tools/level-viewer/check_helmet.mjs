// Checks the space suit's helmet round your eyes: HelmetShape.lua, HelmetReadout.lua, HelmetSway.lua and HelmetPaint.lua, as
// the game and the viewer both run them.
//     node check_helmet.mjs
//   - on every shape of screen its meshes are whole, and the frame leaves the middle of the view free;
//   - its instruments are all on the screen, clear of each other and of the middle;
//   - its thick glass bends nothing where it begins, and nowhere folds the room over itself;
//   - a crack leaves the middle clear, and is on the glass;
//   - it swings the same at 30 and at 144 frames a second, and comes to rest;
//   - the lamp is dark while nothing hunts you, and the heart is quicker the nearer it is.
import fs from 'node:fs'
import { G } from './make_level.mjs'
import { R } from './luau.mjs'

const Shape = G.shared('HelmetShape'), Read = G.shared('HelmetReadout'), Sway = G.shared('HelmetSway'), Paint = G.shared('HelmetPaint'), config = G.shared('HelmetConfig')
const wrong = [], say = (bad, what) => { if (bad) wrong.push(what) }, of = (module, name) => (...a) => R.first(module.get(name)(...a)), all = (module, name) => (...a) => R.all(module.get(name)(...a))
const TALL = Math.tan(35 * Math.PI / 180), REACH = +fs.readFileSync(new URL('first_person.mjs', import.meta.url), 'utf8').match(/^const REACH = ([\d.]+)/m)[1]
const near = (a, b, by) => Math.abs(a - b) <= by

// ---------------------------------------------------------------- Its shape
let triangles = 0
for (const aspect of [0.46, 0.75, 1, 1.33, 1.6, 1.78, 2.17, 2.4]) {
  const on = `a screen ${aspect} times as wide as high`, [wide, high] = all(Shape, 'Half')(config, TALL, aspect), pieces = of(Shape, 'Make')(config, TALL, aspect).arr
  triangles = 0
  for (const piece of pieces) {
    const [P, N, UV, F] = ['P', 'N', 'UV', 'F'].map(k => piece.get(k).arr), n = P.length / 3, name = piece.get('Name')
    triangles += F.length / 3
    say(![...P, ...N, ...UV].every(Number.isFinite), `${on}: ${name} has a number that isn't one`)
    say(N.length !== P.length || UV.length !== n * 2 || F.some(k => k < 1 || k > n), `${on}: ${name} doesn't fit together`)
    say(P.some((_, k) => k % 3 === 0 && Math.hypot(P[k], P[k + 1], P[k + 2]) < 0.2), `${on}: ${name} is in your eye`)
    say(n > 20000 || F.length / 3 > 20000, `${on}: ${name} is too much for one mesh`)
    if (name === 'Lens') {
      const strong = piece.get('A').arr, row = strong.length / 73 // 72 round it, and the first again
      for (let k = 0; k < 73; k += 9) {
        let was = -Infinity
        for (let r = 0; r < Math.floor(row); r++) {
          const i = r * 73 + k, [x, y, z] = P.slice(i * 3, i * 3 + 3), side = Math.hypot(x, y), at = side / -z / (2 * TALL), seen = at + (N[i * 3] * x + N[i * 3 + 1] * y) / side * REACH // in screen heights from the middle: what is seen there
          if (r === 0) say(strong[i] !== 0 || !near(seen, at, 1e-6), `${on}: the bent glass begins with a step`)
          say(seen < was - 1e-6, `${on}: the bent glass folds the room over itself`)
          was = seen
        }
      }
    }
  }
  const spots = ['Suit', 'Work', 'Lamp'].map(name => { const s = of(Read, 'Spot')(name, aspect), [x, y, w, h] = ['X', 'Y', 'Wide', 'High'].map(k => s.get(k)); return { name, x, y, w: w / 2, h: h / 2 } })
  for (const { name, x, y, w, h } of spots) {
    say(Math.abs(x) + w > TALL * aspect * 0.99 || Math.abs(y) + h > TALL, `${on}: ${name} is off it`)
    say(Math.hypot(Math.max(0, Math.abs(x) - w), Math.max(0, Math.abs(y) - h)) < 0.26, `${on}: ${name} is in the middle of the view`)
  }
  for (const [k, a] of spots.entries()) for (const b of spots.slice(k + 1)) say(Math.abs(a.x - b.x) < a.w + b.w && Math.abs(a.y - b.y) < a.h + b.h, `${on}: ${a.name} and ${b.name} are over each other`)
  // Its opening goes round without a jump, never inside half the screen.
  let from = all(Shape, 'Edge')(wide, high, 0), least = Infinity, jump = 0
  for (let k = 1; k <= 360; k++) { const p = all(Shape, 'Edge')(wide, high, k / 360); jump = Math.max(jump, Math.hypot(p[0] - from[0], p[1] - from[1])); least = Math.min(least, Math.hypot(...p)); from = p }
  say(jump > (wide + high) * 4 / 360 * 1.1 || !near(from[0], wide, 1e-6), `${on}: the opening's edge jumps`)
  say(least < Math.min(TALL, TALL * aspect) * 0.95, `${on}: the frame is ${least.toFixed(2)} from the middle`)
}

// ---------------------------------------------------------------- Cracks
let closest = Infinity
for (let seed = 0; seed < 40; seed++) for (let n = 1; n <= 3; n++) for (const c of of(Shape, 'Cracks')(seed, n).arr) {
  const [x, y, thick, alpha] = ['X1', 'Y1', 'Thick', 'Alpha'].map(k => c.get(k))
  closest = Math.min(closest, Math.hypot(x, y))
  say(Math.abs(y) > 0.7 || thick <= 0 || alpha <= 0 || alpha > 1, `crack ${n} of ${seed} is off the glass`)
}
say(closest < 0.12, `a crack comes within ${closest.toFixed(2)} screen heights of the middle`)

// ---------------------------------------------------------------- How it sways: two seconds of looking about and walking, then still
function swing(rate) {
  const s = of(Sway, 'New')(), most = { yaw: 0, off: 0 }
  let at
  for (let k = 1; k <= rate * 5; k++) {
    const t = k / rate, turning = t <= 2, speed = turning ? 160 * Math.sin(t * Math.PI) : 0
    Sway.get('Step')(s, config, speed / rate, speed * 0.4 / rate, turning ? 16 / rate : 0, 1 / rate)
    most.yaw = Math.max(most.yaw, Math.abs(s.get('Yaw')))
    most.off = Math.max(most.off, Math.hypot(s.get('X'), s.get('Y')))
    if (k === rate) at = s.get('Yaw')
  }
  return { most, at, rest: Math.hypot(s.get('Yaw'), s.get('Pitch'), s.get('Roll')) }
}
const slow = swing(30), fast = swing(144)
say(!near(slow.most.yaw, fast.most.yaw, 0.5) || !near(slow.at, fast.at, 0.8), `it swings ${slow.most.yaw.toFixed(2)} degrees at 30 frames a second, ${fast.most.yaw.toFixed(2)} at 144`)
say(fast.most.yaw < 2 || fast.most.yaw > config.get('SwayMost') * 1.8, `it swings ${fast.most.yaw.toFixed(1)} degrees`)
say(fast.rest > 0.05 || slow.rest > 0.05, 'it never comes to rest')
say(fast.most.off > 0.02, `it comes ${fast.most.off.toFixed(3)} studs off your eye`)

// ---------------------------------------------------------------- What it says
const far = studs => of(Read, 'Near')(config, studs), rate = much => of(Read, 'Rate')(config, much)
say(far(undefined) !== 0 || far(1000) !== 0 || far(1) !== 1 || !(far(10) > far(40) && far(40) > 0), 'what is near is told wrongly')
say(rate(0) !== config.get('Calm') || rate(1) !== config.get('Fright'), 'the heart beats wrongly')
for (let k = 0; k < 200; k++) {
  const clock = k * 0.137, alarm = of(Read, 'Alarm')(clock, 1)
  say(of(Read, 'Alarm')(clock, 0) !== 0, 'the lamp burns with nothing near')
  say(alarm < 0 || alarm > 1, 'the lamp is brighter than it can be')
  say(of(Read, 'Trace')(clock, 45).arr.some(v => !(v >= -0.4 && v <= 1.05)), "the heart's line leaves its panel")
  const marks = of(Read, 'Compass')(k * 7 % 360).arr
  say(marks.length < 7 || marks.length > 10 || marks.some(m => Math.abs(m.get('At')) > 1) || !marks.some(m => m.get('Text')), `the compass at ${k * 7 % 360} degrees`) // HelmetHud has room for ten
}
for (const [heading, text] of [[0, 'N'], [90, 'E'], [180, 'S'], [270, 'W'], [359, 'N']]) say(!of(Read, 'Compass')(heading).arr.some(m => Math.abs(m.get('At')) < 0.03 && m.get('Text') === text), `${heading} degrees isn't ${text}`)
for (const [name, text] of [['Corridor4', 'CORRIDOR'], ['Hall of Fossils', 'HALL OF FOSSILS'], ['', '']]) say(of(Read, 'Room')(name) !== text, `${name} reads ${of(Read, 'Room')(name)}`)

// ---------------------------------------------------------------- Its pictures
for (const look of ['Metal', 'Rubber', 'Cloth', 'Glass', 'Fog']) {
  const size = look === 'Glass' ? 256 : 64, paint = of(Paint, 'New')(look, size, 7)
  let rows = 0
  while (!R.is(of(Paint, 'Rows')(paint, 1)) && rows < 1000) rows++
  const pixels = paint.get('Color'), tones = new Set(), clear = []
  for (let k = 0; k < size * size; k++) { tones.add(pixels.getUint8(k * 4)); clear.push(pixels.getUint8(k * 4 + 3)) }
  say(rows >= 1000, `${look} is never done`)
  if (look === 'Glass' || look === 'Fog') { const middle = clear.filter((_, k) => Math.hypot(k % size - size / 2, Math.floor(k / size) - size / 2) < size / 8), hides = middle.reduce((a, b) => a + b) / middle.length / 255; say(hides > 0.12, `${look} hides ${Math.round(hides * 100)}% of the middle of the view`) }
  else say(tones.size < 12 || clear.some(v => v !== 255), `${look} is plain, or has holes`)
}

console.log(`${triangles} triangles; it swings up to ${fast.most.yaw.toFixed(1)} degrees behind; cracks stay ${closest.toFixed(2)} screen heights from the middle`)
if (wrong.length) { console.log([...new Set(wrong)].slice(0, 20).map(w => `WRONG: ${w}`).join('\n')); process.exit(1) }
console.log('All good')
