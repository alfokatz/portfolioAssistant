import { H, LG, porty, notif, phone, chatTake, chatSfx, sube } from '../kit.mjs';
const BG = '#F6DDC6', C = chatTake('brief', 5.35), rec = C.rec;
export default {
  title: 'Brief diario', dur: 13.9, bg: BG, rec, data: { ASK: C.t('ask') },
  css: `
#k1 em{font-size:80px;letter-spacing:-3px} #k1 em,#k2 em,#k3 em,#k4 em{color:#A95F33}
#rays{left:540px;top:1010px;width:0;height:0;z-index:2} #rays i{position:absolute;left:-23px;top:-520px;width:46px;height:170px;border-radius:23px;background:#EDB98F;transform-origin:23px 520px}
#sol{left:270px;top:740px;width:540px;height:540px;z-index:4} #sea{left:0;right:0;top:1240px;height:700px;background:#EBC3A2;z-index:6} #sea i{position:absolute;left:0;right:0;top:0;height:8px;background:#D98E5D;opacity:.5}
.wv{position:absolute;height:14px;border-radius:7px;background:#F6DDC6;opacity:.8}
#nb .ic{background:#F6E4D7}
`,
  html: `${H('k1', LG('Buen día.', 'Good morning.'), LG('¿Qué pasó con lo tuyo?', `How’s your portfolio?`))}${H('k2', LG('Cada mañana,', 'Every morning,'), LG('tu brief está listo.', 'your brief is ready.'))}${H('k3', LG('Qué se movió', 'What moved'), LG('y por qué.', 'and why.'))}${H('k4', LG('¿Y a vos te cambia algo?', 'Does it affect you?'), LG('Preguntale.', 'Just ask.'))}
<div id="rays" class="a">${Array.from({ length: 16 }, (_, i) => `<i id="y${i}"></i>`).join('')}</div>
${porty('sol', '')}
<div id="sea" class="a"><i></i>${[[180, 60, 300], [560, 60, 200], [330, 130, 420], [90, 210, 260], [640, 200, 300], [360, 290, 300], [120, 370, 380], [650, 360, 240], [300, 450, 420]].map(([x, y, w], i) => `<div id="w${i}" class="wv" style="left:${x}px;top:${y}px;width:${w}px"></div>`).join('')}</div>
${notif('nb', 1130, LG('Tu brief de hoy está listo', 'Your brief is ready'), LG('Hay 3 noticias de tu cartera.', '3 stories about your portfolio.'))}
${phone(rec, BG, '8:05')}`,
  js: (tl) => {
    T('k1', 0, 2.55); T('k2', 2.85, 5.2); T('k3', 5.55, ASK + .1); T('k4', ASK + .35, OUT.at);
    // Porty sale como el sol.
    tl.fromTo('#sol', { y: 330 }, { y: 0, duration: 2.2, ease: 'power2.out' }, 0).fromTo('#rays', { y: 330, scale: .7, rotation: -8 }, { y: 0, scale: 1, duration: 2.2, ease: 'power2.out' }, 0).to('#rays', { rotation: 34, duration: 5.4, ease: 'none' }, 0);
    for (let i = 0; i < 16; i++) { gsap.set('#y' + i, { rotation: i * 22.5 }); tl.fromTo('#y' + i, { scaleY: .7 }, { scaleY: i % 2 ? 1.12 : .9, duration: .5, ease: 'sine.inOut', yoyo: true, repeat: 9 }, i % 2 * .25); }
    for (let i = 0; i < 9; i++) tl.fromTo('#w' + i, { x: i % 2 ? 50 : -50 }, { x: i % 2 ? -50 : 50, duration: 1.8, ease: 'sine.inOut', yoyo: true, repeat: 2 }, 0);
    tl.set('#sol .e', { attr: { ry: .6 } }, 0).to('#sol .e', { attr: { ry: 3.6 }, duration: .25, ease: 'back.out(2)' }, .75); blink('#sol', 1.5, 3.9); look('#sol', 4, -3, 1.3); look('#sol', -3, -3, 2.0); breathe('#sol', 2.2, 5);
    tl.fromTo('#nb', { y: 700, opacity: 0, scale: .94 }, { y: 0, opacity: 1, scale: 1, duration: .65, ease: 'back.out(1.25)' }, 3.0).to('#nb', { y: -10, duration: .4, ease: 'sine.inOut', yoyo: true, repeat: 1 }, 3.75).to('#nb', { scale: .96, duration: .1, yoyo: true, repeat: 1 }, 4.75);
    look('#sol', 0, 1, 3.05, .25); squash('#sol', 3.2, 1); look('#sol', 0, 0, 4.2);
    tl.to(['#sol', '#rays', '#sea', '#nb'], { y: 1500, duration: .55, ease: 'power3.in' }, 5.0);
    phoneIn(5.35); cam(-340, 5.7, .6); cam(-740, 6.55, .8); zoom(-190, ASK - .35, 1.1, .6);
  },
  sfx: [['aire', .2, -3], ['nota', .1, -3, 0], ['nota', .4, -3, 2], ['nota', .7, -2, 4], ['brillo', .9], ['pop', 1.5, -5], ['aviso', 3.25], ['tarjeta', 3.35, -3], ['toque', 4.8], ['aire', 5.05, -2], ['hoja', 5.5, 3],
    ['desliza', 5.95], ['toque', 6.5], ['hoja', 6.7], ['desliza', 6.95], ['tick', 7.3], ['tick', 7.45], ['tick', 7.6], ...chatSfx(C), ['tarjeta', C.t('answered', -.15)], ...sube(C.t('answered', .15), 5)],
  outro: { at: C.out, a: LG('Lo tuyo,', 'Your portfolio,'), b: LG('cada mañana.', 'every morning.'), prop: 'taza' },
};
