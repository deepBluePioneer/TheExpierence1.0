// Locked rooms and their keys (locksOf in walls.js): can every museum be finished, and is everything where its rule says?
//   node check_locks.mjs [how many museums, 120]        from this folder; about half a minute
import { createRequire } from 'node:module'
import os from 'node:os'
import { Worker, isMainThread, parentPort } from 'node:worker_threads'
import { artList, fitOut, makeLevel } from './make_level.mjs'
const W = createRequire(import.meta.url)('./walls.js')

function wrongWith(L) {
  const wrong = [], T = L.tile, kind = new Map(L.spaces.map(s => [s.name, s.kind])), start = kind.has('Elevator') ? 'Elevator' : 'Lobby', ok = (yes, text) => { if (!yes) wrong.push(text) }
  // Walk it as players would: every door is shut until its key is in hand, and a key only once its room is reached.
  const shutBy = new Map(L.locks.flatMap(l => l.doors.map(d => [d.opening, l.name]))), have = new Set(), seen = new Set([start])
  const walk = (open, from = seen) => {
    for (let more = true; more;) {
      more = false
      L.openings.forEach(({ a, b }, k) => { if (open(k) && from.has(a) !== from.has(b)) { from.add(a); from.add(b); more = true } })
    }
    return from
  }
  const everywhere = walk(() => true, new Set([start])), paintings = rooms => L.hung.filter(p => rooms.has(p.room)).length
  walk(k => !shutBy.has(k))
  const free = paintings(seen) / Math.max(1, paintings(everywhere))
  for (let more = true; more;) {
    more = false
    for (const l of L.locks) if (!have.has(l.name) && seen.has(l.key.room)) { have.add(l.name); more = true }
    walk(k => !shutBy.has(k) || have.has(shutBy.get(k)))
  }
  ok(have.size === L.locks.length, `keys nobody can get: ${L.locks.filter(l => !have.has(l.name)).map(l => l.name)}`)
  ok(seen.size === everywhere.size, `rooms nobody can reach: ${[...everywhere].filter(r => !seen.has(r))}`)
  ok(free >= 0.4 || !L.locks.length, `only ${Math.round(free * 100)}% of the paintings can be reached without a key`)
  ok(new Set(L.locks.map(l => l.name)).size === L.locks.length && new Set(L.locks.map(l => l.sides)).size === L.locks.length, 'two locks of one colour or shape')
  ok(new Set(L.locks.map(l => l.key.hung)).size === L.locks.length, 'two keys behind one painting')
  for (const { name, room, doors, key } of L.locks) {
    ok(!['Elevator', 'Lobby'].includes(room) && kind.get(room) === 'Room', `${name}: ${room} may not be locked`)
    ok(L.openings.every((o, k) => o.a !== room && o.b !== room || doors.some(d => d.opening === k)), `${name}: a way into ${room} is not locked`)
    // The key's room is next door: along corridors only.
    const near = new Set([room]), beside = new Set()
    for (const at of near) for (const o of L.openings) if (o.a === at || o.b === at) { const to = o.a === at ? o.b : o.a; if (kind.get(to) === 'Room') beside.add(to); else near.add(to) }
    ok(key.room !== room && beside.has(key.room), `${name}: its key is in the ${key.room}, not next to the ${room}`)
    // The painting covers the alcove, whole; there is nothing but outside behind it, and one can reach it from the floor.
    const p = L.hung[key.hung], along = (key.wall[0] - p.o[0]) * p.u[0] + (key.wall[1] - p.o[1]) * p.u[1], floor = L.spaces.find(s => s.name === key.room).floor || 0, { half, deep, shell } = W.ALCOVE
    ok(p.room === key.room && along - half > p.a0 && along + half < p.a1 && key.low > p.y0 && key.high < p.y1, `${name}: ${p.art.title} doesn't cover its alcove`)
    ok(key.low - floor > 4 && key.at[1] - floor < 8, `${name}: its key hangs ${(key.at[1] - floor).toFixed(1)} over the floor`)
    for (const a of [-half - shell, half + shell]) for (const d of [0.6, 0.5 + deep + shell]) {
      const [x, z] = [0, 1].map(c => key.wall[c] + key.u[c] * a - key.n[c] * d)
      ok(!L.walls.owner.has(`${Math.floor(x / T)},${Math.floor(z / T)}`), `${name}: its alcove is in the ${L.walls.owner.get(`${Math.floor(x / T)},${Math.floor(z / T)}`)}`)
    }
    for (const d of doors) {
      const under = d.y1 - d.y0
      ok(under > 10 && d.y1 <= d.high, `${name}: a door ${under.toFixed(1)} high`)
      // Where its two leaves go when it opens: a wall with nothing in it.
      const { axis, line, s0, s1 } = L.openings[d.opening]
      for (const t of [s0 - 1, s1]) { const e = L.walls.edges.get(axis === 'x' ? `x,${t},${line}` : `z,${line},${t}`); ok(e && !e.door && !e.hole && !e.alcove, `${name}: no wall beside its door for it to slide into`) }
    }
  }
  return wrong
}

if (isMainThread) {
  const many = +process.argv[2] || 120, art = await artList(), jobs = Array.from({ length: many }, (_, k) => [7000 + k, 8 + k % 23]), counts = {}
  let bad = 0, none = 0
  await Promise.all(Array.from({ length: Math.min(6, os.cpus().length - 2) }, () => new Promise((done, fail) => {
    const worker = new Worker(new URL(import.meta.url)), next = () => jobs.length ? worker.postMessage([...jobs.shift(), art]) : (worker.terminate(), done())
    worker.on('error', fail)
    worker.on('message', ({ seed, rooms, locks, wrong }) => {
      counts[locks] = (counts[locks] || 0) + 1
      if (!locks) none++
      if (wrong.length) { bad++; console.log(`seed ${seed}, ${rooms} rooms: ${wrong.join('; ')}`) }
      next()
    })
    next()
  })))
  console.log(`${many} museums; locked rooms in each: ${Object.entries(counts).map(([n, k]) => `${n} in ${k}`).join(', ')}`)
  console.log(bad ? `${bad} BROKEN` : 'every one can be finished, and every key and door is where it should be')
  process.exitCode = bad ? 1 : 0
} else parentPort.on('message', async ([seed, rooms, art]) => {
  const L = fitOut(JSON.parse(await makeLevel(seed, rooms)), W, art)
  parentPort.postMessage({ seed, rooms, locks: L.locks.length, wrong: wrongWith(L) })
})
