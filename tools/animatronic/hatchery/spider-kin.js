// The Hatchery's spider: its machine (../machine.js makes it run), with no drawing in it. A small air-driven walker
// on eight legs, about a stud across, that comes out of the Hatchery's eggs. Not one of the Theater's cast.
//
// Air straightens a leg and a spring curls it, as a real spider's blood and muscle do. So with its valves shut it is
// a clenched thing: that is how it lies in its egg, how it holds on to what it has leapt at, and how it lies dead.
// A leg has two cylinders of its own: one opens it (all eight on one valve) and one lifts it for a step (four legs
// to a valve). The legs go in two sets of four, as a spider's do: left 1 and 3 with right 2 and 4, then the others.
// The two legs of a set on one side hang from one bar, and the bar rides two parallel links that reach right across
// under its body to posts on the far side, so a cylinder rows both legs forward and back without turning them:
// every planted foot goes the same way, and they scrub only while both sets are down at once. A ram in its tail kicks it off the floor for the leap.
import {makeMachine, mix, on, rep} from '../machine.js';

const RAD = Math.PI / 180;
/** where its legs are and how long (m, degrees): the model (spider.js) reads the same numbers */
export const BODY = {
  link: 0.078, // a rowing bar's links, from their posts on the far side of its middle
  post: 0.03, // a post from the middle: a hip is link - post out, mid-stroke
  posts: [0.02, -0.02], // where a side's two posts stand, along it
  hipZ: [0.03, 0.01, -0.01, -0.03], // the four hips of a side, front to back, mid-stroke
  az: [44, 74, 106, 136], // the way each leg of a side points, from straight ahead
  femur: 0.06,
  tibia: 0.085,
  up: 25, // open: the femur rises this much from the hip
  knee: 85, // open: the tibia turns down this much from the femur's line
  curl: 57 / 55, // curling, the knee folds this much for each degree the femur comes down
  belly: 0.026, // its underside over the floor, standing
  top: 0.092, // its back over the floor, standing
  centre: 0.058, // its middle
  mass: 0.3, // kg
};
const OPEN = 55 * RAD; // the swing of each joint, set by its crank (below)
const LIFT = 22 * RAD;
const SWING = 36 * RAD;
export const HIP_Y = -(BODY.femur * Math.sin(BODY.up * RAD) + BODY.tibia * Math.sin((BODY.up - BODY.knee) * RAD)); // a hip over the floor, standing
/** the eight legs: side 1 its left; set: which four it steps with; the joints that lift and swing it */
export const LEGS = [1, -1].flatMap((side) =>
  [0, 1, 2, 3].map((i) => {
    const set = (i % 2 === 0) === (side > 0) ? 'A' : 'B';
    return {side, i, set, lift: `lift${set}`, swing: `swing${set}${side > 0 ? 'L' : 'R'}`, name: `${side > 0 ? 'L' : 'R'}${i + 1}`};
  }),
);
/**
 * A leg from its joints' angles (radians: open 0 curled .. 55 deg, lift 0 .. 22 deg, swing: its bar's links, 0 back
 * .. 36 deg forward): az: the way it points, row: the links' angle from straight out, e and tau: how far its femur
 * and tibia rise from level, and its hip, knee and foot [x, y, z]
 */
export function legAt(leg, open, lift, swing) {
  const az = BODY.az[leg.i] * RAD;
  const row = swing - SWING / 2;
  const e = BODY.up * RAD - OPEN + open + lift;
  const tau = e - BODY.knee * RAD - BODY.curl * (OPEN - open);
  const hip = [leg.side * (BODY.link * Math.cos(row) - BODY.post), HIP_Y, BODY.hipZ[leg.i] + BODY.link * Math.sin(row)];
  const out = (r, y) => [hip[0] + leg.side * r * Math.sin(az), hip[1] + y, hip[2] + r * Math.cos(az)];
  const [kr, ky] = [BODY.femur * Math.cos(e), BODY.femur * Math.sin(e)];
  return {az, row, e, tau, hip, knee: out(kr, ky), foot: out(kr + BODY.tibia * Math.cos(tau), ky + BODY.tibia * Math.sin(tau))};
}
// what can touch the floor: its feet, its knees (curled, it sits on them), its belly and its back
const feet = (a) => {
  const legs = LEGS.map((l) => legAt(l, a('open'), a(l.lift), a(l.swing)));
  return [...legs.map((l) => l.foot), ...legs.map((l) => l.knee), [0, BODY.belly, 0.03], [0, BODY.belly, -0.07], [0, BODY.top, 0.02], [0, BODY.top, -0.07]];
};

/** where the leap is aimed if nobody aims it: its middle at the face of a 5-stud player, 5 studs off (m) */
export const PERCH = 0.64; // m: how high its egg's lift holds it when it wakes (egg-kin.js builds its lift to this)
export const FACE = [1.2, 1.26];

export const SPIDER = makeMachine({
  height: BODY.top,
  feet,
  dead: 0.022, // miniature cylinders: 22 mm of body and rod end besides the stroke
  // 6.7 J from the ram, three quarters of it into 300 g: 5.8 m/s, enough for a face 1.7 m up
  fly: {centre: BODY.centre, mass: BODY.mass, kick: 'kick', eff: 0.75, grip: ['open'], hold: 0.42, leap: {to: FACE, pitch: 80 * RAD, catch: true}},
  channels: [
    ['open', 'LEGS OPEN', 0.25, 0.5, 0.05, 0.09, {n: 8, single: true}],
    ['liftA', 'LIFT A', 0.25, 0.25, 0.025, 0.03, {n: 4, single: true}],
    ['liftB', 'LIFT B', 0.25, 0.25, 0.025, 0.03, {n: 4, single: true}],
    ['swingAL', 'A LEFT FORWARD', 0.25, 0.375, 0.04],
    ['swingAR', 'A RIGHT FORWARD', 0.25, 0.375, 0.04],
    ['swingBL', 'B LEFT FORWARD', 0.25, 0.375, 0.04],
    ['swingBR', 'B RIGHT FORWARD', 0.25, 0.375, 0.04],
    ['fangs', 'FANGS', 0.25, 0.25, 0.03, 0.03, {single: true}],
    ['feelers', 'FEELERS', 0.25, 0.25, 0.03, 0.04, {single: true}],
    ['kick', 'KICK', 0.75, 1.5, 0.01, 0.25, {single: true}],
    ['eyes', 'EYE LAMPS', 0, 0, 0.02],
  ],
  joints: [
    // 2 asin(stroke / 2 arm): 55 degrees to open a leg, 22 to lift it, 36 to row a bar's links
    ['open', 'LEGS OPEN', ['open'], 0.01375, 14, 0.4],
    ['liftA', 'LIFT A', ['liftA'], 0.01664, 16, 0.45],
    ['liftB', 'LIFT B', ['liftB'], 0.01664, 16, 0.45],
    ['swingAL', 'BAR A LEFT', ['swingAL'], 0.01541, 14, 0.5],
    ['swingAR', 'BAR A RIGHT', ['swingAR'], 0.01541, 14, 0.5],
    ['swingBL', 'BAR B LEFT', ['swingBL'], 0.01541, 14, 0.5],
    ['swingBR', 'BAR B RIGHT', ['swingBR'], 0.01541, 14, 0.5],
    ['fangs', 'FANGS', ['fangs'], 0.0131, 20, 0.5],
    ['feelers', 'FEELERS', ['feelers'], 0.0093, 18, 0.3],
  ],
  clips: tapes(),
  stage: [],
});

// ------------------------------------------------------------ the tapes
// A row is a valve, a character a step (a sixteenth note), x the valve open.
function tapes() {
  // One step of each set in 8: a set lifts, swings forward in the air and comes down; the other set, planted, is
  // drawn back under the body meanwhile and carries it forward.
  const A = {lift: 'xxx.....', swing: '.xxxx...'};
  const B = {lift: '....xxx.', swing: 'x....xxx'};
  const walk = (n, from = 0) => {
    const row = (p) => rep(from, '.') + rep(n - from, p);
    return {liftA: row(A.lift), liftB: row(B.lift), swingAL: row(A.swing), swingAR: row(A.swing), swingBL: row(B.swing), swingBR: row(B.swing)};
  };
  const all = (n) => rep(n, 'x');
  // The leap, from step k of a tape n long: down on its belly with every leg raised, the ram, legs spread in the
  // air, shut round what it has reached at the top, held there, then let go.
  const leap = (n, k) => ({
    liftA: on(n, [k, k + 11]),
    liftB: on(n, [k, k + 11]),
    kick: on(n, [k + 4, k + 8]),
    open: mix(on(n, [0, k + 11]), on(n, [k + 28, n])),
    fangs: on(n, [k + 3, k + 12]),
    feelers: on(n, [k + 4, k + 11]),
    eyes: all(n),
  });
  return {
    // it stands where it is: feelers, a fang, a foot tapped, its eyes coming and going
    idle: {
      name: 'IDLE', bpm: 120, loop: true,
      phases: [[0, 'WAITS'], [16, 'FEELS THE AIR'], [32, 'TAPS A FOOT'], [48, 'LISTENS']],
      rows: {
        open: all(64),
        feelers: on(64, [16, 17], [19, 20], [22, 23], [26, 28], [52, 53]),
        fangs: on(64, [24, 26], [56, 57]),
        liftA: on(64, [32, 33], [36, 37], [40, 41]),
        liftB: on(64, [50, 51]),
        eyes: mix(on(64, [0, 14], [16, 30], [32, 46], [48, 62])),
      },
    },
    roam: {
      name: 'ROAM', bpm: 333, loop: true,
      phases: [[0, 'SET A STEPS'], [4, 'SET B STEPS'], [8, 'SET A STEPS'], [12, 'SET B STEPS'], [16, 'SET A STEPS'], [20, 'SET B STEPS'], [24, 'SET A STEPS'], [28, 'SET B STEPS']],
      rows: {...walk(32), open: all(32), feelers: on(32, [6, 8], [22, 24]), eyes: all(32)},
    },
    run: {
      name: 'RUN', bpm: 500, loop: true,
      phases: [[0, 'SET A STEPS'], [4, 'SET B STEPS'], [8, 'SET A STEPS'], [12, 'SET B STEPS'], [16, 'SET A STEPS'], [20, 'SET B STEPS'], [24, 'SET A STEPS'], [28, 'SET B STEPS']],
      rows: {...walk(32), open: all(32), fangs: all(32), eyes: all(32)},
    },
    // in a swarm: as fast as its small cylinders can follow
    scuttle: {
      name: 'SCUTTLE', bpm: 900, loop: true,
      phases: [[0, 'SET A STEPS'], [4, 'SET B STEPS'], [8, 'SET A STEPS'], [12, 'SET B STEPS'], [16, 'SET A STEPS'], [20, 'SET B STEPS'], [24, 'SET A STEPS'], [28, 'SET B STEPS']],
      rows: {...walk(32), open: all(32), feelers: on(32, [0, 8], [16, 24]), eyes: all(32)},
    },
    // out of its egg: it lies clenched; its eyes come on, its legs open under it, it shakes each set out, and walks
    // In its egg it lies curled on the lift, which has brought it up to the rim (PERCH above the floor). The egg's
    // air wakes it: it unfolds, shakes its legs out, drops low and springs out over the petals to the floor.
    hatch: {
      name: 'HATCH', bpm: 333, loop: false, next: 'idle', perch: PERCH, leap: {hop: 0.4, along: 1.3},
      phases: [[0, 'LIES CURLED IN ITS EGG'], [8, 'WAKES'], [20, 'UNFOLDS'], [32, 'SHAKES ITS LEGS OUT'], [48, 'DROPS LOW'], [52, 'SPRINGS OUT'], [56, 'IN THE AIR'], [72, 'LANDS'], [76, 'WALKS OFF']],
      rows: {
        ...Object.fromEntries(Object.entries(walk(96, 80)).map(([k, r]) => [k, mix(r, k === 'liftA' ? on(96, [32, 34], [40, 42], [48, 59]) : k === 'liftB' ? on(96, [36, 38], [44, 46], [48, 59]) : '')])),
        eyes: on(96, [8, 10], [12, 96]),
        feelers: on(96, [10, 12], [14, 16], [24, 28], [52, 59]),
        open: on(96, [20, 96]),
        fangs: on(96, [28, 32], [51, 60]),
        kick: on(96, [52, 56]),
      },
    },
    // its air is gone: a last kick that only turns it over, and it lies on its back as its springs curl it up
    dead: {
      name: 'DEAD', bpm: 240, loop: false, leap: {hop: 0.16, tumble: Math.PI},
      phases: [[0, 'STAGGERS'], [10, 'KICKS OUT'], [14, 'TURNS OVER'], [22, 'TWITCHES'], [36, 'CURLS UP'], [44, 'LIES DEAD']],
      rows: {
        open: on(48, [0, 12], [24, 25], [29, 30], [34, 35]),
        liftA: on(48, [2, 4], [8, 10]),
        liftB: on(48, [5, 7]),
        kick: on(48, [10, 13]),
        fangs: on(48, [0, 3], [24, 26]),
        feelers: on(48, [4, 6], [28, 29], [38, 39]),
        eyes: on(48, [0, 9], [11, 13], [16, 17], [24, 25]),
      },
    },

    // The attack, from each of the behaviours it can come from: the leap at a face. It goes back to the behaviour.
    attackIdle: {
      name: 'ATTACK: THE LEAP', from: 'idle', bpm: 240, loop: false,
      phases: [[0, 'DROPS LOW'], [4, 'KICKS OFF'], [5, 'IN THE AIR, LEGS SPREAD'], [11, 'SHUTS ROUND THE FACE'], [14, 'HOLDS ON'], [28, 'LETS GO'], [36, 'LANDS']],
      rows: leap(44, 0),
    },
    attackRoam: {
      name: 'ATTACK: THE RUNNING LEAP', from: 'roam', bpm: 240, loop: false,
      phases: [[0, 'STEPS IN'], [6, 'DROPS LOW'], [10, 'KICKS OFF'], [11, 'IN THE AIR, LEGS SPREAD'], [17, 'SHUTS ROUND THE FACE'], [20, 'HOLDS ON'], [34, 'LETS GO'], [42, 'LANDS']],
      rows: (() => {
        const L = leap(50, 6);
        const W = walk(8);
        return {...L, ...Object.fromEntries(Object.entries(W).map(([k, r]) => [k, mix(L[k] ?? rep(50, '.'), r.slice(0, 6))]))};
      })(),
    },
    attackRun: {
      name: 'ATTACK: THE LEAP AT A RUN', from: 'run', bpm: 240, loop: false,
      phases: [[0, 'DROPS LOW'], [2, 'KICKS OFF'], [3, 'IN THE AIR, LEGS SPREAD'], [9, 'SHUTS ROUND THE FACE'], [12, 'HOLDS ON'], [22, 'LETS GO'], [30, 'LANDS']],
      rows: (() => {
        const L = leap(44, -2);
        return {...L, open: mix(on(44, [0, 9]), on(44, [22, 44])), fangs: on(44, [0, 10])};
      })(),
    },
  };
}
