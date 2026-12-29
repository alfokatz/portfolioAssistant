# Revisión: serie de funciones (8 videos y las dos presentaciones)

## Decisiones
- Cada video arranca con una metáfora animada distinta y termina en la app: noticias que se filtran, una escalera de ahorro, un precio que se sigue con los ojos, un reloj, barras que se corren, un calendario, un amanecer y seis maneras que se vuelven índice.
- Mismo cierre en todos, con un objeto de Porty por función.
- Las grabaciones son las pantallas reales de la app, manejadas por código con precios y noticias inventados sobre activos reales (`test/screenshots/marketing_recordings_test.dart`). No son filmaciones de un celular.
- Segunda vuelta, por pedido del usuario: todos muestran a alguien preguntándole a Porty desde esa pantalla, `noticias` recorre la sección entera y `cargar` insiste en que es simple y rápido (cada manera termina con una tilde).
- Tercera vuelta: cada respuesta del chat trae una tarjeta de la app distinta (anillo de cartera, curva de ahorro, reparto, mejor y peor, gráfico de precio, avance de una meta, alerta). Ninguna respuesta dice que falta un dato, y se corrigió que NVIDIA "pesa poco": es el 12% de la cartera.
- `cargar` es más largo (26,8 s) porque muestra seis maneras. Para pauta conviene probar un corte de 15 s con tres.
- `presentacion` es para quien no conoce la app: problema, quién es Porty, tres pasos, qué se le puede preguntar, funciones y valor. No menciona la IA (pedido del usuario): dice "tu asistente de inversiones". Los títulos cargan el mensaje; las pantallas son las mismas grabaciones de los otros videos.
- Cámara del chat: mientras alguien pregunta, el teléfono queda quieto con la pregunta y el teclado a la vista. Antes la pregunta quedaba detrás del título y después el teléfono saltaba (corregido en `presentacion`, `alertas`, `noticias`, `brief` y `proactivo`).
- `presentacion_corta` (37,2 s) existe porque la larga resultaba demasiado larga: deja el problema, quién es Porty, dos preguntas, tres funciones y el cierre.
- Gráficos: las curvas eran sumas de ondas y se notaba (la comparación de Apple y Microsoft parecía un serrucho). Ahora se mueven como una acción: subas, caídas y días quietos.
- Sin avisos legales ni "Imagen ilustrativa" en pantalla, por pedido del usuario. Los cierres se acortaron: duraban más solo para que se leyera la letra chica. El riesgo está anotado abajo.

## Qué se midió
`check` sin errores; duración, cuadros por segundo, cuadros únicos, tramos quietos, volumen y pico en cada mp4 final. Hojas a 360 px miradas en los ocho.

## Qué no se verificó
- El sonido se midió (−16,5 LUFS, picos por debajo de −1,3 dB) pero nadie lo escuchó antes de entregarlo: la música se eligió con un modelo que compara audio con texto, más tempo, volumen y tonalidad.
- No se probó en un celular ni dentro de Instagram o TikTok.
- Los textos no pasaron por `porty-compliance`. Sin avisos en pantalla, es más importante: hay empresas reales con precios y noticias inventados, y funciones pagas sin aclarar el plan.

## Puntos débiles
- En la tarjeta "Tu cartera" la etiqueta "Concentración moderada" sale cortada: es así en la app.
- `presentacion` dura 1:45 porque el usuario pidió secciones más pausadas (cada función, unos 4 s) y más preguntas en el chat. Sirve para perfil fijado, web o YouTube; para redes está `presentacion_corta`, y para pauta fría convendría probar algo de 15 a 20 s. Hay pantallas detenidas a propósito (`tramos` en la escena) para que se lleguen a leer.
- `noticias` dura casi 30 s: para pauta conviene un corte más corto.
- Las respuestas del chat son texto escrito a mano, no una respuesta real del modelo.
- La letra chica de las pantallas grabadas no se lee a 360 px; el mensaje lo llevan los títulos.
- `cargar`: el resultado de eToro es una pantalla casi vacía, y el paso de iniciar sesión en eToro no se ve.
- `presentacion`, `presentacion_corta`, `alertas`, `proactivo` y `brief` muestran avisos: no publicar hasta que las notificaciones funcionen en producción.
