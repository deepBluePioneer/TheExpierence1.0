// A Roblox R15 body, as the game's players have: its 15 parts, their sizes and the 14 joints between them are those of
// the standard one. It moves by turning the joints, as an Animator does, and holds things as HoldPose.lua says, the
// game's own maths with the game's own numbers (HoldConfig). No screen: first_person.mjs draws it.
//
//   PARTS   { name: size }       EYE   studs from the floor to where the camera is
//   pose(how) -> { name: CF }    every part, seen from the feet, looking along -z
//     how: { time, stride (studs walked), speed, air (0 to 1), rise (studs a second), hold, tool }
//   const hold = createHold(sources)     sources: the text of HOLD_FILES
//     hold.config   hold.flash   hold.key(name) -> { grip, hold, parts }: a key as KeyModel.lua makes it
//     hold.gun() -> the same of the flamethrower, as FlamethrowerModel.lua makes it
//     hold.sheet() -> the same of the map, as MapModel.lua makes it
//     hold.flame -> { config, feel, defaults }: FlameConfig, to tune; FlameFeel; and FlameConfig as it was written
//     hold.arm(tool, halfWidth, lift, nudge) -> { hand, fore, item }: what you see of your own arm, seen from the eye (HeldView)
//     hold.reach(parts, tool)   puts the right arm of a pose() on what it holds (HeldItem)
import { CF, V, angles, createRoblox } from './roblox.mjs'
import { R } from './luau.mjs'

const v = (x = 0, y = 0, z = 0) => new V(x, y, z), at = (x, y, z) => new CF(v(x, y, z))
export const PARTS = { HumanoidRootPart: [2, 2, 1], LowerTorso: [2, 0.4, 1], UpperTorso: [2, 1.6, 1], Head: [1.2, 1.2, 1.2] }
const limb = (upper, lower, end) => side => Object.assign(PARTS, { [`${side}${upper[0]}`]: upper[1], [`${side}${lower[0]}`]: lower[1], [`${side}${end[0]}`]: end[1] })
for (const side of ['Left', 'Right']) {
  limb(['UpperArm', [1, 1.169, 1]], ['LowerArm', [1, 1.052, 1]], ['Hand', [1, 0.3, 1]])(side)
  limb(['UpperLeg', [1, 1.217, 1]], ['LowerLeg', [1, 1.193, 1]], ['Foot', [1, 0.3, 1]])(side)
}
// Joints: [name, from, to, where it is in the one, and in the other]. In the order they are worked out in.
const JOINTS = [
  ['Root', 'HumanoidRootPart', 'LowerTorso', [0, -1, 0], [0, -0.2, 0]], ['Waist', 'LowerTorso', 'UpperTorso', [0, 0.2, 0], [0, -0.8, 0]], ['Neck', 'UpperTorso', 'Head', [0, 0.8, 0], [0, -0.6, 0]],
  ...[['Left', -1], ['Right', 1]].flatMap(([side, s]) => [
    [`${side}Shoulder`, 'UpperTorso', `${side}UpperArm`, [s, 0.563, 0], [-0.5 * s, 0.394, 0]],
    [`${side}Elbow`, `${side}UpperArm`, `${side}LowerArm`, [0, -0.334, 0], [0, 0.259, 0]],
    [`${side}Wrist`, `${side}LowerArm`, `${side}Hand`, [0, -0.501, 0], [0, 0.125, 0]],
    [`${side}Hip`, 'LowerTorso', `${side}UpperLeg`, [0.5 * s, -0.2, 0], [0, 0.421, 0]],
    [`${side}Knee`, `${side}UpperLeg`, `${side}LowerLeg`, [0, -0.401, 0], [0, 0.379, 0]],
    [`${side}Ankle`, `${side}LowerLeg`, `${side}Foot`, [0, -0.547, 0], [0, 0.1, 0]]]),
].map(([name, from, to, a, b]) => ({ name, from, to, a: at(...a), b: at(...b).Inverse() }))
const ROOT = 3 // studs from the floor to the middle of the HumanoidRootPart: HipHeight 2, and half of it
export const EYE = ROOT + 1.5 // where Roblox's camera looks from
const PALM = at(0, -0.15, 0).times(angles(-Math.PI / 2, 0, 0)) // RightGripAttachment
const inUpper = [v(-0.5, 0.394), v(0, -0.334)], inFore = [v(0, 0.259), v(0, -0.501)], inHand = [v(0, 0.125), PALM.Position]
const far = ([a, b]) => a.plus(b.by(-1)).Magnitude, [UPPER, FORE, HAND] = [inUpper, inFore, inHand].map(far)

const LAP = 9 // studs to both steps of a run
const mix = (a, b, t) => a.map((x, k) => x + (b[k] - x) * t)
// The joints' turns, in radians round x (forward is +), y and z, for standing, running and being in the air.
function turns({ time = 0, stride = 0, speed = 0, air = 0, rise = 0 }) {
  const run = Math.min(1, speed / 8), phase = stride / LAP * 2 * Math.PI, breath = Math.sin(time * 1.8), up = Math.max(-1, Math.min(1, rise / 30)), all = {}
  const put = (name, still, moving, off) => { all[name] = mix(mix(still, moving, run), off, air) }
  const swing = Math.sin(phase)
  put('Root', [0, 0, 0], [-0.1, 0.1 * swing, 0], [0, 0, 0])
  put('Waist', [0.01 * breath, 0, 0], [-0.08, -0.24 * swing, 0], [-0.08 * up, 0, 0])
  put('Neck', [-0.015 * breath, 0, 0], [0.16, 0.14 * swing, 0], [0.12 * up, 0, 0])
  for (const [side, s] of [['Left', -1], ['Right', 1]]) {
    const ahead = s * swing, lifting = Math.max(0, s * Math.cos(phase))
    put(`${side}Hip`, [0, 0, 0.02 * s], [0.2 + 0.8 * ahead, 0, 0], [side === 'Right' ? 0.75 : 0.15, 0, 0.05 * s])
    put(`${side}Knee`, [0, 0, 0], [-0.25 - 1.15 * lifting, 0, 0], [side === 'Right' ? -1 : -0.4, 0, 0])
    put(`${side}Ankle`, [0, 0, -0.02 * s], [-0.1 - 0.35 * ahead + 0.25 * lifting, 0, 0], [-0.35, 0, 0])
    put(`${side}Shoulder`, [0.03 * breath, 0, 0.05 * s], [-0.85 * ahead, 0, 0.1 * s], [0.5 + 0.7 * up, 0, (0.75 - 0.35 * up) * s])
    put(`${side}Elbow`, [0.12, 0, 0], [1.05 + 0.25 * -ahead, 0, 0], [0.5, 0, 0])
    put(`${side}Wrist`, [0, 0, 0], [0.1, 0, 0], [0, 0, 0])
  }
  return all
}
export function pose(how = {}) {
  const parts = { HumanoidRootPart: at(0, ROOT, 0) }, turned = turns(how)
  for (const { name, from, to, a, b } of JOINTS) parts[to] = parts[from].times(a).times(angles(...turned[name])).times(b)
  // On its feet, whatever its legs do: the lowest corner of its feet is on the floor.
  let low = Infinity
  for (const side of ['Left', 'Right']) for (const x of [-0.5, 0.5]) for (const z of [-0.5, 0.5]) low = Math.min(low, parts[`${side}Foot`].times(v(x, -0.15, z)).Y)
  const lift = v(0, -low * (1 - (how.air || 0)))
  for (const name in parts) if (name !== 'HumanoidRootPart') parts[name] = parts[name].plus(lift)
  return parts
}

export const HOLD_FILES = [...['HoldConfig', 'HoldPose', 'FlashlightConfig', 'KeyConfig', 'FlameConfig', 'FlameFeel', 'MapConfig'].map(f => `ReplicatedStorage/Shared/${f}.lua`), 'ReplicatedStorage/Tags.lua', ...['KeyModel', 'KeyShape', 'FlamethrowerModel', 'MapModel'].map(f => `ServerStorage/Components/${f}.lua`)]
export function createHold(sources) {
  const { load } = createRoblox({ sources }), shared = name => load(`ReplicatedStorage/Shared/${name}.lua`), one = (module, name) => (...all) => R.first(module.get(name)(...all))
  const config = shared('HoldConfig'), flash = shared('FlashlightConfig'), maths = shared('HoldPose'), keys = shared('KeyConfig').get('Keys'), Key = load('ServerStorage/Components/KeyModel.lua'), Gun = load('ServerStorage/Components/FlamethrowerModel.lua'), Sheet = load('ServerStorage/Components/MapModel.lua')
  const flame = { config: shared('FlameConfig'), feel: shared('FlameFeel'), defaults: createRoblox({ sources }).load('ReplicatedStorage/Shared/FlameConfig.lua') }
  const [Hand, Elbow, Fore] = ['Hand', 'Elbow', 'Fore'].map(name => one(maths, name)), num = name => config.get(name)
  const scale = (UPPER + FORE + HAND) / num('ArmLength')
  const fit = grip => grip.times(at(0, -PARTS.RightHand[2] * num('FistTop'), 0)) // HoldGrip.Fit
  // The Tool's parts, each { name, size, at (in the Handle), color, kind }
  const key = name => look(one(Key, 'Tool')(name, keys.get(name))), gun = () => look(one(Gun, 'Tool')()), sheet = () => look(one(Sheet, 'Tool')())
  function look(tool) {
    const handle = tool.children.find(p => p.props.Name === 'Handle').props.CFrame.Inverse()
    return { grip: fit(tool.props.Grip), hold: tool.attributes.Hold, parts: tool.children.filter(p => p.part).map(({ props }) => ({ name: props.Name, size: props.Size.all, at: handle.times(props.CFrame), color: [...props.Color], kind: props.ClassName === 'WedgePart' ? 'wedge' : props.Shape?.Name === 'Cylinder' ? 'round' : 'box' })) }
  }
  const pole = shoulder => shoulder.plus(v(num('ElbowOut'), -num('ElbowDown'), 0).by(scale))
  const handOf = (tool, halfWidth) => Hand(config, tool.hold, scale, halfWidth, tool.grip, PALM), itemOf = (tool, hand) => hand.times(PALM).times(tool.grip.Inverse())
  const shoulderAt = pose().UpperTorso.times(v(1, 0.563, 0))
  return {
    config, flash, flame, key, gun, sheet, scale, fit,
    arm(tool, halfWidth, lift = 0, nudge = new CF(v())) {
      const still = handOf(tool, halfWidth).plus(v(0, -lift, 0)), place = still.Position, hand = new CF(place).times(nudge).times(still.plus(place.by(-1))), wrist = hand.times(inHand[0]), shoulder = shoulderAt.plus(v(0, -EYE, 0))
      return { hand, fore: Fore(Elbow(shoulder, wrist, UPPER, FORE, pole(shoulder)), wrist, hand, inFore[1]), item: itemOf(tool, hand) }
    },
    reach(parts, tool) {
      const shoulder = parts.UpperTorso.times(v(1, 0.563, 0))
      let hand = at(0, ROOT + num('EyeHeight') * scale, 0).times(handOf(tool, Infinity)), wrist = hand.times(inHand[0])
      const way = wrist.plus(shoulder.by(-1)), most = UPPER + FORE - 0.02
      if (way.Magnitude > most) { hand = hand.plus(way.by(most / way.Magnitude - 1)); wrist = hand.times(inHand[0]) } // as far as the arm goes
      const elbow = Elbow(shoulder, wrist, UPPER, FORE, pole(shoulder)), along = elbow.plus(shoulder.by(-1)).Unit
      parts.RightHand = hand
      parts.RightLowerArm = Fore(elbow, wrist, hand, inFore[1])
      // The upper arm: its bone from shoulder to elbow, turned so that the elbow is a hinge.
      const frame = (y, side) => { const x = side.plus(y.by(-side.Dot(y))).Unit; return new CF(v(), x, y, x.Cross(y)) }
      const turn = frame(along, along.Cross(wrist.plus(elbow.by(-1)))).times(frame(inUpper[1].plus(inUpper[0].by(-1)).Unit, v(1)).Inverse())
      parts.RightUpperArm = turn.plus(shoulder.plus(turn.times(inUpper[0]).by(-1)))
      return itemOf(tool, hand)
    },
  }
}
