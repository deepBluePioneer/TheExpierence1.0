// Checks the web spun over a face: WebStruggle.lua (the rules), WebVeil.lua (its threads), and the spiders on it
// (HatchlingPose.lua, SwarmMind.lua), as the game and the viewer both run them.
//     node check_web.mjs
//   - who never shakes is wrapped, who shakes slowly just about, who shakes well gets free in time;
//   - only shakes the way that is asked count, from one end of the bar to the other, and no faster than a head goes;
//   - no more than Grips take hold in a struggle, none leaps for WebRest seconds after it, none while wrapped;
//   - wrapped lasts WrapFor seconds, then all of it comes off;
//   - every thread is on the screen, the web covers all of it in the end, and never thins as it grows;
//   - spiders on a face crawl about before your eyes without jumping, and round others' heads on the skin.
import { G, museum } from './make_level.mjs'
import { createHatchery } from './hatchery.mjs'
import { R } from './luau.mjs'

const S = G.shared('WebStruggle'), veil = G.shared('WebVeil'), pose = G.shared('HatchlingPose'), config = G.shared('HatchlingConfig')
const num = k => config.get(k), one = v => R.first(v), wrong = [], say = (bad, what) => { if (bad) wrong.push(what) }
const call = (name, ...a) => one(S.get(name)(...a)), DT = 1 / 60

// ---------------------------------------------------------------- One struggle: they come LeapEvery apart, someone shakes so often
function struggle(rate, react = 0.4) {
  const s = call('New', 3), head = call('Head')
  let t = 0, next = 0, ask = -1, since = 0, off = 0, joined = 0, most = 0, ways = new Set()
  for (; t < 60; t += DT) {
    if (t >= next && call('Room', s, config, s.get('On'))) { call('Land', s); joined++; next = t + num('LeapEvery') }
    most = Math.max(most, s.get('On'))
    if (s.get('Ask') !== ask) { ask = s.get('Ask'); since = 0 }
    since += DT
    if (rate && since > react) {
      const turn = 2 * num('ShakeWide') * rate * DT * head.get('End'), side = call('Sideways', ask)
      ways.add(side)
      if (call('Turn', head, config, ask, side ? turn : turn * 0.3, side ? turn * 0.3 : turn) && call('Hit', s, config, ask) === 'Off') { off++; call('Leave', s, config) }
    }
    const what = call('Step', s, config, DT)
    if (what === 'Wrapped' || s.get('Phase') === 'Free') return { how: what || 'Free', t, web: s.get('Web'), off, joined, most, ways: ways.size, s }
  }
  return { how: 'never', t }
}
const idle = struggle(0), slow = struggle(1), fair = struggle(2), good = struggle(3.5)
say(idle.how !== 'Wrapped' || idle.t < 7 || idle.t > 14, `who never shakes: ${idle.how} after ${idle.t.toFixed(1)} s`)
say(fair.how !== 'Free' || fair.web > 0.75, `who shakes twice a second: ${fair.how} with ${fair.web} of the web`)
say(good.how !== 'Free' || good.web > 0.45, `who shakes well: ${good.how} with ${good.web} of the web`)
say(slow.how !== 'Wrapped' && slow.web < 0.6, `who shakes once a second has only ${slow.web} of the web on them`)
for (const r of [idle, slow, fair, good]) say(r.most > num('Grips') || r.joined > num('Grips'), `${r.joined} took hold in one struggle`)
say(fair.ways !== 2, 'one is not asked for both ways')
{ // after it, and wrapped
  const s = fair.s
  say(call('Room', s, config, 0), 'they may leap right after a struggle')
  for (let t = 0; t < num('WebClear') + 0.1; t += DT) call('Step', s, config, DT)
  say(s.get('Web') !== 0, 'the web does not come off once you are free')
  for (let t = 0; t < num('WebRest'); t += DT) call('Step', s, config, DT)
  say(!call('Room', s, config, 0), 'they never leap again')
  const w = idle.s
  let t = 0
  say(call('Hit', w, config, w.get('Ask')) !== undefined, 'a shake counts while wrapped')
  while (t < 60 && call('Step', w, config, DT) !== 'Loose') { t += DT; if (call('Room', w, config, 0)) { say(true, 'they may leap at somebody wrapped'); break } }
  say(Math.abs(t - num('WrapFor')) > 0.1, `one is wrapped for ${t.toFixed(1)} s`)
}
{ // the wrong way, too little, too fast
  const head = call('Head')
  let hits = 0
  for (let k = 0; k < 600; k++) hits += call('Turn', head, config, 1, Math.sin(k / 4) * 12, Math.sin(k / 4) * 2) ? 1 : 0
  say(hits, `${hits} shakes sideways count for up and down`)
  for (let k = 0; k < 600; k++) hits += call('Turn', head, config, 1, 0, k % 2 ? 6 : -6) ? 1 : 0
  say(hits > 1, 'trembling counts as shaking')
  const s = call('New', 1)
  call('Land', s)
  let count = 0
  for (let k = 0; k < 600; k++) { if (call('Hit', s, config, s.get('Ask'))) count++; if (k % 3 === 0) s.set('On', 1); call('Step', s, config, DT); if (s.get('Phase') !== 'On') break }
  say(count > 10 * 9 + 6, `${count} shakes in 10 s count`)
}

// ---------------------------------------------------------------- The threads
const strands = one(veil.get('Make')(7)), list = strands.arr, ASPECT = 16 / 9
for (const s of list) {
  const g = k => s.get(k)
  say(!['X0', 'Y0', 'X1', 'Y1', 'Thick', 'From', 'To'].every(k => Number.isFinite(g(k))) || g('To') <= g('From') || g('From') < 0 || g('To') > 1.03, 'a thread is nowhere or comes at no time')
}
say(list.some((s, k) => k && s.get('From') < list[k - 1].get('From')), 'the threads are out of order')
const film = (w, k) => one(veil.get('Film')(w, k))
for (let w = 0.01; w <= 1; w += 0.01) say(film(w, 0) < film(w - 0.01, 0), 'the silk thins as it grows')
say(film(0, 0) !== 0 || film(1, 1) < 0.95, 'the silk is not clear at first or not shut at last')
// How much of a grid of squares over the screen has a thread through it.
const covered = web => {
  const cells = new Set(), N = 12
  for (const s of list) {
    const part = one(veil.get('Part')(s, web)), g = k => s.get(k)
    if (part) for (let k = 0; k <= 40; k++) { const x = g('X0') + (g('X1') - g('X0')) * part * k / 40, y = g('Y0') + (g('Y1') - g('Y0')) * part * k / 40; if (Math.abs(x) < ASPECT / 2 && Math.abs(y) < 0.5) cells.add(`${Math.floor((x / ASPECT + 0.5) * N)},${Math.floor((y + 0.5) * N)}`) }
  }
  return cells.size / N / N
}
const cover = [0.1, 0.3, 0.6, 1].map(covered)
say(cover[0] > 0.35 || cover[1] > 0.9 || cover[3] < 0.95 || cover.some((c, k) => k && c < cover[k - 1]), `the web covers ${cover.map(c => c.toFixed(2))} of the screen at 0.1, 0.3, 0.6 and 1`)
for (let w = 0.02; w < 0.85; w += 0.02) { const tips = one(veil.get('Tips')(strands, w)); say(!tips.arr.length || tips.arr.length % 2, `nothing is being spun at ${w.toFixed(2)}`) }

// ---------------------------------------------------------------- Those on a face
const eye = [0, 5, 0], look = [0, 0, -1], up = [0, 1, 0]
for (const id of [1, 2, 3, 17, 58]) {
  let last, lastRound, wide = 0, high = 0
  for (let t = 0; t < 20; t += DT) {
    const c = R.all(pose.get('Cover')(...eye, ...look, ...up, t, config, 100 + t, id)), r = R.all(pose.get('Round')(...eye, ...look, t, config, 100 + t, id))
    say(c.length !== 10 || r.length !== 9 || [...c, ...r].some(v => !Number.isFinite(v)), 'one on a face is nowhere')
    const [x, y, z, nx, ny, nz, fx, fy, fz, grown] = c
    say(Math.abs(Math.hypot(nx, ny, nz) - 1) > 1e-6 || Math.abs(Math.hypot(fx, fy, fz) - 1) > 1e-6 || Math.abs(nx * fx + ny * fy + nz * fz) > 1e-6, 'one on your face is bent')
    say(z > -0.6 || z < -1.3, `one on your face is ${-z} studs ahead`)
    say(Math.abs(Math.hypot(r[0], r[1] - 5, r[2]) - num('Cling')) > 1e-6 || Math.abs(r[3] * r[6] + r[4] * r[7] + r[5] * r[8]) > 1e-6, 'one on another\'s head is off it, or bent')
    if (last) say(Math.hypot(x - last[0], y - last[1], z - last[2]) > 0.12 || Math.abs(grown - last[9]) > 0.1, 'one on your face jumps')
    if (lastRound) say(Math.hypot(...r.slice(0, 3).map((v, k) => v - lastRound[k])) > 0.12, 'one on another\'s head jumps')
    last = c; lastRound = r
    wide = Math.max(wide, Math.abs(x)); high = Math.max(high, Math.abs(y - 5))
  }
  say(wide < num('FaceSide') * 0.8 || high < num('FaceUp') * 0.8, `one on your face goes only ${wide.toFixed(2)} studs to the side and ${high.toFixed(2)} up`)
}
{ const c = R.all(pose.get('Cover')(...eye, 1, 0, 0, ...up, 30, config, 130, 4)), d = R.all(pose.get('Cover')(...eye, ...look, ...up, 30, config, 130, 4)); say(Math.abs((c[2]) - d[0]) > 1e-6 || Math.abs(c[1] - d[1]) > 1e-6, 'it does not turn with your head') }

// ---------------------------------------------------------------- In a museum: one who stands among the eggs, still, and then shaking
const L = museum(12, 15, []), T = L.tile, middle = L.eggs[L.eggs.length >> 1]
const told = [0, 3].map(shakes => {
  const h = createHatchery(G.shared, L => ({ ways: G.ways, map: G.luaMap(L) }))
  h.level(L)
  let most = 0, wrapped = 0, stuckHeld = 0, calm = 0, freed = -1
  for (let t = 0; t < 40; t += 0.05) {
    h.step(0.05, [{ me: true, at: [middle.x + T * 0.5, middle.y, middle.z + T * 0.5], look: [0, 0, -1], shakes }], [])
    const web = h.web, on = h.spiders.filter(s => s.get('Phase') === 'Hold').length
    if (!web) continue
    most = Math.max(most, on)
    say(on !== web.get('On'), `${on} are on the face, and it counts ${web.get('On')}`)
    if (web.get('Phase') === 'Wrapped') { wrapped += 0.05; stuckHeld += on }
    if (web.get('Rest') > 0) { calm++; say(h.spiders.some(s => s.get('Phase') === 'Leap' && s.get('Since') < 0.05), 'one leaps too soon after a struggle') }
    if (freed < 0 && web.get('Rest') > 0) freed = t
  }
  say(most > num('Grips') || most < 2, `${most} at once on a face`)
  say(stuckHeld, 'some hold on to one who is wrapped')
  say(shakes ? h.seen.wrapped || h.seen.off < 3 : !h.seen.wrapped || h.seen.off, `shaking ${shakes} times a second: wrapped ${h.seen.wrapped} times, ${h.seen.off} shaken off`)
  return `${shakes ? 'shaking' : 'still'}: ${h.seen.held} took hold, ${most} at once, ${h.seen.off} shaken off, wrapped ${h.seen.wrapped} times (${wrapped.toFixed(1)} s)`
})

if (wrong.length) { console.log(`WRONG: the web on a face\n  ${[...new Set(wrong)].slice(0, 20).join('\n  ')}`); process.exit(1) }
console.log(`ok: the web on a face: never shaking wrapped after ${idle.t.toFixed(1)} s; shaking 1, 2, 3.5 times a second ${[slow, fair, good].map(r => `${r.how.toLowerCase()} after ${r.t.toFixed(1)} s at ${Math.round(r.web * 100)}%`).join(', ')}; ${list.length} threads; ${told.join('; ')}`)
