// The maestro's machine (machine.js makes it run): its cylinders, its joints, its long legs and its tapes. A tall thin
// bandleader in tails: a shoulder and an elbow to each arm, a wrist that flicks the baton, brows that go up, and a
// bow twice as deep as the others'. It is the one that covers ground.
import {CAST_STUD, IN, beats, gait, makeMachine, mix, on, rep, strides} from './machine.js';

export const MAESTRO = makeMachine({
  stud: CAST_STUD,
  height: 8 * 0.28, // 8 studs, 2.24 m, to the top of his hair
  leg: {thigh: 0.45, shank: 0.49, ankle: 0.07},
  channels: [
    ['jaw', 'JAW', 0.75, 0.5, 0.06],
    ['lids', 'EYELIDS', 0.4375, 0.5, 0.05],
    ['eyeL', 'EYES LEFT', 0.4375, 0.5, 0.06],
    ['eyeR', 'EYES RIGHT', 0.4375, 0.5, 0.06],
    ['brows', 'BROWS', 0.4375, 0.5, 0.06],
    ['headL', 'HEAD LEFT', 0.75, 1, 0.2],
    ['headR', 'HEAD RIGHT', 0.75, 1, 0.2],
    ['nod', 'HEAD NOD', 1.0625, 1, 0.16],
    ['armL', 'ARM LEFT', 1.0625, 1.5, 0.22],
    ['elbowL', 'ELBOW LEFT', 0.75, 1, 0.14],
    ['armR', 'BATON ARM', 1.0625, 1.5, 0.22],
    ['elbowR', 'BATON ELBOW', 0.75, 1, 0.14],
    ['baton', 'BATON', 0.4375, 0.5, 0.05],
    ['bodyL', 'BODY LEFT', 1.5, 1, 0.4],
    ['bodyR', 'BODY RIGHT', 1.5, 1, 0.4],
    ['lean', 'BOW', 1.5, 2, 0.5],
    ['hipL', 'HIP LEFT', 2, 2, 0.3],
    ['kneeL', 'KNEE LEFT', 1.5, 1.5, 0.22],
    ['hipR', 'HIP RIGHT', 2, 2, 0.3],
    ['kneeR', 'KNEE RIGHT', 1.5, 1.5, 0.22],
  ],
  joints: [
    ['jaw', 'JAW', ['jaw'], 0.04, 14, 0.35],
    ['lids', 'EYELIDS', ['lids'], 0.009, 20, 0.6],
    ['eyes', 'EYES', ['eyeL', 'eyeR'], 0.03, 18, 0.5],
    ['brows', 'BROWS', ['brows'], 0.02, 16, 0.4],
    ['head', 'HEAD TURN', ['headL', 'headR'], 2 * IN, 5, 0.22],
    ['nod', 'HEAD NOD', ['nod'], 0.075, 6, 0.25],
    // a shoulder lifts its arm forward 70 degrees, an elbow bends 70 more, the wrist flicks the baton 50
    ['armL', 'ARM LEFT', ['armL'], 0.0332, 5, 0.25],
    ['elbowL', 'ELBOW LEFT', ['elbowL'], 0.022, 7, 0.25],
    ['armR', 'BATON ARM', ['armR'], 0.0332, 5, 0.25],
    ['elbowR', 'BATON ELBOW', ['elbowR'], 0.022, 7, 0.25],
    ['baton', 'BATON', ['baton'], 0.015, 12, 0.3],
    ['body', 'BODY TURN', ['bodyL', 'bodyR'], 2 * IN, 3.2, 0.2],
    ['lean', 'BOW', ['lean'], 0.117, 2.6, 0.24],
    // a hip swings its thigh forward 30 degrees; a knee folds its shank back 50
    ['hipL', 'HIP LEFT', ['hipL'], 0.098, 3.6, 0.32],
    ['kneeL', 'KNEE LEFT', ['kneeL'], 0.045, 5, 0.32],
    ['hipR', 'HIP RIGHT', ['hipR'], 0.098, 3.6, 0.32],
    ['kneeR', 'KNEE RIGHT', ['kneeR'], 0.045, 5, 0.32],
  ],
  clips: tapes(),
});

// ------------------------------------------------------------ the tapes
// A row is a valve, a character a step (a sixteenth note), x the valve open: on(steps, [from, to), ...).
function tapes() {
  const S = 128; // the show and after hours are as long as the dodo's: 8 bars at 96, so the cast keeps time
  return {
    // he taps for quiet, conducts, brings in one side and then the other, drives the finale, and bows
    show: {
      name: 'SHOW', bpm: 96, loop: true,
      phases: [[0, 'TAPS FOR QUIET'], [16, 'CONDUCTS'], [32, 'BRINGS THEM IN'], [64, 'BOTH HANDS'], [96, 'THE FINALE'], [114, 'TAKES A BOW']],
      rows: {
        armR: on(S, [0, 112]),
        elbowR: mix(on(S, [0, 14]), beats(S, 16, 112, 4, 2)),
        baton: mix(beats(S, 2, 14, 4, 1), beats(S, 16, 112, 4, 1)),
        armL: on(S, [32, 48], [64, 108]),
        elbowL: mix(on(S, [36, 44]), beats(S, 64, 96, 8, 4), on(S, [96, 108])),
        headL: on(S, [32, 46], [64, 72]),
        headR: on(S, [48, 60], [80, 88]),
        bodyL: on(S, [32, 46]),
        bodyR: on(S, [48, 60]),
        eyeL: on(S, [34, 44]),
        eyeR: on(S, [50, 58]),
        nod: mix(beats(S, 16, 32, 8, 2), beats(S, 96, 112, 4, 2)),
        jaw: on(S, [60, 63], [108, 112]),
        brows: on(S, [32, 36], [60, 66], [96, 112]),
        lids: mix(beats(S, 10, 128, 32, 1), on(S, [116, 122])),
        lean: on(S, [114, 124]),
      },
    },
    // nobody is playing: he stands with his head down, taps time, listens, and conducts the empty stage
    after: {
      name: 'AFTER HOURS', bpm: 96, loop: true,
      phases: [[0, 'STANDS'], [24, 'TAPS TIME'], [56, 'LISTENS'], [88, 'CONDUCTS NOBODY']],
      rows: {
        nod: on(S, [8, 22]),
        lids: on(S, [0, 4], [52, 56], [100, 104]),
        baton: mix(beats(S, 24, 48, 4, 1), beats(S, 88, 120, 8, 1)),
        headL: on(S, [56, 70]),
        headR: on(S, [72, 84]),
        eyeL: on(S, [58, 66]),
        eyeR: on(S, [74, 82]),
        brows: on(S, [56, 60]),
        armR: on(S, [86, 122]),
        elbowR: on(S, [88, 120]),
        jaw: on(S, [120, 124]),
      },
    },
    // a hand goes up for silence; he listens to one side, then the other, and points
    search: {
      name: 'SEARCH', bpm: 96, loop: true,
      phases: [[0, 'RAISES A HAND'], [8, 'LISTENS LEFT'], [24, 'LISTENS RIGHT'], [40, 'POINTS'], [56, 'LOWERS IT']],
      rows: {
        armL: on(64, [0, 56]),
        elbowL: on(64, [2, 40]),
        headL: on(64, [8, 20]),
        headR: on(64, [24, 36]),
        bodyL: on(64, [10, 20]),
        bodyR: on(64, [26, 36]),
        eyeL: on(64, [8, 16]),
        eyeR: on(64, [24, 32]),
        brows: on(64, [8, 12], [24, 28], [40, 56]),
        armR: on(64, [40, 56]),
        baton: on(64, [42, 54]),
        jaw: on(64, [40, 42]),
        lids: on(64, [21, 22], [37, 38]),
      },
    },
    // long strides in strict time: the baton taps every beat as he goes
    roam: {
      name: 'ROAM', bpm: 88, loop: true,
      phases: strides(8, 'LEFT FOOT', 'RIGHT FOOT'),
      rows: {
        ...gait(4),
        elbowR: on(48, [0, 48]),
        baton: rep(48, 'x...'),
        headL: on(48, [0, 10]),
        headR: on(48, [24, 34]),
        lids: on(48, [23, 24]),
      },
    },
    // bent forward from the waist, arms pumping, his mouth open
    run: {
      name: 'RUN', bpm: 126, loop: true,
      phases: strides(4, 'LEFT FOOT', 'RIGHT FOOT'),
      rows: {
        ...gait(2),
        lean: on(24, [0, 24]),
        armL: on(24, [0, 24]),
        armR: on(24, [0, 24]),
        elbowR: rep(24, 'xxx...'),
        elbowL: rep(24, '...xxx'),
        jaw: on(24, [0, 24]),
        brows: on(24, [0, 24]),
      },
    },
    // hit hard: he sags from the waist with his jaw hanging, and the baton still taps
    stunned: {
      name: 'STUNNED', bpm: 96, loop: true,
      phases: [[0, 'SAGS'], [16, 'KEEPS TIME']],
      rows: {
        lean: on(32, [0, 32]),
        nod: on(32, [0, 32]),
        jaw: on(32, [0, 32]),
        lids: on(32, [0, 20], [22, 32]),
        baton: beats(32, 16, 32, 4, 1),
        elbowR: on(32, [18, 19], [26, 27]),
      },
    },

    // The attacks, one to a behaviour: each plays once from what that behaviour was doing, then goes back to it.
    // From the show: both hands go up for the downbeat, he holds it, and the baton comes down on them
    attackShow: {
      name: 'ATTACK: THE DOWNBEAT', from: 'show', bpm: 132, loop: false,
      phases: [[0, 'RAISES HIS BATON'], [10, 'HOLDS'], [14, 'BRINGS IT DOWN'], [22, 'STRAIGHTENS']],
      rows: {
        armR: on(28, [0, 22]),
        elbowR: on(28, [0, 14]),
        baton: on(28, [0, 14]),
        armL: on(28, [0, 14]),
        elbowL: on(28, [0, 14]),
        brows: on(28, [0, 22]),
        lean: on(28, [14, 22]),
        nod: on(28, [14, 22]),
        jaw: on(28, [14, 20]),
      },
    },
    // From after hours: he throws up his arms for the loudest bar there is and beats it down on them, turning
    attackAfter: {
      name: 'ATTACK: FORTISSIMO', from: 'after', bpm: 120, loop: false,
      phases: [[0, 'THROWS UP HIS ARMS'], [4, 'BEATS THEM DOWN'], [28, 'LOWERS THEM']],
      rows: {
        armL: on(32, [0, 28]),
        armR: on(32, [0, 28]),
        elbowL: mix(on(32, [0, 4]), beats(32, 7, 28, 6, 3)),
        elbowR: mix(on(32, [0, 4]), beats(32, 4, 28, 6, 3)),
        baton: beats(32, 4, 28, 6, 3),
        jaw: on(32, [2, 26]),
        brows: on(32, [0, 28]),
        lean: on(32, [4, 26]),
        bodyL: beats(32, 6, 26, 12, 6),
        bodyR: beats(32, 12, 26, 12, 6),
      },
    },
    // From a search: he has them. The baton comes up and points, and he jabs with it, a foot forward
    attackSearch: {
      name: 'ATTACK: THE CUE', from: 'search', bpm: 108, loop: false,
      phases: [[0, 'FINDS THEM'], [4, 'POINTS'], [12, 'JABS'], [24, 'LOWERS IT']],
      rows: {
        eyeL: on(28, [0, 4]),
        armR: on(28, [2, 24]),
        brows: on(28, [2, 24]),
        baton: mix(on(28, [4, 12]), beats(28, 12, 24, 3, 2)),
        hipL: on(28, [10, 24]),
        lean: beats(28, 12, 24, 6, 3),
        jaw: beats(28, 13, 24, 6, 2),
      },
    },
    // From a roam: a fencer's lunge with the baton: he draws his elbow back, steps and thrusts, twice
    attackRoam: {
      name: 'ATTACK: THE LUNGE', from: 'roam', bpm: 126, loop: false,
      phases: [[0, 'DRAWS BACK'], [6, 'LUNGES'], [12, 'DRAWS BACK'], [14, 'LUNGES'], [20, 'RECOVERS']],
      rows: {
        elbowR: on(24, [0, 6], [12, 14]),
        baton: on(24, [0, 6]),
        armR: on(24, [2, 20]),
        hipL: on(24, [4, 20]),
        lean: on(24, [6, 12], [14, 20]),
        nod: on(24, [6, 20]),
        jaw: on(24, [6, 10], [14, 18]),
        brows: on(24, [0, 20]),
      },
    },
    // From a run: he drops, comes up with both arms over his head, and brings them down on them, twice
    attackRun: {
      name: 'ATTACK: THE CRESCENDO', from: 'run', bpm: 116, loop: false,
      phases: [[0, 'CROUCHES'], [6, 'RISES'], [10, 'COMES DOWN ON THEM'], [14, 'RISES'], [18, 'COMES DOWN ON THEM'], [28, 'STRAIGHTENS']],
      rows: {
        kneeL: on(32, [0, 6]),
        kneeR: on(32, [0, 6]),
        armL: on(32, [4, 28]),
        armR: on(32, [4, 28]),
        elbowL: on(32, [4, 10], [14, 18]),
        elbowR: on(32, [4, 10], [14, 18]),
        baton: on(32, [4, 10], [14, 18]),
        brows: on(32, [4, 28]),
        lean: on(32, [10, 14], [18, 26]),
        nod: on(32, [10, 26]),
        jaw: on(32, [10, 14], [18, 24]),
      },
    },
    // From stunned: he snaps upright and beats strict time on whoever is nearest, nothing held back
    attackStunned: {
      name: 'ATTACK: DA CAPO', from: 'stunned', bpm: 168, loop: false,
      phases: [[0, 'SNAPS UPRIGHT'], [4, 'BEATS TIME ON THEM'], [28, 'SAGS']],
      rows: {
        brows: on(32, [0, 28]),
        armL: on(32, [2, 28]),
        armR: on(32, [2, 28]),
        elbowR: beats(32, 4, 28, 4, 2),
        elbowL: beats(32, 6, 28, 4, 2),
        baton: beats(32, 4, 28, 2, 1),
        jaw: beats(32, 4, 28, 4, 2),
        nod: beats(32, 5, 28, 4, 2),
        lids: beats(32, 4, 28, 6, 1),
        headL: beats(32, 4, 28, 8, 4),
        headR: beats(32, 8, 28, 8, 4),
        bodyL: beats(32, 4, 28, 16, 8),
        bodyR: beats(32, 12, 28, 16, 8),
        kneeL: on(32, [8, 11], [22, 25]),
        kneeR: on(32, [15, 18]),
      },
    },
  };
}
