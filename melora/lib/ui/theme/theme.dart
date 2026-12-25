import 'dart:math' as math;
import 'dart:ui' show FontVariation, lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';

/// Melora's look: a listening room at night. Plum-black canvas, violet for
/// actions, and pink kept for one thing only, music you have saved.
@immutable
class MeloraColors extends ThemeExtension<MeloraColors> {
  const MeloraColors({
    required this.canvas,
    required this.surface,
    required this.raised,
    required this.high,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.saved,
    required this.star,
    required this.good,
    required this.warn,
    required this.danger,
    required this.shadow,
    this.chart = const Color(0xff8f6ce3),
    Color? popup,
  }) : popup = popup ?? raised;

  /// Page background, then cards, then controls on cards, then hover.
  final Color canvas, surface, raised, high;
  final Color line, lineStrong;

  /// Text: main, secondary, quiet.
  final Color ink, ink2, ink3;
  final Color accent, onAccent, accentSoft;
  final Color saved, star, good, warn, danger;
  final Color shadow;

  /// The accent, stepped for filled shapes: the text accent is too light for
  /// that on a dark surface. Checked for contrast against [surface].
  final Color chart;

  /// Menus and tooltips. Never see-through, whatever the rest is made of.
  final Color popup;

  static const _dark = MeloraColors(
    canvas: Color(0xff111017),
    surface: Color(0xff191720),
    raised: Color(0xff221f2b),
    high: Color(0xff2d2938),
    line: Color(0xff2b2736),
    lineStrong: Color(0xff534c66),
    ink: Color(0xfff7f3ff),
    ink2: Color(0xffd1c9dd),
    ink3: Color(0xffaca2bb),
    accent: Color(0xffc2a9ff),
    onAccent: Color(0xff211442),
    accentSoft: Color(0xff32264a),
    saved: Color(0xffff6fb8),
    star: Color(0xffffc43d),
    good: Color(0xff7ad69a),
    warn: Color(0xfff2c14e),
    danger: Color(0xffff8390),
    shadow: Color(0xb3000000),
  );

  static const _light = MeloraColors(
    canvas: Color(0xfff4f1f7),
    surface: Color(0xffffffff),
    raised: Color(0xffebe5f1),
    high: Color(0xffded6e7),
    line: Color(0xffe4dce9),
    lineStrong: Color(0xffbfb4c9),
    ink: Color(0xff1c1724),
    ink2: Color(0xff4b4556),
    ink3: Color(0xff6a6475),
    accent: Color(0xff6243c9),
    onAccent: Color(0xffffffff),
    accentSoft: Color(0xffece6fb),
    saved: Color(0xffd01874),
    star: Color(0xffa86a00),
    good: Color(0xff26703a),
    warn: Color(0xff8a5a00),
    danger: Color(0xffc02637),
    shadow: Color(0x331c1724),
  );

  static MeloraColors of(
    Brightness brightness,
    AccentChoice accent, [
    SurfaceMaterial material = SurfaceMaterial.solid,
  ]) {
    final dark = brightness == Brightness.dark;
    final solid = dark ? _dark : _light;
    // See-through materials: surfaces are veils of light over the backdrop.
    final base = material == SurfaceMaterial.solid
        ? solid
        : dark
        ? solid._veiled(
            surface: const Color(0x12ffffff),
            raised: const Color(0x17ffffff),
            high: const Color(0x29ffffff),
            line: const Color(0x17ffffff),
            lineStrong: const Color(0x52ffffff),
          )
        : solid._veiled(
            surface: const Color(0xa3ffffff),
            raised: const Color(0x0f1c1230),
            high: const Color(0x1f1c1230),
            line: const Color(0x141c1230),
            lineStrong: const Color(0x4d1c1230),
          );
    final (main, soft, on) = switch ((accent, dark)) {
      (AccentChoice.violet, _) => (base.accent, base.accentSoft, base.onAccent),
      (AccentChoice.blue, true) => (const Color(0xff9dbaff), const Color(0xff222c47), const Color(0xff0c1a3d)),
      (AccentChoice.blue, false) => (const Color(0xff1f5fd6), const Color(0xffe2ebfb), Colors.white),
      (AccentChoice.teal, true) => (const Color(0xff72d9d2), const Color(0xff163236), const Color(0xff052a2c)),
      (AccentChoice.teal, false) => (const Color(0xff006a72), const Color(0xffdcf1f1), Colors.white),
      (AccentChoice.orange, true) => (const Color(0xffffa37a), const Color(0xff3b2519), const Color(0xff3a1404)),
      (AccentChoice.orange, false) => (const Color(0xffb53c0a), const Color(0xfffde8dc), Colors.white),
    };
    final chart = switch ((accent, dark)) {
      (AccentChoice.violet, true) => const Color(0xff8f6ce3),
      (AccentChoice.violet, false) => const Color(0xff6b4fd8),
      (AccentChoice.blue, true) => const Color(0xff4f82e6),
      (AccentChoice.blue, false) => const Color(0xff1f5fd6),
      (AccentChoice.teal, true) => const Color(0xff12968e),
      (AccentChoice.teal, false) => const Color(0xff009478),
      (AccentChoice.orange, true) => const Color(0xffd9622f),
      (AccentChoice.orange, false) => const Color(0xffc2470f),
    };
    return base.copyWith(
      accent: main,
      accentSoft: material == SurfaceMaterial.solid ? soft : main.withValues(alpha: dark ? 0.24 : 0.16),
      onAccent: on,
      chart: chart,
    );
  }

  MeloraColors _veiled({
    required Color surface,
    required Color raised,
    required Color high,
    required Color line,
    required Color lineStrong,
  }) => MeloraColors(
    canvas: canvas,
    surface: surface,
    raised: raised,
    high: high,
    line: line,
    lineStrong: lineStrong,
    ink: ink,
    ink2: ink2,
    // Quiet text needs a little more strength over a moving background.
    ink3: Color.lerp(ink3, ink2, 0.35)!,
    accent: accent,
    onAccent: onAccent,
    accentSoft: accentSoft,
    saved: saved,
    star: star,
    good: good,
    warn: warn,
    danger: danger,
    shadow: shadow,
    popup: this.raised,
  );

  @override
  MeloraColors copyWith({Color? accent, Color? accentSoft, Color? onAccent, Color? chart}) => MeloraColors(
    canvas: canvas,
    surface: surface,
    raised: raised,
    high: high,
    line: line,
    lineStrong: lineStrong,
    ink: ink,
    ink2: ink2,
    ink3: ink3,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentSoft: accentSoft ?? this.accentSoft,
    saved: saved,
    star: star,
    good: good,
    warn: warn,
    danger: danger,
    shadow: shadow,
    chart: chart ?? this.chart,
    popup: popup,
  );

  @override
  MeloraColors lerp(MeloraColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return MeloraColors(
      canvas: mix(canvas, other.canvas),
      surface: mix(surface, other.surface),
      raised: mix(raised, other.raised),
      high: mix(high, other.high),
      line: mix(line, other.line),
      lineStrong: mix(lineStrong, other.lineStrong),
      ink: mix(ink, other.ink),
      ink2: mix(ink2, other.ink2),
      ink3: mix(ink3, other.ink3),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      accentSoft: mix(accentSoft, other.accentSoft),
      saved: mix(saved, other.saved),
      star: mix(star, other.star),
      good: mix(good, other.good),
      warn: mix(warn, other.warn),
      danger: mix(danger, other.danger),
      shadow: mix(shadow, other.shadow),
      chart: mix(chart, other.chart),
      popup: mix(popup, other.popup),
    );
  }
}

/// Which material the theme is made of, for the widgets that draw surfaces.
@immutable
class MaterialStyle extends ThemeExtension<MaterialStyle> {
  const MaterialStyle(this.material);
  final SurfaceMaterial material;

  @override
  MaterialStyle copyWith() => this;
  @override
  MaterialStyle lerp(MaterialStyle? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Text in Archivo, a variable typeface with two axes. Weight goes from 100 to
/// 900. Width goes from 62, condensed enough for the spine of a record, to 125,
/// which Melora uses for titles.
TextStyle archivo(
  double size, {
  double weight = 450,
  double width = 100,
  double? height,
  double? spacing,
  Color? color,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'Archivo',
  fontFamilyFallback: const ['ArchivoExt', 'ArchivoVi', 'Segoe UI', 'Nirmala UI', 'Noto Sans', 'Roboto'],
  fontSize: size,
  height: height,
  letterSpacing: spacing,
  color: color,
  fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
  fontVariations: [FontVariation('wght', weight), FontVariation('wdth', width)],
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  leadingDistribution: TextLeadingDistribution.even,
);

/// The few text styles the app uses.
abstract final class MeloraText {
  /// Page and item titles. [open] from 0 to 1 narrows and shrinks the title as
  /// a page scrolls, so it settles into the bar as one movement.
  static TextStyle display(double size, {double open = 1}) => archivo(
    lerpDouble(17, size, open)!,
    weight: lerpDouble(680, 760, open)!,
    width: lerpDouble(100, 116, open)!,
    height: lerpDouble(1.2, 1.02, open),
    spacing: lerpDouble(0, -size * 0.028, open),
  );

  static final heading = archivo(20, weight: 690, width: 108, height: 1.2, spacing: -0.3);
  static final title = archivo(15.5, weight: 620, height: 1.25, spacing: -0.1);
  static final body = archivo(15, weight: 430, height: 1.5);
  static final label = archivo(14, weight: 610, height: 1.2);
  static final meta = archivo(13, weight: 470, height: 1.3);
  static final number = archivo(13, weight: 500, height: 1.3, tabular: true);

  /// Narrow lettering for the backs of records.
  static final spine = archivo(13, weight: 640, width: 72, height: 1, spacing: 0.2);
}

/// Timing. Everything runs through [BuildContext.motion], which turns into no
/// time at all when the user or the system asks for less movement.
abstract final class MeloraCurves {
  static const emphasized = Cubic(0.2, 0, 0, 1);
  static const enter = Cubic(0.05, 0.7, 0.1, 1);
  static const exit = Cubic(0.3, 0, 0.8, 0.15);
}

const compactWidth = 720.0, expandedWidth = 1100.0;

extension FadedColor on Color {
  /// Keeps [share] of the colour. Unlike setting the opacity, this is also right
  /// for colours that are see-through to begin with.
  Color faded(double share) => withValues(alpha: a * share);
}

extension MeloraContext on BuildContext {
  MeloraColors get colors => Theme.of(this).extension<MeloraColors>()!;
  SurfaceMaterial get material => Theme.of(this).extension<MaterialStyle>()!.material;

  bool get reducedMotion => MediaQuery.disableAnimationsOf(this);
  Duration motion(int millis) => reducedMotion ? Duration.zero : Duration(milliseconds: millis);

  /// Phone-sized: bottom navigation and sheets.
  bool get isCompact => MediaQuery.sizeOf(this).width < compactWidth;
  bool get isExpanded => MediaQuery.sizeOf(this).width >= expandedWidth;
}

ThemeData meloraTheme(Brightness brightness, AccentChoice accent, [SurfaceMaterial material = SurfaceMaterial.solid]) {
  final c = MeloraColors.of(brightness, accent, material);
  final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: brightness).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.accent,
    secondary: c.accent,
    onSecondary: c.onAccent,
    surface: c.surface,
    onSurface: c.ink,
    onSurfaceVariant: c.ink3,
    surfaceContainerLowest: c.canvas,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.raised,
    surfaceContainerHigh: c.raised,
    surfaceContainerHighest: c.high,
    outline: c.lineStrong,
    outlineVariant: c.line,
    error: c.danger,
    onError: brightness == Brightness.dark ? const Color(0xff3a0a10) : Colors.white,
    inverseSurface: c.ink,
    onInverseSurface: c.canvas,
    scrim: Colors.black,
  );
  final body = MeloraText.body.copyWith(color: c.ink);
  final label = MeloraText.label.copyWith(color: c.ink);
  final meta = MeloraText.meta.copyWith(color: c.ink3);
  final heading = MeloraText.heading.copyWith(color: c.ink);
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.popup,
    dividerColor: c.line,
    extensions: [c, MaterialStyle(material)],
    splashFactory: InkSparkle.splashFactory,
    splashColor: c.accent.withValues(alpha: 0.10),
    highlightColor: Colors.transparent,
    hoverColor: c.ink.withValues(alpha: 0.05),
    focusColor: c.accent.withValues(alpha: 0.16),
    textTheme: TextTheme(
      displayLarge: MeloraText.display(56).copyWith(color: c.ink),
      displayMedium: MeloraText.display(44).copyWith(color: c.ink),
      displaySmall: MeloraText.display(34).copyWith(color: c.ink),
      headlineLarge: heading,
      headlineMedium: heading,
      headlineSmall: heading,
      titleLarge: heading,
      titleMedium: MeloraText.title.copyWith(color: c.ink),
      titleSmall: label,
      bodyLarge: body,
      bodyMedium: body,
      bodySmall: meta,
      labelLarge: label,
      labelMedium: meta,
      labelSmall: meta,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.raised,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: body.copyWith(color: c.ink3),
      labelStyle: meta,
      errorStyle: MeloraText.meta.copyWith(color: c.danger),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(c.accent, 1.5),
      errorBorder: border(c.danger),
      focusedErrorBorder: border(c.danger, 1.5),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: 0.32),
      selectionHandleColor: c.accent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.popup,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: c.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.line),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      textStyle: label,
      labelTextStyle: WidgetStatePropertyAll(label),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      textStyle: MeloraText.meta.copyWith(color: c.canvas),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(8)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.ink3),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.high),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.transparent : c.lineStrong,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(c.onAccent),
      side: BorderSide(color: c.lineStrong, width: 1.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.high),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(8),
      radius: const Radius.circular(8),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => c.ink3.withValues(alpha: s.contains(WidgetState.hovered) ? 0.55 : 0.28),
      ),
      crossAxisMargin: 3,
    ),
    dividerTheme: DividerThemeData(color: c.line, space: 1, thickness: 1),
  );
}

/// Readable text over [background]: near-black or white, whichever has more
/// contrast.
Color inkOn(Color background) {
  double contrast(Color other) {
    final a = background.computeLuminance() + 0.05, b = other.computeLuminance() + 0.05;
    return math.max(a, b) / math.min(a, b);
  }

  const dark = Color(0xff17121f);
  return contrast(dark) >= contrast(Colors.white) ? dark : Colors.white;
}
