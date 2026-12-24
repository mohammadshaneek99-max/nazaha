(() => {
  'use strict';

  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const ready = !!(window.gsap && window.ScrollTrigger) && !reduced;
  window.NZ = { motion: ready };
  if (!ready) return;

  gsap.registerPlugin(ScrollTrigger);
  ScrollTrigger.config({ ignoreMobileResize: true });
  gsap.defaults({ ease: 'expo.out', duration: 1 });
  document.documentElement.classList.add('motion');

  const rtl = document.documentElement.dir === 'rtl';
  const scrub = (trigger, vars = {}) =>
    gsap.timeline({ defaults: { ease: 'none' }, scrollTrigger: { trigger, start: 'top bottom', end: 'bottom top', scrub: 0.6, ...vars } });

  // Hero: the shield and its labels drift apart as the page leaves.
  const hero = scrub('.hero', { start: 'top top' });
  hero.to('.hero-art', { yPercent: 14 }, 0)
    .to('.hero-copy', { yPercent: -8, opacity: 0.15 }, 0)
    .to('.hero-floor', { backgroundPositionY: '144px' }, 0);
  gsap.utils.toArray('.hs').forEach((el, i) => hero.to(el, { y: -40 - i * 36 }, 0));

  // Section headings rise out of a clipped line.
  gsap.utils.toArray('main h2').forEach((h) => {
    gsap.from(h, {
      yPercent: 40, opacity: 0, clipPath: 'inset(0 0 100% 0)', duration: 1.1,
      scrollTrigger: { trigger: h, start: 'top 88%', once: true },
    });
  });

  // Proctor: the legend lights up colour by colour.
  gsap.from('.lg', { opacity: 0, x: rtl ? 28 : -28, stagger: 0.12, scrollTrigger: { trigger: '.legend', start: 'top 80%', once: true } });
  scrub('.device-fig').fromTo('.device', { yPercent: 9, rotate: rtl ? -2 : 2 }, { yPercent: -9, rotate: 0 });

  // University: the record comes out like a printed page, then the stamp lands.
  const sheet = gsap.timeline({ scrollTrigger: { trigger: '.sheet', start: 'top 78%', once: true } });
  sheet.from('.sheet', { clipPath: 'inset(0 0 100% 0)', y: -36, duration: 1.5, ease: 'power3.out' })
    .from('.sheet .sample', { scale: 2.2, opacity: 0, rotate: 12, duration: 0.5, ease: 'back.out(2)' }, '-=0.5')
    .from('.sh-verify .qr', { opacity: 0, scale: 0.8, duration: 0.6 }, '-=0.3');
  gsap.from('.get', { opacity: 0, y: 30, stagger: 0.1, scrollTrigger: { trigger: '.gets', start: 'top 80%', once: true } });

  // Privacy: every item that is never recorded gets struck through.
  gsap.from('.col-yes li', { opacity: 0, x: rtl ? 20 : -20, stagger: 0.07, scrollTrigger: { trigger: '.ledger', start: 'top 78%', once: true } });
  gsap.utils.toArray('.col-no li').forEach((li, i) => {
    li.style.setProperty('--s', 0);
    gsap.to(li, { '--s': 1, duration: 0.55, ease: 'power3.inOut', delay: i * 0.09, scrollTrigger: { trigger: '.col-no', start: 'top 72%', once: true } });
  });

  // Region: lines leave Amman and reach the other capitals.
  const map = gsap.timeline({ scrollTrigger: { trigger: '.map', start: 'top 75%', once: true } });
  map.from('.c-amm', { opacity: 0, scale: 0.6, duration: 0.6, transformOrigin: '50% 0' })
    .fromTo('.arc', { strokeDashoffset: 1 }, { strokeDashoffset: 0, duration: 1.4, stagger: 0.18, ease: 'power2.inOut' }, 0.2)
    .from('.c-cai, .c-ruh, .c-auh', { opacity: 0, duration: 0.7, stagger: 0.18 }, 1);

  scrub('.cta', { end: 'center center' }).fromTo('.cta-mark', { scale: 0.7, opacity: 0.3 }, { scale: 1, opacity: 1 });

  window.addEventListener('load', () => ScrollTrigger.refresh());
})();
