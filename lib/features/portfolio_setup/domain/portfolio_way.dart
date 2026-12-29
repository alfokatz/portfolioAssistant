import 'package:flutter/material.dart';

/// Las cuatro formas de traer la cartera, en el orden en que se ofrecen. Los
/// textos de cada una salen de su nombre: `onboarding_bring_<x>_title/body`
/// (la opción) y `portfolio_setup_<x>_*` (la guía paso a paso).
enum PortfolioWay {
  /// Conectar el bróker (eToro, Binance o el resto por SnapTrade).
  broker(Icons.link_rounded),

  /// Archivo o captura del bróker.
  file(Icons.description_outlined),

  /// Contarle a Porty qué tiene.
  write(Icons.edit_note_rounded),

  /// De a una, con ticker, cantidad y fecha.
  manual(Icons.add_rounded);

  const PortfolioWay(this.icon);

  final IconData icon;

  /// Cuántos pasos cuenta la guía de cada forma.
  static const stepCount = 3;

  String get titleKey => 'onboarding_bring_${name}_title';
  String get bodyKey => 'onboarding_bring_${name}_body';
  String get introKey => 'portfolio_setup_${name}_intro';
  String get ctaKey => 'portfolio_setup_${name}_cta';
  String stepTitleKey(int step) => 'portfolio_setup_${name}_step${step}_title';
  String stepBodyKey(int step) => 'portfolio_setup_${name}_step${step}_body';

  /// Por qué [fallback] puede salir mejor, si con esta no llegó nada.
  String get stuckKey => 'portfolio_setup_${name}_stuck';

  /// El botón que la ofrece como salida cuando otra se trabó.
  String get switchKey => 'portfolio_setup_${name}_switch';

  /// La que se ofrece si con esta no se pudo: siempre una más simple.
  PortfolioWay get fallback => switch (this) {
    broker => file,
    file => write,
    write => manual,
    manual => write,
  };

  static PortfolioWay? tryParse(Object? raw) {
    for (final way in values) {
      if (way.name == raw) return way;
    }
    return null;
  }
}
