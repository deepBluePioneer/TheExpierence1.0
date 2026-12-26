// What the flamethrower does to the museum, nothing drawn: paintings char until the canvas has burnt through, the
// Theater's cast lose their shells, the ball monster runs, and walls and floors keep the marks. By the game's own Luau
// (BurnFeel.lua, Scorch.lua) with its own numbers (BurnConfig.lua), as FireService and ScorchService run it.
//
//   const burning = createBurning(load, hit)   load(name): a file of ReplicatedStorage/Shared, as Luau
//       hit(from, way, far) -> { far, at, n, keeps } or nothing: what is solid that way first; n: the way it faces,
//       keeps: whether it takes a mark     (scene.js's .hit)
//   burning.level(L)          a layout with .hung, or none: everything is whole again
//   burning.step(dt, fires, others)    fires: [x, y, z, dx, dy, dz, reach] or nothing, by who has it
//       others: { cast: [[x, y, z] of its feet, ...], ball: its middle or nothing, hangs(k): whether L.hung[k] is on its wall }
//   burning.things     a Map: 'Painting 3', 'Mascot 0' or 'Ball' -> { kind, n, state (BurnFeel's) }
//   burning.burn(kind, n) -> 0 to 1      burning.alight(kind, n)      burning.worth(fee, k) -> what painting k is worth of its fee
//   burning.onBall(who)       is called at every look at which the ball burns, and in whose flame it is
//   burning.marks      Scorch's: List by Id, Count     burning.fresh: the marks made or darkened since it was last emptied (a Set)
//   burning.douse()    all is out and the cast is whole     burning.clean()   no marks
//   burning.config     BurnConfig, a table
import { R, table } from './luau.mjs'

export const BURN_FILES = ['FlameConfig', 'BurnConfig', 'BurnFeel', 'Scorch'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const SLACK = 1, MIDDLE = 5 // studs: FireService's
const OUT = 0.3, EVEN = 0.06, CORNERS = [[1, 0], [-1, 0], [0, 1], [0, -1], [0.7, 0.7], [-0.7, 0.7], [0.7, -0.7], [-0.7, -0.7]] // ScorchService's
const NONE = []
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]

// Where a painting is: { at: the middle of its canvas, a little before it, across, high, u, n }.
export function canvasOf({ o, u, n, a0, a1, y0, y1, bar = 0 }, out = 0.6) {
  const mid = (a0 + a1) / 2
  return { at: [o[0] + u[0] * mid + n[0] * out, (y0 + y1) / 2, o[1] + u[1] * mid + n[1] * out], across: a1 - a0 - 2 * bar, high: y1 - y0 - 2 * bar, u, n }
}

export function createBurning(load, hit, random = Math.random) {
  const config = load('BurnConfig'), feel = load('BurnFeel'), soot = load('Scorch'), run = (name, ...all) => R.first(feel.get(name)(...all))
  const things = new Map(), key = (kind, n) => kind === 'Ball' ? kind : `${kind} ${n}`
  let canvases = NONE, owed = 0

  // Whose flame it is in, with nothing in the way; undefined: nobody's.
  function lit(fires, at, radius) {
    for (const { who, fire, lua } of fires) {
      const way = at.map((v, k) => v - fire[k]), far = Math.hypot(...way)
      if (far > fire[6] + radius + 8 || !run('InFlame', config, lua, ...at, radius)) continue
      if (far - SLACK <= 0.1 || !hit(fire.slice(0, 3), way.map(v => v / far), far - SLACK)) return who
    }
  }
  // Studs round a point that are flat (ScorchService:_room).
  function roomAt(at, n) {
    const a = cross(n, Math.abs(n[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0]), long = Math.hypot(...a), across = a.map(v => v / long), along = cross(n, across), large = config.get('Scorch').get('Large')
    for (const share of [1, 0.65, 0.4, 0.22]) {
      const far = large * share
      if (CORNERS.every(([p, q]) => {
        const found = hit(at.map((v, k) => v + n[k] * OUT + (across[k] * p + along[k] * q) * far * 0.8), n.map(v => -v), OUT * 2)
        return found && Math.abs(found.far - OUT) <= EVEN && found.keeps
      })) return far
    }
    return 0
  }
  function look(dt, fires, { cast = NONE, ball, hangs = () => true }) {
    const hot = new Map(), touch = (kind, n, who) => { const name = key(kind, n); hot.set(name, who); if (!things.has(name)) things.set(name, { kind, n, state: run('New') }) }, kinds = config.get('Kinds')
    if (fires.length) {
      canvases.forEach((c, k) => {
        if (things.get(`Painting ${k}`)?.state.get('Gone') || !hangs(k)) return
        const who = lit(fires, c.at, Math.min(c.across, c.high) * 0.4)
        if (who !== undefined) touch('Painting', k, who)
      })
      cast.forEach(([x, y, z], n) => { const who = lit(fires, [x, y + MIDDLE, z], kinds.get('Mascot').get('Radius')); if (who !== undefined) touch('Mascot', n, who) })
      const who = ball && lit(fires, ball, kinds.get('Ball').get('Radius'))
      if (who !== undefined) touch('Ball', 0, who)
    }
    for (const [name, { kind, state }] of things) {
      const who = hot.get(name)
      run('Step', config, kind, state, who !== undefined, dt)
      if (kind === 'Ball' && who !== undefined && state.get('Alight')) made.onBall?.(who)
      if (!state.get('Alight') && !state.get('Gone') && state.get('Heat') <= 0 && state.get('Burn') <= 0) things.delete(name)
    }
    // The marks: a few places in every flame's cone.
    const s = config.get('Scorch')
    for (const { fire, lua } of fires) for (let n = 0; n < s.get('Rays'); n++) {
      const way = R.all(soot.get('Way')(config, lua, random(), random())), found = hit(fire.slice(0, 3), way, fire[6] * s.get('Reach'))
      if (!found?.keeps) continue
      const mark = R.first(soot.get('Touch')(config, made.marks, ...found.at, ...found.n, R.first(soot.get('Heat')(config, lua, found.far)), () => roomAt(found.at, found.n), random()))
      if (mark) made.fresh.add(mark)
    }
  }
  const made = {
    config, things, fresh: new Set(), marks: R.first(soot.get('New')()), onBall: undefined, cleaned: 0, canvases: () => canvases,
    level(L) { canvases = (L?.hung || NONE).map(p => canvasOf(p)); things.clear(); owed = 0; made.clean() },
    step(dt, fires = NONE, others = {}) {
      const now = fires.flatMap((fire, who) => fire ? [{ who, fire, lua: table([...fire]) }] : [])
      if (!now.length && !things.size) { owed = 0; return false }
      const step = config.get('Step')
      for (owed += dt; owed >= step - 1e-9; owed -= step) look(step, now, others)
      return true
    },
    burn: (kind, n) => things.get(key(kind, n))?.state.get('Burn') || 0,
    alight: (kind, n) => !!things.get(key(kind, n))?.state.get('Alight'),
    worth: (fee, k) => run('Worth', fee, made.burn('Painting', k)),
    clean() { made.marks = R.first(soot.get('New')()); made.fresh.clear(); made.cleaned++ },
    douse() { for (const [name, { kind, state }] of [...things]) { state.set('Alight', false); state.set('Heat', 0); state.set('Left', 0); if (kind === 'Mascot') state.set('Burn', 0); if (kind !== 'Painting') things.delete(name) } },
    look: burn => R.all(feel.get('Look')(config, burn)), // how dark a painting is, and how much of it has burnt through
    feel: run,
  }
  return made
}
