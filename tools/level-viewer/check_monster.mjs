// Runs every behavior of the ball monster and checks it goes through its phases:
//     node check_monster.mjs
// Uses the viewer's changed files (monster/) where there are any, as the viewer does.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { createMonster, FILES } from './monster.mjs'
import { escapeOf } from './proving_rules.mjs'
// behavior, station, seconds at most, a player?, the phases it must go through in turn
const RUNS = [
  ['Wander', 'Pillars', 40, false, ['Idle', 'Wander', 'Idle|Hang']], ['Wander', 'Room', 40, false, ['Idle', 'Wander', 'Idle|Hang']],
  ['Reach', 'Pillars', 40, false, ['Rise', 'Snake', 'Hold', 'Retract', 'None']], ['Reach', 'Start', 20, true, ['Rise', 'Follow', 'Rear']],
  ['Grapple', 'Start', 25, true, ['Telegraph', 'Windup', 'Hold', 'Rip', 'None']], ['Caged', 'Cage', 15, true, ['Windup', 'Gap', 'Windup', 'Gap']],
  ['CageCrack', 'Cage', 15, false, ['Telegraph', 'Windup', 'Hold', 'Release', 'Rest', 'Telegraph']], ['CageBreak', 'Cage', 70, false, ['Rest', 'Telegraph', 'Breaking', 'Release', 'Broken']],
  ['CageEscape', 'Cage', 80, false, ['Breaking', 'Wait', 'Out', 'Free']],
]
const here = new URL('.', import.meta.url), read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
if (isMainThread) {
  let wrong = 0
  await Promise.all(RUNS.map((_, k) => new Promise(done => {
    const worker = new Worker(new URL(import.meta.url), { workerData: k })
    worker.on('message', ({ bad, text }) => { if (bad) wrong++; console.log(`${bad ? 'WRONG' : 'ok   '} ${text}`) }).on('error', e => { wrong++; console.log(`WRONG ${RUNS[k][0]} at ${RUNS[k][1]}: ${e.message}`) }).on('exit', done)
  })))
  console.log(wrong ? `${wrong} wrong` : 'every behavior runs as it should')
  process.exitCode = wrong ? 1 : 0
} else {
  const [behavior, station, most, player, wanted] = RUNS[workerData]
  const data = JSON.parse(fs.readFileSync(new URL('proving_grounds.json', here))), at = data.stations.find(s => s.name === station).at
  const monster = createMonster({ data, sources: Object.fromEntries(FILES.map(f => [f, read(f)])), behavior, at, player: player && [at[0], 0, at[2] + (station === 'Cage' ? 22 : 16)] })
  const seen = [], started = performance.now()
  let due = 0, time = 0, steps = 0
  while (time < most && due < wanted.length) {
    monster.step(1 / 60)
    time += 1 / 60
    steps++
    if (wanted[due].split('|').includes(monster.phase())) { seen.push(`${monster.phase()} ${time.toFixed(1)}`); due++ }
  }
  const lost = monster.limbs().filter(p => !p.props.CFrame.Position.all.every(Number.isFinite)).length, { X, Z } = monster.ball.props.CFrame.Position
  const [ex, , ez] = escapeOf(data).at(-1), off = behavior === 'CageEscape' ? Math.hypot(X - ex, Z - ez) : 0
  parentPort.postMessage({ bad: due < wanted.length || lost || off > 2, text: `${behavior} at ${station}: ${seen.join(', ')} s${due < wanted.length ? `, but no ${wanted[due]} in ${most} s` : ''}${lost ? `, ${lost} pieces lost` : ''}${off > 2 ? `, ${off.toFixed(1)} studs from where it should stop` : ''} (${((performance.now() - started) / steps).toFixed(1)} ms a step)` })
}
