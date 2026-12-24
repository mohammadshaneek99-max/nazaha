(() => {
  'use strict';
  if (!window.NZ || !NZ.motion) return;

  // The proctor's list, replayed as it behaves in the app: statuses change, the list re-sorts.
  const list = document.getElementById('lv-list');
  const rows = Object.fromEntries(gsap.utils.toArray('.row', list).map((el) => [el.dataset.id, el]));
  const count = document.getElementById('lv-count');
  const sheet = document.getElementById('lv-sheet');
  const tap = document.getElementById('lv-tap');
  const screen = document.getElementById('live');
  const RANK = { 's-r': 0, 's-a': 1, 's-g': 2, 's-m': 3 };
  const labels = {
    unlocked: rows.sara.querySelector('em').textContent,
    moved: rows.khaled.querySelector('em').textContent,
    asleep: rows.layan.querySelector('em').textContent,
    violation: list.dataset.violation,
  };
  const seating = ['moh', 'sara', 'khaled', 'layan', 'noor', 'omar'];

  const statusOf = (el) => Object.keys(RANK).find((c) => el.classList.contains(c));

  const sort = (animate) => {
    const before = new Map(Object.values(rows).map((el) => [el, el.offsetTop]));
    const order = seating.map((id) => rows[id])
      .map((el, i) => ({ el, i, rank: RANK[statusOf(el)] }))
      .sort((a, b) => a.rank - b.rank || a.i - b.i);
    order.forEach(({ el }) => list.appendChild(el));
    if (!animate) return;
    order.forEach(({ el }) => {
      const moved = before.get(el) - el.offsetTop;
      if (moved) gsap.fromTo(el, { y: moved }, { y: 0, duration: 0.7, ease: 'expo.out', overwrite: true });
    });
  };

  const set = (id, status, label, animate = true) => {
    const el = rows[id];
    el.classList.remove(...Object.keys(RANK));
    el.classList.add(status);
    el.querySelector('em').textContent = label;
    count.dataset.alert = list.querySelector('.s-r') ? '1' : '0';
    sort(animate);
  };

  const reset = () => {
    set('sara', 's-g', labels.asleep, false);
    set('khaled', 's-g', labels.asleep, false);
    gsap.set(sheet, { y: 0, yPercent: 102 });
  };

  const tapOn = (target, at) => {
    loop.call(() => {
      const t = target().getBoundingClientRect();
      const s = screen.getBoundingClientRect();
      gsap.set(tap, { x: t.left + t.width / 2 - s.left, y: t.top + t.height / 2 - s.top });
    }, null, at)
      .fromTo(tap, { opacity: 0, scale: 1.6 }, { opacity: 1, scale: 1, duration: 0.3 }, at)
      .to(tap, { opacity: 0, scale: 0.7, duration: 0.3 }, at + 0.45);
  };

  const loop = gsap.timeline({ paused: true, repeat: -1 });
  loop.call(reset, null, 0)
    .fromTo(list, { opacity: 0 }, { opacity: 1, duration: 0.5 }, 0)
    .call(() => set('khaled', 's-a', labels.moved), null, 1.8)
    .call(() => set('sara', 's-r', labels.unlocked), null, 4.2)
    .fromTo('.device', { x: 0 }, { x: 5, duration: 0.07, repeat: 5, yoyo: true, ease: 'sine.inOut' }, 4.25);
  tapOn(() => rows.sara, 6.2);
  loop.to(sheet, { yPercent: 0, duration: 0.6, ease: 'expo.out' }, 6.8);
  tapOn(() => sheet.querySelector('.sh-danger'), 8.4);
  loop.to(sheet, { yPercent: 102, duration: 0.45, ease: 'power3.in' }, 9)
    .call(() => set('sara', 's-r', labels.violation), null, 9.45);
  tapOn(() => rows.khaled, 10.8);
  loop.call(() => set('khaled', 's-g', labels.asleep), null, 11.5)
    .to(list, { opacity: 0, duration: 0.4 }, 15);

  // The exam clock keeps running while the list is on screen.
  const clock = document.getElementById('lv-time');
  let left = 1 * 3600 + 23 * 60 + 59;
  let timer = 0;
  const tick = () => {
    left = left > 0 ? left - 1 : 5399;
    const two = (n) => String(n).padStart(2, '0');
    clock.textContent = `${Math.floor(left / 3600)}:${two(Math.floor(left / 60) % 60)}:${two(left % 60)}`;
  };

  reset();
  ScrollTrigger.create({
    trigger: screen, start: 'top 85%', end: 'bottom 10%',
    onToggle: ({ isActive }) => {
      clearInterval(timer);
      if (isActive) { loop.play(); timer = setInterval(tick, 1000); } else loop.pause();
    },
  });

  // Sign-in: the typed address resolves to the university and its sign-in method.
  const field = document.getElementById('rt-text');
  const address = field.textContent;
  const typed = { chars: 0 };
  const route = gsap.timeline({ paused: true, repeat: -1, repeatDelay: 2.6 });
  route.set(field, { textContent: '' }, 0)
    .fromTo('.rt-result', { opacity: 0.25, y: 8 }, { opacity: 0.25, y: 8, duration: 0.01 }, 0)
    .fromTo(typed, { chars: 0 }, {
      chars: address.length, duration: 1.9, ease: `steps(${address.length})`,
      onUpdate: () => { field.textContent = address.slice(0, Math.round(typed.chars)); },
    }, 0.5)
    .to('.rt-result', { opacity: 1, y: 0, duration: 0.7, ease: 'expo.out' }, 2.9);
  ScrollTrigger.create({
    trigger: '.route-card', start: 'top 85%', end: 'bottom 10%',
    onToggle: ({ isActive }) => (isActive ? route.play() : route.pause()),
  });
})();
