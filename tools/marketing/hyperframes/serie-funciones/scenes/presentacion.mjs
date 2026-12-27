import { H, porty, phone, marks, teclas, sube } from '../kit.mjs';
// Presentación para quien no conoce Porty: quién es, para qué sirve, cómo se usa (3 pasos), todo lo que hace y qué ganás.
const BG = '#F3E6DB', A = 7.2, G = .4, CH = marks('semanal'), m0 = +(CH.ask - .55).toFixed(3);
// Tomas reales seguidas: [toma, desde qué segundo, cuánto se ve, título, línea de acento]. Las 3 primeras son los pasos; el resto, las funciones.
const W = [['brief', 0, 2.9, 'Tus inversiones,', 'en un solo lugar.'], ['etoro', .3, 3.1, 'Traés tu cartera', 'como prefieras.'], ['semanal', m0, +(CH.end - m0 - .5).toFixed(2), 'Preguntás', 'lo que quieras.'],
  ['diagnostico', .3, 2.4, 'Mira adentro', 'de tus fondos.'], ['noticias', 4.5, 2.4, 'Las noticias', 'que te interesan.'], ['metas', .2, 2.5, 'Tus metas,', 'mes a mes.'], ['plan', 0, 2.0, 'Tu plan,', 'y si te corriste.'], ['alertas', 5.7, 2.5, 'Alertas al precio', 'que vos elijas.'], ['brief', .9, 2.35, 'Cada mañana,', 'qué se movió.'], ['semanal', 0, 2.5, 'Cada sábado,', 'cómo te fue.']];
let t = A; const R = W.map(([clip, m, d, a, b]) => { const r = { clip, m, a, b, at: +t.toFixed(2), dur: d }; t += d; return r; }), V = +t.toFixed(2), END = +(V + 4.4).toFixed(2);
const F = R.slice(3), ANS = +(R[2].at + CH.answer - m0).toFixed(2), CARD = +(R[2].at + CH.answered - m0).toFixed(2);
const s = 'fill="none" stroke="currentColor" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"';
const IC = ['<circle cx="28" cy="28" r="15"/><path d="M39 39L52 52"/>', '<path d="M12 14H44V50H16A4 4 0 0 1 12 46ZM44 24H52V46A4 4 0 0 1 44 46M20 24H36M20 33H36M20 41H30"/>', '<path d="M18 54V11L48 20L18 30"/>', '<path d="M15 52V30M32 52V12M49 52V38"/>', '<path d="M32 11C22 11 18 18 18 27V37L13 45H51L46 37V27C46 18 42 11 32 11ZM27 52H37"/>', '<circle cx="32" cy="32" r="10"/><path d="M32 9V14M32 50V55M9 32H14M50 32H55M16 16L19 19M45 45L48 48M48 16L45 19M19 45L16 48"/>', '<path d="M12 16H52V52H12ZM12 27H52M22 10V20M42 10V20"/>'];
const up = 'M6 74C40 70 50 40 80 46S130 60 160 28S210 20 234 8', dn = 'M6 12C40 10 56 40 84 32S130 44 160 62S210 60 234 76';
// El lío del principio: pedacitos sueltos de apps, gráficos y titulares.
const LIO = [[70, 520, -9, `<svg viewBox="0 0 240 84"><path d="${dn}" stroke="#A8433E"/></svg><b style="color:#A8433E">−2.4%</b>`], [560, 480, 7, '<i></i><i></i><i class="s"></i><u>Qué mira el mercado hoy</u>'], [330, 720, -4, '<b class="q">¿?</b>'], [640, 790, 10, `<svg viewBox="0 0 240 84"><path d="${up}" stroke="#4F7355"/></svg><b style="color:#4F7355">+1.1%</b>`], [60, 860, 6, '<i></i><i class="s"></i><u>Habló el banco central</u>'], [380, 1000, 5, '<u class="big">App 1</u><i></i><i class="s"></i>'], [700, 1100, -7, '<u class="big">App 2</u><i></i><i class="s"></i>'], [70, 1160, -6, '<u class="big">Excel</u><i></i><i></i>']];
const DUDAS = [['¿Cómo viene mi cartera?', 90, 520], ['¿Por qué bajó hoy?', 470, 650], ['¿Qué es un ETF?', 120, 780]];
const GANAS = ['Todo junto y ordenado', 'Explicado con palabras claras', 'Sin vivir mirando la app'];
export default {
  title: 'Qué es Porty', bg: BG, rec: R, data: { R, V, ANS, CARD },
  css: `
#scene .h em{color:#A95F33}
.sc{position:absolute;inset:0;overflow:hidden} .sc video{position:absolute;left:0;top:0;width:820px;height:1784px}
#phw{top:560px} #phm{height:556px}
.lio{position:absolute;left:0;top:0;width:330px;min-height:180px;padding:26px 28px;background:#fff;border:2px solid #E8E1D9;border-radius:34px;box-shadow:0 18px 44px rgba(70,50,35,.12);z-index:5}
.lio svg{display:block;width:100%;height:92px} .lio path{fill:none;stroke-width:7;stroke-linecap:round} .lio b{display:block;font-size:44px;letter-spacing:-1.4px;margin-top:4px} .lio .q{font-size:110px;line-height:130px;text-align:center;color:#C27443;margin:0}
.lio i{display:block;height:14px;border-radius:7px;background:#ECE6DF;margin:12px 0} .lio .s{width:60%} .lio u{display:block;text-decoration:none;font-size:30px;font-weight:600;line-height:1.2;letter-spacing:-.6px;margin-top:12px} .lio .big{font-size:44px;font-weight:700;margin:0 0 16px}
.dd{position:absolute;padding:24px 34px;background:#2F3437;color:#fff;font-size:42px;font-weight:600;letter-spacing:-1.1px;border-radius:40px 40px 40px 10px;white-space:nowrap;z-index:12}
.st{position:absolute;top:446px;height:84px;border-radius:42px;background:#fff;border:2px solid #E8DACD;z-index:31;font-size:32px;font-weight:700;letter-spacing:-.7px;line-height:80px;white-space:nowrap;width:284px;text-align:center;color:#5F5E5B} .st i{position:absolute;inset:-2px;border-radius:42px;background:#2F3437;opacity:0} .st span{position:relative}
.fx{position:absolute;top:444px;width:94px;height:94px;z-index:31} .fx i{position:absolute;inset:0;border-radius:28px;background:#fff;border:2px solid #E8DACD} .fx .o{background:#D98E5D;border-color:#D98E5D;opacity:0} .fx svg{position:absolute;left:19px;top:19px;width:56px;height:56px} .fx .w{color:#fff;opacity:0}
.ga{position:absolute;left:60px;width:870px;height:150px;background:#fff;border:2px solid #ECE3DA;border-radius:44px;box-shadow:0 18px 44px rgba(70,50,35,.10);font-size:46px;font-weight:700;letter-spacing:-1.5px;line-height:146px;padding-left:158px;z-index:12;white-space:nowrap} .ga svg{position:absolute;left:36px;top:33px;width:80px;height:80px}
`,
  html: `${H('k1', '¿Tenés inversiones', 'y no las entendés?')}${H('k2', 'Hola,', 'soy Porty.')}${H('k3', 'La app con IA que explica', 'tus inversiones.')}${R.map((r, i) => H('s' + i, r.a, r.b)).join('')}${H('s2b', 'Y te contesta', 'con tus números.')}${H('k5', 'Entendés qué tenés', 'y decidís vos.')}
${LIO.map(([, , , h], i) => `<div class="lio" id="l${i}">${h}</div>`).join('')}
${DUDAS.map(([d, x, y], i) => `<div class="dd" id="d${i}" style="left:${x}px;top:${y}px">${d}</div>`).join('')}
${['1. Traés', '2. Preguntás', '3. Entendés'].map((n, i) => `<div class="st" id="st${i}" style="left:${60 + i * 300}px"><i></i><span>${n}</span></div>`).join('')}
${IC.map((d, i) => `<div class="fx" id="f${i}" style="left:${60 + i * 128}px"><i></i><i class="o"></i><svg viewBox="0 0 64 64"><g ${s}>${d}</g></svg><svg class="w" viewBox="0 0 64 64"><g ${s}>${d}</g></svg></div>`).join('')}
${GANAS.map((g, i) => `<div class="ga" id="g${i}" style="top:${500 + i * 180}px"><svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="31" fill="#6F8F74"/><path d="M18 33L28 43L46 23" fill="none" stroke="#fff" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/></svg>${g}</div>`).join('')}
${porty('yo', 'left:250px;top:900px;width:580px;height:580px;z-index:9')}
${phone(R[0], BG).replace(/<video[\s\S]*?<\/video>/, R.map((r, i) => `<div class="sc" id="v${i}"><video id="rec${i}" class="clip" src="assets/rec/${r.clip}.mp4" muted playsinline data-start="${i ? (r.at - .05).toFixed(2) : r.at}" data-duration="${(r.dur + (i ? .05 : 0) + (i < R.length - 1 ? G + .05 : .7)).toFixed(2)}" data-media-start="${r.m.toFixed(3)}" data-track-index="${2 + i % 2}"></video></div>`).join(''))}`,
  js: (tl) => {
    const A = R[0].at, G = .4, n = R.length, P = [[70, 520, -9], [560, 480, 7], [330, 720, -4], [640, 790, 10], [60, 860, 6], [380, 1000, 5], [700, 1100, -7], [70, 1160, -6]];
    T('k1', 0, 2.55); T('k2', 2.95, 4.4); T('k3', 4.65, A - .1);
    R.forEach((r, i) => T('s' + i, r.at + .2, i === 2 ? ANS - .2 : r.at + r.dur - .03)); T('s2b', ANS + .02, R[2].at + R[2].dur - .03); T('k5', V + .2, OUT.at);
    // Todo suelto, moviéndose cada uno por su lado; después lo chupa Porty.
    P.forEach(([x, y, r], i) => { const k = i % 2 ? 1 : -1;
      tl.fromTo('#l' + i, { x: x - k * 34, y: y + 26, rotation: r - 3 * k, scale: .92 }, { x: x + k * 20, y: y - 18, rotation: r + 3 * k, scale: 1, duration: 1.3, ease: 'sine.inOut' }, 0)
        .to('#l' + i, { x: x - k * 14, y: y + 14, rotation: r - 2 * k, duration: 1.15, ease: 'sine.inOut' }, 1.3)
        .to('#l' + i, { x: 375, y: 1090, rotation: r * 6, scale: .06, duration: .5, ease: 'power3.in' }, 2.45 + i * .035).to('#l' + i, { opacity: 0, duration: .05 }, 2.92 + i * .035); });
    // Porty llega, saluda y contesta dudas.
    tl.fromTo('#yo', { y: 1500, scaleX: .9, scaleY: 1.14 }, { y: 0, scaleX: 1, scaleY: 1, duration: .55, ease: 'power3.out' }, 2.5); squash('#yo', 3.18, 1.3);
    tl.set('#yo svg', { scale: 1.4, transformOrigin: '50% 92%' }, 0).to('#yo svg', { scale: 1, duration: .5, ease: 'power3.inOut' }, 4.4);
    look('#yo', 0, -5, 3.0, .2); tl.to('#yo', { rotation: -7, duration: .22, ease: 'sine.inOut', yoyo: true, repeat: 1 }, 3.6).to('#yo', { rotation: 7, duration: .22, ease: 'sine.inOut', yoyo: true, repeat: 1 }, 4.04);
    breathe('#yo', 4.95, A - .5); blink('#yo', 3.5, 5.3, 6.5); look('#yo', -5, -6, 4.95, .2); look('#yo', 5, -5, 5.4, .2); look('#yo', -4, -3, 5.85, .2);
    [0, 1, 2].forEach(i => tl.fromTo('#d' + i, { opacity: 0, scale: .5, y: 50, transformOrigin: '10% 100%' }, { opacity: 1, scale: 1, y: 0, duration: .45, ease: 'back.out(1.9)' }, 4.9 + i * .45).to('#d' + i, { y: -12, duration: .5, ease: 'sine.inOut' }, 5.4 + i * .45).to('#d' + i, { y: -900, opacity: 0, duration: .4, ease: 'power3.in' }, A - .32 + i * .04));
    tl.to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, A - .3);
    // La app: un teléfono, todas las tomas.
    phoneIn(A); R.forEach((r, i) => tl.fromTo('#phw', { rotation: i % 2 ? .9 : -.9, x: i % 2 ? 7 : -7 }, { rotation: i % 2 ? -.9 : .9, x: i % 2 ? -7 : 7, duration: r.dur + (i === n - 1 ? .5 : 0), ease: 'none', immediateRender: i === 0 }, r.at));
    R.forEach((r, i) => { if (i) tl.fromTo('#v' + i, { x: 820 }, { x: 0, duration: G, ease: 'power3.inOut' }, r.at).to('#v' + (i - 1), { x: -820, duration: G, ease: 'power3.inOut' }, r.at); });
    // Los tres pasos.
    const s1 = R[1].at, s2 = R[2].at, paso = (i, a, b) => { tl.to('#st' + i + ' i', { opacity: 1, duration: .12 }, a).to('#st' + i + ' span', { color: '#ffffff', duration: .12 }, a).fromTo('#st' + i, { scale: 1 }, { scale: 1.06, duration: .16, yoyo: true, repeat: 1, ease: 'power2.out', immediateRender: false }, a); if (b) tl.to('#st' + i + ' i', { opacity: 0, duration: .12 }, b).to('#st' + i + ' span', { color: '#5F5E5B', duration: .12 }, b); };
    [0, 1, 2].forEach(i => tl.fromTo('#st' + i, { opacity: 0, y: 60 }, { opacity: 1, y: 0, duration: .4, ease: 'back.out(1.6)' }, s1 + i * .06).to('#st' + i, { opacity: 0, y: -30, duration: .2, ease: 'power2.in' }, R[3].at - .15 + i * .03));
    paso(0, s1 + .35, s2); paso(1, s2 + .1, ANS); paso(2, ANS + .05);
    tl.to('#phw', { y: -640, scale: 1.09, duration: .7, ease: 'power3.inOut' }, s2 + 1.0).to('#phw', { y: -770, duration: .7, ease: 'power3.inOut' }, CARD - .1).to('#phw', { y: 0, scale: 1, duration: .5, ease: 'power3.inOut' }, R[3].at - .05);
    // Las siete funciones: su ícono se prende cuando le toca.
    for (let i = 0; i < 7; i++) { const r = R[3 + i];
      tl.fromTo('#f' + i, { opacity: 0, scale: .4, y: 40 }, { opacity: 1, scale: 1, y: 0, duration: .4, ease: 'back.out(2)' }, R[3].at + .1 + i * .05)
        .to(['#f' + i + ' .o', '#f' + i + ' .w'], { opacity: 1, duration: .14 }, r.at + (i ? .15 : .5)).to('#f' + i, { scale: 1.16, duration: .25, ease: 'back.out(3)' }, r.at + (i ? .15 : .55)).to('#f' + i, { scale: 1, duration: .25 }, r.at + r.dur)
        .to('#f' + i, { opacity: 0, y: -30, duration: .2, ease: 'power2.in' }, V - .02 + i * .02); }
    cam(-330, R[6].at + .5, .7); cam(0, R[7].at, .45); cam(-150, R[7].at + .5, .5); cam(-420, R[8].at + .15, .6); cam(0, R[9].at, .5); cam(-190, R[9].at + .75, .9);
    // Qué ganás.
    tl.to('#phw', { y: 1700, duration: .5, ease: 'power3.in' }, V - .05).set('#phm', { opacity: 0 }, V + .46);
    [0, 1, 2].forEach(i => { const a = V + .75 + i * .6; tl.fromTo('#g' + i, { opacity: 0, x: 300, scale: .92 }, { opacity: 1, x: 0, scale: 1, duration: .5, ease: 'back.out(1.4)' }, a).fromTo('#g' + i + ' svg', { scale: 0, rotation: -40 }, { scale: 1, rotation: 0, duration: .4, ease: 'back.out(2.4)', transformOrigin: '50% 50%' }, a + .18)
      .to('#g' + i, { y: -8, duration: .55, ease: 'sine.inOut', yoyo: true, repeat: 3 }, a + .55); look('#yo', i % 2 ? 4 : -4, -7 + i, a, .2); });
    tl.set('#yo', { top: 1080 }, V + .1).to('#yo', { y: 0, duration: .6, ease: 'back.out(1.3)' }, V + .45); squash('#yo', V + 1.0, 1); breathe('#yo', V + 1.5, OUT.at); blink('#yo', V + 1.3, V + 3.1); look('#yo', 0, -5, V + 2.8);
  },
  sfx: [['abanico', .15], ['papel', .5, -2], ['cambio', .85, -4], ['papel', 1.25, -2], ['tick', 1.6], ['cambio', 1.95, -5], ['desliza', 2.45, 2], ['aire', 2.6], ['golpe', 3.18], ['pop', 3.2], ['nota', 3.6, 0, 2], ['nota', 4.04, 0, 4],
    ...[4.95, 5.4, 5.85].map((x, i) => ['responde', x, i]), ['aire', A - .15], ['hoja', A + .15, 3], ...sube(A + .5, 4), ['toque', A + .95], ['hoja', A + 1.05],
    ['aire', R[1].at + .18, -2], ['nota', R[1].at + .4, 0, 0], ['toque', R[1].at + .75], ['toque', R[1].at + 1.6], ['tarjeta', R[1].at + 2.5],
    ['aire', R[2].at + .18, -2], ['nota', R[2].at + .12, 0, 2], ['toque', R[2].at + .73], ['hoja', R[2].at + .95], ['toque', R[2].at + CH.question - m0 + .18, -1], ['enviar', ANS - .1], ['nota', ANS + .05, 0, 4], ['responde', ANS + .08], ...teclas(ANS + .25, 15, .21, 'letra'), ['tarjeta', CARD - .15], ...sube(CARD + .15, 3),
    // Cada función: pasa, y una nota más arriba que la anterior.
    ...F.flatMap((r, i) => [['aire', r.at + .18, -2], ['nota', r.at + (i ? .18 : .55), 1, i]]), ['vidrio', F[0].at + .6], ['libro', F[1].at + .5], ['responde', F[1].at + .9, -3], ['toque', F[2].at + 1.0], ['tela', F[2].at + .4], ...teclas(F[3].at + .6, 5, .12, 'tick', 0), ['toque', F[4].at + .95], ['campanita', F[4].at + 1.35], ['brillo', F[5].at + .4, -3], ['papel', F[6].at + .4], ['desliza', F[6].at + 1.6],
    ['aire', V + .1], ...[0, 1, 2].flatMap(i => [['tarjeta', V + .85 + i * .6, -2], ['nota', V + .98 + i * .6, 1, [2, 4, 7][i]]]), ['pop', V + 1.0, -3]].map(([n, x, ...r]) => [n, +x.toFixed(3), ...r]),
  outro: { at: END, queda: 6.4, a: 'Tus inversiones,', b: 'explicadas.', prop: 'anteojos', legal: 'Conectar tu bróker, metas, plan y noticias son de Premium; el informe completo, de Gold. No es asesoramiento financiero.' },
};
