# Plan de tracción de Porty: primeros usuarios con US$100 por mes

Fecha: 2026-12-29 · Estado: propuesta para aprobar.
Reemplaza la estrategia de `2026-11-11-campana-lanzamiento.md` (público, canales, fases y presupuesto). De ese documento siguen vigentes los mensajes permitidos y prohibidos (§5) y los riesgos (§10).

> Nada se publica, se manda ni se paga sin OK del usuario. Los textos del §7 pasaron una primera revisión con la guía de compliance, no la de un abogado.

## 1. La estrategia en cinco líneas

1. **Un solo público al principio:** gente que habla español e invierte **en dólares** (acciones y ETFs de EE. UU., cripto) desde eToro, Interactive Brokers, Binance o similares.
2. **Un solo gancho:** *"¿Tenés 6 inversiones distintas o 6 veces la misma?"* Es una pregunta sobre su cartera, no una lista de funciones.
3. **Un solo motor:** conversaciones uno a uno y en comunidades, hechas por el fundador con su nombre. Los primeros 100 usuarios se consiguen a mano.
4. **Los lanzamientos son picos, no el motor:** Product Hunt, Reddit y la nominación a Apple se concentran en dos semanas, con la app ya probada.
5. **Los US$100 aceleran lo que ya funcionó.** Antes de que se pueda descargar la app, el gasto es cero.

## 2. Qué estaba mal en la campaña anterior

| Decía | Problema | Ahora |
|---|---|---|
| Público: Argentina y Uruguay, con CEDEARs | La app valúa todo en dólares y no guarda la moneda (§3). Es el público con peor primera experiencia | Quien invierte en dólares, en cualquier país de habla hispana (puede ver el total en su moneda: eso sí funciona) |
| Juntar 1.000 inscriptos en la lista de espera | La lista de espera **ya no existe**: se sacó (`20261113000100_landing_store_clicks.sql`) y el alta responde 410 | Prueba beta directa |
| 10 canales, 7 piezas por semana, 30 creadores y 15 periodistas | Es trabajo para un equipo. Una persona hace todo a medias | 2 canales fijos y una ventana de lanzamiento |
| "Porty está atento y te avisa" como mensaje principal | Depende de que los avisos funcionen en producción; hoy no se puede prometer | El gancho del diagnóstico, que es gratis y funciona sin avisos |
| Comunidades argentinas de Reddit como canal | r/merval prohíbe la publicidad y la autopromoción | Tabla del §5, con lo que permite cada lugar |
| Redes sociales con prioridad alta desde el día 1 | Una cuenta nueva con 0 seguidores tarda meses | Vidriera: 2 videos por semana, ya hechos |

## 3. Antes de difundir: tres condiciones

1. **Que se pueda bajar.** El release 1 tiene bloqueantes abiertos en `docs/ops/2026-11-05-release-1-checklist.md` (puede estar desactualizado). Mandar tráfico a "Próximamente" es quemar la única primera impresión en cada comunidad.
2. **No hablarle todavía al que tiene CEDEARs o ETFs europeos en euros.** `PortfolioCalculator.summarize` suma los valores sin mirar la moneda, y la importación solo avisa "Yo muestro todo en dólares: revisá esos precios". Con `GGAL.BA` en pesos, el total sale mal. Con un CEDEAR cargado como `AAPL`, se cuenta como acción entera aunque represente una fracción. El cambio de moneda de la app **no lo corrige**: convierte para mostrar un total que ya se tomó como dólares (`DisplayMoney`). Probado con el cálculo real: 10 AAPL a US$200 más 100 `GGAL.BA` a AR$7.000 da "US$702.000", y al pasarlo a pesos se multiplica otra vez por el dólar. El caso del CEDEAR cargado como `AAPL` se leyó en el código y falta probarlo importando un extracto.
   Arreglarlo **abre Argentina**, donde ya compiten Vesty y Rendi. Es una decisión de producto, no de marketing.
3. **Saber de dónde vino cada uno.** La landing ya guarda el UTM y el clic a la tienda. Falta usar links de campaña de App Store Connect y Play Console, y conviene sumar una pregunta opcional al registrarse: "¿Cómo conociste Porty?".

## 4. El motor: "Radiografía de tu cartera"

**Qué es.** Alguien te pasa sus inversiones y porcentajes, **nunca los montos**. Las cargás en Porty y le devolvés una captura: cómo está repartida, qué empresas se repiten adentro de sus ETFs, cuánto pesa la posición más grande.

**Por qué puede funcionar.** Da algo útil antes de pedir nada, muestra el producto haciendo su trabajo y le enseña al fundador qué entiende y qué no el usuario. Es la misma idea del video que más gustó.

**Cómo se hace, semana a semana:**
- 5 personas por semana al principio: conocidos que invierten, después sus conocidos, después comunidades que lo permitan.
- Llamada o chat de 15 minutos con las primeras 20. Mirarlas cargar su cartera **sin ayudar**.
- Al final, una sola pregunta: "¿A quién más le serviría?".
- Con permiso por escrito, el caso se convierte en post, sin nombre ni montos.

**Límite que no se cruza.** Se describe la composición. Nunca "vendé esto", "te falta aquello" ni "estás bien o mal": eso ya es opinar sobre las inversiones de una persona concreta. Si preguntan qué comprar: "Eso no te lo puedo decir; sí te puedo mostrar cómo está repartida hoy".

**Segundo paso, solo si hay demanda.** Si 10 desconocidos la piden en 4 semanas, vale la pena una versión web sin registro: escribís tus ETFs y ves qué se repite. Serviría para Google, foros y Product Hunt. Ya existe competencia en español ([My Finance Tools](https://myfinancetools.io/es/etf-overlap-tool/)), así que no se construye por las dudas.

## 5. Dónde estar y con qué permiso

Las reglas de Reddit salen de guías de terceros de fines de 2026, no de cada subreddit: **hay que abrir la barra lateral y confirmarlas antes de publicar.**

| Lugar | ¿Se puede mostrar Porty? | Qué hacer | Cuándo |
|---|---|---|---|
| Conocidos, WhatsApp, LinkedIn y X del fundador | Sí | Radiografías, contar qué se aprende | Ya |
| [r/alphaandbetausers](https://okara.ai/blog/subreddits-that-allow-self-promotion) (54 mil) | Sí, con versión para probar; no listas de espera | Buscar testers en inglés | Con beta pública |
| [r/SideProject](https://okara.ai/blog/subreddits-that-allow-self-promotion) (914 mil) | Sí | Historia de cómo se hizo; son creadores, no inversores | Lanzamiento |
| [r/iosapps](https://okara.ai/blog/subreddits-that-allow-self-promotion) (133 mil) | Una vez cada 30 días, con 10 de karma ahí y avisando que es tuya | Juntar karma desde ahora | Lanzamiento |
| [r/droidappshowcase](https://rankhog.com/subreddits/droidappshowcase) (29 mil) | Una vez por semana | Post corto con video | Android público |
| [r/uruguay](https://rankhog.com/subreddits/uruguay) (265 mil) | Con la etiqueta "Hecho en UY" y si no es solo para atraer clientes | Solo si aplica; pedir OK a moderadores y contar la historia | Lanzamiento |
| r/eToro, r/portfolios, r/SpainFIRE, r/inversiones | No está claro | Pedir permiso con el mensaje del §7 | 2 semanas antes |
| [r/merval](https://rankhog.com/subreddits/merval), [r/investing](https://rankhog.com/subreddits/investing), [r/stocks](https://rankhog.com/subreddits/stocks), [r/interactivebrokers](https://rankhog.com/subreddits/interactivebrokers) | **No.** En r/investing es expulsión permanente | Leer y responder dudas, sin nombrar Porty | Nunca promocionar |
| [Rankia](https://www.rankia.com/rankia/aviso-legal) | **No**: prohíbe promocionar sitios y campañas comerciales | Participar sin promocionar, o proponerles una nota | Tras el lanzamiento |
| Grupos de Discord y Telegram de inversores | Depende del administrador | Escribirle al administrador, nunca pegar un link | Con beta |
| Product Hunt | Sí | Ver abajo | Lanzamiento |
| [Nominación a Apple](https://developer.apple.com/app-store/getting-featured/) | Sí, sin costo | Mandarla entre 2 semanas y 3 meses antes | Apenas haya fecha |

**Product Hunt, sin ilusiones.** En 2026 la categoría inversiones tuvo 32 productos lanzados, con resultados muy dispares: [Portfolio Lab](https://www.producthunt.com/posts/portfolio-lab-2) 294 puntos y puesto 2 del día; [Wealthfolio](https://www.producthunt.com/posts/wealthfolio-2) 92 y puesto 15; [Stated](https://www.producthunt.com/posts/stated-2) 78 y puesto 28. Los puntos no son usuarios. Sirve para tener opiniones, un enlace y los primeros usuarios en inglés; no va a traer al inversor hispano. **Se lanza una vez, con la app pública y la versión en inglés pulida.** Se avisa a conocidos que ya la usan y se les pide opinión, no votos.

**Creadores chicos.** Cinco, no treinta: de 2 mil a 30 mil seguidores, que enseñen a invertir a largo plazo y no vendan señales. Primero acceso y charla. Si hay pago o beneficio, se declara como publicidad.

## 6. Calendario y plata

**L** es el día en que la app se puede descargar.

| Etapa | Qué se hace | Horas por semana | Gasto en ads |
|---|---|---|---|
| **Beta** (desde ahora hasta L, mínimo 4 semanas) | 5 radiografías por semana · beta con 20 a 30 personas · karma genuino en r/iosapps · nominación a Apple. En Android, si la cuenta es personal y nueva, Google exige [12 testers durante 14 días seguidos](https://support.google.com/googleplay/android-developer/answer/14151465) | 6 | US$0 |
| **Lanzamiento** (L a L+14 días) | Día 1: beta y conocidos. Día 3: r/iosapps. Día 5: comunidades que dijeron que sí. Día 8: Product Hunt, martes a jueves. Día 10: r/SideProject. Responder todo el mismo día | 12 | US$50 |
| **Repetir** (L+2 a L+12 semanas) | 5 radiografías y 2 videos por semana · 1 nota por semana en la web con una duda real · 1 creador por mes | 6 | US$100 por mes |

Los días van separados a propósito: si se publica todo junto, no se sabe qué funcionó ni hay tiempo para responder.

**Los US$100:**

| Mes | Uso | Se corta si |
|---|---|---|
| 1 | US$50 en Apple Ads (búsquedas exactas de "cartera de inversiones", "portfolio tracker" y "Porty") y US$50 para impulsar el video que mejor anduvo sin pagar | Gastó US$15 sin instalaciones |
| 2 | US$100 a **un** creador chico, con link propio, o al canal que ganó en el mes 1 | Menos de 10 carteras cargadas |
| 3 en adelante | Todo al que dé la **cartera cargada** más barata | Supera US$2,50 por cartera cargada dos semanas seguidas |

El tope de US$2,50 es un supuesto de partida: se recalcula con las primeras ventas. No se reparte en cuatro plataformas ni se usa Google App Campaigns con este monto. En Meta, España figura entre los países que exigen verificar al anunciante financiero; Argentina, Uruguay y México no aparecen en la [lista consultada](https://yammlabs.com/financial-ads-verification-by-country/), pero hay que confirmarlo en la cuenta.

**Videos ya hechos que se pueden usar sin avisos funcionando:** diagnóstico (primero), cargar, noticias, plan, metas y semanal. Las dos presentaciones, alertas, proactivo y brief esperan a que los avisos funcionen en producción.

## 7. Textos listos para adaptar

**Mensaje uno a uno**
> Hola, [nombre]. Estoy haciendo Porty, una app para entender tu cartera. ¿Me pasás qué inversiones tenés y qué porcentaje es cada una, sin montos? Te devuelvo cómo está repartida y qué empresas se repiten adentro de tus ETFs. No te voy a decir qué comprar ni qué vender. Lo que me sirve a mí es saber qué no se entiende.

**Permiso a moderadores (ES)**
> Hola. Soy quien hace Porty, una app para ver y entender tu cartera. Me gustaría compartirla y pedir críticas, diciendo que es mía y que tiene planes pagos. ¿Lo permiten? Si no, ningún problema, no publico.

**Asking moderators (EN)**
> Hi. I'm the maker of Porty, an app to see and understand your portfolio. I'd like to share it and ask for criticism, saying up front that it's mine and that it has paid plans. Is that allowed here? If not, no problem, I won't post.

**r/iosapps (EN)**
> **I made Porty, an app that shows what you actually own inside your ETFs**
> I'm the developer. I own a few ETFs and couldn't tell how much they overlapped, so I built this. You add your portfolio with a screenshot, a file or by hand, and it shows how it's split and which companies repeat across your funds. You can also ask it questions about your portfolio.
> What it doesn't do: it doesn't trade and it doesn't tell you what to buy. It values everything in US dollars, so it isn't a good fit yet if you hold assets priced in other currencies. It uses AI and can make mistakes. Free to download, some features need a paid plan.
> What was confusing the first time you opened it?

La frase "I own a few ETFs and couldn't tell how much they overlapped" se usa **solo si es cierta**; si no, va la historia real.

**Product Hunt**
> Tagline: *See what you really own across your investments*
> First comment: Hi, I'm the maker. Most portfolio apps show you more charts. I wanted the opposite: open it, understand how your money is split, get on with your day. Porty shows which companies repeat inside your funds and answers questions about your own portfolio. It uses AI and can make mistakes; it never trades and it isn't financial advice. Tell me where it falls short.

**Creador**
> Hola, [nombre]. Me gustó [video concreto]. Hago Porty, una app para entender cómo está repartida tu cartera. ¿Te la muestro 15 minutos y me decís qué le falta? No te pido que publiques nada.

**Revisión de compliance de estos textos:** ok con cambios ya aplicados. No nombran activos, no prometen resultados, dicen quién habla y que hay planes pagos. Pendiente del abogado: la radiografía hecha a mano para personas concretas y el uso de marcas de brókers.

## 8. Cómo sabemos si funciona

**Número que manda: carteras cargadas por semana.** Descargas, votos y seguidores no cuentan.

| Momento | Meta (objetivo, no pronóstico) | Si no se llega |
|---|---|---|
| Fin de la beta | 20 carteras cargadas; 10 personas vuelven en la segunda semana sin que se les recuerde | No lanzar: arreglar el producto |
| L+2 semanas | 150 instalaciones, 60 carteras cargadas | Si hay instalaciones y no carteras, el problema es la carga |
| L+6 semanas | 15 carteras nuevas por semana sin contar lanzamientos | Cambiar de gancho o de público, uno por vez |
| L+12 semanas | 300 carteras acumuladas y 5 a 10 personas que pagan | Volver a pensar público y precio |

Todos los viernes, 20 minutos: de dónde vino cada cartera, qué se repite y qué se deja de hacer.

## 9. Qué puede hacer fallar este plan

- **Que el fundador no tenga las 6 horas semanales.** Es lo que más pesa: el plan depende de conversaciones, y no se delegan.
- **Que el solapamiento interese una vez y nada más.** Trae gente, pero no asegura que vuelva. Por eso se mide la segunda semana.
- **Que quien invierte en dólares ya use la app de su bróker y le alcance.** Se pregunta en las primeras 20 charlas.
- **Mostrar la app con números equivocados.** Un total mal calculado contado en un foro cuesta más que cualquier anuncio.

## 10. Próximos cinco pasos

1. Decidir el público: hispanos que invierten en dólares, o arreglar primero pesos y CEDEARs.
2. Anotar 20 personas conocidas que inviertan en dólares y escribirles a las primeras 5.
3. Poner al día el checklist del release y fijar una fecha tentativa de L.
4. Crear las cuentas de Reddit y Product Hunt con nombre real y participar sin promocionar.
5. Preparar la nominación a Apple cuando haya fecha.
