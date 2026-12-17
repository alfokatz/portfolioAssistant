import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';

/// Montos en dólares mostrados en la moneda que eligió el usuario, con el
/// tipo de cambio de hoy. Porty valúa en dólares; esto es solo cómo se
/// muestra. Los porcentajes no cambian (todo se multiplica por lo mismo).
class DisplayMoney {
  const DisplayMoney(this.currency, this.rate, {this.hidden = false});

  /// Dólares tal cual (también mientras no hay tipo de cambio).
  static const usd = DisplayMoney(DisplayCurrency.usd, 1);

  final DisplayCurrency currency;

  /// Unidades de [currency] por dólar.
  final double rate;

  /// Montos ocultos (el ojito del total en la Home): cada monto sale como
  /// [masked]. Los porcentajes y los precios del mercado no pasan por acá.
  final bool hidden;

  /// Lo que se ve en lugar de un monto oculto.
  static const masked = '••••••';

  bool get isUsd => currency.isUsd;

  /// La misma moneda y tipo de cambio, con los montos ocultos o no.
  DisplayMoney withHidden(bool value) =>
      value == hidden ? this : DisplayMoney(currency, rate, hidden: value);

  /// "$27,499.84" / "$U 1,116,741".
  String money(double usd) => hidden ? masked : currency.money(usd * rate);

  /// "+$637.96" / "-$U 25,906".
  String signedMoney(double usd) =>
      hidden ? masked : currency.signedMoney(usd * rate);

  @override
  bool operator ==(Object other) =>
      other is DisplayMoney &&
      other.currency == currency &&
      other.rate == rate &&
      other.hidden == hidden;

  @override
  int get hashCode => Object.hash(currency, rate, hidden);
}
