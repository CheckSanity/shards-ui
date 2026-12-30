// The small pictures of the first setup's feature pages (Shards/Config/SetupFeatures.lua): plain drawings, 256 x 128 each, on one sheet.
//   node scripts/setup-art.js [preview.png]   -> Shards/Media/Textures/setup.tga (1024 x 1024, four in a row)
const fs = require('fs'), os = require('os'), path = require('path'), render = require('./render');
const r = (x, y, w, h, c, o = 1) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${c}" opacity="${o}"/>`;
const C = { ink: '#e8dcc4', dim: '#8f8370', dark: '#14110f', plate: '#2a241e', line: '#57462f', gold: '#c09a5a', red: '#8f3b32', green: '#6f8f55', blue: '#48688f', tan: '#94744f', pale: '#b9b2a4', violet: '#7a5a8c' };
const world = r(0, 0, 256, 128, 'url(#sky)') + '<path d="M0 84 L46 58 L92 80 L140 50 L196 78 L256 56 V128 H0Z" fill="#232a22"/><path d="M0 104 Q128 84 256 106 V128 H0Z" fill="#191e18"/>';
const panel = (x, y, w, h) => r(x - 1, y - 1, w + 2, h + 2, C.line) + r(x, y, w, h, C.dark);
const bar = (x, y, w, h, v, c) => r(x - 2, y - 2, w + 4, h + 4, C.line) + r(x, y, w, h, C.dark) + r(x, y, w * v, h, c);
const icon = (x, y, s, c) => r(x - 1, y - 1, s + 2, s + 2, C.line) + r(x, y, s, s, c) + `<path d="M${x} ${y + s} L${x + s} ${y} V${y + s}Z" fill="#000" opacity=".28"/>`;
const text = (x, y, w, c = C.ink, o = .8) => r(x, y, w, 4, c, o);
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('');
// the whole screen, small: chat, quest list, your frame, meter
const hud = o => `<g opacity="${o}">` + r(8, 82, 84, 38, C.dark, .9) + many(3, i => text(14, 90 + i * 9, [60, 46, 66][i], C.pale)) + text(196, 12, 34, C.gold, 1) + many(4, i => text(196, 24 + i * 9, [46, 38, 50, 30][i], C.pale)) + bar(74, 60, 48, 9, .8, C.tan) + r(182, 84, 66, 36, C.dark, .9) + many(3, i => r(186, 89 + i * 10, [58, 44, 26][i], 7, tones[i], .9)) + '</g>';
const tones = [C.tan, C.blue, C.green, C.red, C.violet, C.gold, C.pale];

const ART = {
  UnitFrames: world + bar(16, 34, 98, 16, .72, C.tan) + bar(16, 54, 98, 6, .5, C.red) + bar(142, 34, 98, 16, .46, C.red) + bar(142, 54, 98, 6, .8, C.blue) + many(4, i => icon(142 + i * 17, 14, 13, tones[i])) + bar(16, 72, 52, 7, 1, C.green),
  GroupFrames: world + many(5, i => bar(20, 14 + i * 21, 96, 14, [1, .5, .85, .7, .25][i], tones[i]) + text(26, 19 + i * 21, 30)) + r(17, 32, 102, 2, C.ink) + r(17, 51, 102, 2, C.ink) + r(17, 32, 2, 21, C.ink) + r(117, 32, 2, 21, C.ink) + many(2, i => icon(128 + i * 18, 35, 13, tones[i + 3])),
  Nameplates: world + `<g opacity=".5">${bar(24, 34, 62, 6, .9, C.red)}${bar(176, 28, 62, 6, 1, C.red)}</g>` + many(3, i => icon(76 + i * 19, 44, 15, tones[i + 2])) + bar(76, 66, 104, 12, .6, C.red) + bar(76, 84, 104, 5, .45, C.gold),
  CastBars: world + icon(44, 56, 20, C.violet) + bar(72, 58, 148, 16, .62, C.gold) + text(80, 64, 46) + text(196, 64, 16) + icon(74, 88, 12, C.pale) + bar(92, 90, 100, 8, .35, C.dim),
  MissingBuffs: world + many(3, i => icon(74 + i * 40, 42, 30, tones[i + 4]) + text(76 + i * 40, 80, 26)),
  Meter: world + panel(110, 22, 132, 90) + text(118, 29, 40, C.gold) + many(4, i => r(116, 42 + i * 17, [120, 104, 82, 34][i], 13, tones[i], .8) + text(121, 46 + i * 17, 34) + text(214, 46 + i * 17, 16)),
  CombatText: world + bar(96, 70, 64, 7, .6, C.red) + ['-124', '+86', '-37'].map((t, i) => `<text x="${[34, 40, 30][i]}" y="${[50, 72, 94][i]}" font-family="Arial" font-weight="700" font-size="${[17, 15, 13][i]}" fill="${[C.red, C.green, C.red][i]}" stroke="#000" stroke-width="3" paint-order="stroke">${t}</text>`).join('') + ['412', '96'].map((t, i) => `<text x="${[180, 188][i]}" y="${[56, 80][i]}" font-family="Arial" font-weight="700" font-size="${[20, 14][i]}" fill="${C.ink}" stroke="#000" stroke-width="3" paint-order="stroke">${t}</text>`).join(''),
  Bags: panel(28, 8, 200, 112) + text(36, 15, 30, C.gold) + r(150, 13, 70, 8, C.plate) + many(3, k => text(36, 30 + k * 30, [26, 34, 22][k], C.dim) + many([9, 6, 8][k], i => icon(36 + i * 21, 38 + k * 30, 16, tones[(i * 3 + k) % 7]))),
  ItemTips: panel(20, 14, 104, 100) + text(28, 22, 60, C.blue, 1) + many(4, i => text(28, 36 + i * 12, [40, 72, 54, 64][i], C.dim)) + r(28, 88, 88, 1, C.line) + text(28, 96, 50, C.green, 1) + panel(134, 26, 104, 88) + text(142, 34, 54, C.green, 1) + many(4, i => text(142, 48 + i * 12, [48, 60, 40, 70][i], C.dim)),
  Spellbook: panel(24, 8, 208, 112) + r(32, 15, 80, 8, C.plate) + many(5, i => icon(34, 30 + i * 18, 13, tones[i]) + text(54, 34 + i * 18, [60, 46, 70, 52, 40][i])) + r(142, 8, 1, 112, C.line) + icon(152, 22, 22, C.violet) + text(180, 26, 40) + many(4, i => text(152, 56 + i * 12, [70, 62, 74, 40][i], C.dim)),
  Professions: panel(20, 8, 216, 112) + many(6, i => text(30, 20 + i * 16, [56, 44, 62, 50, 38, 58][i], [C.gold, C.gold, C.green, C.green, C.dim, C.dim][i])) + r(108, 8, 1, 112, C.line) + icon(118, 20, 24, C.tan) + text(150, 26, 60) + many(3, i => icon(118, 56 + i * 18, 13, tones[i + 2]) + text(138, 60 + i * 18, 44, C.dim)) + r(192, 100, 36, 12, '#5c3a1e'),
  Character: panel(20, 8, 216, 112) + many(5, i => icon(28, 16 + i * 20, 15, tones[i]) + text(48, 21 + i * 20, 26, tones[i]) + icon(140, 16 + i * 20, 15, tones[6 - i]) + text(110, 21 + i * 20, 26, tones[6 - i])) + `<ellipse cx="92" cy="66" rx="14" ry="42" fill="${C.dim}" opacity=".35"/>` + r(164, 12, 68, 104, '#2b2118') + many(6, i => text(170, 22 + i * 15, 24, C.dim) + text(214, 22 + i * 15, 12)),
  Quests: panel(58, 6, 140, 116) + r(64, 20, 128, 80, '#2b2118') + text(70, 28, 64, C.gold, 1) + many(4, i => text(70, 42 + i * 9, [108, 100, 112, 50][i], C.ink, .6)) + many(2, i => icon(70 + i * 58, 80, 14, tones[i + 1]) + text(88 + i * 58, 85, 30)) + r(64, 106, 42, 11, '#5c3a1e') + r(150, 106, 42, 11, C.plate),
  WorldMap: panel(14, 8, 228, 112) + r(16, 10, 150, 108, '#4a4231') + '<path d="M30 30 Q70 14 104 34 T156 52 V100 Q110 114 72 96 T26 74Z" fill="#6b6044"/><path d="M60 60 Q90 70 120 58" stroke="#3a3426" stroke-width="3" fill="none"/>' + many(3, i => `<circle cx="${[62, 98, 132][i]}" cy="${[50, 82, 62][i]}" r="5" fill="${C.gold}" stroke="#000"/>`) + text(174, 18, 40, C.gold) + many(6, i => text(174, 32 + i * 14, [56, 44, 60, 38, 52, 46][i], i < 2 ? C.green : C.dim)),
  Fishing: r(0, 0, 256, 128, 'url(#sky)') + r(0, 62, 256, 66, '#24384a') + many(5, i => r(20 + i * 46, 78 + (i % 3) * 13, 30, 1.5, C.pale, .35)) + `<path d="M18 122 L104 26" stroke="${C.tan}" stroke-width="4"/><path d="M104 26 Q150 40 162 84" stroke="${C.ink}" fill="none"/><circle cx="162" cy="86" r="5" fill="${C.red}"/>` + icon(196, 18, 26, C.blue) + icon(226, 18, 18, C.pale),
  QuestTracker: world + text(136, 14, 40, C.gold, 1) + r(136, 23, 104, 1, C.line) + text(136, 32, 70, C.ink, 1) + text(144, 43, 78, C.dim) + r(144, 53, 84, 4, C.dark) + r(144, 53, 52, 4, C.gold) + many(4, i => text(136, 68 + i * 13, [58, 72, 46, 64][i], i ? C.pale : C.green) + text(228, 68 + i * 13, 12, C.dim)),
  Loot: world + many(4, i => r(14, 54 + i * 16, 112, 14, C.dark, .85) + icon(16, 56 + i * 16, 10, tones[i + 1]) + text(32, 59 + i * 16, [60, 48, 66, 40][i], [C.green, C.pale, C.blue, C.pale][i], 1)) + panel(146, 34, 96, 52) + icon(154, 42, 20, C.violet) + text(182, 45, 50, C.violet, 1) + text(182, 56, 32, C.dim) + many(3, i => r(154 + i * 28, 70, 24, 10, i ? C.plate : '#5c3a1e')) + r(147, 84, 60, 2, C.gold),
  Chat: world + r(12, 26, 176, 74, C.dark, .8) + many(3, i => text(20 + i * 34, 33, 24, i ? C.dim : C.ink)) + many(4, i => text(20, 48 + i * 12, 14, [C.blue, C.gold, C.blue, C.green][i], 1) + text(38, 48 + i * 12, 22, tones[i], 1) + text(64, 48 + i * 12, [104, 76, 112, 58][i], C.pale, .7)) + r(12, 104, 176, 14, C.dark, .9) + text(20, 109, 40, C.dim),
  Minimap: world + r(139, 9, 102, 102, C.line) + r(140, 10, 100, 100, '#4a5a3c') + '<path d="M140 70 Q170 54 196 74 T240 60 V110 H140Z" fill="#3a4a5c"/><path d="M168 10 Q176 40 214 52 L240 46" stroke="#8a7a58" stroke-width="4" fill="none"/>' + `<path d="M190 52 l5 12 -5 -3 -5 3Z" fill="${C.ink}"/><circle cx="166" cy="34" r="4" fill="${C.gold}"/><circle cx="218" cy="84" r="4" fill="${C.gold}"/>` + text(172, 14, 36) + text(180, 116, 20) + icon(224, 96, 10, C.pale),
  Strip: world + r(0, 0, 256, 20, C.dark, .92) + text(12, 8, 52, C.gold, 1) + text(120, 8, 18, C.ink, 1) + text(206, 8, 38, C.dim, 1) + r(0, 20, 256, 3, C.dark) + r(0, 20, 158, 3, C.violet) + panel(60, 32, 136, 24) + many(7, i => r(68 + i * 18, 39, 10, 10, i === 2 ? C.gold : C.dim)),
  Auras: world + r(203, 9, 44, 44, C.line) + r(204, 10, 42, 42, '#4a5a3c') + many(10, i => icon(172 - (i % 5) * 26, 12 + (i > 4) * 34, 20, tones[(i * 2 + 1) % 7]) + text(175 - (i % 5) * 26, 35 + (i > 4) * 34, 14, C.pale)),
  Tooltips: world + `<ellipse cx="66" cy="112" rx="26" ry="6" fill="#000" opacity=".4"/><path d="M50 110 V70 Q50 56 66 56 T82 70 V110Z" fill="#2c332b"/><circle cx="66" cy="44" r="11" fill="#2c332b"/>` + panel(112, 30, 124, 66) + icon(120, 38, 18, C.tan) + text(146, 40, 52, C.gold, 1) + text(146, 50, 70, C.dim) + bar(122, 66, 104, 8, .7, C.red) + text(120, 84, 60, C.pale),
  Shown: world + hud(1),
  Faded: world + hud(.22),
};
const ORDER = Object.keys(ART);
module.exports = { ORDER };

if (require.main === module) {
  const cells = ORDER.map((k, i) => `<svg x="${i % 4 * 256}" y="${(i >> 2) * 128}" width="256" height="128" viewBox="0 0 256 128">${ART[k]}</svg>`).join('');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'shards-setup-')), png = process.argv[2] || path.join(tmp, 'setup.png');
  render.svg(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#59675a"/><stop offset="1" stop-color="#333d35"/></linearGradient></defs>${cells}</svg>`, png, 1024, 1024);
  render.tga(png, path.join(__dirname, '../Shards/Media/Textures/setup.tga'));
  fs.rmSync(tmp, { recursive: true, force: true });
  console.log(`setup.tga: ${ORDER.length} pictures`);
}
