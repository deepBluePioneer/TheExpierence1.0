// The flamethrower's fire, as the game's ParticleEmitters make it: the same layers (FlameConfig.lua), the same feel
// (FlameFeel.lua), and the rules Roblox gives for particles. No screen: flame_view.mjs draws it.
//
//   const fire = createFlame({ config, feel }, random)     config and feel: from createHold (avatar.mjs)
//   fire.step(dt, { held, firing, nozzle, pilot, velocity }) -> whether there is anything to see
//       nozzle, pilot: a CF each, whose -z is the way the fire goes; velocity: a Vector3, how fast whoever holds it moves, or none
//   fire.power, .heat   0 to 1: how far the stream has come up, how hot its nozzle is     fire.time
//   fire.light(), .nudge(), .shake(), .stray(), .bang   what FlameFeel makes of it now
//   fire.layers  [{ name, layer, all }], in the order they are drawn; all: the particles now, each { x, y, z, age, life, turn }
//   at(keys, share) -> the value of { when, value } keys at that share of a life
import { R } from './luau.mjs'
import { V } from './roblox.mjs'

const STILL = new V(0, 0, 0)

export const MOST = 400 // particles of one layer at once
export function at(keys, share) {
  const { arr } = keys
  let k = 1
  while (k < arr.length - 1 && arr[k].get(1) < share) k++
  const a = arr[k - 1], b = arr[k] || a, from = a.get(1), long = b.get(1) - from
  return a.get(2) + (b.get(2) - a.get(2)) * (long > 0 ? Math.max(0, Math.min(1, (share - from) / long)) : 0)
}
export function tintAt(tints, share) {
  const { arr } = tints
  let k = 1
  while (k < arr.length - 1 && arr[k].get('At') < share) k++
  const a = arr[k - 1], b = arr[k] || a, from = a.get('At'), long = b.get('At') - from, t = long > 0 ? Math.max(0, Math.min(1, (share - from) / long)) : 0
  return a.get('Color').map((v, n) => v + (b.get('Color')[n] - v) * t)
}

export function createFlame({ config, feel }, random = Math.random) {
  const run = (name, ...all) => R.first(feel.get(name)(...all)), between = (a, b) => a + (b - a) * random()
  const layers = config.get('Order').list().map(name => ({ name, get layer() { return config.get('Layers').get(name) }, all: [], owed: 0 }))
  let last, state = run('New') // last: where nozzle and pilot were a frame ago
  const fire = {
    time: 0, layers,
    get power() { return state.get('Power') }, get heat() { return state.get('Heat') }, get bang() { return state.get('Bang') },
    get alive() { return layers.reduce((sum, l) => sum + l.all.length, 0) },
    light: () => run('Light', config, state, fire.time),
    nudge: () => run('Nudge', config, state, fire.time),
    shake: () => run('Shake', config, state),
    stray: () => run('Stray', config, fire.time),
    clear() { for (const l of layers) { l.all.length = 0; l.owed = 0 }; state = run('New'); last = undefined },
    step(dt, { held, firing, nozzle, pilot, velocity = STILL }) {
      fire.time += dt
      const turned = run('Step', config, state, firing, dt), reach = run('Reach', config, state, fire.time), now = { nozzle: nozzle.times(run('Sway', config, fire.time)), pilot }
      last ||= now
      for (const l of layers) {
        const { layer } = l, num = name => layer.get(name), drag = 2 ** (-num('Drag') * dt), rise = num('Rise') * dt
        l.all = l.all.filter(p => (p.age += dt) < p.life)
        for (const p of l.all) {
          p.vx *= drag; p.vy = p.vy * drag + rise; p.vz *= drag
          p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt
          p.turn += p.spin * dt
        }
        const when = num('When'), rate = run('Rate', config, layer, state, held, fire.time), burst = held && (turned === when || turned === 'Start' && when === 'Firing') ? num('Burst') : 0
        l.owed = rate ? l.owed + rate * dt : 0
        const steady = Math.floor(l.owed)
        l.owed -= steady
        const place = when === 'Held' ? 'pilot' : 'nozzle', share = when === 'Firing' ? reach : 1, wide = num('Spread') * Math.PI / 180
        const carried = run('Carry', config, layer, velocity)
        for (let k = 0; k < steady + burst && l.all.length < MOST; k++) {
          // Those of one frame left all through it, along the way the nozzle came.
          const late = k < steady ? (k + random()) / steady * dt : 0, back = dt ? late / dt : 0
          const from = now[place].Position.Lerp(last[place].Position, back), { x, y, z } = now[place]
          const a = between(-wide, wide), b = between(-wide, wide), speed = between(num('SpeedMin'), num('SpeedMax')) * share
          const way = carried.plus(x.by(Math.sin(a) * Math.cos(b)).plus(y.by(Math.sin(b))).plus(z.by(-Math.cos(a) * Math.cos(b))).by(speed))
          l.all.push({
            x: from.X + way.X * late, y: from.Y + way.Y * late, z: from.Z + way.Z * late, vx: way.X, vy: way.Y, vz: way.Z,
            age: late, life: Math.max(0.01, between(num('LifeMin'), num('LifeMax'))), turn: random() * 2 * Math.PI, // (not used if Long)
            spin: between(-1, 1) * num('Turn') * Math.PI / 180,
          })
        }
      }
      last = now
      return held || fire.power > 0 || fire.heat > 0 || fire.alive > 0
    },
  }
  return fire
}
