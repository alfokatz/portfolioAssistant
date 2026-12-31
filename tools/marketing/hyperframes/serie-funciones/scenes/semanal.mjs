import { H, LG, porty, phone, chatTake, chatSfx, sube } from '../kit.mjs';
const BG = '#E9B592', C = chatTake('semanal', 3.95, .4), rec = C.rec, D = [LG('LUN', 'MON'), LG('MAR', 'TUE'), LG('MIÉ', 'WED'), LG('JUE', 'THU'), LG('VIE', 'FRI'), LG('SÁB', 'SAT')];
const pts = [[0, 210], [80, 150], [160, 190], [240, 110], [330, 70]];
export default {
  title: 'Informe semanal', dur: 14.5, bg: BG, rec, data: { ASK: C.t('ask'), DONE: C.t('answered') },
  css: `
#k2 em,#k1 em{color:#211711}
#cal{left:240px;top:560px;width:600px;height:680px;perspective:1800px;z-index:4}
#bk{inset:0;border-radius:56px;background:#C9804F} .pg{position:absolute;left:0;top:0;width:600px;height:660px;border-radius:56px;background:#FBFBFA;overflow:hidden;transform-origin:50% 0%;box-shadow:0 14px 30px rgba(80,40,15,.18);backface-visibility:hidden}
.pg i{position:absolute;left:0;right:0;top:0;height:150px;background:#2F3437} .pg b{position:absolute;left:0;right:0;top:32px;text-align:center;color:#FBFBFA;font-size:66px;letter-spacing:2px;line-height:86px} .pg u{position:absolute;left:0;right:0;top:190px;text-align:center;text-decoration:none;font-size:300px;font-weight:700;letter-spacing:-16px;line-height:1.1}
.rg{position:absolute;top:-34px;width:26px;height:84px;border-radius:13px;background:#8A5230;z-index:20}
`,
  html: `${H('k1', LG('¿Cómo te fue', 'How did your'), LG('esta semana?', 'week go?'), 'ink')}${H('k2', LG('Los sábados, Porty', 'On Saturdays, Porty'), LG('te la resume.', 'sums it up.'), 'ink')}${H('k3', LG('Y si preferís,', 'Or get it'), LG('te la cuenta en el chat.', 'in the chat.'), 'ink')}
<div id="cal" class="a" data-layout-ignore><div id="bk" class="a"></div>${D.map((d, i) => `<div id="g${i}" class="pg" style="z-index:${10 - i}"><i></i><b>${d}</b><u>${14 + i}</u></div>`).join('')}<div class="rg" style="left:140px"></div><div class="rg" style="left:434px"></div></div>
${porty('peek', 'left:300px;top:1330px;width:480px;height:480px;z-index:9')}
${phone(rec, BG)}`,
  js: (tl) => {
    T('k1', 0, 2.0); T('k2', 2.3, ASK - .1); T('k3', ASK + .1, OUT.at);
    tl.fromTo('#cal', { y: 46, rotation: -3 }, { y: 0, rotation: 0, duration: .5, ease: 'back.out(2)' }, 0).fromTo('#peek', { y: 80 }, { y: 0, duration: .6, ease: 'back.out(1.6)' }, 0);
    // Las hojas pasan cada vez más rápido y frenan en sábado.
    [.35, .85, 1.25, 1.6, 1.95].forEach((t, i) => { const d = .46 - i * .03;
      tl.to('#g' + i, { rotationX: 95, y: -30, duration: d, ease: 'power2.in' }, t).set('#g' + i, { opacity: 0 }, t + d);
      tl.fromTo('#g' + (i + 1), { scale: .965, y: 14 }, { scale: 1, y: 0, duration: .32, ease: 'power2.out' }, t + d * .5); look('#peek', i % 2 ? 4 : -4, -6, t, .2); });
    tl.to('#cal', { scale: 1.06, duration: .16, ease: 'power2.out', yoyo: true, repeat: 1 }, 2.36).to('#cal', { rotation: 2.5, duration: .35, ease: 'sine.inOut' }, 2.7).to('#cal', { rotation: -1.5, duration: .45, ease: 'sine.inOut' }, 3.05);
    look('#peek', 0, -7, 2.36, .15); squash('#peek', 2.36, 1.3); blink('#peek', .9, 3.0); breathe('#peek', .6, 2.3); breathe('#peek', 2.9, 3.6);
    tl.to('#cal', { y: 1500, rotation: 6, duration: .55, ease: 'power3.in' }, 3.5).to('#peek', { y: 700, duration: .45, ease: 'power3.in' }, 3.5);
    phoneIn(3.95); cam(-150, 4.9, .7); cam(0, ASK - .5, .6); zoom(-590, ASK + .75); zoom(-660, DONE - .1);
  },
  sfx: [['libro', .1], ...[.72, 1.2, 1.56, 1.88, 2.2].map((x, i) => ['papel', x, i * .5]), ...[.72, 1.2, 1.56, 1.88, 2.2].map((x, i) => ['nota', x + .08, -5, i]), ['golpe', 2.42, -2], ['nota', 2.42, 1, 5], ['nota', 2.5, 0, 7], ['aire', 3.65, -1], ['hoja', 4.1, 3], ...sube(4.4, 5), ['desliza', 5.2], ['desliza', 5.95], ['pop', 6.2, -3], ['desliza', C.t('ask', -.4)],
    ...chatSfx(C), ['tarjeta', C.t('answered', -.15)], ['nota', C.t('answered', .15), 0, 4], ['nota', C.t('answered', .3), -1, 1]],
  outro: { at: +(C.out + .55).toFixed(2), a: LG('Tu semana,', 'Your week,'), b: LG('en un informe.', 'in one report.'), prop: 'taza' },
};
