// What a letter leaves in her room. Each keepsake is modelled as a solid and painted from it: one light, a soft
// shadow side, and the dark line where it touches what it stands on. By day the light is the window's, from the
// upper left; by night it is the lamp's, from the right.
//
// keepsake(name, night, pixels), or `star2` for the star in its second color, gives RGBA pixels of a square `KEEP.span` units wide, seen a little from above.
// It stands on y 0, which is `KEEP.foot` of the way down the picture. `solids.js` paints it.
const KEEP = { names: ['star', 'book', 'flower', 'globe', 'heart', 'moon'], span: 3, foot: 0.86 };

const keepsake = (() => {
  if (typeof Solids === 'undefined') globalThis.Solids = require('./solids.js');
  const { abs, min, max, sqrt, sin, cos, atan2, hypot, exp, PI } = Math;
  const { clamp, mixN, ease, smin, noise, pick, boxD, canD, eggD, rodD, cushion, turn, render } = Solids;

  // --- star: a carved wooden star, gilded, standing on two points and leaning back a little.
  const STAR = { R: 1.0, r: 0.45, deep: 0.3 };
  const starSpace = (x, y, z) => { const [b, c] = turn(y, z, -0.14); return [x, b - 0.86, c]; };
  function star(x, y, z) {
    const [u, v, w] = starSpace(x, y, z), sector = PI / 5;
    let a = atan2(u, v); a = abs(((a % (2 * sector)) + 3 * sector) % (2 * sector) - sector);
    const q = hypot(u, v), px = q * cos(a), py = q * sin(a), pz = abs(w), { R, r, deep } = STAR;
    // The facet through the middle, a point of the star and the notch beside it.
    const nx = r * sin(sector) * deep, ny = (R - r * cos(sector)) * deep, nz = R * r * sin(sector), n = hypot(nx, ny, nz);
    Solids.part = 0;
    return max((px * nx + py * ny + pz * nz - R * nx) / n - 0.045, px - R + 0.03);
  }
  function starPaint(x, y, z) {
    const [u, v, w] = starSpace(x, y, z), sector = PI / 5;
    let a = atan2(u, v); a = abs(((a % (2 * sector)) + 3 * sector) % (2 * sector) - sector);
    const q = hypot(u, v), ridge = min(q * sin(a), q * sin(sector - a)), worn = ease(0.035, 0, ridge + 0.03 * noise(u * 9, v * 9, 3)) * 0.55;
    const brush = noise(u * 5 + v * 21, v * 5 - u * 21, w * 4) * 0.6 + noise(u * 30, v * 30, w * 30) * 0.4;
    return { ramp: ['#9A5A22', '#EDB13F', '#FFE39A'], shift: (brush - 0.5) * 0.16 + worn * 0.3, shine: 0.4, gloss: 22 };
  }

  // --- book: cloth over boards, standing, turned so that its pages show.
  const BOOK = { w: 0.62, h: 0.92, t: 0.24 };
  const bookSpace = (x, y, z) => { const [a, c] = turn(x, z, -0.62); return [a, y - BOOK.h, c]; };
  function book(x, y, z) {
    const [u, v, w] = bookSpace(x, y, z), { w: a, h, t } = BOOK;
    Solids.part = 0;
    let d = boxD(u + 0.02, v, w, a - 0.05, h - 0.05, t - 0.05, 0.01);
    const covers = boxD(u, v, abs(w) - t + 0.03, a, h, 0.035, 0.03);
    d = pick(d, covers, 1);
    // The spine is round, and there is a groove where the boards hinge.
    const spine = max(hypot((u + a - 0.02) * 1.5, w) - t - 0.01, abs(v) - h + 0.005, u + a - 0.06);
    d = pick(d, spine * 0.8, 2);
    const groove = hypot(u + a - 0.13, abs(w) - t - 0.012) - 0.022;
    d = max(d, -groove);
    // The ribbon falls out at the foot of the pages and lies on the ground.
    const fall = v + h, bend = 0.1 * sin(max(0, 0.5 - fall) * 5);
    const ribbon = boxD(u - a - 0.03 - bend * 0.7, fall - 0.24, w - 0.05, 0.012, 0.24, 0.055, 0.01);
    return pick(d, ribbon, 3);
  }
  function bookPaint(x, y, z, id) {
    const [u, v, w] = bookSpace(x, y, z), { w: a, h, t } = BOOK;
    if (id === 3) return { ramp: ['#8E2F3A', '#D9525A', '#FF9C8E'], shift: 0, shine: 0.2, gloss: 12 };
    if (id === 0) {
      const leaf = noise(w * 60, 1, 1) * 0.7 + noise(w * 26, 5, v * 1.5) * 0.3;
      return { ramp: ['#B08F6C', '#F1DFC0', '#FFF8E8'], shift: (leaf - 0.5) * 0.38, shine: 0, gloss: 1 };
    }
    const weave = (sin(u * 150) * sin(v * 150)) * 0.05 + (noise(u * 14, v * 14, w * 14) - 0.5) * 0.12;
    const cloth = { ramp: ['#23436E', '#4C7FB4', '#A5CDEA'], shift: weave, shine: 0.12, gloss: 8 };
    const gold = { ramp: ['#9A6A2A', '#E9BC5C', '#FFEDB0'], shift: weave, shine: 0.5, gloss: 18 };
    if (id === 2) return abs(abs(v) - 0.56) < 0.03 || abs(abs(v) - 0.68) < 0.014 ? gold : cloth;
    if (w > t - 0.01) {
      // A gilt frame and a small sprig, pressed into the cloth.
      const p = u - 0.1, e = max(abs(p) - 0.4, abs(v) - 0.74);
      if (abs(e) < 0.014) return gold;
      const s = clamp((v + 0.4) / 0.8), stem = abs(p - 0.05 * sin(s * PI));
      if (abs(v) < 0.4 && stem < 0.014) return gold;
      for (const [at, side] of [[-0.18, 1], [-0.05, -1], [0.1, 1], [0.24, -1], [0.42, 0]]) {
        const [lx, ly] = turn(p - side * 0.12 - 0.04, v - at - 0.06, side * 0.75);
        if ((lx / 0.05) ** 2 + (ly / 0.12) ** 2 < 1) return gold;
      }
    }
    return cloth;
  }

  // --- flower: one bloom in a clay pot, its face turned up to the light.
  const BLOOM = { x: 0.06, y: 1.55, z: 0.22 };
  const bloomSpace = (x, y, z) => { let [a, c] = turn(x - BLOOM.x, z - BLOOM.z, 0.22), b; [b, c] = turn(y - BLOOM.y, c, 0.42); return [a, b, c]; };
  function flower(x, y, z) {
    const q = hypot(x, z), wide = mixN(0.36, 0.52, clamp(y / 0.62));
    Solids.part = 0;
    let d = max(hypot(max(q - wide + 0.04, 0), max(abs(y - 0.32) - 0.28, 0)) - 0.04, q - wide) * 0.92;
    d = smin(d, hypot(max(q - 0.53, 0), max(abs(y - 0.63) - 0.07, 0)) - 0.035, 0.03);
    d = max(d, -canD(x, y - 0.8, z, 0.47, 0.13, 0.02));
    d = pick(d, max(q - 0.48, abs(y - 0.6) - 0.05 - 0.03 * noise(x * 9, 1, z * 9)), 1);
    let stem = rodD(x, y, z, 0, 0.6, 0, -0.05, 1.05, 0.05, 0.045, 0.04);
    stem = smin(stem, rodD(x, y, z, -0.05, 1.05, 0.05, BLOOM.x, BLOOM.y, BLOOM.z - 0.08, 0.04, 0.05), 0.05);
    d = pick(d, stem, 2);
    // Two leaves, folded along the middle and bent over at the tip.
    for (const [side, foot, lean, size] of [[-1, 0.72, 0.95, 1], [1, 0.68, 0.8, 0.86]]) {
      let u = x * side, v = y - foot, w = z - 0.08;
      [u, v] = turn(u, v, lean);
      v -= 0.36 * size;
      const away = hypot(u, v, w);
      if (away > 0.75) { d = min(d, away - 0.6); continue; }
      w += 0.45 * v * v - abs(u) * 0.42;
      d = pick(d, eggD(u, v, w, 0.155 * size, 0.4 * size, 0.03) * 0.6, 3);
    }
    const [a, b, c] = bloomSpace(x, y, z), far = hypot(a, b, c);
    if (far < 0.9) {
      for (let ring = 0; ring < 2; ring++) {
        const count = ring ? 6 : 8, step = 2 * PI / count, off = ring ? 0.4 : 0;
        let t = atan2(a, b) + off; const k = Math.round(t / step); t -= k * step;
        const r = hypot(a, b), u = r * sin(t), v = r * cos(t), long = (ring ? 0.2 : 0.29) * (1 + 0.08 * sin(k * 2.4 + ring));
        const cup = c - (ring ? 0.1 : 0) - (ring ? 0.55 : 0.32) * v * v + 0.9 * u * u - 0.02 * (k % 2);
        d = pick(d, eggD(u, v - long, cup, ring ? 0.13 : 0.19, long, 0.035) * 0.62, 4 + ring);
      }
      d = pick(d, eggD(a, b, c - 0.1, 0.13, 0.13, 0.1) - 0.012 * noise(a * 34, b * 34, 2), 6);
    } else d = min(d, far - 0.8);
    return d;
  }
  function flowerPaint(x, y, z, id) {
    const n = noise(x * 12, y * 12, z * 12) - 0.5;
    if (id === 0) {
      const ring = noise(1, y * 30, 2) - 0.5, band = abs(y - 0.36) < 0.05;
      return { ramp: band ? ['#A88468', '#F6E4CC', '#FFF7EA'] : ['#8A4028', '#D27A50', '#F6B488'], shift: ring * 0.14 + n * 0.14, shine: 0.1, gloss: 8 };
    }
    if (id === 1) return { ramp: ['#33211C', '#5E4032', '#8A6450'], shift: n * 0.6, shine: 0, gloss: 1 };
    if (id === 2) return { ramp: ['#2E5F3E', '#5E9C55', '#A6CF7E'], shift: n * 0.1, shine: 0.1, gloss: 8 };
    if (id === 3) {
      const side = x < 0 ? -1 : 1, [u] = turn(x * side, y - (side < 0 ? 0.72 : 0.68), side < 0 ? 0.95 : 0.8);
      return { ramp: ['#2E5F3E', '#5E9C55', '#B4D98A'], shift: n * 0.14 + (abs(u) < 0.014 ? 0.25 : 0), shine: 0.2, gloss: 12 };
    }
    if (id === 6) return { ramp: ['#A8621E', '#F0B23C', '#FFE48E'], shift: (noise(x * 34, y * 34, z * 34) - 0.5) * 0.5, shine: 0.1, gloss: 6 };
    const [a, b] = bloomSpace(x, y, z), r = hypot(a, b), vein = noise(atan2(a, b) * 11, r * 2, id) - 0.5;
    return { ramp: ['#A83E5C', id === 5 ? '#F08AA0' : '#EE7C95', '#FFCBD2'], shift: vein * 0.2 + ease(0.12, 0.6, r) * 0.18 - 0.12, shine: 0.05, gloss: 6 };
  }

  // --- globe: painted seas and land in a brass ring, on a turned foot.
  const GLOBE = { r: 0.74, y: 1.12, lean: 0.41 };
  const LANDS = [
    [[-17, 15], [-10, 30], [-6, 36], [10, 37], [20, 32], [33, 31], [43, 12], [51, 11], [41, -4], [40, -16], [32, -29], [19, -35], [12, -18], [9, 0], [8, 5], [-8, 4]],
    [[-10, 37], [-9, 43], [-1, 44], [-4, 48], [6, 53], [9, 57], [6, 60], [14, 68], [28, 71], [45, 67], [60, 70], [75, 72], [90, 74], [110, 73], [130, 71], [130, 40], [120, 30], [108, 20], [100, 8], [95, 17], [88, 22], [80, 10], [76, 10], [72, 21], [60, 25], [50, 28], [57, 20], [44, 13], [35, 29], [36, 36], [27, 37], [23, 37], [19, 41], [13, 45], [17, 39], [9, 44], [3, 42], [-1, 37]],
    [[-6, 50], [1, 51], [-2, 56], [-5, 58], [-5, 54]],
    [[-80, 9], [-72, 12], [-60, 9], [-50, 1], [-35, -6], [-39, -18], [-48, -27], [-58, -38], [-66, -54], [-74, -50], [-71, -20], [-81, -5]],
    [[-52, 60], [-42, 60], [-22, 70], [-20, 80], [-45, 82], [-62, 76]],
    [[44, -25], [47, -25], [50, -15], [44, -17]],
  ];
  const isLand = (lon, lat) => LANDS.some(p => { let c = false; for (let i = 0, j = p.length - 1; i < p.length; j = i++) { const [a, b] = p[i], [e, f] = p[j]; if (b > lat !== f > lat && lon < (e - a) * (lat - b) / (f - b) + a) c = !c; } return c; });
  const globeSpace = (x, y, z) => { const [a, b] = turn(x, y - GLOBE.y, GLOBE.lean); return [a, b, z]; };
  function globe(x, y, z) {
    const [a, b, c] = globeSpace(x, y, z), { r } = GLOBE;
    Solids.part = 0;
    let d = hypot(a, b, c) - r;
    // The ring goes round behind the right side, from pole to pole.
    const ring = hypot(max(abs(hypot(a, b) - r - 0.1) - 0.03, 0), max(abs(c) - 0.045, 0)) - 0.012;
    d = pick(d, max(ring, -a - 0.05), 1);
    d = pick(d, rodD(a, b, c, 0, r - 0.05, 0, 0, r + 0.17, 0, 0.032, 0.04), 1);
    d = pick(d, rodD(a, b, c, 0, -r + 0.05, 0, 0, -r - 0.17, 0, 0.032, 0.04), 1);
    // The foot, turned on a lathe.
    const q = hypot(x, z);
    const foot = max(q - 0.5 + 0.42 * ease(0.03, 0.2, y) - 0.05 * exp(-(((y - 0.22) / 0.035) ** 2)), y - 0.32, -y) * 0.62;
    return pick(d, foot, 2);
  }
  function globePaint(x, y, z, id) {
    if (id === 1) return { ramp: ['#7E4E1C', '#DDA748', '#FFEDB4'], shift: 0, shine: 0.8, gloss: 26 };
    if (id === 2) { const g = noise(x * 6, y * 40, z * 6) - 0.5; return { ramp: ['#5A2F1E', '#A2643E', '#DDA374'], shift: g * 0.2, shine: 0.3, gloss: 16 }; }
    const [a, b, c] = globeSpace(x, y, z), r = hypot(a, b, c), lat = Math.asin(b / r) * 180 / PI, lon = atan2(a, c) * 180 / PI + 12;
    const wobble = noise(lon / 5, lat / 5, 1) * 5 - 2.5, on = isLand(lon + wobble, lat + wobble * 0.6), n = noise(lon / 9, lat / 9, 4) - 0.5;
    const near = !on && (isLand(lon + wobble + 3, lat + wobble * 0.6) || isLand(lon + wobble - 3, lat + wobble * 0.6 + 2) || isLand(lon + wobble, lat + wobble * 0.6 - 3));
    const line = min(abs(((lat + 375) % 30) - 15), abs(((lon + 375) % 30) - 15) * cos(lat * PI / 180)) < 0.7;
    if (on) return { ramp: lat > 62 ? ['#8C97A8', '#EDE8DA', '#FFFFFF'] : ['#54733C', n > 0.12 ? '#D3B26A' : '#9DBB62', '#E2E5A0'], shift: n * 0.22, shine: 0.45, gloss: 40 };
    return { ramp: ['#1F4A74', near ? '#7DBBD4' : '#4A93BE', '#B4E2EC'], shift: n * 0.12 + (line ? 0.14 : 0), shine: 0.55, gloss: 40 };
  }

  // --- heart: felt, stuffed and stitched, lying back on its side.
  const heartEdge = (x, y) => {
    x = abs(x);
    if (x + y > 1) return hypot(x - 0.25, y - 0.75) - sqrt(2) / 4;
    const t = 0.5 * max(x + y, 0);
    return sqrt(min(x * x + (y - 1) ** 2, (x - t) ** 2 + (y - t) ** 2)) * Math.sign(x - y);
  };
  const HEART = 1.45;
  const heartSpace = (x, y, z) => { let [b, c] = turn(y, z, -0.26), a; [a, b] = turn(x + 0.62, b, 0.7); return [a / HEART, b / HEART, c / HEART]; };
  function heart(x, y, z) {
    const [u, v, w] = heartSpace(x, y, z), e = heartEdge(u, v) - 0.02;
    Solids.part = 0;
    // Pinched at the seam, full between, with small puckers along it.
    const pucker = 0.012 * sin(atan2(u, v - 0.55) * 44) * exp(-(((e + 0.07) / 0.05) ** 2));
    return cushion(e, w, 0.36, 0.27 + pucker) * HEART;
  }
  function heartPaint(x, y, z) {
    const [u, v, w] = heartSpace(x, y, z), e = heartEdge(u, v) - 0.02, t = atan2(u, v - 0.55);
    const felt = (noise(u * 34, v * 34, w * 34) - 0.5) * 0.2 + (noise(u * 90, v * 60, w * 90) - 0.5) * 0.2;
    if (w > 0 && abs(e + 0.075) < 0.013 && ((t * 11 / PI * 2 + 40) % 1) < 0.58) return { ramp: ['#B98A74', '#FFE9D2', '#FFFFFF'], shift: 0.1, shine: 0, gloss: 1 };
    return { ramp: ['#8C2638', '#D9505A', '#FFA08E'], shift: felt - 0.12 * exp(-(((e + 0.075) / 0.03) ** 2)), shine: 0.04, gloss: 4 };
  }

  // --- moon: glazed clay, resting in a cradle cut from a block of wood.
  const moonSpace = (x, y, z) => { const [a, b] = turn(x - 0.06, y - 1.1, -0.42); return [a, b, z]; };
  const moonEdge = (a, b) => max(hypot(a, b) - 0.86, -(hypot(a - 0.42, b - 0.04) - 0.66));
  const PITS = [[-0.52, 0.3, 0.13], [-0.62, -0.12, 0.17], [-0.36, -0.48, 0.12], [-0.2, 0.68, 0.08], [-0.44, 0.06, 0.06], [0.08, -0.7, 0.07]];
  function moonSolid(x, y, z) {
    const [a, b, c] = moonSpace(x, y, z);
    let d = cushion(moonEdge(a, b) - 0.03, c, 0.3, 0.3);
    if (c > 0) for (const [p, q, r] of PITS) { const far = hypot(a - p, b - q) / r; d += 0.26 * r * ease(1.1, 0.1, far) - 0.03 * r * exp(-(((far - 1.15) / 0.3) ** 2)); }
    return d;
  }
  function moon(x, y, z) {
    const m = moonSolid(x, y, z);
    Solids.part = 0;
    const block = max(boxD(x, y - 0.17, z, 0.62, 0.17, 0.34, 0.05), -(m - 0.02));
    return pick(m * 0.85, block, 1);
  }
  function moonPaint(x, y, z, id) {
    if (id === 1) { const g = noise(x * 3, y * 26 + sin(x * 4) * 1.4, z * 14); return { ramp: ['#6B3D26', '#B9794C', '#EBB98A'], shift: (g - 0.5) * 0.34, shine: 0.12, gloss: 8 }; }
    const [a, b, c] = moonSpace(x, y, z), n = noise(a * 4, b * 4, c * 4) - 0.5, fine = noise(a * 26, b * 26, c * 26) - 0.5;
    return { ramp: ['#8580B0', '#E8D6B4', '#FFF6DC'], shift: n * 0.26 + fine * 0.08 - 0.05, shine: 0.45, gloss: 30 };
  }

  // Each thing in its second color, for when two of a kind stand side by side: what each color becomes.
  const SECOND = {
    star: { '#9A5A22': '#4E6288', '#EDB13F': '#A9BFDC', '#FFE39A': '#F1F6FC' },
    book: { '#23436E': '#2C5238', '#4C7FB4': '#5E9468', '#A5CDEA': '#B4D9AC' },
    flower: { '#A83E5C': '#5E4A9A', '#F08AA0': '#A794DE', '#EE7C95': '#9A86D4', '#FFCBD2': '#DCD2FA' },
    globe: { '#1F4A74': '#8A6A3E', '#7DBBD4': '#EBD3A0', '#4A93BE': '#D9B878', '#B4E2EC': '#FAEBC6' },
    heart: { '#8C2638': '#2F5F6E', '#D9505A': '#5FA3AE', '#FFA08E': '#BCE3E2' },
    moon: { '#8580B0': '#5F6FA6', '#E8D6B4': '#B9CBEA', '#FFF6DC': '#F2F7FF' },
  };
  const SOLIDS = { star: [star, starPaint], book: [book, bookPaint], flower: [flower, flowerPaint], globe: [globe, globePaint], heart: [heart, heartPaint], moon: [moon, moonPaint] };

  // How far each solid has to come down to stand on the ground.
  const drops = {};
  function drop(name) {
    if (drops[name] !== undefined) return drops[name];
    const solid = SOLIDS[name][0];
    let low = Infinity;
    for (let x = -1.3; x <= 1.3; x += 0.03) for (let z = -0.8; z <= 0.8; z += 0.03) for (let y = -0.6; y < min(low, 1.6); y += 0.02) if (solid(x, y, z) < 0) { low = min(low, y); break; }
    return drops[name] = low;
  }

  return function keepsake(called, night, pixels, spread = 2) {
    const name = called.replace(/2$/, ''), second = name === called ? {} : SECOND[name], [solid, first] = SOLIDS[name];
    const paint = (...at) => { const p = first(...at); return { ...p, ramp: p.ramp.map(c => second[c] || c) }; }, low = drop(name), { span, foot } = KEEP;
    const L = night ? [0.8, 0.34, 0.5] : [-0.52, 0.66, 0.54], long = hypot(...L), light = [...L.map(v => v / long), 1];
    return render({
      wide: pixels, high: pixels, night, spread, fill: 0.42,
      at: (i, j) => [(i / pixels - 0.5) * span, (foot - j / pixels) * span],
      distance: (x, y, z) => solid(x, y + low, z), paint: (x, y, z, id) => paint(x, y + low, z, id), light: () => light,
      floor: (x, z) => abs(z) > 1 || abs(x) > 1.5 ? 0 : ease(1.5, 1.05, abs(x)) * ease(0.95, 0.45, z) * ease(-1, -0.6, z),
    });
  };
})();
if (typeof module !== 'undefined') module.exports = { KEEP, keepsake };
