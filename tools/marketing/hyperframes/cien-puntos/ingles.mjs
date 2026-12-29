// Versión en inglés de "Cien puntos": copia el proyecto a .build/en/ y cambia los textos (y la grabación).
// Uso: node ingles.mjs   → después, en .build/en/: check y render. El sonido: IDIOMA=en node sonido.mjs diagnostico (en ../serie-funciones/).
import { cpSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
const out = '.build/en', w = (t) => t.split(' ').map(x => `<span class="w">${x}</span>`).join(' '), e = (t) => t.split(' ').map(x => `<em class="w">${x}</em>`).join(' ');
rmSync(out, { recursive: true, force: true });
for (const f of ['assets', 'compositions', 'index.html', 'hyperframes.json', 'meta.json', 'package.json']) cpSync(f, `${out}/${f}`, { recursive: true });
cpSync('../serie-funciones/grabaciones/en/diagnostico.mp4', `${out}/assets/rec/diagnostico.mp4`);
const T = [
  ['6 inversiones distintas. <em class="big">¿Estás diversificado?</em>', '6 different investments. <em class="big">Are you diversified?</em>'],
  [`${w('Dejame mirar')} <em class="big">${w('adentro de tus fondos.')}</em>`, `${w('Let me look')} <em class="big">${w('inside your funds.')}</em>`],
  ['en tecnología <span>mirando solo tus acciones.</span>', 'in tech <span>looking at your stocks alone.</span>'],
  ['en tecnología <span>contando lo de tus fondos.</span>', 'in tech <span>counting what’s in your funds.</span>'],
  ['Adentro de tus fondos', 'Inside your funds'],
  [`${w('Porty te marca lo que')} ${e('no se ve a simple vista.')}`, `${w('Porty flags what')} ${e('you can’t see at a glance.')}`],
  [`${w('¿Qué hay')} ${e('adentro de la tuya?')}`, `${w('What’s really')} ${e('inside yours?')}`],
  ['Próximamente en App Store y Google Play. Vas a poder descargarla gratis.', 'Coming soon to the App Store and Google Play. Free to download.'],
  ['XLK · tecnología', 'XLK · tech'], ['BND · bonos', 'BND · bonds']];
const p = `${out}/compositions/stage.html`; let s = readFileSync(p, 'utf8');
for (const [a, b] of T) { if (!s.includes(a)) throw new Error(`falta: ${a}`); s = s.replace(a, b); }
writeFileSync(p, s); const i = `${out}/index.html`; writeFileSync(i, readFileSync(i, 'utf8').replace('lang="es"', 'lang="en"'));
