// Arma un proyecto HyperFrames por función en .build/<nombre>/ a partir de scenes/<nombre>.mjs + el kit.
// Uso: node build.mjs [nombre…] [--lanzada]   (--lanzada: cierre "Descargala gratis" en vez de "Próximamente")
import { mkdirSync, writeFileSync, cpSync, readdirSync, rmSync } from 'node:fs';
import { css, runtime, outroHtml } from './kit.mjs';
const args = process.argv.slice(2), live = args.includes('--lanzada');
const names = args.filter(a => !a.startsWith('--'));
const all = readdirSync('scenes').filter(f => f.endsWith('.mjs')).map(f => f.slice(0, -4));
const PEAK = { pop: .119, whoosh: .162, 'click-soft': .072, 'impact-bass-1': .073, sparkle: .025, notification: .229 };
const CTA = live ? 'Descargala gratis en App Store y Google Play.' : 'Próximamente en App Store y Google Play. Vas a poder descargarla gratis.';
for (const name of names.length ? names : all) {
  const s = (await import(`./scenes/${name}.mjs`)).default, dir = `.build/${name}`;
  s.dur = +(s.outro.at + 5).toFixed(2); // el cierre queda en pantalla lo que tarda en leerse el texto legal
  rmSync(dir, { recursive: true, force: true }); mkdirSync(dir, { recursive: true }); cpSync('assets', `${dir}/assets`, { recursive: true });
  if (s.rec) { mkdirSync(`${dir}/assets/rec`, { recursive: true }); for (const r of [s.rec].flat()) cpSync(`grabaciones/${r.clip}.mp4`, `${dir}/assets/rec/${r.clip}.mp4`); }
  const fx = [...s.sfx, ['whoosh', s.outro.at + .15, .55], ['pop', s.outro.at + .72, .7]];
  const audio = fx.map(([n, t, v], i) => `<audio id="sfx-${i}" class="clip" src="assets/sfx/${n}.mp3" data-start="${Math.max(0, t + .017 - PEAK[n]).toFixed(3)}" data-track-index="${20 + i}" data-volume="${v}"></audio>`).join('\n');
  writeFileSync(`${dir}/hyperframes.json`, '{"paths":{"assets":"assets"}}');
  writeFileSync(`${dir}/meta.json`, JSON.stringify({ id: `porty-${name}`, name: s.title }));
  writeFileSync(`${dir}/index.html`, `<!doctype html>
<html lang="es" data-resolution="portrait"><head><meta charset="UTF-8"><meta name="viewport" content="width=1080, height=1920">
<script src="assets/vendor/gsap.min.js"></script><style>${css}${s.css}</style></head><body>
<div id="root" data-composition-id="main" data-start="0" data-duration="${s.dur}" data-width="1080" data-height="1920" data-fps="60" style="background:${s.bg}">
<div id="scene">${s.html}</div>
<div id="disc" class="${s.dark ? 'dk' : ''}">Imagen ilustrativa con datos de ejemplo.</div>
${outroHtml(s.outro, CTA)}
${audio}
</div><script>
const DUR=${s.dur}, OUT=${JSON.stringify({ at: s.outro.at, x: s.outro.x ?? 540, y: s.outro.y ?? 1000 })};
${runtime}
${Object.entries(s.data ?? {}).map(([k, v]) => `const ${k} = ${JSON.stringify(v)};`).join('\n')}
(${s.js.toString()})(tl);
outro(tl);
tl.to({}, {duration:.01}, DUR-.011);
window.__timelines = window.__timelines || {}; window.__timelines["main"] = tl;
</script></body></html>`);
  console.log(dir);
}
