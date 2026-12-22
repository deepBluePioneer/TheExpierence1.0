// Checks how the ball monster fits its test level (proving_grounds.json):
//     node check_proving_grounds.mjs
import fs from 'node:fs'
import * as rules from './proving_rules.mjs'
const data = JSON.parse(fs.readFileSync(new URL('./proving_grounds.json', import.meta.url)))
const parts = rules.solids(data), offset = rules.stands(data.config), tall = offset + rules.RADIUS
const inside = (point, but) => parts.reduce((deep, p) => p === but ? deep : Math.max(deep, rules.RADIUS - rules.away(p, point)), 0)
const deepest = (points, but) => rules.trackOf(points, data.config, offset).reduce((deep, { p }) => Math.max(deep, inside(p, but)), 0)
let wrong = 0
const say = (bad, text) => { if (bad) wrong++; console.log(`${bad ? 'WRONG' : 'ok   '} ${text}`) }

const extent = p => { const m = p.turn || [1, 0, 0, 0, 1, 0, 0, 0, 1]; return [0, 1, 2].map(k => [0, 1, 2].reduce((sum, a) => sum + Math.abs(m[a * 3 + k]) * p.size[a] / 2, 0)) }
const groups = Map.groupBy(parts, p => p.group), crossing = []
for (const [a, some] of groups) for (const [b, others] of groups) if (a < b) {
  if (some.some(p => others.some(q => { const [h, i] = [extent(p), extent(q)]; return h.every((v, k) => Math.abs(p.at[k] - q.at[k]) < v + i[k] - 0.01) }))) crossing.push(`${a} and ${b}`)
}
say(crossing.length, `stations with parts in each other: ${crossing.join(', ') || 'none'}`)
for (const { name, order, group, at: [x, , z] } of data.stations) {
  const deep = inside([x, rules.floorAt(parts, [x, 6, z]) + offset, z]), low = rules.headroom(parts, group)
  say(deep > 0.05 || low < tall, `${order} ${name}: on its pad the body is ${deep.toFixed(2)} studs into something; ceiling ${low === Infinity ? 'open' : low.toFixed(1)}, ball ${tall.toFixed(1)} tall`)
}
const deep = data.routes.map(r => ({ ...r, deep: deepest(r.points) }))
for (const made of ['hand', 'builder']) {
  const all = deep.filter(r => r.made === made), bad = all.filter(r => r.deep > 0.5)
  say(bad.length, `climb routes made by ${made}: ${bad.length} of ${all.length} take the body more than 0.5 studs into a wall, ${Math.max(...all.map(r => r.deep)).toFixed(2)} at most`)
}
const out = deepest(rules.escapeOf(data), rules.cageOf(data).front)
say(out > 0.6, `the way out of the cage takes the body ${out.toFixed(2)} studs into the plinth`)
// The viewer's own cabinets: flush with a wall, in nothing else, and in no way of the ball that is still open.
const cabinets = rules.cabinetsOf(data), shut = new Set(cabinets.flatMap(c => c.closes))
const clipped = cabinets.filter(c => parts.some(p => { const [h, i] = [extent(c), extent(p)]; return h.every((v, k) => Math.abs(c.at[k] - p.at[k]) < v + i[k] - 0.01) }))
const blocked = data.routes.filter(r => !shut.has(r) && r.points.some(p => cabinets.some(c => rules.away(c, p.slice(0, 3).map((v, k) => v + p[3 + k] * offset)) < rules.RADIUS)))
say(cabinets.length !== 3 || clipped.length || blocked.length || [...shut].some(r => r.made === 'hand'), `cabinets: ${cabinets.length}, ${clipped.length} in something, ${blocked.length} open climb routes blocked, ${shut.size} closed for them`)
console.log(wrong ? `${wrong} things to fix, all in the game's own level` : 'all fits')
