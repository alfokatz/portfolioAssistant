import { phone, LG } from './kit.mjs';
// Piezas compartidas por la presentación larga y la corta.
const trazo = 'fill="none" stroke="currentColor" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"';
const ICONOS = ['<circle cx="28" cy="28" r="15"/><path d="M39 39L52 52"/>', '<path d="M12 14H44V50H16A4 4 0 0 1 12 46ZM44 24H52V46A4 4 0 0 1 44 46M20 24H36M20 33H36M20 41H30"/>', '<path d="M18 54V11L48 20L18 30"/>', '<path d="M15 52V30M32 52V12M49 52V38"/>', '<path d="M32 11C22 11 18 18 18 27V37L13 45H51L46 37V27C46 18 42 11 32 11ZM27 52H37"/>', '<circle cx="32" cy="32" r="10"/><path d="M32 9V14M32 50V55M9 32H14M50 32H55M16 16L19 19M45 45L48 48M48 16L45 19M19 45L16 48"/>', '<path d="M12 16H52V52H12ZM12 27H52M22 10V20M42 10V20"/>'];
const up = 'M6 70L22 58L34 66L50 50L64 56L80 34L92 44L106 40L122 60L136 52L150 30L164 38L180 22L194 28L212 12L234 16', dn = 'M6 14L20 22L32 12L48 30L60 24L76 44L90 34L104 40L120 26L134 46L150 58L164 50L180 66L196 58L214 74L234 70';
// El lío del principio: pedacitos sueltos de apps, gráficos y titulares.
const LIO = [`<svg viewBox="0 0 240 84"><path d="${dn}" stroke="#A8433E"/></svg><b style="color:#A8433E">−2.4%</b>`, '<i></i><i></i><i class="s"></i><u>' + LG('Qué mira el mercado hoy', 'What to watch today') + '</u>', '<b class="q">' + LG('¿?', '?') + '</b>', `<svg viewBox="0 0 240 84"><path d="${up}" stroke="#4F7355"/></svg><b style="color:#4F7355">+1.1%</b>`, '<i></i><i class="s"></i><u>' + LG('Habló el banco central', 'The central bank speaks') + '</u>', '<u class="big">App 1</u><i></i><i class="s"></i>', '<u class="big">App 2</u><i></i><i class="s"></i>', '<u class="big">Excel</u><i></i><i></i>'];
export const css = `
#scene .h em{color:#A95F33}
.sc{position:absolute;inset:0;overflow:hidden} .sc video{position:absolute;left:0;top:0;width:820px;height:1784px}
#phw{top:560px} #phm{height:556px}
.lio{position:absolute;left:0;top:0;width:330px;min-height:180px;padding:26px 28px;background:#fff;border:2px solid #E8E1D9;border-radius:34px;box-shadow:0 18px 44px rgba(70,50,35,.12);z-index:5}
.lio svg{display:block;width:100%;height:92px} .lio path{fill:none;stroke-width:7;stroke-linecap:round;stroke-linejoin:round} .lio b{display:block;font-size:44px;letter-spacing:-1.4px;margin-top:4px} .lio .q{font-size:110px;line-height:130px;text-align:center;color:#C27443;margin:0}
.lio i{display:block;height:14px;border-radius:7px;background:#ECE6DF;margin:12px 0} .lio .s{width:60%} .lio u{display:block;text-decoration:none;font-size:30px;font-weight:600;line-height:1.2;letter-spacing:-.6px;margin-top:12px} .lio .big{font-size:44px;font-weight:700;margin:0 0 16px}
.dd{position:absolute;padding:24px 34px;background:#2F3437;color:#fff;font-size:42px;font-weight:600;letter-spacing:-1.1px;border-radius:40px 40px 40px 10px;white-space:nowrap;z-index:12}
.st{position:absolute;top:446px;height:84px;border-radius:42px;background:#fff;border:2px solid #E8DACD;z-index:31;font-size:32px;font-weight:700;letter-spacing:-.7px;line-height:80px;white-space:nowrap;text-align:center;color:#5F5E5B} .st i{position:absolute;inset:-2px;border-radius:42px;background:#2F3437;opacity:0} .st span{position:relative}
.fx{position:absolute;top:444px;width:94px;height:94px;z-index:31} .fx i{position:absolute;inset:0;border-radius:28px;background:#fff;border:2px solid #E8DACD} .fx .o{background:#D98E5D;border-color:#D98E5D;opacity:0} .fx svg{position:absolute;left:19px;top:19px;width:56px;height:56px} .fx .w{color:#fff;opacity:0}
.ga{position:absolute;left:60px;width:870px;height:150px;background:#fff;border:2px solid #ECE3DA;border-radius:44px;box-shadow:0 18px 44px rgba(70,50,35,.10);font-size:46px;font-weight:700;letter-spacing:-1.5px;line-height:146px;padding-left:158px;z-index:12;white-space:nowrap} .ga svg{position:absolute;left:36px;top:33px;width:80px;height:80px}
`;
export const lioHtml = LIO.map((h, i) => `<div class="lio" id="l${i}">${h}</div>`).join('');
export const globos = (id, lista) => lista.map(([d, x, y], i) => `<div class="dd" id="${id}${i}" style="left:${x}px;top:${y}px">${d}</div>`).join('');
export const icono = (id, x, k) => `<div class="fx" id="${id}" style="left:${x}px"><i></i><i class="o"></i>${['', 'w'].map(c => `<svg class="${c}" viewBox="0 0 64 64"><g ${trazo}>${ICONOS[k]}</g></svg>`).join('')}</div>`;
// Tomas seguidas: [toma, tramos [desde, hasta, pausa], título, línea de acento]. En la número `corte` hay un hueco de `x` segundos sin teléfono.
export const tomas = (W, desde, corte, x) => { let t = desde; const R = W.map(([clip, tramos, a, b], i) => { if (i === corte) t += x;
  const dur = tramos.reduce((s, [p, q, z]) => s + q - p + z, 0), r = { clip, tramos, file: `t${i}`, a, b, at: +t.toFixed(2), dur: +dur.toFixed(2) }; t += dur; return r; }); return [R, +t.toFixed(2)]; };
export const telefono = (R, bg) => phone(R[0], bg).replace(/<video[\s\S]*?<\/video>/, R.map((r, i) => `<div class="sc" id="v${i}"><video id="rec${i}" class="clip" src="assets/rec/${r.file}.mp4" muted playsinline data-start="${i ? (r.at - .05).toFixed(2) : r.at}" data-duration="${(r.dur + (i ? .05 : 0) + .55).toFixed(2)}" data-media-start="0" data-track-index="${2 + i % 2}"></video></div>`).join(''));
// Animaciones compartidas: van dentro de la página (build.mjs las deja en LIB).
export const lib = () => ({
  // Todo suelto, moviéndose cada uno por su lado; en `C` lo chupa Porty.
  lio(C) { const L = [[70, 520, -9], [560, 480, 7], [330, 720, -4], [640, 790, 10], [60, 860, 6], [380, 1000, 5], [700, 1100, -7], [70, 1160, -6]];
    L.forEach(([x, y, r], i) => { const k = i % 2 ? 1 : -1;
      tl.fromTo('#l' + i, { x: x - k * 34, y: y + 26, rotation: r - 3 * k, scale: .92 }, { x: x + k * 20, y: y - 18, rotation: r + 3 * k, scale: 1, duration: C / 2, ease: 'sine.inOut' }, 0)
        .to('#l' + i, { x: x - k * 14, y: y + 14, rotation: r - 2 * k, duration: C / 2 - .05, ease: 'sine.inOut' }, C / 2)
        .to('#l' + i, { x: 375, y: 1090, rotation: r * 6, scale: .06, duration: .5, ease: 'power3.in' }, C - .05 + i * .035).to('#l' + i, { opacity: 0, duration: .05 }, C + .42 + i * .035); }); },
  globo(id, a, out) { tl.fromTo(id, { opacity: 0, scale: .5, y: 50, transformOrigin: '10% 100%' }, { opacity: 1, scale: 1, y: 0, duration: .45, ease: 'back.out(1.9)' }, a).to(id, { y: -12, duration: .7, ease: 'sine.inOut', yoyo: true, repeat: Math.max(0, Math.floor((out - a - .5) / .7) - 1) }, a + .5).to(id, { y: -900, opacity: 0, duration: .4, ease: 'power3.in' }, out); },
  fila(id, k, a, out) { for (let i = 0; i < k; i++) tl.fromTo(id + i, { opacity: 0, y: 60 }, { opacity: 1, y: 0, duration: .4, ease: 'back.out(1.6)' }, a + i * .06).to(id + i, { opacity: 0, y: -30, duration: .2, ease: 'power2.in' }, out + i * .02); },
  prende(id, a, b) { tl.to(id + ' i', { opacity: 1, duration: .12 }, a).to(id + ' span', { color: '#ffffff', duration: .12 }, a).fromTo(id, { scale: 1 }, { scale: 1.07, duration: .18, yoyo: true, repeat: 1, ease: 'power2.out', immediateRender: false }, a); if (b) tl.to(id + ' i', { opacity: 0, duration: .12 }, b).to(id + ' span', { color: '#5F5E5B', duration: .12 }, b); },
  // Un teléfono con todas las tomas: se inclina de a poco y cada una empuja a la anterior, salvo en el `corte`.
  pasar(R, corte) { const G = .45, n = R.length;
    R.forEach((r, i) => tl.fromTo('#phw', { rotation: i % 2 ? .9 : -.9 }, { rotation: i % 2 ? -.9 : .9, duration: r.dur + (i === n - 1 || i === corte - 1 ? .5 : 0), ease: 'none', immediateRender: i === 0 }, r.at));
    R.forEach((r, i) => { if (i && i !== corte) tl.fromTo('#v' + i, { x: 820 }, { x: 0, duration: G, ease: 'power3.inOut' }, r.at).to('#v' + (i - 1), { x: -820, duration: G, ease: 'power3.inOut' }, r.at); });
    tl.set('#v' + corte, { x: 820 }, 0).set('#v' + (corte - 1), { x: -820 }, R[corte].at - .06).set('#v' + corte, { x: 0 }, R[corte].at - .06); },
  // Cámara fija para todo el chat: la pregunta y el teclado se ven siempre, sin subir ni bajar.
  chat(t) { tl.to('#phw', { y: -265, scale: .9, duration: .6, ease: 'power3.inOut' }, t); },
  // El teléfono baja y vuelve Porty (hasta `fin`, cuando el teléfono sube de nuevo).
  corte(Q, fin) { tl.to('#phw', { y: 1700, duration: .5, ease: 'power3.in' }, Q - .05).set('#phm', { opacity: 0 }, Q + .46).fromTo('#yo', { y: 1150 }, { y: 100, duration: .6, ease: 'back.out(1.3)', immediateRender: false }, Q + .4); squash('#yo', Q + 1, 1);
    tl.to('#yo', { y: 1150, duration: .5, ease: 'power3.in' }, fin - .4).set('#phw', { scale: 1 }, fin - .06).set('#phm', { opacity: 1 }, fin - .05).to('#phw', { y: 0, duration: .8, ease: 'expo.out' }, fin - .02); },
});
