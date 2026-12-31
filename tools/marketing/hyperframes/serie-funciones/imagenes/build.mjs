// Imágenes fijas de la serie (4:5 y 9:16) con capturas reales de la app, sacadas de grabaciones/ (ver ../grabar.sh).
// Uso: node imagenes/build.mjs <carpeta de salida> [nombre…]   (desde serie-funciones/)
import { createRequire } from 'node:module';
import { execFileSync, execSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { P, PROPS, porty, LG, EN, REC } from '../kit.mjs';
const require = createRequire(`${execSync('npm root -g').toString().trim()}/`);
const { chromium } = require('playwright');
const [out, ...only] = process.argv.slice(2), B = resolve(LG('imagenes/.build', 'imagenes/.build/en')), A = resolve('assets');
mkdirSync(out, { recursive: true }); mkdirSync(B, { recursive: true });
const SOON = LG('Próximamente en App Store y Google Play.', 'Coming soon to the App Store and Google Play.');
const LUPA = '<circle cx="45.5" cy="31" r="12.5" fill="#E3A981" stroke="#2F3437" stroke-width="3"/><circle cx="45" cy="30.5" r="7" fill="#2F3437"/><path d="M54.5 40.5L64 51" stroke="#2F3437" stroke-width="5" stroke-linecap="round"/>';
// capa: 'arriba' = título arriba y teléfono que sale por abajo; 'abajo' = teléfono que cuelga de arriba y título abajo.
const S = {
  'diversificacion-puntos': { bg: '#171614', dark: 1, puntos: 1, a: 'Tecnología parecía 30%.', b: 'Era 52%.', nota: 'Contando lo que hay adentro de los fondos.' },
  'diversificacion-pregunta': { bg: '#E9B592', texto: 1, a: '¿Seis inversiones distintas', b: 'o seis veces lo mismo?', nota: 'Porty mira qué hay adentro de tus fondos.' },
  diagnostico: { bg: '#171614', dark: 1, capa: 'arriba', baja: 120, at: 5.2, a: 'Te marca lo que no', b: 'se ve a simple vista.', prop: LUPA },
  noticias: { bg: '#F1EFEC', capa: 'arriba', at: 5.95, a: 'No todas las noticias.', b: 'Las que te interesan.', prop: PROPS.diario },
  'noticias-chat': { bg: '#F1EFEC', capa: ['abajo', 'arriba'], k: .94, kb: [.7], toma: 'noticias_chat', at: 7, a: '¿Cómo te afecta esa noticia?', b: 'Preguntale a Porty.', prop: PROPS.diario },
  metas: { bg: '#DFE8DF', capa: 'arriba', at: 2.3, a: 'Tu viaje,', b: 'mes a mes.', prop: PROPS.bandera },
  'metas-chat': { bg: '#DFE8DF', capa: 'abajo', kb: [.78, .92], toma: 'metas', at: 15, a: '¿Y si ahorrás más?', b: 'Preguntale a Porty.', prop: PROPS.bandera },
  alertas: { bg: '#171614', dark: 1, capa: 'arriba', k: .8, at: 8, a: 'Pedile una alerta', b: 'en el chat. Y listo.', prop: PROPS.campana },
  proactivo: { bg: '#F3E6DB', capa: 'abajo', at: 2.9, a: 'No mires la app todo el día.', b: 'Porty te marca lo tuyo.', prop: PROPS.anteojos },
  plan: { bg: '#EDE7DE', capa: 'abajo', kb: [.78, .92], at: 12.2, a: '¿Te corriste de tu plan?', b: 'Preguntale cómo volver.', prop: PROPS.barras },
  semanal: { bg: '#E9B592', ink: 1, capa: 'arriba', at: .4, a: '¿Cómo te fue esta semana?', b: 'Los sábados te la resume.', prop: PROPS.taza },
  'semanal-chat': { bg: '#E9B592', ink: 1, capa: 'abajo', kb: [.75, .88], toma: 'semanal', at: 11.9, a: 'Tu semana en dos líneas.', b: 'Pedísela a Porty.', prop: PROPS.taza },
  cargar: { bg: '#EFE6DC', capa: 'arriba', at: .3, toma: 'captura', a: 'Traer tu cartera es simple.', b: 'Elegí cómo.', prop: PROPS.barras },
  'brief-chat': { bg: '#F6DDC6', capa: ['abajo', 'arriba'], k: .94, kb: [.7], toma: 'brief', at: 9.9, a: '¿Qué pasó con lo tuyo?', b: 'Preguntale a Porty.', prop: PROPS.taza },
  brief: { bg: '#F6DDC6', capa: 'abajo', at: 2.9, a: 'Qué se movió y por qué.', b: 'Cada mañana.', prop: PROPS.taza },
};
// Los mismos avisos para quien habla inglés: [línea, acento, nota].
const INGLES = {
  'diversificacion-puntos': ['Tech looked like 30%.', 'It was 52%.', 'Counting what’s inside your funds.'],
  'diversificacion-pregunta': ['Six different investments,', 'or the same one six times?', 'Porty looks at what’s inside your funds.'],
  'diagnostico': ['It flags what you can’t', 'see at a glance.'],
  'noticias': ['Not all the news.', 'The news you care about.'],
  'noticias-chat': ['Does that story affect you?', 'Ask Porty.'],
  'metas': ['Your trip to Japan,', 'month by month.'],
  'metas-chat': ['What if you save more?', 'Ask Porty.'],
  'alertas': ['Ask for a price alert', 'in the chat. Done.'],
  'proactivo': ['Don’t check the app all day.', 'Porty flags what matters.'],
  'plan': ['Drifted from your plan?', 'Ask how to get back.'],
  'semanal': ['How did your week go?', 'Get the recap on Saturdays.'],
  'semanal-chat': ['Your week in two lines.', 'Ask Porty.'],
  'cargar': ['Adding your portfolio is easy.', 'Pick your way.'],
  'brief-chat': ['How did your stocks do?', 'Ask Porty.'],
  'brief': ['What moved, and why.', 'Every morning.'],
};
if (EN) for (const [n, [a, b, nota]] of Object.entries(INGLES)) Object.assign(S[n], { a, b, nota });
const css = `
${[['Medium', 500], ['SemiBold', 600], ['Bold', 700]].map(([n, w]) => `@font-face{font-family:PJS;font-weight:${w};src:url(file://${A}/fonts/PlusJakartaSans-${n}.ttf)}`).join('')}
*{margin:0;padding:0;box-sizing:border-box} body{width:1080px;overflow:hidden;font-family:PJS;font-weight:500;position:relative;color:#2F3437;font-feature-settings:"tnum"}
#l{text-wrap:pretty;position:absolute;left:60px;width:940px;font-size:28px;line-height:1.35;color:#5F5E5B;z-index:9} .k #l{color:#A7A29C} .i #l{color:#3A2A1F}
h1{position:absolute;left:60px;width:980px;font-size:72px;line-height:1.12;letter-spacing:-2.8px;font-weight:700;z-index:9} h1 em{font-style:normal;display:block;color:#A95F33} .k{color:#E9E6E1} .k h1 em{color:#D98E5D} .i h1 em{color:#211711}
.porty{position:absolute;z-index:8} .porty svg{width:100%;height:100%;overflow:visible}
#ph{position:absolute;border-radius:96px;width:860px;height:1824px;background:#0E0D0C;box-shadow:0 0 0 3px #4A453F,0 50px 110px rgba(40,25,15,.34);left:110px;z-index:4}
#ph img{position:absolute;left:20px;top:20px;width:820px;height:1784px;border-radius:78px} #sb{position:absolute;left:20px;right:20px;top:20px;height:96px;font-size:32px;font-weight:600;line-height:100px;color:#2F3437} #sb span{position:absolute;left:74px} #sb i{position:absolute;left:290px;top:24px;width:240px;height:58px;border-radius:29px;background:#0E0D0C}
#sb svg{position:absolute;right:62px;top:34px;width:120px;height:32px}
.dot{position:absolute;border-radius:50%}
`;
const bars = '<svg viewBox="0 0 120 32"><g fill="#2F3437"><rect x="0" y="19" width="6" height="11" rx="2"/><rect x="9" y="13" width="6" height="17" rx="2"/><rect x="18" y="7" width="6" height="23" rx="2"/><rect x="27" y="1" width="6" height="29" rx="2"/><rect x="66" y="7" width="38" height="19" rx="5"/><rect x="107" y="12" width="4" height="9" rx="2"/></g><rect x="62.500" y="3.500" width="45" height="26" rx="8" fill="none" stroke="#2F3437" stroke-width="2.400" opacity=".5"/></svg>';
const b = await chromium.launch();
for (const [n, s] of Object.entries(S)) { if (only.length && !only.includes(n)) continue;
  if (s.capa) execFileSync('ffmpeg', ['-v', 'error', '-y', '-ss', s.at, '-i', `${REC}/${s.toma ?? n}.mp4`, '-frames:v', 1, `${B}/${n}.png`]);
  for (const [fmt, H, T] of [['4x5', 1350, 56], ['9x16', 1920, 176]]) { const tall = H > 1500;
    const phone = (st) => `<div id="ph" style="${st}"><img src="file://${B}/${n}.png"><div id="sb"><span>9:41</span><i></i>${bars}</div></div>`;
    const px = (id, x, y, w) => porty(id, `left:${x}px;top:${y}px;width:${w}px;height:${w}px`, s.prop ?? '');
    let body, hy = T + 20, ly;
    const capa = [s.capa].flat().at(tall ? -1 : 0); // [4:5, 9:16] si cambian
    if (capa === 'arriba') { ly = hy + 176; body = phone(`top:${ly + 68 + (tall ? s.baja ?? 0 : 0)}px${s.k ? `;transform:scale(${tall ? (s.k + 1) / 2 : s.k});transform-origin:50% 0` : ''}`) + px('p', tall ? (s.kb ? 740 : 790) : 830, H - (tall ? (s.kb ? 300 : 330) : n === 'semanal' ? 560 : 250), tall ? 270 : 210); }
    else if (capa === 'abajo') { const k = (s.kb ?? [.7, .82])[+tall], bot = tall ? 930 : 800; hy = bot + 44; ly = hy + 178; body = phone(`top:${bot - 1824}px;transform:scale(${k});transform-origin:50% 100%`) + px('p', tall ? 340 : 760, tall ? 1450 : 1090, tall ? 400 : 250); }
    else if (s.puntos) { ly = hy + 176; const g = tall ? 82 : 76, x0 = 540 - 4.5 * g, y0 = ly + (tall ? 170 : 130);
      body = Array.from({ length: 100 }, (_, i) => { const r = Math.floor(i / 10), c = i % 10, on = (9 - r) * 10 + c < 52, z = on ? 62 : 30; return `<div class="dot" style="left:${x0 + c * g - z / 2}px;top:${y0 + r * g - z / 2}px;width:${z}px;height:${z}px;background:${on ? '#D98E5D' : '#4A4743'}"></div>`; }).join('') + porty('p', `left:${tall ? 340 : 830}px;top:${tall ? 1480 : 1130}px;width:${tall ? 400 : 200}px;height:${tall ? 400 : 200}px`, LUPA); }
    else { ly = hy + (tall ? 620 : 600); body = px('p', 330, tall ? 1240 : 900, tall ? 560 : 430).replace('</svg>', `${LUPA}</svg>`); }
    const big = s.texto ? 'font-size:118px;letter-spacing:-5px;line-height:1.06' : '';
    writeFileSync(`${B}/p.html`, `<!doctype html><meta charset="utf-8"><style>${css}</style><body class="${s.dark ? 'k' : s.ink || s.texto ? 'i' : ''}" style="height:${H}px;background:${s.bg}"><h1 style="top:${hy}px;${big}">${s.a}<em>${s.b}</em></h1><div id="l" style="top:${ly}px;${capa === 'abajo' && !tall ? 'width:760px' : ''}">${s.nota ? s.nota + ' ' : ''}${SOON}</div>${body}</body>`);
    const p = await b.newPage({ viewport: { width: 1080, height: H } }); await p.goto(`file://${B}/p.html`); await p.evaluate(() => document.fonts.ready);
    await p.screenshot({ path: `${out}/porty_${n}_${fmt}.png` }); await p.close(); } }
await b.close();
