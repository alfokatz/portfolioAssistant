import { H, porty, phone } from '../kit.mjs';
const heads = ['La bolsa cerró mixta', 'Qué mira el mercado hoy', 'Suben las tasas largas', 'El petróleo, otra vez', 'Semana de balances', 'Nuevo dato de inflación', 'Habló el banco central', 'Récord de ventas online', 'Autos: cambia la demanda', 'El dólar, en foco', 'Chips: la nueva carrera', 'Turismo en alza', 'Se viene un feriado', 'Qué dijo el informe', 'Energía: año clave', 'Movida en los bancos', 'Qué pasó en Asia', 'Alimentos: suben costos'];
const cols = ['#C9D3D8', '#D9CFD7', '#D8D2C4', '#CFDACF', '#E3D3C6', '#D5D3CF'];
const mini = (i) => `<div class="mn"><i style="background:${cols[i % 6]}"></i><b>${heads[i % heads.length]}</b><u></u><u style="width:60%"></u></div>`;
const col = (k) => `<div id="c${k}" class="col" style="left:${k * 372}px">${Array.from({ length: 16 }, (_, i) => mini(i * 5 + k * 7)).join('')}</div>`;
const pick = (i, c, ic, t, tag) => `<div id="p${i}" class="card pk"><i style="background:${c}">${ic}</i><b>${t}</b><span>${tag}</span></div>`;
const s = 'fill="none" stroke="#FBFBFA" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"';
const chip = `<svg viewBox="0 0 64 64"><g ${s}><rect x="16" y="16" width="32" height="32" rx="6"/><rect x="26" y="26" width="12" height="12" rx="2"/><path d="M24 16V8M40 16V8M24 56V48M40 56V48M16 24H8M16 40H8M56 24H48M56 40H48"/></g></svg>`;
const code = `<svg viewBox="0 0 64 64"><g ${s}><path d="M22 18L8 32L22 46M42 18L56 32L42 46"/></g></svg>`;
const globe = `<svg viewBox="0 0 64 64"><g ${s}><circle cx="32" cy="32" r="22"/><path d="M10 32H54M32 10C20 22 20 42 32 54C44 42 44 22 32 10"/></g></svg>`;
export default {
  title: 'Noticias de lo tuyo', dur: 15.2, bg: '#F1EFEC', rec: { clip: 'noticias', at: 5.95, dur: 6.9 },
  css: `
#wall{left:-60px;top:480px;width:1200px;height:1500px;overflow:hidden}
#wi{left:0;top:-80px;width:1130px;height:1700px;transform-origin:50% 40%}
.col{position:absolute;top:-900px;width:348px}
.mn{height:252px;margin-bottom:24px;background:#fff;border-radius:28px;border:2px solid #E6E4E0;padding:20px;overflow:hidden}
.mn i{display:block;height:92px;border-radius:16px} .mn b{display:block;font-size:28px;letter-spacing:-.7px;margin:14px 0 14px;white-space:nowrap} .mn u{display:block;height:12px;border-radius:6px;background:#ECEAE7;margin-bottom:10px}
.pk{left:70px;width:900px;height:232px;border:4px solid #D98E5D;z-index:12} .pk i{position:absolute;left:24px;top:24px;width:176px;height:176px;border-radius:26px;padding:38px}
.pk b{position:absolute;left:228px;top:28px;width:630px;font-size:39px;line-height:1.18;letter-spacing:-1.1px} .pk span{position:absolute;left:228px;bottom:26px;font-size:30px;font-weight:600;color:#A95F33;background:#FBEFE6;border-radius:16px;padding:7px 18px}
#p0{top:510px}#p1{top:768px}#p2{top:1026px}
`,
  html: `${H('k1', 'Demasiadas noticias.', '¿Cuáles son tuyas?')}${H('k2', 'Porty te trae', 'las de lo tuyo.')}${H('k3', 'Y te cuenta', 'de qué se trata.')}
<div id="wall" class="a" data-layout-ignore><div id="wi" class="a">${col(0)}${col(1)}${col(2)}</div></div>
${pick(0, '#6F8F74', globe, 'Qué cambió en el índice que sigue el fondo', 'Es el 30% de tu cartera')}
${pick(1, '#8B6F86', code, 'La empresa de software publicó sus resultados', 'Es el 18% de tu cartera')}
${pick(2, '#5E7F8C', chip, 'Una empresa de chips presentó un producto nuevo', 'Es el 12% de tu cartera')}
${porty('peek', 'left:300px;top:1400px;width:480px;height:480px;z-index:16')}
${phone({ clip: 'noticias', at: 5.95, dur: 6.9 }, '#F1EFEC')}`,
  js: (tl) => {
    gsap.set('#wi', { rotation: -7, scale: 1.16 }); gsap.set(['#p0', '#p1', '#p2'], { opacity: 0 });
    T('k1', 0, 2.75); T('k2', 3.0, 5.85); T('k3', 6.15, 11.9);
    // La pared pasa cada vez más rápido y frena de golpe cuando llega Porty.
    [[0, -620, 700], [1, 200, -820], [2, -520, 760]].forEach(([k, a, b]) => tl.fromTo('#c' + k, { y: a }, { y: b, duration: 3.0, ease: 'power2.inOut' }, 0).to('#c' + k, { y: b + (b > a ? 40 : -40), duration: 3.4, ease: 'none' }, 3.0));
    tl.fromTo('#peek', { y: 560 }, { y: 0, duration: .7, ease: 'back.out(1.5)' }, 1.5); look('#peek', -5, -5, 1.9, .2); look('#peek', 5, -5, 2.2, .2); look('#peek', -4, -5, 2.5, .2); look('#peek', 0, -5, 3.0);
    blink('#peek', 2.8, 4.9); breathe('#peek', 2.4, 5.6);
    tl.to('#wall', { opacity: .16, duration: .4, ease: 'power2.inOut' }, 2.9);
    // Tres notas saltan de la pared y se ordenan.
    [[0, -260, 420, -13], [1, 300, -60, 11], [2, -120, 180, -9]].forEach(([i, x, y, r]) => {
      tl.fromTo('#p' + i, { x, y, rotation: r, scale: .38, opacity: 0 }, { opacity: 1, scale: .52, duration: .22, ease: 'back.out(2)' }, 2.95 + i * .14)
        .to('#p' + i, { x: 0, y: 0, rotation: 0, scale: 1, duration: .7, ease: 'expo.out' }, 3.5 + i * .16)
        .fromTo('#p' + i + ' span', { opacity: 0, scale: .7, transformOrigin: '0% 50%' }, { opacity: 1, scale: 1, duration: .35, ease: 'back.out(2)' }, 3.72 + i * .13); });
    look('#peek', -3, -5, 4.2); look('#peek', 4, -4, 5.0); squash('#peek', 3.5, .8);
    // Las notas y Porty bajan; sube la app de verdad.
    tl.to(['#p2', '#p1', '#p0'], { y: 1500, rotation: 5, duration: .5, stagger: .06, ease: 'power3.in' }, 5.6)
      .to('#peek', { y: 700, duration: .45, ease: 'power3.in' }, 5.75).to('#wall', { opacity: 0, duration: .3 }, 5.7);
    phoneIn(5.95); cam(-250, 7.55, .9);
  },
  sfx: [['whoosh', .5, .35], ['whoosh', 1.4, .45], ['pop', 1.75, .5], ['click-soft', 3.0, .5], ['click-soft', 3.14, .5], ['click-soft', 3.28, .5], ['whoosh', 3.7, .5], ['pop', 3.82, .35], ['pop', 3.95, .35], ['pop', 4.08, .35], ['whoosh', 6.1, .55], ['whoosh', 7.45, .4], ['whoosh', 10.25, .4]],
  outro: { at: 11.9, a: 'Listo.', b: 'Ya estás al día.', prop: 'diario', legal: 'Las noticias de tu cartera son de Premium. No es asesoramiento financiero.' },
};
