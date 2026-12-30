// What stands in her room for the keepsakes: a low bookcase beside the crib, and the box the older ones go in.
// Painted into the room's own picture, in its colors and its light.
// Where a keepsake can stand: the foot of each, in the picture's points, in the order they fill. No two are nearer
// than 46 points, so each keeps a 44 point target on the narrowest phone.
const PLACES = [[127, 331], [219, 331], [173, 331], [265, 331], [25, 357], [71, 357], [71, 407], [25, 407]];
const CHEST = [[298, 408], [50, 50]];

function furnish(c, night) {
  const C = ink(night), side = night ? 1 : 0;
  // The bookcase: white paint like the crib, open at the front, its boards catching the light.
  oval(c, 48, 451, 52, 6.5, C('#8A5A38', 0.3));
  box(c, 3, 356, 89, 95, C('#F4E6DA'), 2);
  const inside = (y, h) => {
    box(c, 8, y, 79, h, lg(c, 0, y, 0, y + h, [C('#C9A88E'), C('#DCC0A6'), C('#E9D3BC')]));
    // Shade from the board above and from the side the light comes over.
    c.fillStyle = lg(c, 0, y, 0, y + 13, [C('#7A4E3A', 0.42), C('#7A4E3A', 0)]); c.fillRect(8, y, 79, 13);
    const x = side ? 87 : 8, to = side ? 71 : 24;
    c.fillStyle = lg(c, x, 0, to, 0, [C('#7A4E3A', 0.34), C('#7A4E3A', 0)]); c.fillRect(8, y, 79, h);
    for (let i = 1; i < 5; i++) line(c, `M${9 + i * 16} ${y}V${y + h}`, 0.8, C('#8A5A38', 0.16));
    box(c, 8, y + h - 5, 79, 5, C('#F7EADC'));
  };
  inside(364, 45); inside(413, 33);
  box(c, 8, 409, 79, 4, C('#FFFFFF')); box(c, 8, 413, 79, 1.4, C('#C9A88E'));
  box(c, 3, 361, 5, 88, C(side ? '#EBDACB' : '#FFFFFF')); box(c, 87, 361, 5, 88, C(side ? '#FFFFFF' : '#EBDACB'));
  box(c, 0, 350, 95, 9, lg(c, 0, 350, 0, 359, [C('#FFFDF8'), C('#F7EADC')]), 2);
  box(c, 0, 359, 95, 3.4, C('#CDAE94')); box(c, 3, 444, 89, 7, C('#FFFFFF'), 1.5); box(c, 3, 450, 89, 2, C('#CDAE94'), 1);
  // A few folded blankets on the lowest shelf, so that it isn't bare.
  for (const [y, w, a, b] of [[438, 62, '#E9A08A', '#F6C3AE'], [431, 58, '#A9CCE6', '#CBE2F2'], [424.5, 55, '#F3D08C', '#FBE6B8']]) {
    box(c, 18, y - 0.6, w, 7, C('#7A4E3A', 0.35), 3); box(c, 18, y - 1.4, w, 7, lg(c, 0, y - 1.4, 0, y + 5.6, [C(b), C(a)]), 3.2);
    line(c, `M20 ${y + 2.4}H${15 + w}`, 0.8, C('#7A4E3A', 0.28)); line(c, `M21 ${y}H${13 + w}`, 0.7, C('#FFFFFF', 0.45));
  }

  // The box: a wooden chest with a lid, drawn from a little above like the floor it is on.
  oval(c, 325, 457, 33, 5.5, C('#6A3E26', 0.42));
  const wood = ['#C98A58', '#B77747'], [[x, y], [w, h]] = CHEST;
  box(c, x + 2, y + 12, w - 4, h - 12, lg(c, 0, y + 12, 0, y + h, [C(wood[0]), C(wood[1])]), 2);
  for (const q of [0, 1, 2]) {
    const top = y + 14 + q * 12;
    for (let i = 0; i < 3; i++) line(c, `M${x + 4 + i * 5} ${top + 3 + i * 2.6}q${10 + i * 4} ${i - 1.6} ${w - 14 - i * 7} ${(i % 2) - 0.4}`, 0.6, C('#7E4826', 0.32));
    if (q) line(c, `M${x + 2} ${top - 1}H${x + w - 2}`, 0.9, C('#7E4826', 0.6)), line(c, `M${x + 2} ${top}H${x + w - 2}`, 0.6, C('#E9B688', 0.6));
  }
  for (const [a, f] of [[x + 2, side ? '#B77747' : '#DDA270'], [x + w - 8, side ? '#DDA270' : '#A96A3E']]) box(c, a, y + 12, 6, h - 12, C(f), 1.5);
  c.fillStyle = lg(c, 0, y + 12, 0, y + 20, [C('#5A3018', 0.5), C('#5A3018', 0)]); c.fillRect(x + 2, y + 12, w - 4, 8);
  poly(c, lg(c, 0, y, 0, y + 9, [C('#E9BC8E'), C('#DCA673')]), [x + 5, y], [x + w - 5, y], [x + w, y + 8], [x, y + 8]);
  line(c, `M${x + 9} ${y + 3}q14 1.4 ${w - 22} 0M${x + 7} ${y + 5.6}q18 -1 ${w - 16} .3`, 0.6, C('#A96A3E', 0.4));
  box(c, x, y + 8, w, 6, lg(c, 0, y + 8, 0, y + 14, [C('#D69C68'), C('#BD7D4C')]), 1.5); line(c, `M${x + 1} ${y + 8.4}H${x + w - 1}`, 0.8, C('#F6D2A8', 0.9));
  // A brass catch over the lid's edge, with its shadow.
  box(c, x + w / 2 - 4, y + 11.2, 9, 11.5, C('#5A3018', 0.4), 2);
  box(c, x + w / 2 - 4.5, y + 10, 9, 11.5, lg(c, 0, y + 10, 0, y + 21, [C('#F8DC9A'), C('#D9A648'), C('#A8742C')]), 2);
  line(c, `M${x + w / 2 - 3.6} ${y + 15.6}h7.2`, 0.8, C('#8A5A20', 0.7)); oval(c, x + w / 2, y + 18.4, 1.1, 1.3, C('#5E3A18'));
}
