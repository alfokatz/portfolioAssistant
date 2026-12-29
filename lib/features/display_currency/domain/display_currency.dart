import 'package:intl/intl.dart';
import 'package:portfolio_assistant/domain/utils/usd_conversion.dart';

/// En qué moneda quiere ver el usuario su cartera, además de en dólares.
/// Porty valúa todo en dólares: esto es una conversión para mostrar.
enum DisplayCurrency {
  usd('USD', '\$', 2),
  uyu('UYU', '\$U ', 0),
  ars('ARS', 'AR\$ ', 0),
  brl('BRL', 'R\$ ', 2),
  mxn('MXN', 'MX\$ ', 2),
  clp('CLP', 'CLP\$ ', 0),
  cop('COP', 'COL\$ ', 0),
  pen('PEN', 'S/ ', 2),
  eur('EUR', '€', 2),
  gbp('GBP', '£', 2),
  cad('CAD', 'CA\$', 2),
  aud('AUD', 'A\$', 2),
  chf('CHF', 'CHF ', 2),
  jpy('JPY', '¥', 0),
  inr('INR', '₹', 0);

  const DisplayCurrency(this.code, this.symbol, this.decimals);

  /// ISO 4217.
  final String code;

  /// Prefijo para mostrar montos ("$U ", "R$ ").
  final String symbol;

  /// Decimales con los que se muestra (los pesos grandes, sin centavos).
  final int decimals;

  bool get isUsd => this == DisplayCurrency.usd;

  /// Con qué se pide el tipo de cambio: unidades de esta moneda por dólar
  /// (`UYU=X`; para el peso argentino, el MEP). El mismo con el que se pasan
  /// a dólares los precios: así, ida y vuelta, da los pesos del bróker.
  String get rateSymbol => UsdConversion.rateSymbol(code);

  /// Clave de traducción del nombre ("Peso uruguayo").
  String get labelKey => 'currency_name_$name';

  static DisplayCurrency fromCode(String? code) => DisplayCurrency.values
      .firstWhere((c) => c.code == code, orElse: () => DisplayCurrency.usd);

  NumberFormat get format =>
      NumberFormat.currency(symbol: symbol, decimalDigits: decimals);

  /// El símbolo trae un espacio ("$U ") para "$U 1,234"; en español va
  /// después del número ("1.234 $U") y el espacio quedaría colgando.
  String money(double value) => format.format(value).trim();

  /// "+$U 1.234" / "-$U 1.234".
  String signedMoney(double value) =>
      '${value < 0 ? '-' : '+'}${money(value.abs())}';
}
