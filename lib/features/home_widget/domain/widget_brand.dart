/// Cómo se presenta una posición en el widget: el nombre que diría una
/// persona ("Netflix", no "NFLX") y su logo chico.
class WidgetBrand {
  const WidgetBrand({this.name, this.logo});

  final String? name;

  /// PNG chico en base64 (el snapshot es un único JSON, sin archivos aparte:
  /// así ocultar posiciones o cerrar sesión también lo borra).
  final String? logo;

  static const maxNameChars = 18;

  static final _suffix = RegExp(
    r'[\s,]+(?:inc(?:orporated)?|corp(?:oration)?|co|company|ltd|limited|plc|'
    r'llc|lp|s\.?a\.?|n\.?v\.?|ag|se|holdings?|adr|class [a-c])\.?$',
    caseSensitive: false,
  );

  /// El nombre legal sin su forma jurídica ("Netflix Inc" → "Netflix").
  /// `null` si no hay o si es muy largo para el widget (se usa el ticker).
  static String? shortName(String? legal) {
    var name = (legal ?? '').trim();
    while (true) {
      final next = name
          .replaceFirst(_suffix, '')
          .replaceFirst(RegExp(r'[\s,&]+$'), '');
      if (next == name) break;
      name = next;
    }
    return name.isEmpty || name.length > maxNameChars ? null : name;
  }

  Map<String, Object?> toJson() => {
    if (name != null) 'name': name,
    if (logo != null) 'logo': logo,
  };
}
