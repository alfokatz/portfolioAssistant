# "Cien puntos" · diagnóstico (HyperFrames)

Video 9:16 de 17,3 s a 60 fps. Cien puntos son la cartera; los de tecnología se encienden, suben de 30% a 52% y terminan en la fila de la app real que lo dice.

| Tiempo | Texto | Qué pasa |
|---|---|---|
| 0–2,2 s | "6 inversiones distintas. ¿Estás diversificado?" | Seis posiciones, cien puntos |
| 2,2–4 s | "Dejame mirar adentro de tus fondos." | La lupa muestra qué hay adentro |
| 4–9,2 s | "30%" → "52% en tecnología contando lo de tus fondos." | Los puntos se ordenan y llenan la grilla |
| 9,2–13 s | "Porty te marca lo que no se ve a simple vista." | Grabación real del diagnóstico |
| 13–17,3 s | "¿Qué hay adentro de la tuya?" | Los puntos se juntan y forman a Porty |

- La grabación sale de `../serie-funciones/grabar.sh diagnostico`; copiala a `assets/rec/diagnostico.mp4` (no se versiona).
- `npx --yes hyperframes@0.9.33 check` y `render -q delivery --video-frame-format png`.
- El sonido no va en el render: después corré `node sonido.mjs diagnostico` en `../serie-funciones/`.
- Salida: `docs/marketing/ads/piezas/2026-12-27/porty_diagnostico.mp4`.
- Pendiente: revisión de `porty-compliance` y el cierre cuando la app esté publicada.
- Versión en inglés: `node ingles.mjs` arma `.build/en/`; salida en `docs/marketing/ads/piezas/2026-12-27/en/porty_diagnostico.mp4`. Ver el README de `../serie-funciones/`.
