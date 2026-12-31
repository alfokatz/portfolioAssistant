// Banda de sonido de cada video: un tema de fondo distinto por video + efectos con causa en pantalla, en una sola mezcla.
// Uso: [IDIOMA=en] node sonido.mjs [nombre…]            → vuelve a mezclar y cambia SOLO el audio de los mp4 ya renderizados (no toca la imagen).
//      node sonido.mjs --eventos [nombre…]  → lista los efectos (los usa alinear.py).
// build.mjs también la usa: deja la mezcla en assets/mezcla.wav.
import { execFileSync } from 'node:child_process';
import { mkdirSync, existsSync } from 'node:fs';
import { BUILD, PIEZAS } from './kit.mjs';
const SR = 48000;
// tema, tonalidad (semitonos sobre do, para que las notas suenen dentro del tema) y desde qué segundo entra (alinear.py).
export const MUSICA = {
  noticias: { tema: 'City Sunshine', tono: 0 }, metas: { tema: 'Advertime', tono: 0 }, plan: { tema: 'Adding the Sun', tono: 0 },
  semanal: { tema: 'Hippety Hop', tono: 9 }, brief: { tema: 'Inspiration', tono: 0 }, proactivo: { tema: 'Chill Air', tono: 9 },
  presentacion: { tema: 'Funshine', tono: 9 }, presentacion_corta: { tema: 'Slice of Life', tono: 2 },
  alertas: { tema: 'Electro Chill C', tono: 2 }, cargar: { tema: 'Limit 70', tono: 6 }, diagnostico: { tema: 'Chill Soft', tono: 9 },
};
// Efecto → archivos (se turnan para que no se repita el mismo), volumen sobre la música (dB), y variación de tono.
const FX = {
  toque: { f: ['click-soft', 'click_002', 'select_002', 'click_004'], db: 4 },
  tecla: { f: ['key-press', 'tick_001', 'key-press', 'tick_002'], db: -3, var: 3 },
  letra: { f: ['tick_001', 'tick_002', 'select_001'], db: -13, var: 4 },
  enviar: { f: ['whoosh'], db: 0, tono: 7 },
  hoja: { f: ['maximize_006', 'maximize_008'], db: -4 },        // sube una hoja o el teléfono
  aire: { f: ['whoosh', 'cloth2', 'card-slide-5', 'cloth4'], db: 1, var: 2 }, // algo grande cruza
  desliza: { f: ['card-slide-3', 'card-slide-1', 'card-slide-6', 'card-slide-2'], db: -3 }, // la app se desplaza
  responde: { f: ['pluck_001', 'pluck_002'], db: 0 },           // Porty empieza a contestar
  tarjeta: { f: ['card-place-1', 'card-place-2'], db: 3 },
  pop: { f: ['pop', 'drop_002', 'drop_003'], db: 2, var: 2 },
  tick: { f: ['tick_001', 'tick_004', 'tick_002'], db: -4 },
  papel: { f: ['bookFlip2', 'bookFlip1', 'bookFlip3'], db: 0 },
  diarios: { f: ['card-shuffle'], db: -3 },
  abanico: { f: ['card-fan-1'], db: 0 },
  libro: { f: ['bookOpen', 'bookPlace1'], db: 3 },
  cambio: { f: ['switch_007', 'toggle_001', 'switch_001', 'toggle_002'], db: 1 },
  foto: { f: ['metalLatch'], db: 2 },
  vidrio: { f: ['glass_005', 'glass_002'], db: 1 },
  tela: { f: ['cloth1', 'cloth4'], db: 1 },
  aviso: { f: ['notification'], db: 5, baja: true },
  campanita: { f: ['ping'], db: 1 },
  brillo: { f: ['sparkle'], db: 0 },
  golpe: { f: ['impact-bass-1', 'impact-bass-2'], db: 1 },
  crece: { f: ['whoosh-cinematic'], db: -1 },
  nota: { f: ['glass_001'], db: 0, nota: true },                 // [grado]: escala pentatónica del tema
};
const PENTA = [0, 2, 4, 7, 9], NOTA0 = 12 * Math.log2(1917.1 / 1046.5); // glass_001 respecto de do6
// Sonido del objeto que Porty sostiene en el cierre.
const PROP = { diario: [['papel', 0]], bandera: [['tela', 0], ['tela', .3, -4]], campana: [['campanita', 0], ['campanita', .42, -5]], anteojos: [['cambio', .1]], barras: [['nota', 0, 0, 0], ['nota', .1, 0, 2], ['nota', .2, 0, 4]], taza: [['vidrio', .05], ['vidrio', .5, -5]], lupa: [['vidrio', .45]] };
const cierre = (at, prop) => [['crece', at + .1], ['aire', at + .15, 2], ['golpe', at + .72], ['pop', at + .74], ...[0, 2, 4].map((g, i) => ['nota', at + .74 + i * .09, 1, g]), ...PROP[prop].map(([n, d, v, g]) => [n, at + 1.05 + d, v ?? 0, g]), ['brillo', at + 1.95, -3]];
export const escena = async (n) => {
  if (n === 'diagnostico') { const s = (await import('../cien-puntos/sonido.mjs')).default; return { dur: s.dur, sfx: [...s.sfx, ...cierre(s.cierre, 'lupa')], cierre: s.cierre + .72 }; }
  const s = (await import(`./scenes/${n}.mjs`)).default; return { dur: +(s.outro.at + (s.outro.queda ?? 5)).toFixed(2), sfx: [...s.sfx, ...cierre(s.outro.at, s.outro.prop)], cierre: s.outro.at + .72 };
};
const cache = {};
const pcm = (args) => { const b = execFileSync('ffmpeg', ['-v', 'error', ...args, '-ac', '2', '-ar', SR, '-f', 'f32le', '-'], { maxBuffer: 1e9 }); return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length)); };
// Muestra con el volumen emparejado (30 ms más fuertes a −20 dB) y el lugar de su pico.
const muestra = (f) => cache[f] ??= (() => { const file = ['mp3', 'ogg'].map(e => `assets/sfx/${f}.${e}`).find(existsSync), x = pcm(['-i', file]), N = x.length / 2, W = 1440, c = new Float64Array(N + 1);
  for (let i = 0; i < N; i++) c[i + 1] = c[i] + (x[2 * i] ** 2 + x[2 * i + 1] ** 2) / 2;
  let m = 0, p = 0, a = 0; for (let i = 0; i + 240 < N; i += 24) { const e = c[Math.min(N, i + W)] - c[i], s = c[i + 240] - c[i]; if (e > m) m = e; if (s > a) { a = s; p = i; } }
  return { x, N, k: .1 / Math.sqrt(m / W), pico: p }; })();
const lufs = (wav) => +execFileSync('sh', ['-c', `ffmpeg -hide_banner -i '${wav}' -af ebur128 -f null - 2>&1 | grep 'I:' | tail -1`]).toString().match(/-?[\d.]+/)[0];
const guardar = (f, x) => execFileSync('ffmpeg', ['-v', 'error', '-y', '-f', 'f32le', '-ar', SR, '-ac', 2, '-i', '-', '-c:a', 'pcm_f32le', f], { input: Buffer.from(x.buffer) });
export const slug = (t) => t.toLowerCase().replaceAll(' ', '-');
export async function mezclar(n, salida) {
  const { dur, sfx } = await escena(n), { tema, tono } = MUSICA[n], L = Math.round(dur * SR), tmp = `${BUILD}/${n}-`; mkdirSync(BUILD, { recursive: true });
  // Música: menos graves (en el parlante del teléfono solo ensucian), un poco más de aire, pareja y a −20 LUFS.
  const pre = `${tmp}m.wav`; execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', `assets/musica/${slug(tema)}.mp3`, '-t', dur, '-ar', SR, '-ac', 2, '-af', 'highpass=f=45,bass=g=-5:f=140,treble=g=2:f=5000,loudnorm=I=-20:TP=-3:LRA=7', '-c:a', 'pcm_f32le', pre]);
  const mus = pcm(['-i', pre]), km = 10 ** ((-20 - lufs(pre)) / 20), out = new Float32Array(2 * L), turno = {};
  const duck = new Float32Array(L).fill(1); for (const [r, t] of sfx) if (FX[r].baja) for (let i = Math.max(0, Math.round((t - .06) * SR)); i < Math.min(L, (t + .9) * SR); i++) { const s = i / SR - t; duck[i] = Math.min(duck[i], s < 0 ? 1 - .45 * (s + .06) / .06 : s < .35 ? .55 : .55 + .45 * (s - .35) / .55); }
  for (let i = 0; i < L; i++) { const s = i / SR, f = Math.min(1, s / .04, Math.max(0, dur - s) / 1.3) * km * duck[i]; out[2 * i] = (mus[2 * i] ?? 0) * f; out[2 * i + 1] = (mus[2 * i + 1] ?? 0) * f; }
  for (const [r, t, v = 0, grado = 0] of sfx) { const e = FX[r], j = turno[r] = (turno[r] ?? -1) + 1, m = muestra(e.f[j % e.f.length]);
    const st = e.nota ? PENTA[grado % 5] + 12 * Math.floor(grado / 5) + (tono > 6 ? tono - 12 : tono) - NOTA0 : (e.tono ?? 0) + (e.var ? Math.sin(j * 2.4) * e.var / 2 : 0);
    const sp = 2 ** (st / 12), g = m.k * 10 ** ((e.db + v) / 20), pan = Math.sin(j * 1.9 + r.length) * .22, i0 = Math.round((t + .017) * SR - m.pico / sp);
    for (let i = Math.max(0, -i0); i / sp >= 0 && i * sp < m.N - 1 && i0 + i < L; i++) { const p = i * sp, a = Math.floor(p), b = p - a, q = 2 * (i0 + i);
      out[q] += g * (1 - pan) * (m.x[2 * a] * (1 - b) + m.x[2 * a + 2] * b); out[q + 1] += g * (1 + pan) * (m.x[2 * a + 1] * (1 - b) + m.x[2 * a + 3] * b); } }
  // Volumen para redes: −16 LUFS, picos por debajo de −1,5 dB.
  const cruda = `${tmp}c.wav`; guardar(cruda, out);
  const salir = (db, tope = .72) => execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', cruda, '-af', `volume=${db.toFixed(2)}dB,aresample=192000,alimiter=limit=${tope}:attack=2:release=60:level=false,aresample=${SR}`, '-t', dur, '-c:a', 'pcm_s16le', salida]);
  const db = -16 - lufs(cruda); salir(db); const real = lufs(salida); if (real < -17) salir(db - 16.5 - real); // muchos efectos: el limitador se come volumen, se compensa
}
if (process.argv[1]?.endsWith('sonido.mjs')) {
  const a = process.argv.slice(2), ns = a.filter(x => !x.startsWith('--')), names = ns.length ? ns : Object.keys(MUSICA);
  if (a.includes('--eventos')) console.log(JSON.stringify(Object.fromEntries(await Promise.all(names.map(async n => [n, { ...MUSICA[n], ...await escena(n) }])))));
  else for (const n of names) { const mp4 = `../../../../docs/marketing/ads/piezas/${PIEZAS}/porty_${n}.mp4`, wav = `${BUILD}/${n}-mezcla.wav`, tmp = `${BUILD}/${n}-nuevo.mp4`;
    await mezclar(n, wav); execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', mp4, '-i', wav, '-map', '0:v', '-map', '1:a', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', tmp]); execFileSync('mv', [tmp, mp4]); console.log(n, 'ok'); }
}
