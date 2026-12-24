// How whoever walks inside moves: as a Roblox character does with its usual settings, which the game keeps
// (16 studs a second, jumps 7.2 high, steps up on what is 2 studs high or less). Plain numbers, no screen.
//
//   const walker = createWalker(ground)
//     ground: { walls() -> [[ax, az, bx, bz]] through the middle of each wall, blocks() -> [{ l, r, b, f, top }] props,
//               floor(x, z) -> its height; undefined: none }
//   walker.step(body, wish, dt) -> whether it moved
//     body: { x, y (the feet), z, vx, vy, vz, on (stands on something) }     wish: { x, z (which way, 1 long at most), jump }
//   walker.clear(from, way, far) -> how far it is that way, to the first wall, prop or floor; `far` at most
export const SPEED = 16, JUMP = 7.2, GRAVITY = 196.2 // Humanoid.WalkSpeed and JumpHeight, Workspace.Gravity
export const TALL = 5, STEP = 2 // studs: the body, and HipHeight, which is how high it steps
const WIDE = 1, HALF = 0.5 // studs: half its width, and half a wall's thickness
const QUICK = 16 // how soon it is at full speed, and stands still (a second)

export function createWalker({ walls, blocks, floor }) {
  // The highest thing to stand on that the feet can reach.
  function under(x, z, feet, near) {
    const base = floor(x, z)
    let best = base !== undefined && base <= feet + STEP + 1e-6 ? base : undefined
    for (const { l, r, b, f, top } of near) if (x > l - HALF && x < r + HALF && z > b - HALF && z < f + HALF && top <= feet + STEP + 1e-6 && !(best >= top)) best = top
    return base === undefined ? undefined : best
  }
  function push(body, near, props) {
    const reach = WIDE + HALF
    for (const [ax, az, bx, bz] of near) {
      const ux = bx - ax, uz = bz - az, t = Math.max(0, Math.min(1, ((body.x - ax) * ux + (body.z - az) * uz) / (ux * ux + uz * uz)))
      const ox = body.x - ax - ux * t, oz = body.z - az - uz * t, off = Math.hypot(ox, oz)
      if (off >= reach || !off) continue
      body.x += ox / off * (reach - off)
      body.z += oz / off * (reach - off)
    }
    for (const { l, r, b, f, top } of props) {
      if (top <= body.y + STEP) continue
      const ox = body.x - Math.max(l, Math.min(r, body.x)), oz = body.z - Math.max(b, Math.min(f, body.z)), off = Math.hypot(ox, oz)
      if (off >= WIDE) continue
      if (off) { body.x += ox / off * (WIDE - off); body.z += oz / off * (WIDE - off); continue }
      const ways = [[l - WIDE - body.x, 0], [r + WIDE - body.x, 0], [0, b - WIDE - body.z], [0, f + WIDE - body.z]] // inside it: out the short way
      const [x, z] = ways.reduce((p, q) => Math.hypot(...q) < Math.hypot(...p) ? q : p)
      body.x += x
      body.z += z
    }
  }
  function step(body, { x, z, jump }, dt) {
    const from = [body.x, body.y, body.z], reach = SPEED * dt + 4
    const near = walls().filter(([ax, az, bx, bz]) => Math.min(ax, bx) < body.x + reach && Math.max(ax, bx) > body.x - reach && Math.min(az, bz) < body.z + reach && Math.max(az, bz) > body.z - reach)
    const props = blocks().filter(p => p.l < body.x + reach && p.r > body.x - reach && p.b < body.z + reach && p.f > body.z - reach)
    const many = Math.max(1, Math.ceil(dt * 120)), part = dt / many
    for (let n = 0; n < many; n++) {
      const share = 1 - Math.exp(-QUICK * part)
      body.vx += (x * SPEED - body.vx) * share
      body.vz += (z * SPEED - body.vz) * share
      const [wasX, wasZ] = [body.x, body.z]
      body.x += body.vx * part
      body.z += body.vz * part
      push(body, near, props)
      push(body, near, props) // twice, for corners
      let ground = under(body.x, body.z, body.y, props)
      if (ground === undefined) { // too high a step, or nothing there at all
        body.x = wasX
        body.z = wasZ
        ground = under(body.x, body.z, body.y, props) ?? body.y
      }
      if (body.on && jump) { body.on = false; body.vy = Math.sqrt(2 * GRAVITY * JUMP) }
      if (body.on && ground < body.y - STEP) { body.on = false; body.vy = 0 } // off an edge
      if (body.on) { body.y = ground; body.vy = 0; continue }
      body.y += body.vy * part - GRAVITY * part * part / 2
      body.vy -= GRAVITY * part
      if (body.vy <= 0 && body.y <= ground) Object.assign(body, { y: ground, vy: 0, on: true })
    }
    if (Math.hypot(body.vx, body.vz) < 0.05 && !x && !z) body.vx = body.vz = 0
    return Math.hypot(body.x - from[0], body.y - from[1], body.z - from[2]) > 1e-4 || !body.on
  }
  function clear([x, y, z], [dx, dy, dz], far) {
    let best = far
    for (const [ax, az, bx, bz] of walls()) { // to the wall's middle, less half of it
      const ux = bx - ax, uz = bz - az, side = dx * uz - dz * ux
      if (Math.abs(side) < 1e-9) continue
      const t = ((ax - x) * uz - (az - z) * ux) / side, s = ((ax - x) * dz - (az - z) * dx) / side
      if (t > 0 && t < best + HALF && s >= 0 && s <= 1) best = Math.max(0, Math.min(best, t - HALF * Math.hypot(ux, uz) * Math.hypot(dx, dz) / Math.abs(side)))
    }
    for (const { l, r, b, f, top, low = 0 } of blocks()) {
      let [t0, t1] = [0, best]
      for (const [p, d, from, to] of [[x, dx, l, r], [z, dz, b, f], [y, dy, low, top]]) {
        if (Math.abs(d) < 1e-9) { if (p < from || p > to) t1 = -1; continue }
        const [p0, p1] = [(from - p) / d, (to - p) / d]
        t0 = Math.max(t0, Math.min(p0, p1))
        t1 = Math.min(t1, Math.max(p0, p1))
      }
      if (t0 < t1) best = t0
    }
    if (dy < -1e-3) { const base = floor(x, z); if (base !== undefined) best = Math.min(best, Math.max(0, (y - base) / -dy)) }
    return best
  }
  return { step, clear }
}
