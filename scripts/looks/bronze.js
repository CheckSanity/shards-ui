// The pictures of the look "Old bronze" (Shards/Looks/Bronze.lua has the measures). Units, drawn at two pixels each.
const poly = a => 'M' + a.map(p => p.join(' ')).join('L') + 'Z';
const grad = (id, stops) => `<linearGradient id="${id}" x2="0" y2="1">${stops.map(([o, c]) => `<stop offset="${o}" stop-color="${c}"/>`).join('')}</linearGradient>`;
const DEFS = `<defs>${grad('iron', [[0, '#69625a'], [.14, '#4b4640'], [.55, '#34302c'], [1, '#1b1816']])}
${grad('bronze', [[0, '#a88d61'], [.4, '#745c38'], [1, '#352817']])}${grad('warm', [[0, '#cdb588'], [.4, '#94784b'], [1, '#48371f']])}
${grad('worn', [[0, '#4a4034'], [.12, '#352e25'], [.55, '#27221b'], [1, '#16130f']])}
${grad('rim', [[0, '#4f4a42'], [.12, '#393530'], [.55, '#282522'], [1, '#171513']])}
<filter id="wide" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="3"/></filter>
<filter id="near" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="1"/></filter>
<filter id="soft" x="-20%" y="-40%" width="140%" height="180%"><feGaussianBlur stdDeviation="2"/></filter></defs>`;
// the same numbers every time it is drawn
const dice = seed => (a, b) => { seed = (seed * 16807) % 2147483647; return +(a + (b - a) * seed / 2147483647).toFixed(2); };
const svg = (w, h, body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}">${DEFS}${body}</svg>`;
const path = (d, fill, more = '') => `<path d="${d}" fill="${fill}" ${more}/>`;

// a ring in a frame's shape, white (the game tints it): a line round the bars, the metal faintly lit, a soft glow outside
const glow = (w, h, [x0, y0, x1, y1], body, outer, metal) => `<mask id="cut"><rect width="${w}" height="${h}" fill="#fff"/><rect x="${x0}" y="${y0}" width="${x1 - x0}" height="${y1 - y0}" fill="#000"/></mask>
<g mask="url(#cut)">${path(outer, '#fff', `opacity="${metal * 1.5}" filter="url(#soft)"`)}${path(body, '#fff', `opacity="${metal}"`)}${path(`M${x0 - 1} ${y0 - 1}H${x1 + 1}V${y1 + 1}H${x0 - 1}Z`, '#fff')}</g>`;

// a frame around the opening o = [left, top, right, bottom]; tips: which ends are pointed
// m: how thick, line: the dark line round the bars; straps: the flat end's two, upper and lower, each [arm along, arm down] (none: bare iron); dull: how dark the gem is;
// plates: bronze along the rim by a point, [from, length, side: -1 top, 1 bottom]; nicks: bites out of the outer edge, [x, width, depth, side];
// rubs: where the edge is worn bright, [x, length, side]
function frame(w, h, o, { left, right, tip, gem, m = 3, line = 1, straps = [[13, 13], [13, 13]], dull = 0, plates = [], nicks = [], rubs = [] }, ring) {
  const [x0, y0, x1, y1] = o, L = x0 - m, T = y0 - m, R = x1 + m, B = y1 + m, yc = (y0 + y1) / 2;
  const out = e => poly([[L - (left ? 0 : e), T - e], [R + (right ? 0 : e), T - e], ...(right ? [[R + tip + e * 1.5, yc]] : []), [R + (right ? 0 : e), B + e],
    [L - (left ? 0 : e), B + e], ...(left ? [[L - tip - e * 1.5, yc]] : [])]);
  if (ring) return svg(w, h, glow(w, h, o, out(0), out(1), .14));
  const lozenge = cx => { const a = gem * .55; return path(poly([[cx - a, yc], [cx, yc - gem], [cx + a, yc], [cx, yc + gem]]), '#0a0807') +
    path(poly([[cx - a + 1, yc], [cx, yc - gem + 1.7], [cx + a - 1, yc], [cx, yc + gem - 1.7]]), 'url(#bronze)') +
    path(poly([[cx - a + 1.2, yc], [cx, yc - gem + 2], [cx, yc]]), '#fff3cf', 'opacity=".2"') +
    (dull ? path(poly([[cx - a, yc], [cx, yc - gem], [cx + a, yc], [cx, yc + gem]]), '#120d08', `opacity="${dull}"`) : ''); };
  const strap = (x, y, dx, dy) => { const arm = straps[dy > 0 ? 0 : 1]; if (!arm) return ''; const [a, b] = arm; return path(`M${x} ${y}h${a * dx}l${-3.5 * dx} ${3 * dy}h${(6.5 - a) * dx + 0}v${(b - 6.5) * dy}l${-3 * dx} ${3.5 * dy}Z`, 'url(#bronze)', 'stroke="#0a0807" stroke-width=".7"'); };
  let s = path(out(1.5), '#000', 'opacity=".6" filter="url(#soft)" transform="translate(0 1.5)"') + path(out(1), '#0b0a09') + path(out(0), 'url(#iron)');
  s += path(`M${L} ${T}H${R}V${T + 1}H${L}Z`, '#d8ccb4', 'opacity=".28"') + path(`M${x0 - line} ${y0 - line}H${x1 + line}V${y1 + line}H${x0 - line}Z`, '#080706');
  const side = d => d < 0 ? T : B;
  s += rubs.map(([x, n, d]) => path(`M${x} ${side(d)}h${n}l-2 ${-1 * d}h${4 - n}Z`, d < 0 ? '#cdbd9c' : '#8d7753', `opacity="${d < 0 ? .5 : .22}"`)).join('');
  s += plates.map(([x, n, d]) => path(`M${x} ${side(d) + .3 * d}h${n}l-2 ${-(m - line + .3) * d}h${4 - n}Z`, 'url(#bronze)', 'stroke="#0a0807" stroke-width=".6"')).join('');
  if (left) s += lozenge(L - tip * .32); else s += strap(L - .5, T - .5, 1, 1) + strap(L - .5, B + .5, 1, -1);
  if (right) s += lozenge(R + tip * .32); else s += strap(R + .5, T - .5, -1, 1) + strap(R + .5, B + .5, -1, -1);
  s += nicks.map(([x, n, z, d]) => path(`M${x} ${side(d) + 1 * d}l${n * .35} ${-(z + 1) * d}l${n * .3} ${.4 * d}L${x + n} ${side(d) + 1 * d}Z`, '#070605') +
    path(`M${x + n * .65} ${side(d) + (.6 - z) * d}L${x + n} ${side(d)}h.7L${x + n * .65 + .6} ${side(d) + (.4 - z) * d}Z`, '#d8c6a2', `opacity="${d < 0 ? .4 : .12}"`)).join('');
  // the opening is cut out last: nothing lies over the bars
  return svg(w, h, `<mask id="cut"><rect width="${w}" height="${h}" fill="#fff"/><rect x="${x0}" y="${y0}" width="${x1 - x0}" height="${y1 - y0}" fill="#000"/></mask><g mask="url(#cut)">${s}</g>`);
}

// a quiet frame for the small bars: thin and dark, both ends a blunt point with a bronze tip
// ends: how far the bronze reaches from each tip along the bar, left and right (0: only the tip); nicks: [x, width, side]
function small(w, h, o, ring, ends = [0, 0], nicks = []) {
  const [x0, y0, x1, y1] = o, m = 2, L = x0 - m, T = y0 - m, R = x1 + m, B = y1 + m, yc = (y0 + y1) / 2, tip = 4.5, flat = 2.5;
  const out = e => poly([[L, T - e], [R, T - e], [R + tip + e, yc - flat], [R + tip + e, yc + flat], [R, B + e], [L, B + e], [L - tip - e, yc + flat], [L - tip - e, yc - flat]]);
  if (ring) return svg(w, h, glow(w, h, o, out(0), out(.8), .22));
  const end = (x, d, far) => path(poly(far ? [[x + (tip + far) * d, T], [x + tip * d, T], [x, yc - flat], [x, yc + flat], [x + tip * d, B], [x + (tip + far * .6) * d, B], [x + (tip + far * .6 - 1.6) * d, B - 1.2], [x + (tip + 1.2) * d, B - 1.2], [x + (tip + 1.2) * d, T + 1.2], [x + (tip + far - 1.6) * d, T + 1.2]] :
    [[x + 2.2 * d, yc - 4.4], [x, yc - flat], [x, yc + flat], [x + 2.2 * d, yc + 4.4]]), 'url(#bronze)', 'stroke="#0a0807" stroke-width=".6"');
  const s = path(out(1.2), '#000', 'opacity=".55" filter="url(#soft)" transform="translate(0 1)"') + path(out(.8), '#0b0a09') + path(out(0), 'url(#rim)') +
    path(`M${L} ${T}H${R}V${T + .8}H${L}Z`, '#d8ccb4', 'opacity=".14"') + path(`M${x0 - .7} ${y0 - .7}H${x1 + .7}V${y1 + .7}H${x0 - .7}Z`, '#080706') + end(L - tip, 1, ends[0]) + end(R + tip, -1, ends[1]) +
    nicks.map(([x, n, d]) => path(`M${x} ${(d < 0 ? T : B) + d}l${n * .4} ${-2.2 * d}L${x + n} ${(d < 0 ? T : B) + d}Z`, '#070605')).join('');
  return svg(w, h, `<mask id="cut"><rect width="${w}" height="${h}" fill="#fff"/><rect x="${x0}" y="${y0}" width="${x1 - x0}" height="${y1 - y0}" fill="#000"/></mask><g mask="url(#cut)">${s}</g>`);
}

// Wear along the rims of the unit frames: grime, metal rubbed bright, a few nicks. Four units high, laid over the
// iron only. Eight stretches of 128, some worn and some nearly clean, each running out at both ends; a frame shows two of them.
const wear = (() => {
  const r = dice(11), HOW = [1, .3, .7, .1, .85, .45, .2, .6];
  let soft = '', nicks = '';
  HOW.forEach((k, i) => {
    for (let x = i * 128 + r(4, 20); x < i * 128 + 122; x += r(8, 40)) soft += `<ellipse cx="${x}" cy="${r(.4, 3.6)}" rx="${r(3, 17)}" ry="${r(.8, 2.4)}" fill="${r(0, 1) < .5 ? '#a18a64' : '#000'}" opacity="${(k * r(.2, .65)).toFixed(2)}"/>`;
    for (let x = i * 128 + r(6, 50); x < i * 128 + 120; x += r(10, 70) / (k + .3)) { const w = r(.8, 3), y = r(0, 1) < .7 ? 0 : 2.2; nicks += `<rect x="${x}" y="${y}" width="${w}" height="1.3" fill="#070605" opacity=".7"/><rect x="${x + w}" y="${y}" width=".6" height="1.3" fill="#d8c6a2" opacity=".3"/>`; }
  });
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 4"><filter id="b" x="-20%" y="-60%" width="140%" height="220%"><feGaussianBlur stdDeviation="1.6 .5"/></filter><linearGradient id="run"><stop offset="0" stop-color="#000"/><stop offset=".22" stop-color="#fff"/><stop offset=".78" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient>
<mask id="m">${HOW.map((_, i) => `<rect x="${i * 128}" width="128" height="4" fill="url(#run)"/>`).join('')}</mask><g mask="url(#m)"><g filter="url(#b)">${soft}</g>${nicks}</g></svg>`;
})();

// party and raid tiles: a rim of one and a half, corners cut; up to 40 stand three apart, so nothing more
const chamfer = (a, b, c) => poly([[a + c, a], [b - c, a], [b, a + c], [b, b - c], [b - c, b], [a + c, b], [a, b - c], [a, a + c]]);
const HOLE = '<mask id="cut"><rect width="32" height="32" fill="#fff"/><rect x="6" y="6" width="20" height="20" fill="#000"/></mask>';
const tile = svg(32, 32, `${HOLE}<g mask="url(#cut)">${path(chamfer(4, 28, 1.2), '#000', 'opacity=".5" filter="url(#near)" transform="translate(0 .6)"')}
${path(chamfer(4.5, 27.5, 1), '#0b0a09')}${path(chamfer(5, 27, .5), '#332f2a')}${path('M5.5 5H26.5V5.5H5.5Z', '#4b463e')}</g>`);
const tileRing = svg(32, 32, `${HOLE}<g mask="url(#cut)">${path(chamfer(4, 28, 1), '#fff', 'opacity=".35" filter="url(#near)"')}${path(chamfer(4.75, 27.25, .8), '#fff', 'opacity=".78"')}</g>`);
// inside the edge: threat, seen beside a target's ring
const tileInner = svg(32, 32, [1, .5, .32, .2, .1, .04].map((a, i) => `<rect x="${6.5 + i}" y="${6.5 + i}" width="${19 - 2 * i}" height="${19 - 2 * i}" fill="none" stroke="#fff" opacity="${a}"/>`).join(''));

// combo points: a small iron socket each
const pip = svg(16, 16, `<mask id="cut"><rect width="16" height="16" fill="#fff"/><rect x="5" y="5" width="6" height="6" fill="#000"/></mask><g mask="url(#cut)">${path(chamfer(3.5, 12.5, 1), '#000', 'opacity=".45" filter="url(#near)"')}
${path(chamfer(3.5, 12.5, 1), '#0b0a09')}${path(chamfer(4, 12, .7), '#2f2b27')}${path('M4.7 4H11.3V4.5H4.7Z', '#443f39')}</g>`);

// panels: a thin dark rim. Windows: a broader one, a short worn bronze strap on each corner
const hole = (w, a, b) => `<mask id="cut"><rect width="${w}" height="${w}" fill="#fff"/><rect x="${a}" y="${a}" width="${b - a}" height="${b - a}" fill="#000"/></mask>`;
const panel = svg(32, 32, `${hole(32, 8, 24)}<g mask="url(#cut)">${path(chamfer(6, 26, 1.5), '#000', 'opacity=".5" filter="url(#soft)" transform="translate(0 1)"')}
${path(chamfer(6, 26, 1.5), '#0b0a09')}${path(chamfer(6.7, 25.3, 1), '#2b2723')}${path('M7.7 6.7H24.3V7.2H7.7Z', '#443f38')}</g>`);
const corner = (x, y, dx, dy) => path(`M${x + 2 * dx} ${y}h${13 * dx}l${-3 * dx} ${3 * dy}h${-8.5 * dx}v${8.5 * dy}l${-3 * dx} ${3 * dy}v${-13 * dy}Z`, '#54432a', 'stroke="#0a0807" stroke-width=".7"');
const windowRim = svg(64, 64, `${hole(64, 12, 52)}<g mask="url(#cut)">${path(chamfer(8, 56, 2.5), '#000', 'opacity=".55" filter="url(#wide)" transform="translate(0 1.5)"')}
${path(chamfer(8, 56, 2.5), '#0b0a09')}${path(chamfer(9, 55, 2), '#2f2b26')}${path('M11 9H53V9.7H11Z', '#4b463e')}
${corner(9, 9, 1, 1)}${corner(55, 9, -1, 1)}${corner(9, 55, 1, -1)}${corner(55, 55, -1, -1)}${path('M11.5 11.5H52.5V52.5H11.5Z', '#0b0a09')}</g>`);

// a window's ground, laid over its flat colour: warm in the middle left, dark at the edges, a grain so that no bands show
const ground = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><defs><radialGradient id="in" cx=".36" cy=".5" r=".62"><stop offset="0" stop-color="#8f6f49" stop-opacity=".2"/><stop offset="1" stop-color="#8f6f49" stop-opacity="0"/></radialGradient>
<radialGradient id="out" cx=".45" cy=".5" r=".78"><stop offset=".45" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".5"/></radialGradient>
<filter id="grain" x="0" y="0" width="1" height="1"><feTurbulence type="fractalNoise" baseFrequency=".8" numOctaves="1" seed="4"/><feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 .5 0 0 0 -.2"/></filter></defs>
<rect width="512" height="512" fill="url(#in)"/><rect width="512" height="512" fill="url(#out)"/><rect width="512" height="512" filter="url(#grain)" opacity=".3"/></svg>`;

// dark parchment: stretched over the sheet; its darker edge is a picture of its own, that keeps its width
const paper = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><filter id="n" x="0" y="0" width="1" height="1"><feTurbulence type="fractalNoise" baseFrequency=".008 .013" numOctaves="5" seed="4"/><feColorMatrix values="0 0 0 0 .03 0 0 0 0 .02 0 0 0 0 .01 1.6 0 0 0 -.55"/></filter>
<filter id="f" x="0" y="0" width="1" height="1"><feTurbulence type="fractalNoise" baseFrequency=".5 .7" numOctaves="2" seed="2"/><feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 .9 0 0 0 -.38"/></filter>
<rect width="512" height="512" fill="#251d14"/><rect width="512" height="512" filter="url(#n)" opacity=".5"/><rect width="512" height="512" filter="url(#f)" opacity=".4"/></svg>`;
const paperEdge = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128"><filter id="b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="15"/></filter><filter id="c" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="2"/></filter>
<path d="M-60 -60H188V188H-60ZM4 4V124H124V4Z" fill="#000" fill-rule="evenodd" filter="url(#b)" opacity=".22"/><path d="M-20 -20H148V148H-20ZM0 0V128H128V0Z" fill="#000" fill-rule="evenodd" filter="url(#c)" opacity=".4"/></svg>`;

// the dots between a name and its number, one every four
const dots = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 4">${[0, 4, 8, 12, 16, 20, 24, 28].map(x => `<rect x="${x + 1}" y="1" width="1" height="1" fill="#fff"/>`).join('')}</svg>`;

// a 48 unit button in the middle of 64; corners: which ones have a bronze strap, as [x, y, length] with x, y -1 or 1
function button(metal, light, corners, nicks = []) {
  const x = 8, s = 48, c = 3;
  const oct = e => poly([[x + e + c, x + e], [x + s - e - c, x + e], [x + s - e, x + e + c], [x + s - e, x + s - e - c], [x + s - e - c, x + s - e], [x + e + c, x + s - e], [x + e, x + s - e - c], [x + e, x + e + c]]);
  return svg(64, 64, `<mask id="cut"><rect width="64" height="64" fill="#fff"/><rect x="11.5" y="11.5" width="41" height="41" fill="#000"/></mask><g mask="url(#cut)">
${path(oct(-1), '#000', 'opacity=".6" filter="url(#soft)" transform="translate(0 1)"')}${path(oct(-.5), '#0b0a09')}${path(oct(.5), `url(#${metal})`)}
${path(`M${x + 4} ${x + .5}H${x + s - 4}V${x + 1.5}H${x + 4}Z`, '#e4d8c0', `opacity="${light}"`)}${path('M11 11H53V53H11Z', '#080706')}
${corners.map(([dx, dy, k = 1]) => { const X = 32 - 23.5 * dx, Y = 32 - 23.5 * dy, p = (a, b) => [X + a * dx, Y + b * dy]; return path(poly([p(0, 9 * k), p(0, 3), p(3, 0), p(9 * k, 0), p(9 * k - 2, 2.6), p(3.6, 2.6), p(2.6, 3.6), p(2.6, 9 * k - 2)]), 'url(#bronze)', 'stroke="#0a0807" stroke-width=".6"'); }).join('')}
${nicks.map(([at, n, z, turn]) => path(`M${at} 7.5l${n * .35} ${z + 1}l${n * .3} -.4L${at + n} 7.5Z`, '#070605', `transform="rotate(${turn} 32 32)"`)).join('')}</g>`);
}
// inside the rim, over the icon: dark at the edges, a thread of light on top
const shade = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 41 41"><filter id="b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="3"/></filter>
<path d="M-20 -20H61V61H-20ZM.5 .5V40.5H40.5V.5Z" fill="#000" fill-rule="evenodd" filter="url(#b)" opacity=".9"/><rect width="41" height=".8" fill="#ffe9c8" opacity=".14"/></svg>`;
// which corners keep their bronze and how much, thrown; the edges bitten here and there ([at, width, depth, side turned to])
const BUTTONS = (() => {
  const r = dice(29), WHICH = [[[1, 1]], [[1, -1]], [[1, 1], [-1, -1]], [[1, 1], [1, -1]], [[-1, 1]], [[-1, -1], [1, -1]], [], [[-1, 1], [1, -1]]];
  return WHICH.map((c, i) => [c.map(([x, y]) => [x, y, r(.7, 1.45)]), Array.from({ length: [1, 0, 2, 0, 1, 0, 2, 1][i] }, () => [r(17, 44), r(2, 4), r(.6, 1.3), 90 * Math.floor(r(0, 3.99))])]);
})();
const buttons = Object.fromEntries(BUTTONS.flatMap(([c, n], i) => [[`button-${i + 1}`, { w: 128, h: 128, svg: button('worn', .16, c, n) }], [`button-${i + 1}-lit`, { w: 128, h: 128, svg: button('warm', .25, c, n) }]]));

// enamel: greys the game tints, light so that the colour stays
const fill = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 32" preserveAspectRatio="none"><defs>
${grad('enamel', [[0, '#fff'], [.12, '#f0f0f0'], [.46, '#dedede'], [.5, '#c6c6c6'], [1, '#9a9a9a']])}
<filter id="grain" x="0" y="0" width="1" height="1"><feTurbulence type="fractalNoise" baseFrequency=".3 .5" numOctaves="2" seed="4" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1.5 0 0 0 -.55"/></filter></defs>
<rect width="256" height="32" fill="url(#enamel)"/><rect width="256" height="32" filter="url(#grain)" opacity=".14"/></svg>`;

// Six of each frame, thrown; the game puts the left end of one to the right end of another (Core/Look.lua), so hardly any two
// on the screen are alike. Most of it is on the upper edge: on the dark lower one it soon looks dirty.
const COUNT = 6;
// one end's part of the rim, from a to b: bronze left on it (from: where it starts, by the point), bites, rubbed metal
function worn(r, a, b, from, deep) {
  const plates = [], nicks = [], rubs = [], at = (n) => r(a, b - n);
  if (from != null) {
    const top = r(0, 1), low = r(0, 1), n = r(7, 19), m = r(6, 10);
    if (top < .5) plates.push([from < a ? from : from - n, n, -1]);
    if (low < .25) plates.push([from < a ? from : from - m, m, 1]);
  }
  for (let i = Math.floor(r(0, 2.7)); i > 0; i--) { const n = r(1.6, 5.5); nicks.push([at(n), n, r(.5, 1) * deep, -1]); }
  if (r(0, 1) < .3) { const n = r(1.5, 3); nicks.push([at(n), n, r(.4, .7) * deep, 1]); }
  if (r(0, 1) < .6) { const n = r(6, 17); rubs.push([at(n), n, -1]); }
  return { plates, nicks, rubs };
}
const both = (a, b) => Object.fromEntries(Object.keys(a).map(k => [k, [...a[k], ...b[k]]]));
const throwAll = (name, seed, w, h, make) => Object.fromEntries(Array.from({ length: COUNT }, (_, i) => [`${name}-${i + 1}`, { w, h, svg: make(dice(seed + i * 7919)) }]));
const units = throwAll('unit', 101, 256, 128, r => frame(128, 64, [24, 13, 104, 51], { left: true, tip: 11, gem: 8.5, dull: r(0, .4), ...both(worn(r, 26, 53, 22, 1.7), worn(r, 75, 92, null, 1.7)),
  straps: [r(0, 1) < .2 ? null : [r(8, 26), r(8, 20)], r(0, 1) < .35 ? null : [r(7, 14), r(7, 13)]] }));
const casts = throwAll('cast', 211, 256, 64, r => frame(128, 32, [18, 7, 110, 25], { left: true, right: true, tip: 6.5, gem: 4.8, m: 2, line: .6, dull: r(0, .35), ...both(worn(r, 21, 53, 17, 1.1), worn(r, 75, 107, 111, 1.1)) }));
const smalls = throwAll('small', 307, 128, 64, r => small(64, 32, [14, 10, 50, 22], false, [0, 1].map(() => r(0, 1) < .4 ? 0 : r(3.5, 9)),
  [[14, 23], [40, 48]].flatMap(([a, b]) => r(0, 1) < .55 ? [[r(a, b), r(1.4, 2.8), r(0, 1) < .75 ? -1 : 1]] : [])));

module.exports = {
  fill: { w: 512, h: 64, svg: fill },
  ...units,
  wear: { w: 2048, h: 8, svg: wear },
  ...casts,
  ...smalls,
  tile: { w: 64, h: 64, svg: tile },
  panel: { w: 64, h: 64, svg: panel },
  window: { w: 128, h: 128, svg: windowRim },
  ground: { w: 512, h: 512, svg: ground },
  paper: { w: 512, h: 512, svg: paper },
  'paper-edge': { w: 128, h: 128, svg: paperEdge },
  dots: { w: 32, h: 4, svg: dots },
  pip: { w: 32, h: 32, svg: pip },
  'unit-ring': { w: 256, h: 128, svg: frame(128, 64, [24, 13, 104, 51], { left: true, tip: 11, gem: 8.5 }, true) },
  'small-ring': { w: 128, h: 64, svg: small(64, 32, [14, 10, 50, 22], true) },
  'tile-ring': { w: 64, h: 64, svg: tileRing },
  'tile-inner': { w: 64, h: 64, svg: tileInner },
  'button-shade': { w: 64, h: 64, svg: shade },
  ...buttons,
};
