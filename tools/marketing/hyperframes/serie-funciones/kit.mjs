import { readFileSync } from 'node:fs';
// Kit de la serie: tipografía, Porty, notificación, títulos y cierre comunes.
export const css = `
@font-face{font-family:PJS;font-weight:500;src:url(assets/fonts/PlusJakartaSans-Medium.ttf)}
@font-face{font-family:PJS;font-weight:600;src:url(assets/fonts/PlusJakartaSans-SemiBold.ttf)}
@font-face{font-family:PJS;font-weight:700;src:url(assets/fonts/PlusJakartaSans-Bold.ttf)}
*{margin:0;padding:0;box-sizing:border-box}
html,body{width:1080px;height:1920px;overflow:hidden}
#root{position:relative;width:1080px;height:1920px;font-family:PJS;font-weight:500;color:#2F3437;font-feature-settings:"tnum";overflow:hidden}
#scene{position:absolute;inset:0;overflow:hidden}
.a{position:absolute}
#disc{position:absolute;left:60px;top:176px;font-size:28px;color:#5F5E5B;z-index:40;white-space:nowrap} #disc.dk{color:#A7A29C}
.h{position:absolute;left:60px;top:236px;width:900px;font-weight:700;font-size:74px;line-height:1.1;letter-spacing:-2.6px;z-index:30}
.h em{font-style:normal;color:#C27443;display:block;font-size:88px;letter-spacing:-3.2px;margin-top:4px}
.h .w{display:inline-block} .dk .h,.h.dk{color:#E9E6E1} .h.dk em{color:#D98E5D} .h.ink em{color:#2F3437}
.porty{position:absolute;transform-origin:50% 92%} .porty svg{width:100%;height:100%;overflow:visible;display:block}
.card{position:absolute;background:#fff;border:2px solid #ECEBE8;border-radius:40px;box-shadow:0 18px 44px rgba(70,50,35,.10)}
.notif{position:absolute;left:70px;width:900px;min-height:164px;background:#fff;border-radius:44px;box-shadow:0 26px 60px rgba(30,20,12,.24);padding:28px 34px 28px 150px;z-index:20}
.notif .ic{position:absolute;left:32px;top:34px;width:92px;height:92px;border-radius:24px;background:#F6E4D7;padding:12px}
.notif b{display:block;font-size:37px;font-weight:700;letter-spacing:-1px;line-height:1.2;color:#2F3437} .notif span{display:block;font-size:31px;line-height:1.32;color:#5F5E5B;margin-top:6px}
/* Teléfono con la grabación real de la app: pantalla 820×1784 (2,04 px por punto lógico). */
#phw{position:absolute;left:110px;top:470px;width:860px;height:1824px;perspective:2400px;z-index:22}
#ph{position:absolute;inset:0;border-radius:96px;background:#0E0D0C;box-shadow:0 0 0 3px #4A453F,0 50px 110px rgba(40,25,15,.34)}
#phs{position:absolute;left:20px;top:20px;width:820px;height:1784px;border-radius:78px;overflow:hidden;background:#F1DCCF}
#phs video{position:absolute;left:0;top:0;width:820px;height:1784px}
#phb{position:absolute;left:0;right:0;top:0;height:96px;font-size:32px;font-weight:600;letter-spacing:-.4px;line-height:100px;color:#2F3437}
#phb span{position:absolute;left:74px} #phb i{position:absolute;left:290px;top:24px;width:240px;height:58px;border-radius:29px;background:#0E0D0C}
#phb svg{position:absolute;right:62px;top:34px;width:120px;height:32px}
#phm{position:absolute;left:0;right:0;top:0;height:468px;z-index:24} #phm i{position:absolute;left:0;right:0;top:100%;height:26px}
#flood{position:absolute;width:3200px;height:3200px;border-radius:50%;background:#F3EDE6;z-index:50}
#floor{position:absolute;left:0;right:0;top:1160px;height:760px;background:#E9DBCD;z-index:51}
#hsh{position:absolute;left:380px;top:1158px;width:320px;height:34px;border-radius:50%;background:rgba(80,55,35,.2);z-index:52}
#hero{left:290px;top:690px;width:500px;height:500px;z-index:53}
#end{position:absolute;inset:0;z-index:54} #end .h{font-size:82px;letter-spacing:-3px} #end .h em{display:inline;font-size:82px}
#cta{position:absolute;left:60px;top:446px;width:870px;font-size:40px;line-height:1.3;font-weight:600;letter-spacing:-.8px}
#legal{position:absolute;left:60px;top:568px;width:880px;font-size:28px;line-height:1.35;color:#5F5E5B}
#wm{position:absolute;left:0;right:0;top:1206px;text-align:center;font-weight:700;font-size:92px;line-height:1.2;letter-spacing:-4px}
`;
export const P = (extra = '') => `<svg viewBox="-3 -6 70 70"><path d="M33 7C47 7 57 17 57 32C57 47 47 57 31 57C16 57 7 48 7 34C7 18 18 7 33 7Z" fill="#D98E5D"/><g class="eyes"><ellipse class="e" cx="28" cy="30" rx="3.6" ry="3.6" fill="#2F3437"/><ellipse class="e" cx="40" cy="30" rx="3.6" ry="3.6" fill="#2F3437"/></g><path class="m" d="M29.6 40Q33.6 43 38.6 38.6" fill="none" stroke="#2F3437" stroke-width="3.2" stroke-linecap="round"/>${extra}</svg>`;
export const porty = (id, style, extra) => `<div id="${id}" class="porty" style="${style}">${P(extra)}</div>`;
// Grabación real de la app dentro del teléfono (ver grabar.sh). `m`: color del fondo, tapa el teléfono detrás del título.
export const phone = (rec, m, hour = '9:41') => `<div id="phw"><div id="ph"><div id="phs"><video id="rec" class="clip" src="assets/rec/${rec.clip}.mp4" muted playsinline data-start="${rec.at}" data-duration="${rec.dur}" data-media-start="${rec.m ?? 0}" data-track-index="2"></video>
<div id="phb" data-layout-ignore><span>${hour}</span><i></i><svg viewBox="0 0 120 32"><g fill="#2F3437"><rect x="0" y="19" width="6" height="11" rx="2"/><rect x="9" y="13" width="6" height="17" rx="2"/><rect x="18" y="7" width="6" height="23" rx="2"/><rect x="27" y="1" width="6" height="29" rx="2"/><rect x="66" y="7" width="38" height="19" rx="5"/><rect x="107" y="12" width="4" height="9" rx="2"/></g><rect x="62.500" y="3.500" width="45" height="26" rx="8" fill="none" stroke="#2F3437" stroke-width="2.400" opacity=".5"/></svg></div></div></div></div>
<div id="phm" style="background:${m}"><i style="background:linear-gradient(${m},${m}00)"></i></div>`;
// En qué segundo de la toma pasa cada cosa (lo anota la grabadora).
export const marks = (toma) => JSON.parse(readFileSync(`grabaciones/${toma}.json`));
// Toma con chat que sube en `at` (desde el segundo `m`): dura hasta que se ve la tarjeta de la respuesta; `t(marca)` = segundo del video.
export const chatTake = (clip, at, m = 0) => { const M = marks(clip), t = (k, d = 0) => +(at + M[k] - m + d).toFixed(3); return { M, t, out: t('end', -.85), rec: { clip, at, m, dur: +(M.end - m).toFixed(2) } }; };
// Efectos: [nombre (ver sonido.mjs), segundo, dB de más o de menos, grado de la escala si es 'nota'].
export const teclas = (at, n, cada = .13, tipo = 'tecla', db = 0) => Array.from({ length: n }, (_, i) => [tipo, +(at + (i + Math.sin(i * 5.3) * .22) * cada).toFixed(3), db]);
export const sube = (at, n) => Array.from({ length: n }, (_, i) => ['nota', +(at + i * .12).toFixed(3), -3, i]); // una curva o una barra que crece
// Preguntar: toque, hoja que sube, pregunta (tocada o `typed`), Porty contesta letra por letra, tarjeta que sube y control que se desliza.
export const chatSfx = ({ M, t }, typed = false) => [...(M.ask != null ? [['toque', t('ask', .18)], ['hoja', t('ask', .4), 2]] : []), ...(M.question != null ? [['toque', t('question', .18), -1]] : []),
  ...(typed ? [...teclas(t('question', .5), 9), ['toque', t('answer', -.6)]] : []), ...(M.question != null ? [['enviar', t('answer', typed ? -.5 : -.1)]] : []), ['responde', t('answer', .05)], ...teclas(t('answer', .2), Math.round((M.answered - M.answer - .7) / .21), .21, 'letra'),
  ...(M.card != null ? [['desliza', t('card', .2), 2]] : []), ...(M.slide != null ? [['toque', t('slide', .05)], ...Array.from({ length: 7 }, (_, i) => ['tick', t('slide', .15 + i * .1), i * .5]), ['nota', t('slide', .95), 0, 2], ['nota', t('slide', 1.05), 0, 4]] : [])];
export const words = (t) => t.split(' ').map(w => `<span class="w">${w}</span>`).join(' ');
// Título: línea 1 + línea de acento.
export const H = (id, a, b, cls = '') => `<h2 id="${id}" class="h ${cls}">${words(a)}${b ? ` <em>${words(b)}</em>` : ''}</h2>`;
export const notif = (id, top, title, body) => `<div id="${id}" class="notif" style="top:${top}px"><div class="ic">${P()}</div><b>${title}</b><span>${body}</span></div>`;
export const GLASSES = '<g class="gl"><rect x="21" y="25.5" width="12.5" height="9" rx="4" fill="#2F3437"/><rect x="35" y="25.5" width="12.5" height="9" rx="4" fill="#2F3437"/><path d="M33.5 29H35" stroke="#2F3437" stroke-width="2.2"/><path d="M21.5 28L15 26.5M47 28L53 26.5" stroke="#2F3437" stroke-width="2" stroke-linecap="round"/></g>';
// Objetos que Porty sostiene en el cierre (en el viewBox de Porty).
export const PROPS = {
  diario: '<g transform="translate(3 6)"><g class="prop"><rect x="36" y="38" width="30" height="22" rx="2.5" fill="#fff" stroke="#2F3437" stroke-width="2"/><rect x="40" y="42.5" width="9" height="8" rx="1" fill="#D98E5D"/><path d="M52 43.5H62M52 47H62M52 50.5H59M40 55H62" stroke="#2F3437" stroke-width="1.7" stroke-linecap="round"/></g></g>',
  bandera: '<g class="prop"><path d="M58 60V20" stroke="#2F3437" stroke-width="2.6" stroke-linecap="round"/><path d="M58 21L76 27L58 34Z" fill="#6F8F74"/></g>',
  campana: '<g class="prop"><path d="M58 33C64 33 67 38 67 44V50L70 54H46L49 50V44C49 38 52 33 58 33Z" fill="#E9C46A" stroke="#2F3437" stroke-width="2.2" stroke-linejoin="round"/><circle cx="58" cy="57.5" r="2.8" fill="#2F3437"/><circle cx="58" cy="31.5" r="2" fill="#2F3437"/></g>',
  anteojos: `<g class="prop">${GLASSES}</g>`,
  barras: '<g class="prop"><rect x="50" y="34" width="6" height="25" rx="2" fill="#2F3437"/><rect x="58" y="41" width="6" height="18" rx="2" fill="#6F8F74"/><rect x="66" y="48" width="6" height="11" rx="2" fill="#B08A3E"/></g>',
  taza: '<g class="prop"><path d="M48 42H66V53A6 6 0 0 1 60 59H54A6 6 0 0 1 48 53Z" fill="#fff" stroke="#2F3437" stroke-width="2.2" stroke-linejoin="round"/><path d="M66 45H69A3.6 3.6 0 0 1 69 53H66" fill="none" stroke="#2F3437" stroke-width="2.2"/><path d="M54 37Q52 34.500 54 32M60 37Q58 34.500 60 32" fill="none" stroke="#A9A29B" stroke-width="1.8" stroke-linecap="round"/></g>',
};
export const outroHtml = (o, cta) => `<div id="flood" style="left:${(o.x ?? 540) - 1600}px;top:${(o.y ?? 1000) - 1600}px"></div><div id="floor"></div><div id="hsh"></div>${porty('hero', '', PROPS[o.prop])}
<div id="end"><h2 class="h" id="k-end">${words(o.a)} <em>${words(o.b)}</em></h2><div id="cta">${cta}</div><div id="legal">${o.legal}</div><div id="wm">Porty</div></div>`;
export const runtime = `
const tl = gsap.timeline({ paused: true });
const q = (s) => document.querySelector(s), qa = (s) => [...document.querySelectorAll(s)];
const rnd = (i) => { const s = Math.sin(i * 127.1 + 11.7) * 43758.5453; return s - Math.floor(s); };
// Título: entra palabra por palabra (o ya está en el cuadro 0) y sale desenfocado.
function T(id, a, b) { const w = '#' + id + ' .w';
  if (a > 0) tl.fromTo(w, {opacity:0, filter:'blur(6px)'}, {opacity:1, filter:'blur(0px)', duration:.13, stagger:.055, ease:'power2.out'}, a);
  if (b) tl.to(w, {opacity:0, filter:'blur(8px)', duration:.15, stagger:.012, ease:'power2.in'}, b); }
const blink = (id, ...ts) => ts.forEach(t => tl.to(id + ' .e', {attr:{ry:.5}, duration:.06, ease:'power1.in', yoyo:true, repeat:1}, t));
const look = (id, x, y, t, d = .35) => tl.to(id + ' .eyes', {x, y, duration:d, ease:'power2.inOut'}, t);
const breathe = (id, t, end) => tl.to(id + ' svg', {y:-8, duration:.7, ease:'sine.inOut', yoyo:true, repeat:Math.max(1, Math.round((end - t) / .7) - 1)}, t);
const squash = (id, t, k = 1) => tl.to(id, {scaleX:1 + .11 * k, scaleY:1 - .11 * k, duration:.09, ease:'power2.out'}, t).to(id, {scaleX:1, scaleY:1, duration:.42, ease:'back.out(2.4)'}, t + .09);
const drop = (id, t) => tl.fromTo(id, {y:-190, opacity:0, scale:.94}, {y:0, opacity:1, scale:1, duration:.62, ease:'back.out(1.25)'}, t);
// El teléfono entra desde abajo y se inclina apenas todo el tiempo; cam() mueve la cámara a lo largo de la pantalla.
function phoneIn(at) { tl.set('#phm', {opacity:0}, 0).set('#phm', {opacity:1}, at)
  .fromTo('#phw', {y:1500}, {y:0, duration:.9, ease:'expo.out'}, at)
  .fromTo('#ph', {rotationX:9, rotationY:-9}, {rotationX:1.5, rotationY:3, duration:1.3, ease:'power3.out'}, at)
  .fromTo('#ph', {scale:1}, {scale:1.035, duration:OUT.at + .8 - at, ease:'none'}, at).set('#phw', {transformOrigin:'50% 0%'}, 0)
  .to('#ph', {rotationY:-3, rotationX:0, duration:Math.max(1, OUT.at + .8 - at - 1.3), ease:'sine.inOut'}, at + 1.3); }
const cam = (y, t, d = .8) => tl.to('#phw', {y, duration:d, ease:'power3.inOut'}, t);
// Acerca la cámara al chat para que se lea.
const zoom = (y, t, s = 1.1, d = .8) => tl.to('#phw', {y, x:s > 1 ? -18 : 0, scale:s, duration:d, ease:'power3.inOut'}, t);
function outro(tl) { const t = OUT.at;
  tl.to('#disc', {opacity:0, duration:.2}, t + .1)
    .fromTo('#flood', {scale:0}, {scale:1, duration:.72, ease:'power2.inOut'}, t)
    .fromTo('#floor', {y:780}, {y:0, duration:.7, ease:'expo.out'}, t + .4).set('#scene', {opacity:0}, t + .74)
    .fromTo('#hero', {y:420, opacity:0, scaleX:.9, scaleY:1.14}, {y:0, opacity:1, scaleX:1, scaleY:1, duration:.42, ease:'power3.out'}, t + .3);
  squash('#hero', t + .72, 1);
  tl.fromTo('#hsh', {opacity:0, scaleX:.5}, {opacity:1, scaleX:1, duration:.3}, t + .5)
    .fromTo('#hero .prop', {opacity:0, x:26, y:10, rotation:18, transformOrigin:'50% 100%'}, {opacity:1, x:0, y:0, rotation:0, duration:.5, ease:'back.out(1.7)'}, t + 1.0)
    .to('#hero', {rotation:-4, duration:.35, ease:'power2.inOut'}, t + 1.15).to('#hero', {rotation:0, duration:.6, ease:'back.out(2)'}, t + 1.6)
    .to('#hero .prop', {rotation:7, duration:.22, ease:'sine.inOut', yoyo:true, repeat:3, transformOrigin:'50% 100%'}, t + 2.0);
  breathe('#hero', t + 1.0, DUR); blink('#hero', t + 1.5, t + 2.7, t + 3.9);
  tl.to('#hero .prop', {rotation:-5, duration:.4, ease:'sine.inOut', yoyo:true, repeat:3, transformOrigin:'50% 100%'}, t + 3.0);
  tl.fromTo('#k-end .w', {opacity:0, filter:'blur(6px)'}, {opacity:1, filter:'blur(0px)', duration:.13, stagger:.055, ease:'power2.out'}, t + .5)
    .fromTo('#cta', {opacity:0, filter:'blur(8px)'}, {opacity:1, filter:'blur(0px)', duration:.2}, t + .8)
    .fromTo('#legal', {opacity:0}, {opacity:1, duration:.25}, t + .9)
    .fromTo('#wm', {opacity:0, y:50}, {opacity:1, y:0, duration:.55, ease:'expo.out'}, t + .85); }
`;
