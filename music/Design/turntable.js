/**
 * Turntable: a record on its platter, and an arm parked beside it. The arm
 * swings to the groove under the pointer, which lights up, its neighbours
 * less so. The slider is how many grooves the record has. The pointer is read
 * on the record's own plane, which never moves.
 */
const { Cam, circ, clamp, facing, fit, mk, poly, prism, proj, put, ringAt, rings, rrect, solid, spring, stepS, unproj, disposer, pointer, register } = HL;

const CX = -14, CY = 2, PX = 42, PY = -28, ARM = 56, R = 35, IN = 14, OUT = 32, PARK = 44, TOP = 18;
const D = Math.hypot(CX - PX, CY - PY), HOME = Math.atan2(CY - PY, CX - PX);
/** The arm's direction when its needle stands r from the spindle. */
const angle = (r) => HOME - Math.acos((D * D + ARM * ARM - r * r) / (2 * D * ARM));
/** A ring drawn along the arm, turned to where the arm points. */
const turned = (ring, a) => {
  const c = Math.cos(a), s = Math.sin(a);
  return ring.map((q) => ({ u: PX + q.u * c - q.v * s, v: PY + q.u * s + q.v * c, nu: q.nu * c - q.nv * s, nv: q.nu * s + q.nv * c }));
};
const at = (ring, x, y) => ring.map((q) => ({ ...q, u: q.u + x, v: q.v + y }));

function mount({ stage, svg, read }, value) {
  const bag = disposer();
  let count = Math.round(value), act = -1, drawn = NaN, grooves = [];
  const C = Cam(45, 0.5, 1.72);
  fit(C, [[-58, -46, 0], [58, -46, 0], [58, 48, 0], [-58, 48, 0], [-58, -46, 14], [PX, PY, 32]], 200, 166);
  const P = proj(C), front = facing(C), g = mk("g", {}, svg);
  const box = (r, inner, z0, z1, parent = g) => { const s = solid(parent); put(s, prism(P, front, r, inner, z0, z1)); return s; };

  const [plinth, edge] = rings(-58, -46, 58, 48, 9, 1.8);
  box(plinth, edge, 0, 12);
  // One knob in the near corner, as on the real thing.
  box(at(circ(5, 40), 44, 34), at(circ(3.6, 40), 44, 34), 12, 16);
  box(at(circ(R + 2, 90), CX, CY), at(circ(R + 0.6, 90), CX, CY), 12, 15);
  box(at(circ(R, 90), CX, CY), at(circ(R - 1.4, 90), CX, CY), 16, TOP);
  const record = mk("g", {}, g);
  mk("path", { class: "nf", d: poly(ringAt(P, at(circ(10, 60), CX, CY), TOP)) }, g);
  box(at(circ(1.6, 20), CX, CY), at(circ(0.9, 20), CX, CY), TOP, TOP + 3);

  const radius = (i) => OUT - (i * (OUT - IN)) / (count - 1);
  function cut() {
    record.replaceChildren();
    grooves = Array.from({ length: count }, (_, i) => mk("path", { class: "nf lo", d: poly(ringAt(P, at(circ(radius(i), 90), CX, CY), TOP)) }, record));
  }
  cut();

  box(at(circ(8, 50), PX, PY), at(circ(6.6, 50), PX, PY), 12, 20);
  const weight = solid(g), arm = solid(g), head = solid(g), cap = box(at(circ(4, 40), PX, PY), at(circ(2.8, 40), PX, PY), 20, 27);
  const parts = [
    [weight, rrect(-15, -4.2, -7, 4.2, 2, 6), rrect(-14, -3.2, -8, 3.2, 1.2, 6), 21, 27],
    [arm, rrect(-7, -1.3, ARM - 5, 1.3, 1.2, 5), rrect(-6.4, -0.7, ARM - 5.6, 0.7, 0.6, 5), 23, 25],
    [head, rrect(ARM - 9, -3.4, ARM + 3, 3.4, 1.8, 6), rrect(ARM - 8, -2.4, ARM + 2, 2.4, 1, 6), 21, 25],
  ];
  const place = spring(PARK);
  function draw() {
    if (place.x === drawn) return;
    drawn = place.x;
    const a = angle(place.x);
    for (const [s, ring, inner, z0, z1] of parts) put(s, prism(P, front, turned(ring, a), turned(inner, a), z0, z1));
  }
  function light() {
    head.sil.classList.toggle("hi", act < 0);
    grooves.forEach((el, i) => { el.classList.toggle("hi", i === act); el.classList.toggle("lo", act < 0 || Math.abs(i - act) > 1); });
  }
  draw();
  light();

  const B = register(stage, (dt) => { const moving = stepS(place, dt); draw(); return moving; });
  bag.add(B.unregister);

  function choose(i) {
    if (i === act) return;
    act = i;
    place.t = i < 0 ? PARK : radius(i);
    read.textContent = i < 0 ? "rest" : `groove ${i + 1}`;
    light();
    B.wake();
  }
  bag.add(pointer(stage, {
    move([x, y]) {
      const [u, v] = unproj(C, x, y, TOP), r = Math.hypot(u - CX, v - CY);
      choose(r > R + 6 ? -1 : clamp(Math.round(((OUT - r) * (count - 1)) / (OUT - IN)), 0, count - 1));
    },
    leave: () => choose(-1),
  }));
  bag.add(() => svg.replaceChildren());
  return { set(v) { count = Math.round(v); act = -1; cut(); choose(-1); place.t = PARK; light(); B.wake(); }, destroy: bag.dispose };
}

hairline({
  name: "turntable",
  means: "A record on its platter: the arm swings to the groove under the pointer.",
  rules: [1, 4, 5, 8],
  range: [4, 7, 11],
  tour: [[150, 190], [185, 172], [205, 150], null],
  mount,
});
