"""Elige desde qué segundo entra cada tema: que un golpe fuerte de la música caiga justo cuando Porty aterriza en el
cierre, que los demás golpes caigan cerca de lo que pasa en pantalla y que el tramo suene parejo. Deja el recorte en assets/musica/.
Uso: node sonido.mjs --eventos > ev.json && python3 alinear.py <carpeta con los temas completos> ev.json"""
import json, subprocess, sys
import numpy as np
SR, H = 22050, 256
src, ev = sys.argv[1], json.load(open(sys.argv[2]))
for n, v in ev.items():
    f = f"{src}/{v['tema'].replace(' ', '_')}.mp3"
    x = np.frombuffer(subprocess.run(['ffmpeg', '-v', 'error', '-i', f, '-ac', '1', '-ar', str(SR), '-f', 'f32le', '-'], capture_output=True).stdout, np.float32)
    S = np.abs(np.fft.rfft(np.lib.stride_tricks.sliding_window_view(x, 1024)[::H] * np.hanning(1024), axis=1))
    L = np.log1p(100 * S / S.max()); o = np.maximum(0, np.diff(L, axis=0)).sum(1); o = np.maximum(0, o - np.convolve(o, np.ones(87) / 87, 'same')); o /= o.std()
    o = np.maximum.reduce([o, np.roll(o, 1), np.roll(o, -1)])  # ±12 ms de tolerancia
    # Parejo en lo que se oye en un teléfono (de 200 Hz para arriba), sin tramos de batería sola.
    X = np.fft.rfft(x); X[:int(200 * len(x) / SR)] = 0; y = np.fft.irfft(X, len(x)).astype(np.float32)
    e = 10 * np.log10((lambda k: (k[SR // 2:] - k[:-(SR // 2)])[::H] / (SR // 2))(np.cumsum(np.pad(y ** 2, (SR // 4, SR // 4)), dtype=float)) + 1e-9)
    at = lambda s, t: o[np.minimum(((s + t) * SR / H).astype(int) if isinstance(s, np.ndarray) else int((s + t) * SR / H), len(o) - 1)]
    c = np.arange(0, min(len(x) / SR - v['dur'] - 4, 110), H / SR); key = [t for r, t, *_ in v['sfx'] if r in ('golpe', 'hoja', 'aviso', 'tarjeta', 'aire') and t < v['cierre'] - 1]
    hit = at(c, v['cierre']); mid = np.mean([at(c, t) for t in key], axis=0); flat = []; ini = []
    for s in c:
        w = e[int((s + .5) * SR / H):int((s + v['dur'] - 1) * SR / H)]; flat.append(w.std()); ini.append(-(np.percentile(w, 5) - w.mean()) + w.mean() - e[int((s + .5) * SR / H)])
    sc = np.minimum(hit, 5) + 1.0 * mid - 1.6 * np.array(flat) - .6 * np.maximum(0, np.array(ini)) + .5 * np.minimum(at(c, 0.02), 4)
    i = int(sc.argmax()); s = float(c[i])
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-ss', f'{s:.3f}', '-t', f"{v['dur'] + 1:.2f}", '-i', f, '-b:a', '192k', '-map_metadata', '-1', f"assets/musica/{v['tema'].lower().replace(' ', '-')}.mp3"])
    print(f"{n:12} {v['tema']:16} entra {s:6.2f}s  golpe en el cierre {hit[i]:.1f}  en pantalla {mid[i]:.2f} (media {o.mean():.2f})  desvío {flat[i]:.1f} dB")
