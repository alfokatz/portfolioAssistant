// Efectos del video de cien puntos; los mezcla ../serie-funciones/sonido.mjs.
const nota = (at, n, cada, g0 = 0, db = -3) => Array.from({ length: n }, (_, i) => ['nota', +(at + i * cada).toFixed(3), db, g0 + i]);
export default {
  dur: 17.3, cierre: 13.04,
  sfx: [['pop', .12], ...nota(.2, 6, .22, 0, -4), ['aire', 2.25, -1], ['cambio', 2.5], ['vidrio', 2.8, -2], ...Array.from({ length: 8 }, (_, i) => ['tick', +(2.95 + i * .16).toFixed(2), -1]),
    ['desliza', 4.4, 2], ['aire', 4.75], ['desliza', 5.0, 2], ['pop', 5.35], ['golpe', 5.4, -3], ...nota(7.1, 7, .14, 0, -2), ...Array.from({ length: 9 }, (_, i) => ['pop', +(7.12 + i * .105).toFixed(3), -8]), ['golpe', 8.2, 1], ['brillo', 8.28],
    ['aire', 9.45], ['hoja', 9.6, 3], ['toque', 10.15, -2], ['desliza', 10.3], ['responde', 10.6], ['tarjeta', 10.66], ['pop', 13.5, -5]],
};
