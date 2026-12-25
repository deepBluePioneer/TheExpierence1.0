// The monster's page: its behavior tree as it runs, and every number of the behavior that is picked, to change while the
// night plays. It is the night of the simulator (night_view.mjs), which has the map and the controls.
//   const page = createMonsterPage({ box, panel, rules, numbers, night: () => night, changed })   box: for the tree; panel: for the numbers
//   page.draw()   as things are now      page.say()   after rules.tune or rules.preset changed      page.top   where more controls may go
//
// The tree's rows and their order come from the running monster (NavHunt.lua's tree). What is said about each, and which
// numbers are whose, is here: a new job, number or move needs a line in WHAT (check_monster_page.mjs tells).
import { TUNES } from './night.mjs'
import { spaced } from './hunt_words.mjs'

const html = (parent, tag, props = {}) => parent.appendChild(Object.assign(document.createElement(tag), props))
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`

const chase = h => h.snatch !== 'None' ? h.faking ? 'Fake' : { Warn: 'Warn', Miss: 'Miss' }[h.snatch] || 'Reach' : h.doing || (h.lost ? 'Lost' : '')
// name: { title, when: it does this, steps: { id: name }, now(h): the step it is at, or several, parts: [heading, numbers and moves of it] }
// Numbers are HuntConfig's; a list or table stands for all in it. '*Name' is a move (HuntMoves).
export const WHAT = {
  // ---- Always at work
  Director: {
    title: 'Director', when: 'Paces the hunt. It knows where everyone is, and gives only vague hints.',
    steps: { Asleep: 'Asleep', Front: 'Out hunting', Away: 'Away', Gentle: 'Only scares now', Wants: 'Wants it to leave' },
    now: h => [h.stage, h.wants && 'Wants', h.gentle && 'Gentle'],
    parts: [
      ['How long it hunts and stays away', 'SweepMin SweepMax AwayMin AwayMax AwayCalm AwayOver Cooldown WithdrawPatience'],
      ['Leaving people alone at first', 'LeaveGrace ProvokeRange ProvokeGrace'],
      ['Menace: how much each player has had to bear, 0 to 100', 'MenaceNearRange MenaceNear MenaceBehindWalls MenaceView ViewRange MenaceChase MenaceFall PeakTime Scares'],
      ['Hints where to look', 'HintAfter HintMin HintMax HintFront Grudge'],
      ['Never the same twice', 'MoveStale MoveFresh MoveNew'],
      ['Learning what people do', 'HabitStep HabitHalf ExitStep ExitKnown ExitNear'],
      ['Set by the night', 'Strength TerrorFirst'],
    ],
  },
  Senses: {
    title: 'Senses', when: 'What it sees, hears and touches. Everything else goes by this.',
    steps: { Sees: 'Sees someone', Hears: 'Hears someone', Certain: 'Certain of them' },
    now: h => [h.sees && 'Sees', h.hearing > 0 && 'Hears', h.certain && 'Certain'],
    parts: [
      ['Sight', 'SightRange SightWide SightFade SightKeep FlashlightRange RevealRange'],
      ['Its three views', 'Cones'],
      ['The way it looks', 'LookSweep LookClimb LookLimit'],
      ['Hearing', 'WalkLoudness WalkSpeed SilentSpeed HearFill HearFade LoudNoise HearOff'],
      ['Touch', 'TouchRange FeelRange'],
      ['Thinking', 'ThinkTime'],
    ],
  },
  Moving: {
    title: 'Getting about', when: 'How it goes wherever it is going, whatever it is up to.',
    steps: { Floor: 'On the floor', Haul: 'Hauls itself along walls', Up: 'Up to the ceiling', Aloft: 'On the ceiling', Dangle: 'Dangles its limbs' },
    now: h => h.dangling ? 'Dangle' : h.ceiling === 'Aloft' ? 'Aloft' : ['Brace', 'Shoot', 'Up'].includes(h.ceiling) ? 'Up' : h.haul !== 'None' ? 'Haul' : 'Floor',
    parts: [
      ['Not the shortest way', 'StrayOff StrayLength StrayWobble StrayTime CornerOff RushStray RushStraight AvoidTime'],
      ['Its legs', 'Legs'],
      ['Showing what it can do', 'ShowRange'],
      ['Along walls', '*Haul HaulFrom HaulApartMin HaulApartMax HaulClear HaulBrake HaulBrace HaulReach HaulNear HaulShotSpeed HaulGrip HaulPace HaulCalmPace HaulAccel HaulRelease HaulAgain HaulMost HaulStop'],
      ['On ceilings', '*Climb CeilFrom CeilReach CeilApartMin CeilApartMax CeilBrace CeilShotSpeed CeilGrip CeilMin CeilMax CeilLand CeilOver'],
      ['Dangling its limbs', '*Dangle DangleMin DangleMax DangleFrom DangleReach DangleLimbsMin DangleLimbsMax DangleShoot DangleFeel'],
    ],
  },
  // ---- The tree
  Gather: { title: 'Pull its arm in', when: 'Its arm is out, and something comes up.', parts: [['', 'FeelAlarm']] },
  Grab: {
    title: 'Grab', when: 'It has hold of someone.',
    steps: { Hold: 'Holds them', Rip: 'Tears' }, now: h => h.snatch === 'Rip' ? 'Rip' : 'Hold',
    parts: [
      ['Once it holds them', 'SnatchNextCoil SnatchGap SnatchHold SnatchClose'],
      ['Going for it, in a chase', 'GrabFrom SnatchWarn SnatchCoil SnatchSpeed SnatchReach SnatchLimp SnatchMissRest'],
      ['Only seeming to', 'FakeChance FakeRest'],
      ['From where they see it coming', 'GrabFront GrabBeside GrabPatience GrabAnyway GrabTouch GrabTouchAfter GrabPulled GrabSteep'],
    ],
  },
  Leave: { title: 'Leave', when: 'The director says: go now.', parts: [['', 'WithdrawPace']] },
  Flank: {
    title: 'Get ahead of them', when: 'It was right behind them for a while.',
    steps: { Pass: 'Runs past them', Around: 'Takes another way', Wait: 'Waits ahead', Pause: 'Lets them run' }, now: h => h.doing,
    parts: [
      ['When', 'TrailMin TrailMax'],
      ['Running past them', '*Pass PassSides PassLeads PassPace PassMost'],
      ['Another way', '*OtherWay AroundLeads AroundClear AroundTries AroundVias AroundWide AroundFurthest AroundBeside AroundMost AroundWaitMin AroundWaitMax'],
      ['Letting them run', '*Pause PauseMin PauseMax'],
    ],
  },
  Chase: {
    title: 'Chase', when: 'It is certain of someone.',
    steps: { Rush: 'Rushes', Ease: 'Eases off', Freeze: 'Stops dead', Dart: 'Darts aside', Climb: 'Over the walls', Circle: 'Round to in front', Warn: 'Rears', Reach: 'Grabs at them', Fake: 'Fakes it', Miss: 'Missed', Lost: 'Lost sight of them' }, now: chase,
    parts: [
      ['Setting off after someone far away', 'ApproachFrom *Straight *Aside *Ahead'],
      ['Rushes, with slow spells between', 'RushPace RushMin RushMax EasePace EaseMin EaseMax RushAccel RushTurn FleeSpeed'],
      ['Dead stops', 'FreezeChance FreezeMin FreezeMax FreezeApart'],
      ['Darts', 'DartFrom DartMin DartMax DartAngleMin DartAngleMax DartWeave DartBackChance DartLengthMin DartLengthMax DartTurn'],
      ['Over a wall or ceiling', 'ClimbChance ClimbApart ClimbReach ClimbNear ClimbLonger ClimbPatience'],
      ['Round to in front of someone who stands still', 'CircleFrom CircleAt CirclePace'],
      ['Losing them', 'ChaseMemory ChaseReplan ChaseMoved'],
      ['Cutting them off', '*CutOff CutOffLead CutOffSide'],
    ],
  },
  CheckHiding: {
    title: 'Check a hiding place', when: 'It saw someone get in, or tries one nearby.',
    steps: { Go: 'Goes there', Pry: 'Pries it open' }, now: h => h.prying ? 'Pry' : 'Go',
    parts: [['', '*CheckHiding SawHideTime SawHideRange PryTime PryReach CheckRange CheckAgain']],
  },
  Stalk: {
    title: 'Search', when: 'It heard or lost someone, or got a hint.',
    steps: { Walk: 'Goes to a spot', Look: 'Looks at it', Feel: 'Feels round a corner' }, now: h => h.tip ? 'Feel' : h.stalk?.spot?.kind,
    parts: [
      ['Pace', 'StalkPace HurryPace HurryRange'],
      ['The search', 'StalkPasses StalkSpotsMin StalkSpotsMax StalkRingChance StalkLookChance StalkGuess *DoubleBack'],
      ['Looking', 'LookTime LookAgain LookFar LookWide LookEye'],
      ['Feeling with an arm', 'StalkFeelChance StalkFeels FeelMaxLength FeelSpeed FeelHold FeelRetract'],
    ],
  },
  Terror: {
    title: 'Scare', when: 'It is away, or it is still early.',
    steps: { Sneak: 'Sneaks there', Show: 'Stands in sight', Haunt: 'Flickers the lights', Rise: 'Up to the ceiling', Crawl: 'Crawls', Lurk: 'Waits up there', Spring: 'Someone came in', Strike: 'Drops on them', Poise: 'Beside a doorway', Dart: 'Darts across', Feel: 'Limb round the frame', Trail: 'Follows them', Still: 'Stops dead', Scurry: 'Scurries away' }, now: h => h.terror.phase,
    parts: [
      ['When', 'TerrorChance TerrorAfterMin TerrorAfterMax TerrorApartMin TerrorApartMax TerrorVain TerrorOften TerrorRetry TerrorCalm'],
      ['Where, and the way there', 'TerrorNear TerrorFar TerrorLintel TerrorKeep TerrorWalk TerrorPace TerrorSneakMost TerrorLost TerrorTries'],
      ['Being seen', 'TerrorLook TerrorGlimpse'],
      ['Shows itself', '*Show TerrorSide TerrorShowMin TerrorShowMax'],
      ['Flickers their lights', '*Haunt HauntFar HauntWalk HauntMin HauntMax'],
      ['Waits on the ceiling', '*Lurk LurkAttack LurkFar LurkWalk LurkFrom LurkAhead LurkNew LurkSize LurkCrawl LurkCrawlMost LurkRiseMost LurkPace LurkMin LurkMax LurkReach LurkSteep LurkCling LurkLeave LurkTell'],
      ['Darts across a doorway', '*Dart DartPace DartAccel DartSeenMin DartSeenMax DartWait'],
      ['A limb round the door frame', '*Feel LimbIn LimbHold LimbMost LimbGlimpse LimbNear'],
      ['Follows them along the ceiling', '*Follow FollowNear FollowPace FollowFast FollowMost FollowWait FollowSeen FollowStill FollowScare'],
      ['Scurrying away', 'ScurryPace TerrorScurryMost ScurryFar ScurryOff ScurryOn ScurryAgain ChasedSpeed ScurryHidden ScurryCalm'],
    ],
  },
  Away: {
    title: 'Stay away', when: 'The director gives everyone a rest.',
    steps: { Go: 'Goes off', Prowl: 'Prowls far away', Ambush: 'Lies in ambush' }, now: h => !h.arrived ? 'Go' : h.ambush ? 'Ambush' : 'Prowl',
    parts: [
      ['Where it goes', 'AwayDistance AwayFar AwayKeep AwayPace'],
      ['A look over its shoulder', 'GlanceMin GlanceMax GlanceTime'],
      ['Lying in ambush', '*Ambush AmbushLeads AmbushClear AmbushMin AmbushMax'],
    ],
  },
  Hint: { title: 'Follow a hint', when: 'The director pointed somewhere.', parts: [['', 'HintArea RoundChance RoundFrom RoundOff RoundLonger RoundTries']] },
  Sweep: { title: 'Patrol', when: 'Nothing else is up.', parts: [['', 'SweepPace SweepRadius SweepRestMin SweepRestMax']] },
}
export const ALWAYS = ['Director', 'Senses', 'Moving']
const SET = { Strength: 'Grows with time, paintings and rooms: Pacing, in the simulator', SightWide: 'Grows with its strength: Pacing, in the simulator', TerrorFirst: 'Pacing, in the simulator', Grudge: 'Pacing, in the simulator', PryReach: 'No code uses this one' }
const CONES = ['All round it', 'Ahead', 'Corner of its eye'] // HuntConfig.Cones, in order
const ORDER = ['1st', '2nd', '3rd', '4th', '5th', '6th']

// The numbers of one part, in order: { key } or { move }. own: all there are, by key.
export const listed = (words, own) => words.split(' ').flatMap(w => w[0] === '*' ? [{ move: w.slice(1) }] : w in own ? [{ key: w }] : Object.keys(own).filter(k => k.startsWith(`${w}.`)).map(key => ({ key })))
const NAMED = new Map(TUNES.flatMap(([, list]) => list.map(t => [t.key, t])))
const SHARES = /Chance$|^(LurkAttack|LurkCling|SightKeep|HabitStep|ExitStep|ExitKnown|MoveStale|HearOff|RushStray|DartWeave|MenaceBehindWalls|TerrorVain|TerrorOften)$/
const COUNTS = /^(Legs|HintFront|Scares|HaulMost|StalkFeels|StalkSpots|DangleLimbs|AroundTries|AroundVias|RoundTries|TerrorTries)/
const MOST = [[/^Cones\.\d\.(Angle|Height)$|^GrabFront$|^GrabBeside$|^TerrorLook$|^LookWide$/, 360], [/Steep$/, 90], [/^LookLimit$/, 1.5], [/^(PeakTime|TerrorCalm|AwayCalm)$/, 100]]
// What a number is called and how far it may go: as in TUNES, else by its key, from a quarter to four times what it is.
export function rangeOf(key, value) {
  const [list, place, field] = key.split('.')
  const words = spaced(list).toLowerCase().replace(/^./, a => a.toUpperCase()).replace(/ min$/, ', at least').replace(/ max$/, ', at most')
  const name = list === 'Cones' ? `${CONES[place - 1] || `View ${place}`}: ${{ Angle: 'degrees wide', Height: 'degrees high', Range: 'studs far' }[field] || field}` : place ? `${words}, ${ORDER[place - 1] || place}` : words
  if (NAMED.has(key)) return { x: 1, ...NAMED.get(key) }
  if (SHARES.test(key)) return { key, name, unit: '', x: 1, min: 0, max: 1, step: 0.05 }
  if (value < 0) return { key, name, unit: '', x: 1, min: -1.5, max: 0, step: 0.05 }
  const rough = Math.abs(value) / 25, unit = 10 ** Math.floor(Math.log10(rough || 1)), step = COUNTS.test(key) ? 1 : [1, 2, 5, 10].find(k => k * unit >= rough) * unit
  const [, most = value * 4] = MOST.find(([test]) => test.test(key)) || []
  return { key, name, unit: '', x: 1, min: +(Math.max(1, Math.ceil(value / 4 / step)) * step).toPrecision(6), max: +(Math.ceil(most / step - 1e-9) * step).toPrecision(6), step: +step.toPrecision(3) }
}
// The other end of a pair: SweepMin's is SweepMax.
export const pairOf = (key, own) => { const [, name, end] = /^(\w+)(Min|Max)$/.exec(key) || [], other = end && `${name}${end === 'Min' ? 'Max' : 'Min'}`; return other in own ? { other, low: end === 'Min' } : undefined }

export function createMonsterPage({ box, panel, rules, numbers, night, changed }) {
  const normal = numbers.presets.Normal.hunt, own = key => numbers.presets[rules.preset].hunt[key], valueOf = key => rules.tune[key] ?? own(key)
  const moves = new Map(numbers.moves.flatMap(({ one, list }) => list.map(m => [m.name, { ...m, one }])))
  const tidy = v => +v.toFixed(4)

  // ---------------------------------------------------------------- Changing a number
  function put(key, value) {
    if (value === own(key) || Math.abs(value - own(key)) < 1e-9) delete rules.tune[key]; else rules.tune[key] = value
    night()?.hunter.tune(key, value)
  }
  function tune(key, value) {
    put(key, value)
    const pair = pairOf(key, normal) // the least never over the most: it takes that along
    if (pair && (pair.low ? value > valueOf(pair.other) : value < valueOf(pair.other))) put(pair.other, value)
    say()
    changed()
  }
  const changes = (by = '\n', is = ' = ') => Object.entries(rules.tune).map(([key, value]) => `${key}${is}${value}`).join(by)

  // ---------------------------------------------------------------- The tree
  const rows = new Map(), always = html(box, 'div', { className: 'always' }), tree = html(box, 'ol', { className: 'tree' }), past = html(html(box, 'details', { open: true }), 'ol', { className: 'past' })
  always.before(Object.assign(document.createElement('h2'), { textContent: 'Always at work' }))
  tree.before(Object.assign(document.createElement('h2'), { textContent: 'What it does now: the first of these that applies' }), Object.assign(document.createElement('p'), { textContent: 'Click any of them for its numbers.' }))
  past.before(Object.assign(document.createElement('summary'), { textContent: 'The last changes' }))
  let picked
  function row(parent, name) {
    const { title = spaced(name), when = 'Not described yet: monster_page.mjs.', steps = {} } = WHAT[name] || {}
    const el = html(parent, parent === tree ? 'li' : 'div', { className: 'job' }), button = html(el, 'button', { onclick: () => pick(name) }), chips = html(el, 'div', { className: 'steps' })
    html(button, 'strong', { textContent: title })
    const share = html(button, 'output')
    if (parent === tree) html(button, 'small', { textContent: when }); else button.title = when
    const bar = html(button, 'i')
    rows.set(name, { el, button, share, bar, steps: Object.fromEntries(Object.entries(steps).map(([id, text]) => [id, html(chips, 'span', { textContent: text })])) })
    chips.hidden = !Object.keys(steps).length
  }
  for (const name of ALWAYS) row(always, name)

  // ---------------------------------------------------------------- The numbers
  html(panel, 'h2', { textContent: "The monster's numbers" })
  const top = html(panel, 'div')
  html(panel, 'p', { textContent: 'They change at once, also while the night plays, and only here: not in the game.' })
  const said = html(html(panel, 'p'), 'output'), buttons = html(panel, 'p')
  const copier = (textContent, title, text) => { const b = html(buttons, 'button', { textContent, title, onclick: () => navigator.clipboard?.writeText(text()).then(() => { b.textContent = 'Copied' }, () => {}) }); return () => { b.textContent = textContent } }
  const fresh = [
    copier('Copy the changed numbers', 'As they are written in HuntConfig', () => changes()),
    copier('Copy as a comparison', 'A command that plays many nights with and without these numbers', () => `node tools/level-viewer/sim.mjs crew=${rules.crew}${rules.preset === 'Normal' ? '' : ` preset=${rules.preset}`} vs ${changes(' ', '=')}`),
  ]
  html(buttons, 'button', { textContent: "Back to the monster's own numbers", onclick: () => { for (const key of Object.keys(rules.tune)) put(key, own(key)); say(); changed() } })
  const all = html(panel, 'div', { className: 'numbers' })
  let shown = [] // of the picked behavior: { say(), draw(config) } each
  const at = (config, key) => key.split('.').reduce((o, k) => o?.get(+k || k), config)
  function number(parent, key, range = rangeOf(key, normal[key])) {
    const { name, unit = '', x, min, max, step } = range, line = html(parent, 'div', { className: 'rule number' }), set = SET[key]
    const list = key.split('.')[0], note = list === 'Moves' ? '' : numbers.notes[list] || ''
    html(line, 'span', { textContent: name })
    const field = html(line, 'input', { type: 'number', step: 'any', disabled: !!set, ariaLabel: name }), slider = !set && html(line, 'input', { type: 'range', min, max, step, ariaLabel: name })
    const about = html(line, 'small', { textContent: [unit === 'x' ? !note && 'times as much' : unit, note, set].filter(Boolean).join('. ') }), now = html(line, 'small', { className: 'now' })
    if (list !== 'Moves') html(about, 'code', { textContent: key })
    if (slider) slider.oninput = () => tune(key, +slider.value)
    field.onchange = () => { const value = +field.value / x; if (field.value === '' || !Number.isFinite(value)) return say(); tune(key, tidy(Math.min(Math.max(value, Math.min(min, own(key))), Math.max(max, own(key))))) }
    shown.push({
      say() {
        if (set) return
        const value = valueOf(key)
        slider.value = value
        field.value = +(value * x).toFixed(3)
        line.classList.toggle('changed', key in rules.tune)
      },
      draw(config) {
        const value = config && at(config, key)
        if (set) { const text = value === undefined ? '' : +(value * x).toFixed(2); if (field.value !== String(text)) field.value = text; return }
        const text = value === undefined || Math.abs(value - valueOf(key)) < 1e-6 ? '' : `Now ${+(value * x).toFixed(2)}, by its strength or the room it is in`
        if (now.textContent !== text) now.textContent = text
      },
    })
  }
  function move(parent, { name, title, about, one }) {
    const key = field => `Moves.${name}.${field}`, set = html(parent, 'fieldset'), label = html(html(set, 'legend'), 'label'), on = html(label, 'input', { type: 'checkbox', onchange: () => tune(key('On'), on.checked) })
    html(label, 'span', { textContent: title })
    const uses = html(set, 'span', { className: 'uses' })
    html(set, 'p', { textContent: about })
    number(set, key('Share'), one ? { name: 'How often, against the others like it', unit: 'parts', x: 1, min: 0, max: 8, step: 0.5 } : { name: 'How often, when it could', unit: '%', x: 100, min: 0, max: 1, step: 0.05 })
    number(set, key('From'), { name: 'Only once it is this strong', unit: '%', x: 100, min: 0, max: 1, step: 0.05 })
    number(set, key('Rest'), { name: 'Not again for', unit: 'seconds', x: 1, min: 0, max: 300, step: 5 })
    if (key('After.Count') in normal) {
      number(set, key('After.Count'), { name: 'Learns it after this many times', unit: '', x: 1, min: 1, max: 12, step: 1 })
      number(set, key('After.Minutes'), { name: '...or by itself after', unit: 'minutes', x: 1, min: 0, max: 30, step: 1 })
    }
    if (key('Learn.Times') in normal) number(set, key('Learn.Times'), { name: 'Once it knows their habit, as often', unit: 'x', x: 1, min: 0, max: 4, step: 0.1 })
    shown.push({
      say() { on.checked = valueOf(key('On')); set.classList.toggle('off', !on.checked); label.classList.toggle('changed', key('On') in rules.tune) },
      draw() { const n = night()?.state.beast.hunt?.times[name] || 0, text = n ? `${n} x tonight` : ''; if (uses.textContent !== text) uses.textContent = text },
    })
  }
  const HABITS = [['Hide', 'They hide', 'It checks hiding places more often'], ['Exit', 'They leave the same way', 'It cuts them off there, or waits there'], ['Up', 'They look up', 'It goes to the ceiling less often']]
  function pick(name) {
    picked = name
    for (const [n, { button }] of rows) button.setAttribute('aria-pressed', n === name)
    const { title = spaced(name), when = '', parts = [] } = WHAT[name] || {}
    all.replaceChildren(); shown = []
    html(all, 'h2', { textContent: title })
    html(all, 'p', { textContent: when })
    for (const [heading, words] of parts) {
      const part = html(all, 'section', { className: 'moves' })
      if (heading) html(part, 'h3', { textContent: heading })
      for (const { key, move: made } of listed(words, normal)) made ? move(part, moves.get(made)) : number(part, key)
    }
    if (name === 'Director') {
      html(all, 'h3', { textContent: 'What it has learned about them tonight' })
      for (const [key, name_, title_] of HABITS) {
        const label = html(all, 'label', { className: 'rule' })
        html(label, 'span', { textContent: name_ }); html(label, 'small', { textContent: title_ })
        const meter = html(label, 'meter', { min: 0, max: 1, value: 0 })
        shown.push({ say() {}, draw() { meter.value = night()?.state.beast.hunt?.habits[key] || 0 } })
      }
    }
    panel.scrollTop = 0
    say(); draw()
  }

  function say() {
    const some = Object.keys(rules.tune).length > 0
    said.textContent = some ? `Changed: ${changes(', ')}` : ''
    buttons.hidden = !some
    for (const restore of fresh) restore()
    for (const one of shown) one.say()
  }

  // ---------------------------------------------------------------- Now
  let told
  function draw() {
    const S = night()?.state, h = S && !S.over ? S.beast.hunt : undefined
    if (!S) return
    if (!tree.children.length) { // its rows, from the monster itself
      for (const name of night().hunter.monster.jobs()) row(tree, name)
      return pick(h?.job || 'Chase')
    }
    const awake = Object.values(S.jobs).reduce((sum, j) => sum + j.time, 0)
    for (const [name, { el, share, bar, steps }] of rows) {
      const on = ALWAYS.includes(name) ? undefined : h?.job === name, is = !h ? name === 'Director' && !S.over && 'Asleep' : on !== false && WHAT[name]?.now?.(h), now = [is].flat()
      if (on !== undefined) {
        el.classList.toggle('on', on); el.classList.toggle('scares', on && h.scaring)
        const part = awake ? (S.jobs[name]?.time || 0) / awake : 0, text = part ? `${part < 0.01 ? '<1' : Math.round(part * 100)}%` : ''
        if (share.textContent !== text) { share.textContent = text; share.title = 'Of the time it has been awake tonight'; bar.style.width = `${part * 100}%` }
      }
      for (const id in steps) steps[id].classList.toggle('on', now.includes(id))
    }
    const strength = h ? `${Math.round(100 * h.config.get('Strength'))}% strong` : '', { share } = rows.get('Director')
    if (share.textContent !== strength) share.textContent = strength
    const last = S.turns.at(-1)
    if (told !== last || !last) {
      told = last
      past.replaceChildren()
      for (const { time, job, what } of S.turns.slice(-6).reverse()) html(past, 'li', { textContent: `${clock(time)}  ${WHAT[job]?.title || spaced(job)}${moves.has(what) ? `: ${moves.get(what).title.toLowerCase()}` : ''}` })
      if (!last) html(past, 'li', { textContent: 'None yet: it is asleep.' })
    }
    for (const one of shown) one.draw(h?.config)
  }
  return { top, say, draw, pick, tune, changes: () => changes(', '), get picked() { return picked } }
}
