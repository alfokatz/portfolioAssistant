import { H, porty, marks, teclas, sube } from '../kit.mjs';
import { css, lib, lioHtml, globos, tomas, telefono } from '../presentacion-partes.mjs';
// La presentación en menos de 40 s: el problema, quién es, dos preguntas en el chat, tres funciones y el cierre.
const BG = '#F3E6DB', C = 2.4, A = 5.4, X = 3.3;
const W = [
  ['brief', [[0, .8, 1.9]], 'Tus inversiones,', 'en un solo lugar.'],
  ['preg_cartera', [[1.3, 7.6, 0]], 'Preguntale', 'lo que quieras.'],
  ['preg_comparar', [[1.6, 8.1, 0]], 'Pedile que compare', 'dos acciones.'],
  ['noticias', [[5, 5.75, 2.25]], 'Las noticias', 'que te interesan.'],
  ['metas', [[.9, 2.5, 1.4]], 'Tus metas,', 'mes a mes.'],
  ['alertas', [[6.3, 8.6, .7]], 'Alertas al precio', 'que vos elijas.']];
const [R, V] = tomas(W, A, 3, X), Q = +(R[3].at - X).toFixed(2);
const P = [1, 2].map(i => { const M = marks(R[i].clip), m = R[i].tramos[0][0]; return { at: R[i].at, answer: +(R[i].at + M.answer - m).toFixed(2), answered: +(R[i].at + M.answered - m).toFixed(2) }; });
const OTRAS = [['¿Qué pasó con NVIDIA?', 70, 500], ['Analizame Microsoft', 400, 624], ['¿Qué es un dividendo?', 110, 748]];
export default {
  title: 'Qué es Porty, corta', bg: BG, rec: R, data: { R, V, Q, P, C }, lib,
  css: css + '#phw{top:470px} #phm{height:468px}',
  html: `${H('k1', '¿Tenés inversiones', 'y no las entendés?')}${H('k2', 'Soy Porty, tu asistente', 'de inversiones.')}${R.map((r, i) => H('s' + i, r.a, r.b)).join('')}${H('k4', 'Y cualquier otra duda', 'sobre tus inversiones.')}
${lioHtml}${globos('o', OTRAS)}
${porty('yo', 'left:250px;top:900px;width:580px;height:580px;z-index:9')}
${telefono(R, BG)}`,
  js: (tl) => {
    const A = R[0].at, F = R[3].at;
    T('k1', 0, C + .1); T('k2', C + .5, A - .1); R.forEach(r => T('s' + r.file.slice(1), r.at + .2, r.at + r.dur - .03)); T('k4', Q + .2, F - .1);
    LIB.lio(C);
    // Cada breathe dura un número par de medias vueltas (.7 s): termina abajo, donde arranca el siguiente.
    tl.set('#yo svg', { scale: 1.35, transformOrigin: '50% 92%' }, 0).fromTo('#yo', { y: 1500, scaleX: .9, scaleY: 1.14 }, { y: 0, scaleX: 1, scaleY: 1, duration: .55, ease: 'power3.out' }, C); squash('#yo', C + .68, 1.3);
    look('#yo', 0, -5, C + .5, .2); breathe('#yo', C + .95, C + 3.75); blink('#yo', C + 1.05, C + 2.2); look('#yo', 4, -4, C + 1.9, .3);
    tl.to('#yo', { rotation: -7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.1).to('#yo', { rotation: 7, duration: .24, ease: 'sine.inOut', yoyo: true, repeat: 1 }, C + 1.6)
      .to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, A - .3).set('#yo svg', { scale: 1 }, A + .5);
    phoneIn(A); LIB.pasar(R, 3); cam(-200, A + 1, 1.3); LIB.chat(R[1].at); LIB.corte(Q, F);
    [0, 1, 2].forEach(i => { LIB.globo('#o' + i, Q + .6 + i * .4, F - .4 + i * .04); look('#yo', i % 2 ? 5 : -5, -6, Q + .65 + i * .4, .2); });
    blink('#yo', Q + 1.4, Q + 2.5); look('#yo', 0, -5, Q + 2.2); breathe('#yo', Q + 1.55, Q + 4.35);
    cam(-90, F + 1.2, 1.7); cam(0, R[4].at, .45); cam(-90, R[4].at + 1.2, 1.7); cam(-60, R[5].at, .5);
  },
  sfx: [['abanico', .15], ['papel', .6, -2], ['cambio', 1.05, -4], ['papel', 1.5, -2], ['tick', 1.95], ['desliza', C - .05, 2], ['aire', C + .1], ['golpe', C + .68], ['pop', C + .7], ['nota', C + 1.1, 0, 2], ['nota', C + 1.6, 0, 4],
    ['aire', A - .15], ['hoja', A + .15, 3], ...sube(A + .6, 4),
    ...P.flatMap((p, i) => [['aire', p.at + .18, -2], ['nota', p.at + .25, 0, i * 2], ...teclas(p.at + .1, 4, .1), ['toque', p.answer - .85], ['enviar', p.answer - .6], ['responde', p.answer + .05], ...teclas(p.answer + .25, Math.round((p.answered - p.answer - .7) / .21), .21, 'letra'), ['tarjeta', p.answered - .35]]), ...sube(P[1].answered + .1, 5),
    ['aire', Q + .1], ['pop', Q + 1, -3], ...[0, 1, 2].map(i => ['responde', Q + .65 + i * .4, i]), ['hoja', R[3].at + .1, 2],
    ...R.slice(3).flatMap((r, i) => [...(i ? [['aire', r.at + .18, -2]] : []), ['nota', r.at + .3, 1, i * 2]]), ['libro', R[3].at + .5], ['responde', R[3].at + .9, -3], ['toque', R[4].at + .45], ['tela', R[4].at + 1], ['toque', R[5].at + .35], ['campanita', R[5].at + .8]].map(([n, x, ...r]) => [n, +x.toFixed(3), ...r]),
  outro: { at: V, queda: 6.3, a: 'Tus inversiones,', b: 'explicadas.', prop: 'anteojos', legal: 'Comparar acciones, metas y noticias de tu cartera son de Premium. Rendimientos pasados no garantizan resultados futuros. No es asesoramiento financiero.' },
};
