import { H, LG, porty, phone, marks, teclas } from '../kit.mjs';
const A = 5.7, F = marks('noticias'), Q = marks('noticias_chat'), m0 = .35, m1 = .25;
const f = (k, d = 0) => +(A + F[k] - m0 + d).toFixed(3), B = f('fin', 1.15), g = (k, d = 0) => +(B + Q[k] - m1 + d).toFixed(3); // f: segundo del feed; g: del chat
const V = [{ clip: 'noticias', at: A, m: m0, dur: +(B + .45 - A).toFixed(2) }, { clip: 'noticias_chat', at: B - .05, m: m1, dur: +(Q.end - m1).toFixed(2) }];
const heads = [LG('La bolsa cerró mixta', 'Stocks close mixed'), LG('Qué mira el mercado hoy', 'What to watch today'), LG('Suben las tasas largas', 'Long-term yields rise'), LG('El petróleo, otra vez', 'Oil, once again'), LG('Semana de balances', 'A big earnings week'), LG('Nuevo dato de inflación', 'New inflation data'), LG('Habló el banco central', 'The central bank speaks'), LG('Récord de ventas online', 'Record online sales'), LG('Autos: cambia la demanda', 'Car demand shifts'), LG('El dólar, en foco', 'Dollar in focus'), LG('Chips: la nueva carrera', 'The new chip race'), LG('Turismo en alza', 'Travel picks up'), LG('Se viene un feriado', 'Holiday week ahead'), LG('Qué dijo el informe', 'What the report said'), LG('Energía: año clave', 'Key year for energy'), LG('Movida en los bancos', 'Banks on the move'), LG('Qué pasó en Asia', 'What moved in Asia'), LG('Alimentos: suben costos', 'Food costs climb')];
const cols = ['#C9D3D8', '#D9CFD7', '#D8D2C4', '#CFDACF', '#E3D3C6', '#D5D3CF'];
const mini = (i) => `<div class="mn"><i style="background:${cols[i % 6]}"></i><b>${heads[i % heads.length]}</b><u></u><u style="width:60%"></u></div>`;
const col = (k) => `<div id="c${k}" class="col" style="left:${k * 372}px">${Array.from({ length: 16 }, (_, i) => mini(i * 5 + k * 7)).join('')}</div>`;
const pick = (i, c, ic, t, tag) => `<div id="p${i}" class="card pk"><i style="background:${c}">${ic}</i><b>${t}</b><span>${tag}</span></div>`;
const s = 'fill="none" stroke="#FBFBFA" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"';
const chip = `<svg viewBox="0 0 64 64"><g ${s}><rect x="16" y="16" width="32" height="32" rx="6"/><rect x="26" y="26" width="12" height="12" rx="2"/><path d="M24 16V8M40 16V8M24 56V48M40 56V48M16 24H8M16 40H8M56 24H48M56 40H48"/></g></svg>`;
const code = `<svg viewBox="0 0 64 64"><g ${s}><path d="M22 18L8 32L22 46M42 18L56 32L42 46"/></g></svg>`;
const globe = `<svg viewBox="0 0 64 64"><g ${s}><circle cx="32" cy="32" r="22"/><path d="M10 32H54M32 10C20 22 20 42 32 54C44 42 44 22 32 10"/></g></svg>`;
export default {
  title: 'Noticias que te interesan', dur: 15.2, bg: '#F1EFEC', rec: V, data: { A, B, MK: Object.fromEntries(Object.keys(F).map(k => [k, f(k)])), ASK: g('ask') },
  css: `
.sc{position:absolute;inset:0;overflow:hidden}
#wall{left:-60px;top:480px;width:1200px;height:1500px;overflow:hidden}
#wi{left:0;top:-80px;width:1130px;height:1700px;transform-origin:50% 40%}
.col{position:absolute;top:-900px;width:348px}
.mn{height:252px;margin-bottom:24px;background:#fff;border-radius:28px;border:2px solid #E6E4E0;padding:20px;overflow:hidden}
.mn i{display:block;height:92px;border-radius:16px} .mn b{display:block;font-size:28px;letter-spacing:-.7px;margin:14px 0 14px;white-space:nowrap} .mn u{display:block;height:12px;border-radius:6px;background:#ECEAE7;margin-bottom:10px}
.pk{left:70px;width:900px;height:232px;border:4px solid #D98E5D;z-index:12} .pk i{position:absolute;left:24px;top:24px;width:176px;height:176px;border-radius:26px;padding:38px}
.pk b{position:absolute;left:228px;top:28px;width:630px;font-size:39px;line-height:1.18;letter-spacing:-1.1px} .pk span{position:absolute;left:228px;bottom:26px;font-size:30px;font-weight:600;color:#A95F33;background:#FBEFE6;border-radius:16px;padding:7px 18px}
#p0{top:510px}#p1{top:768px}#p2{top:1026px}
`,
  html: `${H('k1', LG('Demasiadas noticias.', 'So much market news.'), LG('¿Cuáles te importan?', 'What matters to you?'))}${H('k2', LG('Porty trae las noticias', 'Porty brings you the news'), LG('que te interesan.', 'you care about.'))}${H('k3', LG('Lee cada nota', 'It reads each story'), LG('y te la resume.', 'and sums it up.'))}${H('k4', LG('El mercado, tus temas', 'The market, your topics'), LG('y videos.', 'and videos.'))}${H('k5', LG('¿Cómo te afecta?', 'Does it affect you?'), LG('Preguntale.', 'Just ask.'))}
<div id="wall" class="a" data-layout-ignore><div id="wi" class="a">${col(0)}${col(1)}${col(2)}</div></div>
${pick(0, '#6F8F74', globe, LG('Qué cambió en el S&P 500, el índice que sigue VOO', 'What changed in the S&P 500, the index VOO tracks'), LG('Es el 30% de tu cartera', `It's 30% of your portfolio`))}
${pick(1, '#8B6F86', code, LG('Microsoft suma más funciones de IA a sus programas', 'Microsoft adds more AI features to its software'), LG('Es el 18% de tu cartera', `It's 18% of your portfolio`))}
${pick(2, '#5E7F8C', chip, LG('NVIDIA presentó un chip nuevo para inteligencia artificial', 'NVIDIA unveils a new chip for artificial intelligence'), LG('Es el 12% de tu cartera', `It's 12% of your portfolio`))}
${porty('peek', 'left:300px;top:1400px;width:480px;height:480px;z-index:16')}
${phone(V[0], '#F1EFEC').replace(/<video[\s\S]*?<\/video>/, V.map((r, i) => `<div class="sc" id="v${i}"><video id="rec${i}" class="clip" src="assets/rec/${r.clip}.mp4" muted playsinline data-start="${r.at}" data-duration="${r.dur}" data-media-start="${r.m}" data-track-index="${2 + i}"></video></div>`).join(''))}`,
  js: (tl) => {
    gsap.set('#wi', { rotation: -7, scale: 1.16 }); gsap.set(['#p0', '#p1', '#p2'], { opacity: 0 });
    T('k1', 0, 2.75); T('k2', 3.0, A - .1); T('k3', A + .2, MK.video - .5); T('k4', MK.video - .25, B - .1); T('k5', B + .1, OUT.at);
    // La pared pasa cada vez más rápido y frena de golpe cuando llega Porty.
    [[0, -620, 700], [1, 200, -820], [2, -520, 760]].forEach(([k, a, b]) => tl.fromTo('#c' + k, { y: a }, { y: b, duration: 3.0, ease: 'power2.inOut' }, 0).to('#c' + k, { y: b + (b > a ? 40 : -40), duration: 3.4, ease: 'none' }, 3.0));
    tl.fromTo('#peek', { y: 560 }, { y: 0, duration: .7, ease: 'back.out(1.5)' }, 1.5); look('#peek', -5, -5, 1.9, .2); look('#peek', 5, -5, 2.2, .2); look('#peek', -4, -5, 2.5, .2); look('#peek', 0, -5, 3.0);
    blink('#peek', 2.8, 4.5); breathe('#peek', 2.4, 5.2);
    tl.to('#wall', { opacity: .16, duration: .4, ease: 'power2.inOut' }, 2.9);
    // Tres notas saltan de la pared y se ordenan.
    [[0, -260, 420, -13], [1, 300, -60, 11], [2, -120, 180, -9]].forEach(([i, x, y, r]) => {
      tl.fromTo('#p' + i, { x, y, rotation: r, scale: .38, opacity: 0 }, { opacity: 1, scale: .52, duration: .22, ease: 'back.out(2)' }, 2.95 + i * .14)
        .to('#p' + i, { x: 0, y: 0, rotation: 0, scale: 1, duration: .7, ease: 'expo.out' }, 3.5 + i * .16)
        .fromTo('#p' + i + ' span', { opacity: 0, scale: .7, transformOrigin: '0% 50%' }, { opacity: 1, scale: 1, duration: .35, ease: 'back.out(2)' }, 3.72 + i * .13); });
    look('#peek', -3, -5, 4.2);  squash('#peek', 3.5, .8);
    // Las notas y Porty bajan; sube la app de verdad.
    tl.to(['#p2', '#p1', '#p0'], { y: 1500, rotation: 5, duration: .5, stagger: .06, ease: 'power3.in' }, A - .35)
      .to('#peek', { y: 700, duration: .45, ease: 'power3.in' }, A - .2).to('#wall', { opacity: 0, duration: .3 }, A - .25);
    phoneIn(A); tl.fromTo('#ph', { rotation: -.7 }, { rotation: .7, duration: 3, ease: 'none', yoyo: true, repeat: Math.ceil((OUT.at - A) / 3) }, A); cam(-200, MK.h3 - .7, .7); cam(-430, MK.mercado - .6, .6); cam(-300, MK.video2 - .6, .6); cam(-430, MK.fin - .5, .6);
    // La toma del chat entra de costado.
    tl.fromTo('#v1', { x: 820 }, { x: 0, duration: .45, ease: 'power3.inOut' }, B).to('#v0', { x: -820, duration: .45, ease: 'power3.inOut' }, B); cam(-420, B, .45); zoom(-220, ASK - .35, 1.1, .6);
  },
  sfx: [['diarios', .35], ['diarios', 1.3, 2], ['aire', 1.6], ['pop', 1.8], ...[3.0, 3.14, 3.28].map(x => ['papel', x]), ['aire', 3.6, -2], ...[3.82, 3.98, 4.14].map((x, i) => ['nota', x, -1, [0, 2, 4][i]]), ['libro', 4.0, -4], ['desliza', A - .25, 2], ['hoja', A + .15, 3], ['aire', A + .1, -2],
    ...['h3', 'h2', 'h1', 'video', 'mercado', 'tema', 'video2', 'fin'].map(k => ['desliza', f(k, -.3)]), ...['h3', 'h2', 'h1'].flatMap(k => [['responde', f(k + '_resumen', .05), -1], ...teclas(f(k + '_resumen', .15), 6, .14, 'letra')]), ['tick', f('video')], ['pop', f('mercado', .1), -3], ['pop', f('tema', .1), -3], ['tick', f('video2')], ['nota', f('fin', .1), 0, 2], ['nota', f('fin', .2), 0, 4],
    ['aire', +(B + .2).toFixed(3)], ['toque', g('ask', .18)], ['enviar', g('ask', .3)], ['responde', g('answer', .05)], ...teclas(g('answer', .2), 16, .21, 'letra'), ['tarjeta', g('answered', -.1)], ...[0, 1, 2, 3, 4].map(i => ['tick', g('answered', .15 + i * .11), 1])],
  outro: { at: g('end', -.85), a: LG('Listo.', 'Done.'), b: LG('Ya estás al día.', `You're all caught up.`), prop: 'diario' },
};
