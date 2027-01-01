// Her room's furniture: the crib, made up, with a cloth over its rail; the lamp; a low bookcase; and the box the older
// keepsakes go in. They are solids painted like the keepsakes (`solids.js`), so one hand draws everything in the room.
// The bed is flat and tidy: nothing in it may look like someone lying there.

// Where a keepsake can stand: the foot of each, in the picture's points, in the order they fill. No two are nearer
// than 46 points, so each keeps a 44 point target on the narrowest phone. On the sill they stand clear of the crib.
const PLACES = [[127, 327], [219, 327], [173, 327], [265, 327], [25, 357], [71, 357], [71, 407], [25, 407]];
const CHEST = [[298, 408], [50, 50]];
// The lamp's light, and the distance in points at which half of it is left.
const LAMP = { at: [352, 334], half: 130 };

const FURNITURE = (() => {
  if (typeof Solids === 'undefined') globalThis.Solids = require('./solids.js');
  const { abs, min, max, sin, cos, hypot, floor, exp } = Math;
  const { clamp, mixN, ease, smin, noise, pick, boxD, canD, rodD } = Solids;
  const UNIT = 20, CT = cos(0.2);

  const WHITE = ['#B4917C', '#F3E7DB', '#FFFFFF'];
  // Painted wood: brush marks along `u`, and a little wear.
  const paintwork = (u, v, w, more = 0) => ({
    ramp: WHITE, shift: (noise(u * 1.6, v * 16, w * 16) - 0.5) * 0.1 + (noise(u * 7, v * 7, w * 7) - 0.5) * 0.06 + more, shine: 0.16, gloss: 14,
  });
  const cloth = (ramp, x, y, z, more = 0) => ({
    ramp, shift: sin(x * 74) * sin(y * 74) * 0.025 + (noise(x * 9, y * 9, z * 9) - 0.5) * 0.12 + more, shine: 0.02, gloss: 4,
  });
  const wood = (u, v, w, more = 0) => {
    const grain = noise(u * 2.2, v * 17 + sin(u * 2.4) * 0.9, w * 8), fine = noise(u * 5, v * 60, w * 40);
    return { ramp: ['#6B3D26', '#BD7F50', '#EDBD8E'], shift: (grain - 0.5) * 0.28 + (fine - 0.5) * 0.08 + more, shine: 0.12, gloss: 8 };
  };

  // --- crib
  const CRIB = { post: 4.6, rail: 4.98, slats: 11 };
  const step = 2 * CRIB.post / CRIB.slats;
  // The cloth hangs in soft folds that open towards the hem.
  const HANG = { x: 2.25, half: 1.3 };
  // Four folds, no two as wide or as deep, that start at the rail and run out at the hem.
  const FOLDS = [[-0.92, 0.17, 0.085], [-0.3, 0.13, 0.055], [0.34, 0.2, 0.1], [0.98, 0.14, 0.065]];
  const fold = (u, y) => { let d = 0; const v = u * (1 - 0.05 * (CRIB.rail - y)); for (const [at, wide, deep] of FOLDS) d += deep * exp(-(((v - at - 0.03 * sin(y * 1.7 + at * 3)) / wide) ** 2)); return (d - 0.045) * ease(CRIB.rail + 0.25, 4.3, y); };
  const hemAt = u => 3.1 + 0.05 * sin(u * 3.3 + 1) - 0.05 * u;
  const FOLDED = { x: -2.92, half: 1.14 };
  function crib(x, y, z) {
    Solids.part = 0;
    const side = abs(x) - CRIB.post;
    // Turned posts: a foot, a collar under the knob, and the knob.
    const post = hypot(side, z), waist = 0.27 + 0.05 * exp(-(((y - 0.35) / 0.16) ** 2)) - 0.05 * ease(0.2, 0, y);
    let d = max(post - waist, y - 5.08, -y) * 0.9;
    d = min(d, hypot(max(post - 0.29, 0), max(abs(y - 5.1) - 0.02, 0)) - 0.04);
    d = min(d, hypot(side, (y - 5.4) * 1.02, z) - 0.31);
    d = min(d, rodD(x, y, z, -CRIB.post, CRIB.rail, 0, CRIB.post, CRIB.rail, 0, 0.23, 0.23));
    d = min(d, boxD(x, y - 1.32, z, CRIB.post, 0.3, 0.17, 0.12));
    const slat = x - (clamp(Math.round(x / step - 0.5), -5, 4) + 0.5) * step;
    d = min(d, boxD(slat, y - 3.1, z, 0.125, 1.8, 0.085, 0.07));
    // A flat mattress in its sheet, with a seam round the edge, and a blanket folded on one end.
    const top = 2.2, tuck = 0.02 * noise(x * 2.4, y * 3, z * 2.4);
    d = pick(d, boxD(x, y - 1.6, z + 1.55, CRIB.post - 0.45, 0.6 - tuck, 1.05, 0.2), 1);
    for (let i = 0; i < 3; i++) {
      const wide = FOLDED.half - i * 0.03, wave = 0.018 * sin(x * 4 + i * 2);
      d = pick(d, boxD(x - FOLDED.x - i * 0.03, y - top - 0.16 - i * 0.25 + wave, z + 1.5, wide, 0.125, 0.86 - i * 0.02, 0.12), 2 + i);
    }
    // Over the rail: the front, the turn, and a short flap behind.
    const u = x - HANG.x;
    if (abs(u) < HANG.half + 0.6) {
      const down = ease(CRIB.rail, 3.2, y), wide = HANG.half + 0.07 * down;
      // Its edges hang a little crooked, and its corners are soft.
      const edge = abs(u + 0.05 * sin(y * 2.6)) - wide, low = hemAt(u) - y;
      const outline = min(max(edge + 0.12, low + 0.12), 0) + hypot(max(edge + 0.12, 0), max(low + 0.12, 0)) - 0.12;
      const front = max(abs(z - 0.32 - 0.12 * down - fold(u, y)) - 0.03, y - CRIB.rail) * 0.62;
      const over = max(abs(hypot(y - CRIB.rail, z) - 0.3 - 0.025 * sin(u * 5.1 + 1.8)) - 0.03, CRIB.rail - y) * 0.9;
      const behind = max(abs(z + 0.3 + 0.03 * sin(u * 6)) - 0.03, y - CRIB.rail, 4.25 - 0.06 * u - y);
      d = pick(d, max(min(front, over), outline), 5);
      d = pick(d, max(behind, abs(u - 0.12) - HANG.half), 6);
    } else d = min(d, boxD(u, y - 4.15, z - 0.1, HANG.half + 0.25, 1.35, 0.75));
    return d;
  }
  function cribPaint(x, y, z, id) {
    if (id === 1) {
      const seam = exp(-(((y - 2.02) / 0.025) ** 2)) + exp(-(((y - 1.2) / 0.025) ** 2));
      return cloth(['#7FA3C2', '#C3DEEF', '#F4FAFD'], x, y, z, -0.22 * seam);
    }
    if (id > 1 && id < 5) {
      // Each layer is dark where it lies on the next, and its fold shows as a line round the front.
      const up = y - 2.2 - (id - 2) * 0.25 + 0.018 * sin(x * 4 + (id - 2) * 2);
      const crease = -0.3 * ease(0.09, 0.03, up) - 0.16 * exp(-(((up - 0.17) / 0.02) ** 2));
      return cloth(['#4A779F', '#86B4D6', '#C6E2F1'], x, y * 1.2, z, 0.05 + crease);
    }
    if (id === 5 || id === 6) {
      const u = x - HANG.x, up = y - (id === 5 ? hemAt(u) : 4.25), hem = exp(-(((up - 0.17) / 0.016) ** 2));
      const stitch = abs(up - 0.17) < 0.022 && ((u * 7 + 50) % 1) < 0.55;
      const side = HANG.half + 0.07 * ease(CRIB.rail, 3.2, y) - abs(u);
      return { ...cloth(stitch ? ['#C98A68', '#FFE3CC', '#FFFFFF'] : ['#A85A3A', '#EF9E70', '#FFD0AC'], x, y, z, (id === 5 ? 1.1 * fold(u, y) + 0.05 : -0.2) - 0.14 * hem - 0.1 * exp(-(((side - 0.07) / 0.02) ** 2))), floor: 0.3 };
    }
    const upright = abs(y - CRIB.rail) > 0.3 && abs(y - 1.32) > 0.32;
    // Where a slat goes into its rail there is a shadow.
    const joint = upright && abs(x) < CRIB.post - 0.3 ? -0.22 * (ease(4.35, 4.8, y) + ease(1.95, 1.6, y)) : 0;
    return upright ? paintwork(y, x, z, joint) : paintwork(x, y, z);
  }

  // --- lamp: a paper shade on a turned pole.
  const SHADE = { low: 4.6, high: 6.55, wide: 1.2, narrow: 0.7 };
  function lamp(x, y, z) {
    Solids.part = 0;
    const q = hypot(x, z);
    let d = canD(x, y - 0.1, z, 0.78, 0.1, 0.07);
    d = smin(d, max(q - 0.1 - 0.24 * exp(-(y - 0.18) * 9), 0.05 - y, y - 5) * 0.75, 0.06);
    d = min(d, canD(x, y - 4.2, z, 0.15, 0.07, 0.05));
    const at = clamp((y - SHADE.low) / (SHADE.high - SHADE.low)), wall = mixN(SHADE.wide, SHADE.narrow, at) - 0.03 * sin(at * Math.PI);
    d = pick(d, max(abs(q - wall) - 0.025, SHADE.low - y, y - SHADE.high) * 0.9, 1);
    for (const [r, h] of [[SHADE.wide, SHADE.low], [SHADE.narrow, SHADE.high]]) d = pick(d, hypot(q - r, y - h) - 0.048, 2);
    return d;
  }
  function lampPaint(x, y, z, id) {
    if (!id) return { ...wood(y, x, z, -0.02), ramp: ['#5A3222', '#A2684A', '#E3AC82'], shine: 0.6, gloss: 20 };
    const rib = noise(Math.atan2(x, z) * 14, 1, 2) - 0.5, up = clamp((y - SHADE.low) / (SHADE.high - SHADE.low));
    if (id === 2) return { ramp: ['#A8763C', '#EBC078', '#FFF0C4'], shift: 0, shine: 0.3, gloss: 14, lit: ['#D98F4A', '#F6CB86'] };
    const warm = 1 - abs(up - 0.42) * 1.2, h = Solids.blend([244, 184, 104], [255, 240, 200], clamp(warm)).map(v => Math.round(v).toString(16).padStart(2, '0')).join('');
    return { ramp: ['#D3A05C', '#FCE0A2', '#FFF7DC'], shift: rib * 0.1 + 0.08 * warm, shine: 0.08, gloss: 6, lit: ['#EDA85A', '#' + h] };
  }

  // --- bookcase: painted like the crib, open at the front, with folded blankets on its lowest shelf.
  const CASE = { half: 2.33, deep: 1.0, top: 4.66, shelf: 2.12 };
  const PILE = [[0.62, 1.55, 0.2], [0.98, 1.46, 0.17], [1.3, 1.36, 0.16]];
  function bookcase(x, y, z) {
    Solids.part = 0;
    const w = z + CASE.deep; // its middle is behind the front
    let d = boxD(x, y - CASE.top + 0.13, w, CASE.half + 0.08, 0.13, CASE.deep + 0.07, 0.05);
    d = min(d, boxD(abs(x) - CASE.half + 0.12, y - 2.25, w, 0.12, 2.25, CASE.deep, 0.03));
    d = min(d, boxD(x, y - CASE.shelf + 0.09, w - 0.02, CASE.half - 0.1, 0.09, CASE.deep - 0.02, 0.03));
    d = min(d, boxD(x, y - 0.24, w, CASE.half - 0.1, 0.18, CASE.deep - 0.02, 0.04));
    d = pick(d, max(boxD(x, y - 2.2, w + CASE.deep - 0.06, CASE.half - 0.1, 2.1, 0.06), -hypot(((x + 20) % 0.62) - 0.31, w + CASE.deep - 0.125) + 0.022), 1);
    PILE.forEach(([h, wide, thick], i) => {
      const sag = 0.02 * sin(x * 3 + i * 2);
      d = pick(d, boxD(x + 0.12 - i * 0.05, y - h + sag, w - 0.1, wide, thick, 0.72, thick * 0.9), 2 + i);
    });
    return d;
  }
  function casePaint(x, y, z, id) {
    if (id === 0) return abs(x) > CASE.half - 0.26 && y < CASE.top - 0.28 ? paintwork(y, x, z) : paintwork(x, y, z);
    if (id === 1) return { ...paintwork(y, x, z), ramp: ['#C39A7C', '#E6CBB1', '#F6E2CC'], shift: (noise(x * 14, y * 1.4, 2) - 0.5) * 0.04 };
    // The edge of each fold shows as a line round the front.
    const [h] = PILE[id - 2], crease = z > -0.5 ? -0.22 * exp(-(((y - h) / 0.018) ** 2)) : 0;
    return cloth([['#A2563F', '#EDA88F', '#FFD6C2'], ['#5F86A8', '#AFCFE6', '#E4F2FA'], ['#B98A3E', '#F5D592', '#FFF1CC']][id - 2], x, y, z, crease);
  }

  // --- the box: planks, a lid with a lip, and a brass catch.
  const BOX = { half: 1.16, deep: 0.85, body: 1.62, lid: 2.12 };
  function chest(x, y, z) {
    Solids.part = 0;
    const w = z + BOX.deep;
    let d = boxD(x, y - 0.84, w, BOX.half, 0.8, BOX.deep, 0.04);
    for (const at of [0.58, 1.1]) d = max(d, -(hypot(y - at, max(w - BOX.deep + 0.02, -0.04)) - 0.022));
    d = min(d, boxD(abs(x) - BOX.half + 0.13, y - 0.83, w - 0.03, 0.15, 0.83, BOX.deep, 0.03));
    d = pick(d, boxD(x, y - 1.89, w, BOX.half + 0.08, 0.23, BOX.deep + 0.07, 0.09), 1);
    d = pick(d, boxD(x, y - 1.62, z - 0.1, 0.2, 0.28, 0.05, 0.04), 2);
    d = pick(d, max(hypot(x, y - 1.5) - 0.09, abs(z - 0.15) - 0.05), 2);
    return d;
  }
  function chestPaint(x, y, z, id) {
    if (id === 2) return hypot(x, y - 1.49) < 0.035 ? { ramp: ['#2E1A12', '#4A2A1A', '#6B3D26'], shift: 0, shine: 0, gloss: 1 }
      : { ramp: ['#7E4E1C', '#DDA748', '#FFEDB4'], shift: (noise(x * 20, y * 20, z * 20) - 0.5) * 0.1, shine: 0.7, gloss: 22 };
    if (id === 1) return wood(x, z * 0.8 + y * 0.5, y, 0.06);
    return abs(x) > BOX.half - 0.3 ? wood(y, x, z, 0.03) : wood(x + floor((y + 0.06) / 0.52) * 7, y, z, (floor(y / 0.55) % 2) * 0.05 - 0.03);
  }

  // Each piece, the point its front stands on, the points around it to paint, how its shadow leaves the floor, and what
  // it keeps in shadow under it: half its width, its back, its front, and how dark.
  const edges = (a, b) => (x, z) => ease(a + 0.9, a, abs(x)) * ease(2.6, 0.6, z) * ease(-b - 2.4, -b, z);
  const PIECES = [
    { solid: lamp, paint: lampPaint, foot: [352, 440], area: [318, 302, 68, 150], floor: edges(1.1, 0.6), base: [0.7, -0.7, 0.7, 0.15] },
    { solid: bookcase, paint: casePaint, foot: [47.5, 451], area: [0, 340, 112, 124], floor: edges(2.6, 2), base: [2.3, -2, 0, 0.42] },
    { solid: chest, paint: chestPaint, foot: [323, 458], area: [272, 402, 102, 72], floor: edges(1.5, 1.7), base: [1.1, -1.7, 0, 0.42] },
    { solid: crib, paint: cribPaint, foot: [196, 446], area: [90, 326, 212, 134], floor: edges(4.75, 2.6), base: [4.3, -1.6, -0.6, 0.4] },
  ];

  /// Lamplight left at a point of the picture.
  const lampShare = (x, y) => 1 / (1 + (hypot(x - LAMP.at[0], y - LAMP.at[1]) / LAMP.half) ** 2);

  function light(piece, night) {
    if (!night) { const n = hypot(0.52, 0.66, 0.54), l = [-0.52 / n, 0.66 / n, 0.54 / n, 1]; return () => l; }
    const [fx, fy] = piece.foot;
    if (piece.solid === lamp) return (x, y, z) => { const v = [x * 0.6 + 0.2, 5 - y, 0.9], n = hypot(...v); return [v[0] / n, v[1] / n, v[2] / n, 1 / (1 + ((5 - y) / 5) ** 2)]; };
    return (x, y, z) => {
      const v = [(LAMP.at[0] - fx) / UNIT - x, (fy - LAMP.at[1]) / UNIT / CT - y + 0.8, 2.6 - z], n = hypot(...v);
      return [v[0] / n, v[1] / n, v[2] / n, lampShare(fx + x * UNIT, fy - y * UNIT)];
    };
  }

  // RGBA pixels of one piece, `scale` for each of the picture's points.
  function pixels(piece, night, scale, spread) {
    const [left, top, w, h] = piece.area, [fx, fy] = piece.foot, wide = w * scale, high = h * scale;
    return { left, top, wide, high, data: Solids.render({
      wide, high, night, spread, distance: piece.solid, paint: piece.paint, floor: piece.floor, sharp: 4, reach: 5.2,
      under: (x, z) => { const [half, back, front, dark] = piece.base; return dark * exp(-1.2 * max(abs(x) - half, 0) - 0.5 * max(back - z, z - front, 0) ** 1.4); }, light: light(piece, night),
      at: (i, j) => [(left + i / scale - fx) / UNIT, (fy - top - j / scale) / UNIT],
    }) };
  }
  return { PIECES, pixels };
})();

// Stands the furniture in the painted room.
function furnish(c, night, spread = 2) {
  for (const piece of FURNITURE.PIECES) {
    const { left, top, wide, high, data } = FURNITURE.pixels(piece, night, Q, spread), layer = cv(wide, high);
    layer.getContext('2d').putImageData(new ImageData(data, wide, high), 0, 0);
    c.drawImage(layer, left, top, wide / Q, high / Q);
  }
}
if (typeof module !== 'undefined') module.exports = { FURNITURE, PLACES, CHEST, LAMP };
