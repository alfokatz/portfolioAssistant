import { H, LG, porty, phone, teclas } from '../kit.mjs';
const BG = '#EFE6DC', A = 2.75; // A: cuándo sube el teléfono
// Seis tomas reales seguidas: [toma, desde qué segundo, cuánto se ve, título, línea de acento]
const W = [['etoro', .3, 3.2, LG('Conectá', 'Connect'), LG('tu eToro.', 'your eToro.')], ['otrobroker', .4, 2.1, LG('O conectá', 'Or connect'), LG('otro bróker.', 'another broker.')], ['captura', .4, 2.8, LG('Subí', 'Upload'), LG('una captura.', 'a screenshot.')], ['archivo', .35, 3.35, LG('O un archivo:', 'Or a file:'), LG('CSV, Excel o PDF.', 'CSV, Excel or PDF.')], ['voz', .75, 4.75, LG('Decíselo', 'Say it'), LG('con tu voz.', 'out loud.')], ['manual', .3, 2.8, LG('O cargala', 'Or type it in'), LG('a mano.', 'yourself.')]];
const G = .4; let t = A; const R = W.map(([clip, m, d, a, b]) => { const r = { clip, m, a, b, at: +t.toFixed(2), dur: d }; t += d; return r; }), END = +t.toFixed(2);
const s = 'fill="none" stroke="currentColor" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"';
const IC = ['<path d="M26 38L38 26M29 20L34 15A10 10 0 0 1 49 30L44 35M35 44L30 49A10 10 0 0 1 15 34L20 29"/>', '<path d="M12 26L32 13L52 26ZM17 32V46M27 32V46M37 32V46M47 32V46M12 52H52"/>', '<rect x="19" y="9" width="26" height="46" rx="6"/><path d="M27 24H37M27 32H37M27 40H33"/>', '<path d="M17 9H37L48 20V55H17ZM36 10V21H47M25 33H40M25 42H40"/>', '<rect x="25" y="9" width="14" height="28" rx="7"/><path d="M16 30A16 16 0 0 0 48 30M32 46V55"/>', '<path d="M14 50L17 38L42 13L51 22L26 47ZM36 19L45 28"/>'];
const NAME = ['eToro', LG('Otro bróker', 'Brokers'), LG('Captura', 'Screenshot'), LG('Archivo', 'File'), LG('Voz', 'Voice'), LG('A mano', 'By hand')];
const rowX = (i) => 60 + i * 100;
export default {
  title: 'Traer la cartera', bg: BG, rec: R,
  css: `
#scene .h em{color:#A95F33}
.sc{position:absolute;inset:0;overflow:hidden} .sc video{position:absolute;left:0;top:0;width:820px;height:1784px}
#phw{top:560px} #phm{height:556px}
.wy{position:absolute;left:0;top:0;width:400px;height:200px;z-index:31;transform-origin:0 0}
.wy .c{position:absolute;inset:0;background:#fff;border-radius:44px;border:2px solid #E8E1D9;box-shadow:0 18px 44px rgba(70,50,35,.12)}
.wy .o{position:absolute;left:0;top:0;width:200px;height:200px;border-radius:56px;background:#D98E5D;opacity:0}
.wy svg{position:absolute;left:52px;top:52px;width:96px;height:96px} .wy .w{color:#fff;opacity:0}
.wy .ok{position:absolute;left:128px;top:-34px;width:104px;height:104px;border-radius:50%;background:#6F8F74;opacity:0} .wy .ok svg{left:18px;top:18px;width:68px;height:68px}
.wy b{position:absolute;left:164px;top:0;line-height:196px;font-size:38px;letter-spacing:-1.2px;white-space:nowrap}
`,
  html: `${H('k1', LG('Traer tu cartera', 'Adding your portfolio'), LG('es simple y rápido.', 'is quick and easy.'))}${R.map((r, i) => H('s' + i, r.a, r.b)).join('')}
${NAME.map((n, i) => `<div id="w${i}" class="wy"><div class="c"></div><div class="o"></div><svg viewBox="0 0 64 64"><g ${s}>${IC[i]}</g></svg><svg class="w" viewBox="0 0 64 64"><g ${s}>${IC[i]}</g></svg><b>${n}</b><div class="ok"><svg viewBox="0 0 64 64"><path d="M15 34L27 46L49 20" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/></svg></div></div>`).join('')}
${porty('peek', 'left:300px;top:1330px;width:480px;height:480px;z-index:9')}
${phone(R[0], BG).replace(/<video[\s\S]*?<\/video>/, R.map((r, i) => `<div class="sc" id="v${i}"><video id="rec${i}" class="clip" src="assets/rec/${r.clip}.mp4" muted playsinline data-start="${i ? (r.at - .05).toFixed(2) : r.at}" data-duration="${(r.dur + (i ? .05 : 0) + (i < 5 ? G + .05 : 1)).toFixed(2)}" data-media-start="${r.m}" data-track-index="${2 + i % 2}"></video></div>`).join(''))}`,
  js: (tl) => {
    const G = .4, A = R[0].at, row = (i) => 60 + i * 100;
    gsap.set('.wy', { x: (i) => 100 + (i % 2) * 450, y: (i) => 520 + Math.floor(i / 2) * 236 });
    T('k1', 0, 2.5); R.forEach((r, i) => T('s' + i, r.at + .18, i < 5 ? r.at + r.dur - .02 : OUT.at));
    // Las seis maneras ya están en pantalla; laten de a una mientras Porty las mira.
    tl.fromTo('.wy', { scale: .9 }, { scale: 1, duration: .5, stagger: .05, ease: 'back.out(2.2)' }, 0).fromTo('#peek', { y: 70 }, { y: 0, duration: .6, ease: 'back.out(1.7)' }, 0);
    [0, 1, 2, 3, 4, 5].forEach(i => { tl.to('#w' + i + ' .c', { borderColor: '#D98E5D', duration: .14, yoyo: true, repeat: 1 }, .6 + i * .24).to('#w' + i, { y: '-=12', duration: .15, ease: 'power2.out', yoyo: true, repeat: 1 }, .6 + i * .24); look('#peek', i % 2 ? 4 : -4, -6 + Math.floor(i / 2), .56 + i * .24, .2); });
    blink('#peek', .4, 1.7); breathe('#peek', .6, 2.3); squash('#peek', 2.1, 1);
    // Se achican y quedan como índice arriba del teléfono.
    [0, 1, 2, 3, 4, 5].forEach(i => tl.to('#w' + i, { x: row(i), y: 448, scale: .41, duration: .6, ease: 'power3.inOut' }, 2.25 + i * .03)
      .to('#w' + i + ' .c', { width: 200, borderRadius: 56, duration: .4, ease: 'power2.inOut' }, 2.25 + i * .03).to('#w' + i + ' b', { opacity: 0, duration: .15 }, 2.25));
    tl.to('#peek', { y: 700, duration: .45, ease: 'power3.in' }, 2.35);
    phoneIn(A); tl.fromTo('#phw', { scale: 1 }, { scale: 1.022, duration: OUT.at + .7 - A, ease: 'none', transformOrigin: '50% 20%' }, A);
    R.forEach((r, i) => tl.fromTo('#phw', { rotation: i % 2 ? 1 : -1, x: i % 2 ? 8 : -8 }, { rotation: i % 2 ? -1 : 1, x: i % 2 ? -8 : 8, duration: r.dur + (i === 5 ? .8 : 0), ease: 'none', immediateRender: i === 0 }, r.at));
    // Cada manera pasa de costado; su ícono se prende.
    R.forEach((r, i) => { const a = i ? r.at : A + .2;
      if (i) tl.fromTo('#v' + i, { x: 820 }, { x: 0, duration: G, ease: 'power3.inOut' }, r.at).to('#v' + (i - 1), { x: -820, duration: G, ease: 'power3.inOut' }, r.at);
      tl.to(['#w' + i + ' .o', '#w' + i + ' .w'], { opacity: 1, duration: .15 }, a).to('#w' + i, { scale: .47, x: row(i) - 6, y: 442, duration: .3, ease: 'back.out(3)' }, a);
      // Tilde verde: cada manera termina rápido y queda hecha.
      tl.fromTo('#w' + i + ' .ok', { scale: 0, opacity: 0 }, { scale: 1, opacity: 1, duration: .35, ease: 'back.out(2.6)' }, r.at + r.dur - .5);
      if (i < 5) tl.to(['#w' + i + ' .w', '#w' + i + ' .o'], { opacity: .38, duration: .2 }, r.at + r.dur).to('#w' + i, { scale: .41, x: row(i), y: 448, duration: .25 }, r.at + r.dur); });
    const at = (i, s) => R[i].at - R[i].m + s; // segundo `s` de la toma i
    cam(-350, at(3, 1.75), .55); cam(0, at(3, 2.95), .55);
    cam(-440, R[4].at + .1, .6); cam(0, at(4, 3.95), .6); cam(-400, at(5, 1.55), .7);
  },
  sfx: [['abanico', .3, -2], ...R.map((_, i) => ['nota', .6 + i * .24, -2, i]), ['desliza', 2.35, 2], ['aire', 2.45], ['hoja', 2.95, 3],
    // Cada manera: pasa de costado, su sonido propio y una nota más arriba en cada tilde.
    ...R.slice(1).flatMap((r) => [['aire', r.at + .18, -2], ['cambio', r.at + .32, -1]]), ...R.flatMap((r, i) => [['nota', r.at + r.dur - .42, 1, i], ['pop', r.at + r.dur - .4, -4]]),
    ['toque', R[0].at + .4], ['toque', R[0].at + 1.55], ['tarjeta', R[0].at + 2.55, -2], ['toque', R[1].at + .8], ['foto', R[2].at + .7], ['tarjeta', R[2].at + 1.35], ['papel', R[3].at + .75], ['libro', R[3].at + 1.2], ['tarjeta', R[3].at + 2.7, -2],
    ['responde', R[4].at + .6], ...teclas(R[4].at + 1.2, 10, .19, 'letra', 4), ['tarjeta', R[4].at + 3.75], ...teclas(R[5].at + .8, 6, .15), ['tarjeta', R[5].at + 2.1, -2]].map(([n, x, ...r]) => [n, +x.toFixed(3), ...r]),
  data: { R },
  outro: { at: END, a: LG('Elegí la que', 'Pick whatever'), b: LG('te quede más cómoda.', 'works for you.'), prop: 'barras' },
};
