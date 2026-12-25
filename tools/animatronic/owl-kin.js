// The owl usher's machine (machine.js makes it run): its cylinders, its joints, its short legs and its tapes. It is
// the one that watches: its head goes 49 degrees either way on a back-to-back pair, and a second cylinder under
// that takes it 140 degrees further, right round behind. It carries an usher's torch in its left wing.
import {CAST_STUD, IN, beats, gait, makeMachine, mix, on, rep, strides} from './machine.js';

export const OWL = makeMachine({
  stud: CAST_STUD,
  height: 5.5 * 0.28, // 5.5 studs, 1.54 m, to the top of its cap
  leg: {thigh: 0.15, shank: 0.17, ankle: 0.05},
  channels: [
    ['lids', 'EYELIDS', 0.4375, 0.5, 0.05],
    ['eyeL', 'EYES LEFT', 0.4375, 0.5, 0.06],
    ['eyeR', 'EYES RIGHT', 0.4375, 0.5, 0.06],
    ['tufts', 'EAR TUFTS', 0.4375, 1, 0.09],
    ['beak', 'BEAK', 0.4375, 0.5, 0.05],
    ['headL', 'HEAD LEFT', 1.0625, 1.5, 0.24],
    ['headR', 'HEAD RIGHT', 1.0625, 1.5, 0.24],
    ['back', 'LOOKS BEHIND', 1.0625, 2, 0.5, 0.4],
    ['nod', 'HEAD NOD', 1.0625, 1, 0.16],
    ['tilt', 'HEAD TILT', 0.75, 1, 0.2],
    ['wingL', 'TORCH ARM', 0.75, 1.5, 0.2],
    ['torch', 'TORCH', 0.4375, 1, 0.1],
    ['wingR', 'WING RIGHT', 0.75, 1.5, 0.16],
    ['bodyL', 'BODY LEFT', 1.5, 2, 0.45],
    ['bodyR', 'BODY RIGHT', 1.5, 2, 0.45],
    ['lean', 'LEAN', 1.5, 2, 0.5],
    ['hipL', 'HIP LEFT', 1.0625, 1.5, 0.2],
    ['kneeL', 'KNEE LEFT', 0.75, 1, 0.14],
    ['hipR', 'HIP RIGHT', 1.0625, 1.5, 0.2],
    ['kneeR', 'KNEE RIGHT', 0.75, 1, 0.14],
  ],
  joints: [
    ['lids', 'EYELIDS', ['lids'], 0.009, 20, 0.6],
    ['eyes', 'EYES', ['eyeL', 'eyeR'], 0.03, 18, 0.5],
    ['tufts', 'EAR TUFTS', ['tufts'], 0.03, 9, 0.2],
    ['beak', 'BEAK', ['beak'], 0.03, 16, 0.4],
    ['head', 'HEAD TURN', ['headL', 'headR'], 2 * IN, 5, 0.25],
    ['back', 'LOOKS BEHIND', ['back'], 0.027, 4, 0.3],
    ['nod', 'HEAD NOD', ['nod'], 0.075, 6, 0.25],
    ['tilt', 'HEAD TILT', ['tilt'], 0.045, 6, 0.25],
    ['wingL', 'TORCH ARM', ['wingL'], 0.045, 6, 0.22],
    ['torch', 'TORCH', ['torch'], 0.03, 10, 0.3],
    ['wingR', 'WING RIGHT', ['wingR'], 0.045, 7, 0.2],
    ['body', 'BODY TURN', ['bodyL', 'bodyR'], 4 * IN, 3.2, 0.2],
    ['lean', 'LEAN', ['lean'], 0.24, 3, 0.22],
    // a hip swings its thigh forward 30 degrees; a knee folds its shank back 50
    ['hipL', 'HIP LEFT', ['hipL'], 0.0736, 5, 0.32],
    ['kneeL', 'KNEE LEFT', ['kneeL'], 0.03, 7, 0.32],
    ['hipR', 'HIP RIGHT', ['hipR'], 0.0736, 5, 0.32],
    ['kneeR', 'KNEE RIGHT', ['kneeR'], 0.03, 7, 0.32],
  ],
  clips: tapes(),
});

// ------------------------------------------------------------ the tapes
// A row is a valve, a character a step (a sixteenth note), x the valve open: on(steps, [from, to), ...).
function tapes() {
  const S = 128; // the show and after hours are as long as the dodo's: 8 bars at 96, so the cast keeps time
  return {
    // the usher's turn: it welcomes each side of the house, shows the way with its torch, hoots along, and bows
    show: {
      name: 'SHOW', bpm: 96, loop: true,
      phases: [[0, 'WELCOMES THEM'], [32, 'SHOWS THE WAY'], [64, 'HOOTS ALONG'], [96, 'TAKES A BOW'], [118, 'LOOKS BEHIND']],
      rows: {
        headL: on(S, [0, 12], [64, 72], [80, 88]),
        headR: on(S, [16, 28], [72, 80], [88, 96]),
        bodyL: on(S, [0, 12]),
        bodyR: on(S, [16, 28], [32, 44]),
        eyeL: on(S, [2, 10], [66, 70]),
        eyeR: on(S, [18, 26], [74, 78]),
        wingR: on(S, [32, 44], [48, 60]),
        wingL: on(S, [36, 60], [100, 104]),
        torch: on(S, [40, 44], [48, 52], [56, 60]),
        tilt: on(S, [44, 48], [56, 62]),
        beak: mix(on(S, [4, 6], [8, 10], [20, 22], [24, 26]), beats(S, 64, 96, 4, 2)),
        nod: beats(S, 66, 96, 8, 3),
        tufts: mix(on(S, [32, 36], [120, 124]), beats(S, 64, 96, 8, 4)),
        lids: mix(beats(S, 14, 128, 32, 1), on(S, [106, 114])),
        lean: on(S, [98, 114]),
        back: on(S, [118, 125]),
      },
    },
    // the house is dark: it stands and watches, and now and then its head goes right round
    after: {
      name: 'AFTER HOURS', bpm: 96, loop: true,
      phases: [[0, 'WATCHES'], [40, 'LOOKS BEHIND'], [72, 'LISTENS'], [100, 'WATCHES']],
      rows: {
        lids: on(S, [0, 3], [60, 64], [96, 100]),
        headL: on(S, [8, 24], [48, 60]),
        headR: on(S, [104, 120]),
        back: on(S, [40, 68]),
        eyeL: on(S, [12, 20]),
        eyeR: on(S, [108, 116]),
        tilt: on(S, [72, 96]),
        tufts: on(S, [72, 76], [80, 84]),
        wingL: on(S, [76, 100]),
        torch: on(S, [80, 96]),
        beak: on(S, [64, 66]),
      },
    },
    // it heard something: torch up, it looks left, right and behind, and listens
    search: {
      name: 'SEARCH', bpm: 96, loop: true,
      phases: [[0, 'LOOKS LEFT'], [16, 'LOOKS RIGHT'], [32, 'LOOKS BEHIND'], [52, 'LISTENS']],
      rows: {
        wingL: on(64, [0, 50]),
        torch: on(64, [4, 14], [20, 30], [36, 46]),
        headL: on(64, [2, 14], [36, 46]),
        headR: on(64, [18, 30]),
        back: on(64, [32, 48]),
        bodyL: on(64, [4, 14]),
        bodyR: on(64, [20, 30]),
        eyeL: on(64, [0, 8]),
        eyeR: on(64, [16, 24]),
        tilt: on(64, [52, 62]),
        tufts: on(64, [52, 60]),
        lids: on(64, [15, 16], [31, 32], [50, 51]),
      },
    },
    // a waddle on short legs, its torch held out, its head going from side to side
    roam: {
      name: 'ROAM', bpm: 120, loop: true,
      phases: strides(8, 'LEFT FOOT', 'RIGHT FOOT'),
      rows: {
        ...gait(4),
        wingL: on(48, [0, 48]),
        torch: on(48, [12, 22], [36, 46]),
        headL: on(48, [0, 10]),
        headR: on(48, [24, 34]),
        lids: on(48, [23, 24]),
      },
    },
    // a patter: wings out, tufts up, leaning into it, its beak going
    run: {
      name: 'RUN', bpm: 184, loop: true,
      phases: strides(4, 'LEFT FOOT', 'RIGHT FOOT'),
      rows: {
        ...gait(2),
        wingL: on(24, [0, 24]),
        wingR: on(24, [0, 24]),
        torch: on(24, [0, 24]),
        tufts: on(24, [0, 24]),
        lean: on(24, [0, 24]),
        beak: rep(24, 'xx....'),
      },
    },
    // hit hard: its head hangs with its eyes shut, and something in its neck keeps trying
    stunned: {
      name: 'STUNNED', bpm: 96, loop: true,
      phases: [[0, 'HANGS ITS HEAD'], [16, 'TWITCHES']],
      rows: {
        nod: on(32, [0, 30]),
        lids: on(32, [0, 18], [20, 32]),
        tilt: on(32, [16, 19], [24, 26]),
        back: on(32, [20, 22]),
        wingR: on(32, [8, 9], [26, 27]),
        beak: on(32, [17, 18]),
      },
    },

    // The attacks, one to a behaviour: each plays once from what that behaviour was doing, then goes back to it.
    // From the show: the torch comes up into their eyes, and it pecks from behind the light
    attackShow: {
      name: 'ATTACK: THE TORCH', from: 'show', bpm: 120, loop: false,
      phases: [[0, 'RAISES ITS TORCH'], [10, 'DAZZLES'], [16, 'PECKS'], [24, 'LOWERS IT']],
      rows: {
        wingL: on(28, [0, 24]),
        torch: on(28, [4, 22]),
        lids: on(28, [8, 10]),
        lean: on(28, [10, 24]),
        tufts: on(28, [10, 24]),
        nod: beats(28, 16, 24, 2, 1),
        beak: beats(28, 17, 24, 2, 1),
      },
    },
    // From after hours: its body turns away and its head stays on them; then the head comes round, screeching
    attackAfter: {
      name: 'ATTACK: THE HEAD COMES ROUND', from: 'after', bpm: 126, loop: false,
      phases: [[0, 'LOOKS BEHIND'], [12, 'COMES ROUND'], [14, 'SCREECHES'], [26, 'SETTLES']],
      rows: {
        back: on(32, [0, 12]),
        headL: on(32, [2, 12]),
        bodyR: on(32, [0, 12]),
        beak: on(32, [12, 24]),
        tufts: on(32, [12, 26]),
        wingL: on(32, [12, 22]),
        wingR: on(32, [12, 22]),
        lean: on(32, [12, 26]),
        nod: beats(32, 14, 24, 2, 1),
      },
    },
    // From a search: its head tilts over, its eyes go from side to side, it leans in behind the torch and pecks
    attackSearch: {
      name: 'ATTACK: THE STARE', from: 'search', bpm: 108, loop: false,
      phases: [[0, 'TILTS ITS HEAD'], [10, 'LEANS IN'], [18, 'PECKS'], [28, 'STRAIGHTENS']],
      rows: {
        tilt: on(32, [0, 18]),
        wingL: on(32, [0, 28]),
        torch: on(32, [2, 28]),
        eyeL: on(32, [4, 7]),
        eyeR: on(32, [7, 10]),
        lean: on(32, [10, 28]),
        tufts: on(32, [18, 28]),
        nod: on(32, [18, 20], [22, 24], [26, 27]),
        beak: on(32, [19, 21], [23, 25]),
      },
    },
    // From a roam: it stands on one leg, draws the other up and kicks its talons out, twice
    attackRoam: {
      name: 'ATTACK: TALONS', from: 'roam', bpm: 132, loop: false,
      phases: [[0, 'LIFTS A FOOT'], [6, 'KICKS'], [10, 'LIFTS A FOOT'], [16, 'KICKS'], [20, 'STANDS']],
      rows: {
        kneeL: on(24, [0, 6], [10, 16]),
        hipL: on(24, [2, 9], [12, 19]),
        wingL: on(24, [0, 20]),
        wingR: on(24, [0, 20]),
        tufts: on(24, [0, 20]),
        beak: on(24, [6, 8], [16, 18]),
      },
    },
    // From a run: wings out, it drops on both legs and comes up and over them, biting and shaking
    attackRun: {
      name: 'ATTACK: SWOOP', from: 'run', bpm: 138, loop: false,
      phases: [[0, 'SPREADS ITS WINGS'], [2, 'CROUCHES'], [8, 'SWOOPS'], [20, 'FOLDS THEM']],
      rows: {
        wingL: on(28, [0, 20]),
        wingR: on(28, [0, 20]),
        tufts: on(28, [0, 22]),
        kneeL: on(28, [2, 8]),
        kneeR: on(28, [2, 8]),
        lean: on(28, [8, 22]),
        nod: on(28, [8, 20]),
        beak: on(28, [8, 12], [14, 16], [18, 20]),
        bodyL: on(28, [8, 14]),
        bodyR: on(28, [14, 20]),
      },
    },
    // From stunned: its eyes come open and everything goes at once, stamping, its head half way round
    attackStunned: {
      name: 'ATTACK: SCREECH', from: 'stunned', bpm: 160, loop: false,
      phases: [[0, 'ITS EYES OPEN'], [4, 'SCREECHES'], [26, 'DROPS']],
      rows: {
        beak: on(32, [4, 26]),
        lean: on(32, [4, 26]),
        tufts: beats(32, 4, 26, 4, 2),
        wingL: beats(32, 4, 26, 4, 2),
        wingR: beats(32, 6, 26, 4, 2),
        torch: beats(32, 4, 26, 2, 1),
        headL: beats(32, 4, 26, 8, 3),
        headR: beats(32, 8, 26, 8, 3),
        back: on(32, [12, 16]),
        tilt: beats(32, 5, 26, 6, 3),
        kneeL: on(32, [6, 9], [20, 23]),
        kneeR: on(32, [13, 16]),
      },
    },
  };
}
