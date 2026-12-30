// The onboarding asks only what exists and can be set (docs/ONBOARDING.md "Rules").
//   node scripts/check-setup.js
// Every { "Module", "key" } in Shards/Config/Setup.lua and Shards_Gamepad/Config/SetupPad.lua is a row of that module's schema, fits the input it
// is asked with, and with a pad is one its settings show (pad = "own" or "shared"). The roles it maps exist too.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const read = f => fs.readFileSync(path.join(ROOT, f), 'utf8').replace(/\r\n/g, '\n');
function files(dir, out = []) {
  for (const e of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
    const p = dir + '/' + e.name;
    if (e.isDirectory()) files(p, out); else if (p.endsWith('.lua')) out.push(p);
  }
  return out;
}
const lua = Object.fromEntries(fs.readdirSync(ROOT).filter(d => /^Shards(_\w+)?$/.test(d)).flatMap(d => files(d)).map(f => [f, read(f)]));

// the { ... } that starts at i; strings and comments are stepped over
function braces(s, i) {
  let depth = 0;
  for (let j = i; j < s.length; j++) {
    const c = s[j];
    if (c === '"' || c === "'") { for (j++; s[j] !== c; j++) if (s[j] === '\\') j++; }
    else if (c === '-' && s[j + 1] === '-') j = s.indexOf('\n', j);
    else if (c === '{') depth++;
    else if (c === '}' && --depth === 0) return s.slice(i, j + 1);
  }
  return s.slice(i);
}
const field = (row, name) => (new RegExp(`\\b${name} = "([^"]*)"`).exec(row) || [])[1];

function fileOf(id) {
  if (id === 'General') return 'Shards/Config/Config.lua';
  return Object.keys(lua).find(f => lua[f].includes(`NewModule("${id}"`));
}

// the row a helper makes: ns.Fade.IdleRow({ ... })
function idleRow(s, key) {
  const at = s.search(/Fade\.IdleRow\(\{/);
  if (key === 'fadeIdle' && at >= 0) {
    const helper = lua['Shards/Core/Fade.lua'];
    return { at, row: braces(helper, helper.indexOf('return {', helper.indexOf('function Fade.IdleRow')) + 7) };
  }
  return null;
}

// { pad, only } of a row, its section's where it has none; null: no such row
function rowOf(id, key) {
  const f = fileOf(id);
  if (!f) return null;
  const s = lua[f];
  const made = idleRow(s, key);
  const at = made ? made.at : s.search(new RegExp(`\\{\\s*key = "${key}"`));
  if (at < 0) return null;
  const row = made ? made.row : braces(s, at);
  const sec = s.lastIndexOf('{ section =', at);
  const section = sec < 0 ? '' : braces(s, sec);
  return { pad: field(row, 'pad') || field(section, 'pad'), only: [field(row, 'only'), field(section, 'only')].filter(Boolean) };
}

const base = lua['Shards/Config/Setup.lua'], pad = lua['Shards_Gamepad/Config/SetupPad.lua'];
const modules = new Set([...Object.values(lua).join('\n').matchAll(/NewModule\("(\w+)"/g)].map(m => m[1]).concat('General'));
const specs = s => [...s.matchAll(/\{ "(\w+)", "(\w+)"/g)].filter(m => modules.has(m[1])).map(m => [m[1], m[2]]);
const list = name => specs(braces(base, base.indexOf('{', base.indexOf(`local ${name} = {`))));
// the panels with a picture: PanelPreview.lua has the row's key and one entry for each of its choices
const pictures = lua['Shards/Config/PanelPreview.lua'];
const panels = [...pictures.matchAll(/\n  (\w+) = \{\n    key = "(\w+)"/g)].map(m => [m[1], m[2]]);
const shared = [['Meter', 'gameMeter'], ...panels];
const asked = { desktop: [...specs(base), ...shared], pad: [...list('STYLE'), ...list('SEE'), ...list('AUTO'), ...list('TIPS'), ...specs(pad), ...shared] };

let bad = 0;
const fail = text => { bad++; console.log('FAIL ' + text); };
for (const [input, all] of Object.entries(asked)) {
  if (all.length < 5) fail(`${input}: only ${all.length} rows found, is this script out of date?`);
  for (const [id, key] of all) {
    const row = rowOf(id, key), name = `${input}: ${id}.${key}`;
    if (!row) { fail(`${name} is not a row`); continue; }
    if (row.only.some(o => (o === 'desktop') !== (input === 'desktop'))) fail(`${name} is only for ${row.only}`);
    if (input === 'pad' && row.pad !== 'own' && row.pad !== 'shared') fail(`${name} isn't in the pad's settings (pad = ${row.pad})`);
  }
}
if (panels.length !== 3) fail(`${panels.length} panels with a picture, not 3`);
for (const [id, key] of panels) {
  const s = lua[fileOf(id)], row = braces(s, s.search(new RegExp(`\\{\\s*key = "${key}"`)));
  const options = [...braces(row, row.indexOf('{', row.indexOf('options ='))).matchAll(/\{ "(\w+)",/g)].map(m => m[1]);
  const body = braces(pictures, pictures.indexOf('{', pictures.indexOf(`\n  ${id} = {`)));
  const drawn = [...braces(body, body.indexOf('{', body.indexOf('choices ='))).matchAll(/(\w+) = \{ "/g)].map(m => m[1]);
  if (!options.length || options.join() !== drawn.join()) fail(`${id}.${key}: choices ${options} but pictures of ${drawn}`);
}
// the parts of Shards it tells about (SetupFeatures.lua): in the catalogue, each with the picture meant for it
const told = lua['Shards/Config/SetupFeatures.lua'], { ORDER } = require('./setup-art.js');
const features = [...told.matchAll(/\{ id = "(\w+)",( art = (\d+),)?/g)];
if (features.length < 15) fail(`only ${features.length} parts found in SetupFeatures.lua`);
for (const [, id, , art] of features) {
  if (!new RegExp(`\\{ id = "${id}"`).test(lua['Shards/Core/Catalogue.lua'])) fail(`${id} is not in the catalogue`);
  if (art && ORDER[art - 1] !== id) fail(`${id} has the picture of ${ORDER[art - 1]}`);
}
// a role (Core/Role.lua) -> a setup of Group Frames
const setups = braces(lua[fileOf('GroupFrames')], lua[fileOf('GroupFrames')].indexOf('{', lua[fileOf('GroupFrames')].indexOf('local SETUPS')));
const buffs = Object.keys(lua).filter(f => f === 'Shards/Core/Role.lua').map(f => lua[f]).join('\n');
for (const m of braces(base, base.indexOf('{', base.indexOf('local GROUP ='))).matchAll(/(\w+) = "(\w+)"/g)) {
  if (!new RegExp(`"${m[1]}"`).test(buffs)) fail(`role ${m[1]} is not in Core/Role.lua`);
  if (!new RegExp(`\\b${m[2]} = \\{`).test(setups)) fail(`setup ${m[2]} is not one of Group Frames'`);
}
console.log(`${bad ? 'FAIL' : 'OK'}: ${asked.desktop.length} rows on Desktop, ${asked.pad.length} with a pad`);
process.exitCode = bad ? 1 : 0;
