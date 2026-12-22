// Finds ways over the floors, as Roblox's PathfindingService does: a grid of
// everywhere an agent fits, joined up by the climb routes. An approximation of
// Roblox's own mesh, which can't be read: close, but not the same path each time.
//   const path = createNav(parts, links, bounds)   path(agent, from, to)   path.strips(radius, height)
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

  const kept = new Map()
  function meshFor(radius, height) {
    const key = `${radius} ${height}`
    if (kept.has(key)) return kept.get(key)
    const nodes = [], at = columns.map((all, cell) => all.filter(([, top, flat], k) => flat && !all.some((o, n) => n !== k && o[1] > top && o[0] < top + height)).map(([, y]) => nodes.push({ cell, y, x: x0 + (Math.floor(cell / deep) + 0.5) * CELL, z: z0 + (cell % deep + 0.5) * CELL, id: nodes.length }) - 1))
    const beside = (node, di, dj) => {
      const i = Math.floor(node.cell / deep) + di, j = node.cell % deep + dj
      if (i < 0 || j < 0 || i >= wide || j >= deep) return -1
      return at[i * deep + j].find(id => Math.abs(nodes[id].y - node.y) <= CLIMB) ?? -1
    }
    for (const node of nodes) node.next = [[1, 0], [0, 1], [-1, 0], [0, -1]].map(([i, j]) => beside(node, i, j))
    // How far each is from an edge or a wall, spreading in from those beside one.
    const edge = new Float32Array(nodes.length).fill(Infinity), queue = []
    for (const node of nodes) if (node.next.includes(-1)) { edge[node.id] = 0.5; node.from = node; queue.push(node) }
    for (let k = 0; k < queue.length; k++) for (const id of queue[k].next) {
      if (id < 0) continue
      const far = Math.hypot(nodes[id].x - queue[k].from.x, nodes[id].z - queue[k].from.z) + 0.5
      if (far < edge[id] - 1e-3 && far <= radius + 2) { edge[id] = far; nodes[id].from = queue[k].from; queue.push(nodes[id]) }
    }
    const open = nodes.map(n => edge[n.id] >= radius), mesh = { nodes, at, open }
    for (const node of nodes) {
      node.ways = []
      if (!open[node.id]) continue
      const [e, s, w, n] = node.next
      for (const id of node.next) if (id >= 0 && open[id]) node.ways.push([id, 1])
      for (const [a, k] of [[e, 1], [e, 3], [w, 1], [w, 3]]) { // corner to corner, where both squares between are open too
        const id = a >= 0 && open[a] ? nodes[a].next[k] : -1, other = [e, s, w, n][k]
        if (id >= 0 && open[id] && other >= 0 && open[other]) node.ways.push([id, Math.SQRT2])
      }
    }
    mesh.links = new Map() // node -> [[node, studs, from, to]]
    for (const [a, b] of links) {
      const [i, j] = [near(mesh, a), near(mesh, b)]
      if (i === undefined || j === undefined) continue
      const long = Math.hypot(...a.map((v, k) => v - b[k]))
      for (const [from, to, p, q] of [[i, j, a, b], [j, i, b, a]]) { if (!mesh.links.has(from)) mesh.links.set(from, []); mesh.links.get(from).push([to, long, p, q]) }
    }
    kept.set(key, mesh)
    return mesh
  }
  function near({ nodes, at, open }, [x, y, z]) {
    let best, least = SNAP
    const [i, j] = [Math.floor((x - x0) / CELL), Math.floor((z - z0) / CELL)]
    for (let a = Math.max(0, i - SNAP); a <= Math.min(wide - 1, i + SNAP); a++) for (let b = Math.max(0, j - SNAP); b <= Math.min(deep - 1, j + SNAP); b++) for (const id of at[a * deep + b]) {
      const n = nodes[id], far = Math.hypot(n.x - x, n.z - z) + Math.abs(n.y - y) * 0.5
      if (open[id] && far < least) { least = far; best = id }
    }
    return best
  }

  // Where an agent can stand, to draw -> [{ x0, x1, z0, z1, y, cut }]: strips of squares; cut: a floor with no way to most of the rest.
  path.strips = (radius, height) => {
    const { nodes, open, links } = meshFor(radius, height), part = new Int32Array(nodes.length).fill(-1), sizes = [], strips = []
    for (const { id } of nodes) {
      if (!open[id] || part[id] >= 0) continue
      const all = [id], mine = sizes.length
      part[id] = mine
      for (let k = 0; k < all.length; k++) for (const [to] of [...nodes[all[k]].ways, ...links.get(all[k]) || []]) if (part[to] < 0) { part[to] = mine; all.push(to) }
      sizes.push(all.length)
    }
    const main = sizes.indexOf(Math.max(...sizes)), done = new Uint8Array(nodes.length)
    for (const first of nodes) {
      if (!open[first.id] || done[first.id]) continue
      let last = first
      for (let next = first; next && open[next.id] && !done[next.id] && Math.abs(next.y - first.y) < 0.01 && part[next.id] === part[first.id]; next = nodes[next.next[1]]) { done[next.id] = 1; last = next }
      if (part[first.id] !== main && columns[first.cell].some(([, top]) => top < first.y - 0.5)) continue // on top of something, not a floor
      strips.push({ x0: first.x - CELL / 2, x1: first.x + CELL / 2, z0: first.z - CELL / 2, z1: last.z + CELL / 2, y: first.y, cut: part[first.id] !== main })
    }
    return strips
  }
  return path

  // -> [{ p, link }] from one point to another, or undefined. cost: what a stud of climb route counts as.
  function path({ radius, height, spacing, cost }, from, to) {
    const mesh = meshFor(radius, height), { nodes } = mesh, first = near(mesh, from), last = near(mesh, to)
    if (first === undefined || last === undefined) return
    const goal = nodes[last], sure = Math.min(1, cost), guess = n => Math.hypot(n.x - goal.x, n.z - goal.z) * sure
    const spent = new Float32Array(nodes.length).fill(Infinity), came = new Map(), heap = [], done = new Uint8Array(nodes.length)
    const push = (id, f) => { let k = heap.push([f, id]) - 1; while (k) { const up = k - 1 >> 1; if (heap[up][0] <= heap[k][0]) break; [heap[up], heap[k]] = [heap[k], heap[up]]; k = up } }
    const pop = () => {
      const top = heap[0], end = heap.pop()
      if (heap.length) { heap[0] = end; for (let k = 0;;) { let c = 2 * k + 1; if (c >= heap.length) break; if (c + 1 < heap.length && heap[c + 1][0] < heap[c][0]) c++; if (heap[k][0] <= heap[c][0]) break; [heap[k], heap[c]] = [heap[c], heap[k]]; k = c } }
      return top[1]
    }
    spent[first] = 0
    push(first, 0)
    while (heap.length) {
      const id = pop()
      if (done[id]) continue
      done[id] = 1
      if (id === last) break
      const go = (to, more, link) => { const all = spent[id] + more; if (all < spent[to] - 1e-6) { spent[to] = all; came.set(to, [id, link]); push(to, all + guess(nodes[to])) } }
      for (const [to, far] of nodes[id].ways) go(to, far)
      for (const [to, far, p, q] of mesh.links.get(id) || []) go(to, far * cost, [p, q])
    }
    if (!done[last]) return
    // Back from the end, in stretches of floor between climbs.
    const legs = [[]]
    for (let id = last; ; ) {
      legs[0].unshift(nodes[id])
      const step = came.get(id)
      if (!step) break
      if (step[1]) legs.unshift([], step[1]), legs.unshift(legs.shift())
      id = step[0]
    }
    const clear = (a, b) => { // straight from a to b, all of it open
      const n = Math.ceil(Math.hypot(b.x - a.x, b.z - a.z) / 0.4)
      let y = a.y
      for (let k = 1; k <= n; k++) {
        const x = a.x + (b.x - a.x) * k / n, z = a.z + (b.z - a.z) * k / n, id = mesh.at[Math.floor((x - x0) / CELL) * deep + Math.floor((z - z0) / CELL)].find(id => mesh.open[id] && Math.abs(nodes[id].y - y) <= CLIMB)
        if (id === undefined) return false
        y = nodes[id].y
      }
      return true
    }
    const way = []
    for (const leg of legs) {
      if (Array.isArray(leg[0])) { for (const p of leg) way.push({ p, link: true }); continue }
      const kept = [leg[0]]
      for (let k = 0; k < leg.length - 1;) { let n = Math.min(leg.length - 1, k + 60); while (n > k + 1 && !clear(leg[k], leg[n])) n--; kept.push(leg[k = n]) }
      way.push({ p: [kept[0].x, kept[0].y, kept[0].z] })
      for (let k = 1; k < kept.length; k++) {
        const [a, b] = [kept[k - 1], kept[k]], n = Math.max(1, Math.round(Math.hypot(b.x - a.x, b.z - a.z) / spacing))
        for (let i = 1; i <= n; i++) {
          const x = a.x + (b.x - a.x) * i / n, z = a.z + (b.z - a.z) * i / n, last = way.at(-1).p[1]
          const id = mesh.at[Math.floor((x - x0) / CELL) * deep + Math.floor((z - z0) / CELL)].reduce((best, id) => best === undefined || Math.abs(nodes[id].y - last) < Math.abs(nodes[best].y - last) ? id : best, undefined)
          way.push({ p: [x, id === undefined ? last : nodes[id].y, z] })
        }
      }
    }
    // It starts and ends where it was asked to, if that is on the same floor.
    for (const [end, asked] of [[way[0], from], [way.at(-1), to]]) if (!end.link && Math.hypot(end.p[0] - asked[0], end.p[2] - asked[2]) < 1.5) end.p = [asked[0], end.p[1], asked[2]]
    return way
  }
}
