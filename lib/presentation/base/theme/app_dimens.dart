abstract final class AppDimens {
  // ── Spacing scale ─────────────────────────────────────────────────────
  static const sp2 = 2.0;
  static const sp4 = 4.0;
  static const sp6 = 6.0;
  static const sp8 = 8.0;
  static const sp12 = 12.0;
  static const sp16 = 16.0;
  static const sp20 = 20.0;
  static const sp24 = 24.0;
  static const sp28 = 28.0;
  static const sp32 = 32.0;
  static const sp40 = 40.0;
  static const sp48 = 48.0;
  static const sp56 = 56.0;
  static const sp64 = 64.0;

  // ── Layout ────────────────────────────────────────────────────────────
  static const pageHorizontal = 20.0; // padding horizontal de pantallas
  // Ancho máximo del contenido en pantallas anchas (iPad).
  static const contentMaxWidth = 700.0;
  // Desde este ancho la interfaz se agranda (ver WideScreenZoom), hasta el tope.
  static const zoomFromWidth = 820.0;
  static const maxZoom = 1.25;
  static const sectionGap = 28.0; // espacio entre secciones del home
  static const cardPadding = 18.0; // padding interno de cards
  static const cardPaddingLg = 20.0;

  // ── Border radius ─────────────────────────────────────────────────────
  static const radiusSm = 6.0; // badges, chips
  static const radiusMd = 10.0; // inputs, chips grandes
  static const radiusLg = 14.0; // cards
  static const radiusXl = 18.0; // modals, sheets
  // Solo input del chat (`input-field-chat`): mitad de composerHeight, así
  // una línea es píldora exacta y al crecer a multilínea queda estadio.
  static const radiusPill = 26.0;
  static const composerHeight = 52.0;

  // ── Glow (acento del asistente, Porty) ──────────────────────────────────
  static const glowBlurSm = 10.0;
  static const glowBlurMd = 18.0;

  // ── Touch targets ─────────────────────────────────────────────────────
  static const touchTarget = 44.0;

  // ── Icons ─────────────────────────────────────────────────────────────
  static const iconSm = 16.0;
  static const iconMd = 20.0;
  static const iconLg = 24.0;

  // ── Legacy (backward compat — no usar en código nuevo) ────────────────
  static const empty = 0.0;
  static const elevationMin = 1.0;
  static const elevationSmall = 10.0;
  static const minRadius = 10.0;
  static const elevationMedium = 10.0;
  static const titleSize = 18.0;
  static const appBar = 30.0;
  static const iconSize = 24.0;
  static const xSmallMargin = 5.0;
  static const smallMargin = 10.0;
  static const mediumMargin = 20.0;
  static const largeMargin = 40.0;
}
