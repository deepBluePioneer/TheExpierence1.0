// Runs the game's own Luau in JavaScript: a small reader that turns a module
// into a function, and the values and libraries that code works with. Only as
// much of Luau as the game's files use. Roblox itself is in roblox.mjs.
//
//   compile(source, file) -> run(R, G, script), which gives what the module returns
//
// A Luau function gives its value back as it is, or several as a Many.

// ---------------------------------------------------------------- Luau to JavaScript
const TOKEN = /\s+|--\[\[[\s\S]*?\]\]|--[^\n]*|([A-Za-z_]\w*)|(0x[\da-fA-F]+|\d+\.?\d*(?:e[+-]?\d+)?|\.\d+)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|(\.\.=|\.\.\.|[=~<>]=|\/\/=|\/\/|[-+*/%]=|->|::|\.\.|[-+*/%^#<>=(){}[\];:,.?|&])/y
const KEYWORDS = new Set('and break do else elseif end false for function if in local nil not or repeat return then true until while'.split(' '))
const POWER = { or: 1, and: 2, '<': 3, '>': 3, '<=': 3, '>=': 3, '~=': 3, '==': 3, '..': 4, '+': 5, '-': 5, '*': 6, '/': 6, '//': 6, '%': 6, '^': 8 }
const AXES = new Set(['X', 'Y', 'Z', 'Magnitude', 'Unit']) // read straight off a vector; a Table that has them hands them out (below its class)
const MATHS = new Set(['Dot', 'Cross', 'Lerp', 'VectorToWorldSpace', 'PointToWorldSpace', 'VectorToObjectSpace', 'PointToObjectSpace']) // only vectors and CFrames do these
const NAMED = { '+': 'plus', '-': 'minus', '*': 'times', '/': 'over', '//': 'floored', '%': 'mod', '^': 'pow', '..': 'join' }

export function compile(source, file) {
  const tokens = []
  const tokenise = (at, inText) => { // inText: up to the } that ends an expression in `...{here}...`; gives where it stopped
    for (let depth = 0; at < source.length;) {
      const from = at
      if (source[at] === '`') { // as ("..." .. tostring(here) .. "...")
        const push = (kind, text) => tokens.push({ kind, text, from })
        push('key', '(')
        for (at++, push('string', '""'); source[at] !== '`';) {
          push('key', '..')
          if (source[at] === '{') { push('name', 'tostring'); push('key', '('); at = tokenise(at + 1, true) + 1; push('key', ')') }
          else { const [plain] = /(?:\\.|[^\\`{])+/y[Symbol.match](source.slice(at)); push('string', `"${plain.replace(/"/g, '\\"')}"`); at += plain.length }
        }
        push('key', ')')
        at++
        continue
      }
      if (inText && source[at] === '}' && !depth) return at
      TOKEN.lastIndex = at
      const m = TOKEN.exec(source)
      if (!m) throw Error(`${file}: can't read "${source.slice(from, from + 30)}"`)
      at = TOKEN.lastIndex
      if (m[1]) tokens.push({ kind: KEYWORDS.has(m[1]) ? 'key' : 'name', text: m[1], from })
      else if (m[2]) tokens.push({ kind: 'number', text: m[2], from })
      else if (m[3]) tokens.push({ kind: 'string', text: m[3], from })
      else if (m[4]) { tokens.push({ kind: 'key', text: m[4], from }); depth += (m[4] === '{') - (m[4] === '}') }
    }
    return at
  }
  tokenise(0)
  tokens.push({ kind: 'end', text: '', from: source.length })
  let k = 0, scope = new Map([['script', { js: 'script' }]]), count = 0
  const is = text => tokens[k].kind === 'key' && tokens[k].text === text
  const take = text => is(text) && !!++k
  const fail = wanted => { throw Error(`${file}:${source.slice(0, tokens[k].from).split('\n').length}: expected ${wanted}, found "${tokens[k].text}"`) }
  const need = text => take(text) || fail(text)
  const word = () => tokens[k].kind === 'name' ? tokens[k++].text : fail('a name')
  const inner = work => { const kept = scope; scope = new Map(kept); const out = work(); scope = kept; return out }
  const declare = (name, known) => { const js = `${name}$${count++}`; scope.set(name, { js, ...known }); return js }

  function skipType() { // true: it is a plain number
    const from = k
    const closes = { '(': ')', '{': '}', '<': '>' }
    const balanced = () => { const end = closes[tokens[k++].text]; while (!is(end)) tokens[k].text in closes && tokens[k].kind === 'key' ? balanced() : k++; k++ }
    if (is('(') || is('{')) balanced()
    else {
      k++
      while (take('.')) k++
      if (is('(') || is('<')) balanced() // typeof(...), Name<...>
    }
    while (take('?'));
    if (take('->') || take('|') || take('&')) skipType()
    return k === from + 1 && tokens[from].text === 'number'
  }
  const typed = () => take(':') && skipType()

  // An expression is { js, many, num, bool }. many: a call, which can give several values
  // (a Many); num, bool: always a number, or true or false, so plain JavaScript will do.
  const one = e => e.many ? `R.first(${e.js})` : e.js
  // A named field: straight from a table, or by R.get from anything else (or if it isn't there).
  const field = (at, name) => /^[\w$]+$/.test(at) ? `(${at}.$${name} ?? R.get(${at}, "${name}"))` : `((T = ${at}).$${name} ?? R.get(T, "${name}"))`
  // The same for a place in a list.
  const numbered = (at, key) => /^[\w$]+$/.test(at) && /^[\w$]+$/.test(key) ? `(${at}.arr?.[${key > 0 ? key - 1 : `${key} - 1`}] ?? R.at(${at}, ${key}))` : `R.at(${at}, ${key})`
  const when = e => e.bool ? e.js : `R.is(${one(e)})`
  const list = all => all.map((e, n) => e.many && n === all.length - 1 ? `...R.all(${e.js})` : one(e)).join(', ')
  function expressions() { const all = [expression()]; while (take(',')) all.push(expression()); return all }
  function table() {
    need('{')
    const items = [], keyed = []
    while (!take('}')) {
      if (take('[')) { const key = one(expression()); need(']'); need('='); keyed.push(`[${key}, ${one(expression())}]`) }
      else if (tokens[k].kind === 'name' && tokens[k + 1].text === '=' && tokens[k + 1].kind === 'key') { const key = word(); k++; keyed.push(`["${key}", ${one(expression())}]`) }
      else items.push(expression())
      take(',') || take(';')
    }
    return { js: `R.table([${list(items)}], [${keyed.join(', ')}])` }
  }
  function body(own) { // of a function: its parameters, and all it does. own: the object it is a method of
    return inner(() => {
      if (is('<')) while (!take('>')) k++ // function name<T>(...)
      need('(')
      const names = own ? [declare('self')] : []
      while (!take(')')) {
        if (take('...')) { scope.set('...', { js: '$rest' }); names.push('...$rest') }
        else { const name = word(); names.push(declare(name, { num: typed() })) }
        take(',')
      }
      body.num = typed()
      const js = block()
      need('end')
      return `((${names.join(', ')}) => {${js}})`
    })
  }
  function primary() {
    const token = tokens[k]
    let e
    if (token.kind === 'number') { k++; return { js: String(Number(token.text)), num: true, plain: true } }
    if (token.kind === 'string') { k++; return { js: token.text.replace(/\\(\d{1,3})/g, (_, n) => `\\x${(+n).toString(16).padStart(2, '0')}`), plain: true } }
    if (take('nil')) return { js: 'undefined', plain: true }
    if (take('true')) return { js: 'true', plain: true, bool: true }
    if (take('false')) return { js: 'false', plain: true, bool: true }
    if (take('function')) return { js: body() }
    if (is('{')) return table()
    if (take('...')) return { js: 'R.many($rest)', many: true }
    if (take('if')) {
      const test = when(expression()); need('then')
      const yes = expression()
      let no
      if (is('elseif')) { tokens[k] = { ...tokens[k], text: 'if' }; no = primary() } else { need('else'); no = expression() }
      return { js: `(${test} ? ${one(yes)} : ${one(no)})`, num: yes.num && no.num, bool: yes.bool && no.bool }
    }
    if (take('(')) { const all = expression(); e = { ...all, js: `(${one(all)})`, many: false }; need(')') }
    else { const name = word(), known = scope.get(name); e = known ? { ...known } : { js: `G.${name}`, lib: !['game', 'workspace'].includes(name) && name } }
    for (;;) {
      if (take('.')) {
        const name = word(), at = one(e)
        e = AXES.has(name) ? { js: `${at}.${name}`, num: name !== 'Unit', at: [at, `"${name}"`] }
          : e.lib ? { js: `${at}.${name}`, num: e.lib === 'math' && ['pi', 'huge'].includes(name), gives: (e.lib === 'math' || e.lib === 'bit32' || e.lib === 'buffer' && ['readf32', 'readi16', 'readu16', 'readu8', 'len'].includes(name)) && 'num' }
          : { js: field(at, name), at: [at, `"${name}"`] }
      } else if (take('[')) { const by = expression(), key = one(by); need(']'); e = { js: by.num ? numbered(one(e), key) : `R.get(${one(e)}, ${key})`, at: [one(e), key] } }
      else if (is(':') && tokens[k + 1].kind === 'name' && ['(', '{'].includes(tokens[k + 2].text)) {
        k++
        const name = word(), args = passed()
        e = MATHS.has(name) ? { js: `${one(e)}.${name}(${args})`, num: name === 'Dot', call: true } : name === 'IsA' ? { js: `${one(e)}.IsA(${args})`, bool: true, call: true } : { js: `R.method(${[one(e), `"${name}"`, args].filter(Boolean).join(', ')})`, many: true }
      } else if (is('(') || is('{') || tokens[k].kind === 'string') e = { js: `${one(e)}(${passed()})`, many: !e.gives, num: e.gives === 'num', call: true }
      else return e
    }
  }
  function passed() { // a call's arguments
    if (is('{')) return table().js
    if (tokens[k].kind === 'string') return tokens[k++].text
    need('(')
    const all = is(')') ? [] : expressions()
    need(')')
    return list(all)
  }
  function unary() {
    if (take('not')) return { js: `!${when(expression(7))}`, bool: true }
    if (take('-')) { const e = expression(7); return e.num ? { js: `(-${e.js})`, num: true, plain: e.plain } : { js: `R.minus(0, ${one(e)})` } }
    if (take('#')) return { js: `${one(expression(7))}.length`, num: true }
    let e = primary()
    while (take('::')) { const num = skipType(); e = { ...e, js: one(e), many: false, num: num || e.num } }
    return e
  }
  function expression(least = 0) {
    let left = unary()
    for (;;) {
      const op = tokens[k].kind === 'key' && tokens[k].text, power = POWER[op]
      if (!power || power <= least) return left
      k++
      const right = expression(op === '..' || op === '^' ? power - 1 : power), a = one(left), b = one(right), num = left.num && right.num
      if (op === 'and' || op === 'or') left = left.bool ? { js: `(${a} ${op === 'and' ? '&&' : '||'} ${b})`, bool: right.bool } : { js: `R.${op}(${a}, () => ${b})`, num: op === 'or' && num }
      else if (op === '==' || op === '~=') left = { js: left.plain || right.plain || num ? `(${a} ${op === '==' ? '===' : '!=='} ${b})` : `${op === '==' ? '' : '!'}R.same(${a}, ${b})`, bool: true }
      else if (power === 3) left = { js: `(${a} ${op} ${b})`, bool: true }
      else left = { js: num && '+-*/'.includes(op) ? `(${a} ${op} ${b})` : `R.${NAMED[op]}(${a}, ${b})`, num: num && op !== '..' }
    }
  }
  const store = (target, value) => target.at ? `R.set(${target.at.join(', ')}, ${value});` : `${target.js} = ${value};`

  function block() {
    let js = ''
    while (!is('end') && !is('else') && !is('elseif') && !is('until') && tokens[k].kind !== 'end') js += statement() + '\n'
    return js
  }
  function statement() {
    if (take(';')) return ''
    if (take('local')) {
      if (take('function')) { const name = word(), js = declare(name), made = body(); scope.get(name).gives = body.num && 'num'; return `const ${js} = ${made};` }
      const names = [], nums = []
      do { names.push(word()); nums.push(typed()) } while (take(','))
      const values = take('=') ? expressions() : []
      const one_ = names.length === 1 && values.length < 2
      if (names.length > 1 && names.length === values.length && !values.at(-1).many) // each its own
        return `let ${names.map((n, at) => `${declare(n, { num: nums[at] || values[at].num, gives: values[at].gives })} = ${one(values[at])}`).join(', ')};`
      const js = values.length ? one_ ? one(values[0]) : values.length === 1 && values[0].many ? `R.all(${values[0].js})` : `[${list(values)}]` : one_ ? 'undefined' : '[]'
      return one_ ? `let ${declare(names[0], { num: nums[0] || values[0]?.num, gives: values[0]?.gives })} = ${js};` : `let [${names.map((n, at) => declare(n, { num: nums[at] })).join(', ')}] = ${js};`
    }
    if (take('if')) {
      let js = `if (${when(expression())}) {`
      need('then')
      js += inner(block) + '}'
      for (;;) {
        if (take('elseif')) { js += ` else if (${when(expression())}) {`; need('then'); js += inner(block) + '}' }
        else if (take('else')) { js += ` else {${inner(block)}}`; need('end'); return js }
        else { need('end'); return js }
      }
    }
    if (take('while')) { const test = when(expression()); need('do'); const js = `while (${test}) {${inner(block)}}`; need('end'); return js }
    if (take('repeat')) return inner(() => { const js = block(); need('until'); return `for (;;) {${js} if (${when(expression())}) break;}` })
    if (take('do')) { const js = `{${inner(block)}}`; need('end'); return js }
    if (take('for')) return inner(() => {
      const names = [word()]
      typed()
      if (take('=')) {
        const given = expressions(), [from, to, by] = given.map(one), n = `n${count++}`, step = `s${count++}`, last = `e${count++}`
        need('do')
        const js = `for (let ${n} = ${from}, ${last} = ${to}, ${step} = ${by || 1}; ${!by ? `${n} <= ${last}` : `${step} > 0 ? ${n} <= ${last} : ${n} >= ${last}`}; ${n} += ${step}) { let ${declare(names[0], { num: true })} = ${n}; ${block()}}`
        need('end')
        return js
      }
      while (take(',')) { names.push(word()); typed() }
      need('in')
      const over = one(expression())
      need('do')
      const at = `c${count++}`, [key, value] = names.map(n => declare(n))
      const js = `for (const ${at} = R.each(${over}); ${at}.next();) { let ${key} = ${at}.key${value ? `, ${value} = ${at}.value` : ''}; ${block()}}`
      need('end')
      return js
    })
    if (take('return')) { // one value goes back as it is, several as a Many
      const all = is('end') || is('else') || is('elseif') || is('until') || is(';') || tokens[k].kind === 'end' ? [] : expressions()
      take(';')
      return all.length > 1 ? `return R.many([${list(all)}]);` : `return ${all.length ? all[0].js : ''};`
    }
    if (take('break')) return 'break;'
    if (take('function')) {
      let at = scope.get(word()).js
      for (;;) {
        const own = !take('.') && need(':'), name = word()
        if (is('(') || is('<')) return `R.set(${at}, "${name}", ${body(own)});`
        at = field(at, name)
      }
    }
    if (tokens[k].kind === 'name' && tokens[k].text === 'continue' && tokens[k + 1].text !== '=') { k++; return 'continue;' }
    if (tokens[k].kind === 'name' && ['export', 'type'].includes(tokens[k].text) && tokens[k + 1].kind === 'name') { if (word() === 'export') k++; word(); need('='); skipType(); return '' }
    const targets = [primary()]
    if (targets[0].many || targets[0].call) return targets[0].js + ';'
    while (take(',')) targets.push(primary())
    for (const op of ['+', '-', '*', '/', '//', '%', '..']) if (take(op + '=')) {
      const by = expression()
      return store(targets[0], targets[0].num && by.num && op !== '%' && op !== '..' && op !== '//' ? `(${targets[0].js} ${op} ${by.js})` : `R.${NAMED[op]}(${targets[0].js}, ${one(by)})`)
    }
    need('=')
    const values = expressions()
    if (targets.length === 1) return store(targets[0], one(values[0]))
    const kept = `v${count++}`
    return `{ const ${kept} = [${list(values)}]; ${targets.map((t, n) => store(t, `${kept}[${n}]`)).join(' ')} }`
  }
  const js = block()
  if (tokens[k].kind !== 'end') fail('the end')
  return new Function('R', 'G', 'script', `let T; ${js}\n//# sourceURL=${file}.js`)
}

// ---------------------------------------------------------------- Values
export class Many { constructor(all) { this.all = all } }
const many = all => new Many(all)

// Values by number, for keys that aren't 1, 2, 3...: much quicker than a Map at big ones.
class Numbers {
  constructor(room = 16) { this.keys = new Float64Array(room).fill(NaN); this.values = Array(room).fill(undefined); this.used = 0; this.live = 0 }
  find(key) {
    const { keys } = this, last = keys.length - 1
    let h = Math.imul(key ^ Math.imul(key / 4294967296, 0x9E3779B1), 0x85EBCA6B)
    for (h = (h ^ h >>> 15) & last; keys[h] !== key && keys[h] === keys[h]; h = h + 1 & last);
    return h
  }
  get(key) { return this.values[this.find(key)] }
  set(key, value) {
    const h = this.find(key), old = this.values[h]
    if (this.keys[h] !== key) {
      if (value === undefined) return
      if (this.used * 2 >= this.keys.length) { // full of keys, many of them maybe gone: start over
        const { keys, values } = this
        Object.assign(this, new Numbers(Math.max(16, 2 ** Math.ceil(Math.log2(this.live * 4 + 1)))))
        keys.forEach((k, n) => { if (values[n] !== undefined) this.set(k, values[n]) })
        return this.set(key, value)
      }
      this.keys[h] = key
      this.used++
    }
    this.live += (value !== undefined) - (old !== undefined)
    this.values[h] = value
  }
}

export class Table {
  arr = [] // 1, 2, 3...
  numbers = undefined // other numbers
  map = undefined // every other key but names, which are kept on the table itself, as $name: the quickest to read
  meta = undefined // what it falls back on (a metatable's __index)
  version = 0 // of arr
  get length() { return this.arr.length }
  own(key) {
    if (typeof key === 'string') return this['$' + key]
    if (typeof key !== 'number') return this.map?.get(key)
    const { arr } = this
    return key >= 1 && key <= arr.length ? arr[key - 1] : this.numbers?.get(key)
  }
  get(key) {
    const v = this.own(key)
    return v !== undefined || !this.meta ? v : typeof this.meta === 'function' ? R.first(this.meta(this, key)) : R.get(this.meta, key)
  }
  set(key, value) {
    if (typeof key === 'string') { if (value === undefined) delete this['$' + key]; else this['$' + key] = value; return }
    if (typeof key !== 'number') { if (value === undefined) this.map?.delete(key); else (this.map ||= new Map()).set(key, value); return }
    const { arr, numbers } = this
    if (key >= 1 && key <= arr.length && Number.isInteger(key)) {
      this.version++
      arr[key - 1] = value
      if (value === undefined && key === arr.length) do arr.pop(); while (arr.length && arr.at(-1) === undefined)
    } else if (key === arr.length + 1 && value !== undefined) {
      this.version++
      arr.push(value)
      if (!numbers?.live) return
      numbers.set(key, undefined)
      for (let v; (v = numbers.get(arr.length + 1)) !== undefined;) { numbers.set(arr.length + 1, undefined); arr.push(v) }
    } else if (value !== undefined) (this.numbers ||= new Numbers()).set(key, value)
    else numbers?.set(key, undefined)
  }
  names() { return Object.keys(this).filter(k => k[0] === '$') }
  clear() { this.arr.length = 0; this.map?.clear(); this.numbers = undefined; for (const k of this.names()) delete this[k]; this.version++ }
  list() { return [...this.arr] }
  entries() { return [...this.arr.map((v, n) => [n + 1, v]).filter(e => e[1] !== undefined), ...this.numbers ? [...this.numbers.keys].map((k, n) => [k, this.numbers.values[n]]).filter(e => e[1] !== undefined) : [], ...this.map || [], ...this.names().map(k => [k.slice(1), this[k]])] }
}
for (const name of AXES) Object.defineProperty(Table.prototype, name, { get() { return this.get(name) } })
export const table = (items = [], keyed = []) => {
  const made = new Table()
  if (items.includes(undefined)) items.forEach((v, n) => v !== undefined && made.set(n + 1, v))
  else made.arr = items
  for (const [key, v] of keyed) if (v !== undefined) made.set(key, v)
  return made
}
class Cursor { // goes over a table, which may change on the way
  at = 0; number = 0; rest = undefined; names = undefined; named = 0; key = undefined; value = undefined
  constructor(over) { this.over = over }
  next() {
    const { arr, map, numbers } = this.over
    while (this.at < arr.length) if ((this.value = arr[this.at++]) !== undefined) { this.key = this.at; return true }
    while (numbers && this.number < numbers.keys.length) if ((this.value = numbers.values[this.number++]) !== undefined) { this.key = numbers.keys[this.number - 1]; return true }
    if (map && !this.names) {
      const { done, value } = (this.rest ||= map.entries()).next()
      if (!done) { [this.key, this.value] = value; return true }
    }
    this.names ||= this.over.names()
    while (this.named < this.names.length) {
      const name = this.names[this.named++]
      if ((this.value = this.over[name]) !== undefined) { this.key = name.slice(1); return true }
    }
    return false
  }
}

const NONE = Object.freeze([])
export const R = {
  table, many,
  is: v => v !== undefined && v !== false,
  first: v => v instanceof Many ? v.all[0] : v,
  all: v => v instanceof Many ? v.all : v === undefined ? NONE : [v],
  and: (a, b) => a === undefined || a === false ? a : b(),
  or: (a, b) => a === undefined || a === false ? b() : a,
  same: (a, b) => a === b || !!a?.same?.(b),
  each: v => { if (v instanceof Table) return new Cursor(v); throw Error(`nothing to go over: ${v}`) },
  get(o, key) {
    if (o instanceof Table) return o.get(key)
    if (o === undefined) throw Error(`no "${String(key)}" of nil`)
    return o.read ? o.read(key) : o[key]
  },
  at(o, n) { const v = o instanceof Table && n >= 1 && n <= o.arr.length ? o.arr[n - 1] : undefined; return v === undefined ? R.get(o, n) : v },
  set(o, key, v) { if (o instanceof Table) o.set(key, v); else if (o.write) o.write(key, v); else o[key] = v },
  method(o, name, ...all) {
    if (o instanceof Table) {
      const f = o.get(name)
      if (typeof f !== 'function') throw Error(`no method "${name}"`)
      return f(o, ...all)
    }
    if (typeof o === 'string') return strings[name](o, ...all)
    if (typeof o?.[name] !== 'function') throw Error(`no method "${name}" on ${text(o)}`)
    return o[name](...all)
  },
  plus: (a, b) => typeof a === 'number' ? a + b : a.plus(b),
  minus: (a, b) => typeof b === 'number' ? a - b : a === 0 ? b.by(-1) : a.plus(b.by(-1)),
  times: (a, b) => typeof a === 'number' ? typeof b === 'number' ? a * b : b.by(a) : typeof b === 'number' ? a.by(b) : a.times(b),
  over: (a, b) => typeof a === 'number' ? a / b : a.by(1 / b),
  floored: (a, b) => Math.floor(a / b), mod: (a, b) => a - Math.floor(a / b) * b, pow: (a, b) => a ** b,
  join: (a, b) => text(a) + text(b),
}

// ---------------------------------------------------------------- Libraries
export const text = v => v === undefined ? 'nil' : v instanceof Table ? 'table' : v?.said ? v.said() : String(v)
const pattern = p => new RegExp(p.replace(/%a/g, '[A-Za-z]').replace(/%l/g, '[a-z]').replace(/%u/g, '[A-Z]').replace(/%d/g, '\\d').replace(/%w/g, '\\w').replace(/%s/g, '\\s').replace(/%(\W)/g, '\\$1'))
const strings = {
  match: (s, p) => { const m = s.match(pattern(p)); return m ? m.length > 1 ? many(m.slice(1)) : m[0] : undefined },
  gsub: (s, p, to) => s.replace(new RegExp(pattern(p), 'g'), typeof to === 'string' ? to.replace(/%(\d)/g, '$$$1') : to),
  format: (s, ...all) => s.replace(/%(0?\d*)(?:\.(\d))?([sdf])/g, (_, wide, digits, kind) => { const v = all.shift(); return (kind === 's' ? text(v) : kind === 'f' ? v.toFixed(digits) : String(v)).padStart(+wide || 0, '0') }),
  char: (...codes) => String.fromCharCode(...codes),
  byte: (s, at = 1, to = at) => at === to ? s.charCodeAt(at - 1) : many([...s.slice(at - 1, to)].map(c => c.charCodeAt(0))), split: (s, by = ',') => table(s.split(by)),
  find: (s, p, from = 1, plain) => { const at = plain ? s.indexOf(p, from - 1) : s.slice(from - 1).search(pattern(p)); return at < 0 ? undefined : at + (plain ? 1 : from) }, sub: (s, from, to = s.length) => s.slice(from < 0 ? from : from - 1, to < 0 ? s.length + to + 1 : to),
  lower: s => s.toLowerCase(), upper: s => s.toUpperCase(), rep: (s, n) => s.repeat(n),
}

// Ken Perlin's noise, as math.noise is.
const MIX = [151,160,137,91,90,15,131,13,201,95,96,53,194,233,7,225,140,36,103,30,69,142,8,99,37,240,21,10,23,190,6,148,247,120,234,75,0,26,197,62,94,252,219,203,117,35,11,32,57,177,33,88,237,149,56,87,174,20,125,136,171,168,68,175,74,165,71,134,139,48,27,166,77,146,158,231,83,111,229,122,60,211,133,230,220,105,92,41,55,46,245,40,244,102,143,54,65,25,63,161,1,216,80,73,209,76,132,187,208,89,18,169,200,196,135,130,116,188,159,86,164,100,109,198,173,186,3,64,52,217,226,250,124,123,5,202,38,147,118,126,255,82,85,212,207,206,59,227,47,16,58,17,182,189,28,42,223,183,170,213,119,248,152,2,44,154,163,70,221,153,101,155,167,43,172,9,129,22,39,253,19,98,108,110,79,113,224,232,178,185,112,104,218,246,97,228,251,34,242,193,238,210,144,12,191,179,162,241,81,51,145,235,249,14,239,107,49,192,214,31,181,199,106,157,184,84,204,176,115,121,50,45,127,4,150,254,138,236,205,93,222,114,67,29,24,72,243,141,128,195,78,66,215,61,156,180]
const mixed = n => MIX[n & 255], fade = t => t * t * t * (t * (t * 6 - 15) + 10), blend = (t, a, b) => a + t * (b - a)
const slope = (hash, x, y, z) => { const h = hash & 15, u = h < 8 ? x : y, v = h < 4 ? y : h === 12 || h === 14 ? x : z; return (h & 1 ? -u : u) + (h & 2 ? -v : v) }
function noise(x, y = 0, z = 0) {
  const X = Math.floor(x), Y = Math.floor(y), Z = Math.floor(z)
  x -= X; y -= Y; z -= Z
  const u = fade(x), v = fade(y), w = fade(z), A = mixed(X) + Y, B = mixed(X + 1) + Y, AA = mixed(A) + Z, AB = mixed(A + 1) + Z, BA = mixed(B) + Z, BB = mixed(B + 1) + Z
  return blend(w, blend(v, blend(u, slope(mixed(AA), x, y, z), slope(mixed(BA), x - 1, y, z)), blend(u, slope(mixed(AB), x, y - 1, z), slope(mixed(BB), x - 1, y - 1, z))),
    blend(v, blend(u, slope(mixed(AA + 1), x, y, z - 1), slope(mixed(BA + 1), x - 1, y, z - 1)), blend(u, slope(mixed(AB + 1), x, y - 1, z - 1), slope(mixed(BB + 1), x - 1, y - 1, z - 1))))
}

const nextOf = (t, key) => {
  const all = t.entries(), at = key === undefined ? 0 : all.findIndex(e => e[0] === key) + 1
  return all[at] && many(all[at])
}
const fail = why => { throw Object.assign(Error(text(why)), { told: true, why }) } // the code's own error(...), not a fault in it
export const LIBRARIES = {
  math: {
    ...Object.fromEntries(['floor', 'ceil', 'max', 'min', 'abs', 'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'atan2', 'sqrt', 'exp', 'sign'].map(name => [name, Math[name]])),
    pi: Math.PI, huge: Infinity, noise, rad: v => v * Math.PI / 180, deg: v => v * 180 / Math.PI, log: (v, base) => base ? Math.log(v) / Math.log(base) : Math.log(v),
    clamp: (v, least, most) => v < least ? least : v > most ? most : v, round: v => Math.sign(v) * Math.round(Math.abs(v)),
    random: (a, b) => a === undefined ? Math.random() : b === undefined ? 1 + Math.floor(Math.random() * a) : a + Math.floor(Math.random() * (b - a + 1)),
  },
  table: {
    insert(t, at, v) { if (v === undefined) t.set(t.length + 1, at); else { t.arr.splice(at - 1, 0, v); t.version++ } },
    remove(t, at = t.length) { t.version++; return at < 1 || at > t.length ? undefined : t.arr.splice(at - 1, 1)[0] },
    concat: (t, by = '', from = 1, to = t.arr.length) => t.arr.slice(from - 1, to).map(text).join(by), clear: t => t.clear(), freeze: t => t, unpack: t => many(t.arr), find: (t, v) => { const at = t.arr.indexOf(v); return at < 0 ? undefined : at + 1 },
    clone: t => { const made = new Table(); made.arr = [...t.arr]; if (t.map) made.map = new Map(t.map); for (const [k, v] of t.numbers ? t.entries() : []) if (typeof k === 'number' && (k > t.length || k < 1 || k % 1)) made.set(k, v); for (const k of t.names()) made[k] = t[k]; made.meta = t.meta; return made },
    move(from, a, b, to, into = from) { const all = from.arr.slice(a - 1, b); all.forEach((v, n) => into.set(to + n, v)); return into },
    create: (n, v) => table(v === undefined ? [] : Array(n).fill(v)),
    sort(t, before) { t.arr.sort((a, b) => before ? R.is(R.first(before(a, b))) ? -1 : R.is(R.first(before(b, a))) ? 1 : 0 : a < b ? -1 : a > b ? 1 : 0); t.version++ },
  },
  string: strings,
  bit32: { // whole numbers from 0 to 2^32
    band: (...all) => all.reduce((a, b) => a & b) >>> 0, bor: (...all) => all.reduce((a, b) => a | b) >>> 0, bxor: (...all) => all.reduce((a, b) => a ^ b) >>> 0,
    bnot: v => ~v >>> 0, lshift: (v, n) => n > 31 ? 0 : v << n >>> 0, rshift: (v, n) => n > 31 ? 0 : v >>> n,
  },
  buffer: { create: n => new DataView(new ArrayBuffer(n)), writef32: (b, at, v) => b.setFloat32(at, v, true), writeu32: (b, at, v) => b.setUint32(at, v, true), readf32: (b, at) => b.getFloat32(at, true), writei16: (b, at, v) => b.setInt16(at, v, true), readi16: (b, at) => b.getInt16(at, true), writeu16: (b, at, v) => b.setUint16(at, v, true), readu16: (b, at) => b.getUint16(at, true), writeu8: (b, at, v) => b.setUint8(at, v), readu8: (b, at) => b.getUint8(at), len: b => b.byteLength },
  tostring: text, tonumber: v => v === undefined || v === '' || typeof v === 'boolean' || isNaN(v) ? undefined : Number(v),
  pairs: t => t, ipairs: t => t, next: nextOf, type: v => v instanceof Table ? 'table' : v === undefined ? 'nil' : typeof v === 'object' ? 'userdata' : typeof v,
  typeof: v => v === undefined ? 'nil' : v instanceof Table ? 'table' : typeof v === 'object' ? v.kind || 'userdata' : typeof v,
  setmetatable: (t, meta) => { t.meta = meta.get('__index'); return t },
  error: fail, assert: (v, why) => R.is(v) ? v : fail(why ?? 'assertion failed!'),
  pcall(f, ...all) {
    try { return many([true, ...R.all(f(...all))]) } catch (e) { if (!e.told) console.error(e); return many([false, e.why ?? e.message]) }
  },
}
