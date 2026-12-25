// The Hatchery's egg: its machine (../machine.js makes it run), with no drawing in it. A riveted pod a little over a
// player's waist high, bolted to the floor, the size of the game's egg (EggModel.lua): a foot 2.3 studs across, a
// body 2 wide, 3 studs to its tip. Its top is four petals, each on a cylinder; inside, a lift holds a brood of three
// spiders (spider-kin.js) curled on its deck, a lamp glows through the seams between its staves, and a small
// cylinder in its foot makes it shiver. An air coupler to each spider wakes it: the egg has the air, a spider only
// what its receiver holds.
import {STUD, makeMachine, mix, on, rep} from '../machine.js';
import {PERCH} from './spider-kin.js';

const RAD = Math.PI / 180;
const IN = 0.0254;
export const EGG = {
  foot: 2.3 * STUD, // across its foot
  base: 0.7 * STUD, // its foot's height: the body stands on this
  r: 1 * STUD, // its body's radius at its widest
  half: 1.2 * STUD, // from its widest to its tip
  mid: 1.8 * STUD, // how high its widest is
  rim: 2.1 * STUD, // how high the petals hinge
  top: 3 * STUD,
  swing: 90, // degrees a petal opens
  stroke: 3.5 * IN, // the lift's
  brood: [60, 180, 300], // the way each spider faces, from the egg's front (degrees, to its left)
  cups: [60, 180, 300, 0, 120, 240], // the air couplers on the deck: one a spider, and three more for a brood of small ones (burst)
  ring: 0.17, // a spider's middle from the egg's
  deckR: 0.225,
  petals: [0, 90, 180, 270], // where each petal hinges
};
/** its body's radius at height y (an ellipsoid) */
export const radiusAt = (y) => EGG.r * Math.sqrt(Math.max(0, 1 - ((y - EGG.mid) / EGG.half) ** 2));
export const RIM_R = radiusAt(EGG.rim);
export const DECK = PERCH - EGG.stroke; // the deck's height with the lift down: up, it is where a spider wakes
/** how far a petal's tip is from the egg's middle, and how high, with the petal turned a (radians) from shut */
export const tipAt = (a) => {
  const [x, y] = [-RIM_R, EGG.top - EGG.rim]; // from its hinge, shut: in and up
  return [RIM_R + x * Math.cos(a) + y * Math.sin(a), EGG.rim - x * Math.sin(a) + y * Math.cos(a)];
};

export const EGGK = makeMachine({
  height: EGG.top,
  channels: [
    ['petal1', 'PETAL 1', 0.75, 2, 0.55, 0.7],
    ['petal2', 'PETAL 2', 0.75, 2, 0.55, 0.7],
    ['petal3', 'PETAL 3', 0.75, 2, 0.55, 0.7],
    ['petal4', 'PETAL 4', 0.75, 2, 0.55, 0.7],
    ['lift', 'LIFT', 0.75, 3.5, 0.9, 1.3],
    ['rock', 'SHIVER', 0.4375, 0.25, 0.05, 0.07],
    ['air1', 'AIR TO SPIDER 1', 0, 0, 0.05],
    ['air2', 'AIR TO SPIDER 2', 0, 0, 0.05],
    ['air3', 'AIR TO SPIDER 3', 0, 0, 0.05],
    ['air4', 'AIR TO SPIDER 4', 0, 0, 0.05],
    ['air5', 'AIR TO SPIDER 5', 0, 0, 0.05],
    ['air6', 'AIR TO SPIDER 6', 0, 0, 0.05],
    ['lamp', 'LAMP', 0, 0, 0.45, 0.7],
  ],
  joints: [
    // 2 asin(stroke / 2 arm): 90 degrees to open a petal, 4 to tip the body on its foot
    ['petal1', 'PETAL 1', ['petal1'], 0.03592, 5, 0.35],
    ['petal2', 'PETAL 2', ['petal2'], 0.03592, 5, 0.35],
    ['petal3', 'PETAL 3', ['petal3'], 0.03592, 5, 0.35],
    ['petal4', 'PETAL 4', ['petal4'], 0.03592, 5, 0.35],
    ['rock', 'SHIVER', ['rock'], 0.09, 7, 0.12],
  ],
  clips: tapes(),
  stage: [],
});

/** when each spider's air first comes on in a tape (s from its start), by brood place; none: never */
export const wakes = (id) => {
  const C = EGGK.CLIPS[id];
  return EGG.cups.map((_a, k) => {
    const row = EGGK.CH.findIndex((c) => c.id === `air${k + 1}`);
    const at = C.bits[row].findIndex((b) => b);
    return at < 0 ? Infinity : at * C.stepS;
  });
};

// ------------------------------------------------------------ the tapes
// A row is a valve, a character a step (a sixteenth note), x the valve open.
function tapes() {
  const all = (n) => rep(n, 'x');
  const petals = (n, f) => Object.fromEntries([1, 2, 3, 4].map((k) => [`petal${k}`, f(k)]));
  return {
    // shut: its lamp comes and goes like breathing, and now and then it shivers
    sealed: {
      name: 'SEALED', bpm: 120, loop: true,
      phases: [[0, 'BREATHES IN'], [8, 'BREATHES OUT'], [16, 'BREATHES IN'], [22, 'SHIVERS'], [24, 'BREATHES OUT']],
      rows: {lamp: rep(32, 'xxxxxx..........'), rock: on(32, [22, 23])},
    },
    // someone has come near: a shiver, and the petals let go one after another
    open: {
      name: 'OPEN', bpm: 120, loop: false, next: 'gapes',
      phases: [[0, 'SHIVERS'], [2, 'FIRST PETAL'], [7, 'SECOND PETAL'], [12, 'THIRD PETAL'], [17, 'FOURTH PETAL'], [24, 'STANDS OPEN']],
      rows: {...petals(28, (k) => on(28, [5 * k - 3, 28])), lamp: all(28), rock: on(28, [0, 1])},
    },
    // open and waiting: the brood lies curled on the deck under the rim
    gapes: {
      name: 'GAPES', bpm: 120, loop: true,
      phases: [[0, 'WAITS, OPEN'], [20, 'A PETAL FLINCHES'], [24, 'WAITS, OPEN']],
      rows: {...petals(32, (k) => (k === 2 ? on(32, [0, 20], [21, 32]) : all(32))), lamp: rep(32, 'xxxxxxxxxxxx....')},
    },
    // the lift brings the deck up to the rim, and the air wakes the spiders one at a time: each unfolds and springs out
    hatch: {
      name: 'HATCH', bpm: 120, loop: false, next: 'empty', after: 'gapes',
      phases: [[0, 'THE LIFT COMES UP'], [12, 'WAKES THE FIRST'], [34, 'WAKES THE SECOND'], [56, 'WAKES THE THIRD'], [82, 'THE LIFT GOES DOWN']],
      rows: {...petals(96, () => all(96)), lift: on(96, [2, 82]), air1: on(96, [12, 15]), air2: on(96, [34, 37]), air3: on(96, [56, 59]), lamp: mix(rep(96, 'x.'), on(96, [82, 96])), rock: on(96, [30, 31], [52, 53], [74, 75])},
    },
    // all at once, as the game plays it: it shivers hard, its petals fly open, the lift comes up and a puff of air
    // from each coupler in turn throws the brood out over the rim
    burst: {
      name: 'BURST', bpm: 240, loop: false, next: 'empty',
      phases: [[0, 'SHIVERS'], [6, 'ITS PETALS FLY OPEN'], [19, 'THROWS OUT ITS BROOD'], [40, 'THE LIFT GOES DOWN']],
      rows: {
        ...petals(64, (k) => on(64, [5 + k, 64])), lift: on(64, [4, 40]), rock: on(64, [0, 1], [2, 3], [4, 5], [10, 11], [20, 21], [26, 27], [32, 33]),
        ...Object.fromEntries([1, 2, 3, 4, 5, 6].map((k) => [`air${k}`, on(64, [16 + 3 * k, 18 + 3 * k])])),
        lamp: mix(rep(64, 'x.').slice(0, 40) + rep(24, '.'), on(64, [6, 40])),
      },
    },
    // its brood is out: it stands open, its lamp low
    empty: {
      name: 'EMPTY', bpm: 120, loop: true,
      phases: [[0, 'STANDS EMPTY']],
      rows: {...petals(32, () => all(32)), lamp: rep(32, 'x...............')},
    },
    // nobody near: the petals come shut, the last to open first
    close: {
      name: 'CLOSE', bpm: 120, loop: false, next: 'sealed', after: 'gapes',
      phases: [[0, 'FOURTH PETAL'], [5, 'THIRD PETAL'], [10, 'SECOND PETAL'], [15, 'FIRST PETAL'], [22, 'SEALED']],
      rows: {...petals(28, (k) => on(28, [0, 5 * (4 - k)])), lamp: on(28, [0, 6], [14, 20])},
    },
  };
}
