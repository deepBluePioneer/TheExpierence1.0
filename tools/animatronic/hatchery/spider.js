// The Hatchery's spider, built in metres from code (../rig.js is the kit; spider-kin.js the machine, whose numbers
// place every joint here). It faces +z, its left is +x, and it stands on y = 0.
//
// Under the shell: a deck and a keel on four posts; four rowing bars (a set of two legs each) on eight links that
// cross under the body; eight legs, each with a cylinder that lifts it and one that opens it, and a tie rod that
// folds its knee as the femur comes down; the ram in its tail; the air receiver; a valve to every tape row; fangs,
// feelers and eight eye lamps.
//
//   const spider = buildSpider(THREE, {flat})
//   spider.update(pose, {shell, explode, damage})    pose from spider-kin.js; root: where the machine has carried it
//   spider.root, spider.walk, spider.anchors, spider.feet   feet: a mark at each foot, in LEGS' order
import {makeRig} from '../rig.js';
import {STUD} from '../machine.js';
import {BODY, HIP_Y, LEGS, PERCH, SPIDER} from './spider-kin.js';

const RAD = Math.PI / 180;
export const COL = {
  frame: '#6b3a36', steel: '#aab0b6', accent: '#e3562a',
  // flesh over the machine
  shield: '#c9796b',
  tail: '#b5534d', // rawer
  guard: '#cf8577',
  limb: '#d9968a', // its legs and its belly, where the game draws them smooth
  band: '#84393a', // sinew
  glow: '#9eff6b', // its eyes: the eggs' own green
};
export const DAMAGE = ['WHOLE', 'ITS TAIL SHELL', 'ITS LEG GUARDS', 'ITS HEAD SHIELD'];

export function buildSpider(THREE, {flat = false} = {}) {
  const rig = makeRig(THREE, SPIDER, COL, {}, {flat, fine: 0.3});
  const {v, Y, Z, put, box, rod, span, strut, bar, axle, loft, mark, mount, shell, M, FRAME, STEEL, BRASS, DARK, TANK, UNIT} = rig;
  const {J, CH} = SPIDER;
  const V3 = THREE.Vector3;
  const row = Object.fromEntries(CH.map((c, i) => [c.id, i]));

  // The body turns over about its middle: nose up in a leap, right over when it is dead.
  const gTilt = new THREE.Group();
  gTilt.position.set(0, BODY.centre, 0);
  rig.gWalk.add(gTilt);
  const B = new THREE.Group();
  B.position.set(0, -BODY.centre, 0);
  gTilt.add(B);
  rig.posed.push((pose) => (gTilt.rotation.x = -(pose.root?.pitch ?? 0)));

  // ------------------------------------------------------------ the frame: a deck and a keel on four posts
  const DECK = HIP_Y + 0.017;
  const KEEL = HIP_Y - 0.017;
  put(B, box(0.074, 0.003, 0.084), FRAME, v(0, DECK, 0.002));
  // where the game draws it smooth, a bar here is a round, tapered limb there, and the keel a belly (plain.js)
  const smooth = (m, path, radii, side) => (Object.assign(m.userData, {region: 'body', smooth: {path: path.map((p) => p.toArray()), radii, side: side.toArray(), color: COL.limb}}), m);
  smooth(put(B, box(0.07, 0.003, 0.07), FRAME, v(0, KEEL, 0)), [-0.046, -0.034, -0.012, 0.016, 0.036, 0.046].map((z) => v(0, KEEL - 0.004, z)), [[0.01, 0.002], [0.028, 0.0055], [0.035, 0.0075], [0.035, 0.0075], [0.028, 0.0055], [0.01, 0.002]], v(1, 0, 0));
  // and ribs under it, which show through the belly
  for (const z of [-0.02, 0, 0.02]) {
    const over = [-1, -0.8, -0.4, 0, 0.4, 0.8, 1].map((k) => [0.035 * k, KEEL - 0.004 - 0.0086 * Math.sqrt(1 - k * k), z]);
    Object.assign(put(B, loft(over, over.map((_p, i) => (i % 6 ? [0.0014, 0.0014] : [0.0006, 0.0006])), [0, 0, 1], 6), M(COL.band, 0.7, 0)).userData, {region: 'body', plain: []});
  }
  for (const sx of [-1, 1]) for (const z of BODY.posts) axle(B, v(sx * BODY.post, HIP_Y, z), Y, 0.0032, DECK - KEEL);
  bar(B, v(0, DECK, -0.04), v(0, DECK + 0.004, -0.128), 0.01, FRAME, 0.004); // the spine, back over the tail

  // ------------------------------------------------------------ four rowing bars, two legs each
  // A bar's two links turn on the posts of the far side, so they are long and the bar hardly swings in and out.
  // Each bar rides at its own height, for the links of the two sides cross under the body.
  const LEVEL = {AL: 0.0105, AR: 0.0035, BL: -0.0035, BR: -0.0105};
  const feet = [];
  const anchors = {};
  for (const set of ['A', 'B'])
    for (const side of [1, -1]) {
      const id = `${set}${side > 0 ? 'L' : 'R'}`;
      const j = J[`swing${id}`];
      const y = HIP_Y + LEVEL[id];
      const turn = v(0, -side, 0); // about this, a link's end goes forward
      const gLink = mount(j, B, v(-side * BODY.post, y, BODY.posts[0]), turn, v(0, 0, -1), {offset: -j.theta / 2, brace: v(-side * BODY.post, y, BODY.posts[0] - 0.012)});
      const gLink2 = new THREE.Group();
      gLink2.position.set(-side * BODY.post, y, BODY.posts[1]);
      B.add(gLink2);
      for (const g of [gLink, gLink2]) {
        bar(g, v(0, 0, 0), v(side * BODY.link, 0, 0), 0.005, STEEL, 0.0022);
        axle(g, v(side * BODY.link, 0, 0), Y, 0.0026, 0.007);
      }
      // the bar hangs on the first link's end and stays square to the body: a parallelogram
      const gBarAt = new THREE.Group();
      gBarAt.position.set(side * BODY.link, 0, 0);
      gLink.add(gBarAt);
      const gBar = new THREE.Group();
      gBar.position.set(0, 0, -BODY.posts[0]);
      gBarAt.add(gBar);
      const mine = LEGS.filter((l) => l.set === set && l.side === side);
      const zs = [...BODY.posts, ...mine.map((l) => BODY.hipZ[l.i])];
      const must = (m) => (m.userData.must = true, m); // small, and it holds a leg to the body: the game's copy has it (export.mjs)
      must(bar(gBar, v(0, 0, Math.min(...zs) - 0.004), v(0, 0, Math.max(...zs) + 0.004), 0.006, FRAME, 0.004));
      rig.posed.push((pose) => {
        gLink2.quaternion.copy(gLink.quaternion);
        gBarAt.quaternion.copy(gLink.quaternion).invert();
      });
      if (id === 'AL') Object.assign(anchors, {bar: mark(gBar, 0, 0, 0.01), link: mark(gLink, 0.03, 0, 0)});

      // ---------------------------------------------------------- a leg: lift at the hip, open, and the knee tied
      for (const leg of mine) {
        const az = BODY.az[leg.i] * RAD;
        const out = v(side * Math.sin(az), 0, Math.cos(az)); // the way it points
        const up = new V3().crossVectors(out, Y); // about this, it rises
        const along = (r, e) => out.clone().multiplyScalar(r * Math.cos(e)).addScaledVector(Y, r * Math.sin(e));
        const hip = v(0, HIP_Y - y, BODY.hipZ[leg.i]);
        must(put(gBar, box(0.008, Math.abs(HIP_Y - y) + 0.008, 0.008), FRAME, v(0, (HIP_Y - y) / 2, BODY.hipZ[leg.i])));
        const gLift = mount(J[leg.lift], gBar, hip, up, along(1, 115 * RAD), {key: `lift${leg.name}`, brace: v(0, HIP_Y - y, BODY.hipZ[leg.i])});
        axle(gLift, v(0, 0, 0), up, 0.003, 0.014);
        must(put(gLift, box(0.01, 0.012, 0.01), FRAME, along(0.004, 60 * RAD)));
        const gOpen = mount(J.open, gLift, v(0, 0, 0), up, along(1, (BODY.up + 100) * RAD), {key: `open${leg.name}`, offset: -J.open.theta, brace: along(0.008, 70 * RAD)});
        const knee = along(BODY.femur, BODY.up * RAD);
        const between = (a, b, ks) => ks.map((k) => a.clone().lerp(b, k));
        smooth(must(bar(gOpen, v(0, 0, 0), knee, 0.006, FRAME, 0.0035)), between(v(0, 0, 0), knee, [0, 0.3, 0.7, 1]), [[0.0045, 0.004], [0.0042, 0.0038], [0.0034, 0.0032], [0.0032, 0.0032]], up);
        axle(gOpen, knee, up, 0.0028, 0.012);
        const gKnee = new THREE.Group();
        gKnee.position.copy(knee);
        gOpen.add(gKnee);
        const shin = along(BODY.tibia, (BODY.up - BODY.knee) * RAD);
        const heel = along(-0.012, (BODY.up - BODY.knee) * RAD);
        smooth(bar(gKnee, heel, shin.clone().multiplyScalar(0.93), 0.0045, STEEL, 0.003), between(heel, shin, [0, 0.12, 0.4, 0.75, 0.97]), [[0.0018, 0.0018], [0.0036, 0.0034], [0.0031, 0.0028], [0.0022, 0.002], [0.0012, 0.0012]], up);
        put(gKnee, rig.ball, DARK, shin.clone().multiplyScalar(0.97)).scale.setScalar(0.0042); // its foot: a rubber tip
        feet.push(mark(gKnee, shin.x, shin.y, shin.z));
        // the tie rod: from a lug at the hip to the horn behind the knee, so the knee folds as the femur comes down
        const lug = along(0.011, (BODY.up - 70) * RAD);
        const horn = along(-0.012, (BODY.up - BODY.knee) * RAD);
        put(gLift, box(0.005, 0.005, 0.005), DARK, lug);
        const tie = put(gLift, UNIT, STEEL);
        const at = new V3();
        rig.posed.push((pose) => {
          gKnee.quaternion.setFromAxisAngle(up, -BODY.curl * (J.open.theta - pose.ang.open));
          at.copy(horn).applyQuaternion(gKnee.quaternion).add(knee).applyQuaternion(gOpen.quaternion);
          span(tie, lug, at, 0.0012);
        });
        // its guards: a sleeve on the femur, a blade down the shin
        rig.tear(2);
        const mid = (a, b, k) => a.clone().lerp(b, k).toArray();
        shell('legs', gOpen, loft([mid(v(0, 0, 0), knee, 0.2), mid(v(0, 0, 0), knee, 0.55), mid(v(0, 0, 0), knee, 0.98)].map(([x, yy, z]) => [x, yy + 0.006, z]), [[0.006, 0.0035], [0.0075, 0.004], [0.006, 0.0035]], [0, 1, 0], 8), COL.guard, v(0, 0, 0), along(0.5, 80 * RAD));
        shell('legs', gKnee, loft([mid(v(0, 0, 0), shin, 0.04), mid(v(0, 0, 0), shin, 0.5), mid(v(0, 0, 0), shin, 0.9)].map(([x, yy, z]) => [x + out.x * 0.005, yy, z + out.z * 0.005]), [[0.0055, 0.0035], [0.0045, 0.003], [0.002, 0.002]], [0, 1, 0], 8), COL.guard, v(0, 0, 0), out.clone().multiplyScalar(0.5));
        shell('legs', gOpen, rig.ball, COL.band, knee.clone(), along(0.5, 60 * RAD), [0.0062, 0.0062, 0.0062]).userData.must = true;
        rig.tear(0);
        if (leg.name === 'L1') Object.assign(anchors, {lift: mark(gBar, hip.x + out.x * 0.01, hip.y + 0.016, hip.z + out.z * 0.01), open: mark(gOpen, knee.x * 0.5, knee.y * 0.5 + 0.012, knee.z * 0.5), knee: mark(gOpen, knee.x, knee.y, knee.z), foot: feet.at(-1)});
        if (leg.name === 'R2') anchors.tie = mark(gLift, lug.x, lug.y, lug.z);
      }
    }
  // the feet, in LEGS' order (the bars above made them set by set)
  const order = [];
  for (const set of ['A', 'B']) for (const side of [1, -1]) for (const l of LEGS.filter((q) => q.set === set && q.side === side)) order.push(l.name);
  const footOf = Object.fromEntries(order.map((name, k) => [name, feet[k]]));

  // ------------------------------------------------------------ the tail: the ram, the receiver, the valves
  // The ram points down and back at 65 degrees: on its belly its pad is on the floor, and the stroke throws it.
  const ram = CH[row.kick];
  const aim = v(0, -Math.sin(65 * RAD), -Math.cos(65 * RAD));
  const breech = v(0, 0.089, -0.062);
  const barrel = 0.068;
  const muzzle = breech.clone().addScaledVector(aim, barrel);
  strut(B, breech, muzzle, 0.0125, STEEL);
  put(B, box(0.03, 0.006, 0.012), FRAME, breech.clone().add(v(0, 0.001, 0.004)));
  for (const sx of [-1, 1]) strut(B, v(sx * 0.014, DECK, -0.04), breech.clone().add(v(sx * 0.012, 0, 0)), 0.0025);
  const ramRod = put(B, UNIT, M(COL.steel, 0.3, 0.85));
  const pad = put(B, rod(0.011, 0.004, 14), DARK);
  pad.quaternion.setFromUnitVectors(Y, aim);
  const tip = new V3();
  rig.posed.push((pose) => {
    const e = (pose.x?.[row.kick] ?? 0) * ram.s;
    tip.copy(muzzle).addScaledVector(aim, e + 0.002);
    span(ramRod, muzzle.clone().addScaledVector(aim, -0.01), tip, 0.004);
    pad.position.copy(tip);
    if (pose.bits) ramRod.material.color.set(pose.bits[row.kick] ? COL.accent : COL.steel);
  });
  // the receiver: what it has to spend between two fills
  const tank = v(0, 0.062, -0.108);
  axle(B, tank, Z, 0.019, 0.034, TANK);
  for (const s of [-1, 1]) put(B, rig.ball, TANK, tank.clone().add(v(0, 0, s * 0.017))).scale.set(0.019, 0.019, 0.009);
  strut(B, v(0, DECK + 0.004, -0.115), tank.clone().add(v(0, 0.018, -0.004)), 0.003);
  put(B, new THREE.TubeGeometry(new THREE.CatmullRomCurve3([tank.clone().add(v(0.012, 0.014, 0.01)), v(0.02, 0.078, -0.07), v(0.016, DECK + 0.006, -0.03)]), 12, 0.0018, 6), DARK);
  // a valve and its lamp to every tape row, in two rows on the deck
  const PER = Math.ceil(CH.length / 2);
  put(B, box(PER * 0.0085 + 0.006, 0.005, 0.03), DARK, v(0, DECK + 0.004, 0.006));
  const lamps = CH.map((_c, i) => {
    const at = v(((PER - 1) / 2 - (i % PER)) * 0.0085, DECK + 0.011, i < PER ? 0.014 : -0.002);
    put(B, box(0.0065, 0.009, 0.011), BRASS, at);
    const m = M('#5a2a1c', 0.4, 0, {emissive: COL.accent, emissiveIntensity: 0});
    put(B, box(0.004, 0.002, 0.004), m, at.clone().add(v(0, 0.0055, 0)));
    return m;
  });
  rig.posed.push((pose) => pose.bits && lamps.forEach((m, i) => (m.emissiveIntensity = pose.bits[i] ? 0.9 : 0)));

  // ------------------------------------------------------------ the head: fangs, feelers, eight eye lamps
  put(B, box(0.036, 0.02, 0.012), FRAME, v(0, DECK + 0.008, 0.046));
  const gFangL = mount(J.fangs, B, v(0.009, 0.05, 0.05), Z, v(0, 1, 0), {brace: v(0.009, DECK, 0.04)});
  const gFangR = new THREE.Group();
  gFangR.position.set(-0.009, 0.05, 0.05);
  B.add(gFangR);
  for (const [g, sx] of [[gFangL, 1], [gFangR, -1]]) {
    put(g, loft([[0, 0.004, 0], [sx * 0.002, -0.012, 0.004], [-sx * 0.003, -0.026, 0.008]], [[0.0045, 0.0045], [0.0038, 0.0038], [0.0008, 0.0008]], [1, 0, 0], 8), BRASS).userData.region = 'head'; // drawn with its skin (plain.js)
    axle(g, v(0, 0, 0), Z, 0.0025, 0.01);
  }
  const fangTie = put(B, UNIT, STEEL);
  rig.posed.push((pose) => {
    gFangR.quaternion.setFromAxisAngle(Z, -pose.ang.fangs);
    const a = pose.ang.fangs;
    span(fangTie, v(0.009 - 0.008 * Math.sin(a), 0.05 + 0.008 * Math.cos(a), 0.046), v(-0.009 - 0.008 * Math.sin(a), 0.05 - 0.008 * Math.cos(a) + 0.016 * Math.cos(a), 0.046), 0.0012);
  });
  const gFeel = mount(J.feelers, B, v(0, 0.06, 0.05), v(-1, 0, 0), v(0, 1, 0), {brace: v(0, DECK, 0.038)});
  axle(gFeel, v(0, 0, 0), v(1, 0, 0), 0.0022, 0.05);
  for (const sx of [-1, 1]) {
    strut(gFeel, v(sx * 0.022, 0, 0), v(sx * 0.026, -0.012, 0.024), 0.0022, STEEL);
    strut(gFeel, v(sx * 0.026, -0.012, 0.024), v(sx * 0.022, -0.03, 0.036), 0.0016, STEEL);
    put(gFeel, rig.ball, DARK, v(sx * 0.022, -0.03, 0.036)).scale.setScalar(0.003);
  }
  const glow = flat ? new THREE.MeshBasicMaterial({color: COL.glow}) : new THREE.MeshStandardMaterial({color: '#1d2a18', emissive: COL.glow, emissiveIntensity: 0.1, roughness: 0.3});
  glow.userData.lit = 'eyes'; // the valve that lights it: the game's copy glows by it (export.mjs)
  const dim = new THREE.Color('#1d2a18');
  const lit = new THREE.Color(COL.glow);
  for (const [x, y, z, r] of [[0.006, 0.079, 0.052, 0.0036], [0.0155, 0.077, 0.049, 0.003], [0.009, 0.0865, 0.047, 0.0026], [0.021, 0.083, 0.042, 0.0024]])
    for (const sx of [-1, 1]) put(B, rig.ball, glow, v(sx * x, y, z)).scale.setScalar(r);
  rig.posed.push((pose) => {
    const k = pose.x?.[row.eyes] ?? 0;
    if (flat) glow.color.copy(dim).lerp(lit, k);
    else glow.emissiveIntensity = 0.1 + 2.4 * k;
  });

  // ------------------------------------------------------------ its shell
  rig.tear(3);
  const dome = new THREE.SphereGeometry(1, 28, 12, 0, Math.PI * 2, 0, Math.PI / 2);
  shell('head', B, dome, COL.shield, v(0, DECK + 0.001, 0.004), v(0, 0.5, 0.25), [0.04, BODY.top - DECK - 0.001, 0.05]);
  shell('head', B, loft([[0, DECK + 0.004, -0.05], [0, DECK + 0.006, 0], [0, DECK + 0.004, 0.05]], [[0.0405, 0.002], [0.0405, 0.002], [0.0405, 0.002]], [1, 0, 0], 10), COL.band, v(0, 0, 0), v(0, 0.5, 0.25));
  rig.tear(1);
  shell('body', B, rig.ball, COL.tail, v(0, 0.061, -0.088), v(0, 0.35, -0.5), [0.037, 0.031, 0.05]);
  for (const z of [-0.07, -0.1]) {
    const f = Math.sqrt(1 - ((z + 0.088) / 0.05) ** 2);
    const ring = [];
    for (let i = 0; i <= 28; i++) ring.push([0.0375 * f * Math.cos((i / 28) * 2 * Math.PI), 0.061 + 0.0315 * f * Math.sin((i / 28) * 2 * Math.PI), z]);
    shell('body', B, loft(ring, ring.map(() => [0.0016, 0.0016]), [0, 0, 1], 6), COL.band, v(0, 0, 0), v(0, 0.35, -0.5));
  }
  rig.tear(0);

  Object.assign(anchors, {
    ram: mark(B, 0.012, 0.06, -0.075),
    tank: mark(B, 0.019, 0.062, -0.108),
    valves: mark(B, 0.02, DECK + 0.016, 0.006),
    fangs: mark(gFangL, 0.002, -0.014, 0.005),
    feelers: mark(gFeel, 0.026, -0.012, 0.024),
    eyes: mark(B, 0.006, 0.079, 0.056),
    post: mark(B, -BODY.post, KEEL, BODY.posts[0]),
  });
  const figure = rig.finish(anchors);
  return {...figure, feet: LEGS.map((l) => footOf[l.name]), tilt: gTilt};
}

export const PARTS = [
  {at: 'open', name: 'OPENS A LEG', sub: '8 ON ONE VALVE · AIR OUT, SPRING BACK'},
  {at: 'tie', name: 'KNEE TIE ROD', sub: 'THE KNEE FOLDS AS THE FEMUR DROPS'},
  {at: 'lift', name: 'LIFTS A LEG', sub: '4 ON ONE VALVE · 22° FOR A STEP'},
  {at: 'bar', name: 'ROWING BAR', sub: 'TWO LEGS OF A SET · 48 MM A STROKE'},
  {at: 'link', name: 'PARALLEL LINKS', sub: 'THE BAR MOVES AND DOES NOT TURN'},
  {at: 'ram', name: 'TAIL RAM', sub: '3/4 IN BORE · 177 N · THE LEAP'},
  {at: 'tank', name: 'AIR RECEIVER', sub: 'FILLED IN ITS EGG'},
  {at: 'valves', name: 'VALVES', sub: `${SPIDER.CH.length} · ONE A TAPE ROW`},
  {at: 'fangs', name: 'FANGS', sub: 'ONE CYLINDER · A TIE ROD'},
  {at: 'feelers', name: 'FEELERS', sub: 'BOTH ON ONE AXLE'},
  {at: 'eyes', name: 'EYE LAMPS', sub: 'A RELAY ROW · NO AIR'},
  {at: 'foot', name: 'FOOT', sub: 'RUBBER TIP'},
];

/**
 * Plainer spiders on the same machine, for a swarm of them (plain.js writes them as the game's data has them):
 * one with its tank, its shell, its eyes as one lamp and two bars a leg, and one that is a tank, a shell and
 * four bars from foot to foot, crossed, that scissor as its bars row. data: the full copy's; bones(u): where they are with inputs u
 */
function plainer(data, bones) {
  const [SHIELD, TAIL, LIMB] = [[0.788, 0.475, 0.42], [0.71, 0.325, 0.302], [0.851, 0.588, 0.541]]; // COL's
  const [nJ, FULL, BODY_BONE] = [data.Joints.length, [1, 0, 0, 0, 1, 0], 2];
  const eyes = nJ + data.Channels.findIndex((c) => c[0] === 'eyes') + 1;
  const ball = (size, at, color) => [BODY_BONE, 1, ...size, ...at, ...FULL, ...color, 1, 0, 0];
  const bar = (a, b, r, color) => [...a, ...b, r, 0, 0, ...color, 1, 0];
  const u = Array(nJ + data.Channels.length + 2).fill(0);
  u[data.Joints.findIndex((j) => j[0] === 'open')] = SPIDER.J.open.theta;
  const B = bones(u); // standing
  // A thigh starts inside the body, beside its hip, so that no gap opens as the bars row.
  const hip = (knee) => {
    const d = B[knee[0]].p.clone().sub(B[BODY_BONE].p);
    return [BODY_BONE, 0.5 * d.dot(B[BODY_BONE].x), d.dot(B[BODY_BONE].y), d.dot(B[BODY_BONE].z)];
  };
  const legs = LEGS.map((_l, k) => ({foot: data.Contacts[k], knee: data.Contacts[k + 8]}));
  const simple = {
    Parts: [
      ball([0.074, 0.062, 0.1], [0, 0.004, -0.088], TAIL),
      ball([0.08, 0.05, 0.1], [0, 0.012, 0.002], SHIELD),
      [BODY_BONE, 1, 0.044, 0.011, 0.014, 0, 0.0235, 0.048, ...FULL, 0.114, 0.165, 0.094, 3, 0, eyes],
    ],
    // smooth, its two shells are the whole one's own
    Skin: data.Skin.filter((s) => s[0] === BODY_BONE),
    SkinToo: [1, 2],
    Spans: legs.flatMap(({foot, knee}) => [bar(hip(knee), knee, 0.0065, SHIELD), bar(knee, foot, 0.0045, LIMB)]),
  };
  // where a foot is on the bar that rows it, standing
  const onBar = (k) => {
    const [bone, x, y, z] = legs[k].foot;
    const at = B[bone].p.clone().addScaledVector(B[bone].x, x).addScaledVector(B[bone].y, y).addScaledVector(B[bone].z, z);
    let row = bone;
    while (data.Bones[data.Bones[row - 1][0] - 1][0] !== BODY_BONE) row = data.Bones[row - 1][0];
    const d = at.sub(B[row].p);
    return [row, d.dot(B[row].x), d.dot(B[row].y), d.dot(B[row].z)];
  };
  const far = {
    Parts: [ball([0.078, 0.066, 0.104], [0, 0.004, -0.088], TAIL), ball([0.08, 0.054, 0.104], [0, 0.01, 0.002], SHIELD)],
    Spans: [[0, 7], [1, 6], [2, 5], [3, 4]].map(([a, b]) => bar(onBar(a), onBar(b), 0.006, LIMB)),
  };
  return [simple, far];
}

const span26 = 2 * (BODY.link - BODY.post + BODY.femur * Math.cos(BODY.up * RAD) + BODY.tibia * Math.cos((BODY.up - BODY.knee) * RAD));
export const FIGURE = {
  id: 'spider', name: 'The Spider', short: 'SPIDER', code: 'H-01', kin: SPIDER, build: buildSpider, DAMAGE, PARTS, plainer,
  where: 'MUSEUM HATCHERY · TEST ENEMY',
  kind: 'AIR-DRIVEN WALKER / A TAPE TO EVERY BEHAVIOUR',
  title: 'an air-driven walker',
  after: 'AN ORIGINAL MACHINE: AIR OUT, SPRING BACK',
  air: 'BAR<br>ON<br>BOARD',
  scale: [
    ['SPIDER', `${(span26 / STUD).toFixed(1)} STUDS ACROSS · ${span26.toFixed(2)} M`],
    ['ITS BACK', `${(BODY.top / STUD).toFixed(2)} STUDS UP · ${(BODY.top * 100).toFixed(0)} CM`],
    ['PLAYER', `5 STUDS · ${(5 * STUD).toFixed(2)} M`],
    ['ITS EGG', '2.3 × 3 STUDS'],
  ],
  check: [
    `Tail ram: a ${SPIDER.CH.find((c) => c.id === 'kick').bore} in bore, ${SPIDER.CH.find((c) => c.id === 'kick').stroke} in stroke cylinder under ${BODY.mass * 1000} g of spider.`,
    `${SPIDER.CH.find((c) => c.id === 'kick').force.toFixed(0)} N · ${(SPIDER.CH.find((c) => c.id === 'kick').s * 1000).toFixed(0)} mm · ¾ = ${SPIDER.FLY.work.toFixed(1)} J<br>√(2 · ${SPIDER.FLY.work.toFixed(1)} / ${BODY.mass}) = ${SPIDER.FLY.speed.toFixed(1)} m/s: ${(SPIDER.FLY.speed ** 2 / 19.62).toFixed(1)} m up`,
    'AIR OPENS A LEG, A SPRING SHUTS IT:<br>IT HOLDS ON, AND LIES DEAD, ON NO AIR.',
  ],
  star: {joint: 'open', name: 'A LEG'},
  wide: +(span26 / STUD).toFixed(1),
  cam: {hero: [0.05, 0.95], head: [0.06, 0.04, 0.42], torso: [0.055, 0.6], valves: [0.06, 0.55], legs: [0.035, 0.62]},
  views: {stage: {tx: 0, ty: 0.72, tz: 0.72, az: 68, el: 6, d: 6.4}, hero: {el: 16}, front: {el: 12}, legs: {el: 10}},
  viewLabel: {stage: 'LEAP', torso: 'BODY', valves: 'TAIL'},
  floor: {w: 16, d: 16, h: 0.5, wood: '#bdb8aa', skirt: '#7a756c', board: 2, player: {x: 0, z: 5, turn: Math.PI}},
  keys: {i: 'idle', r: 'roam', n: 'run', c: 'hatch', d: 'dead', k: 'attack'},
  // HATCH starts on its egg's lift: here, a bare deck on a post at the same height, there while that tape plays
  props: (THREE) => {
    const g = new THREE.Group();
    const m = new THREE.MeshStandardMaterial({color: '#34373c', roughness: 0.6, metalness: 0.3});
    const post = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, PERCH, 12), m);
    post.position.y = PERCH / 2 - 0.004;
    const deck = new THREE.Mesh(new THREE.CylinderGeometry(0.2, 0.2, 0.008, 32), m);
    deck.position.y = PERCH - 0.004;
    g.add(post, deck);
    g.userData.show = (st) => st.pose.clip === 'hatch';
    return [g];
  },
  duration: 60,
  script: [
    {t: 0, clip: 'idle', view: 'hero'},
    {t: 5.0, view: 'head'},
    {t: 6.2, display: 'labels'},
    {t: 11.0, view: 'legs'},
    {t: 11.8, clip: 'roam'},
    {t: 17.5, view: 'valves'},
    {t: 22.0, display: 'labels'},
    {t: 22.5, view: 'hero'},
    {t: 23.3, clip: 'run'},
    {t: 27.0, clip: 'idle'},
    {t: 27.6, view: 'stage'},
    {t: 30.0, clip: 'attackIdle'},
    {t: 34.5, clip: 'roam'},
    {t: 37.0, clip: 'attackRoam'},
    {t: 41.5, view: 'front'},
    {t: 42.3, damage: 1},
    {t: 43.5, damage: 2},
    {t: 44.7, damage: 3},
    {t: 46.5, clip: 'hatch'},
    {t: 51.5, view: 'hero'},
    {t: 52.3, clip: 'dead'},
    {t: 56.6, damage: 0},
    {t: 57.4, clip: 'idle'},
  ],
};
