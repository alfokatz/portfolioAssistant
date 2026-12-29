import { H, LG, porty, phone, chatTake, chatSfx, teclas, sube } from '../kit.mjs';
const BG = '#EDE7DE', C = chatTake('plan', 5.75), rec = C.rec, B = 1330, U = 1.3, W = 190, G = 42, X = 60;
const T = [['VOO', 40, 52, '#D98E5D'], ['BND', 30, 25, '#2F3437'], ['Apple', 20, 15, '#6F8F74'], [LG('Efectivo', 'Cash'), 10, 8, '#B8A27E']];
export default {
  title: 'Plan de cartera', dur: 15.5, bg: BG, rec, data: { ASK: C.t('ask'), CARD: C.t('card') },
  css: `
#scene .h em{color:#A95F33}
.cl{position:absolute;width:${W}px;border-radius:30px 30px 10px 10px;transform-origin:50% 100%;z-index:4}
.tg{position:absolute;width:${W + 24}px;height:0;border-top:7px dashed #2F3437;z-index:6;opacity:.75}
.pc{position:absolute;width:${W + 40}px;text-align:center;font-size:62px;font-weight:700;letter-spacing:-2.6px;z-index:7}
.nm{position:absolute;width:${W + 42}px;text-align:center;top:${B + 92}px;font-size:29px;font-weight:600;letter-spacing:-.8px;color:#5F5E5B;line-height:1.15}
#gd{left:40px;right:40px;top:${B}px;height:6px;border-radius:3px;background:#D5CABC;z-index:5}
`,
  html: `${H('k1', LG('Este era tu plan.', 'This was your plan.'), LG('¿Sigue igual?', 'Is it still?'))}${H('k2', LG('Lo que sube', 'Winners grow into'), LG('pasa a pesar más.', 'a bigger slice.'))}${H('k3', LG('Y Porty te muestra', 'And Porty shows you'), LG('dónde te corriste.', 'where you drifted.'))}${H('k4', LG('¿Y ahora qué?', 'So, what now?'), LG('Preguntale.', 'Just ask.'))}${H('k5', LG('Te hace la cuenta,', 'It runs the numbers.'), LG('sin vender nada.', 'Nothing sold.'))}
<div id="all" class="a" style="inset:0">${T.map(([n, a, b, c], i) => { const h = a * 10 * U, x = X + i * (W + G);
    return `<div id="c${i}" class="cl" style="left:${x}px;top:${B - h}px;height:${h}px;background:${c}"></div><div id="t${i}" class="tg" style="left:${x - 12}px;top:${B - h - 4}px"></div><div id="p${i}" class="pc" style="left:${x - 20}px;top:${B + 14}px"><span id="n${i}">${a}</span>%</div><div class="nm" style="left:${x - 21}px">${n}</div>`; }).join('')}<div id="gd" class="a"></div></div>
${porty('peek', 'left:720px;top:1470px;width:340px;height:340px;z-index:9')}
${phone(rec, BG)}`,
  js: (tl) => {
    const A = [40, 30, 20, 10], Bb = [52, 25, 15, 8], U = 13;
    T('k1', 0, 2.45); T('k2', 2.75, 5.55); T('k3', 5.95, ASK - .1); T('k4', ASK + .1, CARD - .5); T('k5', CARD - .25, OUT.at);
    A.forEach((a, i) => { const d = (Bb[i] - a) * U;
      tl.fromTo('#c' + i, { scaleY: .72 }, { scaleY: 1, duration: .75, ease: 'back.out(1.9)' }, i * .07).fromTo('#p' + i, { y: 14 }, { y: 0, duration: .6, ease: 'back.out(2)' }, i * .07)
        .fromTo('#t' + i, { scaleX: 0, opacity: 0 }, { scaleX: 1, opacity: .75, duration: .4, ease: 'expo.out' }, .95 + i * .1);
      // El mercado las mueve: cada una a su ritmo hasta su peso de hoy; la línea punteada queda donde estaba el plan.
      const wob = [[-.35, .55], [.2, .5], [-.15, .45], [1, .9]], from = 1.55; let t = from + i * .05, last = 0;
      wob.forEach(([k, dur], j) => { const y = j === 3 ? d : (i % 2 ? -1 : 1) * k * 60 + d * j * .2, e = j === 3 ? 'back.out(1.6)' : 'sine.inOut';
        tl.to('#c' + i, { scaleY: 1 + y / (a * U), duration: dur, ease: e }, t); t += dur; last = y; });
      tl.fromTo('#n' + i, { textContent: a }, { textContent: Bb[i], duration: .9, ease: 'power2.inOut', snap: { textContent: 1 } }, 3.05 + i * .05); });
    // La que se pasó late; Porty la mira.
    tl.fromTo('#c0', { filter: 'brightness(1)', scaleX: 1 }, { filter: 'brightness(1.08)', scaleX: 1.05, immediateRender: false, duration: .22, ease: 'power2.out', yoyo: true, repeat: 5 }, 4.1).to('#p0', { scale: 1.14, color: '#A95F33', duration: .3, ease: 'back.out(2.5)' }, 4.05);
    tl.fromTo('#peek', { y: 420 }, { y: 0, duration: .7, ease: 'back.out(1.5)' }, .35); look('#peek', -6, -4, .9); look('#peek', 0, -5, 1.9); look('#peek', -7, -5, 3.3); blink('#peek', 1.6, 3.0, 4.6); squash('#peek', 4.05, 1); breathe('#peek', 1.1, 5.4);
    tl.to('#all', { y: 1500, duration: .55, ease: 'power3.in' }, 5.4).to('#peek', { y: 600, duration: .45, ease: 'power3.in' }, 5.4);
    phoneIn(5.75); cam(-170, 6.7, .6); cam(0, ASK - .35, .5); zoom(-590, ASK + .75);
  },
  sfx: [...[0, 1, 2, 3].map(i => ['nota', .12 + i * .1, 0, 3 - i]), ['libro', .3, -3], ['pop', .75], ...[0, 1, 2, 3].map(i => ['tick', .98 + i * .1]), ['desliza', 1.75], ['desliza', 2.25], ['aire', 2.6, -4], ['desliza', 2.85], ['aire', 3.2, -1], ...teclas(3.1, 7, .11, 'tick', 0), ['golpe', 3.75], ['cambio', 4.05, 2], ['pop', 4.12],
    ['aire', 5.5], ['hoja', 5.9, 3], ['desliza', 6.9], ...chatSfx(C, true), ['tarjeta', C.t('answered', -.2)], ...sube(C.t('card', 1), 3)],
  outro: { at: C.out, a: LG('Es tu plan.', `It's your plan.`), b: LG('Porty hace la cuenta.', 'Porty does the math.'), prop: 'barras' },
};
