(() => {
  'use strict';
  if (!window.NZ || !NZ.motion) return;

  const clamp01 = (v) => Math.min(1, Math.max(0, v));
  const span = (p, a, b) => clamp01((p - a) / (b - a));

  // The problem: phones light up wherever the proctor is not looking.
  const cone = document.getElementById('cone');
  const blindDesks = gsap.utils.toArray('#blind-desks use').map((el) => ({
    el,
    // Angle of the desk as seen from the proctor, 0 = straight down the hall.
    angle: Math.atan2(el.x.baseVal.value - 260, el.y.baseVal.value - 52) * 180 / Math.PI,
    on: el.classList.contains('on'),
  }));
  const look = { angle: -34 };
  const paintBlind = () => {
    cone.setAttribute('transform', `rotate(${look.angle} 260 52)`);
    blindDesks.forEach((d, i) => {
      // SVG rotation is clockwise, so a positive cone angle looks toward negative x.
      const seen = Math.abs(d.angle + look.angle) < 20;
      const on = !seen && (i * 5 + 2) % 4 !== 0;
      if (on !== d.on) { d.on = on; d.el.classList.toggle('on', on); }
    });
  };
  gsap.to(look, {
    angle: 34, ease: 'sine.inOut', onUpdate: paintBlind,
    scrollTrigger: { trigger: '.blind', start: 'top 85%', end: 'bottom 20%', scrub: 0.8 },
  });
  paintBlind();

  // How it works: one hall, followed from the door to the record.
  const stage = document.querySelector('.how-stage');
  const scene = stage.querySelector('.scene');
  const desks = gsap.utils.toArray('.d', stage);
  const steps = gsap.utils.toArray('.step', stage);
  const rail = stage.querySelector('.rail');
  const railItems = gsap.utils.toArray('li', rail);
  const count = stage.querySelector('.hall-count');
  const countNum = count.querySelector('b');
  const tagR = stage.querySelector('.tag-r');
  const tagA = stage.querySelector('.tag-a');
  const tagRText = tagR.querySelector('b');
  const labels = { alert: tagRText.textContent, decided: tagRText.dataset.decided };

  const TOTAL = desks.length;
  const COLS = 8;
  const RED = desks.findIndex((d) => d.classList.contains('r'));
  const AMBER = desks.findIndex((d) => d.classList.contains('a'));
  // Students do not sit down in reading order; 7 is coprime with 40, so every desk is visited once.
  const arrival = desks.map((_, i) => (i * 7 + 3) % TOTAL);
  const arrivalRank = [];
  arrival.forEach((desk, rank) => { arrivalRank[desk] = rank; });

  const wide = matchMedia('(min-width: 861px)').matches;
  const T = { scan: [0.04, 0.29], start: [0.33, 0.4], red: 0.47, amber: 0.54, checked: 0.63, decided: 0.66, end: [0.76, 0.82] };
  const current = new Array(TOTAL).fill(null);
  let shownCount = -1;
  let step = -1;

  const stateAt = (i, p) => {
    const row = Math.floor(i / COLS);
    const wave = (range) => span(p, range[0], range[1]) * (TOTAL / COLS + 1) > row + 1;
    if (wave(T.end)) return 'done';
    if (i === RED && p >= T.red) return 'r';
    if (i === AMBER && p >= T.amber && p < T.checked) return 'a';
    if (wave(T.start)) return '';
    const scanned = Math.floor(span(p, T.scan[0], T.scan[1]) * TOTAL + 0.001);
    return arrivalRank[i] < scanned ? 'ok' : 'off';
  };

  const follow = (tag, desk) => {
    const a = desk.firstElementChild.getBoundingClientRect();
    const s = scene.getBoundingClientRect();
    const half = tag.offsetWidth / 2;
    const x = Math.min(s.width - half, Math.max(half, a.left + a.width / 2 - s.left));
    gsap.set(tag, { x: x - half, y: a.top - s.top - tag.offsetHeight - 16 });
  };

  const paint = (p) => {
    desks.forEach((d, i) => {
      const next = stateAt(i, p);
      if (next === current[i]) return;
      d.className = next ? `d ${next}` : 'd';
      current[i] = next;
    });
    const n = Math.floor(span(p, T.scan[0], T.scan[1]) * TOTAL + 0.001);
    if (n !== shownCount) { countNum.textContent = n; shownCount = n; }
    const decided = p >= T.decided;
    if ((tagRText.textContent === labels.decided) !== decided) tagRText.textContent = decided ? labels.decided : labels.alert;
    if (p > T.red - 0.02 && p < T.end[0] + 0.03) follow(tagR, desks[RED]);
    if (p > T.amber - 0.02 && p < T.checked + 0.03) follow(tagA, desks[AMBER]);
    const now = p < 0.32 ? 0 : p < 0.77 ? 1 : 2;
    if (now !== step) { step = now; railItems.forEach((li, i) => li.classList.toggle('on', i === now)); }
    rail.style.setProperty('--p', p.toFixed(4));
  };

  const tl = gsap.timeline({
    defaults: { ease: 'power2.inOut' },
    scrollTrigger: { trigger: '.how-track', start: 'top top', end: 'bottom bottom', scrub: 0.5, onRefresh: (st) => paint(st.progress) },
    onUpdate() { paint(this.progress()); },
  });
  const show = (el, at) => tl.fromTo(el, { opacity: 0, y: 28 }, { opacity: 1, y: 0, duration: 0.05 }, at);
  const hide = (el, at) => tl.to(el, { opacity: 0, y: -28, duration: 0.04, immediateRender: false }, at);

  tl.set(steps[0], { opacity: 1 }, 0)
    .fromTo('.floor', { rotateX: 0, rotateZ: 0, scale: 0.86 }, { rotateX: 0, rotateZ: 0, scale: 0.86, duration: 0.3 }, 0)
    .fromTo('.fig-scan', { opacity: 0, yPercent: 30 }, { opacity: 1, yPercent: 0, duration: 0.05, ease: 'power3.out' }, 0)
    .fromTo(count, { opacity: 0 }, { opacity: 1, duration: 0.03 }, 0.02)
    .to('.fig-scan', { opacity: 0, yPercent: 30, duration: 0.05 }, 0.29)
    .to(count, { opacity: 0, duration: 0.03 }, 0.32);
  hide(steps[0], 0.3);
  show(steps[1], 0.35);
  tl.to('.floor', { rotateX: 54, rotateZ: -30, scale: wide ? 1.18 : 1, duration: 0.14 }, 0.3)
    .to(tagR, { opacity: 1, duration: 0.02 }, T.red)
    .to(tagA, { opacity: 1, duration: 0.02 }, T.amber)
    .to(tagA, { opacity: 0, duration: 0.02 }, T.checked)
    .to(tagR, { opacity: 0, duration: 0.02 }, T.end[0] - 0.01);
  hide(steps[1], 0.74);
  show(steps[2], 0.8);
  tl.to('.floor', { rotateX: 60, rotateZ: -30, scale: 0.9, opacity: 0.3, duration: 0.12 }, 0.76)
    .fromTo('.fig-rec', { opacity: 0, yPercent: 26, rotate: -4 }, { opacity: 1, yPercent: 0, rotate: 0, duration: 0.1, ease: 'power3.out' }, 0.8)
    .from('.rc-sum div', { opacity: 0, y: 14, duration: 0.04, stagger: 0.02 }, 0.87)
    .from('.rc-verify', { opacity: 0, duration: 0.04 }, 0.93)
    .to({}, { duration: 0.03 }, 0.97);
})();
