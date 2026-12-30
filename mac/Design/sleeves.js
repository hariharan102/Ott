/**
 * Sleeves: five discs filed upright in card sleeves on a low base, built from
 * the Personal Library mark. The disc under the pointer rises out of its
 * sleeve and its neighbours rise less, staggered outwards. The slider is the
 * rise. Hit bands follow the resting sleeve tops, which never move.
 */
const { Cam, clamp, facing, fit, mk, open, poly, prism, proj, put, rings, solid, tdone, tset, tval, tween, disposer, pointer, register } = HL;

const N = 5, W = 64, H = 58, G = 23, TK = 3, R = 27, CZ = 28, NOTCH = 9;
const REST = [9, 15, 6, 25, 11], FIRST = 3, STEP = 45;
const arc = (cx, cz, r, a, b, n) => Array.from({ length: n + 1 }, (_, k) => {
  const t = ((a + ((b - a) * k) / n) * Math.PI) / 180;
  return [cx + r * Math.cos(t), cz + r * Math.sin(t)];
});
/** The sleeve's front: rounded corners and the thumb notch in its top edge. */
const FACE = [
  ...arc(4, 4, 4, 180, 270, 5), ...arc(W - 4, 4, 4, 270, 360, 5), ...arc(W - 4, H - 4, 4, 0, 90, 5),
  ...arc(W / 2 + NOTCH + 2, H - 2, 2, 90, 180, 4), ...arc(W / 2, H - 2, NOTCH, 0, -180, 14), ...arc(W / 2 - NOTCH - 2, H - 2, 2, 0, 90, 4),
  ...arc(4, H - 4, 4, 90, 180, 5),
];
const BACK = [...arc(4, 4, 4, 180, 270, 5), ...arc(W - 4, 4, 4, 270, 360, 5), ...arc(W - 4, H - 4, 4, 0, 90, 5), ...arc(4, H - 4, 4, 90, 180, 5)];

function mount({ stage, svg, read }, value) {
  const bag = disposer();
  let rise = value, act = -1;
  const C = Cam(45, 0.5, 1.6), Y1 = (N - 1) * G;
  fit(C, [[-8, -12, -6], [W + 8, Y1 + 12, -6], [W + 8, -12, -6], [-8, Y1 + 12, -6], [W / 2, 0, CZ + R + 46]], 200, 166);
  const P = proj(C), front = facing(C), g = mk("g", {}, svg);
  const [ring, inner] = rings(-8, -12, W + 8, Y1 + 12, 7, 2);
  put(solid(g), prism(P, front, ring, inner, -6, 0));

  const items = REST.map((rest, i) => {
    const y = i * G, at = (d) => ([u, v]) => P(u, y + d, v), el = mk("g", {}, g);
    mk("path", { class: "lo", d: poly(BACK.map(at(-TK))) }, el);
    const disc = mk("path", { class: "sil" }, el), track = mk("path", { class: "nf lo" }, el), hub = mk("path", { class: "nf" }, el);
    mk("path", { class: "sil", d: poly(FACE.map(at(0))) }, el);
    mk("path", { class: "nf lo", d: open([[7, 9], [W - 7, 9]].map(at(0))) }, el);
    return { y, disc, track, hub, z: tween(rest), drawn: NaN };
  });
  const circle = (y, z, r) => poly(arc(W / 2, z, r, 0, 354, 59).map(([u, v]) => P(u, y - TK / 2, v)));
  function draw(it, z) {
    if (z === it.drawn) return;
    it.drawn = z;
    it.disc.setAttribute("d", circle(it.y, CZ + z, R));
    it.track.setAttribute("d", circle(it.y, CZ + z, 11));
    it.hub.setAttribute("d", circle(it.y, CZ + z, 4));
  }
  const light = (on) => items.forEach((it, i) => { it.disc.classList.toggle("hi", i === on); it.hub.classList.toggle("hi", i === on); });
  light(FIRST);

  const B = register(stage, (_dt, now) => {
    let moving = false;
    for (const it of items) { draw(it, tval(it.z, now)); if (!tdone(it.z, now)) moving = true; }
    return moving;
  });
  bag.add(B.unregister);

  // Static bands along the resting tops: solve the pointer in the row's own direction and the sleeve's width.
  const o = P(W / 2, 0, H + 8), a = P(W / 2, G, H + 8), b = P(W / 2 + 1, 0, H + 8);
  const d = [a[0] - o[0], a[1] - o[1]], e = [b[0] - o[0], b[1] - o[1]], det = d[0] * e[1] - d[1] * e[0];
  function hit([x, y]) {
    const qx = x - o[0], qy = y - o[1], s = (qx * e[1] - qy * e[0]) / det, r = (d[0] * qy - d[1] * qx) / det;
    return Math.abs(r) > W / 2 + 8 || s < -1.2 || s > N + 1 ? -1 : clamp(Math.round(s), 0, N - 1);
  }
  function pose(from) {
    const now = performance.now();
    items.forEach((it, i) => {
      const far = Math.abs(i - act);
      tset(it.z, act < 0 ? REST[i] : far === 0 ? rise : far === 1 ? 14 : 5, now, Math.abs(i - from) * STEP);
    });
    B.wake();
  }
  function choose(i) {
    if (i === act) return;
    const from = i < 0 ? act : i;
    act = i;
    light(i < 0 ? FIRST : i);
    read.textContent = i < 0 ? "rest" : `disc ${N - i}`;
    pose(from);
  }
  bag.add(pointer(stage, { move: (p) => choose(hit(p)), leave: () => choose(-1) }));
  bag.add(() => svg.replaceChildren());
  return { set: (v) => { rise = v; if (act >= 0) pose(act); }, destroy: bag.dispose };
}

hairline({
  name: "sleeves",
  means: "Five discs in their sleeves: the one under the pointer rises, ready to play.",
  rules: [1, 2, 5, 8],
  range: [28, 38, 46],
  tour: [[250, 120], [190, 150], [140, 180], null],
  mount,
});
