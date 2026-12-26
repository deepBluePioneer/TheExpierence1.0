// The Hatchery's egg, built in metres from code (../rig.js is the kit; egg-kin.js the machine, whose numbers place
// every joint here), with its brood of three spiders (spider.js) inside. Its front is +z and it stands on y = 0.
//
// A look of its own: a pod of eight flesh-coloured staves held by dark red hoops, a green lamp showing through the seams
// between them, and a cap of four plates on hinges. Under the shell: a cast foot with the air receiver and a valve to
// every tape row, four ribs up to a dark red rim, a petal cylinder on each, and the lift in the middle with the brood
// curled on its deck.
//
//   const egg = buildEgg(THREE, {flat})
//   egg.update(pose, {shell, explode, damage})    pose from egg-kin.js; the brood follows the egg's tape
import {makeRig} from '../rig.js';
import {STUD} from '../machine.js';
import {DECK, EGG, EGGK, RIM_R, radiusAt, tipAt, wakes} from './egg-kin.js';
import {PERCH, SPIDER} from './spider-kin.js';
import {buildSpider} from './spider.js';

const RAD = Math.PI / 180;
export const COL = {
  frame: '#5a312e', steel: '#aab0b6', accent: '#e3562a',
  // flesh over the machine
  stave: '#bf6f64',
  petal: '#cf8577',
  skirt: '#7c3f3c',
  band: '#84393a', // sinew: its hoops, its rim, the ribs of its petals
  glow: '#9eff6b',
};
export const DAMAGE = ['WHOLE', 'ITS PETAL PLATES', 'ITS STAVES', 'ITS FOOT SKIRT'];

export function buildEgg(THREE, {flat = false, brood: withBrood = true} = {}) {
  const rig = makeRig(THREE, EGGK, COL, {}, {flat});
  const {v, Y, put, box, rod, span, strut, bar, axle, loft, mark, mount, shell, M, FRAME, STEEL, BRASS, DARK, TANK, UNIT} = rig;
  const {J, CH} = EGGK;
  const V3 = THREE.Vector3;
  const row = Object.fromEntries(CH.map((c, i) => [c.id, i]));
  const out = (deg) => v(Math.sin(deg * RAD), 0, Math.cos(deg * RAD));
  const at = (deg, r, y) => out(deg).multiplyScalar(r).setY(y);
  // a slice of a thing turned about the egg's middle: its outline [r, y] going up, t thick, from deg a through w
  // cuts: how many flat plates the game's copy makes of it (plain.js)
  const turned = (outline, t, a, w, n = 8, cuts = 2) => {
    const pts = [...outline.map(([r, y]) => new THREE.Vector2(r, y)), ...[...outline].reverse().map(([r, y]) => new THREE.Vector2(Math.max(0.001, r - t), y))];
    pts.push(pts[0].clone());
    const g = new THREE.LatheGeometry(pts, n, a * RAD, w * RAD);
    g.userData.turned = {outline, t, a, w, cuts};
    return g;
  };
  const left = (m) => ((m.userData.plain = []), m); // not in the game's copy
  const SINEW = M(COL.band, 0.7, 0);
  const hoop = (r, y, tube = 0.006) => {
    const g = new THREE.TorusGeometry(r, tube, 8, 48).rotateX(Math.PI / 2).translate(0, y, 0);
    g.userData.hoop = {r, tube, y};
    return g;
  };
  const skinned = (m) => ((m.userData.region = 'body'), m); // drawn with its shell where that is smooth (plain.js)
  const glow = flat ? new THREE.MeshBasicMaterial({color: COL.glow}) : new THREE.MeshStandardMaterial({color: '#1d2a18', emissive: COL.glow, emissiveIntensity: 0.1, roughness: 0.35});
  const dim = new THREE.Color('#2a3a22');
  const lit = new THREE.Color(COL.glow);
  const anchors = {};

  // ------------------------------------------------------------ the foot: bolted down, with the air in it
  const F = rig.gWalk;
  put(F, rod(EGG.foot / 2, 0.03, 40), FRAME, v(0, 0.015, 0));
  for (let k = 0; k < 8; k++) put(F, rod(0.012, 0.012, 6), STEEL, at(22.5 + k * 45, EGG.foot / 2 - 0.03, 0.036)); // floor bolts
  put(F, rod(0.15, 0.012, 32), FRAME, v(0, EGG.base - 0.006, 0)); // the plate the body stands on
  for (let k = 0; k < 4; k++) strut(F, at(45 + k * 90, 0.26, 0.03), at(45 + k * 90, 0.12, EGG.base - 0.012), 0.012);
  axle(F, v(0, 0.1, -0.13), v(1, 0, 0), 0.05, 0.2, TANK); // the receiver
  for (const s of [-1, 1]) put(F, rig.ball, TANK, v(s * 0.1, 0.1, -0.13)).scale.set(0.025, 0.05, 0.05);
  put(F, box(CH.length * 0.024 + 0.02, 0.016, 0.05), DARK, v(0, 0.046, 0.17)); // the manifold, a valve to a tape row
  const lamps = CH.map((_c, i) => {
    const p = v((i - (CH.length - 1) / 2) * 0.024, 0.074, 0.17);
    put(F, box(0.018, 0.04, 0.034), BRASS, p);
    const m = M('#5a2a1c', 0.4, 0, {emissive: COL.accent, emissiveIntensity: 0});
    put(F, box(0.01, 0.005, 0.01), m, p.clone().add(v(0, 0.0225, 0)));
    return m;
  });
  rig.posed.push((pose) => pose.bits && lamps.forEach((m, i) => (m.emissiveIntensity = pose.bits[i] ? 0.9 : 0)));
  rig.tear(3);
  shell('legs', F, turned([[EGG.foot / 2, 0.03], [0.305, 0.09], [0.22, 0.165], [0.13, EGG.base + 0.012]], 0.007, 0, 360, 40), COL.skirt, v(0, 0, 0), v(0, -0.1, 0.5));
  shell('legs', F, hoop(0.305, 0.09, 0.007), COL.band, v(0, 0, 0), v(0, -0.1, 0.5));
  rig.tear(0);

  // ------------------------------------------------------------ the body rocks on the foot: the shiver
  const B = mount(J.rock, F, v(0, EGG.base, 0), v(-1, 0, 0), v(0, 0, 1), {brace: v(0, 0.03, 0.09)});
  B.position.set(0, EGG.base, 0);
  const up = (y) => y - EGG.base; // heights from the floor, in the body's own frame
  const P = (deg, r, y) => at(deg, r, up(y));

  // four ribs from the foot plate up the inside of the staves to the rim, and two rings
  for (let k = 0; k < 4; k++) {
    const a = 45 + k * 90;
    const ys = [EGG.base + 0.004, 0.26, 0.34, 0.44, 0.52, EGG.rim];
    skinned(left(put(B, loft(ys.map((y) => P(a, Math.max(0.1, radiusAt(y) - 0.022), y).toArray()), ys.map(() => [0.009, 0.006]), out(a + 90).toArray(), 6), FRAME)));
  }
  skinned(left(put(B, hoop(RIM_R - 0.004, up(EGG.rim), 0.009), SINEW))); // a ring of parts would be a lid there
  put(B, hoop(radiusAt(0.452) - 0.03, up(0.452), 0.006), FRAME);

  // ------------------------------------------------------------ the lamp, and the seams it shows through
  glow.userData.lit = 'lamp'; // the valve that lights it: the game's copy glows by it (export.mjs)
  left(put(B, rod(0.055, 0.1, 20), glow, v(0, up(0.33), 0)));
  for (let k = 0; k < 8; k++) {
    const ys = [0.23, 0.3, 0.38, 0.46, 0.54, EGG.rim - 0.006];
    left(put(B, turned(ys.map((y) => [radiusAt(y) - 0.004, up(y)]), 0.003, k * 45 - 2.4, 4.8, 2), glow));
  }
  {
    // The game's copy has one lit ball inside instead, under the deck: it shows through the seams between the
    // staves, and round the deck from above. It is not drawn here.
    const [low, high] = [0.31, DECK - 0.02];
    const unseen = glow.clone();
    unseen.visible = false;
    const m = put(B, new THREE.SphereGeometry(1, 8, 6), unseen, v(0, up((low + high) / 2), 0));
    m.scale.set(0.235, (high - low) / 2, 0.235);
    m.castShadow = false;
  }
  rig.posed.push((pose) => {
    const k = pose.x?.[row.lamp] ?? 0;
    if (flat) glow.color.copy(dim).lerp(lit, k);
    else glow.emissiveIntensity = 0.12 + 2.2 * k;
  });

  // ------------------------------------------------------------ the lift: a pedestal, a cylinder, the deck
  const PED = 0.395;
  put(B, rod(0.032, PED - EGG.base, 16), FRAME, v(0, up((PED + EGG.base) / 2), 0));
  put(B, rod(0.07, 0.008, 20), FRAME, v(0, up(PED), 0));
  const lift = CH[row.lift];
  const barrel = lift.s + 0.02;
  put(B, rod(0.0125, barrel, 16), STEEL, v(0, up(PED + barrel / 2), 0));
  for (const s of [-1, 1]) put(B, rod(0.005, DECK - PED - 0.004, 8), STEEL, v(s * 0.05, up((PED + DECK) / 2), 0)); // guide rods' sleeves
  const liftRod = put(B, UNIT, M(COL.steel, 0.3, 0.85));
  const gDeck = new THREE.Group();
  B.add(gDeck);
  put(gDeck, rod(EGG.deckR, 0.008, 40), FRAME, v(0, -0.004, 0));
  put(gDeck, hoop(EGG.deckR, -0.004, 0.005), SINEW);
  for (const s of [-1, 1]) put(gDeck, rod(0.0035, EGG.stroke + 0.03, 8), STEEL, v(s * 0.05, -(EGG.stroke + 0.03) / 2, 0));
  // an air coupler under each spider: a brass cup, its hose, a lamp that shows its valve
  const cups = EGG.cups.map((deg, k) => {
    const p = out(deg).multiplyScalar(EGG.ring - 0.1);
    put(gDeck, rod(0.011, 0.012, 10), BRASS, p.clone().setY(0.006));
    put(gDeck, new THREE.TubeGeometry(new THREE.CatmullRomCurve3([p.clone().setY(-0.008), p.clone().multiplyScalar(0.6).setY(-0.05), v(0, -0.03, 0)]), 8, 0.003, 5), DARK);
    const m = M('#5a2a1c', 0.4, 0, {emissive: COL.accent, emissiveIntensity: 0});
    put(gDeck, box(0.008, 0.004, 0.008), m, p.clone().setY(0.014));
    if (k === 0) anchors.air = mark(gDeck, p.x, 0.014, p.z);
    return m;
  });
  rig.posed.push((pose) => {
    const e = (pose.x?.[row.lift] ?? 0) * lift.s;
    gDeck.position.y = up(DECK + e);
    span(liftRod, v(0, up(PED + barrel - 0.01), 0), v(0, up(DECK + e - 0.008), 0), 0.005);
    if (pose.bits) {
      liftRod.material.color.set(pose.bits[row.lift] ? COL.accent : COL.steel);
      cups.forEach((m, k) => (m.emissiveIntensity = pose.bits[row[`air${k + 1}`]] ? 1 : 0));
    }
  });

  // ------------------------------------------------------------ four petals, a cylinder each
  // Edge to edge and down to the rim: shut, nothing shows between them.
  const [capY, capT] = [[EGG.rim, 0.64, 0.7, 0.755, 0.8, 0.828, EGG.top], 0.006];
  EGG.petals.forEach((deg, k) => {
    const o = out(deg);
    const n = v(o.z, 0, -o.x); // about this, its tip goes out
    const hinge = P(deg, RIM_R, EGG.rim);
    const horn = o.clone().multiplyScalar(-Math.SQRT1_2).setY(-Math.SQRT1_2); // its crank: in and down, shut
    const g = mount(J[`petal${k + 1}`], B, hinge, n, horn, {brace: (a) => a.clone().addScaledVector(o, 0.02)});
    axle(g, v(0, 0, 0), n, 0.006, 0.12, BRASS);
    // its rib: up the middle of the plate, inside
    const ys = [EGG.rim, 0.66, 0.74, 0.8, 0.832];
    skinned(left(put(g, loft(ys.map((y) => P(deg, Math.max(0.03, radiusAt(y) - 0.016), y - 0.014).sub(hinge).toArray()), ys.map((_y, i) => [0.012 - i * 0.0015, 0.005]), n.toArray(), 6), SINEW)));
    rig.tear(1);
    const plate = turned(capY.map((y) => [Math.max(0.004, radiusAt(y)), up(y)]), capT, deg - 45, 90, 10).translate(-hinge.x, -hinge.y, -hinge.z);
    Object.assign(plate.userData.turned, {shift: [-hinge.x, -hinge.y, -hinge.z], facets: 2, facetted: [[RIM_R * 1.08, up(EGG.rim - 0.012)], [0.21, up(0.772)], [0, up(EGG.top)]]});
    shell('head', g, plate, COL.petal, v(0, 0, 0), o.clone().multiplyScalar(0.25).setY(0.35));
    rig.tear(0);
    if (k === 0) Object.assign(anchors, {petal: mark(g, 0, 0.12, -0.1), hinge: mark(g, 0, 0, 0), cyl: mark(B, g.anchor.x, g.anchor.y + 0.05, g.anchor.z)});
  });

  // ------------------------------------------------------------ its shell: eight staves and two hoops
  rig.tear(2);
  const staveY = [EGG.base + 0.004, 0.215, 0.24, 0.28, 0.33, 0.39, 0.45, 0.51, 0.555, EGG.rim];
  for (let k = 0; k < 8; k++)
    shell('body', B, turned(staveY.map((y) => [radiusAt(y), up(y)]), 0.006, k * 45 + 2.4, 40.2, 5), COL.stave, v(0, 0, 0), out(k * 45 + 22.5).multiplyScalar(0.3));
  for (const y of [0.3, 0.47]) shell('body', B, hoop(radiusAt(y) + 0.002, up(y), 0.006), COL.band, v(0, 0, 0), v(0, y > 0.4 ? 0.1 : -0.1, 0.4));
  rig.tear(0);

  Object.assign(anchors, {
    foot: mark(F, 0.3, 0.06, 0.1),
    valves: mark(F, 0.06, 0.1, 0.17),
    tank: mark(F, -0.06, 0.1, -0.18),
    rock: mark(F, 0, EGG.base - 0.06, 0.1),
    lift: mark(B, 0.013, up(PED + 0.05), 0),
    deck: mark(gDeck, -0.15, 0, 0.1),
    lamp: mark(B, 0.05, up(0.33), 0.03),
    stave: mark(B, radiusAt(0.4) * 0.92, up(0.4), radiusAt(0.4) * 0.38),
    rim: mark(B, -RIM_R * 0.7, up(EGG.rim), RIM_R * 0.7),
  });
  const figure = rig.finish(anchors);

  // ------------------------------------------------------------ the brood: three spiders on the deck
  // Each is the spider's own model on the spider's own tapes. The egg's tape only says when each one's air comes on:
  // from then it plays HATCH (it unfolds on the deck and springs out), and after that it roams off.
  const HATCH = SPIDER.CLIPS.hatch;
  const SPRINGS = (HATCH.mode.indexOf(1) / HATCH.N) * HATCH.len; // when it leaves the deck
  const whole = {shell: {}, explode: 0, damage: 0};
  const brood = (withBrood ? EGG.brood : []).map((deg) => {
    const g = new THREE.Group();
    g.rotation.y = deg * RAD;
    figure.root.add(g);
    const sp = buildSpider(THREE, {flat});
    sp.root.position.z = EGG.ring;
    g.add(sp.root);
    return sp;
  });
  const curled = (y) => ({...SPIDER.REST, root: {...SPIDER.REST.root, y: y + SPIDER.REST.root.y}});
  const update = (pose, st) => {
    figure.update(pose, st);
    const deck = DECK + (pose.x?.[row.lift] ?? 0) * lift.s;
    const w = pose.clip === 'hatch' || pose.clip === 'burst' ? wakes(pose.clip) : null;
    const from = pose.clip === 'burst' ? SPRINGS : 0; // the burst's air throws it straight out
    brood.forEach((sp, k) => {
      sp.root.visible = pose.clip !== 'empty';
      if (!sp.root.visible) return;
      const t = w && pose.tau >= w[k] ? pose.tau - w[k] + from : -1;
      let p;
      if (t < 0) p = curled(deck);
      else if (t < HATCH.len) p = SPIDER.poseAt('hatch', t);
      else {
        const [end, on] = [SPIDER.poseAt('hatch', HATCH.len), SPIDER.poseAt('roam', t - HATCH.len)];
        p = {...on, root: {...on.root, z: end.root.z + on.root.z}};
      }
      sp.update(p, whole);
      sp.walk.position.x = p.root.x ?? 0;
      sp.walk.position.z = p.root.z ?? 0;
    });
  };
  return {...figure, update, brood};
}

export const PARTS = [
  {at: 'petal', name: 'PETAL', sub: 'FOUR · EACH OPENS 90°'},
  {at: 'cyl', name: 'PETAL CYLINDER', sub: '3/4 IN BORE · 2 IN STROKE'},
  {at: 'rim', name: 'RIM', sub: 'THE PETALS HINGE ON IT'},
  {at: 'deck', name: 'DECK', sub: 'THE BROOD LIES ON IT, CURLED'},
  {at: 'air', name: 'AIR COUPLER', sub: 'ONE A SPIDER: IT WAKES IT'},
  {at: 'lift', name: 'LIFT', sub: `${(EGG.stroke * 1000).toFixed(0)} MM · UP TO THE RIM`},
  {at: 'lamp', name: 'LAMP', sub: 'SHOWS THROUGH THE SEAMS'},
  {at: 'stave', name: 'STAVE', sub: 'EIGHT · TWO HOOPS'},
  {at: 'rock', name: 'SHIVER CYLINDER', sub: 'TIPS THE BODY 4°'},
  {at: 'valves', name: 'VALVES', sub: `${EGGK.CH.length} · ONE A TAPE ROW`},
  {at: 'tank', name: 'AIR RECEIVER', sub: 'FILLS THE BROOD TOO'},
  {at: 'foot', name: 'FOOT', sub: 'BOLTED TO THE FLOOR'},
];

const open = tipAt(EGG.swing * RAD);
export const FIGURE = {
  id: 'egg', name: 'The Egg', short: 'EGG', code: 'H-02', kin: EGGK, build: buildEgg, DAMAGE, PARTS,
  game: {Deck: +DECK.toFixed(5), Ring: EGG.ring}, // its deck's top with the lift down, and a spider's middle from the egg's
  where: 'MUSEUM HATCHERY · TEST ENEMY',
  kind: 'AIR-DRIVEN POD / A BROOD OF THREE INSIDE',
  title: 'an air-driven pod',
  after: 'AN ORIGINAL MACHINE: STAVES, HOOPS AND A LAMP',
  air: 'BAR<br>SHOP<br>AIR',
  scale: [
    ['EGG', `${(EGG.top / STUD).toFixed(0)} STUDS · ${EGG.top.toFixed(2)} M`],
    ['OPEN', `${((2 * open[0]) / STUD).toFixed(1)} STUDS ACROSS`],
    ['PLAYER', `5 STUDS · ${(5 * STUD).toFixed(2)} M`],
    ['BROOD', `${EGG.brood.length} SPIDERS · DECK AT ${(PERCH / STUD).toFixed(1)} STUDS`],
  ],
  star: {joint: 'petal1', name: 'A PETAL'},
  wide: +(EGG.foot / STUD).toFixed(1),
  cam: {hero: [0.44, 3.3], head: [0.7, 0, 2.0], torso: [0.44, 2.3], valves: [0.12, 1.9], legs: [0.5, 1.7]},
  views: {stage: {tx: 0, ty: 0.45, tz: 0, az: 34, el: 14, d: 7.2}, hero: {el: 13}, head: {el: 34}, front: {el: 9}, valves: {az: 25, el: 6}, legs: {el: 20}},
  viewLabel: {stage: 'ROOM', head: 'PETALS', torso: 'SHELL', valves: 'FOOT', legs: 'LIFT'},
  floor: {w: 16, d: 16, h: 0.5, wood: '#bdb8aa', skirt: '#7a756c', board: 2, player: {x: -4, z: 4, turn: Math.PI * 0.75}},
  keys: {1: 'sealed', 2: 'open', 3: 'gapes', 4: 'hatch', 5: 'empty', 6: 'close', 7: 'burst'},
  duration: 60,
  script: [
    {t: 0, clip: 'sealed', view: 'hero'},
    {t: 5.0, view: 'head'},
    {t: 6.0, clip: 'open'},
    {t: 11.0, view: 'hero'},
    {t: 12.0, display: 'shell'},
    {t: 13.0, display: 'labels'},
    {t: 19.0, display: 'labels'},
    {t: 19.5, view: 'legs'},
    {t: 23.5, display: 'shell'},
    {t: 24.0, view: 'stage'},
    {t: 25.0, clip: 'hatch'},
    {t: 38.0, view: 'valves'},
    {t: 39.0, display: 'shell'},
    {t: 43.0, display: 'shell'},
    {t: 43.5, view: 'hero'},
    {t: 44.5, clip: 'close'},
    {t: 49.0, damage: 1},
    {t: 50.5, damage: 2},
    {t: 52.0, damage: 3},
    {t: 56.0, damage: 0},
    {t: 57.0, clip: 'sealed'},
  ],
};
