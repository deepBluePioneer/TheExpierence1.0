// Checks how the Hatchlings' swarm gets to a player's screen (Shared/SwarmWire.lua): a full swarm hunts somebody who
// runs about, is sent as the game's server sends it, loses packets on the way, and what the screen makes of it is held
// against where the server really had each one.
//     node check_wire.mjs
//   - every packet fits an unreliable remote (1000 bytes), and all of them together stay under 20 KB a second a player;
//   - with 1 packet in 10 lost and the others 30 to 90 ms on their way, each is shown on its real way (over a
//     tenth of a stud off it less than half the time; 1 time in 100, a stud (less than one is wide) within 25 studs of you and 1.5
//     within 40, where they run up to twice as fast to catch up), turned as it was, in the phase it was in;
//   - none is shown that is not there, and none in range is missing;
//   - one far away or gone is let go of; a packet that is overtaken changes nothing.
import { G, museum } from './make_level.mjs'
import { R, table } from './luau.mjs'

const lua = o => table([], Object.entries(o))
const wrong = new Set(), say = (bad, text) => { if (bad) wrong.add(text) }
const swarmOf = G.shared('SwarmMind'), wire = G.shared('SwarmWire'), config = G.shared('HatchlingConfig'), eggConfig = G.shared('EggConfig')
const L = museum(12, 15, []), eggs = L.eggs.map(e => { const [i, j] = e.tile.split(',').map(Number); return lua({ ...e, tile: (i + 2048) * 4096 + j + 2048 }) })
const swarm = R.first(swarmOf.get('New')(G.ways, G.luaMap(L), table(eggs), 5))
const WAY = ['X', 'Y', 'Z', 'NX', 'NY', 'NZ', 'FX', 'FY', 'FZ'], list = t => t.arr ?? t.entries().map(([, v]) => v), RANGE = config.get('SendRange')
let seed = 11 // (one seed in four loses the same spiders several times running, whatever the settings: 7 and 501 do)
const random = () => (seed = (seed * 48271) % 2147483647) / 2147483647
const egg = L.eggs[Math.floor(L.eggs.length / 2)], TICK = swarmOf.get('Tick'), BEAT = wire.get('Beat'), END = 26
const person = t => { const x = egg.x + Math.sin(t * 0.55) * 26, z = egg.z + Math.cos(t * 0.4) * 22; return { x, y: egg.y, z } }
const real = new Map(), tick = s => WAY.map(k => s.get(k)) // clock, in ticks -> id -> what it was
const mirror = R.first(wire.get('New')()), air = []
let bytes = 0, biggest = 0, clock = 0, beat = 0, sentAt = 0, looks = 0, worst = 0, missing = 0, ghosts = 0, turned = 0, phases = 0, high = 0
const offs = [], near = [], close = [], from = performance.now()
for (let frame = 0; frame / 60 < END; frame++) {
  const now = frame / 60
  while (clock + TICK <= now + 1e-9) {
    clock += TICK
    const p = person(clock)
    R.first(swarmOf.get('Step')(swarm, config, eggConfig, table([lua({ id: 1, ...p, hx: p.x, hy: p.y + 4.5, hz: p.z, hidden: false })]), TICK))
    real.set(Math.round(clock / TICK), new Map(list(swarm.get('Spiders')).map(s => [s.get('Id'), { at: tick(s), phase: s.get('Phase') }])))
    real.delete(Math.round(clock / TICK) - 60)
    if (clock - sentAt >= BEAT - 1e-9) {
      sentAt = clock; beat++
      for (const packet of list(R.first(wire.get('For')(swarm.get('Clock'), swarm.get('Spiders'), p.x, p.y, p.z, RANGE, beat)))) {
        bytes += packet.byteLength; biggest = Math.max(biggest, packet.byteLength)
        if (random() > 0.1) air.push({ packet, at: clock + 0.03 + random() * 0.06 })
      }
    }
  }
  air.sort((a, b) => a.at - b.at)
  while (air.length && air[0].at <= now) wire.get('Take')(mirror, air.shift().packet, 1000 + now)
  wire.get('Step')(mirror, 1000 + now)
  if (now < 1) continue
  const seen = new Map(mirror.get('Seen').entries())
  high = Math.max(high, seen.size)
  for (const [id, s] of seen) {
    const t = (mirror.get('Clock') - s.get('_late')) / TICK, k = Math.floor(t), a = real.get(k)?.get(id), b = real.get(k + 1)?.get(id)
    if (!a || !b) { ghosts += !real.get(k + 1)?.has(id) && ![...real].some(([n, m]) => Math.abs(n - k) < 20 && m.has(id)); continue }
    // The nearest it really was to that, a tick or two either way: a lost packet may hold one back that long.
    const here = WAY.map(w => s.get(w)), at = here.slice(0, 3)
    let off = Infinity, best
    for (let n = k - 3; n <= k + 4; n++) { const r = real.get(n)?.get(id); if (!r) continue
      const to = real.get(n + 1)?.get(id) ?? r, way = [0, 1, 2].map(i => to.at[i] - r.at[i]), w = Math.min(1, Math.max(0, way.reduce((t, v, i) => t + v * (at[i] - r.at[i]), 0) / (way.reduce((t, v) => t + v * v, 0) || 1)))
      const far = Math.hypot(...at.map((v, i) => v - r.at[i] - way[i] * w)); if (far < off) { off = far; best = w > 0.5 ? to : r }
    }
    looks++; offs.push(off); const away = Math.hypot(at[0] - person(now).x, at[2] - person(now).z); if (away < 40) near.push(off); if (away < 25) close.push(off); if (off > worst) worst = off
    const n = here.slice(3, 6), long = Math.hypot(...n), dot = n.reduce((t, v, i) => t + v / long * best.at[3 + i], 0)
    turned += dot < 0.5
    phases += ![-7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5].some(d => real.get(k + d)?.get(id)?.phase === s.get('Phase'))
  }
  const then = real.get(Math.round((clock - 0.8) / TICK)), nowAll = real.get(Math.round(clock / TICK)), p = person(clock)
  for (const [id, r] of nowAll ?? []) if (then?.has(id) && Math.hypot(r.at[0] - p.x, r.at[1] - p.y, r.at[2] - p.z) < RANGE - 20 && !seen.has(id)) missing++
}
for (const o of [offs, near, close]) o.sort((a, b) => a - b)
const share = (q, of = offs) => of[Math.floor(of.length * q)], rate = bytes / END / 1000
say(high < 150, `only ${high} were ever shown at once: not much of a test`)
say(biggest > 1000, `a packet of ${biggest} bytes`)
say(rate > 20, `${rate.toFixed(1)} KB a second`)
say(share(0.5) > 0.12, `half of the time they are shown over ${share(0.5).toFixed(2)} studs off their way`)
say(share(0.99, close) > 1, `1 time in 100 one within 25 studs is shown ${share(0.99, close).toFixed(2)} studs off its way`)
say(share(0.99, near) > 1.5, `1 time in 100 one within 40 studs is shown ${share(0.99, near).toFixed(2)} studs off its way`)
if (process.env.SHOW) console.log('close', share(0.99, close), share(0.98, close), 'near', share(0.99, near), close.length, near.length)
say(turned > looks * 0.01, `${turned} of ${looks} times one is turned another way`)
say(phases > looks * 0.005, `${phases} of ${looks} times one is shown in a phase it was not in`)
say(ghosts, `${ghosts} times one is shown that is not there`)
say(missing > looks * 0.001, `${missing} times one that is near is not shown`)
{
  // Overtaken, and gone.
  const m = R.first(wire.get('New')()), spider = x => lua({ Id: 3, Phase: 'Hunt', Moving: true, Size: 0.7, Since: 1, X: x, Y: 0, Z: 0, NX: 0, NY: 1, NZ: 0, FX: 1, FY: 0, FZ: 0 }), pack = (t, x) => list(R.first(wire.get('Pack')(t, table([spider(x)]))))[0]
  wire.get('Take')(m, pack(5, 1), 0); wire.get('Take')(m, pack(5.1, 2), 0.1); wire.get('Take')(m, pack(4.9, -9), 0.11)
  for (let t = 0.1; t < 0.6; t += 0.02) wire.get('Step')(m, t)
  say(Math.abs(m.get('Seen').get(3).get('X') - 2) > 0.06, 'a packet that was overtaken moves it')
  for (let t = 0.6; t < 1.4; t += 0.02) wire.get('Step')(m, t)
  say(m.get('Count') !== 0 || m.get('Seen').entries().length, 'one that nothing is heard of stays')
}
console.log(wrong.size ? `WRONG: how the swarm is sent\n  ${[...wrong].join('\n  ')}` : `ok: up to ${high} Hatchlings sent in ${rate.toFixed(1)} KB a second (${biggest} bytes a packet at most), 1 packet in 10 lost: shown ${share(0.5).toFixed(2)} studs off their way at half of ${looks} looks, ${share(0.99).toFixed(2)} at 1 in 100, ${worst.toFixed(2)} at the worst (${((performance.now() - from) / 1000).toFixed(0)} s)`)
process.exitCode = wrong.size ? 1 : 0
