import { H, LG, EN, porty, notif, phone, chatTake, chatSfx, sube } from '../kit.mjs';
const BG = '#F3E6DB', C = chatTake('proactivo', 7.7), rec = C.rec;
const ic = (d) => `<svg viewBox="0 0 48 48"><path d="${d}" fill="none" stroke="#2F3437" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
const ev = (i, h, t, d) => `<div id="e${i}" class="card ev"><i>${ic(d)}</i><b>${t}</b><span>${h}</span></div>`;
export default {
  title: 'Porty proactivo', dur: 15.2, bg: BG, rec, data: { ASK: C.t('ask'), H12: EN },
  css: `
#scene .h em{color:#A95F33}
#sun{left:420px;top:560px;width:240px;height:240px;border-radius:50%;background:#E9B872;z-index:2} #sun i{position:absolute;inset:-46px;border-radius:50%;background:#E9B872;opacity:.25}
#ck{left:0;right:0;top:660px;text-align:center;font-size:250px;font-weight:700;letter-spacing:-14px;line-height:1.1;z-index:4;font-feature-settings:"tnum"}
.ev{left:240px;top:1010px;width:600px;height:150px;z-index:6} .ev i{position:absolute;left:28px;top:27px;width:96px;height:96px;border-radius:28px;background:#F6EDE6;padding:20px} .ev b{position:absolute;left:150px;top:28px;font-size:42px;letter-spacing:-1.2px} .ev span{position:absolute;left:150px;top:84px;font-size:31px;color:#5F5E5B;font-weight:600}
`,
  html: `${H('k1', LG('No hace falta que mires', 'No need to check'), LG('la app todo el día.', 'the app all day.'))}${H('k2', LG('Si pasa algo con lo tuyo,', 'If something comes up,'), LG('Porty te avisa.', 'Porty tells you.'))}${H('k3', LG('Entrás y está', 'Open it and'), LG('todo en un lugar.', `it's all there.`))}${H('k4', LG('Tocás y lo charlás', 'Tap to talk it over'), LG('con Porty.', 'with Porty.'))}
<div id="sun" class="a"><i></i></div><div id="ck" class="a"><span id="hh">${LG('09:00', '9:00')}</span></div>
${ev(0, LG('9:00', '9:00 AM'), LG('Reunión', 'Meeting'), 'M8 14H40V36H8ZM8 22H40M17 8V16M31 8V16')}${ev(1, LG('13:00', '1:00 PM'), LG('Almuerzo', 'Lunch'), 'M14 8V20A5 5 0 0 0 24 20V8M19 8V40M34 40V8Q27 14 28 26H34')}${ev(2, LG('17:00', '5:00 PM'), LG('Gimnasio', 'Gym'), 'M14 14V34M8 19V29M34 14V34M40 19V29M14 24H34')}
${notif('n1', 520, LG('Te toca tu aporte del mes', `It's deposit day`), LG('Tocá para armarlo con Porty.', 'Tap to plan it with Porty.'))}${notif('n2', 724, LG('Porty te marca 3 cosas hoy', 'Porty flagged 3 things today'), LG('VOO pesa 30% (tu objetivo: 25%). Y 2 cosas más. Tocá para verlo.', 'VOO is at 30% (your target: 25%). Plus 2 more. Tap to see them.'))}
${porty('peek', 'left:270px;top:1330px;width:540px;height:540px;z-index:9')}
${phone(rec, BG, LG('18:30', '6:30'))}`,
  js: (tl) => {
    T('k1', 0, 3.45); T('k2', 3.75, 7.6); T('k3', 7.9, ASK - .1); T('k4', ASK + .1, OUT.at);
    // El reloj corre de 9:00 a 18:30 y el sol cruza por detrás; los planes del día pasan de largo.
    const c = { m: 540 }; tl.to(c, { m: 1110, duration: 3.5, ease: 'none', onUpdate: () => { const m = Math.round(c.m / 5) * 5; q('#hh').textContent = (H12 ? String((Math.floor(m / 60) + 11) % 12 + 1) : String(Math.floor(m / 60)).padStart(2, '0')) + ':' + String(m % 60).padStart(2, '0'); } }, 0);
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
    phoneIn(7.7); cam(-300, 8.05, .6); cam(-560, 8.85, .7); cam(-820, 9.7, .8); zoom(-590, ASK - .45, 1.1, .7);
  },
  sfx: [...Array.from({ length: 13 }, (_, i) => ['tick', .1 + i * .26, i % 2 ? -4 : -1]), ['aire', .15, -4], ['desliza', .95, 1], ['aire', 1.3, -2], ['desliza', 2.05, 1], ['aire', 2.6, -2], ['desliza', 3.35, 1], ['aviso', 4.2], ['aviso', 4.75, -4], ['pop', 4.05, -3], ['pop', 4.6, -3],
    ['toque', 7.3], ['aire', 7.55, -1], ['hoja', 7.85, 3], ['desliza', 8.3], ['toque', 8.85], ['hoja', 9.05], ['desliza', 9.4], ...[9.9, 10.05, 10.2].map((x, i) => ['nota', x, -4, [0, 2, 4][i]]), ...chatSfx(C), ['tarjeta', C.t('answered', -.15)], ...sube(C.t('card', .7), 4)],
  outro: { at: C.out, a: LG('Vos seguí', 'Enjoy'), b: LG('con tu día.', 'your day.'), prop: 'anteojos' },
};
