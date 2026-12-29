import 'dart:math' as math;

/// Una curva de precios de ejemplo que se mueve como una de verdad: un paso al
/// azar por día (siempre los mismos, por [seed]) con subas, caídas y días
/// quietos, que pasa justo por cada `(día, valor)` de [knots].
///
/// [vol] es lo que se mueve en un día típico (.01 = 1 %).
List<double> marketPath({
  required int seed,
  required double vol,
  required List<(int, double)> knots,
}) {
  final random = math.Random(seed);
  double gauss() =>
      math.sqrt(-2 * math.log(1 - random.nextDouble())) *
      math.cos(2 * math.pi * random.nextDouble());
  final path = [knots.first.$2];
  for (var k = 1; k < knots.length; k++) {
    final (from, a) = knots[k - 1];
    final (to, b) = knots[k];
    final days = to - from;
    var sum = 0.0;
    final walk = [
      for (var i = 0; i < days; i++)
        // Uno de cada tantos días se mueve bastante más, como en el mercado.
        sum += vol * gauss() * (random.nextInt(12) == 0 ? 2 : .85),
    ];
    for (var i = 1; i <= days; i++) {
      final bridge = walk[i - 1] - sum * i / days;
      path.add(a * math.pow(b / a, i / days) * math.exp(bridge));
    }
  }
  return path;
}
