// Arma un proyecto HyperFrames por función en .build/<nombre>/ a partir de scenes/<nombre>.mjs + el kit.
// Uso: [IDIOMA=en] node build.mjs [nombre…] [--lanzada]   (--lanzada: cierre "Descargala gratis" en vez de "Próximamente")
import { mkdirSync, writeFileSync, cpSync, readdirSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { css, runtime, outroHtml, LG, REC, BUILD } from './kit.mjs';
import { mezclar } from './sonido.mjs';
// Toma con pausas: tramos [desde, hasta, segundos que se queda quieto el último cuadro], para que dé tiempo a leer la pantalla.
const pausar = ({ clip, tramos }, out) => execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', `${REC}/${clip}.mp4`, '-filter_complex',
  tramos.map(([a, b, q], i) => `[0:v]trim=${a}:${b},setpts=PTS-STARTPTS,tpad=stop_mode=clone:stop_duration=${(q + (i === tramos.length - 1 ? .8 : 0)).toFixed(2)}[t${i}]`).join(';') + ';' + tramos.map((_, i) => `[t${i}]`).join('') + `concat=n=${tramos.length}[v]`,
  '-map', '[v]', '-r', '60', '-c:v', 'libx264', '-crf', '12', '-preset', 'fast', '-pix_fmt', 'yuv420p', '-g', '12', out]);
const args = process.argv.slice(2), live = args.includes('--lanzada');
const names = args.filter(a => !a.startsWith('--'));
const all = readdirSync('scenes').filter(f => f.endsWith('.mjs')).map(f => f.slice(0, -4));
const CTA = live ? LG('Descargala gratis en App Store y Google Play.', 'Free to download on the App Store and Google Play.') : LG('Próximamente en App Store y Google Play. Vas a poder descargarla gratis.', 'Coming soon to the App Store and Google Play. Free to download.');
for (const name of names.length ? names : all) {
  const s = (await import(`./scenes/${name}.mjs`)).default, dir = `${BUILD}/${name}`;
  s.dur = +(s.outro.at + (s.outro.queda ?? 4)).toFixed(2); // lo que queda en pantalla el cierre
  rmSync(dir, { recursive: true, force: true }); mkdirSync(dir, { recursive: true }); cpSync('assets', `${dir}/assets`, { recursive: true });
  if (s.rec) { mkdirSync(`${dir}/assets/rec`, { recursive: true }); for (const r of [s.rec].flat()) r.tramos ? pausar(r, `${dir}/assets/rec/${r.file}.mp4`) : cpSync(`${REC}/${r.clip}.mp4`, `${dir}/assets/rec/${r.clip}.mp4`); }
  await mezclar(name, `${dir}/assets/mezcla.wav`);
  const audio = `<audio id="mezcla" class="clip" src="assets/mezcla.wav" data-start="0" data-duration="${s.dur}" data-track-index="20" data-volume="1"></audio>`;
  writeFileSync(`${dir}/hyperframes.json`, '{"paths":{"assets":"assets"}}');
  writeFileSync(`${dir}/meta.json`, JSON.stringify({ id: `porty-${name}`, name: s.title }));
  writeFileSync(`${dir}/index.html`, `<!doctype html>
<html lang="${LG('es', 'en')}" data-resolution="portrait"><head><meta charset="UTF-8"><meta name="viewport" content="width=1080, height=1920">
<script src="assets/vendor/gsap.min.js"></script><style>${css}${s.css}</style></head><body>
<div id="root" data-composition-id="main" data-start="0" data-duration="${s.dur}" data-width="1080" data-height="1920" data-fps="60" style="background:${s.bg}">
<div id="scene">${s.html}</div>
${outroHtml(s.outro, CTA)}
${audio}
</div><script>
const DUR=${s.dur}, OUT=${JSON.stringify({ at: s.outro.at, x: s.outro.x ?? 540, y: s.outro.y ?? 1000 })};
${runtime}
${Object.entries(s.data ?? {}).map(([k, v]) => `const ${k} = ${JSON.stringify(v)};`).join('\n')}
${s.lib ? `const LIB = (${s.lib.toString()})();` : ''}
(${s.js.toString()})(tl);
outro(tl);
tl.to({}, {duration:.01}, DUR-.011);
window.__timelines = window.__timelines || {}; window.__timelines["main"] = tl;
</script></body></html>`);
  console.log(dir);
}
