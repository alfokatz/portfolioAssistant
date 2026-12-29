import { H, LG, porty, marks, teclas, sube } from '../kit.mjs';
import { css, lib, lioHtml, globos, icono, tomas, telefono } from '../presentacion-partes.mjs';
// Presentación para quien no conoce Porty: quién es, para qué sirve, cómo se usa (3 pasos), qué se le puede preguntar, todo lo que hace y qué ganás.
const BG = '#F3E6DB', A = 11.4, X = 5; // X: cuánto dura "cualquier otra duda", entre el chat y las funciones
// Tomas reales seguidas: [toma, tramos [desde, hasta, pausa], título, línea de acento].
const W = [
  ['brief', [[0, .8, 3.3]], LG('Tus inversiones,', 'All your investments,'), LG('en un solo lugar.', 'in one place.')],
  ['etoro', [[0, .5, .8], [.5, 1.7, 1], [1.7, 4.6, 0]], LG('Traés tu cartera', 'Bring your portfolio'), LG('como prefieras.', 'your way.')],
  ['preg_cartera', [[.1, 8.7, .2]], LG('Preguntás', 'Ask'), LG('lo que quieras.', 'whatever you want.')],
  ['preg_noticia', [[.6, 9.3, 0]], LG('Preguntale', 'Ask it'), LG('por las noticias.', 'about the news.')],
  ['preg_empresa', [[.6, 10, 0]], LG('Pedile que analice', 'Have it break down'), LG('una empresa.', 'a company.')],
  ['preg_comparar', [[.6, 9, 0]], LG('O que compare', 'Or compare'), LG('dos acciones.', 'two stocks.')],
  ['diagnostico', [[.3, 4.1, 0]], LG('Mira adentro', 'It looks inside'), LG('de tus fondos.', 'your funds.')],
  ['noticias', [[3.35, 5.75, 1.6]], LG('Las noticias', 'The news'), LG('que te interesan.', 'you care about.')],
  ['metas', [[0, 2.7, 1.2]], LG('Tus metas,', 'Your goals,'), LG('mes a mes.', 'month by month.')],
  ['plan', [[0, 1.9, 2.1]], LG('Armás un plan', 'Set a plan'), LG('y ves si te corriste.', 'and see if you drift.')],
  ['alertas', [[5, 8.85, .1]], LG('Alertas al precio', 'Alerts at the price'), LG('que vos elijas.', 'you choose.')],
  ['brief', [[.4, 3.3, 1]], LG('Cada mañana,', 'Every morning,'), LG('qué se movió.', 'what moved.')],
  ['semanal', [[0, 3.8, .2]], LG('Cada sábado,', 'Every Saturday,'), LG('cómo te fue.', 'how you did.')]];
const [R, V] = tomas(W, A, 6, X);
const END = +(V + 5.6).toFixed(2), Q = +(R[6].at - X).toFixed(2), F = R.slice(6);
// Segundo del video en que pasa cada cosa en las cuatro preguntas.
const P = [2, 3, 4, 5].map(i => { const M = marks(R[i].clip), m = R[i].tramos[0][0], o = { at: R[i].at }; for (const k of ['question', 'answer', 'answered', 'card']) if (M[k] != null) o[k] = +Math.max(R[i].at + .1, R[i].at + M[k] - m).toFixed(2); return o; });
const DUDAS = [[LG('¿Cómo viene mi cartera?', 'How is my portfolio doing?'), 90, 520], [LG('¿Por qué bajó hoy?', 'Why is it down today?'), 470, 650], [LG('¿Qué es un ETF?', `What's an ETF?`), 120, 780]];
const OTRAS = [[LG('¿Qué es un dividendo?', `What's a dividend?`), 70, 500], [LG('¿Qué tiene adentro VOO?', `What's inside VOO?`), 340, 612], [LG('¿Tengo mucho en tecnología?', 'Am I heavy on tech?'), 90, 724], [LG('¿Cuánto me falta para mi viaje?', 'How close is my trip?'), 210, 836]];
const GANAS = [LG('Todo junto y ordenado', 'Everything in one place'), LG('Explicado con palabras claras', 'Explained in plain English'), LG('Sin vivir mirando la app', 'No checking all day long')];
const fila = (id, xs, w, x0) => xs.map((n, i) => `<div class="st" id="${id}${i}" style="left:${60 + i * x0}px;width:${w}px"><i></i><span>${n}</span></div>`).join('');
export default {
  title: 'Qué es Porty', bg: BG, rec: R, data: { R, V, Q, X, P },
  css, lib,
  html: `${H('k1', LG('¿Tenés inversiones', 'Do you understand'), LG('y no las entendés?', 'what you own?'))}${H('k2', LG('Hola,', 'Hi,'), LG('soy Porty.', `I'm Porty.`))}${H('k3', LG('Tu asistente', 'Your investing'), LG('de inversiones.', 'assistant.'))}${R.map((r, i) => H('s' + i, r.a, r.b)).join('')}${H('s2b', LG('Y te contesta', 'And it answers'), LG('con tus números.', 'with your numbers.'))}${H('k4', LG('Y cualquier otra duda', 'And anything else'), LG('sobre tus inversiones.', 'you want to know.'))}${H('k5', LG('Entendés qué tenés', 'Know what you own'), LG('y decidís vos.', 'and make the call.'))}
${lioHtml}
${globos('d', DUDAS)}${globos('o', OTRAS)}
${fila('st', [LG('1. Traés', '1. Bring it'), LG('2. Preguntás', '2. Ask'), LG('3. Entendés', '3. Understand')], 284, 300)}${fila('ch', ['Portfolio', LG('Noticias', 'News'), LG('Empresas', 'Companies'), LG('Comparar', 'Compare')], 210, 222)}
${[0, 1, 2, 3, 4, 5, 6].map(i => icono('f' + i, 60 + i * 128, i)).join('')}
${GANAS.map((g, i) => `<div class="ga" id="g${i}" style="top:${500 + i * 180}px"><svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="31" fill="#6F8F74"/><path d="M18 33L28 43L46 23" fill="none" stroke="#fff" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/></svg>${g}</div>`).join('')}
${porty('yo', 'left:250px;top:900px;width:580px;height:580px;z-index:9')}
${telefono(R, BG)}`,
  js: (tl) => {
    const A = R[0].at, C = 3.7, { globo, fila, prende } = LIB;
    T('k1', 0, C + .1); T('k2', C + .55, 6.7); T('k3', 6.95, A - .1);
    R.forEach((r, i) => T('s' + i, r.at + .2, i === 2 ? P[0].answer - .2 : r.at + r.dur - .03)); T('s2b', P[0].answer + .02, R[2].at + R[2].dur - .03); T('k4', Q + .25, R[6].at - .1); T('k5', V + .2, OUT.at);
    LIB.lio(C);
    // Cada breathe dura un número par de medias vueltas (.7 s): termina abajo, donde arranca el siguiente.
    // Porty llega, saluda y contesta dudas.
    tl.set('#yo svg', { scale: 1.4, transformOrigin: '50% 92%' }, 0).fromTo('#yo', { y: 1500, scaleX: .9, scaleY: 1.14 }, { y: 0, scaleX: 1, scaleY: 1, duration: .55, ease: 'power3.out' }, C); squash('#yo', C + .68, 1.3);
    look('#yo', 0, -5, C + .5, .2); tl.to('#yo', { rotation: -7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.2).to('#yo', { rotation: 7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.7);
    tl.to('#yo svg', { scale: 1, duration: .5, ease: 'power3.inOut' }, 6.65); breathe('#yo', C + 3.75, C + 7.95); breathe('#yo', C + .95, C + 3.75); look('#yo', 4, -4, 5.8, .3); blink('#yo', C + 1.05, 6.25, 8.0, 9.6, 10.6); [-5, 5, -4].forEach((x, i) => look('#yo', x, i ? -5 : -6, 7.65 + i * .85, .25)); look('#yo', 0, -5, 10.2);
    [0, 1, 2].forEach(i => globo('#d' + i, 7.6 + i * .85, A - .32 + i * .04));
    tl.to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, A - .3);
    // La app: un teléfono, todas las tomas.
    phoneIn(A); LIB.pasar(R, 6);
    cam(-250, A + 1.7, 1.6); cam(0, R[1].at, .5);
    // Filas de botones: los tres pasos y lo que se puede preguntar.
    fila('#st', 3, R[1].at, R[3].at - .2); prende('#st0', R[1].at + .4, R[2].at + .1); prende('#st1', R[2].at + .2, P[0].answer); prende('#st2', P[0].answer + .05);
    fila('#ch', 4, R[3].at + .1, Q - .1); [1, 2, 3].forEach(i => prende('#ch' + i, R[2 + i].at + .55, i < 3 ? R[3 + i].at + .4 : 0));
    LIB.chat(R[2].at);
    // Cualquier otra duda: vuelve Porty con más preguntas.
    LIB.corte(Q, R[6].at);
    [0, 1, 2, 3].forEach(i => { globo('#o' + i, Q + .75 + i * .6, R[6].at - .4 + i * .04); look('#yo', i % 2 ? 5 : -5, -6, Q + .8 + i * .6, .22); });
    blink('#yo', Q + 1.5, Q + 3.2, Q + 4.1); look('#yo', 0, -5, Q + 3.4); breathe('#yo', Q + 1.55, Q + 5.75);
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
  outro: { at: END, queda: 4.5, a: LG('Tus inversiones,', 'All your investments,'), b: LG('explicadas.', 'explained.'), prop: 'anteojos' },
};
