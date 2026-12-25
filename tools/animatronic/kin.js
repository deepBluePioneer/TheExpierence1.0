// The dodo's machine (machine.js makes it run): its cylinders, its joints, its legs and its tapes. Nothing is drawn
// here. The other figures of the cast are owl-kin.js and maestro-kin.js.
import {BEAT, IN, PUMP, X, _, bars, gait, makeMachine, strides} from './machine.js';

export const DODO = makeMachine({
  height: 7 * 0.28, // 7 studs, 1.96 m: the figure from the floor to its crest
  // The legs: thigh and shank (m), the ankle's height over the sole. Together they are the hip's height standing.
  leg: {thigh: 0.26, shank: 0.3, ankle: 0.06},
  // The cylinders, one to a tape row: bore and stroke in inches (stock sizes), seconds to travel out and back.
  channels: [
    ['jaw', 'JAW', 0.75, 1, 0.07, 0.06],
    ['lids', 'EYELIDS', 0.4375, 0.5, 0.05],
    ['eyeL', 'EYES LEFT', 0.4375, 0.5, 0.06],
    ['eyeR', 'EYES RIGHT', 0.4375, 0.5, 0.06],
    ['crest', 'CREST', 0.4375, 1, 0.1],
    ['headL', 'HEAD LEFT', 1.0625, 1.5, 0.22],
    ['headR', 'HEAD RIGHT', 1.0625, 1.5, 0.22],
    ['nod', 'HEAD NOD', 1.0625, 1, 0.16],
    ['tilt', 'HEAD TILT', 0.75, 1, 0.18],
    ['wingL', 'WING LEFT', 0.75, 1.5, 0.16],
    ['wingR', 'WING RIGHT', 0.75, 1.5, 0.16],
    ['bodyL', 'BODY LEFT', 1.5, 2, 0.45],
    ['bodyR', 'BODY RIGHT', 1.5, 2, 0.45],
    ['lean', 'LEAN', 1.5, 2, 0.5],
    ['tail', 'TAIL', 0.4375, 1, 0.1],
    ['foot', 'FOOT TAP', 0.75, 1, 0.07],
    ['hipL', 'HIP LEFT', 1.5, 2, 0.28],
    ['kneeL', 'KNEE LEFT', 1.0625, 1.5, 0.2],
    ['hipR', 'HIP RIGHT', 1.5, 2, 0.28],
    ['kneeR', 'KNEE RIGHT', 1.0625, 1.5, 0.2],
  ],
  // The joints: the crank's arm (m), and how the frame rings when the cylinder hits its stop (Hz, damping ratio).
  joints: [
    ['jaw', 'JAW', ['jaw'], 0.05, 14, 0.35],
    ['lids', 'EYELIDS', ['lids'], 0.009, 20, 0.6],
    ['eyes', 'EYES', ['eyeL', 'eyeR'], 0.03, 18, 0.5],
    ['crest', 'CREST', ['crest'], 0.03, 9, 0.2],
    ['head', 'HEAD TURN', ['headL', 'headR'], 3 * IN, 5, 0.22],
    ['nod', 'HEAD NOD', ['nod'], 0.075, 6, 0.25],
    ['tilt', 'HEAD TILT', ['tilt'], 0.1, 6, 0.25],
    ['wingL', 'WING LEFT', ['wingL'], 0.045, 7, 0.2],
    ['wingR', 'WING RIGHT', ['wingR'], 0.045, 7, 0.2],
    ['body', 'BODY TURN', ['bodyL', 'bodyR'], 4 * IN, 3.2, 0.2],
    ['lean', 'LEAN', ['lean'], 0.24, 3, 0.22],
    ['tail', 'TAIL', ['tail'], 0.04, 8, 0.15],
    ['foot', 'FOOT TAP', ['foot'], 0.06, 16, 0.4],
    // a hip swings its thigh forward 30 degrees; a knee folds its shank back 50
    ['hipL', 'HIP LEFT', ['hipL'], 0.098, 4, 0.32],
    ['kneeL', 'KNEE LEFT', ['kneeL'], 0.045, 6, 0.32],
    ['hipR', 'HIP RIGHT', ['hipR'], 0.098, 4, 0.32],
    ['kneeR', 'KNEE RIGHT', ['kneeR'], 0.045, 6, 0.32],
  ],
  clips: tapes(),
});
export {STUD, IN, SUPPLY, ATM} from './machine.js';
export const {HEIGHT, LEG, HIP, CH, JOINTS, J, legsOf, CLIPS, CLIP_IDS, BEHAVIOURS, ATTACK_OF, STAGE_CLIPS, poseAt, REST, createPlayer, setBit, rowsOf, setRows, isEdited, toLuau} = DODO;

// ------------------------------------------------------------ the tapes
// A row is a valve, a character a step (a sixteenth note), x the valve open. A row left out stays shut.
// loop: it goes round; else it plays once and `next` follows. phases: [first step, what it is doing].
function tapes() {
  return {
    show: {
      name: 'SHOW', bpm: 96, loop: true,
      phases: ['HELLO, WING WAVE', 'VERSE, TURNS LEFT', 'LOOKS ABOUT', 'LONG NOTE, WINGS UP', 'VERSE, FLAPS', 'VERSE, TURNS RIGHT', 'BIG FINISH', 'BOW'].map((n, k) => [k * 16, n]),
      rows: {
        jaw: bars('x.x.x.xx.x.x....', 'xx.x.x.x.xx.x...', 'x.x.x.xx.x.x....', 'xxxxxxxxxxxx....', 'x.x.x.xx.x.x....', 'xx.x.x.x.xx.x...', 'xxxxxxxxxxxxxx..', '....x.x.........'),
        lids: bars('......x.........', _, '..........x.....', '............x...', '....x...........', _, '..............x.', '........xxxxxx..'),
        eyeL: bars(_, 'xxxxxxxxxxxx....', 'xxxxxxxx........', _, '....xxxx........', _, _, _),
        eyeR: bars(_, _, '............xxxx', _, '........xxxx....', 'xxxxxxxxxxxx....', _, _),
        crest: bars('xxxx............', _, _, 'xxxxxxxxxxxx....', _, _, 'xxxxxxxxxxxxxx..', _),
        headL: bars(_, '..xxxxxxxxxxxx..', 'xxxxxxxx........', _, _, _, _, _),
        headR: bars(_, _, _, _, _, '..xxxxxxxxxxxx..', 'xxxx............', _),
        nod: bars(PUMP, _, _, _, PUMP, _, _, '....xxxxxxxx....'),
        tilt: bars(_, _, '........xxxxxx..', _, _, _, '....xxxxxxxx....', _),
        wingL: bars(_, _, _, 'xxxxxxxxxxxx....', 'xx......xx......', 'xx......xx......', 'xxxxxxxxxxxxxx..', _),
        wingR: bars(PUMP, _, _, 'xxxxxxxxxxxx....', '....xx......xx..', '....xx......xx..', 'xxxxxxxxxxxxxx..', 'xx..xx..........'),
        bodyL: bars(_, X, 'xxxx............', _, _, _, _, _),
        bodyR: bars(_, _, _, _, _, X, 'xx..............', _),
        lean: bars(_, _, _, '....xxxxxxxx....', _, _, _, '....xxxxxxxxx...'),
        tail: bars(_, _, PUMP, _, _, _, PUMP, _),
        foot: bars(BEAT, BEAT, BEAT, _, BEAT, BEAT, _, _),
      },
    },
    // the same figure with nobody running the show: the jaw hangs, it does not blink, and it sweeps the room
    after: {
      name: 'AFTER HOURS', bpm: 96, loop: true,
      phases: ['LIGHTS OUT', 'FINDS YOU, LEFT', 'LEANS IN', 'WAITS', 'SWEEPS RIGHT', 'FINDS YOU, RIGHT', 'LEANS IN', 'STAMPS'].map((n, k) => [k * 16, n]),
      rows: {
        jaw: bars(X, X, 'xxxxxxxxxxxx.x.x', X, X, X, 'xxxxxxxxxxxx.x.x', 'x.x.xxxxxxxxxxxx'),
        lids: bars(_, _, _, '..............x.', _, _, _, _),
        eyeL: bars('....xxxxxxxxxxxx', X, 'xxxxxxxx........', _, _, _, _, _),
        eyeR: bars(_, _, _, '........xxxxxxxx', X, 'xxxxxxxxxxxx....', _, _),
        crest: bars(_, _, 'x...............', _, _, _, 'x...............', X),
        headL: bars('............xxxx', X, 'xxxxxxxxxxxx....', _, _, _, _, _),
        headR: bars(_, _, _, _, X, X, 'xx..............', _),
        nod: bars(_, _, _, _, _, _, _, X),
        tilt: bars(_, '....xxxxxxxxxxxx', 'xxxxxxxx........', _, _, '....xxxxxxxxxxxx', 'xx..............', _),
        wingL: bars(_, _, 'x...............', _, _, 'x.......x.......', _, _),
        wingR: bars(_, 'x.......x.......', _, _, _, _, 'x...............', _),
        bodyL: bars(_, '........xxxxxxxx', 'xxxxxxxxxxxx....', _, _, _, _, _),
        bodyR: bars(_, _, _, _, '........xxxxxxxx', X, 'xxxx............', _),
        lean: bars(_, _, X, X, _, _, X, X),
        foot: bars('x...............', _, 'x...............', _, 'x...............', _, BEAT, 'x.x.x.x.x.x.x.x.'),
      },
    },
    // it has lost them: it stands, listens, and looks about
    search: {
      name: 'SEARCH', bpm: 96, loop: true,
      phases: [[0, 'LISTENS'], [16, 'LOOKS LEFT'], [32, 'LOOKS RIGHT'], [48, 'TURNS BACK']],
      rows: {
        jaw: bars(_, '............x.x.', _, '............x.x.'),
        lids: bars('..............x.', _, '..............x.', _),
        eyeL: bars('........xxxxxxxx', X, _, _),
        eyeR: bars(_, _, X, 'xxxxxxxx........'),
        crest: bars('x...............', _, _, 'x...............'),
        headL: bars(_, X, _, _),
        headR: bars(_, _, X, 'xxxx............'),
        tilt: bars('xxxxxxxx........', _, _, '........xxxxxx..'),
        bodyL: bars(_, '....xxxxxxxxxxxx', _, _),
        bodyR: bars(_, _, '....xxxxxxxxxxxx', 'xxxx............'),
        lean: bars(_, _, _, '....xxxxxxxx....'),
        tail: bars(_, _, _, PUMP),
      },
    },
    // it walks its rounds: a step to every six clicks, looking from side to side
    roam: {
      name: 'ROAM', bpm: 96, loop: true,
      phases: strides(8, 'LEFT FOOT', 'RIGHT FOOT'),
      rows: {
        ...gait(4),
        jaw: bars('x...........x...', _, '........x.......'),
        lids: bars(_, '..........x.....', _),
        eyeL: bars('..xxxxxxxxxxxx..', _, _),
        eyeR: bars(_, '........xxxxxxxx', 'xxxxxx..........'),
        headL: bars('....xxxxxxxxxxxx', _, _),
        headR: bars(_, '..........xxxxxx', 'xxxxxxxx........'),
        tail: bars('xx....xx....xx..', '..xx....xx....xx', '....xx....xx....'),
      },
    },
    // it has seen them: the same legs as fast as its air lets them go, leaning in, jaw open
    run: {
      name: 'RUN', bpm: 132, loop: true,
      phases: strides(4, 'LEFT STRIDE', 'RIGHT STRIDE'),
      rows: {
        ...gait(2),
        jaw: 'xxxxx.xxxxx.xxxxx.xxxxx.',
        crest: 'xxxxxxxxxxxxxxxxxxxxxxxx',
        lean: 'xxxxxxxxxxxxxxxxxxxxxxxx',
        wingL: 'xxx.........xxx.........',
        wingR: '......xxx.........xxx...',
        tail: 'xx....xx....xx....xx....',
      },
    },
    // hit hard: its head hangs, its lids droop, and a wing and its tail twitch
    stunned: {
      name: 'STUNNED', bpm: 96, loop: true,
      phases: [[0, 'SAGS'], [16, 'TWITCHES']],
      rows: {
        jaw: bars(X, X),
        lids: bars('xxxxxxxxxxxx..xx', 'xxxxxx..xxxxxxxx'),
        eyeL: bars(_, '......xx........'),
        eyeR: bars('............xx..', _),
        nod: bars(X, X),
        tilt: bars(_, 'xxxxxxxxxxxx....'),
        lean: bars(X, X),
        wingL: bars(_, 'x.x.....x.......'),
        tail: bars('........x.x.....', '....x.......x.x.'),
      },
    },

    // The attacks, one to a behaviour: each plays once from what that behaviour was doing, then goes back to it.
    // From the show: it takes its bow as it does every night, holds it a beat too long, and bites from the bottom of it
    attackShow: {
      name: 'ATTACK: THE BOW', from: 'show', bpm: 120, loop: false,
      phases: [[0, 'WAVES'], [4, 'BOWS'], [14, 'BITES'], [22, 'STANDS UP']],
      rows: {
        wingR: 'xx..xx......................',
        lean: '....xxxxxxxxxxxxxxxxxxxx....',
        nod: '....xxxxxxxxxxxxxxxxxx......',
        lids: '......xxxxxxxx..............',
        jaw: '..............xxx.x.x.x.....',
        crest: '..............xxxxxxxx......',
        wingL: '..............xxxxxxxx......',
        eyeL: '..............xxxx..........',
        eyeR: '..................xxxx......',
        foot: '..............x.............',
      },
    },
    // From after hours: its jaw already hangs; it leans out, bites down and holds, and shakes what it has
    attackAfter: {
      name: 'ATTACK: BITE AND SHAKE', from: 'after', bpm: 138, loop: false,
      phases: [[0, 'OPENS WIDE'], [6, 'BITES'], [8, 'SHAKES'], [24, 'LETS GO'], [28, 'STRAIGHTENS']],
      rows: {
        jaw: 'xxxxxx..................xxxx....',
        lean: '..xxxxxxxxxxxxxxxxxxxxxx........',
        nod: '....xxxxxxxxxxxxxxxxxxxx....',
        headL: '........xx..xx..xx..xx......',
        headR: '..........xx..xx..xx..xx....',
        bodyL: '........xxxx....xxxx........',
        bodyR: '............xxxx....xxxx....',
        eyeL: '........xx..xx..xx..xx......',
        eyeR: '..........xx..xx..xx..xx....',
        tilt: '........xxxxxxxx............',
        crest: 'xxxxxx......................',
      },
    },
    // From a search: it has found them. One foot forward, it leans in and pecks like a hammer, its head cocked
    attackSearch: {
      name: 'ATTACK: PECK', from: 'search', bpm: 144, loop: false,
      phases: [[0, 'LEANS IN'], [6, 'PECKS'], [18, 'COCKS ITS HEAD'], [22, 'PECKS']],
      rows: {
        lean: 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx..',
        nod: '......x.x.x.x.x.x.....x.x.x.x...',
        jaw: '.......x.x.x.x.x.x.....x.x.x.x..',
        tilt: '..................xxxxxxxxxxxx..',
        eyeL: 'xxxxxx............xxxx..........',
        crest: 'xxxxxx............xxxx..........',
        hipL: '......xxxxxxxxxxxx....xxxxxxxx..',
      },
    },
    // From a roam: it rears back on both hips, wings up, throws itself forward and snaps three times
    attackRoam: {
      name: 'ATTACK: SNAP', from: 'roam', bpm: 120, loop: false,
      phases: [[0, 'REARS UP'], [8, 'LUNGES'], [14, 'SNAPS']],
      rows: {
        jaw: 'xxxxxxxxxxxxxx.x.x.x....',
        crest: 'xxxxxxxxxxxxxxxxxxxxxx..',
        wingL: 'xxxxxxxxxxxxxxxx........',
        wingR: 'xxxxxxxxxxxxxxxx........',
        nod: '........xxxxxxxxxxxx....',
        lean: '........xxxxxxxxxxxxx...',
        hipL: 'xxxxxxxx................',
        hipR: 'xxxxxxxx................',
        foot: '................x.......',
      },
    },
    // From a run: it drops on both legs, then drives up and forward and rams with its whole body, twice
    attackRun: {
      name: 'ATTACK: RAM', from: 'run', bpm: 108, loop: false,
      phases: [[0, 'CROUCHES'], [8, 'RAMS'], [14, 'CROUCHES'], [20, 'RAMS'], [28, 'STRAIGHTENS']],
      rows: {
        jaw: '........xxxxxx......xxxxxxxx....',
        crest: '........xxxxxx......xxxxxxxx....',
        kneeL: 'xxxxxxxx......xxxxxx........',
        kneeR: 'xxxxxxxx......xxxxxx........',
        hipL: 'xxxxxxxx......xxxxxx........',
        hipR: 'xxxxxxxx......xxxxxx........',
        lean: '......xxxxxxxx....xxxxxxxx..',
        nod: 'xxxxxxxx......xxxxxx........',
        wingL: '........xxxx........xxxx....',
        wingR: '........xxxx........xxxx....',
        tail: 'xx..xx......xx..xx..........',
      },
    },
    // From stunned: touched while it sags, it lashes out with everything at once, nothing in time, and sags again
    attackStunned: {
      name: 'ATTACK: LASHES OUT', from: 'stunned', bpm: 160, loop: false,
      phases: [[0, 'SHRIEKS'], [4, 'THRASHES'], [28, 'DROPS']],
      rows: {
        jaw: 'xxxxx.x.x.x.x.x.x.x.x.x.x.x.x...',
        crest: 'xxxx..xx..xx..xx..xx..xx..xx....',
        wingL: '....xx..xx..xx..xx..xx..xx..x...',
        wingR: '......xx..xx..xx..xx..xx..xx....',
        headL: '....xxx......xxx......xxx.......',
        headR: '.......xxx......xxx......xxx....',
        nod: '....x..x..x..x..x..x..x..x..x...',
        tilt: '....xxxxx.....xxxxx.....xxxx....',
        bodyL: '....xxxxxx............xxxxxx....',
        bodyR: '..........xxxxxx................',
        lean: '....xxxxxxxxxxxxxxxxxxxxxxxx....',
        tail: '....x.x.x.x.x.x.x.x.x.x.x.x.....',
        kneeL: '....xxxx........xxxx............',
        kneeR: '............xxxx........xxxx....',
        foot: '....x...x...x...x...x...x...x...',
      },
    },
  };
}
