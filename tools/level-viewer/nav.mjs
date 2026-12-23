// Finds ways over the floors, as Roblox's PathfindingService does: a grid of
// everywhere an agent fits, joined up by the climb routes. An approximation of
// Roblox's own mesh, which can't be read: close, but not the same path each time.
//   const path = createNav(parts, links, bounds)   path(agent, from, to)   path.strips(radius, height)
//     agent: { radius, height, spacing, cost, shut }   shut: doors that are shut now, [{ name, box: [x0, x1, z0, z1] }]; none if left out
import { hit } from './proving_rules.mjs'
const CELL = 1, CLIMB = 1.5, SNAP = 6 // studs: a square, the highest step, how far off the floor's edge a way may start or end

// parts: as in proving_grounds.json, solid ones only. links: [from, to] points.
export function createNav(parts, links, bounds) {
  const [x0, z0, x1, z1] = bounds.map(v => Math.floor(v) - CELL / 2) // squares' middles are on whole studs: in the middle of a wall a stud thick, not on its faces
  const wide = Math.ceil((x1 - x0) / CELL), deep = Math.ceil((z1 - z0) / CELL)
  // The solid stretches over each square's middle, low to high: [bottom, top, can be stood on].
  const columns = Array.from({ length: wide * deep }, () => [])
  for (const part of parts) {
    const m = part.turn || [1, 0, 0, 0, 1, 0, 0, 0, 1], far = k => (Math.abs(m[k]) * part.size[0] + Math.abs(m[k + 3]) * part.size[1] + Math.abs(m[k + 6]) * part.size[2]) / 2
    const [a, b] = [Math.max(0, Math.floor((part.at[0] - far(0) - x0) / CELL)), Math.min(wide - 1, Math.floor((part.at[0] + far(0) - x0) / CELL))]
    const [c, d] = [Math.max(0, Math.floor((part.at[2] - far(2) - z0) / CELL)), Math.min(deep - 1, Math.floor((part.at[2] + far(2) - z0) / CELL))]
    const high = far(1) + 1, box = part.shape === 'Block' && !part.turn && [part.at[1] - far(1), part.at[1] + far(1), true]
    for (let i = a; i <= b; i++) for (let j = c; j <= d; j++) {
      const x = x0 + (i + 0.5) * CELL, z = z0 + (j + 0.5) * CELL
      if (box) { if (Math.abs(x - part.at[0]) < far(0) + 1e-6 && Math.abs(z - part.at[2]) < far(2) + 1e-6) columns[i * deep + j].push(box); continue }
      const top = hit(part, [x, part.at[1] + high, z], [0, -2 * high, 0]), low = top && hit(part, [x, part.at[1] - high, z], [0, 2 * high, 0])
      if (low) columns[i * deep + j].push([part.at[1] - high + low.t * 2 * high, part.at[1] + high - top.t * 2 * high, top.n[1] > 0.7])
    }
  }
  for (const [k, all] of columns.entries()) {
    all.sort((a, b) => a[0] - b[0])
    // Where two floors meet, both reach the square: one is enough.
    columns[k] = all.filter((p, n) => !all.some((o, m) => m < n && p[2] && o[2] && Math.abs(o[1] - p[1]) < 0.01))
  }

  // A mesh with some doors shut: nobody's middle comes closer to one than their radius. part: which floor each square is on, so that
  // there is no looking for a way where there is none.
  let scratch // path's own lists, used again and again
  const barred = new Map()
  function meshWith(shut, radius, height) {
    const key = `${radius} ${height} ${shut.map(d => d.name).sort().join()}`
    if (barred.has(key)) return barred.get(key)
    const mesh = meshFor(radius, height), { count, xs, zs } = mesh, open = mesh.open.slice()
    if (shut.length) for (let id = 0; id < count; id++) if (open[id] && shut.some(({ box: [a, b, c, d] }) => xs[id] > a - radius && xs[id] < b + radius && zs[id] > c - radius && zs[id] < d + radius)) open[id] = 0
    const part = new Int32Array(count).fill(-1), all = new Int32Array(count)
    for (let first = 0; first < count; first++) {
      if (!open[first] || part[first] >= 0) continue
      part[first] = first
      all[0] = first
      let n = 1
      for (let k = 0; k < n; k++) mesh.ways(all[k], to => { if (open[to] && part[to] < 0) { part[to] = first; all[n++] = to } }, true)
    }
    if (barred.size > 16) barred.delete(barred.keys().next().value)
    barred.set(key, { ...mesh, open, part })
    return barred.get(key)
  }

  // The squares one can stand on, by number, in plain lists of numbers: a museum has hundreds of thousands. xs, ys, zs: their middles.
  // starts: those of a column are starts[column] up to starts[column + 1]. sides: the four beside each, -1 if none.
  const kept = new Map(), SIDES = [[1, 0], [0, 1], [-1, 0], [0, -1]], CORNERS = [[0, 1], [0, 3], [2, 1], [2, 3]]
  function meshFor(radius, height) {
    const key = `${radius} ${height}`
    if (kept.has(key)) return kept.get(key)
    const starts = new Int32Array(columns.length + 1), tops = []
    for (let cell = 0; cell < columns.length; cell++) {
      const all = columns[cell]
      for (let k = 0; k < all.length; k++) { const top = all[k][1]; if (all[k][2] && !all.some((o, n) => n !== k && o[1] > top && o[0] < top + height)) tops.push(top) }
      starts[cell + 1] = tops.length
    }
    const count = tops.length, ys = Float64Array.from(tops), xs = new Float64Array(count), zs = new Float64Array(count), cells = new Int32Array(count), sides = new Int32Array(count * 4).fill(-1)
    for (let cell = 0; cell < columns.length; cell++) for (let id = starts[cell]; id < starts[cell + 1]; id++) { cells[id] = cell; xs[id] = x0 + (Math.floor(cell / deep) + 0.5) * CELL; zs[id] = z0 + (cell % deep + 0.5) * CELL }
    for (let id = 0; id < count; id++) {
      const i = Math.floor(cells[id] / deep), j = cells[id] % deep
      for (let k = 0; k < 4; k++) {
        const a = i + SIDES[k][0], b = j + SIDES[k][1]
        if (a < 0 || b < 0 || a >= wide || b >= deep) continue
        for (let to = starts[a * deep + b]; to < starts[a * deep + b + 1]; to++) if (Math.abs(ys[to] - ys[id]) <= CLIMB) { sides[id * 4 + k] = to; break }
      }
    }
    // How far each is from an edge or a wall, spreading in from those beside one.
    const edge = new Float32Array(count).fill(Infinity), from = new Int32Array(count), queue = []
    for (let id = 0; id < count; id++) for (let k = 0; k < 4; k++) if (sides[id * 4 + k] < 0) { edge[id] = 0.5; from[id] = id; queue.push(id); break }
    for (let q = 0; q < queue.length; q++) for (let k = 0; k < 4; k++) {
      const id = sides[queue[q] * 4 + k]
      if (id < 0) continue
      const by = from[queue[q]], far = Math.hypot(xs[id] - xs[by], zs[id] - zs[by]) + 0.5
      if (far < edge[id] - 1e-3 && far <= radius + 2) { edge[id] = far; from[id] = by; queue.push(id) }
    }
    const open = new Uint8Array(count), free = new Uint8Array(count) // free: which ways there are from each, a bit for every side and then every corner
    for (let id = 0; id < count; id++) open[id] = edge[id] >= radius ? 1 : 0
    for (let id = 0; id < count; id++) {
      if (!open[id]) continue
      const is = to => to >= 0 && open[to] === 1
      for (let k = 0; k < 4; k++) if (is(sides[id * 4 + k])) free[id] |= 1 << k
      for (let c = 0; c < 4; c++) { // corner to corner, where both squares between are open too
        const [a, k] = CORNERS[c], by = sides[id * 4 + a]
        if (is(by) && is(sides[by * 4 + k]) && is(sides[id * 4 + k])) free[id] |= 16 << c
      }
    }
    const links_ = new Map() // square -> [[square, studs, from, to]]
    const ways = (id, visit, linked) => {
      const bits = free[id]
      for (let k = 0; k < 4; k++) if (bits & 1 << k) visit(sides[id * 4 + k], 1)
      for (let c = 0; c < 4; c++) if (bits & 16 << c) visit(sides[sides[id * 4 + CORNERS[c][0]] * 4 + CORNERS[c][1]], Math.SQRT2)
      if (linked) for (const [to] of links_.get(id) || []) visit(to)
    }
    const mesh = { count, xs, ys, zs, cells, starts, sides, open, ways, links: links_ }
    for (const [a, b] of links) {
      const [i, j] = [near(mesh, a), near(mesh, b)]
      if (i === undefined || j === undefined) continue
      const long = Math.hypot(...a.map((v, k) => v - b[k]))
      for (const [from, to, p, q] of [[i, j, a, b], [j, i, b, a]]) { if (!links_.has(from)) links_.set(from, []); links_.get(from).push([to, long, p, q]) }
    }
    kept.set(key, mesh)
    return mesh
  }
  function near({ xs, ys, zs, starts, open }, [x, y, z]) {
    let best, least = SNAP
    const [i, j] = [Math.floor((x - x0) / CELL), Math.floor((z - z0) / CELL)]
    for (let a = Math.max(0, i - SNAP); a <= Math.min(wide - 1, i + SNAP); a++) for (let b = Math.max(0, j - SNAP); b <= Math.min(deep - 1, j + SNAP); b++) for (let id = starts[a * deep + b]; id < starts[a * deep + b + 1]; id++) {
      if (!open[id]) continue
      const far = Math.hypot(xs[id] - x, zs[id] - z) + Math.abs(ys[id] - y) * 0.5
      if (far < least) { least = far; best = id }
    }
    return best
  }

  // Where an agent can stand, to draw -> [{ x0, x1, z0, z1, y, cut }]: strips of squares; cut: a floor with no way to most of the rest.
  path.strips = (radius, height) => {
    const { count, xs, ys, zs, cells, sides, open, ways } = meshFor(radius, height), part = new Int32Array(count).fill(-1), sizes = [], strips = []
    for (let id = 0; id < count; id++) {
      if (!open[id] || part[id] >= 0) continue
      const all = [id], mine = sizes.length
      part[id] = mine
      for (let k = 0; k < all.length; k++) ways(all[k], to => { if (part[to] < 0) { part[to] = mine; all.push(to) } }, true)
      sizes.push(all.length)
    }
    const main = sizes.indexOf(Math.max(...sizes)), done = new Uint8Array(count)
    for (let first = 0; first < count; first++) {
      if (!open[first] || done[first]) continue
      let last = first
      for (let next = first; next >= 0 && open[next] && !done[next] && Math.abs(ys[next] - ys[first]) < 0.01 && part[next] === part[first]; next = sides[next * 4 + 1]) { done[next] = 1; last = next }
      if (part[first] !== main && columns[cells[first]].some(([, top]) => top < ys[first] - 0.5)) continue // on top of something, not a floor
      strips.push({ x0: xs[first] - CELL / 2, x1: xs[first] + CELL / 2, z0: zs[first] - CELL / 2, z1: zs[last] + CELL / 2, y: ys[first], cut: part[first] !== main })
    }
    return strips
  }
  return path

  // -> [{ p, link }] from one point to another, or undefined. cost: what a stud of climb route counts as.
  function path({ radius, height, spacing, cost, shut }, from, to) {
    const mesh = shut ? meshWith(shut, radius, height) : meshFor(radius, height), { count, xs, ys, zs, starts, open } = mesh, first = near(mesh, from), last = near(mesh, to)
    if (first === undefined || last === undefined || mesh.part && mesh.part[first] !== mesh.part[last]) return
    const sure = Math.min(1, cost), guess = id => Math.hypot(xs[id] - xs[last], zs[id] - zs[last]) * sure
    if (!scratch || scratch.spent.length < count) scratch = { spent: new Float32Array(count).fill(Infinity), came: new Int32Array(count).fill(-1), done: new Uint8Array(count) }
    const { spent, came, done } = scratch, seen = [], over = new Map(), keys = [], ids = [] // over: the climb by which one came to a square
    const swap = (a, b) => { const k = keys[a], id = ids[a]; keys[a] = keys[b]; ids[a] = ids[b]; keys[b] = k; ids[b] = id }
    const push = (id, f) => { let k = keys.push(f) - 1; ids.push(id); while (k) { const up = k - 1 >> 1; if (keys[up] <= keys[k]) break; swap(up, k); k = up } }
    const pop = () => {
      const top = ids[0], key = keys.pop(), end = ids.pop(), n = keys.length
      if (n) { keys[0] = key; ids[0] = end; for (let k = 0;;) { let c = 2 * k + 1; if (c >= n) break; if (c + 1 < n && keys[c + 1] < keys[c]) c++; if (keys[k] <= keys[c]) break; swap(k, c); k = c } }
      return top
    }
    let id = first
    const go = (to, more, link) => {
      const all = spent[id] + more
      if (!(all < spent[to] - 1e-6)) return
      if (spent[to] === Infinity) seen.push(to)
      spent[to] = all; came[to] = id
      if (link) over.set(to, link); else if (over.size) over.delete(to)
      push(to, all + guess(to))
    }
    const step = (to, far) => { if (open[to]) go(to, far) }
    spent[first] = 0; seen.push(first)
    push(first, 0)
    while (keys.length) {
      id = pop()
      if (done[id]) continue
      done[id] = 1
      if (id === last) break
      mesh.ways(id, step)
      for (const [to, far, p, q] of mesh.links.get(id) || []) go(to, far * cost, [p, q])
    }
    // Back from the end, in stretches of floor between climbs.
    const found = done[last], legs = [[]]
    if (found) for (let at = last; ;) {
      legs[0].push(at)
      if (came[at] < 0) break
      const link = over.get(at)
      if (link) legs.unshift([], link), legs.unshift(legs.shift())
      at = came[at]
    }
    for (const at of seen) { spent[at] = Infinity; came[at] = -1; done[at] = 0 }
    if (!found) return
    for (const leg of legs) if (!Array.isArray(leg[0])) leg.reverse()
    const column = (x, z) => Math.floor((x - x0) / CELL) * deep + Math.floor((z - z0) / CELL)
    const clear = (a, b) => { // straight from a to b, all of it open
      const n = Math.ceil(Math.hypot(xs[b] - xs[a], zs[b] - zs[a]) / 0.4)
      let y = ys[a]
      for (let k = 1; k <= n; k++) {
        const c = column(xs[a] + (xs[b] - xs[a]) * k / n, zs[a] + (zs[b] - zs[a]) * k / n)
        let on = -1
        for (let q = starts[c]; q < starts[c + 1]; q++) if (open[q] && Math.abs(ys[q] - y) <= CLIMB) { on = q; break }
        if (on < 0) return false
        y = ys[on]
      }
      return true
    }
    const way = []
    for (const leg of legs) {
      if (Array.isArray(leg[0])) { for (const p of leg) way.push({ p, link: true }); continue }
      const kept = [leg[0]]
      for (let k = 0; k < leg.length - 1;) { let n = Math.min(leg.length - 1, k + 60); while (n > k + 1 && !clear(leg[k], leg[n])) n--; kept.push(leg[k = n]) }
      way.push({ p: [xs[kept[0]], ys[kept[0]], zs[kept[0]]] })
      for (let k = 1; k < kept.length; k++) {
        const [a, b] = [kept[k - 1], kept[k]], n = Math.max(1, Math.round(Math.hypot(xs[b] - xs[a], zs[b] - zs[a]) / spacing))
        for (let i = 1; i <= n; i++) {
          const x = xs[a] + (xs[b] - xs[a]) * i / n, z = zs[a] + (zs[b] - zs[a]) * i / n, last = way.at(-1).p[1], c = column(x, z)
          let id = starts[c] < starts[c + 1] ? starts[c] : undefined
          for (let q = starts[c] + 1; q < starts[c + 1]; q++) if (Math.abs(ys[q] - last) < Math.abs(ys[id] - last)) id = q
          way.push({ p: [x, id === undefined ? last : ys[id], z] })
        }
      }
    }
    // It starts and ends where it was asked to, if that is on the same floor.
    for (const [end, asked] of [[way[0], from], [way.at(-1), to]]) if (!end.link && Math.hypot(end.p[0] - asked[0], end.p[2] - asked[2]) < 1.5) end.p = [asked[0], end.p[1], asked[2]]
    return way
  }
}
