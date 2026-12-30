/**
 * Tin: an open film tin with nothing in it. The nearer the pointer comes to
 * the tin, the further its lid lifts and slides away, and the bare floor and
 * its lone hub show. The slider is how far the lid travels.
 */
const { Cam, circ, clamp, facing, fit, hull, mk, open, poly, prism, proj, put, ringAt, run, solid, spring, stepS, unproj, disposer, pointer, register } = HL;

const R = 62, WALL = 15, LID = 8, HOME = 0.42;

function mount({ stage, svg, read }, value) {
  const bag = disposer();
  let reach = value, over = null, drawn = NaN;
  const C = Cam(45, 0.5, 1.5), far = 78;
  fit(C, [[R, R, 0], [-R, R, 0], [R, -R, 0], [-far - R * 0.7, -far - R * 0.7, 30 + LID]], 200, 172);
  const P = proj(C), front = facing(C), g = mk("g", {}, svg), n = 72;
  const outer = circ(R, n), rim = circ(R - 3, n), floor = circ(R - 3, n), seat = circ(R - 16, n);
  mk("path", { class: "sil", d: poly(hull(ringAt(P, outer, 0).concat(ringAt(P, outer, WALL)))) }, g);
  mk("path", { class: "nf", d: poly(ringAt(P, rim, WALL)) }, g);
  mk("path", { class: "nf lo", d: open(ringAt(P, run(floor, (q) => !front(q)), 5)) }, g);
  // The hub that would hold a reel: the one bright mark, on a floor that holds nothing.
  const post = solid(g);
  put(post, prism(P, front, circ(9, 40), circ(6.5, 40), 2, 8));
  post.sil.classList.add("hi");

  const lid = solid(g), groove = mk("path", { class: "nf lo" }, lid.g), sp = spring(HOME, { eps: 0.002 });
  const shift = (ring, d) => ring.map((q) => ({ ...q, u: q.u + d, v: q.v + d }));
  const lidRing = circ(R + 2, n), lidIn = circ(R - 1, n);
  function draw() {
    const t = sp.x;
    if (t === drawn) return;
    drawn = t;
    const d = -t * reach, z = WALL + 3 + t * 26;
    put(lid, prism(P, front, shift(lidRing, d), shift(lidIn, d), z, z + LID));
    groove.setAttribute("d", poly(ringAt(P, shift(seat, d), z + LID)));
  }
  const B = register(stage, (dt) => { const moving = stepS(sp, dt); draw(); return moving; });
  bag.add(B.unregister);

  function aim() {
    const dist = over ? Math.hypot(over[0], over[1]) : Infinity;
    sp.t = over ? clamp(1.12 - (dist / (R * 2.4)) * 0.75, HOME, 1) : HOME;
    read.textContent = over && dist < R * 1.6 ? "tin · 0" : "rest";
    B.wake();
  }
  bag.add(pointer(stage, { move: (p) => { over = unproj(C, p[0], p[1], 0); aim(); }, leave: () => { over = null; aim(); } }));
  bag.add(() => svg.replaceChildren());
  return { set: (v) => { reach = v; drawn = NaN; B.wake(); }, destroy: bag.dispose };
}

hairline({
  name: "tin",
  means: "An open film tin with nothing in it: its lid slides away as the pointer comes near.",
  rules: [1, 3, 5, 6],
  range: [58, 68, 78],
  tour: [[290, 250], [200, 215], null],
  mount,
});
