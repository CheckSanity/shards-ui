// Releases (store/README.md).
//   node scripts/release.js check           what the scripts can check, and that every part of a release agrees
//   node scripts/release.js draft           the commits since the last release: raw material for CHANGELOG.md
//   node scripts/release.js 0.3.0[-beta.1]  checks, version in every .toc, Unreleased -> 0.3.0, commit, tag. Pushes nothing
//   node scripts/release.js beta|patch|minor|major   the same, with the next version of that kind
//   node scripts/release.js notes <v0.3.0>  that version's part of CHANGELOG.md -> RELEASE_NOTES.md (the workflow does it)
const fs = require('fs'), path = require('path');
const { spawnSync, spawn } = require('child_process');
const ROOT = path.join(__dirname, '..'), LOG = path.join(ROOT, 'CHANGELOG.md');
const DEV = ['Shards_Shots']; // folders that never ship
const VERSION = /^\d+\.\d+\.\d+(-(alpha|beta)\.\d+)?$/;
const read = f => fs.readFileSync(path.join(ROOT, f), 'utf8').replace(/\r\n/g, '\n');
const fail = m => { console.error('FAIL ' + m); process.exit(1); };
const git = (...a) => { const r = spawnSync('git', a, { cwd: ROOT, encoding: 'utf8' }); if (r.status) fail(`git ${a[0]}: ${r.stderr.trim()}`); return r.stdout.trim(); };

const folders = fs.readdirSync(ROOT).filter(d => /^Shards(_\w+)?$/.test(d)).sort();
const toc = d => `${d}/${d}.toc`;
const field = (text, name) => (new RegExp(`^## ${name}: *(.+)$`, 'm').exec(text) || [])[1];

function section(name) { // the text under "## name" (or "## name (date)")
  const parts = read('CHANGELOG.md').split(/^## /m).slice(1), p = parts.find(x => x.split('\n')[0].split(' ')[0] === name);
  return p === undefined ? null : p.slice(p.indexOf('\n') + 1).trim();
}
const lastTag = () => spawnSync('git', ['describe', '--tags', '--abbrev=0'], { cwd: ROOT, encoding: 'utf8' }).stdout.trim();

function luaFiles(dir) {
  return fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true }).flatMap(e => {
    const p = `${dir}/${e.name}`;
    return e.isDirectory() ? luaFiles(p) : p.endsWith('.lua') ? [p] : [];
  });
}
const run = args => new Promise(done => {
  const p = spawn(process.execPath, args, { cwd: ROOT }); let out = '';
  p.stdout.on('data', d => out += d); p.stderr.on('data', d => out += d);
  p.on('close', code => done({ code, bad: out.split('\n').filter(l => l.startsWith('FAIL')), out }));
});

async function check() {
  const bad = [], main = read(toc('Shards')), pkg = read('.pkgmeta');
  for (const d of folders) {
    const text = read(toc(d));
    for (const f of ['Version', 'Interface']) {
      if (field(text, f) !== field(main, f)) bad.push(`${toc(d)}: ${f} ${field(text, f)}, the core has ${field(main, f)}`);
    }
    for (const line of text.split('\n').filter(l => l.trim() && !l.startsWith('#'))) {
      if (!fs.existsSync(path.join(ROOT, d, line.trim().replace(/\\/g, '/')))) bad.push(`${toc(d)}: no file ${line.trim()}`);
    }
    const ships = pkg.includes(`  Shards/${d}: ${d}\n`), ignored = pkg.includes(`  - ${d}\n`);
    if (DEV.includes(d) ? ships || !ignored : !ships || ignored) bad.push(`.pkgmeta: ${d} ${DEV.includes(d) ? 'must be under ignore, not move-folders' : 'is missing from move-folders'}`);
  }
  if (!VERSION.test(field(main, 'Version'))) bad.push(`version ${field(main, 'Version')} is not like 1.2.3 or 1.2.3-beta.1`);
  if (section('Unreleased') === null) bad.push('CHANGELOG.md has no "## Unreleased"');
  const links = JSON.parse(read('store/project.json')).links, page = read('store/curseforge.md');
  for (const key of ['source', 'newIssue', 'changelog', 'faq']) if (!page.includes(`(${links[key]})`)) bad.push(`store/curseforge.md: no link to ${links[key]}`);

  for (const f of ['README.md', 'FAQ.md', 'CONTRIBUTING.md', 'CHANGELOG.md', 'store/README.md']) { // links to files and to headings
    for (const [, to] of read(f).matchAll(/\]\((?!https?:)([^)\s]+)\)/g)) {
      const [file, heading] = to.split('#'), target = file ? path.posix.join(path.posix.dirname(f), file) : f;
      if (!fs.existsSync(path.join(ROOT, target))) bad.push(`${f}: no file ${to}`);
      else if (heading && !read(target).split('\n').some(l => /^#+ /.test(l) && l.replace(/^#+ /, '').toLowerCase().replace(/[^\w\- ]/g, '').replace(/ /g, '-') === heading)) bad.push(`${f}: no heading ${to}`);
    }
  }

  const results = await Promise.all([
    run(['scripts/luacheck.js', ...folders.flatMap(luaFiles)]), run(['scripts/check-pad.js']), run(['scripts/check-setup.js'])]);
  for (const r of results) { bad.push(...r.bad.map(l => l.slice(5))); if (r.code && !r.bad.length) bad.push(r.out.trim()); }
  for (const b of bad) console.error('FAIL ' + b);
  console.log(bad.length ? `${bad.length} problems` : `OK: ${folders.length - DEV.length} addon folders, version ${field(main, 'Version')}`);
  return !bad.length;
}

function notes(version) {
  const name = version.replace(/^v/, ''), text = section(name);
  if (!text) fail(`CHANGELOG.md has nothing under "## ${name}"`);
  if (name !== 'Unreleased' && field(read(toc('Shards')), 'Version') !== name) fail(`the tag says ${name}, Shards.toc says ${field(read(toc('Shards')), 'Version')}`);
  fs.writeFileSync(path.join(ROOT, 'RELEASE_NOTES.md'), text + '\n');
  console.log(text);
}

// the next version of a kind. One that has no tag yet, or a beta, is still to come: it is finished, not skipped
function next(kind) {
  const now = field(read(toc('Shards')), 'Version'), [base, pre] = now.split('-'), [a, b, c] = base.split('.').map(Number);
  const open = pre || !git('tag', '--list', 'v' + now);
  if (kind === 'beta') {
    const n = /^beta\.(\d+)$/.exec(pre || '');
    return n ? `${base}-beta.${git('tag', '--list', 'v' + now) ? +n[1] + 1 : n[1]}` : `${open ? base : `${a}.${b + 1}.0`}-beta.1`;
  }
  if (kind === 'major') return open && !b && !c ? base : `${a + 1}.0.0`;
  if (kind === 'minor') return open && !c ? base : `${a}.${b + 1}.0`;
  return open ? base : `${a}.${b}.${c + 1}`;
}

// CHANGELOG.md with Unreleased under the version. A full version takes in its betas, so its notes are complete
function changelog(text, version, day) {
  const [head, ...parts] = text.split(/^## /m), name = p => p.split('\n')[0].split(' ')[0];
  const mine = p => name(p) === 'Unreleased' || (!version.includes('-') && name(p).startsWith(version + '-'));
  const groups = new Map([['', []]]); // the lines under each "### ", the newest first
  for (const p of parts.filter(mine)) {
    let at = '';
    for (const line of p.split('\n').slice(1)) {
      if (line.startsWith('### ')) { at = line; if (!groups.has(at)) groups.set(at, []); } else if (line.trim()) groups.get(at).push(line);
    }
  }
  const body = [...groups].filter(([, lines]) => lines.length).map(([h, lines]) => (h ? h + '\n' : '') + lines.join('\n')).join('\n\n');
  if (!body) fail('nothing under Unreleased in CHANGELOG.md (node scripts/release.js draft lists the commits)');
  const rest = parts.filter(p => !mine(p)).map(p => '## ' + p.trim() + '\n');
  return [head.trim() + '\n', '## Unreleased\n', `## ${version} (${day})\n\n${body}\n`, ...rest].join('\n');
}

async function release(version) {
  if (git('status', '--porcelain')) fail('commit or put away your changes first');
  if (git('branch', '--show-current') !== 'main') fail('releases are made from main');
  if (git('tag', '--list', 'v' + version)) fail(`v${version} exists`);
  if (!await check()) process.exit(1);
  const before = lastTag(), d = new Date(), day = [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-');
  const log = changelog(read('CHANGELOG.md'), version, day);
  for (const f of folders.map(toc)) fs.writeFileSync(path.join(ROOT, f), read(f).replace(/^(## Version: *).+$/m, `$1${version}`));
  fs.writeFileSync(LOG, log);
  git('commit', '-am', `Release ${version}`);
  git('tag', '-a', 'v' + version, '-m', `Shards UI ${version}`);
  console.log(`\nv${version} is committed and tagged here. To publish it:\n  git push origin main v${version}\nTo take it back before that:\n  git tag -d v${version}; git reset --keep HEAD~1`);
  // CurseForge has no API for the page's text
  if (!before || git('diff', '--name-only', before, 'HEAD', '--', 'store')) console.log('\nstore/ changed since the last release: paste store/curseforge.md into the CurseForge page and update the gallery.');
}

const [cmd, arg] = process.argv.slice(2);
if (cmd === 'check') check().then(ok => { process.exitCode = ok ? 0 : 1; });
else if (cmd === 'notes' && arg) notes(arg);
else if (cmd === 'draft') console.log(git('log', '--no-merges', '--format=- %s', ...(lastTag() ? [`${lastTag()}..HEAD`] : [])) || 'No commits since the last release.');
else if (['beta', 'patch', 'minor', 'major'].includes(cmd)) release(next(cmd));
else if (VERSION.test(cmd || '')) release(cmd);
else { console.log('node scripts/release.js check | draft | <version> | beta | patch | minor | major | notes <version>'); process.exitCode = 1; }
