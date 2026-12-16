// Which regular expressions can take time that grows faster than their
// input. V8's matcher backtracks: when a match fails, it tries every other
// way the pattern could have consumed the same characters. A pattern that
// can split one run of characters in many ways makes that search exponential
// or quadratic in the run's length.
//
// superLinear(source, flags) -> { growth, shape, part, pump } or null
//   growth  'exponential' or 'quadratic'
//   shape   'nested' (a repeat inside a repeat, (a+)+), 'alternation'
//           (alternatives that match the same text under a repeat, (.|\s)*),
//           'adjacent' (two repeats over the same characters side by side,
//           \d+\.?\d*, also through a group that only brackets a
//           sequence, .*(?:.*=.*)) or 'unanchored' (a pattern that starts with a repeat
//           and may start anywhere, \s+$)
//   Of several shapes in one pattern the worst is named: exponential
//   before quadratic, wherever each stands.
//   part    the text of the repeat it turns on
//   prefix, pump, end   the slow input: the prefix, then the pump many
//           times over, then a character the rest of the pattern refuses
//           (slowInput)
//
// The rules are structural and sound only in one direction: a pattern they
// name is slow on some input, as scripts/unit-test.js checks by running each
// on its pump; a slow pattern of a shape not listed here is not found.
// Bounded repeats ({1,30}), backreferences and lookarounds are not judged.

// What one-character atoms match is asked of the engine itself, over these
// characters, so classes and escapes are never interpreted here.
const SAMPLE = [...Array.from({ length: 128 }, (_, i) => String.fromCharCode(i)), 'é', ' ', '中'];
const ENDS = ['\u0000', '\n', '_', '!', 'x', ' '];
const PUMP_ORDER = [...'a1 _-.,/"\'<>@:;=+!x\t\n', ...SAMPLE];

class Unparsed extends Error {}

function parse(source, flags) {
  let i = 0;
  const sets = /[uv]/.test(flags);
  const classFlags = flags.replace(/[^iusv]/g, '');
  const peek = () => source[i];
  const charNode = (text) => {
    let re;
    try { re = new RegExp(`^(?:${text})$`, classFlags); } catch { throw new Unparsed(); }
    return { t: 'char', text, set: new Set(SAMPLE.filter((c) => re.test(c))) };
  };

  function alt() {
    const alts = [seq()];
    while (peek() === '|') { i++; alts.push(seq()); }
    return alts.length === 1 ? alts[0] : { t: 'alt', alts };
  }
  function seq() {
    const items = [];
    while (i < source.length && peek() !== '|' && peek() !== ')') {
      const start = i;
      let node = term();
      const q = quantifier();
      if (q) node = { t: 'quant', body: node, ...q, text: source.slice(start, i) };
      items.push(node);
    }
    return { t: 'seq', items };
  }
  function quantifier() {
    const c = peek();
    let min, max;
    if (c === '*') { min = 0; max = Infinity; i++; }
    else if (c === '+') { min = 1; max = Infinity; i++; }
    else if (c === '?') { min = 0; max = 1; i++; }
    else if (c === '{') {
      const m = /^\{(\d+)(?:(,)(\d*))?\}/.exec(source.slice(i));
      if (!m) return null;
      min = Number(m[1]);
      max = m[2] ? (m[3] === '' ? Infinity : Number(m[3])) : min;
      i += m[0].length;
    } else return null;
    if (peek() === '?') i++;
    return { min, max };
  }
  function term() {
    const c = source[i];
    if (c === '(') {
      i++;
      let look = false;
      if (source.startsWith('?:', i)) i += 2;
      else if (/^\?<?[=!]/.test(source.slice(i, i + 3))) { look = true; i += source[i + 1] === '<' ? 3 : 2; }
      else if (source.startsWith('?<', i)) { const end = source.indexOf('>', i); if (end < 0) throw new Unparsed(); i = end + 1; }
      else if (peek() === '?') throw new Unparsed();
      const body = alt();
      if (peek() !== ')') throw new Unparsed();
      i++;
      return look ? { t: 'assert' } : { t: 'group', body };
    }
    if (c === '[') {
      const start = i;
      let depth = 0;
      for (; i < source.length; i++) {
        if (source[i] === '\\') { i++; continue; }
        if (source[i] === '[' && (depth === 0 || sets)) depth++;
        else if (source[i] === ']' && --depth === 0) break;
      }
      if (i >= source.length) throw new Unparsed();
      i++;
      return charNode(source.slice(start, i));
    }
    if (c === '^' || c === '$') { i++; return { t: 'assert', edge: c }; }
    if (c === '.') { i++; return charNode('.'); }
    if (c === '\\') {
      const rest = source.slice(i);
      const m = /^\\(?:[bB]|[1-9]\d*|k<[^>]*>|[pP]\{[^}]*\}|x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|c[a-zA-Z]|[\s\S])/.exec(rest);
      if (!m) throw new Unparsed();
      i += m[0].length;
      if (/^\\[bB]$/.test(m[0])) return { t: 'assert', word: m[0] === '\\b' };
      if (/^\\(?:[1-9]|k<)/.test(m[0])) return { t: 'backref' };
      return charNode(m[0]);
    }
    i++;
    return charNode(/[\]{}/]/.test(c) ? `\\${c}` : c);
  }

  const root = alt();
  if (i < source.length) throw new Unparsed();
  return root;
}

const flat = (items) => items.flatMap((x) => (x.t === 'group' && x.body.t === 'seq' ? flat(x.body.items) : [x]));
const unbounded = (n) => n.t === 'quant' && n.max === Infinity;
const strip = (n) => { while (n.t === 'group' || (n.t === 'seq' && n.items.length === 1)) n = n.t === 'group' ? n.body : n.items[0]; return n; };

function nullable(n) {
  if (n.t === 'char' || n.t === 'backref') return false;
  if (n.t === 'assert') return true;
  if (n.t === 'group') return nullable(n.body);
  if (n.t === 'quant') return n.min === 0 || nullable(n.body);
  if (n.t === 'seq') return n.items.every(nullable);
  return n.alts.some(nullable);
}

// Every character some part of the node can consume.
function chars(n, out = new Set()) {
  if (n.t === 'char') for (const c of n.set) out.add(c);
  else if (n.t === 'group' || n.t === 'quant') chars(n.body, out);
  else if (n.t === 'seq') for (const x of n.items) chars(x, out);
  else if (n.t === 'alt') for (const x of n.alts) chars(x, out);
  return out;
}

// Whether the node can match a string made only of characters in the set
// (the empty string counts unless some is asked for).
function within(n, set, some = false) {
  if (n.t === 'char') { for (const c of n.set) if (set.has(c)) return true; return false; }
  if (n.t === 'backref') return false;
  if (n.t === 'assert') return !some;
  if (n.t === 'group') return within(n.body, set, some);
  if (n.t === 'quant') return (n.min === 0 && !some) || within(n.body, set, some);
  if (n.t === 'seq') return n.items.every((x) => within(x, set)) && (!some || n.items.some((x) => within(x, set, true)));
  return n.alts.some((x) => within(x, set, some));
}

const pumpOf = (set) => PUMP_ORDER.find((c) => set.has(c));
// The shortest text the node matches, from the set's characters if one is given.
function example(n, set = null) {
  if (n.t === 'char') return pumpOf(set ? overlap(n.set, set) : n.set) ?? '';
  if (n.t === 'group') return example(n.body, set);
  if (n.t === 'quant') return example(n.body, set).repeat(n.min);
  if (n.t === 'seq') return n.items.map((x) => example(x, set)).join('');
  if (n.t === 'alt') return example(n.alts.find((x) => !set || within(x, set)) ?? n.alts[0], set);
  return '';
}
function overlap(a, b) { return new Set([...a].filter((c) => b.has(c))); }

export function superLinear(source, flags = '') {
  let root;
  try { root = parse(source, flags); } catch (e) { if (e instanceof Unparsed) return null; throw e; }
  let found = null;
  // The worst shape in the pattern is the one named, wherever it stands.
  const report = (growth, shape, part, pump, prefix) => {
    if (!pump) return;
    if (!found || (growth === 'exponential' && found.growth !== 'exponential')) found = { growth, shape, part, pump, prefix };
  };

  // Repeats inside a repeat's body that can be the whole of one pass: what
  // comes before and after them in the pass can be matched by the same
  // characters, or by nothing.
  function inner(n, before, after, out) {
    if (n.t === 'group') inner(n.body, before, after, out);
    else if (n.t === 'alt') for (const a of n.alts) inner(a, before, after, out);
    else if (n.t === 'seq') n.items.forEach((x, k) => inner(x, [...before, ...n.items.slice(0, k)], [...n.items.slice(k + 1), ...after], out));
    else if (n.t === 'quant') {
      if (unbounded(n)) out.push({ node: n, before, after });
      else inner(n.body, before, after, out);
    }
    return out;
  }

  // canFail: something after this node in the pattern can refuse, which is
  // what sends the matcher back to try the other ways.
  function walk(n, canFail, pre) {
    if (n.t === 'group') return walk(n.body, canFail, pre);
    if (n.t === 'alt') { for (const a of n.alts) walk(a, canFail, pre); return; }
    if (n.t === 'quant') {
      if (unbounded(n) && canFail) {
        for (const x of inner(n.body, [], [], [])) {
          const set = chars(x.node.body);
          if ([...x.before, ...x.after].every((y) => within(y, set))) report('exponential', 'nested', n.text, pumpOf(set), pre);
        }
        const body = strip(n.body);
        if (body.t === 'alt') {
          for (const a of body.alts) {
            const one = strip(a);
            if (one.t !== 'char') continue;
            for (const b of body.alts) if (b !== a && within(b, one.set, true)) report('exponential', 'alternation', n.text, example(b, one.set), pre);
          }
        }
      }
      return walk(n.body, true, pre + example(n));
    }
    if (n.t !== 'seq') return;
    // A group that only brackets a sequence changes nothing about what is
    // beside what: .*(?:.*=.*) has two repeats side by side (Cloudflare,
    // 2 July 2019).
    n = { ...n, items: flat(n.items) };
    n.items.forEach((x, k) => {
      const rest = n.items.slice(k + 1);
      const fails = canFail || rest.some((y) => !nullable(y) || y.t === 'assert');
      const here = pre + n.items.slice(0, k).map((y) => example(y)).join('');
      walk(x, fails, here);
      const a = strip(x);
      if (!unbounded(a) || strip(a.body).t !== 'char') return;
      const set = strip(a.body).set;
      for (let j = k + 1; j < n.items.length; j++) {
        const b = strip(n.items[j]);
        const tail = n.items.slice(j + 1);
        if (unbounded(b) && strip(b.body).t === 'char' && (canFail || tail.some((y) => !nullable(y) || y.t === 'assert'))) {
          const both = overlap(set, strip(b.body).set);
          const mid = n.items.slice(k + 1, j);
          // The run both repeats share is made of a character everything
          // between them accepts too: for .*=.* that is =, not any character.
          const run = new Set([...both].filter((c) => mid.every((y) => within(y, new Set([c]), !nullable(y)))));
          if (run.size) report('quadratic', 'adjacent', `${x.text}${n.items.slice(k + 1, j + 1).map((y) => y.text ?? '').join('')}`, pumpOf(run), here);
        }
        if (!within(n.items[j], set)) break;
      }
    });
  }
  walk(root, false, '');

  // A pattern that may start anywhere and starts with a repeat: when the rest
  // refuses, the matcher starts again one character later, over the same run.
  if (!found && !flags.includes('y')) {
    const top = strip(root);
    for (const branch of top.t === 'alt' ? top.alts.map(strip) : [top]) {
      const items = branch.t === 'seq' ? branch.items : [branch];
      const first = items.find((x) => x.t !== 'assert' || x.edge);
      if (!first) continue;
      const q = strip(first);
      const refused = items.slice(items.indexOf(first) + 1).find((y) => !nullable(y) || y.t === 'assert');
      if (!refused || !unbounded(q) || strip(q.body).t !== 'char') continue;
      const set = strip(q.body).set;
      // After \b a run of word characters can start in one place only, so
      // there is no second start to try.
      if (items.slice(0, items.indexOf(first)).some((y) => y.word) && [...set].every((c) => /\w/.test(c))) continue;
      if (refused.t === 'assert' || !within(refused, set, true)) report('quadratic', 'unanchored', first.text, pumpOf(set), set.has('\u0000') ? '' : '\u0000');
    }
  }
  // The character that ends the slow input is one the pattern then refuses:
  // asked of the engine on three pumps, which costs nothing at any growth.
  if (found) {
    let re = null;
    try { re = new RegExp(source, flags.replace(/[gy]/g, '')); } catch { /* the flags are not this engine's: keep the default end */ }
    found.end = (re && ENDS.find((e) => !re.test(`${found.prefix}${found.pump.repeat(3)}${e}`))) ?? ENDS[0];
  }
  return found;
}

// An input the pattern is slow to refuse: the pump, n times over.
export function slowInput(found, n) {
  return `${found.prefix}${found.pump.repeat(n)}${found.end}`;
}
