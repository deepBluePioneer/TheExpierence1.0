// The owl usher, built from code in metres (rig.js is the kit): a short round figure in an usher's plum jacket and
// pillbox cap, a pale face disc with eyes too big for it, ear tufts that stand up, and an usher's torch in its left
// wing. Seventeen joints, each pushed by a pneumatic cylinder on a crank (owl-kin.js). Under its head turn sits a
// second turn that takes the head 140 degrees further, right round behind. It faces +z and its left is +x.
//
//   const owl = buildOwl(THREE)             {flat: true} for plain shaded materials (the level viewer)
//   owl.update(pose, {shell, explode, damage, dock})      as rig.js has it
import {OWL} from './owl-kin.js';
import {makeRig} from './rig.js';

const {HIP, J, LEG} = OWL;
export const COL = {fur: '#8b6b4b', cream: '#eee0c2', beak: '#d6a23c', tip: '#3b3330', leg: '#c9a04a', coat: '#6c2f3f', trim: '#c9a13c', accent: '#e3562a', steel: '#c4c8ce', frame: '#525a66', iris: '#e2a11e', lid: '#b89c7c'};

// Where things are. A part that pokes through another is fixed here, with a number.
export const D = {
  dock: {z: -0.37, size: [0.44, 0.012, 0.24], post: HIP - 0.12}, // the air dock behind its heels, on the stage
  legX: 0.13,
  hipOut: 0.03, // the hip's crank and cylinder, outboard of the thigh
  kneeIn: 0.035, // the knee's, inboard
  tank: {at: [0, HIP - 0.03, -0.15], r: 0.05, len: 0.14}, // the air receiver, behind the pelvis under the body
  turnY: HIP + 0.035, // the turntable's upper race, on the pelvis
  turnR: 0.085,
  leanY: 0.115, // the lean pivot above it (0.52 m up)
  spineTop: 0.5, // above the lean pivot
  shoulder: [0.27, 0.36],
  body: {at: [0, 0.2, 0], r: [0.37, 0.37, 0.33]}, // in the leaning frame
  hoops: [0, 0.2, 0.42],
  manifold: 0.26,
  neck: [0, 0.44, 0.03], // the neck's foot, in the leaning frame: the turn that looks behind, the head turn on it
  nodY: 0.18, // up the neck shaft
  head: {at: [0, 0.09, 0], r: [0.25, 0.21, 0.21]}, // in the head's frame, 30 mm above the nod pivot
  eye: [0.105, 0.1, 0.18],
  eyeR: 0.062,
  iris: 0.8,
  pupil: 0.46,
  eyeAt: {bar: [0, 0, 0.14], plate: [0.05, 0.13]},
  beak: [0, 0.035, 0.2],
  tufts: [0, 0.25, -0.02],
  cap: [0, 0.325, 0.01],
  arm: 0.3, // the torch arm, shoulder to wrist
  wingCant: (22 * Math.PI) / 180,
  toe: [0.04, 0.07], // the toe hinge: up, forward
  sole: [0.07, 0.16],
  toePlate: [0.08, 0.1],
};

// As far as any part of it gets from the spot it stands on through the tapes it plays on its stage (STAGE_CLIPS), in
// metres. Measured from the built figure and kept true by the level viewer's check_mascot.mjs.
export const REACH = {side: 0.62, back: 0.5, front: 0.53, high: 1.62};

// What it has lost at each stage of damage.
export const DAMAGE = ['WHOLE', 'ITS CAP AND A WING', 'ITS JACKET FRONT', 'ITS SCALP, A TUFT AND A THIGH', 'ITS FACE', 'ALL BUT THE BEAK'];

export function buildOwl(THREE, {flat = false} = {}) {
  const rig = makeRig(THREE, OWL, COL, D, {flat});
  const {v, X, Y, Z, M, FRAME, STEEL, BRASS, DARK, put, box, rod, strut, bar, axle, loft, ball, half, shell, tear, mark, mount, groups} = rig;
  const gDock = rig.dock();

  // ------------------------------------------------------------ the legs' costume: a feathered thigh, a short
  // shank, a cuff, and three talons with a spur behind
  const {gWalk} = rig.walk((sx, {gHip, gKnee, gAnkle, toes}) => {
    tear(sx > 0 ? 3 : 5);
    shell('legs', gHip, ball, COL.fur, v(0, -0.07, -0.005), v(sx * 0.3, 0, 0), [0.085, 0.125, 0.1]);
    shell('legs', gKnee, new THREE.CylinderGeometry(0.04, 0.034, 0.1, 16), COL.leg, v(0, -0.085, 0), v(sx * 0.3, 0, 0));
    tear(0);
    shell('legs', gAnkle, new THREE.CylinderGeometry(0.036, 0.052, 0.045, 16), COL.leg, v(0, -0.02, 0), v(sx * 0.3, 0, 0));
    shell('legs', gAnkle, loft([[0, -0.02, -0.04], [0, -0.026, -0.075], [0, -0.036, -0.105]], [[0.016, 0.014], [0.013, 0.011], [0.004, 0.004]], [1, 0, 0], 10), COL.tip, v(0, 0, 0), v(0, 0, -0.16));
    for (const a of [-0.55, 0, 0.55]) {
      const [sn, c] = [Math.sin(a), Math.cos(a)];
      const L = a ? 0.1 : 0.115;
      shell('legs', toes, loft([[0, -0.004, 0], [sn * L * 0.55, -0.008, c * L * 0.55], [sn * L, -0.016, c * L]], [[0.021, 0.018], [0.019, 0.016], [0.012, 0.011]], [c, 0, -sn], 10), COL.leg, v(0, 0, 0), v(0, 0, 0.2));
      // a talon, hooked down at the toe's end
      shell('legs', toes, loft([[sn * L, -0.014, c * L], [sn * (L + 0.022), -0.016, c * (L + 0.022)], [sn * (L + 0.034), -0.03, c * (L + 0.034)]], [[0.009, 0.009], [0.007, 0.007], [0.002, 0.002]], [c, 0, -sn], 8), COL.tip, v(0, 0, 0), v(0, 0, 0.2));
    }
  });

  // ------------------------------------------------------------ the body: a plum jacket over a cream front, three
  // brass buttons, a fan of tail feathers
  const {gTurn, gLean} = rig.waist();
  const [shX, shY] = D.shoulder;
  const B = D.body;
  tear(2);
  shell('body', gLean, half(true), COL.coat, v(...B.at), v(0, 0, 0.5), B.r);
  shell('body', gLean, ball, COL.cream, v(0, 0.16, 0.215), v(0, 0, 0.5), [0.2, 0.27, 0.13]);
  for (const y of [0.04, 0.16, 0.28]) shell('body', gLean, ball, COL.trim, v(0, y, 0.215 + 0.13 * Math.sqrt(1 - ((y - 0.16) / 0.27) ** 2)), v(0, 0, 0.5), [0.02, 0.02, 0.012]);
  tear(5);
  shell('body', gLean, half(false), COL.coat, v(...B.at), v(0, 0, -0.5), B.r);
  for (const dx of [-0.07, 0, 0.07]) shell('body', gLean, loft([[dx * 0.5, -0.02, -0.24], [dx, -0.11, -0.34], [dx * 1.2, -0.18, -0.4]], [[0.05, 0.02], [0.055, 0.018], [0.02, 0.006]]), COL.fur, v(0, 0, 0), v(0, -0.1, -0.4));

  // the right wing lifts out to the side: a spar and a paddle on a hinge at the shoulder, the costume's wing over them
  {
    const g = mount(J.wingR, gLean, v(-shX, shY, 0), v(0, 0, -1), v(0, -1, 0), {plane: -0.05, brace: v(-0.19, shY, 0.015)});
    const [s, c] = [-Math.sin(D.wingCant), -Math.cos(D.wingCant)];
    strut(g, v(0, 0, 0), v(s * 0.26, c * 0.26, 0), 0.008);
    bar(g, v(s * 0.08, c * 0.08, 0), v(s * 0.26, c * 0.26, 0), 0.004, FRAME, 0.1);
    const at = (k, dz = 0) => [s * k, c * k, dz];
    tear(1);
    shell('body', g, loft([at(0), at(0.07), at(0.17), at(0.27, -0.02), at(0.34, -0.04)], [[0.05, 0.03], [0.1, 0.045], [0.105, 0.045], [0.08, 0.03], [0.02, 0.008]], [0, 0, 1]), COL.fur, v(0, 0, 0), v(-0.3, 0, 0));
  }
  // the left wing is the torch arm: it swings forward at the shoulder, and the torch tips up at the wrist
  const gArm = mount(J.wingL, gLean, v(shX, shY, 0), v(-1, 0, 0), v(0, 0, -1), {plane: 0.05, brace: v(0.19, shY, 0.015)});
  strut(gArm, v(0, 0, 0), v(0, -D.arm, 0), 0.009);
  bar(gArm, v(0, -0.06, 0), v(0, -D.arm + 0.04, 0), 0.004, FRAME, 0.09);
  tear(5);
  shell('body', gArm, loft([[0, 0, 0], [0.01, -0.07, 0], [0.015, -0.17, 0], [0.01, -0.25, 0.005], [0, -0.3, 0.01]], [[0.03, 0.05], [0.045, 0.095], [0.045, 0.1], [0.035, 0.075], [0.02, 0.04]], [1, 0, 0]), COL.fur, v(0, 0, 0), v(0.3, 0, 0));
  tear(0);
  const gTorch = mount(J.torch, gArm, v(0, -D.arm, 0), v(-1, 0, 0), v(0, 0, -1), {plane: 0.045, brace: (a) => v(0, a.y, 0)});
  axle(gTorch, v(0, 0, 0), X, 0.006, 0.1);
  axle(gTorch, v(0, -0.06, 0), Y, 0.021, 0.17, DARK);
  put(gTorch, new THREE.CylinderGeometry(0.027, 0.04, 0.05, 20), BRASS, v(0, -0.165, 0));
  put(gTorch, rod(0.036, 0.004, 20), M('#fff3c8', 0.3, 0, {emissive: '#ffe7a0', emissiveIntensity: 0.85}), v(0, -0.192, 0));

  // ------------------------------------------------------------ the neck: the turn that looks behind, then the
  // head turn on it, the nod and the tilt
  const gBack = mount(J.back, gLean, v(...D.neck), Y, Z, {plane: -0.035, brace: (a) => v(a.x, shY, 0.015)});
  put(gBack, rod(0.05, 0.012, 24), STEEL, v(0, -0.006, 0));
  const {gHead, gTilt} = rig.neck(gBack, {at: [0, 0, 0], blocks: gLean, brace: (a) => v(0, a.y, 0)});

  // ------------------------------------------------------------ the head: skull plates, eyes, lids, beak, tufts, cap
  for (const sx of [-1, 1]) put(gTilt, box(0.004, 0.24, 0.2), FRAME, v(sx * 0.05, 0.07, 0.04));
  put(gTilt, box(0.104, 0.1, 0.006), FRAME, v(0, 0.02, -0.06));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, 0.185, 0));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, 0, 0.14));
  put(gTilt, box(0.104, 0.012, 0.012), FRAME, v(0, -0.045, 0.04));
  const [ex, ey, ez] = D.eye;
  rig.eyes(gTilt);
  const [bx, by, bz] = D.beak;
  const gBeak = mount(J.beak, gTilt, v(bx, by - 0.035, bz - 0.01), X, v(0, 0, -1), {brace: v(0, -0.045, 0.04)});
  axle(gBeak, v(0, 0, 0), X, 0.005, 0.06);
  bar(gBeak, v(0, 0, 0), v(0, -0.012, 0.045), 0.018, FRAME, 0.005);
  shell('head', gBeak, loft([[0, -0.004, 0.012], [0, -0.012, 0.035], [0, -0.022, 0.052]], [[0.022, 0.012], [0.017, 0.01], [0.004, 0.004]], [1, 0, 0], 12), COL.beak, v(0, 0, 0), v(0, -0.1, 0.4));
  // the upper beak is part of the skull: short and hooked
  bar(gTilt, v(0, by, 0.14), v(0, by, bz + 0.03), 0.016, FRAME, 0.005);
  shell('head', gTilt, loft([[0, by + 0.03, bz - 0.01], [0, by + 0.012, bz + 0.04], [0, by - 0.03, bz + 0.055], [0, by - 0.065, bz + 0.04]], [[0.034, 0.022], [0.03, 0.022], [0.02, 0.016], [0.003, 0.003]], [1, 0, 0], 14), COL.beak, v(0, 0, 0), v(0, 0.04, 0.4));
  const H = D.head;
  tear(4);
  shell('head', gTilt, half(true), COL.fur, v(...H.at), v(0, 0, 0.3), H.r);
  // the face disc: two pale dishes that meet over the beak
  for (const sx of [-1, 1]) shell('head', gTilt, ball, COL.cream, v(sx * 0.085, 0.095, 0.105), v(0, 0, 0.3), [0.125, 0.135, 0.105]);
  tear(3);
  shell('head', gTilt, half(false), COL.fur, v(...H.at), v(0, 0, -0.3), H.r);
  const gTufts = mount(J.tufts, gTilt, v(...D.tufts), X, v(0, -1, 0), {brace: v(0, 0.185, 0)});
  axle(gTufts, v(0, 0, 0), X, 0.004, 0.3);
  for (const sx of [1, -1]) {
    strut(gTufts, v(sx * 0.13, 0, 0), v(sx * 0.16, 0.02, -0.1), 0.004);
    shell('head', gTufts, (tear(sx > 0 ? 3 : 5), loft([[sx * 0.12, 0, 0.01], [sx * 0.15, 0.012, -0.05], [sx * 0.175, 0.02, -0.11], [sx * 0.19, 0.02, -0.16]], [[0.035, 0.02], [0.036, 0.02], [0.024, 0.014], [0.004, 0.004]], [1, 0, 0], 10)), COL.fur, v(0, 0, 0), v(sx * 0.1, 0.16, -0.1));
  }
  // the usher's cap, with its band
  tear(1);
  shell('head', gTilt, new THREE.CylinderGeometry(0.105, 0.11, 0.075, 28), COL.coat, v(...D.cap), v(0, 0.3, 0));
  shell('head', gTilt, new THREE.CylinderGeometry(0.113, 0.113, 0.018, 28), COL.trim, v(D.cap[0], D.cap[1] - 0.022, D.cap[2]), v(0, 0.3, 0));
  tear(0);

  // ------------------------------------------------------------ named points, for labels
  const anchors = {
    beak: mark(gTilt, 0, by - 0.05, bz - 0.02),
    eyes: mark(gTilt, 0.02, ey - 0.03, ez - 0.03),
    lids: mark(gTilt, -ex, ey + 0.05, ez),
    tufts: mark(gTilt, 0, 0.23, -0.03),
    neck: mark(gHead, 0, 0.12, -0.04),
    headTurn: mark(gBack, 0.1, 0.04, 0.1),
    back: mark(gLean, -0.1, D.neck[1] - 0.035, 0.08),
    manifold: mark(gLean, 0.1, D.manifold, -0.09),
    wing: mark(gLean, -0.24, shY - 0.05, 0.04),
    arm: mark(gLean, 0.23, shY + 0.03, -0.06),
    torch: mark(gTorch, 0, -0.1, 0),
    lean: mark(gTurn, 0, 0.3, -0.07),
    turn: mark(gWalk, 0.12, D.turnY + 0.04, 0.08),
    tank: mark(gWalk, -0.05, D.tank.at[1], D.tank.at[2] - 0.04),
    dock: mark(gDock, 0, D.dock.post * 0.6, D.dock.z - 0.02),
    hip: mark(gWalk, D.legX + D.hipOut, HIP + 0.06, -0.09),
    knee: mark(groups.hipL.g, -D.kneeIn, -LEG.thigh * 0.6, 0.01),
    spine: mark(gLean, 0, 0.12, 0.02),
  };
  return rig.finish(anchors);
}

// ------------------------------------------------------------ the owl usher as one of the cast (cast.js)
const PARTS = [
  {at: 'beak', name: 'BEAK CYLINDER', sub: '7/16 IN BORE, DROPS IT 24°'},
  {at: 'eyes', name: 'EYE CYLINDERS', sub: 'BACK TO BACK: LEFT, CENTRE, RIGHT'},
  {at: 'lids', name: 'EYELIDS', sub: 'TWO SHELLS ON ONE AXLE'},
  {at: 'tufts', name: 'EAR TUFTS', sub: 'STAND UP 50°'},
  {at: 'neck', name: 'NOD AND TILT', sub: 'A PIVOT EACH, ON THE NECK SHAFT'},
  {at: 'headTurn', name: 'HEAD TURN', sub: '49° EITHER WAY'},
  {at: 'back', name: 'LOOKS BEHIND', sub: '140° MORE, ON A 27 MM CRANK'},
  {at: 'manifold', name: 'VALVE MANIFOLD', sub: 'ONE VALVE TO A TAPE ROW'},
  {at: 'wing', name: 'WING CRANK', sub: '45 MM ARM, 50° LIFT'},
  {at: 'arm', name: 'TORCH ARM', sub: 'SWINGS FORWARD 50°'},
  {at: 'torch', name: 'TORCH', sub: 'TIPS UP 50° AT THE WRIST'},
  {at: 'spine', name: 'SPINE', sub: '40 MM SQUARE STEEL TUBE'},
  {at: 'lean', name: 'LEAN CYLINDER', sub: '1.5 IN BORE, 707 N'},
  {at: 'turn', name: 'BODY TURN', sub: 'A TURNTABLE ON THE PELVIS'},
  {at: 'hip', name: 'HIP CYLINDER', sub: '1 1/16 IN BORE, SWINGS THE THIGH 30°'},
  {at: 'knee', name: 'KNEE CYLINDER', sub: 'FOLDS THE SHANK BACK 50°'},
  {at: 'tank', name: 'AIR RECEIVER', sub: '6.2 BAR, ON ITS BACK'},
  {at: 'dock', name: 'AIR DOCK', sub: 'WHERE IT STANDS FOR THE SHOW'},
];
export const FIGURE = {
  id: 'owl',
  name: 'The Owl Usher',
  short: 'OWL USHER',
  code: 'E-03',
  kin: OWL,
  build: buildOwl,
  REACH,
  DAMAGE,
  PARTS,
  wide: 3, // studs across, standing
  place: [7.6, 0], // where it stands on the stage: studs to its left of the middle, and forward of it
  cam: {hero: [0.76, 7], head: [1.26, 0.08, 2.9], torso: [0.78, 4.2], valves: [0.82, 3.4], legs: [0.25, 3.4]},
  // the joint the state panel draws and the sum checks by hand
  star: {joint: 'back', name: 'NECK'},
};
