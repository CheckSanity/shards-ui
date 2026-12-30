// Which Blizzard functions and events our Lua uses that this client doesn't have, by Blizzard's own source.
//   node scripts/check-api.js <wow-ui-source>     (or set WOW_UI_SOURCE; a checkout of its branch `forever`)
// "deprecated": only defined in Blizzard_Deprecated*: a stand-in that goes away. "missing": Blizzard neither documents,
// defines nor calls it on this client. A name can still be real (undocumented and unused by Blizzard): look it up before
// deleting the code. scripts/api-known.json lists the ones looked at, with the reason. Skill: shards-blizzard-api.
const fs = require('fs'), path = require('path');
const root = process.argv[2] || process.env.WOW_UI_SOURCE;
const addons = root && [path.join(root, 'Interface/AddOns'), root].find(d => fs.existsSync(path.join(d, 'Blizzard_APIDocumentationGenerated')));
if (!addons) { console.error('usage: node scripts/check-api.js <folder of wow-ui-source, branch forever>'); process.exit(2); }
const repo = path.join(__dirname, '..');
const known = JSON.parse(fs.readFileSync(path.join(__dirname, 'api-known.json'), 'utf8'));
// folders of a Blizzard addon that belong to other games (the _forever_ client loads Shared, Mainline and Camelot)
const OTHER = new Set(['Vanilla', 'Classic', 'TBC', 'Wrath', 'Cata', 'Mists', 'WoWLabs', 'Plunderstorm']);

function walk(dir, re, out = []) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) { if (!OTHER.has(e.name)) walk(p, re, out); } else if (re.test(e.name)) out.push(p);
  }
  return out;
}
const strip = s => s.replace(/\r/g, '').replace(/--\[(=*)\[[\s\S]*?\]\1\]|--[^\n]*/g, m => '\n'.repeat(m.split('\n').length - 1));

const real = new Set(), events = new Set(), deprecated = new Map();
for (const f of walk(addons, /\.(lua|xml)$/)) {
  let s = fs.readFileSync(f, 'utf8');
  if (f.includes('APIDocumentationGenerated')) {
    const ns = (/Namespace = "(\w+)"/.exec(s) || [])[1];
    for (const m of s.matchAll(/Name = "(\w+)",\s*Type = "Function"/g)) real.add((ns ? ns + '.' : '') + m[1]);
    for (const m of s.matchAll(/LiteralName = "(\w+)"/g)) events.add(m[1]);
    continue;
  }
  s = strip(s);
  if (/Blizzard_Deprecated/.test(f)) {
    for (const m of s.matchAll(/^\s*(?:function ([\w.]+)\s*\(|([A-Z][\w.]*)\s*=(?!=))/gm)) deprecated.set(m[1] || m[2], path.basename(f));
  } else {
    if (/\.xml$/.test(f)) for (const m of s.matchAll(/\bname="(\w+)"/g)) real.add(m[1]); // a frame made in XML
    for (const m of s.matchAll(/(?<![\w.:"])((?:C_\w+\.)?[A-Z]\w+(?:\.\w+)?)\b/g)) real.add(m[1]);
  }
}

const ours = new Map(), ourEvents = new Map();
const note = (map, k, at) => map.set(k, [...(map.get(k) || []), at]);
for (const f of walk(repo, /\.lua$/).filter(f => /^Shards/.test(path.relative(repo, f)))) {
  const s = strip(fs.readFileSync(f, 'utf8')), rel = path.relative(repo, f).replace(/\\/g, '/');
  const locals = new Set([...s.matchAll(/\blocal (?:function )?([\w, ]+)/g)].flatMap(m => m[1].split(',').map(x => x.trim())));
  for (const m of s.matchAll(/\(([\w, .]*)\)/g)) for (const n of m[1].split(/,\s*/)) if (/^[A-Z]{1,2}$/.test(n)) locals.add(n);
  for (const m of s.matchAll(/\bfunction[\w.:\s]*\(([\w, .]*)\)/g)) for (const n of m[1].split(',')) locals.add(n.trim());
  s.split('\n').forEach((line, i) => {
    const at = rel + ':' + (i + 1);
    const code = line.replace(/"(?:\\.|[^"\\])*"|\[\[.*?\]\]/g, '""');
    for (const m of code.matchAll(/(?<![\w.:])(C_\w+\.\w+)/g)) note(ours, m[1], at);
    for (const m of code.matchAll(/(?<![\w.:])([A-Z]\w+(?:\.\w+)?)\s*\(/g)) if (!m[1].startsWith('C_') && !locals.has(m[1].split('.')[0])) note(ours, m[1], at);
    // a function passed on, not called here: pcall(GetX, ...), { GetX, GetY }, x or GetX
    for (const m of code.matchAll(/(?<![\w.:])([A-Z][a-z]+[A-Z]\w+)\b(?!\s*(?:[.:(\[]|=(?!=)))/g)) if (!locals.has(m[1]) && !/^Shards/.test(m[1])) note(ours, m[1], at);
    if (/event/i.test(line) || /^\s*"[A-Z_0-9]+",/.test(line) || /\{ "[A-Z]/.test(line))
      for (const m of line.matchAll(/"([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)"/g)) note(ourEvents, m[1], at);
  });
}

const found = { deprecated: [], missing: [], 'unknown event': [] };
const show = (k, at, extra = '') => `  ${k}${extra}  ${at.slice(0, 3).join(' ')}${at.length > 3 ? ` (+${at.length - 3})` : ''}`;
for (const [n, at] of ours) {
  if (real.has(n) || known[n]) continue;
  if (deprecated.has(n)) found.deprecated.push(show(n, at, ` <- ${deprecated.get(n)}`)); else found.missing.push(show(n, at));
}
// an all-caps string is an event only if it's registered: literally, or in a list next to real events
const lists = new Map();
for (const [e, ats] of ourEvents) for (const at of ats) { const f = at.replace(/:\d+$/, ''), l = +at.split(':').pop(); note(lists, f, { e, l }); }
const seen = new Set();
for (const [f, xs] of lists) for (const x of xs) {
  if (events.has(x.e) || known[x.e] || seen.has(x.e)) continue;
  if (xs.filter(y => Math.abs(y.l - x.l) <= 1 && events.has(y.e)).length < 2) continue;
  seen.add(x.e); found['unknown event'].push(`  ${x.e}  ${f}:${x.l}`);
}
let n = 0;
for (const k in found) { if (found[k].length) console.log(`${k}:\n${found[k].sort().join('\n')}`); n += found[k].length; }
console.log(n ? `${n} to look at` : `OK: ${ours.size} functions checked against ${real.size} names`);
process.exit(n ? 1 : 0);
