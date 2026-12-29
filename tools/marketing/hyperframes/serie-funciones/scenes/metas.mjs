import { H, LG, porty, phone, chatTake, chatSfx } from '../kit.mjs';
const C = chatTake('metas', 7.35, .3);
const N = 12, X = 36, W = 84, top = (i) => 1330 - i * 52;
const steps = Array.from({ length: N }, (_, i) => `<div id="s${i}" class="st" style="left:${X + i * W}px;top:${top(i)}px;height:${1960 - top(i)}px"><i id="f${i}"></i></div>`).join('');
export default {
  title: 'Metas', dur: 15.5, bg: '#DFE8DF', rec: C.rec, data: { ASK: C.t('ask'), SLIDE: C.t('slide') },
  css: `
#scene .h em{color:#A95F33}
.st{position:absolute;width:76px;border-radius:18px 18px 0 0;background:#F6F9F5;overflow:hidden} .st i{position:absolute;inset:0;background:#D98E5D;transform-origin:50% 100%}
#flag{left:972px;top:470px;width:120px;height:300px;transform-origin:10% 100%} 
#cnt{left:60px;top:520px;z-index:5} #cnt b{display:block;font-size:118px;letter-spacing:-6px;line-height:1.05} #cnt span{font-size:38px;font-weight:600;color:#4F5B51}
`,
  html: `${H('k1', LG('Quiero irme de viaje.', 'I want to go to Japan.'), LG('¿Cuánto ahorro?', 'How much a month?'))}${H('k2', LG('$3,000 en 12 meses son', '$3,000 in 12 months is'), LG('$250 por mes.', '$250 a month.'))}${H('k3', LG('Y Porty te muestra', 'And Porty shows you'), LG('cómo venís.', 'where you stand.'))}${H('k4', LG('¿Y si ahorrás más?', 'What if you save more?'), LG('Preguntale.', 'Just ask.'))}${H('k5', LG('Movés el aporte', 'Move the slider,'), LG('y se recalcula.', 'see the new plan.'))}
<div id="all" class="a" style="inset:0"><div id="cnt" class="a"><b>$<span id="n" style="font:inherit;color:inherit">250</span></b><span>${LG('mes', 'month')} <span id="mo">1</span> ${LG('de', 'of')} 12</span></div>
${steps}<div id="flag" class="a"><svg viewBox="0 0 120 300" style="overflow:visible"><path d="M12 298V8" stroke="#2F3437" stroke-width="9" stroke-linecap="round"/><path id="fl" d="M14 12L80 35L14 58Z" fill="#6F8F74"/></svg></div>
${porty('hop', `left:${X - 40}px;top:${top(0) - 146}px;width:156px;height:156px;z-index:6`)}
</div>${phone(C.rec, '#DFE8DF')}`,
  js: (tl) => {
    const N = 12, W = 84, S = 52;
    gsap.set('#cnt', { opacity: 0 }); for (let i = 0; i < N; i++) gsap.set('#f' + i, { scaleY: 0 });
    T('k1', 0, 1.95); T('k2', 2.2, 7.2); T('k3', 7.5, ASK - .1); T('k4', ASK + .1, SLIDE - .75); T('k5', SLIDE - .5, OUT.at);
    // La escalera respira en ola mientras Porty mira la bandera, lejos.
    for (let i = 0; i < N; i++) tl.fromTo('#s' + i, { y: 90 + i * 14 }, { y: 0, duration: .8, ease: 'back.out(1.5)' }, i * .035)
      .to('#s' + i, { y: -26, duration: .2, ease: 'power2.out', yoyo: true, repeat: 1 }, 2.35 + i * .045);
    tl.fromTo('#flag', { rotation: -28, y: 260 }, { rotation: 0, y: 0, duration: .9, ease: 'back.out(1.6)' }, .3).to('#flag', { rotation: 6, duration: .5, ease: 'sine.inOut', yoyo: true, repeat: 15 }, 1.3);
    look('#hop', 5, -5, .5); blink('#hop', 1.1, 2.0); breathe('#hop', .3, 3.0);
    tl.fromTo('#cnt', { opacity: 0, y: 30 }, { opacity: 1, y: 0, duration: .4, ease: 'expo.out' }, 3.0);
    // 12 saltos: cada escalón es un mes ahorrado.
    const t0 = 3.2, d = .27; tl.to('#f0', { scaleY: 1, duration: .3, ease: 'power3.out' }, t0 - .1);
    for (let i = 1; i < N; i++) { const t = t0 + i * d;
      tl.to('#hop', { scaleX: 1.14, scaleY: .84, duration: .07, ease: 'power2.out' }, t - .07).to('#hop', { scaleX: .9, scaleY: 1.13, duration: .08 }, t)
        .to('#hop', { x: i * W, duration: .2, ease: 'none' }, t).to('#hop', { y: -i * S - 70, duration: .11, ease: 'power2.out' }, t).to('#hop', { y: -i * S, duration: .09, ease: 'power2.in' }, t + .11)
        .to('#hop', { scaleX: 1, scaleY: 1, duration: .05 }, t + .15)
        .to('#f' + i, { scaleY: 1, duration: .32, ease: 'power3.out' }, t + .17); }
    tl.fromTo('#n', { textContent: 250 }, { textContent: 3000, duration: 11 * d, ease: 'steps(11)', snap: { textContent: 250 }, modifiers: { textContent: v => Math.round(v).toLocaleString('en-US') } }, t0 + d - .05)
      .fromTo('#mo', { textContent: 1 }, { textContent: 12, duration: 11 * d, ease: 'steps(11)', snap: { textContent: 1 } }, t0 + d - .05);
    const e = t0 + 11 * d + .3; // festejo
    tl.to('#hop', { y: -11 * S - 130, rotation: -14, duration: .24, ease: 'power2.out' }, e).to('#hop', { y: -11 * S, rotation: 0, duration: .22, ease: 'power2.in' }, e + .24); squash('#hop', e + .46, 1.2);
    for (let i = 0; i < N; i++) tl.to('#s' + i, { y: -22, duration: .16, ease: 'power2.out', yoyo: true, repeat: 1 }, e + .46 + (N - 1 - i) * .03);
    tl.to('#all', { y: 1500, duration: .6, ease: 'power3.in' }, 7.05);
    phoneIn(7.35); zoom(-590, ASK + .75);
  },
  sfx: [['desliza', .08], ['tela', .45], ['pop', .7], ['aire', 2.4, -2], ...Array.from({ length: 11 }, (_, i) => ['nota', 3.2 + (i + 1) * .27 + .17, -3 + i * .3, i]), ...Array.from({ length: 11 }, (_, i) => ['pop', 3.2 + (i + 1) * .27, -8]),
    ['enviar', 6.5], ['golpe', 6.95, -3], ['brillo', 6.72, 1], ['nota', 6.95, 2, 10], ['nota', 7.03, 1, 12], ['aire', 7.15], ['hoja', 7.5, 3], ['toque', 8.4], ['desliza', 8.6], ...chatSfx(C, true), ['tarjeta', C.t('answered', -.2)]],
  outro: { at: C.out, a: LG('¿Qué querés', 'What are you'), b: LG('lograr vos?', 'saving for?'), prop: 'bandera' },
};
