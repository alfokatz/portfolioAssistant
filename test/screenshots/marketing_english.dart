// Las grabaciones de marketing en inglés (RECORDINGS_LANG=en): el español de
// la cartera, las noticias y el chat de ejemplo pasa por [loc]. No es una
// traducción literal: es lo que diría Porty a alguien que habla inglés.
import 'dart:io';

final recordingsInEnglish = Platform.environment['RECORDINGS_LANG'] == 'en';

/// [value] en el idioma de la grabación. Entra en mapas y listas. Un texto en
/// español sin versión en inglés corta la toma en vez de colarse.
T loc<T>(T value) => recordingsInEnglish ? _loc(value) as T : value;

Object? _loc(Object? v) => switch (v) {
  String s => _text(s),
  Map<String, Object?> m => <String, Object?>{
    for (final e in m.entries) e.key: _loc(e.value),
  },
  Map m => {for (final e in m.entries) e.key: _loc(e.value)},
  List<String> l => <String>[for (final x in l) _text(x)],
  List l => <Object?>[for (final x in l) _loc(x)],
  _ => v,
};

String _text(String s) {
  final en = _english[s];
  if (en == null && RegExp('[áéíóúñ¿¡]').hasMatch(s)) {
    throw StateError('sin versión en inglés: "$s"');
  }
  return en ?? s;
}

const _english = {
  'es': 'en',
  'Martín': 'Alex',
  'Diario de ejemplo': 'Sample News',
  'Canal de ejemplo': 'Sample Channel',
  'Nota de ejemplo': 'Sample story',
  'Tecnología': 'Technology',
  'EFECTIVO': 'CASH',

  // Noticias
  'NVIDIA presentó un chip nuevo para inteligencia artificial':
      'NVIDIA unveils a new chip for artificial intelligence',
  'Microsoft suma más funciones de IA a sus programas':
      'Microsoft adds more AI features to its software',
  'Qué cambió en el S&P 500, el índice que sigue VOO':
      'What changed in the S&P 500, the index VOO tracks',
  'Qué tiene adentro un fondo como XLK': "What's inside a fund like XLK",
  'Tasas de interés': 'Interest rates',
  'El banco central mantuvo la tasa sin cambios.':
      'The central bank left rates unchanged.',
  'Los bonos casi no se movieron después del anuncio.':
      'Bonds barely moved after the announcement.',
  'Acciones de EE. UU.': 'US stocks',
  'Acciones tecnológicas': 'Tech stocks',
  'Petróleo': 'Oil',
  'El mercado subió un poco, con las tecnológicas adelante.':
      'The market edged higher, with tech leading the way.',
  'Qué son las tasas y por qué importan':
      'What interest rates are and why they matter',
  'La nota cuenta para qué sirve el chip nuevo: lo usan los centros '
          'de datos donde funcionan los programas de inteligencia '
          'artificial.':
      'The story explains what the new chip is for: it goes into the data '
      'centers that run artificial intelligence software.',
  'La nota repasa las funciones de inteligencia artificial que '
          'Microsoft fue sumando a los programas que ya vende, y qué '
          'espera ganar con eso.':
      'The story covers the artificial intelligence features Microsoft has '
      'been adding to the software it already sells, and what it hopes to '
      'gain from them.',
  'La nota cuenta que entraron y salieron empresas del índice que '
          'sigue VOO. El fondo se ajusta solo cuando eso pasa.':
      'The story says some companies joined and others left the index VOO '
      'tracks. The fund adjusts by itself when that happens.',
  'Subió el día que presentó un chip nuevo.':
      'It rose the day it unveiled a new chip.',
  'Sumó funciones de IA a sus programas.':
      'It added AI features to its software.',
  'NVIDIA (NVDA) presentó un chip nuevo para inteligencia artificial':
      'NVIDIA (NVDA) unveils a new chip for artificial intelligence',
  'Lo usan los centros de datos donde funcionan los programas de IA.':
      'It goes into the data centers that run AI software.',
  'Más fábricas de autos eligen las computadoras de NVIDIA (NVDA)':
      'More carmakers choose NVIDIA (NVDA) computers',
  'Las van a usar en modelos que salen el año que viene.':
      "They'll use them in models coming out next year.",
  'Microsoft (MSFT) suma más funciones de IA a sus programas':
      'Microsoft (MSFT) adds more AI features to its software',
  'Llegan primero a las empresas que ya son clientes.':
      'Existing business customers get them first.',

  // Informe semanal
  'Subió en la semana en que presentó un chip nuevo.':
      'It rose in the week it unveiled a new chip.',
  'Presentó un chip nuevo': 'New chip unveiled',
  'Aflojó en una semana en la que subió más la tecnología.':
      'It slipped in a week when tech did better.',
  'Tu cartera subió parecido al mercado. Lo que más sumó fue NVDA.':
      'Your portfolio rose about as much as the market. NVDA added the most.',
  'Qué es un reporte de resultados': 'What an earnings report is',
  'Cada trimestre las empresas cuentan cuánto vendieron y ganaron. '
          'El precio puede moverse ese día.':
      'Every quarter, companies share how much they sold and earned. '
      'The price can move that day.',

  // Metas
  'Viaje': 'Trip to Japan',
  'Notebook': 'New laptop',
  'Fondo de emergencia': 'Emergency fund',

  // Traer la cartera
  '10 VOO, 2000 dólares en QQQ y 5 de NVDA':
      '10 VOO, 2000 dollars in QQQ and 5 of NVDA',
  'captura.png': 'screenshot.png',
  'posiciones.csv': 'positions.csv',

  // Lo que se toca
  '¿Cómo me afecta?': 'How does it affect me?',
  'Crear alerta': 'Create alert',
  'Te falta poco para': "You're close to",
  'Conectar eToro': 'Connect eToro',
  'Otro bróker': 'Another broker',
  'Una captura de pantalla': 'A screenshot',
  'Un archivo de tu bróker': 'A file from your broker',
  'Importar 5 posiciones': 'Import 5 holdings',
  'Escribilo o decilo': 'Write it or say it',
  'Que lo lea Porty': 'Let Porty read it',

  // Preguntas
  '¿Y si ahorro \$300 por mes?': 'What if I save \$300 a month?',
  'Avisame si NVDA llega a 200': 'Tell me if NVDA hits 200',
  '¿Cómo viene mi cartera?': 'How is my portfolio doing?',
  '¿Qué pasó con NVIDIA?': "What's going on with NVIDIA?",
  'Analizame Microsoft': 'Break down Microsoft for me',
  'Comparame Apple y Microsoft': 'Compare Apple and Microsoft',
  '¿Cómo reparto \$500 de aporte?': 'How do I split a \$500 deposit?',
  'Resumime la semana en dos líneas': 'Sum up my week in two lines',

  // Respuestas
  'NVDA es el 12% de tu cartera, y además está adentro de VOO y '
          'de XLK. Por eso, si se mueve por esta noticia, lo vas a notar.':
      "NVDA is 12% of your portfolio, and it's also inside VOO and XLK. So if "
      "this news moves it, you'll notice.",
  'Tu cartera': 'Your portfolio',
  'Llegás un mes antes. Te armé la cuenta para que veas cómo '
          'crece, y la podés ajustar acá mismo.':
      "You'd get there a month early. Here's how it adds up, and you can "
      'adjust it right here.',
  'Dale. Confirmá y te aviso cuando llegue, así no tenés que '
          'estar mirando.':
      "Sure. Confirm it and I'll let you know when it gets there, so you "
      "don't have to keep checking.",
  'Viene en positivo desde que compraste. VOO es la que más pesa y KO, '
          'la única que está abajo.':
      "It's up since you bought. VOO is your biggest holding, and KO is the "
      'only one in the red.',
  'Presentó un chip nuevo para inteligencia artificial. Es el 12% de tu '
          'cartera, así que te toca de cerca.':
      "It unveiled a new chip for artificial intelligence. It's 12% of your "
      'portfolio, so this one matters to you.',
  'Te armé un resumen de Microsoft con lo más importante.':
      "Here's Microsoft at a glance, with what matters most.",
  'Vende programas y servicios en la nube a empresas de todo el mundo, y gana bien con lo que factura.':
      'It sells software and cloud services to businesses worldwide, and it '
      'keeps a healthy share of its sales as profit.',
  'Le quedan 36 de cada 100 dólares que vende.':
      'It keeps \$36 of every \$100 it sells.',
  'Paga un dividendo chico: 0,7% por año.':
      'It pays a small dividend: 0.7% a year.',
  'Está gastando mucho en inteligencia artificial.':
      "It's spending heavily on artificial intelligence.",
  'Pagás 32 veces lo que gana por año.':
      'You pay 32 times what it earns in a year.',
  'De cada 100 dólares que vende, le quedan 36.':
      'Out of every \$100 in sales, it keeps \$36.',
  'Gana 33 dólares por cada 100 de sus accionistas.':
      'It earns \$33 for every \$100 of shareholder money.',
  'En el último año subieron las dos, y Microsoft un poco más que Apple.':
      'Both went up over the past year, Microsoft a little more than Apple.',
  'Para acercarte a tu plan, sin vender nada: va a lo que '
          'hoy está por debajo de lo que elegiste.':
      'To move back toward your plan without selling anything, it goes to '
      "whatever is below the target you set.",
  'Tu cartera subió 1.2%, un poco más que el S&P 500. NVDA fue '
          'la que más sumó, y KO la más floja.':
      'Your portfolio rose 1.2%, a bit more than the S&P 500. NVDA helped '
      'the most, and KO was the weakest.',
  'esta semana': 'this week',
  'Te sumó: NVDA es el 12% de tu cartera y fue lo que más la '
          'movió hoy. Mirá cómo viene.':
      'It helped: NVDA is 12% of your portfolio and moved it the most today. '
      "Here's how it's been doing.",
  '¡Muy poco! Ya juntaste el 93% y vas a tiempo: con tu '
          'próximo aporte llegás.':
      "Almost there! You've saved 93% and you're on schedule: your next "
      'deposit gets you over the line.',
};
