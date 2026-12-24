// Checks the monster's page (monster_page.mjs) against the monster itself:  node tools/level-viewer/check_monster_page.mjs
// Every job of its behavior tree is described, every number and move has exactly one place, each can be changed in the
// running monster, and changing one leaves everything else alone.
import fs from 'node:fs'
import { createHunter, FILES, lairOf } from './hunter.mjs'
import { artList, G, museum } from './make_level.mjs'
import { ALWAYS, WHAT, listed, pairOf, rangeOf } from './monster_page.mjs'
import { FROM, PRESETS, middleOf, numbersOf, placeOf } from './night.mjs'

const SRC = new URL('../../src/', import.meta.url), texts = files => Object.fromEntries(files.map(f => [f, fs.readFileSync(new URL(f, SRC), 'utf8')]))
let wrong = 0
const need = (ok, say) => { if (!ok) { wrong++; console.log(`WRONG: ${say}`) } }
const numbers = numbersOf(texts(FROM)), own = numbers.presets.Normal.hunt, keys = Object.keys(own)

// ---- A place for everything, and everything once
const places = new Map(), moves = new Map()
for (const [name, { title, when, steps, now, parts }] of Object.entries(WHAT)) {
  need(title && when && parts?.length, `${name} lacks its title, when or parts`)
  need(!steps === !now, `${name} has steps but no way to tell which, or the other way round`)
  for (const [, words] of parts) for (const word of words.split(' ')) {
    const found = listed(word, own)
    need(found.length && (word[0] !== '*' || numbers.moves.some(g => g.list.some(m => m.name === word.slice(1)))), `${name}: there is no ${word}`)
    for (const { key, move } of found) { const map = key ? places : moves; map.set(key || move, [...map.get(key || move) || [], name]) }
  }
}
for (const key of keys.filter(k => !k.startsWith('Moves.'))) need(places.get(key)?.length === 1, `${key} is ${places.has(key) ? `at ${places.get(key).join(' and ')}` : 'on no page'}`)
for (const { list } of numbers.moves) for (const { name } of list) need(moves.get(name)?.length === 1, `the move ${name} is ${moves.has(name) ? `at ${moves.get(name).join(' and ')}` : 'on no page'}`)
const FIELDS = ['On', 'Share', 'From', 'Rest', 'After.Count', 'After.Minutes', 'Learn.Times']
for (const key of keys.filter(k => k.startsWith('Moves.'))) need(FIELDS.includes(key.split('.').slice(2).join('.')), `${key} can't be changed on the page`)

// ---- Sliders reach every preset's value; pairs are pairs
for (const key of places.keys()) {
  const { min, max, step } = rangeOf(key, own[key])
  for (const preset of PRESETS) { const v = numbers.presets[preset].hunt[key]; need(['Strength', 'SightWide', 'TerrorFirst', 'Grudge'].includes(key) || v >= min - 1e-9 && v <= max + 1e-9 && step > 0 && max > min, `${key}: ${v} (${preset}) is not from ${min} to ${max}`) }
  const pair = pairOf(key, own)
  if (pair) need(pair.low ? own[key] <= own[pair.other] : own[key] >= own[pair.other], `${key} and ${pair.other} are the wrong way round`)
}

// ---- In the running monster
const L = museum(22, 10, await artList()), sources = texts(FILES), place = placeOf(L, G.PROPS, lairOf(L, G.PROPS, G.CRAFTS, sources)), hunter = createHunter(place, { preset: 'Normal', seed: 1, crew: 1 })
const jobs = hunter.monster.jobs()
for (const job of jobs) need(WHAT[job] && !ALWAYS.includes(job), `the job ${job} is not described`)
for (const name of Object.keys(WHAT)) need(ALWAYS.includes(name) || jobs.includes(name), `there is no job ${name}`)
const config = hunter.monster.hunt().config, at = (key, from = config) => key.split('.').reduce((o, k) => o?.get(+k || k), from)
hunter.strength(1, 1)
const before = new Map(keys.map(k => [k, at(k)]))
for (const key of keys) {
  const was = at(key), value = typeof was === 'boolean' ? !was : was * 1.5 + 0.01
  hunter.tune(key, value)
  need(at(key) === value, `${key} stays ${at(key)} when set to ${value}`)
  hunter.tune(key, own[key])
}
for (const key of keys) need(at(key) === before.get(key) || key === 'Strength', `${key} is ${at(key)} after all were set back, not ${before.get(key)}`)
// A list that is changed is this monster's alone.
hunter.tune('Cones.2.Range', 5)
need(createHunter(place, { preset: 'Normal', seed: 1, crew: 1 }).monster.hunt().config.get('Cones').get(2).get('Range') === own['Cones.2.Range'], 'a changed sight cone turns up in another monster')
// Its breather keeps its own leave, and what was set meanwhile counts after it.
hunter.wake(place.start)
hunter.calm(60); hunter.tune('LeaveGrace', 3)
need(at('LeaveGrace') === 65, `a changed LeaveGrace ends a breather (${at('LeaveGrace')})`)

// ---- Numbers no code reads any more
const code = fs.readdirSync(SRC, { recursive: true }).filter(f => f.endsWith('.lua') && !f.endsWith('HuntConfig.lua')).map(f => fs.readFileSync(new URL(f, SRC), 'utf8')).filter(t => /[cC]onfig/.test(t)).join('\n')
const read = key => new RegExp(`[.]${key}\\b|"${key}"`).test(code) || /(Min|Max)$/.test(key) && code.includes(`_between("${key.replace(/(Min|Max)$/, '')}")`) || /^(Pass|Around)Most$|^(Rush|Ease|Freeze)(Min|Max)$/.test(key) // by the name of the kind or spell
const idle = [...new Set([...places.keys()].map(k => k.split('.')[0]))].filter(k => !read(k))
if (idle.length) console.log(`No code reads: ${idle.join(', ')}. `)
need(idle.join() === 'PryReach', `${idle.join(', ')}: the page should say that no code uses it (SET)`)
console.log(wrong ? `${wrong} wrong` : `ok: ${jobs.length} jobs, ${places.size} numbers and ${moves.size} moves, each in one place, and each reaches the monster`)
process.exitCode = wrong ? 1 : 0
