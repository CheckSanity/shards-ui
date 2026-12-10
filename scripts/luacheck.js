// Minimal Lua 5.1 parser: syntax errors, undeclared globals written, locals used before declaration, >200 locals / >60 upvalues.
const fs = require('fs');
const KW = new Set('and break do else elseif end false for function if in local nil not or repeat return then true until while'.split(' '));
function lex(s) {
  const t = []; let i = 0, line = 1;
  const long = () => { const m = /^\[(=*)\[/.exec(s.slice(i, i + 20)); if (!m) return null;
    const e = s.indexOf(']' + m[1] + ']', i); if (e < 0) throw Error('long string line ' + line);
    const v = s.slice(i, e + m[1].length + 2); line += v.split('\n').length - 1; i = e + m[1].length + 2; return v; };
  while (i < s.length) {
    const c = s[i];
    if (c === '\n') { line++; i++; continue; }
    if (/\s/.test(c)) { i++; continue; }
    if (s.startsWith('--', i)) { i += 2; if (s[i] === '[' && long()) continue; while (i < s.length && s[i] !== '\n') i++; continue; }
    const L = line;
    if (/[A-Za-z_]/.test(c)) { const m = /^\w+/.exec(s.slice(i, i + 200))[0]; i += m.length; t.push({ k: KW.has(m) ? m : 'name', v: m, L }); continue; }
    if (/[0-9]/.test(c) || (c === '.' && /[0-9]/.test(s[i + 1]))) { const m = /^(0[xX][0-9a-fA-F]+|[0-9]*\.?[0-9]*([eE][+-]?[0-9]+)?)/.exec(s.slice(i, i + 60))[0]; i += m.length; t.push({ k: 'num', v: m, L }); continue; }
    if (c === '"' || c === "'") { let j = i + 1; while (s[j] !== c) { if (s[j] === '\\') j++; else if (s[j] === '\n' || j >= s.length) throw Error('string line ' + line); j++; } t.push({ k: 'str', v: s.slice(i, j + 1), L }); i = j + 1; continue; }
    if (c === '[' && /^\[=*\[/.test(s.slice(i, i + 20))) { t.push({ k: 'str', v: long(), L }); continue; }
    const op = ['...', '..', '==', '~=', '<=', '>='].find(o => s.startsWith(o, i)) || c;
    if (!'+-*/%^#<>=(){}[];:,.~'.includes(op[0])) throw Error('char ' + op + ' line ' + line);
    i += op.length; t.push({ k: op, v: op, L });
  }
  t.push({ k: 'eof', v: 'eof', L: line }); return t;
}
function check(file) {
  const t = lex(fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n')); let p = 0; const globals = new Map(), writes = new Map(), warn = [];
  let fn = { parent: null, scopes: [new Set()], ups: new Set(), n: 0 };
  const is = k => t[p].k === k; const next = () => t[p++];
  const eat = k => { if (!is(k)) throw Error(`${file}:${t[p].L}: expected ${k}, got ${t[p].v}`); return next(); };
  const opt = k => is(k) && next();
  const declare = n => { fn.scopes[fn.scopes.length - 1].add(n); fn.n = fn.scopes.reduce((a, x) => a + x.size, 0); if (fn.n > 195) warn.push('locals ' + fn.n + ' line ' + t[p].L); };
  const find = n => { let f = fn; const path = []; while (f) { if (f.scopes.some(x => x.has(n))) { path.forEach(x => { x.ups.add(n); if (x.ups.size > 59) warn.push('upvalues line ' + t[p].L); }); return true; } path.push(f); f = f.parent; } return false; };
  const ref = (n, L, w) => { if (!find(n)) { const m = w ? writes : globals; if (!m.has(n)) m.set(n, L); } };
  const open = () => fn.scopes.push(new Set()), close = () => fn.scopes.pop();
  function block() { open(); body(); close(); }
  function body() { while (!['end', 'else', 'elseif', 'until', 'eof'].includes(t[p].k)) { if (stat()) break; } }
  function func(self) { fn = { parent: fn, scopes: [new Set()], ups: new Set(), n: 0 }; if (self) declare('self'); eat('(');
    if (!is(')')) do { if (opt('...')) break; declare(eat('name').v); } while (opt(','));
    eat(')'); body(); eat('end'); fn = fn.parent; }
  function stat() {
    const x = t[p];
    switch (x.k) {
      case ';': next(); return;
      case 'if': next(); expr(); eat('then'); block(); while (opt('elseif')) { expr(); eat('then'); block(); } if (opt('else')) block(); eat('end'); return;
      case 'while': next(); expr(); eat('do'); block(); eat('end'); return;
      case 'do': next(); block(); eat('end'); return;
      case 'repeat': next(); open(); body(); eat('until'); expr(); close(); return;
      case 'for': { next(); const ns = [eat('name').v]; if (opt('=')) { expr(); eat(','); expr(); if (opt(',')) expr(); } else { while (opt(',')) ns.push(eat('name').v); eat('in'); list(); }
        eat('do'); open(); ns.forEach(declare); body(); close(); eat('end'); return; }
      case 'function': { next(); const n = eat('name'); let self = false, plain = true; while (is('.') || is(':')) { plain = false; self = next().k === ':'; eat('name'); if (self) break; } ref(n.v, n.L, plain); func(self); return; }
      case 'local': { next(); if (opt('function')) { declare(eat('name').v); func(); return; } const ns = [eat('name').v]; while (opt(',')) ns.push(eat('name').v); if (opt('=')) list(); ns.forEach(declare); return; }
      case 'return': next(); if (!['end', 'else', 'elseif', 'until', 'eof', ';'].includes(t[p].k)) list(); opt(';'); return true;
      case 'break': next(); opt(';'); return true;
    }
    const start = p; let r = suffixed(true);
    if (is('=') || is(',')) { const all = [r]; while (opt(',')) all.push(suffixed(true)); eat('='); list(); all.forEach(a => { if (a.call) throw Error(`${file}:${x.L}: assign to call`); if (a.name) ref(a.name, x.L, true); }); }
    else { if (!r.call) throw Error(`${file}:${x.L}: statement is not a call near ${t[start].v}`); }
  }
  function list() { do expr(); while (opt(',')); }
  function suffixed(lhs) {
    let r = {}; const x = next();
    if (x.k === 'name') r.name = x.v; else if (x.k === '(') { expr(); eat(')'); } else throw Error(`${file}:${x.L}: unexpected ${x.v}`);
    for (;;) {
      const k = t[p].k; let c = false;
      if (k === '.') { next(); eat('name'); } else if (k === '[') { next(); expr(); eat(']'); }
      else if (k === ':') { next(); eat('name'); args(); c = true; } else if (k === '(' || k === 'str' || k === '{') { if (r.name) ref(r.name, x.L); args(); c = true; }
      else { if (r.name && !(lhs && (is('=') || is(',')))) ref(r.name, x.L); return r; }
      if (r.name) ref(r.name, x.L); r = { call: c };
    }
  }
  function args() { if (opt('str')) return; if (is('{')) return table(); eat('('); if (!is(')')) list(); eat(')'); }
  function table() { eat('{'); while (!is('}')) { if (is('name') && t[p + 1].k === '=') { next(); next(); expr(); } else if (opt('[')) { expr(); eat(']'); eat('='); expr(); } else expr(); if (!opt(',') && !opt(';')) break; } eat('}'); }
  const BIN = new Set(['+', '-', '*', '/', '%', '^', '..', '==', '~=', '<', '<=', '>', '>=', 'and', 'or']);
  function expr() { while (is('not') || is('-') || is('#')) next();
    const k = t[p].k; if (['num', 'str', 'nil', 'true', 'false', '...'].includes(k)) next(); else if (k === '{') table(); else if (k === 'function') { next(); func(); } else suffixed();
    if (BIN.has(t[p].k)) { next(); expr(); } }
  body(); eat('eof');
  return { globals, writes, warn };
}
for (const f of process.argv.slice(2)) {
  try { const r = check(f); console.log('OK', f, 'warn:', r.warn.slice(0, 3).join('; ') || '-', 'writes:', [...r.writes].map(x => x.join(':')).join(' ') || '-');
    console.log('   reads:', [...r.globals].map(x => x.join(':')).join(' ')); } catch (e) { console.log('FAIL', e.message); }
}
