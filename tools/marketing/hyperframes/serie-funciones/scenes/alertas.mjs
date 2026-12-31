import { H, LG, porty, notif, phone, marks, chatSfx, teclas } from '../kit.mjs';
const A = 2.35, M = marks('alertas'), t = (k, d = 0) => +(A + M[k] + d).toFixed(3), rec = { clip: 'alertas', at: A, dur: M.end };
const D = +(A + M.end - .75 - 6.95).toFixed(3), d = (x) => +(x + D).toFixed(3); // D: cuánto dura de más el teléfono; lo que sigue se corre eso
export default {
  title: 'Alertas de precio', dur: 15.6, bg: '#171614', dark: true, rec, data: { D, ANS: t('answer'), DONE: t('answered'), OK: t('confirm') },
  css: `
#ch{left:0;top:0;width:1080px;height:1920px;z-index:3} #ch svg{position:absolute;left:0;top:0;width:1080px;height:1920px;overflow:visible}
#dot{left:-20px;top:-20px;width:40px;height:40px;border-radius:50%;background:#D98E5D;box-shadow:0 0 0 14px rgba(217,142,93,.24);z-index:6}
.rg{left:-60px;top:-60px;width:120px;height:120px;border-radius:50%;border:8px solid #D98E5D;z-index:5}
#px{left:0;top:0;font-size:44px;font-weight:700;letter-spacing:-1px;color:#171614;background:#E9E6E1;border-radius:20px;padding:8px 20px;z-index:7;white-space:nowrap}
#tg{left:0;top:690px;width:1080px;height:0;border-top:6px dashed #E9C46A;z-index:4}
#tgp{left:60px;top:-44px;height:84px;border-radius:42px;background:#E9C46A;color:#211711;font-size:38px;font-weight:700;letter-spacing:-1px;line-height:82px;padding:0 34px;white-space:nowrap}
.gr{left:0;width:1080px;height:2px;background:#2B2826}
`,
  html: `${H('k1', LG('¿Otra vez', 'Checking the'), LG('mirando el precio?', 'price again?'), 'dk')}${H('k2', LG('Decíselo a Porty', 'Just tell Porty'), LG('en el chat.', 'in the chat.'), 'dk')}${H('k5', LG('Vos confirmás', 'You confirm,'), LG('y listo.', `and you're set.`), 'dk')}${H('k3', LG('Y seguí', 'Then get on'), LG('con tu día.', 'with your day.'), 'dk')}${H('k4', LG('Porty te avisa', 'Porty tells you'), LG('cuando llega.', 'when it gets there.'), 'dk')}
${[560, 720, 880, 1040, 1200].map(y => `<div class="a gr" style="top:${y}px"></div>`).join('')}
<div id="mv" class="a" style="inset:0"><div id="ch" class="a"><svg><defs><clipPath id="cp"><rect id="cr" x="-60" y="0" width="1" height="1920"/></clipPath></defs><g id="sc"><g clip-path="url(#cp)"><path id="ar" fill="#D98E5D" opacity=".12"/><path id="ln" fill="none" stroke="#D98E5D" stroke-width="11" stroke-linejoin="round" stroke-linecap="round"/></g></g></svg></div>
<div id="tg" class="a"><div id="tgp" class="a">${LG('Avisame si pasa $200.00', 'Tell me if it tops $200.00')}</div></div>
<div id="r1" class="a rg"></div><div id="r2" class="a rg"></div><div id="dot" class="a"></div><div id="px" class="a">$<span id="pv">187.33</span></div></div>
${notif('nt', 500, LG('NVDA pasó $200.00', 'NVDA went above $200.00'), LG('Ahora está en $200.58.', `It's at $200.58 now.`))}
${porty('peek', 'left:270px;top:1400px;width:540px;height:540px;z-index:9')}
${phone(rec, '#171614')}`,
  js: (tl) => {
    T('k1', 0, 2.2); T('k2', 2.45, DONE); T('k5', DONE + .2, 6.95 + D); T('k3', 7.25 + D, 9.2 + D); T('k4', 9.55 + D, OUT.at);
    // Precio p(t): x avanza con el tiempo y la cámara lo sigue. p va de 112 a 120 y se muestra ×5/3 (NVDA: \$187 → \$200). 120 = y 690.
    const Y = (p) => 690 + (120 - p) * 60, HX = 760, V = 330, hit = 9.4 + D, L = 13 + D;
    const base = [[0, 112.4], [.25, 113.6], [.45, 112.6], [.75, 114.9], [.95, 113.2], [1.2, 115.2], [1.45, 113.4], [1.7, 114.6], [1.95, 112.6], [2.3, 113.5], [3.2, 112.9], [4.4, 114.2], [5.2, 112.8], [5.6, 113.9], [5.95, 113.1], [6.25, 114.6], [6.55, 113.2], [6.85, 114.3], [7.05, 113.8], [7.3, 115.6], [7.7, 114.9], [8.15, 117.2], [8.5, 116.4], [8.95, 118.6], [9.4, 120], [9.65, 120.35], [10.1, 120.2], [10.7, 120.45], [11.5, 120.3], [13.2, 120.5]].flatMap(([x, v]) => x > 5.95 ? [[x + D, v]] : [[x, v]]);
    for (let x = 6.35; x < 6.1 + D; x += .4) base.push([x, 113.5 + Math.sin(x * 5) * .8]); base.sort((a, b) => a[0] - b[0]);
    // Saltitos de mercado: un valor al azar (siempre el mismo) cada .09 s, para que la línea no sea una onda.
    const azar = (n) => { const v = Math.sin(n * 127.1 + 11.7) * 43758.5453; return (v - Math.floor(v)) * 2 - 1; }, ruido = (t) => { const g = t / .09, i = Math.floor(g); return .42 * (azar(i) + (azar(i + 1) - azar(i)) * (g - i)); };
    const p = (t) => { let i = base.findIndex(b => b[0] > t); if (i < 1) i = i === 0 ? 1 : base.length - 1; const [a, x] = base[i - 1], [b, y] = base[i], k = Math.min(1, Math.max(0, (t - a) / (b - a))), v = x + (y - x) * k + ruido(t) * Math.min(1, Math.min(k, 1 - k) * 4); return t < hit ? Math.min(v, 119.9) : Math.max(v, 120.02); };
    const pts = []; for (let t = -3; t <= L + .2; t += .03) pts.push([HX + t * V, Y(t < 0 ? 112.4 + Math.sin(t * 3.1) * 1.3 + Math.sin(t * 7.3) * .5 - t * .1 + ruido(t) : p(t))]);
    const d = 'M' + pts.map(a => a[0].toFixed(1) + ' ' + a[1].toFixed(1)).join('L');
    q('#ln').setAttribute('d', d); q('#ar').setAttribute('d', d + 'L' + pts.at(-1)[0] + ' 1920L' + pts[0][0] + ' 1920Z');
    tl.fromTo('#sc', { x: 0 }, { x: -L * V, duration: L, ease: 'none' }, 0).fromTo('#cr', { attr: { x: HX - 1100, width: 1100 } }, { attr: { x: HX - 1100 + L * V, width: 1100 }, duration: L, ease: 'none' }, 0);
    gsap.set('#dot', { x: HX, y: Y(112.4) }); gsap.set('#px', { x: HX - 80, y: Y(112.4) - 110 });
    const c = { t: 0 }; tl.to(c, { t: L - .05, duration: L - .05, ease: 'none', onUpdate: () => { q('#pv').textContent = (p(Math.floor(c.t / .05) * .05) * 5 / 3).toFixed(2); } }, 0);
    const st = .05; for (let t = 0; t < L - .05; t += st) { const y = Y(p(t + st)), o = { duration: st, ease: 'none' };
      tl.to('#dot', { y, ...o }, t).to('#px', { y: y - 110, ...o }, t);
      // Los ojos de Porty siguen el precio (con ganas al principio, tranquilos después).
      if (t < 2.2) tl.to('#peek .eyes', { x: 4, y: (y - 1050) / 24 - 1, ...o }, t); }
    blink('#peek', 1.3, 7.5 + D, 8.6 + D); breathe('#peek', .2, 2.0); breathe('#peek', 7.7 + D, 12.4 + D);
    tl.fromTo('#peek', { y: 60 }, { y: 0, duration: .6, ease: 'back.out(1.5)' }, 0);
    // La app de verdad: se crea la alerta en \$120.
    tl.to('#peek', { y: 700, duration: .4, ease: 'power3.in' }, 2.05).to('#mv', { opacity: 0, duration: .3 }, 2.15);
    phoneIn(2.35); zoom(-310, 2.6, .95, .7); zoom(-250, OK + .45, 1, .9); // cámara fija en el chat: la pregunta y el teclado se ven siempre
    tl.to('#phw', { y: 1600, duration: .55, ease: 'power3.in' }, 6.95 + D).set('#phm', { opacity: 0 }, 7.5 + D);
    // De vuelta al precio, ahora con la línea en \$120.
    tl.to('#mv', { opacity: 1, duration: .3 }, 7.2 + D).to('#peek', { y: 0, duration: .7, ease: 'back.out(1.5)' }, 7.3 + D).to('#peek .eyes', { x: 0, y: -2, duration: .2 }, 7.2 + D)
      .fromTo('#tg', { scaleX: 0, transformOrigin: '0% 50%' }, { scaleX: 1, duration: .5, ease: 'expo.out' }, 7.35 + D)
      .fromTo('#tgp', { scale: 0, transformOrigin: '0% 50%' }, { scale: 1, duration: .4, ease: 'back.out(1.8)' }, 7.5 + D);
    // Cruce: anillos, y cae el aviso.
    gsap.set(['#r1', '#r2'], { x: HX, y: 690, opacity: 0 });
    [['#r1', hit], ['#r2', hit + .16]].forEach(([id, t]) => tl.fromTo(id, { scale: .3, opacity: 1 }, { scale: 6, opacity: 0, duration: .9, ease: 'expo.out', immediateRender: false }, t));
    tl.to('#dot', { scale: 1.7, duration: .12, yoyo: true, repeat: 1 }, hit).to('#tgp', { opacity: 0, duration: .2 }, hit + .1).to('#px', { opacity: 0, duration: .15 }, hit + .25);
    tl.to('#mv', { y: 260, duration: .7, ease: 'power3.inOut' }, hit + .2);
    drop('#nt', hit + .42); squash('#peek', hit + .1, 1.3); look('#peek', 0, -7, hit + .15, .15); tl.to('#peek .e', { attr: { rx: 4.4, ry: 4.8 }, duration: .2, ease: 'back.out(2)' }, hit + .12).to('#peek .e', { attr: { rx: 3.6, ry: 3.6 }, duration: .3 }, 10.9 + D);
    blink('#peek', 11.5 + D);
  },
  sfx: [['pop', .12], ...[.35, .8, 1.25, 1.7].map((x, i) => ['nota', x, -5, [0, 2, 1, 3][i]]), ['desliza', 2.1], ['hoja', 2.5, 3], ['aire', 2.55, -2],
    ...teclas(t('question', .1), 9, .16), ['toque', t('answer', -.75)], ['enviar', t('answer', -.68)], ...chatSfx({ M: { ...M, ask: null, question: null }, t }), ['tarjeta', t('answered', -.2)], ['toque', t('confirm', .18), 1], ['nota', t('confirm', .5), 1, 2], ['nota', t('confirm', .6), 1, 5],
    ['aire', d(7.1)], ['desliza', d(7.35)], ['pop', d(7.65)], ...[8.15, 8.5, 8.8, 9.05, 9.25].map((x, i) => ['nota', d(x), -5 + i, i]), ['golpe', d(9.42)], ['aviso', d(9.95)], ['tarjeta', d(10.05), -2]],
  outro: { at: d(12.3), a: LG('Elegí un precio.', 'Pick a price.'), b: LG('Porty te avisa.', 'Porty watches it.'), prop: 'campana' },
};
