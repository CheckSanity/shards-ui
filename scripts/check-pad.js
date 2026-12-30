// Keeps the gamepad apart from Desktop (docs/REFACTOR.md 4 "Rules").
//   node scripts/check-pad.js            checks every Lua file of the addon
//   node scripts/check-pad.js --update   after moving pad code out: lowers the allowed counts (never raises them)
// 1 base    a base file has no pad check and no ns.Pad call
// 2 guard   a pad file (Shards_Gamepad/Modules/<Module>Pad.lua) does nothing on Desktop or without its module: its
//           guard, "if not ns.Input:IsPad() or not <the module> then return end", comes before any function
// 3 method  a method a pad file replaces exists in its base (the pad's own ones have "Pad" in the name)
// 4 bridge  only Shards_Gamepad/Core/Bridge.lua names Blizzard's gamepad code
// scripts/pad-exceptions.json: what broke these rules when they were made. It may only shrink.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..'), STORE = path.join(__dirname, 'pad-exceptions.json');
const GUARD = /if not ns\.Input:IsPad\(\) or not ns[.:][^\n]+ then return end/;
// the pad's own code: nothing here is a base file
const PAD_CODE = /^(Shards\/Core\/(Input|Gamepad)|Shards_Gamepad\/.*)\.lua$/;
const PAD_FILE = /^Shards_Gamepad\/Modules\/\w+\.lua$/;
const MAY_NAME_BLIZZARD = /^Shards_Gamepad\/(Core\/Bridge|Bars\/Gamepad\w+)\.lua$/;
const PAD_USE = /\bns\.Pad\b|\bPad:[A-Z]\w*|\bpadMode\(\)|\bGetModeInfo\(\)\.pad\b|\bInput:IsPad\b|\bIsBlizzardPadUI\b/g;
const BLIZZARD = /\b(GamepadMode|GamepadSharedUtility\w*|SmartNavigation(?!CloseHandler)\w*|SMART_NAV\w*)\b/g;

function files(dir, out = []) {
  for (const e of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
    const p = dir + '/' + e.name;
    if (e.isDirectory()) files(p, out); else if (p.endsWith('.lua')) out.push(p);
  }
  return out;
}

// the code without comments, and without what strings say
function code(text) {
  return text.replace(/\r\n/g, '\n').replace(
    /--\[(=*)\[[\s\S]*?\]\1\]|--[^\n]*|\[(=*)\[[\s\S]*?\]\2\]|"(?:\\[\s\S]|[^"\\\n])*"|'(?:\\[\s\S]|[^'\\\n])*'/g,
    m => (m.startsWith('--') ? '' : '""') + '\n'.repeat(m.split('\n').length - 1));
}
const lineOf = (s, i) => s.slice(0, i).split('\n').length;

const all = fs.readdirSync(ROOT).filter(d => /^Shards(_\w+)?$/.test(d)).flatMap(d => files(d)).sort();
const src = Object.fromEntries(all.map(f => [f, code(fs.readFileSync(path.join(ROOT, f), 'utf8'))]));
const found = {}; // "rule file" -> [line, ...]
const hit = (rule, f, line, what) => (found[rule + ' ' + f] = found[rule + ' ' + f] || []).push({ line, what });

for (const f of all) {
  const s = src[f];
  if (!PAD_CODE.test(f) && !PAD_FILE.test(f)) for (const m of s.matchAll(PAD_USE)) hit('base', f, lineOf(s, m.index), m[0]);
  if (!MAY_NAME_BLIZZARD.test(f)) for (const m of s.matchAll(BLIZZARD)) hit('bridge', f, lineOf(s, m.index), m[0]);
  if (!PAD_FILE.test(f)) continue;
  const guard = s.search(GUARD), first = s.search(/\bfunction\b/);
  if (guard < 0 || (first >= 0 && first < guard)) hit('guard', f, 1, 'no guard before the first function');
  // the module's local name in this file, and its base files: the folder that makes the module
  const text = fs.readFileSync(path.join(ROOT, f), 'utf8');
  const [, mod, id] = /local (\w+) = ns:GetModule\("(\w+)"\)/.exec(text) || [];
  if (!mod) continue;
  const home = all.find(x => fs.readFileSync(path.join(ROOT, x), 'utf8').includes(` = ns:NewModule("${id}"`));
  if (!home) { hit('method', f, 1, 'no module ' + id); continue; }
  const base = all.filter(x => path.posix.dirname(x) === path.posix.dirname(home)).map(x => src[x]).join('\n');
  const has = new Set([...base.matchAll(/\bfunction \w+[.:](\w+)\s*\(|\b\w+\.(\w+)\s*=\s*function\b/g)].map(m => m[1] || m[2]));
  for (const m of base.matchAll(/\b\w+\.([A-Z]\w*)\s*=(?!=)/g)) has.add(m[1]); // a table or a value the base hands over
  const own = new RegExp(`\\bfunction ${mod}[.:](\\w+)\\s*\\(|=\\s*${mod}\\.([A-Z]\\w*)\\s*(?:\\n|;|$)`, 'g');
  for (const m of s.matchAll(own)) {
    const name = m[1] || m[2];
    if (!/Pad/.test(name) && !has.has(name)) hit('method', f, lineOf(s, m.index), name + ' is not in the base');
  }
}

const init = !fs.existsSync(STORE);
const allowed = init ? {} : JSON.parse(fs.readFileSync(STORE, 'utf8'));
let bad = 0, less = 0;
for (const key of Object.keys(found).sort()) {
  const n = found[key].length, max = init ? n : allowed[key] || 0;
  if (n > max) {
    bad++;
    console.log(`FAIL ${key}: ${n}, allowed ${max}`);
    for (const h of found[key].slice(0, max ? 40 : 10)) console.log(`     line ${h.line}: ${h.what}`);
  }
}
const next = {};
for (const key of Object.keys(init ? found : allowed).sort()) {
  const n = (found[key] || []).length, was = init ? n : allowed[key];
  if (n < was) less++;
  if (Math.min(n, was) > 0) next[key] = Math.min(n, was);
}
const sum = o => Object.values(o).reduce((a, b) => a + b, 0);
if (init || process.argv.includes('--update')) fs.writeFileSync(STORE, JSON.stringify(next, null, 2) + '\n');
else if (less) console.log(`${less} counts went down: run with --update to keep them there`);
console.log(`${bad ? 'FAIL' : 'OK'}: ${all.length} files, ${sum(next)} old exceptions left`);
process.exitCode = bad ? 1 : 0;
