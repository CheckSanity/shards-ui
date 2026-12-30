// The heading font of the look "Old bronze", from Alegreya Sans Medium (OFL, github.com/google/fonts, ofl/alegreyasans):
//   node scripts/gen-heading-font.js <AlegreyaSans-Medium.ttf> Shards/Media/Fonts/AlegreyaSans-Shards.ttf
// The game knows no font features, so two things are built in: digits as high as capitals and of one width (the font's own,
// lnum + tnum; its plain ones hang below the line), and letters 17% larger, so that they look as large as Inter's at the same size,
// in a line as high as Inter's.
const fs = require('fs');
const LARGER = 1.17, LINE = { up: 0.969, down: 0.241 };
const [from, to] = process.argv.slice(2), b = fs.readFileSync(from), tables = {};
for (let i = 0; i < b.readUInt16BE(4); i++) { const o = 12 + i * 16; tables[b.toString('latin1', o, o + 4)] = Buffer.from(b.subarray(b.readUInt32BE(o + 8), b.readUInt32BE(o + 8) + b.readUInt32BE(o + 12))); }

// character -> glyph
const cmap = new Map(), c = tables.cmap;
for (let i = 0; i < c.readUInt16BE(2); i++) {
  const t = c.readUInt32BE(8 + i * 8); if (c.readUInt16BE(t) !== 4) continue;
  const k = c.readUInt16BE(t + 6) / 2;
  for (let j = 0; j < k; j++) {
    const at = n => t + 14 + j * 2 + n * k * 2 + (n ? 2 : 0), end = c.readUInt16BE(at(0)), start = c.readUInt16BE(at(1)), delta = c.readUInt16BE(at(2)), range = c.readUInt16BE(at(3));
    for (let x = start; x <= end && x < 0xffff; x++) { let g = x; if (range) { g = c.readUInt16BE(at(3) + range + (x - start) * 2); if (!g) continue; } g = (g + delta) & 0xffff; if (g) cmap.set(x, g); }
  }
}

// what a feature turns a glyph into (one for one only)
const G = tables.GSUB, u = o => G.readUInt16BE(o);
function feature(tag) {
  const map = new Map(), F = u(6), L = u(8);
  for (let i = 0; i < u(F); i++) {
    if (G.toString('latin1', F + 2 + i * 6, F + 6 + i * 6) !== tag) continue;
    const f = F + u(F + 6 + i * 6);
    for (let j = 0; j < u(f + 2); j++) {
      const l = L + u(L + 2 + u(f + 4 + j * 2) * 2);
      for (let s = 0; s < u(l + 4); s++) {
        let o = l + u(l + 6 + s * 2), type = u(l);
        if (type === 7) { type = u(o + 2); o += G.readUInt32BE(o + 4); }
        if (type !== 1) continue;
        const v = o + u(o + 2), glyphs = [];
        if (u(v) === 1) for (let n = 0; n < u(v + 2); n++) glyphs.push(u(v + 4 + n * 2));
        else for (let n = 0; n < u(v + 2); n++) for (let g = u(v + 4 + n * 6); g <= u(v + 6 + n * 6); g++) glyphs.push(g);
        glyphs.forEach((g, n) => { if (!map.has(g)) map.set(g, u(o) === 1 ? (g + u(o + 4)) & 0xffff : u(o + 6 + n * 2)); });
      }
    }
  }
  return map;
}
const lnum = feature('lnum'), tnum = feature('tnum');
const wide = g => { const n = tables.hhea.readUInt16BE(34); return tables.hmtx.readUInt16BE(Math.min(g, n - 1) * 4); };
for (let d = 48; d < 58; d++) { let g = cmap.get(d); const was = g; g = lnum.get(g) ?? g; g = tnum.get(g) ?? g; if (g === was) throw Error('no other digit for ' + String.fromCharCode(d)); cmap.set(d, g); }
if (new Set([...Array(10)].map((_, i) => wide(cmap.get(48 + i)))).size !== 1) throw Error('the digits are not of one width');

// written back as one table of runs
const runs = [];
for (const [x, g] of [...cmap].sort((a, z) => a[0] - z[0])) { const r = runs[runs.length - 1]; if (r && x === r.end + 1 && g - x === r.d) r.end = x; else runs.push({ start: x, end: x, d: g - x }); }
runs.push({ start: 0xffff, end: 0xffff, d: 1 });
const n = runs.length, len = 16 + n * 8, out = Buffer.alloc(20 + len), p = Math.floor(Math.log2(n));
[0, 2, 0, 3].forEach((v, i) => out.writeUInt16BE(v, i * 2)); out.writeUInt32BE(20, 8); out.writeUInt16BE(3, 12); out.writeUInt16BE(1, 14); out.writeUInt32BE(20, 16);
[4, len, 0, n * 2, 2 ** p * 2, p, n * 2 - 2 ** p * 2].forEach((v, i) => out.writeUInt16BE(v, 20 + i * 2));
runs.forEach((r, i) => { out.writeUInt16BE(r.end, 34 + i * 2); out.writeUInt16BE(r.start, 36 + n * 2 + i * 2); out.writeUInt16BE(r.d & 0xffff, 36 + n * 4 + i * 2); });
tables.cmap = out;

const em = Math.round(tables.head.readUInt16BE(18) / LARGER), up = Math.round(em * LINE.up), down = Math.round(em * LINE.down);
tables.head.writeUInt16BE(em, 18);
tables.hhea.writeInt16BE(up, 4); tables.hhea.writeInt16BE(-down, 6); tables.hhea.writeInt16BE(0, 8);
const os2 = tables['OS/2']; os2.writeInt16BE(up, 68); os2.writeInt16BE(-down, 70); os2.writeInt16BE(0, 72); os2.writeUInt16BE(up, 74); os2.writeUInt16BE(down, 76);
delete tables.DSIG;

const names = Object.keys(tables).sort(), sum = t => { let s = 0; for (let i = 0; i < t.length; i += 4) s = (s + t.readUInt32BE(i)) >>> 0; return s; };
const pad = t => Buffer.concat([t, Buffer.alloc((4 - t.length % 4) % 4)]);
tables.head.writeUInt32BE(0, 8);
const head = Buffer.alloc(12 + names.length * 16), q = Math.floor(Math.log2(names.length)); let at = head.length; const parts = [head];
head.writeUInt32BE(0x10000, 0); [names.length, 2 ** q * 16, q, names.length * 16 - 2 ** q * 16].forEach((v, i) => head.writeUInt16BE(v, 4 + i * 2));
names.forEach((k, i) => { const t = pad(tables[k]), o = 12 + i * 16; head.write(k, o, 'latin1'); head.writeUInt32BE(sum(t), o + 4); head.writeUInt32BE(at, o + 8); head.writeUInt32BE(tables[k].length, o + 12); parts.push(t); at += t.length; });
const file = Buffer.concat(parts), h = head.readUInt32BE(12 + names.indexOf('head') * 16 + 8);
file.writeUInt32BE((0xB1B0AFBA - sum(file)) >>> 0, h + 8);
fs.writeFileSync(to, file);
console.log(`${to}: ${cmap.size} characters, ${file.length} bytes`);
