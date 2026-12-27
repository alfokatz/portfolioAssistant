import { H, porty, notif, phone } from '../kit.mjs';
const BG = '#F3E6DB', rec = { clip: 'proactivo', at: 7.7, dur: 5.35 };
const ic = (d) => `<svg viewBox="0 0 48 48"><path d="${d}" fill="none" stroke="#2F3437" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
const ev = (i, h, t, d) => `<div id="e${i}" class="card ev"><i>${ic(d)}</i><b>${t}</b><span>${h}</span></div>`;
export default {
  title: 'Porty proactivo', dur: 15.2, bg: BG, rec,
  css: `
#scene .h em{color:#A95F33}
#sun{left:420px;top:560px;width:240px;height:240px;border-radius:50%;background:#E9B872;z-index:2} #sun i{position:absolute;inset:-46px;border-radius:50%;background:#E9B872;opacity:.25}
#ck{left:0;right:0;top:660px;text-align:center;font-size:250px;font-weight:700;letter-spacing:-14px;line-height:1.1;z-index:4;font-feature-settings:"tnum"}
.ev{left:240px;top:1010px;width:600px;height:150px;z-index:6} .ev i{position:absolute;left:28px;top:27px;width:96px;height:96px;border-radius:28px;background:#F6EDE6;padding:20px} .ev b{position:absolute;left:150px;top:28px;font-size:42px;letter-spacing:-1.2px} .ev span{position:absolute;left:150px;top:84px;font-size:31px;color:#5F5E5B;font-weight:600}
`,
  html: `${H('k1', 'No hace falta que mires', 'la app todo el día.')}${H('k2', 'Si pasa algo con lo tuyo,', 'Porty te avisa.')}${H('k3', 'Entrás y está', 'todo en un lugar.')}
<div id="sun" class="a"><i></i></div><div id="ck" class="a"><span id="hh">09:00</span></div>
${ev(0, '9:00', 'Reunión', 'M8 14H40V36H8ZM8 22H40M17 8V16M31 8V16')}${ev(1, '13:00', 'Almuerzo', 'M14 8V20A5 5 0 0 0 24 20V8M19 8V40M34 40V8Q27 14 28 26H34')}${ev(2, '17:00', 'Gimnasio', 'M14 14V34M8 19V29M34 14V34M40 19V29M14 24H34')}
${notif('n1', 520, 'Te toca tu aporte del mes', 'Tocá para armarlo con Porty.')}${notif('n2', 724, 'Porty te marca 3 cosas hoy', 'Acciones pesa 52% (tu objetivo: 40%). Y 2 cosas más. Tocá para verlo.')}
${porty('peek', 'left:270px;top:1330px;width:540px;height:540px;z-index:9')}
${phone(rec, BG, '18:30')}`,
  js: (tl) => {
    T('k1', 0, 3.45); T('k2', 3.75, 7.6); T('k3', 7.9, 12.85);
    // El reloj corre de 9:00 a 18:30 y el sol cruza por detrás; los planes del día pasan de largo.
    const c = { m: 540 }; tl.to(c, { m: 1110, duration: 3.5, ease: 'none', onUpdate: () => { const m = Math.round(c.m / 5) * 5; q('#hh').textContent = String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0'); } }, 0);
    tl.fromTo('#sun', { x: -330 }, { x: 330, duration: 4.6, ease: 'sine.inOut' }, 0).fromTo('#sun', { y: 130 }, { y: -60, duration: 2.3, ease: 'sine.out' }, 0).to('#sun', { y: 130, duration: 2.3, ease: 'sine.in' }, 2.3)
      .to(['#sun', '#sun i'], { backgroundColor: '#D98E5D', duration: 2, ease: 'none' }, 2.4);
    [0, 1, 2].forEach(i => { const t = [0, 1.15, 2.45][i]; if (i) tl.fromTo('#e' + i, { x: 1000, rotation: 5 }, { x: 0, rotation: 0, duration: .55, ease: 'expo.out' }, t); else tl.fromTo('#e0', { y: 24 }, { y: 0, duration: .45, ease: 'back.out(2)' }, 0);
      tl.to('#e' + i, { x: -1000, rotation: -5, duration: .5, ease: 'power3.in' }, t + .8); });
    [.1, 1.15, 2.45].forEach(t => { look('#peek', 5, -5, t, .25); look('#peek', -5, -5, t + .85, .35); });
    breathe('#peek', .2, 7.3); blink('#peek', .8, 2.0, 5.9, 6.9);
    // Avisos.
    tl.to('#ck', { y: -60, opacity: 0, filter: 'blur(8px)', duration: .3, ease: 'power2.in' }, 3.65).to('#sun', { opacity: 0, duration: .4 }, 3.7);
    drop('#n1', 3.95); drop('#n2', 4.5); look('#peek', 0, -7, 3.95, .2); squash('#peek', 4.0, 1.2); squash('#peek', 4.55, 1);
    tl.to('#n1', { scale: .985, y: -6, duration: .2, ease: 'power2.out', yoyo: true, repeat: 1 }, 4.95).to('#n2', { y: -10, duration: .5, ease: 'sine.inOut', yoyo: true, repeat: 1 }, 5.4).to('#n1', { y: -8, duration: .45, ease: 'sine.inOut', yoyo: true, repeat: 1 }, 6.2)
      .to(['#n1', '#n2'], { y: -9, duration: .3, ease: 'power2.out' }, 7.2).to(['#n1', '#n2'], { y: 1500, duration: .5, stagger: -.05, ease: 'power3.in' }, 7.45)
      .to('#n2', { scale: .96, duration: .1, yoyo: true, repeat: 1 }, 7.25).to('#peek', { y: 700, duration: .45, ease: 'power3.in' }, 7.45);
    phoneIn(7.7); cam(-300, 8.1, .7); cam(-560, 9.15, .8); cam(-800, 10.15, 1.1);
  },
  sfx: [['whoosh', .15, .35], ['whoosh', 1.4, .35], ['whoosh', 2.5, .35], ['notification', 4.2, .7], ['notification', 4.75, .5], ['click-soft', 7.3, .6], ['whoosh', 7.85, .5], ['click-soft', 9.05, .6], ['whoosh', 9.3, .4]],
  outro: { at: 12.85, a: 'Vos seguí', b: 'con tu día.', prop: 'anteojos', legal: 'Algunos avisos son de planes pagos. Rendimientos pasados no garantizan resultados futuros. No es asesoramiento financiero.' },
};
