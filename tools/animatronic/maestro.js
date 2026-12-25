// The maestro, built from code in metres (rig.js is the kit): a tall thin bandleader in a midnight tailcoat, an
// enamel face with a waxed moustache and brows that go up, white gloves, and a baton in his right hand. Seventeen
// joints, each pushed by a pneumatic cylinder on a crank (maestro-kin.js): a shoulder and an elbow to each arm, a
// wrist for the baton, and a bow of 25 degrees from the waist. He faces +z and his left is +x.
//
//   const maestro = buildMaestro(THREE)     {flat: true} for plain shaded materials (the level viewer)
//   maestro.update(pose, {shell, explode, damage, dock})      as rig.js has it
import {MAESTRO} from './maestro-kin.js';
import {makeRig} from './rig.js';

const {HIP, J, LEG} = MAESTRO;
export const COL = {coat: '#27304d', trouser: '#1e2334', shirt: '#efe6d2', face: '#e6d2ba', hair: '#27211e', trim: '#c9a13c', glove: '#f1ebdd', shoe: '#18191d', sash: '#8a2f3a', accent: '#e3562a', steel: '#c4c8ce', frame: '#525a66', iris: '#4f8292', lid: '#d8c1a5'};

// Where things are. A part that pokes through another is fixed here, with a number.
export const D = {
  dock: {z: -0.4, size: [0.46, 0.012, 0.24], post: HIP - 0.12}, // the air dock behind his heels, on the stage
  legX: 0.11,
  hipOut: 0.03, // the hip's crank and cylinder, outboard of the thigh
  kneeIn: 0.035, // the knee's, inboard
  tank: {at: [0, HIP - 0.035, -0.17], r: 0.055, len: 0.14}, // the air receiver, behind the pelvis under his tails
  turnY: HIP + 0.035, // the turntable's upper race, on the pelvis
  turnR: 0.08,
  leanY: 0.115, // the bow's pivot above it (1.16 m up)
  spineTop: 0.6, // above that pivot
  shoulder: [0.25, 0.5],
  armIn: 0.09, // a shoulder's crank and cylinder, inside the chest
  body: {at: [0, 0.27, 0], r: [0.25, 0.36, 0.18]}, // in the bowing frame
  hoops: [0.05, 0.27, 0.48],
  manifold: 0.3,
  upper: 0.3, // shoulder to elbow
  fore: 0.28, // elbow to wrist
  baton: 0.34,
  neck: [0, 0.56, 0.015], // the neck shaft's foot, in the bowing frame
  nodY: 0.14, // up the neck shaft
  head: {at: [0, 0.09, 0], r: [0.11, 0.14, 0.125]}, // in the head's frame, 30 mm above the nod pivot
  eye: [0.045, 0.105, 0.1],
  eyeR: 0.024,
  eyeAt: {bar: [0, 0.03, 0.08], plate: [0.006, 0.07]},
  jaw: [0, 0, 0.03],
  brows: [0, 0.135, 0.06],
  toe: [0.045, 0.1], // the toe hinge: up, forward
  sole: [0.07, 0.22, 0.02],
  toePlate: [0.075, 0.11],
};

// As far as any part of him gets from the spot he stands on through the tapes he plays on his stage (STAGE_CLIPS),
// in metres. Measured from the built figure and kept true by the level viewer's check_mascot.mjs.
export const REACH = {side: 0.81, back: 0.53, front: 1.12, high: 2.23};

// What he has lost at each stage of damage.
export const DAMAGE = ['WHOLE', 'HIS HAIR, A SLEEVE AND A COAT TAIL', 'HIS SHIRT FRONT', 'THE BACK OF HIS HEAD AND A TROUSER LEG', 'HIS FACE', 'ALL BUT HIS MOUSTACHE AND GLOVES'];

export function buildMaestro(THREE, {flat = false} = {}) {
  const rig = makeRig(THREE, MAESTRO, COL, D, {flat});
  const {v, X, M, FRAME, put, box, strut, bar, axle, loft, ball, half, shell, tear, mark, mount, groups} = rig;
  const gDock = rig.dock();

  // ------------------------------------------------------------ the legs' costume: trousers and black shoes
  const {gWalk} = rig.walk((sx, {gHip, gKnee, gAnkle, toes}) => {
    tear(sx > 0 ? 3 : 5);
    shell('legs', gHip, new THREE.CylinderGeometry(0.085, 0.066, LEG.thigh + 0.02, 18), COL.trouser, v(0, -LEG.thigh / 2, 0), v(sx * 0.3, 0, 0));
    shell('legs', gKnee, new THREE.CylinderGeometry(0.064, 0.05, LEG.shank - 0.04, 18), COL.trouser, v(0, -LEG.shank / 2 + 0.01, 0), v(sx * 0.3, 0, 0));
    tear(0);
    shell('legs', gAnkle, loft([[0, -0.03, -0.075], [0, -0.022, -0.02], [0, -0.028, 0.05], [0, -0.04, 0.095]], [[0.03, 0.022], [0.046, 0.04], [0.045, 0.034], [0.042, 0.024]], [1, 0, 0], 14), COL.shoe, v(0, 0, 0), v(sx * 0.2, 0, -0.1));
    shell('legs', toes, loft([[0, -0.005, -0.005], [0, -0.01, 0.06], [0, -0.022, 0.125]], [[0.042, 0.025], [0.04, 0.022], [0.02, 0.012]], [1, 0, 0], 14), COL.shoe, v(0, 0, 0), v(0, 0, 0.2));
  });
  tear(5);
  shell('legs', gWalk, ball, COL.trouser, v(0, HIP - 0.01, -0.005), v(0, 0, -0.3), [0.2, 0.11, 0.15]);

  // ------------------------------------------------------------ the body: a tailcoat over a shirt front, a sash,
  // three buttons, two tails
  const {gTurn, gLean} = rig.waist();
  const [shX, shY] = D.shoulder;
  const B = D.body;
  tear(2);
  shell('body', gLean, half(true), COL.coat, v(...B.at), v(0, 0, 0.5), B.r);
  shell('body', gLean, ball, COL.shirt, v(0, 0.3, 0.085), v(0, 0, 0.5), [0.12, 0.28, 0.1]);
  for (const y of [0.16, 0.28, 0.4]) shell('body', gLean, ball, COL.trim, v(0, y, 0.085 + 0.1 * Math.sqrt(1 - ((y - 0.3) / 0.28) ** 2)), v(0, 0, 0.5), [0.014, 0.014, 0.009]);
  shell('body', gLean, loft([[-0.2, 0.47, 0.1], [-0.07, 0.36, 0.172], [0.06, 0.22, 0.176], [0.17, 0.08, 0.12]], [[0.03, 0.008], [0.035, 0.008], [0.035, 0.008], [0.03, 0.008]], [0.7, 0.7, 0]), COL.sash, v(0, 0, 0), v(0, 0, 0.55));
  tear(5);
  shell('body', gLean, half(false), COL.coat, v(...B.at), v(0, 0, -0.5), B.r);
  shell('body', gTurn, new THREE.CylinderGeometry(0.2, 0.215, 0.27, 28, 1, true), COL.coat, v(0, 0.075, -0.01), v(0, -0.2, -0.4), [1, 1, 0.86]);
  for (const sx of [1, -1]) {
    tear(sx > 0 ? 5 : 1);
    shell('body', gLean, loft([[sx * 0.07, 0.12, -0.14], [sx * 0.09, -0.14, -0.2], [sx * 0.1, -0.4, -0.215], [sx * 0.09, -0.6, -0.2]], [[0.08, 0.03], [0.085, 0.024], [0.07, 0.018], [0.02, 0.007]], [1, 0, 0]), COL.coat, v(0, 0, 0), v(sx * 0.1, -0.1, -0.5));
  }

  // ------------------------------------------------------------ the arms: a shoulder that lifts forward, an elbow,
  // and in his right hand the baton on a wrist that flicks. A shoulder's cylinder is inside the chest; an elbow's
  // lies up the upper arm, the wrist's up the forearm.
  const up = (j) => v(0, Math.cos(j.beta), Math.sin(j.beta)); // a crank that puts its cylinder's foot straight up the limb
  let gBaton;
  for (const sx of [1, -1]) {
    const side = sx > 0 ? 'L' : 'R';
    const [jArm, jEl] = [J[`arm${side}`], J[`elbow${side}`]];
    const gArm = mount(jArm, gLean, v(sx * shX, shY, 0), v(-1, 0, 0), v(0, 0, 1), {plane: sx * D.armIn, brace: (a) => v(a.x, shY, 0.015)});
    axle(gArm, v(-sx * D.armIn / 2, 0, 0), X, 0.008, D.armIn + 0.03);
    bar(gArm, v(0, 0.015, 0), v(0, -D.upper, 0), 0.025);
    const gEl = mount(jEl, gArm, v(0, -D.upper, 0), v(-1, 0, 0), up(jEl), {plane: sx * 0.03, brace: v(0, -D.upper + jEl.d, 0)});
    axle(gArm, v(0, -D.upper, 0), X, 0.007, 0.08);
    bar(gEl, v(0, 0.012, 0), v(0, -D.fore, 0), 0.022);
    tear(sx > 0 ? 5 : 1);
    shell('body', gLean, ball, COL.coat, v(sx * (shX - 0.01), shY + 0.005, 0), v(sx * 0.3, 0.1, 0), [0.085, 0.08, 0.095]);
    shell('body', gArm, new THREE.CylinderGeometry(0.066, 0.052, D.upper - 0.02, 16), COL.coat, v(0, -D.upper / 2, 0), v(sx * 0.3, 0, 0));
    shell('body', gEl, new THREE.CylinderGeometry(0.05, 0.04, D.fore - 0.05, 16), COL.coat, v(0, -D.fore / 2 + 0.015, 0), v(sx * 0.3, 0, 0));
    tear(0);
    shell('body', gEl, new THREE.CylinderGeometry(0.043, 0.043, 0.02, 16), COL.shirt, v(0, -D.fore + 0.03, 0), v(sx * 0.3, 0, 0));
    shell('body', gEl, ball, COL.glove, v(0, -D.fore - 0.035, 0.005), v(sx * 0.3, 0, 0), [0.036, 0.055, 0.045]);
    if (sx < 0) {
      gBaton = mount(J.baton, gEl, v(0, -D.fore, 0), v(-1, 0, 0), up(J.baton), {plane: -0.028, brace: v(0, -D.fore + J.baton.d, 0)});
      strut(gBaton, v(0, 0, 0), v(0, -0.07, 0.01), 0.008, M('#5c4a36', 0.6));
      strut(gBaton, v(0, -0.07, 0.01), v(0, -0.07 - D.baton, 0.03), 0.0045, M('#f4efe2', 0.4));
    }
  }

  // ------------------------------------------------------------ the neck and the head: a centre plate, eyes, lids,
  // brows, a jaw under the moustache
  // the head turn's crank is down inside the chest, where the coat's shoulders cover its cylinders
  const {gHead, gTilt} = rig.neck(gLean, {plane: -0.11, brace: (a) => v(a.x, shY, 0.015)});
  tear(4);
  shell('body', gHead, new THREE.CylinderGeometry(0.05, 0.062, 0.15, 20, 1, true), COL.shirt, v(0, 0.075, 0), v(0, 0, -0.4));
  put(gTilt, box(0.008, 0.22, 0.18), FRAME, v(0, 0.09, 0.005));
  put(gTilt, box(0.09, 0.012, 0.012), FRAME, v(0, 0.03, 0.08));
  put(gTilt, box(0.09, 0.012, 0.012), FRAME, v(0, 0.17, 0));
  put(gTilt, box(0.09, 0.012, 0.012), FRAME, v(0, -0.02, -0.02));
  const [ex, ey, ez] = D.eye;
  rig.eyes(gTilt);
  const gBrows = mount(J.brows, gTilt, v(...D.brows), v(-1, 0, 0), v(0, 0, -1), {plane: 0.02, brace: v(0, 0.17, 0)});
  axle(gBrows, v(0, 0, 0), X, 0.004, 0.13);
  for (const sx of [-1, 1]) {
    strut(gBrows, v(sx * 0.045, 0, 0), v(sx * 0.045, 0.004, 0.05), 0.003);
    shell('head', gBrows, loft([[sx * 0.016, 0.002, 0.058], [sx * 0.045, 0.012, 0.056], [sx * 0.074, 0.004, 0.04]], [[0.006, 0.006], [0.008, 0.007], [0.004, 0.004]], [0, 1, 0], 8), COL.hair, v(0, 0, 0), v(0, 0.1, 0.3));
  }
  const gJaw = mount(J.jaw, gTilt, v(...D.jaw), X, v(0, 0, -1), {brace: v(0, -0.02, -0.02)});
  axle(gJaw, v(0, 0, 0), X, 0.006, 0.08);
  bar(gJaw, v(0, 0, 0), v(0, -0.035, 0.075), 0.02, FRAME, 0.005);
  tear(0);
  shell('head', gJaw, ball, COL.face, v(0, -0.036, 0.062), v(0, -0.15, 0.3), [0.062, 0.04, 0.05]);
  // the moustache is fixed to the upper lip: two waxed curls
  for (const sx of [-1, 1]) shell('head', gTilt, loft([[sx * 0.004, 0.022, 0.128], [sx * 0.04, 0.014, 0.118], [sx * 0.078, 0.03, 0.094], [sx * 0.094, 0.058, 0.082]], [[0.013, 0.011], [0.012, 0.01], [0.007, 0.006], [0.002, 0.002]], [0, 1, 0], 10), COL.hair, v(0, 0, 0), v(0, 0, 0.32));
  bar(gTilt, v(0, 0.03, 0.08), v(0, 0.024, 0.12), 0.012, FRAME, 0.005);
  const H = D.head;
  tear(4);
  shell('head', gTilt, half(true), COL.face, v(...H.at), v(0, 0, 0.3), H.r);
  shell('head', gTilt, loft([[0, 0.1, 0.112], [0, 0.066, 0.146], [0, 0.046, 0.14]], [[0.011, 0.011], [0.016, 0.014], [0.013, 0.008]], [1, 0, 0], 12), COL.face, v(0, 0, 0), v(0, 0, 0.3));
  tear(3);
  shell('head', gTilt, half(false), COL.hair, v(...H.at), v(0, 0, -0.3), [H.r[0] * 1.03, H.r[1] * 1.03, H.r[2] * 1.03]);
  // his hair, swept up and back
  tear(1);
  shell('head', gTilt, loft([[0, 0.19, 0.085], [0, 0.262, 0.04], [0, 0.288, -0.04], [0, 0.25, -0.12]], [[0.072, 0.03], [0.088, 0.045], [0.078, 0.042], [0.03, 0.02]], [1, 0, 0], 16), COL.hair, v(0, 0, 0), v(0, 0.3, -0.05));
  tear(0);

  // ------------------------------------------------------------ named points, for labels
  const anchors = {
    jaw: mark(gTilt, 0, -0.03, 0.03),
    eyes: mark(gTilt, 0.01, ey - 0.02, ez - 0.03),
    lids: mark(gTilt, -ex, ey + 0.03, ez),
    brows: mark(gTilt, 0, 0.15, 0.05),
    neck: mark(gHead, 0, 0.11, -0.03),
    headTurn: mark(gLean, 0.08, D.neck[1] - 0.11, 0.07),
    manifold: mark(gLean, 0.1, D.manifold, -0.09),
    shoulder: mark(gLean, -(shX - D.armIn), shY - 0.05, 0.06),
    elbow: mark(groups.armL.g, 0.03, -D.upper + 0.06, 0),
    baton: mark(gBaton, -0.028, 0.04, 0),
    lean: mark(gTurn, 0, 0.22, -0.08),
    turn: mark(gWalk, 0.1, D.turnY + 0.04, 0.07),
    tank: mark(gWalk, -0.05, D.tank.at[1], D.tank.at[2] - 0.04),
    dock: mark(gDock, 0, D.dock.post * 0.5, D.dock.z - 0.02),
    hip: mark(gWalk, D.legX + D.hipOut, HIP + 0.07, -0.11),
    knee: mark(groups.hipL.g, -D.kneeIn, -LEG.thigh * 0.7, 0.01),
    spine: mark(gLean, 0, 0.16, 0.02),
  };
  return rig.finish(anchors);
}

// ------------------------------------------------------------ the maestro as one of the cast (cast.js)
const PARTS = [
  {at: 'jaw', name: 'JAW CYLINDER', sub: '3/4 IN BORE, DROPS IT 18°'},
  {at: 'eyes', name: 'EYE CYLINDERS', sub: 'BACK TO BACK: LEFT, CENTRE, RIGHT'},
  {at: 'lids', name: 'EYELIDS', sub: 'TWO SHELLS ON ONE AXLE'},
  {at: 'brows', name: 'BROWS', sub: 'ONE AXLE, UP 37°'},
  {at: 'neck', name: 'NOD', sub: 'A PIVOT ON THE NECK SHAFT'},
  {at: 'headTurn', name: 'HEAD TURN', sub: '30° EITHER WAY'},
  {at: 'manifold', name: 'VALVE MANIFOLD', sub: 'ONE VALVE TO A TAPE ROW'},
  {at: 'shoulder', name: 'SHOULDER CYLINDER', sub: 'INSIDE THE CHEST, LIFTS THE ARM 70°'},
  {at: 'elbow', name: 'ELBOW CYLINDER', sub: 'UP THE ARM, BENDS IT 70°'},
  {at: 'baton', name: 'BATON WRIST', sub: 'A 15 MM CRANK, FLICKS 50°'},
  {at: 'spine', name: 'SPINE', sub: '40 MM SQUARE STEEL TUBE'},
  {at: 'lean', name: 'BOW CYLINDER', sub: '1.5 IN BORE, 25° FROM THE WAIST'},
  {at: 'turn', name: 'BODY TURN', sub: 'A TURNTABLE ON THE PELVIS'},
  {at: 'hip', name: 'HIP CYLINDER', sub: '2 IN BORE, SWINGS THE THIGH 30°'},
  {at: 'knee', name: 'KNEE CYLINDER', sub: 'FOLDS THE SHANK BACK 50°'},
  {at: 'tank', name: 'AIR RECEIVER', sub: '6.2 BAR, UNDER HIS TAILS'},
  {at: 'dock', name: 'AIR DOCK', sub: 'WHERE HE STANDS FOR THE SHOW'},
];
export const FIGURE = {
  id: 'maestro',
  name: 'The Maestro',
  short: 'MAESTRO',
  code: 'E-04',
  kin: MAESTRO,
  build: buildMaestro,
  REACH,
  DAMAGE,
  PARTS,
  wide: 3, // studs across, standing
  place: [-8.6, -1.8], // where he stands on the stage: studs to his left of the middle, and forward of it
  cam: {hero: [1.12, 10.2], head: [1.98, 0.04, 2.5], torso: [1.44, 4.6], valves: [1.46, 3.8], legs: [0.56, 5.4]},
  // the joint the state panel draws and the sum checks by hand, with the outline of what it moves (x, y: its pivot)
  star: {joint: 'armR', name: 'BATON ARM', moving: (x, y) => `M${x} ${y - 8}h84q9 0 9 8t-9 8H${x}z`},
};
