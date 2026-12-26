// The dodo, built from code in metres (rig.js is the kit): a welded steel frame on two legs, seventeen joints each
// pushed by a pneumatic cylinder on a crank (kin.js), a valve manifold on its spine, its air on its back, and the
// costume over it: head, body, wings, legs. It faces +z, its left is +x, and it stands on y = 0.
//
//   const dodo = buildDodo(THREE)            {flat: true} for plain shaded materials (the level viewer)
//   dodo.update(pose, {shell, explode, damage, dock})      as rig.js has it
import {DODO, HIP, J} from './kin.js';
import {makeRig} from './rig.js';

export const COL = {fur: '#62758a', cream: '#e3d2aa', beak: '#d6a23c', tip: '#3b3330', leg: '#d9933a', tie: '#8a2f3a', accent: '#e3562a', steel: '#c4c8ce', frame: '#525a66'};

// Where things are. A part that pokes through another is fixed here, with a number.
export const D = {
  dock: {z: -0.4, size: [0.5, 0.012, 0.26], post: 0.5}, // the air dock behind its heels, on the stage
  legX: 0.17,
  hipOut: 0.03, // the hip's crank and cylinder, outboard of the thigh
  kneeIn: 0.04, // the knee's, inboard
  tapOut: 0.035, // the foot tap's, outboard of the right shank
  pelvisY: HIP,
  tank: {at: [0, HIP - 0.035, -0.17], r: 0.06, len: 0.16}, // the air receiver, behind the pelvis under the body
  mast: [-0.11, 0.39], // the mast the lean cylinder pushes from: back, up (on the turntable)
  turnY: 0.655, // the turntable's upper race, on the pelvis
  leanY: 0.115, // the lean pivot above it (0.77 m up)
  spineTop: 0.66, // above the lean pivot
  shoulder: [0.38, 0.52],
  body: {at: [0, 0.23, -0.02], r: [0.5, 0.48, 0.46]}, // in the leaning frame
  neck: [0, 0.56, 0.045], // the neck shaft's foot, in the leaning frame
  nodY: 0.29, // up the neck shaft
  head: {at: [0, 0.06, 0.02], r: [0.23, 0.22, 0.24]}, // in the head's frame, 30 mm above the nod pivot
  eye: [0.105, 0.095, 0.205],
  eyeR: 0.045,
  jaw: [0, -0.04, 0.12],
  crest: [0, 0.25, -0.08],
  tail: [0, 0.31, -0.4],
  toe: [0.045, 0.11], // the toe hinge: up, forward
  wingCant: (25 * Math.PI) / 180,
};

// As far as any part of it gets from the spot it stands on through the tapes it plays on its stage (kin.js
// STAGE_CLIPS), in metres: wings up to the side, the tail behind, the beak in front at the bottom of a bow, the crest
// flipped up. Measured from the built figure and kept true by the level viewer's check_mascot.mjs; the viewer's clip
// check keeps this much room clear.
export const REACH = {side: 0.76, back: 0.67, front: 0.86, high: 2.13};

// What it has lost at each stage of damage: the costume comes off piece by piece and the frame shows through.
export const DAMAGE = ['WHOLE', 'A WING, A PLUME, ITS BOW TIE', 'ITS BELLY', 'ITS SCALP AND A THIGH', 'ITS FACE', 'ALL BUT THE BEAK'];

export function buildDodo(THREE, {flat = false} = {}) {
  const rig = makeRig(THREE, DODO, COL, D, {flat});
  const {v, X, Y, Z, FRAME, put, box, strut, bar, axle, loft, ball, half, shell, tear, mark, mount, groups} = rig;
  const gDock = rig.dock();

  // ------------------------------------------------------------ the legs' costume: a feathered thigh, a shank, a
  // cuff, a heel spur, three toes
  const {gWalk, gFoot} = rig.walk((sx, {gHip, gKnee, gAnkle, toes}) => {
    tear(sx > 0 ? 3 : 5);
    shell('legs', gHip, ball, COL.fur, v(0, -0.12, -0.01), v(sx * 0.3, 0, 0), [0.095, 0.19, 0.12]);
    shell('legs', gKnee, new rig.THREE.CylinderGeometry(0.048, 0.043, 0.16, 18), COL.leg, v(0, -0.12, 0), v(sx * 0.3, 0, 0));
    tear(0);
    shell('legs', gAnkle, new rig.THREE.CylinderGeometry(0.044, 0.066, 0.055, 18), COL.leg, v(0, -0.0225, 0), v(sx * 0.3, 0, 0));
    shell('legs', gAnkle, loft([[0, -0.024, -0.05], [0, -0.028, -0.1], [0, -0.032, -0.145]], [[0.02, 0.018], [0.017, 0.015], [0.006, 0.006]], [1, 0, 0], 10), COL.leg, v(0, 0, 0), v(0, 0, -0.16));
    for (const a of [-0.5, 0, 0.5]) {
      const [sn, c] = [Math.sin(a), Math.cos(a)];
      const L = a ? 0.19 : 0.215;
      shell('legs', toes, loft([[0, -0.006, 0], [sn * L * 0.5, -0.012, c * L * 0.5], [sn * L, -0.019, c * L]], [[0.024, 0.02], [0.021, 0.018], [0.012, 0.011]], [c, 0, -sn], 10), COL.leg, v(0, 0, 0), v(0, 0, 0.2));
      shell('legs', toes, ball, COL.tip, v(sn * L, -0.019, c * L), v(0, 0, 0.2), [0.011, 0.01, 0.014]);
    }
  });

  // ------------------------------------------------------------ the body: two halves of an egg, a cream belly, a bow tie
  const {gTurn, gLean} = rig.waist();
  const [shX, shY] = D.shoulder;
  const B = D.body;
  bar(gLean, v(0, D.tail[1], -0.02), v(...D.tail), 0.02);
  tear(2);
  shell('body', gLean, half(true), COL.fur, v(...B.at), v(0, 0, 0.55), B.r);
  shell('body', gLean, ball, COL.cream, v(0, 0.17, 0.27), v(0, 0, 0.55), [0.36, 0.38, 0.19]);
  tear(5);
  shell('body', gLean, half(false), COL.fur, v(...B.at), v(0, 0, -0.55), B.r);
  tear(1);
  for (const sx of [-1, 1]) {
    const c = shell('body', gLean, new rig.THREE.ConeGeometry(0.05, 0.09, 14), COL.tie, v(sx * 0.05, 0.6, 0.295), v(0, 0, 0.55));
    c.rotation.z = (sx * Math.PI) / 2;
  }
  shell('body', gLean, ball, COL.tie, v(0, 0.6, 0.295), v(0, 0, 0.55), [0.024, 0.024, 0.024]);

  // wings: a spar and a paddle on a hinge at each shoulder, the costume's wing over them
  for (const sx of [1, -1]) {
    const j = sx > 0 ? J.wingL : J.wingR;
    const g = mount(j, gLean, v(sx * shX, shY, 0), v(0, 0, sx), v(0, -1, 0), {plane: sx * 0.05, brace: v(sx * 0.29, shY, 0.015)});
    const [s, c] = [Math.sin(D.wingCant) * sx, -Math.cos(D.wingCant)];
    strut(g, v(0, 0, 0), v(s * 0.3, c * 0.3, 0), 0.008);
    bar(g, v(s * 0.1, c * 0.1, 0), v(s * 0.3, c * 0.3, 0), 0.004, FRAME, 0.11);
    const at = (k, dz = 0) => [s * k, c * k, dz];
    tear(sx > 0 ? 1 : 5);
    shell('body', g, loft([at(0.0), at(0.08), at(0.19), at(0.3, -0.02), at(0.37, -0.04)], [[0.05, 0.03], [0.1, 0.05], [0.11, 0.05], [0.085, 0.035], [0.02, 0.008]], [0, 0, 1]), COL.fur, v(0, 0, 0), v(sx * 0.3, 0, 0));
  }
  // the tail: three curled plumes on a rod that wags
  const gTail = mount(J.tail, gLean, v(...D.tail), Y, Z, {offset: -J.tail.theta / 2, brace: v(0, D.tail[1], -0.3)});
  strut(gTail, v(0, 0, 0), v(0, 0.1, -0.16), 0.006);
  for (const dx of [-0.07, 0, 0.07])
    shell('body', gTail, (tear(dx > 0 ? 1 : dx < 0 ? 3 : 5), loft([[dx * 0.2, 0, -0.03], [dx * 0.6, 0.07, -0.13], [dx, 0.17, -0.2], [dx * 1.2, 0.27, -0.19], [dx * 1.3, 0.31, -0.13]], [[0.03, 0.022], [0.05, 0.036], [0.048, 0.034], [0.03, 0.022], [0.005, 0.005]])), dx ? COL.fur : COL.cream, v(0, 0, 0), v(0, 0.06, -0.3));

  // ------------------------------------------------------------ the neck and the head: skull plates, eyes, lids,
  // jaw, crest
  const {gHead, gTilt} = rig.neck(gLean);
  tear(4);
  shell('body', gHead, new rig.THREE.CylinderGeometry(0.115, 0.17, 0.21, 22, 1, true), COL.fur, v(0, 0.155, -0.01), v(0, 0, -0.55));
  for (const sx of [-1, 1]) put(gTilt, box(0.004, 0.24, 0.22), FRAME, v(sx * 0.05, 0.03, 0.08));
  put(gTilt, box(0.104, 0.1, 0.006), FRAME, v(0, 0, -0.03));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, 0.15, 0));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, 0.02, 0.19));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, -0.09, 0.05));
  const [ex, ey, ez] = D.eye;
  rig.eyes(gTilt);
  const gJaw = mount(J.jaw, gTilt, v(...D.jaw), X, v(0, 0, -1), {brace: v(0, -0.09, 0.05)});
  axle(gJaw, v(0, 0, 0), X, 0.007, 0.1);
  bar(gJaw, v(0, 0, 0), v(0, -0.03, 0.36), 0.03, FRAME, 0.006);
  tear(0);
  shell('head', gJaw, loft([[0, -0.005, 0.1], [0, -0.018, 0.2], [0, -0.03, 0.3], [0, -0.035, 0.37], [0, -0.03, 0.41]], [[0.07, 0.03], [0.075, 0.035], [0.06, 0.03], [0.04, 0.022], [0.008, 0.006]]), COL.beak, v(0, 0, 0), v(0, -0.1, 0.5));
  // the upper beak is part of the skull: long, heavy and hooked
  const BEAK = [[0, 0.035, 0.2], [0, 0.04, 0.3], [0, 0.035, 0.42], [0, 0.015, 0.52], [0, -0.03, 0.585], [0, -0.085, 0.6], [0, -0.115, 0.585]];
  const BEAK_R = [[0.085, 0.055], [0.085, 0.055], [0.07, 0.05], [0.062, 0.05], [0.05, 0.042], [0.03, 0.028], [0.004, 0.004]];
  bar(gTilt, v(0, 0.03, 0.19), v(0, 0.03, 0.5), 0.02, FRAME, 0.006);
  shell('head', gTilt, loft(BEAK, BEAK_R, [1, 0, 0], 18), COL.beak, v(0, 0, 0), v(0, 0.06, 0.5));
  shell('head', gTilt, loft(BEAK.slice(3), BEAK_R.slice(3).map(([a, b], i) => (i ? [a + 0.003, b + 0.003] : [a * 0.6, b * 0.6])), [1, 0, 0], 18), COL.tip, v(0, 0, 0), v(0, 0.06, 0.5));
  const H = D.head;
  tear(4);
  shell('head', gTilt, half(true), COL.fur, v(...H.at), v(0, 0, 0.34), H.r);
  shell('head', gTilt, ball, COL.cream, v(0, -0.02, 0.2), v(0, 0, 0.34), [0.115, 0.13, 0.075]);
  tear(3);
  shell('head', gTilt, half(false), COL.fur, v(...H.at), v(0, 0, -0.34), H.r);
  const gCrest = mount(J.crest, gTilt, v(...D.crest), X, v(0, -1, 0), {brace: v(0, 0.15, 0)});
  strut(gCrest, v(0, 0, 0), v(0, 0.03, -0.12), 0.004);
  for (const dx of [-0.05, 0, 0.05])
    shell('head', gCrest, (tear(dx ? 3 : 5), loft([[0, 0, -0.01], [dx * 0.5, 0.035, -0.07], [dx, 0.06, -0.14], [dx * 1.2, 0.05, -0.2]], [[0.02, 0.015], [0.03, 0.02], [0.022, 0.016], [0.004, 0.004]], [1, 0, 0], 10)), dx ? COL.fur : COL.cream, v(0, 0, 0), v(0, 0.16, -0.12));
  tear(0);

  // ------------------------------------------------------------ named points, for labels
  const anchors = {
    jaw: mark(gTilt, 0, -0.09, 0.07),
    eyes: mark(gTilt, 0.02, 0.04, 0.18),
    lids: mark(gTilt, -ex, ey + 0.04, ez),
    crest: mark(gTilt, 0, 0.2, -0.04),
    neck: mark(gHead, 0, 0.2, -0.05),
    headTurn: mark(gLean, 0.12, 0.6, 0.1),
    manifold: mark(gLean, 0.1, 0.43, -0.09),
    wing: mark(gLean, -0.33, 0.45, 0.05),
    lean: mark(gTurn, 0, 0.36, -0.07),
    turn: mark(gWalk, 0.15, 0.7, 0.09),
    tail: mark(gLean, -0.05, 0.31, -0.37),
    foot: mark(gFoot, -D.tapOut, 0.03, -0.04),
    tank: mark(gWalk, -0.06, D.tank.at[1], D.tank.at[2] - 0.05),
    dock: mark(gDock, 0, 0.3, D.dock.z - 0.02),
    hip: mark(gWalk, D.legX + D.hipOut, HIP + 0.07, -0.11),
    knee: mark(groups.hipL.g, -D.kneeIn, -0.17, 0.01),
    spine: mark(gLean, 0, 0.2, 0.02),
  };
  return rig.finish(anchors);
}

// ------------------------------------------------------------ the dodo as one of the cast (cast.js)
// The labels: named points of the figure.
const PARTS = [
  {at: 'jaw', name: 'JAW CYLINDER', sub: '3/4 IN BORE, 1 IN STROKE'},
  {at: 'eyes', name: 'EYE CYLINDERS', sub: 'BACK TO BACK: LEFT, CENTRE, RIGHT'},
  {at: 'lids', name: 'EYELIDS', sub: 'TWO SHELLS ON ONE AXLE'},
  {at: 'crest', name: 'CREST', sub: 'FLIPS UP 50°'},
  {at: 'neck', name: 'NOD AND TILT', sub: 'A PIVOT EACH, ON THE NECK SHAFT'},
  {at: 'headTurn', name: 'HEAD TURN', sub: '30° EITHER WAY'},
  {at: 'manifold', name: 'VALVE MANIFOLD', sub: 'ONE VALVE TO A TAPE ROW'},
  {at: 'wing', name: 'WING CRANK', sub: '45 MM ARM, 50° LIFT'},
  {at: 'spine', name: 'SPINE', sub: '40 MM SQUARE STEEL TUBE'},
  {at: 'lean', name: 'LEAN CYLINDER', sub: '1.5 IN BORE, 707 N'},
  {at: 'turn', name: 'BODY TURN', sub: 'A TURNTABLE ON THE PELVIS'},
  {at: 'tail', name: 'TAIL', sub: 'WAGS 37°'},
  {at: 'hip', name: 'HIP CYLINDER', sub: '1.5 IN BORE, SWINGS THE THIGH 30°'},
  {at: 'knee', name: 'KNEE CYLINDER', sub: 'FOLDS THE SHANK BACK 50°'},
  {at: 'foot', name: 'FOOT TAP', sub: 'THE TOES LIFT 24°'},
  {at: 'tank', name: 'AIR RECEIVER', sub: '6.2 BAR, ON ITS BACK'},
  {at: 'dock', name: 'AIR DOCK', sub: 'WHERE IT STANDS FOR THE SHOW'},
];
export const FIGURE = {
  id: 'dodo',
  name: 'The Dodo',
  short: 'DODO',
  code: 'E-02',
  kin: DODO,
  build: buildDodo,
  REACH,
  DAMAGE,
  PARTS,
  wide: 4, // studs across, standing
  place: [0, 0], // where it stands on the stage: studs to its left of the middle, and forward of it
  // the cameras' targets (m over the stage) and distances: [up, away], and the head's [up, forward, away]
  cam: {hero: [0.98, 8.8], head: [1.66, 0.14, 3.1], torso: [1.02, 4.8], valves: [1.12, 3.8], legs: [0.4, 4.4]},
  // the joint the state panel draws and the sum checks by hand, with the outlines of what it moves (x, y: its pivot)
  star: {
    joint: 'jaw',
    name: 'JAW',
    fixed: ['UPPER BEAK, FIXED', (x, y) => `M${x - 4} ${y - 26}h96q28 2 34 22l-3 12q-6 -14 -30 -14H${x - 4}z`],
    moving: (x, y) => `M${x} ${y - 4}h84q14 2 18 9q-6 5 -20 5H${x}z`,
  },
};
