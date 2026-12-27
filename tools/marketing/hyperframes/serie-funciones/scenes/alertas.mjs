import { H, porty, notif, phone } from '../kit.mjs';
export default {
  title: 'Alertas de precio', dur: 15.6, bg: '#171614', dark: true, rec: { clip: 'alertas', at: 2.35, dur: 5.9 },
  css: `
#ch{left:0;top:0;width:1080px;height:1920px;z-index:3} #ch svg{position:absolute;left:0;top:0;width:1080px;height:1920px;overflow:visible}
#dot{left:-20px;top:-20px;width:40px;height:40px;border-radius:50%;background:#D98E5D;box-shadow:0 0 0 14px rgba(217,142,93,.24);z-index:6}
.rg{left:-60px;top:-60px;width:120px;height:120px;border-radius:50%;border:8px solid #D98E5D;z-index:5}
#px{left:0;top:0;font-size:44px;font-weight:700;letter-spacing:-1px;color:#171614;background:#E9E6E1;border-radius:20px;padding:8px 20px;z-index:7;white-space:nowrap}
#tg{left:0;top:690px;width:1080px;height:0;border-top:6px dashed #E9C46A;z-index:4}
#tgp{left:60px;top:-44px;height:84px;border-radius:42px;background:#E9C46A;color:#211711;font-size:38px;font-weight:700;letter-spacing:-1px;line-height:82px;padding:0 34px;white-space:nowrap}
.gr{left:0;width:1080px;height:2px;background:#2B2826}
`,
  html: `${H('k1', '¿Otra vez', 'mirando el precio?', 'dk')}${H('k2', 'Elegí', 'un precio.', 'dk')}${H('k3', 'Y seguí', 'con tu día.', 'dk')}${H('k4', 'Porty te avisa', 'cuando llega.', 'dk')}
${[560, 720, 880, 1040, 1200].map(y => `<div class="a gr" style="top:${y}px"></div>`).join('')}
<div id="mv" class="a" style="inset:0"><div id="ch" class="a"><svg><defs><clipPath id="cp"><rect id="cr" x="-60" y="0" width="1" height="1920"/></clipPath></defs><g id="sc"><g clip-path="url(#cp)"><path id="ar" fill="#D98E5D" opacity=".12"/><path id="ln" fill="none" stroke="#D98E5D" stroke-width="11" stroke-linejoin="round" stroke-linecap="round"/></g></g></svg></div>
<div id="tg" class="a"><div id="tgp" class="a">Avisame si pasa $120.00</div></div>
<div id="r1" class="a rg"></div><div id="r2" class="a rg"></div><div id="dot" class="a"></div><div id="px" class="a">$<span id="pv">112.40</span></div></div>
${notif('nt', 500, 'Tu acción pasó $120.00', 'Ahora está en $120.35.')}
${porty('peek', 'left:270px;top:1400px;width:540px;height:540px;z-index:9')}
${phone({ clip: 'alertas', at: 2.35, dur: 5.9 }, '#171614')}`,
  js: (tl) => {
    T('k1', 0, 2.2); T('k2', 2.45, 6.95); T('k3', 7.25, 9.2); T('k4', 9.55, 12.3);
    // Precio p(t): x avanza con el tiempo y la cámara lo sigue. $120 = y 690; 60 px por dólar.
    const Y = (p) => 690 + (120 - p) * 60, HX = 760, V = 330, hit = 9.4;
    const base = [[0, 112.4], [.25, 113.6], [.45, 112.6], [.75, 114.9], [.95, 113.2], [1.2, 115.2], [1.45, 113.4], [1.7, 114.6], [1.95, 112.6], [2.3, 113.5], [3.2, 112.9], [4.4, 114.2], [5.2, 112.8], [5.6, 113.9], [5.95, 113.1], [6.25, 114.6], [6.55, 113.2], [6.85, 114.3], [7.05, 113.8], [7.3, 115.6], [7.7, 114.9], [8.15, 117.2], [8.5, 116.4], [8.95, 118.6], [hit, 120], [9.65, 120.35], [10.1, 120.2], [10.7, 120.45], [11.5, 120.3], [13.2, 120.5]];
    const p = (t) => { let i = base.findIndex(b => b[0] > t); if (i < 1) i = i === 0 ? 1 : base.length - 1; const [a, x] = base[i - 1], [b, y] = base[i], k = Math.min(1, Math.max(0, (t - a) / (b - a))), s = k * k * (3 - 2 * k); return x + (y - x) * s; };
    const pts = []; for (let t = -3; t <= 13.2; t += .03) pts.push([HX + t * V, Y(t < 0 ? 112.4 + Math.sin(t * 3.1) * 1.3 + Math.sin(t * 7.3) * .5 - t * .1 : p(t))]);
    const d = 'M' + pts.map(a => a[0].toFixed(1) + ' ' + a[1].toFixed(1)).join('L');
    q('#ln').setAttribute('d', d); q('#ar').setAttribute('d', d + 'L' + pts.at(-1)[0] + ' 1920L' + pts[0][0] + ' 1920Z');
    tl.fromTo('#sc', { x: 0 }, { x: -13 * V, duration: 13, ease: 'none' }, 0).fromTo('#cr', { attr: { x: HX - 1100, width: 1100 } }, { attr: { x: HX - 1100 + 13 * V, width: 1100 }, duration: 13, ease: 'none' }, 0);
    gsap.set('#dot', { x: HX, y: Y(112.4) }); gsap.set('#px', { x: HX - 80, y: Y(112.4) - 110 });
    const c = { t: 0 }; tl.to(c, { t: 12.95, duration: 12.95, ease: 'none', onUpdate: () => { q('#pv').textContent = p(Math.floor(c.t / .05) * .05).toFixed(2); } }, 0);
    const st = .05; for (let t = 0; t < 12.95; t += st) { const y = Y(p(t + st)), o = { duration: st, ease: 'none' };
      tl.to('#dot', { y, ...o }, t).to('#px', { y: y - 110, ...o }, t);
      // Los ojos de Porty siguen el precio (con ganas al principio, tranquilos después).
      if (t < 2.2) tl.to('#peek .eyes', { x: 4, y: (y - 1050) / 24 - 1, ...o }, t); }
    blink('#peek', 1.3, 7.5, 8.6); breathe('#peek', .2, 2.0); breathe('#peek', 7.7, 12.4);
    tl.fromTo('#peek', { y: 60 }, { y: 0, duration: .6, ease: 'back.out(1.5)' }, 0);
    // La app de verdad: se crea la alerta en \$120.
    tl.to('#peek', { y: 700, duration: .4, ease: 'power3.in' }, 2.05).to('#mv', { opacity: 0, duration: .3 }, 2.15);
    phoneIn(2.35); cam(-520, 2.95, .8); cam(-40, 5.8, .8);
    tl.to('#phw', { y: 1600, duration: .55, ease: 'power3.in' }, 6.95).set('#phm', { opacity: 0 }, 7.5);
    // De vuelta al precio, ahora con la línea en \$120.
    tl.to('#mv', { opacity: 1, duration: .3 }, 7.2).to('#peek', { y: 0, duration: .7, ease: 'back.out(1.5)' }, 7.3).to('#peek .eyes', { x: 0, y: -2, duration: .2 }, 7.2)
      .fromTo('#tg', { scaleX: 0, transformOrigin: '0% 50%' }, { scaleX: 1, duration: .5, ease: 'expo.out' }, 7.35)
      .fromTo('#tgp', { scale: 0, transformOrigin: '0% 50%' }, { scale: 1, duration: .4, ease: 'back.out(1.8)' }, 7.5);
    // Cruce: anillos, y cae el aviso.
    gsap.set(['#r1', '#r2'], { x: HX, y: 690, opacity: 0 });
    [['#r1', hit], ['#r2', hit + .16]].forEach(([id, t]) => tl.fromTo(id, { scale: .3, opacity: 1 }, { scale: 6, opacity: 0, duration: .9, ease: 'expo.out', immediateRender: false }, t));
    tl.to('#dot', { scale: 1.7, duration: .12, yoyo: true, repeat: 1 }, hit).to('#tgp', { opacity: 0, duration: .2 }, hit + .1).to('#px', { opacity: 0, duration: .15 }, hit + .25);
    tl.to('#mv', { y: 260, duration: .7, ease: 'power3.inOut' }, hit + .2);
    drop('#nt', hit + .42); squash('#peek', hit + .1, 1.3); look('#peek', 0, -7, hit + .15, .15); tl.to('#peek .e', { attr: { rx: 4.4, ry: 4.8 }, duration: .2, ease: 'back.out(2)' }, hit + .12).to('#peek .e', { attr: { rx: 3.6, ry: 3.6 }, duration: .3 }, 10.9);
    blink('#peek', 11.5);
  },
  sfx: [['click-soft', .35, .3], ['click-soft', .8, .3], ['click-soft', 1.25, .3], ['click-soft', 1.7, .3], ['whoosh', 2.5, .5], ['click-soft', 3.95, .5], ['click-soft', 4.5, .35], ['click-soft', 4.63, .35], ['click-soft', 4.76, .35], ['click-soft', 5.7, .6], ['pop', 6.1, .4], ['whoosh', 7.2, .45], ['pop', 7.65, .4], ['impact-bass-1', 9.42, .35], ['notification', 9.95, .75]],
  outro: { at: 12.3, a: 'Elegí un precio.', b: 'Porty te avisa.', prop: 'campana', legal: 'Algunas funciones son de planes pagos. No es asesoramiento financiero.' },
};
