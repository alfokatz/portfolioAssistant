import { H, porty, phone, marks, teclas, sube } from '../kit.mjs';
// Presentación para quien no conoce Porty: quién es, para qué sirve, cómo se usa (3 pasos), qué se le puede preguntar, todo lo que hace y qué ganás.
const BG = '#F3E6DB', A = 11.4, G = .45, X = 5; // X: cuánto dura "cualquier otra duda", entre el chat y las funciones
// Tomas reales seguidas: [toma, tramos [desde, hasta, pausa], título, línea de acento].
const W = [
  ['brief', [[0, .8, 3.3]], 'Tus inversiones,', 'en un solo lugar.'],
  ['etoro', [[0, .5, .8], [.5, 1.7, 1], [1.7, 4.6, 0]], 'Traés tu cartera', 'como prefieras.'],
  ['preg_cartera', [[.1, 8.7, .2]], 'Preguntás', 'lo que quieras.'],
  ['preg_noticia', [[.6, 9.3, 0]], 'Preguntale', 'por las noticias.'],
  ['preg_empresa', [[.6, 10, 0]], 'Pedile que analice', 'una empresa.'],
  ['preg_comparar', [[.6, 9, 0]], 'O que compare', 'dos acciones.'],
  ['diagnostico', [[.3, 4.1, 0]], 'Mira adentro', 'de tus fondos.'],
  ['noticias', [[3.35, 5.75, 1.6]], 'Las noticias', 'que te interesan.'],
  ['metas', [[0, 2.7, 1.2]], 'Tus metas,', 'mes a mes.'],
  ['plan', [[0, 1.9, 2.1]], 'Armás un plan', 'y ves si te corriste.'],
  ['alertas', [[5, 8.85, .1]], 'Alertas al precio', 'que vos elijas.'],
  ['brief', [[.4, 3.3, 1]], 'Cada mañana,', 'qué se movió.'],
  ['semanal', [[0, 3.8, .2]], 'Cada sábado,', 'cómo te fue.']];
let t = A; const R = W.map(([clip, tramos, a, b], i) => { if (i === 6) t += X;
  const dur = tramos.reduce((s, [x, y, q]) => s + y - x + q, 0), r = { clip, tramos, file: `t${i}`, a, b, at: +t.toFixed(2), dur: +dur.toFixed(2) }; t += dur; return r; });
const V = +t.toFixed(2), END = +(V + 5.6).toFixed(2), Q = +(R[6].at - X).toFixed(2), F = R.slice(6);
// Segundo del video en que pasa cada cosa en las cuatro preguntas.
const P = [2, 3, 4, 5].map(i => { const M = marks(R[i].clip), m = R[i].tramos[0][0], o = { at: R[i].at }; for (const k of ['question', 'answer', 'answered', 'card']) if (M[k] != null) o[k] = +Math.max(R[i].at + .1, R[i].at + M[k] - m).toFixed(2); return o; });
const s = 'fill="none" stroke="currentColor" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"';
const IC = ['<circle cx="28" cy="28" r="15"/><path d="M39 39L52 52"/>', '<path d="M12 14H44V50H16A4 4 0 0 1 12 46ZM44 24H52V46A4 4 0 0 1 44 46M20 24H36M20 33H36M20 41H30"/>', '<path d="M18 54V11L48 20L18 30"/>', '<path d="M15 52V30M32 52V12M49 52V38"/>', '<path d="M32 11C22 11 18 18 18 27V37L13 45H51L46 37V27C46 18 42 11 32 11ZM27 52H37"/>', '<circle cx="32" cy="32" r="10"/><path d="M32 9V14M32 50V55M9 32H14M50 32H55M16 16L19 19M45 45L48 48M48 16L45 19M19 45L16 48"/>', '<path d="M12 16H52V52H12ZM12 27H52M22 10V20M42 10V20"/>'];
const up = 'M6 74C40 70 50 40 80 46S130 60 160 28S210 20 234 8', dn = 'M6 12C40 10 56 40 84 32S130 44 160 62S210 60 234 76';
// El lío del principio: pedacitos sueltos de apps, gráficos y titulares.
const LIO = [`<svg viewBox="0 0 240 84"><path d="${dn}" stroke="#A8433E"/></svg><b style="color:#A8433E">−2.4%</b>`, '<i></i><i></i><i class="s"></i><u>Qué mira el mercado hoy</u>', '<b class="q">¿?</b>', `<svg viewBox="0 0 240 84"><path d="${up}" stroke="#4F7355"/></svg><b style="color:#4F7355">+1.1%</b>`, '<i></i><i class="s"></i><u>Habló el banco central</u>', '<u class="big">App 1</u><i></i><i class="s"></i>', '<u class="big">App 2</u><i></i><i class="s"></i>', '<u class="big">Excel</u><i></i><i></i>'];
const DUDAS = [['¿Cómo viene mi cartera?', 90, 520], ['¿Por qué bajó hoy?', 470, 650], ['¿Qué es un ETF?', 120, 780]];
const OTRAS = [['¿Qué es un dividendo?', 70, 500], ['¿Qué tiene adentro VOO?', 340, 612], ['¿Tengo mucho en tecnología?', 90, 724], ['¿Cuánto me falta para mi viaje?', 210, 836]];
const GANAS = ['Todo junto y ordenado', 'Explicado con palabras claras', 'Sin vivir mirando la app'];
const fila = (id, xs, w, x0) => xs.map((n, i) => `<div class="st" id="${id}${i}" style="left:${60 + i * x0}px;width:${w}px"><i></i><span>${n}</span></div>`).join('');
export default {
  title: 'Qué es Porty', bg: BG, rec: R, data: { R, V, Q, X, P },
  css: `
#scene .h em{color:#A95F33}
.sc{position:absolute;inset:0;overflow:hidden} .sc video{position:absolute;left:0;top:0;width:820px;height:1784px}
#phw{top:560px} #phm{height:556px}
.lio{position:absolute;left:0;top:0;width:330px;min-height:180px;padding:26px 28px;background:#fff;border:2px solid #E8E1D9;border-radius:34px;box-shadow:0 18px 44px rgba(70,50,35,.12);z-index:5}
.lio svg{display:block;width:100%;height:92px} .lio path{fill:none;stroke-width:7;stroke-linecap:round} .lio b{display:block;font-size:44px;letter-spacing:-1.4px;margin-top:4px} .lio .q{font-size:110px;line-height:130px;text-align:center;color:#C27443;margin:0}
.lio i{display:block;height:14px;border-radius:7px;background:#ECE6DF;margin:12px 0} .lio .s{width:60%} .lio u{display:block;text-decoration:none;font-size:30px;font-weight:600;line-height:1.2;letter-spacing:-.6px;margin-top:12px} .lio .big{font-size:44px;font-weight:700;margin:0 0 16px}
.dd{position:absolute;padding:24px 34px;background:#2F3437;color:#fff;font-size:42px;font-weight:600;letter-spacing:-1.1px;border-radius:40px 40px 40px 10px;white-space:nowrap;z-index:12}
.st{position:absolute;top:446px;height:84px;border-radius:42px;background:#fff;border:2px solid #E8DACD;z-index:31;font-size:32px;font-weight:700;letter-spacing:-.7px;line-height:80px;white-space:nowrap;text-align:center;color:#5F5E5B} .st i{position:absolute;inset:-2px;border-radius:42px;background:#2F3437;opacity:0} .st span{position:relative}
.fx{position:absolute;top:444px;width:94px;height:94px;z-index:31} .fx i{position:absolute;inset:0;border-radius:28px;background:#fff;border:2px solid #E8DACD} .fx .o{background:#D98E5D;border-color:#D98E5D;opacity:0} .fx svg{position:absolute;left:19px;top:19px;width:56px;height:56px} .fx .w{color:#fff;opacity:0}
.ga{position:absolute;left:60px;width:870px;height:150px;background:#fff;border:2px solid #ECE3DA;border-radius:44px;box-shadow:0 18px 44px rgba(70,50,35,.10);font-size:46px;font-weight:700;letter-spacing:-1.5px;line-height:146px;padding-left:158px;z-index:12;white-space:nowrap} .ga svg{position:absolute;left:36px;top:33px;width:80px;height:80px}
`,
  html: `${H('k1', '¿Tenés inversiones', 'y no las entendés?')}${H('k2', 'Hola,', 'soy Porty.')}${H('k3', 'Tu asistente', 'de inversiones.')}${R.map((r, i) => H('s' + i, r.a, r.b)).join('')}${H('s2b', 'Y te contesta', 'con tus números.')}${H('k4', 'Y cualquier otra duda', 'sobre tus inversiones.')}${H('k5', 'Entendés qué tenés', 'y decidís vos.')}
${LIO.map((h, i) => `<div class="lio" id="l${i}">${h}</div>`).join('')}
${DUDAS.map(([d, x, y], i) => `<div class="dd" id="d${i}" style="left:${x}px;top:${y}px">${d}</div>`).join('')}
${OTRAS.map(([d, x, y], i) => `<div class="dd" id="o${i}" style="left:${x}px;top:${y}px">${d}</div>`).join('')}
${fila('st', ['1. Traés', '2. Preguntás', '3. Entendés'], 284, 300)}${fila('ch', ['Portfolio', 'Noticias', 'Empresas', 'Comparar'], 210, 222)}
${IC.map((d, i) => `<div class="fx" id="f${i}" style="left:${60 + i * 128}px"><i></i><i class="o"></i><svg viewBox="0 0 64 64"><g ${s}>${d}</g></svg><svg class="w" viewBox="0 0 64 64"><g ${s}>${d}</g></svg></div>`).join('')}
${GANAS.map((g, i) => `<div class="ga" id="g${i}" style="top:${500 + i * 180}px"><svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="31" fill="#6F8F74"/><path d="M18 33L28 43L46 23" fill="none" stroke="#fff" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/></svg>${g}</div>`).join('')}
${porty('yo', 'left:250px;top:900px;width:580px;height:580px;z-index:9')}
${phone(R[0], BG).replace(/<video[\s\S]*?<\/video>/, R.map((r, i) => `<div class="sc" id="v${i}"><video id="rec${i}" class="clip" src="assets/rec/${r.file}.mp4" muted playsinline data-start="${i ? (r.at - .05).toFixed(2) : r.at}" data-duration="${(r.dur + (i ? .05 : 0) + .55).toFixed(2)}" data-media-start="0" data-track-index="${2 + i % 2}"></video></div>`).join(''))}`,
  js: (tl) => {
    const A = R[0].at, G = .45, n = R.length, C = 3.7, L = [[70, 520, -9], [560, 480, 7], [330, 720, -4], [640, 790, 10], [60, 860, 6], [380, 1000, 5], [700, 1100, -7], [70, 1160, -6]];
    T('k1', 0, C + .1); T('k2', C + .55, 6.7); T('k3', 6.95, A - .1);
    R.forEach((r, i) => T('s' + i, r.at + .2, i === 2 ? P[0].answer - .2 : r.at + r.dur - .03)); T('s2b', P[0].answer + .02, R[2].at + R[2].dur - .03); T('k4', Q + .25, R[6].at - .1); T('k5', V + .2, OUT.at);
    // Todo suelto, moviéndose cada uno por su lado; después lo chupa Porty.
    L.forEach(([x, y, r], i) => { const k = i % 2 ? 1 : -1;
      tl.fromTo('#l' + i, { x: x - k * 34, y: y + 26, rotation: r - 3 * k, scale: .92 }, { x: x + k * 20, y: y - 18, rotation: r + 3 * k, scale: 1, duration: 1.9, ease: 'sine.inOut' }, 0)
        .to('#l' + i, { x: x - k * 14, y: y + 14, rotation: r - 2 * k, duration: C - 1.95, ease: 'sine.inOut' }, 1.9)
        .to('#l' + i, { x: 375, y: 1090, rotation: r * 6, scale: .06, duration: .5, ease: 'power3.in' }, C - .05 + i * .035).to('#l' + i, { opacity: 0, duration: .05 }, C + .42 + i * .035); });
    // Cada breathe dura un número par de medias vueltas (.7 s): termina abajo, donde arranca el siguiente.
    // Porty llega, saluda y contesta dudas.
    tl.set('#yo svg', { scale: 1.4, transformOrigin: '50% 92%' }, 0).fromTo('#yo', { y: 1500, scaleX: .9, scaleY: 1.14 }, { y: 0, scaleX: 1, scaleY: 1, duration: .55, ease: 'power3.out' }, C); squash('#yo', C + .68, 1.3);
    look('#yo', 0, -5, C + .5, .2); tl.to('#yo', { rotation: -7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.2).to('#yo', { rotation: 7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.7);
    tl.to('#yo svg', { scale: 1, duration: .5, ease: 'power3.inOut' }, 6.65); breathe('#yo', C + 3.75, C + 7.95); breathe('#yo', C + .95, C + 3.75); look('#yo', 4, -4, 5.8, .3); blink('#yo', C + 1.05, 6.25, 8.0, 9.6, 10.6); [-5, 5, -4].forEach((x, i) => look('#yo', x, i ? -5 : -6, 7.65 + i * .85, .25)); look('#yo', 0, -5, 10.2);
    const globo = (id, a, out) => tl.fromTo(id, { opacity: 0, scale: .5, y: 50, transformOrigin: '10% 100%' }, { opacity: 1, scale: 1, y: 0, duration: .45, ease: 'back.out(1.9)' }, a).to(id, { y: -12, duration: .7, ease: 'sine.inOut', yoyo: true, repeat: Math.max(0, Math.floor((out - a - .5) / .7) - 1) }, a + .5).to(id, { y: -900, opacity: 0, duration: .4, ease: 'power3.in' }, out);
    [0, 1, 2].forEach(i => globo('#d' + i, 7.6 + i * .85, A - .32 + i * .04));
    tl.to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, A - .3);
    // La app: un teléfono, todas las tomas.
    phoneIn(A); R.forEach((r, i) => tl.fromTo('#phw', { rotation: i % 2 ? .9 : -.9 }, { rotation: i % 2 ? -.9 : .9, duration: r.dur + (i === n - 1 || i === 5 ? .5 : 0), ease: 'none', immediateRender: i === 0 }, r.at));
    R.forEach((r, i) => { if (i && i !== 6) tl.fromTo('#v' + i, { x: 820 }, { x: 0, duration: G, ease: 'power3.inOut' }, r.at).to('#v' + (i - 1), { x: -820, duration: G, ease: 'power3.inOut' }, r.at); });
    tl.set('#v6', { x: 820 }, 0).set('#v5', { x: -820 }, R[6].at - .06).set('#v6', { x: 0 }, R[6].at - .06);
    cam(-250, A + 1.7, 1.6); cam(0, R[1].at, .5);
    // Filas de botones: los tres pasos y lo que se puede preguntar.
    const fila = (id, k, a, out) => { for (let i = 0; i < k; i++) tl.fromTo(id + i, { opacity: 0, y: 60 }, { opacity: 1, y: 0, duration: .4, ease: 'back.out(1.6)' }, a + i * .06).to(id + i, { opacity: 0, y: -30, duration: .2, ease: 'power2.in' }, out + i * .02); };
    const prende = (id, a, b) => { tl.to(id + ' i', { opacity: 1, duration: .12 }, a).to(id + ' span', { color: '#ffffff', duration: .12 }, a).fromTo(id, { scale: 1 }, { scale: 1.07, duration: .18, yoyo: true, repeat: 1, ease: 'power2.out', immediateRender: false }, a); if (b) tl.to(id + ' i', { opacity: 0, duration: .12 }, b).to(id + ' span', { color: '#5F5E5B', duration: .12 }, b); };
    fila('#st', 3, R[1].at, R[3].at - .2); prende('#st0', R[1].at + .4, R[2].at + .1); prende('#st1', R[2].at + .2, P[0].answer); prende('#st2', P[0].answer + .05);
    fila('#ch', 4, R[3].at + .1, Q - .1); [1, 2, 3].forEach(i => prende('#ch' + i, R[2 + i].at + .55, i < 3 ? R[3 + i].at + .4 : 0));
    // Preguntas: la cámara baja al teclado, y sube con la respuesta.
    P.forEach((p, i) => { cam(-500, p.at + (i ? .05 : .15), .6); cam(i === 3 ? -230 : -400, p.answer - .15, .7); if (p.card) cam(-190, p.card - .1, .9); });
    // Cualquier otra duda: vuelve Porty con más preguntas.
    tl.to('#phw', { y: 1700, duration: .5, ease: 'power3.in' }, Q - .05).set('#phm', { opacity: 0 }, Q + .46).fromTo('#yo', { y: 1150 }, { y: 100, duration: .6, ease: 'back.out(1.3)', immediateRender: false }, Q + .4); squash('#yo', Q + 1, 1);
    [0, 1, 2, 3].forEach(i => { globo('#o' + i, Q + .75 + i * .6, R[6].at - .4 + i * .04); look('#yo', i % 2 ? 5 : -5, -6, Q + .8 + i * .6, .22); });
    blink('#yo', Q + 1.5, Q + 3.2, Q + 4.1); look('#yo', 0, -5, Q + 3.4); breathe('#yo', Q + 1.55, Q + 5.75);
    tl.to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, R[6].at - .4).set('#phm', { opacity: 1 }, R[6].at - .05).to('#phw', { y: 0, duration: .8, ease: 'expo.out' }, R[6].at - .02);
    // Las siete funciones: su ícono se prende cuando le toca.
    for (let i = 0; i < 7; i++) { const r = R[6 + i], a = r.at + (i ? .2 : .6);
      tl.fromTo('#f' + i, { opacity: 0, scale: .4, y: 40 }, { opacity: 1, scale: 1, y: 0, duration: .4, ease: 'back.out(2)' }, R[6].at + .15 + i * .05)
        .to(['#f' + i + ' .o', '#f' + i + ' .w'], { opacity: 1, duration: .14 }, a).to('#f' + i, { scale: 1.16, duration: .25, ease: 'back.out(3)' }, a).to('#f' + i, { scale: 1, duration: .25 }, r.at + r.dur)
        .to('#f' + i, { opacity: 0, y: -30, duration: .2, ease: 'power2.in' }, V - .02 + i * .02); }
    cam(-120, R[6].at + 1.4, 1.6); cam(0, R[7].at, .45); cam(-320, R[9].at + .9, 1.1); cam(-150, R[10].at + .1, .6); cam(-420, R[11].at + .9, .8); cam(0, R[12].at, .5); cam(-190, R[12].at + 1.3, 1.2);
    // Qué ganás.
    tl.to('#phw', { y: 1700, duration: .5, ease: 'power3.in' }, V - .05).set('#phm', { opacity: 0 }, V + .46);
    [0, 1, 2].forEach(i => { const a = V + .8 + i * .85; tl.fromTo('#g' + i, { opacity: 0, x: 300, scale: .92 }, { opacity: 1, x: 0, scale: 1, duration: .5, ease: 'back.out(1.4)' }, a).fromTo('#g' + i + ' svg', { scale: 0, rotation: -40 }, { scale: 1, rotation: 0, duration: .4, ease: 'back.out(2.4)', transformOrigin: '50% 50%' }, a + .18)
      .to('#g' + i, { y: -8, duration: .6, ease: 'sine.inOut', yoyo: true, repeat: 5 }, a + .55); look('#yo', i % 2 ? 4 : -4, -7 + i, a, .2); });
    tl.set('#yo', { top: 1080 }, V + .1).to('#yo', { y: 0, duration: .6, ease: 'back.out(1.3)' }, V + .45); squash('#yo', V + 1.05, 1); breathe('#yo', V + 1.6, OUT.at); blink('#yo', V + 1.4, V + 3.1, V + 4.6); look('#yo', 0, -5, V + 3.6);
  },
  sfx: [['abanico', .15], ['papel', .7, -2], ['cambio', 1.2, -4], ['papel', 1.8, -2], ['tick', 2.4], ['cambio', 2.9, -5], ['desliza', 3.65, 2], ['aire', 3.8], ['golpe', 4.38], ['pop', 4.4], ['nota', 4.9, 0, 2], ['nota', 5.4, 0, 4],
    ...[7.65, 8.5, 9.35].map((x, i) => ['responde', x, i]), ['aire', A - .15], ['hoja', A + .15, 3], ...sube(A + .6, 4), ['desliza', A + 1.9, -2],
    ['aire', R[1].at + .18, -2], ['nota', R[1].at + .45, 0, 0], ['toque', R[1].at + 1.45], ['toque', R[1].at + 3.55], ['tarjeta', R[1].at + 4.4],
    ['nota', R[2].at + .22, 0, 2], ['nota', P[0].answer + .07, 0, 4],
    // Cada pregunta: se escribe, se manda y Porty contesta con texto y tarjeta.
    ...P.flatMap((p, i) => [['aire', p.at + .18, -2], ...(i ? [['nota', p.at + .57, 0, i]] : []), ...teclas(p.question + .1, i ? 9 : 11, .11), ['toque', p.answer - .85], ['enviar', p.answer - .6], ['responde', p.answer + .05], ...teclas(p.answer + .25, Math.round((p.answered - p.answer - .7) / .21), .21, 'letra'), ['tarjeta', p.answered - .35], ...(p.card ? [['desliza', p.card + .2, 2]] : [])]), ...sube(P[3].answered + .1, 5),
    ['aire', Q + .1], ['pop', Q + 1, -3], ...[0, 1, 2, 3].map(i => ['responde', Q + .8 + i * .6, i]), ['hoja', R[6].at + .1, 2],
    // Cada función: pasa, y una nota más arriba que la anterior.
    ...F.flatMap((r, i) => [...(i ? [['aire', r.at + .18, -2]] : []), ['nota', r.at + (i ? .22 : .6), 1, i]]), ['vidrio', F[0].at + 1], ['libro', F[1].at + .6], ['responde', F[1].at + 1.8, -3], ['toque', F[2].at + 1.3], ['tela', F[2].at + .5], ...teclas(F[3].at + .7, 5, .12, 'tick', 0), ['toque', F[4].at + 1.65], ['campanita', F[4].at + 2.1], ['toque', F[5].at + .75], ['brillo', F[5].at + 1.2, -3], ['papel', F[6].at + .5], ['desliza', F[6].at + 2.1],
    ['aire', V + .1], ...[0, 1, 2].flatMap(i => [['tarjeta', V + .9 + i * .85, -2], ['nota', V + 1.03 + i * .85, 1, [2, 4, 7][i]]]), ['pop', V + 1.05, -3]].map(([n, x, ...r]) => [n, +x.toFixed(3), ...r]),
  outro: { at: END, queda: 9, a: 'Tus inversiones,', b: 'explicadas.', prop: 'anteojos', legal: 'Premium: conectar tu bróker, comparar acciones, metas, plan y noticias de tu cartera. Gold: análisis de empresas e informe completo. Rendimientos pasados no garantizan resultados futuros. No es asesoramiento financiero.' },
};
