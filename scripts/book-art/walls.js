// What her room is made of behind the furniture: the papered wall, the window in its frame, the sill, the curtains on
// their rod, the skirting, the boards and the rug. Each is a surface with a height at every point, lit and toned as the
// furniture is (`solids.js`), so one hand draws the whole room. All in the room picture's points.
const WINDOW = { x: 98, y: 104, w: 194, h: 214 };

const WALLS = (() => {
  const { abs, min, max, sin, cos, hypot, floor, exp, sqrt, PI, pow } = Math;
  const { clamp, mixN, ease, blend, noise } = Solids;
  const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const moonlight = a => [a[0] * 0.36 + 10, a[1] * 0.34 + 8, a[2] * 0.54 + 24];
  const lamplight = a => [min(255, a[0] * 0.92 + 14), a[1] * 0.68 + 8, a[2] * 0.5 + 14];
  const bump = (v, at, wide) => exp(-(((v - at) / wide) ** 2));

  const PAPER = ['#CF9E86', '#F3D6C3', '#FFEFE2'], WHITE = ['#A88D82', '#EFE2D6', '#FFFEFA'];
  const LINEN = ['#B9705C', '#EFB59C', '#FFE3D2'], POLE = ['#4E2C1E', '#9C6B4C', '#DDAE88'], BRASS = ['#7E4E1C', '#DDA748', '#FFEDB4'];
  const BOARDS = ['#8E5E3C', '#D3A57A', '#F6DFC2'];

  // Paints the points of a box that `at(x, y)` has something at: { z: height, ramp, shift, cover }, in points.
  function surface(c, [left, top, wide, high], night, at, { deep = 1, facing = null } = {}) {
    const w = Math.ceil(wide * Q), h = Math.ceil(high * Q), image = new ImageData(w, h), px = image.data, e = 0.34;
    const [sx, sy, sz] = [-0.52, -0.66, 0.54], sn = hypot(sx, sy, sz);
    for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
      const x = left + (i + 0.5) / Q, y = top + (j + 0.5) / Q, p = at(x, y);
      if (!p || p.cover <= 0) continue;
      const a = at(x + e, y), b = at(x, y + e);
      let nx = a ? (p.z - a.z) / e * deep : 0, ny = b ? (p.z - b.z) / e * deep : 0, nz = 1;
      if (facing === 'up') { ny -= 1.5; }
      const n = hypot(nx, ny, nz); nx /= n; ny /= n; nz /= n;
      let l = [sx / sn, sy / sn, sz / sn], strength = 1;
      if (night) {
        const d = [LAMP.at[0] - x, LAMP.at[1] - y, 70], m = hypot(...d);
        l = d.map(v => v / m); strength = 1 / (1 + (hypot(d[0], d[1]) / LAMP.half) ** 2);
      }
      const key = clamp((nx * l[0] + ny * l[1] + nz * l[2]) * 1.15 + 0.12) * (1 - (p.shade || 0));
      let tone = clamp((0.16 + key * 0.68 + (0.5 - 0.5 * ny) * 0.16) * mixN(0.52, 1, 1 - (p.hollow || 0)) + (p.shift || 0));
      tone = mixN(tone, ease(0.12, 0.44, tone) * 0.5 + ease(0.5, 0.92, tone) * 0.5, 0.55);
      const [dark, mid, light] = p.ramp.map(rgb);
      let col = tone < 0.5 ? blend(dark, mid, tone * 2) : blend(mid, light, tone * 2 - 1);
      if (night) col = blend(blend(moonlight(col), moonlight(blend(mid, light, 0.6)), 0.3), lamplight(blend(mid, col, 0.7)), clamp(key * 1.15) * 0.8 * strength);
      const q = (j * w + i) * 4;
      px[q] = col[0]; px[q + 1] = col[1]; px[q + 2] = col[2]; px[q + 3] = 255 * min(1, p.cover ?? 1);
    }
    const layer = cv(w, h); layer.getContext('2d').putImageData(image, 0, 0);
    c.drawImage(layer, left, top, wide, high);
  }
  /// A soft shadow of a shape on what is already painted.
  function shadow(c, path, night, { x = 3, y = 4, blur = 5, dark = 0.3 } = {}) {
    c.save(); c.translate(x, y); c.filter = `blur(${blur * Q}px)`; c.fillStyle = night ? `rgba(22,12,40,${dark * 1.25})` : `rgba(104,54,44,${dark})`; c.fill(path); c.restore();
  }

  const { x: wx, y: wy, w: ww, h: wh } = WINDOW, mx = wx + ww / 2, my = 200;
  // The day comes in at the window, so the wall is lightest about it and the corners are quiet.
  const daylight = (x, y) => exp(-((max(abs(x - mx) - ww / 2, 0) / 90) ** 2) - (max(abs(y - 210) - 110, 0) / 120) ** 2);
  const paper = night => (x, y) => ({ z: 0, ramp: PAPER, cover: 1, shift: (night ? 0 : -0.16 + 0.2 * daylight(x, y)) + (noise(x * 1.3, y * 1.3, 1) - 0.5) * 0.035 + (noise(x * 0.05, y * 0.05, 4) - 0.5) * 0.06 });

  function sprigs(c, C) {
    c.save(); c.beginPath(); c.rect(0, 0, W, 386); c.clip(); c.globalCompositeOperation = 'multiply';
    for (let i = 0; i < 80; i++) {
      const x = (i % 10) * 42 + (floor(i / 10) % 2) * 21, y = floor(i / 10) * 52 + 34;
      for (const [dx, col] of [[0.5, '#FFF7EE'], [0, '#DBB09E']]) {
        if (dx) c.globalCompositeOperation = 'soft-light'; else c.globalCompositeOperation = 'multiply';
        c.globalAlpha = dx ? 0.3 : 0.5; line(c, `M${x - 1.5 + dx} ${y + 8 + dx}Q${x + 1.5 + dx} ${y + 1 + dx} ${x + dx} ${y - 6 + dx}`, 0.8, col);
        c.beginPath(); leafAt(c, x + 0.1 + dx, y - 8.5 + dx, 6, -1.65);
        for (const [a, b, e] of [[3.6, -3.4, -0.75], [-3, -2, -2.3], [4, 2.6, -0.6], [-2.9, 3.8, -2.45]]) leafAt(c, x + a + dx, y + b + dx, 6, e);
        c.fillStyle = col; c.globalAlpha = dx ? 0.3 : 0.5; c.fill(); c.globalAlpha = 1;
      }
    }
    c.restore();
  }

  // Painted wood: a little brush grain along its run.
  const painted = (u, v) => (noise(u * 0.1, v * 1.4, 3) - 0.5) * 0.07;
  /// The frame: an outer casing with a rounded lip, a step back to the sash, and the bars, each with its own thickness.
  const CASING = 15, SASH = 5.5;
  function frame(x, y) {
    const inX = min(x - wx, wx + ww - x), inY = min(y - wy, wy + wh - y), d = min(inX, inY), across = inX < inY;
    if (d < -CASING) return null;
    if (d <= 0) { // casing: high at its outer lip, falling to the reveal
      const u = -d, z = 3 * ease(CASING, CASING - 2.2, u) + 1.1 * bump(u, 3.4, 1.5) + 0.8 * ease(8.5, 11, u) - 2.6 * ease(1.6, 0, u);
      return { z, ramp: WHITE, cover: clamp((CASING + d) * Q), shift: painted(across ? y : x, across ? x : y) + 0.02, hollow: 0.5 * ease(1.2, 0, u) };
    }
    // The sash stands deep in the frame; its left and top lie in the casing's shade.
    const near = min(abs(x - mx), abs(y - my)), bar = near < 2.6, edge = d < SASH;
    if (!edge && !bar) return null;
    const z = edge ? 2.2 * sqrt(max(0, 1 - ((d - SASH * 0.45) / (SASH * 0.62)) ** 2)) : 2.2 * sqrt(max(0, 1 - (near / 2.8) ** 2));
    const shade = 0.75 * max(ease(4.4, 0, x - wx), ease(5.6, 0, y - wy));
    return { z, ramp: WHITE, cover: edge ? clamp((SASH - d) * Q + 0.5) : clamp((2.6 - near) * Q + 0.5), shift: painted(x, y) - 0.05, shade, hollow: edge ? 0.45 * ease(1.6, 0, d) : 0 };
  }
  // The sill: a board deep enough for the keepsakes, seen a little from above, with a rounded front and an apron under it.
  const SILL = { x: 78, w: 234, back: 317.5, front: 328.5, foot: 335.5 };
  const sillTop = (x, y) => y < SILL.front ? { z: 0, ramp: WHITE, cover: clamp(min(x - SILL.x - (SILL.front - y) * 0.35, SILL.x + SILL.w - x - (SILL.front - y) * 0.35) * Q), shift: 0.02 + painted(x, y * 0.6), hollow: 0.5 * ease(4, 0, y - SILL.back) } : null;
  const sillFront = (x, y) => {
    const v = y - SILL.front, tall = SILL.foot - SILL.front, out = min(x - SILL.x, SILL.x + SILL.w - x);
    return v < 0 || v > tall ? null : { z: 3 * sqrt(max(0, 1 - ((v - tall * 0.42) / (tall * 0.66)) ** 2)), ramp: WHITE, cover: clamp(out * Q), shift: painted(x, y) - 0.15, hollow: 0.5 * ease(tall * 0.6, tall, v) + 0.35 * ease(0.9, 0, v) };
  };
  const apron = (x, y) => ({ z: 1.2 * ease(345, 342, y), ramp: WHITE, cover: clamp(min(x - 86, 304 - x, 345 - y) * Q), shift: -0.14 + painted(x, y), hollow: 0.7 * ease(342, 335, y) });
  const skirting = (x, y) => { const v = y - 381; return { z: 2 * ease(0, 2, v) + 1.4 * bump(v, 4, 1.3) + 1.2 * ease(5, 8, v), ramp: WHITE, cover: clamp(v * Q), shift: painted(x, y) - 0.05, hollow: 0.4 * ease(13, 16, v) }; };

  // One curtain, its inner edge at `edge(y)`. The folds are gathered at the rod and open out as they fall.
  const edge = y => { const t = clamp((y - 68) / 324); return 103 - 12 * sin(t * PI * 0.9) - 9 * t + 3 * t * t; };
  const folds = (x, y, side) => {
    const u = x / edge(y), fall = clamp((y - 68) / 324), lean = 0.16 * sin(u * 4.3 + side * 1.7) + 0.05 * sin(y / 47 + u * 5 + side);
    const wave = (n, at) => 0.5 + 0.5 * cos(2 * PI * (u * n + lean + at));
    const wide = pow(wave(5.1, side * 0.37), 0.72), fine = pow(wave(10.2, 0.2 + side * 0.3), 0.8);
    return mixN(0.5 * wide + 0.5 * fine, 0.86 * wide + 0.14 * wave(13.4, 0.1), ease(0, 0.35, fall));
  };
  const hem = (x, side) => 391.5 + 2.6 * (folds(x, 388, side) - 0.5);
  const curtain = side => (x, y) => {
    const u = side ? W - x : x, inner = edge(y) - u, low = hem(u, side) - y;
    if (inner < -0.4 || low < -0.4 || y < 66) return null;
    const f = folds(u, y, side), round = sqrt(max(0, 1 - clamp(1 - inner / 5) ** 2)), tape = y < 75;
    const seam = bump(low, 13, 0.45), stitch = abs(low - 13) < 0.5 && (u * 0.42 + 40) % 1 < 0.55, thick = low < 13 ? 0.5 : 0;
    const weave = sin(x * 4.4) * sin(y * 4.4) * 0.018 + (noise(x * 0.7, y * 0.18, side) - 0.5) * 0.07;
    return {
      z: 7.5 * f + 3.4 * round + thick + (tape ? 0.5 : 0) - 0.3 * bump(y, 75, 0.5), ramp: stitch ? ['#E4A58E', '#FFE0CE', '#FFFFFF'] : LINEN, cover: clamp(min(inner, low) * Q + 0.5),
      // It is thin: by day some light comes through where it hangs before the window's edge.
      hollow: 0.72 * pow(1 - f, 1.7) + 0.35 * ease(76, 66, y), shift: 0.03 + weave - 0.16 * seam + 0.05 * thick + 0.1 * ease(26, 4, inner) + 0.05 * ease(70, 200, y) - 0.1 * ease(330, 392, y),
    };
  };
  const rod = (x, y) => { const v = y - 63.5; return abs(v) > 4 ? null : { z: sqrt(max(0, 16 - v * v)), ramp: POLE, cover: clamp((4 - abs(v)) * Q), shift: (noise(x * 0.08, y * 1.7, 2) - 0.5) * 0.2 }; };
  const ring = (at, r = 5.4) => (x, y) => { const d = abs(hypot((x - at) * 1.9, y - 64.5) - r - 0.4); return d > 1.1 ? null : { z: sqrt(max(0, 1.21 - d * d)) * 1.4, ramp: BRASS, cover: clamp((1.1 - d) * Q), shift: 0 }; };

  // The boards run toward us and widen as they come. `x` at the back wall gives the board.
  const boards = night => (x, y) => {
    const t = (y - 396) / 164, step = 30 + 17 * t, u = (x - 195) / step + 20.35, n = floor(u), f = u - n, far = 1 / (0.42 + t);
    const along = far * 9 + n * 3.7, joint = abs(((along * 0.34 + (n * 0.618) % 1) % 1) - 0.5), lip = min(f, 1 - f) * step;
    const grain = noise(f * 5 + n * 9 + sin(along * 1.3) * 0.4, along * 0.9, n) - 0.5, fine = noise(f * 26 + n * 31, along * 2.4, n + 7) - 0.5;
    const pane = night ? 0 : sun(x, y);
    return { z: 0.9 * ease(0, 1, lip), ramp: BOARDS, cover: 1, hollow: 0.55 * ease(0.8, 0, lip) + 0.35 * ease(0.006, 0, joint) + 0.4 * ease(13, 0, y - 396), shift: -0.1 + grain * 0.17 + fine * 0.07 + ((n * 0.37) % 1 - 0.5) * 0.09 + (night ? 0.1 : 0.06 * t) + pane * 0.3 };
  };
  /// The window's own light on the floor, four panes of it, drawn out to the right.
  const sun = (x, y) => {
    const v = (y - 448) / 92, left = 150 + 52 * v, u = (x - left) / (150 + 26 * v), soft = (a, lo, hi, s) => ease(lo - s, lo + s, a) * ease(hi + s, hi - s, a);
    return soft(v, 0, 1, 0.07) * soft(u, 0, 1, 0.035) * (1 - 0.8 * bump(u, 0.5, 0.022)) * (1 - 0.8 * bump(v, 0.45, 0.035));
  };
  // A braided oval rug, in rounds of wool.
  const RUG = { x: 188, y: 489, a: 138, b: 27 }, WOOLS = { o: ['#A68A6A', '#EEDCC2', '#FFF8EA'], b: ['#7089A2', '#AFC6D6', '#E0EDF3'], r: ['#9E6A58', '#DFAA94', '#FFDECD'] }, ROUNDS = 'oobooooborr';
  const rug = night => (x, y) => {
    const q = hypot((x - RUG.x) / RUG.a, (y - RUG.y) / RUG.b); if (q > 1.01) return null;
    const rounds = ROUNDS.length, k = q * rounds, n = min(rounds - 1, floor(k)), f = k - n, turn = Math.atan2((y - RUG.y) / RUG.b, (x - RUG.x) / RUG.a), strands = 10 + n * 13;
    const braid = (turn / (2 * PI) + 0.5) * strands + (f - 0.5) * 0.8 * (n % 2 ? 1 : -1), lump = abs(sin(braid * PI));
    return { z: 1.3 * sqrt(max(0, 1 - (2 * f - 1) ** 2)) + 0.4 * lump, ramp: WOOLS[ROUNDS[n]], cover: clamp((1 - q) * RUG.b * Q), hollow: 0.5 * (1 - sqrt(max(0, 1 - (2 * f - 1) ** 2))) + 0.13 * (1 - lump), shift: (night ? 0 : 0.03 + sun(x, y) * 0.2) + (noise(x, y * 2, 5) - 0.5) * 0.08 };
  };

  const box = (x, y, w, h) => { const p = new Path2D(); p.rect(x, y, w, h); return p; };
  const curtainPath = side => { const p = new Path2D(), at = (x, y) => p.lineTo(side ? W - x : x, y); p.moveTo(side ? W + 9 : -9, 66); for (let y = 66; y <= 390; y += 6) at(edge(y), y); at(-9, 390); return p; };

  function paint(c, night) {
    const C = ink(night);
    surface(c, [0, 0, W, 390], night, paper(night)); sprigs(c, C);
    surface(c, [0, 396, W, H - 396], night, boards(night));
    const around = new Path2D(); around.ellipse(RUG.x, RUG.y, RUG.a, RUG.b, 0, 0, 7);
    shadow(c, around, night, { x: 2, y: 2.4, blur: 1.8, dark: 0.4 });
    surface(c, [RUG.x - RUG.a - 2, RUG.y - RUG.b - 2, RUG.a * 2 + 4, RUG.b * 2 + 4], night, rug(night), { deep: 0.9 });
    surface(c, [0, 380, W, 17], night, skirting);
    shadow(c, box(0, 396.4, W, 1.2), night, { x: 0, y: 0.6, blur: 0.9, dark: 0.55 });
    shadow(c, box(wx - CASING, wy - CASING, ww + CASING * 2, wh + CASING), night, { dark: 0.34, blur: 4 });
    c.clearRect(wx, wy, ww, wh);
    surface(c, [wx - CASING - 1, wy - CASING - 1, ww + CASING * 2 + 2, wh + CASING * 2 + 2], night, frame);
    shadow(c, box(SILL.x + 2, SILL.foot, SILL.w - 2, 4), night, { x: 3, y: 5, blur: 4, dark: 0.42 });
    surface(c, [84, 334, 222, 12], night, apron);
    surface(c, [SILL.x - 1, SILL.back, SILL.w + 2, SILL.front - SILL.back + 0.01], night, sillTop, { facing: 'up' });
    surface(c, [SILL.x - 1, SILL.front, SILL.w + 2, SILL.foot - SILL.front + 0.5], night, sillFront);
    for (const side of [0, 1]) {
      c.save(); c.beginPath(); c.rect(0, 0, W, H); c.rect(wx + SASH, wy + SASH, ww - SASH * 2, wh - SASH * 2); c.clip('evenodd'); // no shadow on the sky
      shadow(c, curtainPath(side), night, { x: night ? -3 : 3.5, y: 4, blur: 4, dark: 0.4 }); c.restore();
      surface(c, [side ? W - 108 : 0, 66, 108, 330], night, curtain(side), { deep: 1 });
    }
    shadow(c, box(-5, 61, 400, 6), night, { x: 1, y: 6, blur: 2.4, dark: 0.34 });
    surface(c, [0, 59, W, 9], night, rod);
    for (const at of [9, 29, 49, 69, 89, 301, 321, 341, 361, 381]) surface(c, [at - 5, 56, 10, 17], night, ring(at));
  }
  return { paint };
})();
