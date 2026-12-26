// Every check from one command, sharing the Mac's cores: nothing waits for a free core, nothing fights for one.
//   node check_all.mjs              quick: every check, on a few museums and its cheaper parts (about a minute and a half)
//   node check_all.mjs full         all of every check, as before a commit (about 13 minutes)
//   node check_all.mjs changed      quick, and only the checks that the files changed since the last commit can break
//   node check_all.mjs full changed
//   node check_all.mjs walk map     only the checks with one of these words in their name
//   node check_all.mjs studio=file  also compares Studio's fingerprints in that file (tools/studio-checks/fingerprints.lua)
// A check's own output is kept in a folder it names at the end; what went wrong is shown.
import { spawn, execFileSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'

// What a check reads. A changed file under one of these can break it.
const MUSEUM = ['src/ServerStorage/Museum/', 'src/ReplicatedStorage/Shared/Grid', 'src/ReplicatedStorage/Shared/Egg', 'src/ReplicatedStorage/Shared/Map', 'generator.mjs', 'make_level.mjs', 'museum.mjs', 'drawing.mjs', 'scene.js', 'looks.mjs']
const MONSTER = ['src/ServerStorage/Components/', 'src/StarterPlayerScripts/Components/TentacleBall', 'src/ReplicatedStorage/Shared/Hunt', 'src/ReplicatedStorage/Shared/Nav', 'src/ReplicatedStorage/Shared/BallState', 'src/ReplicatedStorage/Shared/RouteHolder', 'src/ReplicatedStorage/CustomPackages/BehaviorTree', 'monster.mjs', 'nav.mjs', 'proving', 'hunter.mjs', 'hunt_words.mjs']
const NIGHT = ['night.mjs', 'sim.mjs', 'src/ReplicatedStorage/Shared/Restoration', 'src/ReplicatedStorage/Shared/Lives', 'src/ReplicatedStorage/Shared/Hatchling', 'src/ReplicatedStorage/Shared/Swarm', 'src/ReplicatedStorage/Shared/Machines/', 'hatchlings.mjs', 'hatchery.mjs', 'eggs.mjs', 'figure_view.mjs', 'things.mjs']
const MASCOT = ['tools/animatronic/', 'mascot_view.mjs', 'src/ReplicatedStorage/Shared/Mascot', 'src/ReplicatedStorage/Shared/Machines/'] // the Theater's cast: the teardown's models, drawn on the stage, and the game's copies of them
const CAST = ['cast.mjs', 'hatchery.mjs', 'CastMind', 'Shared/MascotConfig', 'WalkMap', 'CrawlMap', 'MuseumWays'] // what they do
const FIRE = ['burning.mjs', 'BurnConfig', 'BurnFeel', 'Shared/Scorch', 'FlameConfig', 'SwarmMind', 'night.mjs']
const ALL = ['luau.mjs', 'roblox.mjs', 'check_all.mjs'] // the Luau runner itself: everything

// Words from the names of the cheaper parts of the two long checks.
const HUNT_QUICK = ['sight:', 'hearing', 'touch', 'feeler', 'hiding', 'what it learns', 'only knows', 'lights:', 'limbs:', 'grab: fakes', 'to a hint', 'chase, lose', 'grabs whom', 'a noise brings', 'away:', 'ten minutes, Normal 1']
const NIGHT_QUICK = ['a small museum', 'the same seed', 'the list of moves', 'the museum is kept', 'nothing is lost', 'fierce and wild']

// name, file, what it reads, and its runs: quick and full. pool: it has workers of its own, and takes as many cores as it is given.
const one = (...args) => [args.map(String)], each = (seeds, rooms, form) => seeds.map(seed => form(seed, rooms).map(String))
const CHECKS = [
  { name: 'port', reads: MUSEUM, quick: one(1, 1, 15), full: [...each([1, 2, 3], 15, (s, r) => [s, s, r]), ...one(7, 7, 30)] },
  { name: 'clipping', reads: [...MUSEUM, ...MASCOT], quick: [...one(1, 15), ...one(7, 30)], full: [[], ...each([1, 2, 3, 4, 5, 6], 31, (s, r) => [s, r])] },
  { name: 'walk', reads: [...MUSEUM, 'walker.mjs', 'first_person.mjs'], quick: one(3, 8), full: [...one('draft'), ...one(3, 8), ...one(5, 15), ...one(7, 30)] },
  { name: 'map', reads: [...MUSEUM, 'map_view.mjs', 'avatar.mjs', 'MapModel.lua', 'MapPicture.lua'], quick: one(3, 3, 15), full: [...each([1, 2], 8, (s, r) => [s, s, r]), ...each([3, 4], 15, (s, r) => [s, s, r]), ...each([5, 7], 31, (s, r) => [s, s, r])] },
  { name: 'eggs', reads: [...MUSEUM, ...NIGHT], pool: 6, quick: one(1, 2, 31), full: one() },
  { name: 'hatchlings', reads: [...MUSEUM, ...NIGHT], pool: 6, quick: one(1, 2, 31), full: one() },
  { name: 'swarm', reads: [...MUSEUM, ...NIGHT], pool: 6, quick: one(12, 15), full: one() },
  { name: 'web', reads: [...NIGHT, 'WebStruggle', 'WebVeil', 'hatchery.mjs'], quick: one(), full: one() },
  { name: 'helmet', reads: ['Shared/Helmet', 'first_person.mjs'], quick: one(), full: one() },
  { name: 'wire', reads: [...MUSEUM, ...NIGHT], quick: one(), full: one() },
  { name: 'mascot', reads: [...MUSEUM, ...MASCOT], quick: one(), full: one() },
  { name: 'cast', reads: [...MUSEUM, ...CAST], quick: one(35, 10), full: [...each([7, 21], 30, (s, r) => [s, r]), ...one(35, 10), ...one(3, 12)] },
  { name: 'burn', reads: FIRE, quick: one(), full: one() },
  { name: 'hatchery', reads: ['tools/animatronic/'], quick: one(), full: one() },
  { name: 'machines', reads: ['tools/animatronic/', 'src/ReplicatedStorage/Shared/Machines/'], quick: one(), full: one() },
  { name: 'shells', reads: ['src/ReplicatedStorage/Shared/Machines/', 'MascotConfig', 'Hatchling'], quick: one(), full: one() },
  { name: 'locks', reads: MUSEUM, pool: 8, quick: one(16), full: one(120) },
  { name: 'monster', reads: MONSTER, pool: 4, quick: one(), full: one() },
  { name: 'monster_page', reads: [...MONSTER, ...MUSEUM, 'monster_page.mjs'], quick: one(), full: one() },
  { name: 'proving_grounds', reads: MONSTER, quick: one(), full: one() },
  { name: 'hunt', reads: MONSTER, pool: 8, quick: [HUNT_QUICK], full: one() },
  { name: 'museum', reads: [...MUSEUM, ...MONSTER], pool: 8, quick: one(3), full: one() },
  { name: 'night', reads: [...MUSEUM, ...MONSTER, ...NIGHT], pool: 8, quick: [NIGHT_QUICK], full: one() },
]

const here = new URL('.', import.meta.url), words = process.argv.slice(2)
const full = words.includes('full'), changed = words.includes('changed'), studio = words.find(w => w.startsWith('studio='))?.slice(7)
const wanted = words.filter(w => !['full', 'quick', 'changed'].includes(w) && !w.startsWith('studio='))

let checks = CHECKS.filter(c => !wanted.length || wanted.some(w => c.name.includes(w)))
if (changed) {
  const git = (...args) => execFileSync('git', args, { cwd: here, encoding: 'utf8' }).split('\n').filter(Boolean)
  const files = [...git('diff', '--name-only', 'HEAD', '--', '../..'), ...git('ls-files', '--others', '--exclude-standard', '--full-name', '../..')].filter(f => !f.endsWith('draft.lua') && !f.endsWith('.md'))
  const touches = reads => files.some(f => [...reads, ...ALL].some(r => f.includes(r)))
  checks = checks.filter(c => touches(c.reads))
  console.log(files.length ? `${files.length} files changed: ${checks.map(c => c.name).join(', ') || 'no check reads them'}` : 'nothing changed since the last commit')
}

const jobs = checks.flatMap(c => (full ? c.full : c.quick).map(args => ({ ...c, args, label: `${c.name}${args.length && !c.pool ? ` ${args.join(' ')}` : ''}` })))
if (studio && checks.some(c => c.name === 'port')) for (const [seeds, rooms] of [[[1, 3], 15], [[7, 7], 30]]) jobs.push({ name: 'port', args: [...seeds, rooms, studio].map(String), label: `port, against Studio, ${rooms} rooms` })

const cores = Math.max(2, os.availableParallelism() - 2), out = fs.mkdtempSync(`${os.tmpdir()}/checks-`), started = performance.now()
const waiting = [...jobs.filter(j => !j.pool), ...jobs.filter(j => j.pool).sort((a, b) => b.pool - a.pool)], failed = []
let busy = 0, running = 0

await new Promise(done => {
  const go = () => {
    for (let k = 0; k < waiting.length;) {
      // One core for a plain check. A pool takes what is free, once that is at least half of what it can use, or all there is.
      const job = waiting[k], free = cores - busy, takes = job.pool ? Math.min(job.pool, free) : 1
      if (free < 1 || (job.pool && takes < Math.min(job.pool, cores) / 2 && running)) { k++; continue }
      waiting.splice(k, 1)
      busy += takes
      running++
      const from = performance.now(), file = `${out}/${job.label.replace(/[^\w]+/g, '_')}.txt`, log = fs.openSync(file, 'w')
      spawn(process.execPath, ['--no-warnings', new URL(`check_${job.name}.mjs`, here).pathname, ...job.args], { cwd: here, env: { ...process.env, CHECK_WORKERS: String(takes) }, stdio: ['ignore', log, log] })
        .on('exit', code => {
          fs.closeSync(log)
          busy -= takes
          running--
          const text = fs.readFileSync(file, 'utf8').trim().split('\n'), took = `${Math.round((performance.now() - from) / 1000)} s`
          if (code) failed.push(job.label)
          console.log(`${code ? 'WRONG' : 'ok   '} ${job.label} (${took})${code ? `\n${text.filter(l => !l.startsWith('ok')).slice(-12).map(l => `        ${l.slice(0, 300)}`).join('\n')}` : `: ${text.at(-1).slice(0, 110)}`}`)
          waiting.length || running ? go() : done()
        })
    }
    if (!waiting.length && !running) done()
  }
  go()
})
console.log(`${failed.length ? `${failed.length} WRONG: ${failed.join(', ')}` : `all ${jobs.length} runs passed`} (${full ? 'full' : 'quick'}, ${Math.round((performance.now() - started) / 1000)} s, on ${cores} cores). Each one's output: ${out}`)
process.exitCode = failed.length ? 1 : 0
