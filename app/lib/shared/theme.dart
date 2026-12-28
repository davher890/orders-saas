import 'package:material_ui/material_ui.dart';

/// Every colour of the app. To rebrand it, change these values and [_fontFamily].
///
/// The palette is that of the public page (web/landing.html), and it is made to
/// be read in direct sunlight: text reaches at least 7:1 against its background.
/// test/theme_test.dart checks it for each pair in use.
abstract final class AppColors {
  /// Text, main buttons and what is selected.
  static const ink = Color(0xFF2A1A14);
  static const inkSoft = Color(0xFF563F35);
  static const paper = Color(0xFFFFFCF6);
  static const background = Color(0xFFFBF4E9);

  /// Decorative separators.
  static const line = Color(0xFFD8C3A5);

  /// Borders of controls, which must be visible on their own (3:1).
  static const outline = Color(0xFF7A6152);

  /// Vermouth: brand details, links, the active tab and the focus. Never a
  /// state, because it is close to [danger].
  static const accent = Color(0xFF8C2F1B);

  /// Only on [ink] or [danger], or as decoration. It is too light for text.
  static const gold = Color(0xFFD9A441);

  /// Behind the chosen option, which also has a mark or a border.
  static const selected = Color(0xFFF7EBD8);

  // States. Always with an icon or a text.

  /// Something to know, or that somebody is already on: calm, and the only cold
  /// colour, to tell it from [waiting] with any kind of colour blindness.
  static const info = Color(0xFF2C4562);
  static const infoSoft = Color(0xFFE5EAEC);

  static const waiting = Color(0xFF663D00);
  static const waitingSoft = Color(0xFFFFE6AE);

  /// Thick borders that must stand out beside [ink]. Never text.
  static const waitingBright = Color(0xFFB86E00);

  static const success = Color(0xFF14522D);
  static const successSoft = Color(0xFFDDF1E0);

  /// Colder and more vivid than [accent].
  static const danger = Color(0xFFA00028);
  static const dangerSoft = Color(0xFFFFEAE3);
}

abstract final class AppSizes {
  /// Smallest height or width of anything that can be tapped.
  static const touch = 52.0;
  static const radius = 10.0;
  static const focusRing = 3.0;

  /// Content never gets wider than this on tablets and desktops.
  static const maxContentWidth = 680.0;
}

const _fontFamily = 'Roboto';

/// A tap also leaves the focus on a button, where a ring would look like an error.
bool _keyboardFocus(Set<WidgetState> states) =>
    states.contains(WidgetState.focused) &&
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

/// For the button that does what cannot be undone. Only in the last step.
final dangerButton = FilledButton.styleFrom(
  backgroundColor: AppColors.danger,
  foregroundColor: AppColors.paper,
);

/// For what only takes you somewhere else. What does something ("Quitar",
/// "Liberar aviso") stays in ink: in [AppColors.accent] it would look like a
/// warning, because that colour is close to [AppColors.danger].
final linkButton = TextButton.styleFrom(foregroundColor: AppColors.accent);

/// For a [TextButton] without an icon among other bold text, where ink alone
/// would not say that it can be tapped.
const actionText = TextStyle(
  decoration: TextDecoration.underline,
  decorationThickness: 1.5,
);

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.ink,
    onPrimary: AppColors.paper,
    secondary: AppColors.accent,
    onSecondary: AppColors.paper,
    secondaryContainer: AppColors.selected,
    onSecondaryContainer: AppColors.ink,
    surface: AppColors.paper,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.inkSoft,
    outline: AppColors.outline,
    outlineVariant: AppColors.line,
    error: AppColors.danger,
    onError: AppColors.paper,
    inverseSurface: AppColors.ink,
    onInverseSurface: AppColors.paper,
    surfaceTint: Colors.transparent,
  );

  // Only weights 400 and 700 are bundled.
  TextStyle style(
    double size,
    double height, {
    bool bold = false,
    double spacing = 0,
    Color color = AppColors.ink,
  }) => TextStyle(
    fontFamily: _fontFamily,
    fontSize: size,
    height: height,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    letterSpacing: spacing,
    color: color,
  );

  final text = TextTheme(
    headlineMedium: style(30, 1.15, bold: true, spacing: -0.6),
    headlineSmall: style(24, 1.2, bold: true, spacing: -0.4),
    titleLarge: style(20, 1.25, bold: true, spacing: -0.2),
    titleMedium: style(17, 1.3, bold: true),
    titleSmall: style(15, 1.35, bold: true),
    bodyLarge: style(17, 1.4),
    bodyMedium: style(16, 1.4),
    bodySmall: style(15, 1.4, color: AppColors.inkSoft),
    labelLarge: style(17, 1.25, bold: true),
    labelMedium: style(14, 1.25, bold: true),
    labelSmall: style(13, 1.25, bold: true),
  );

  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppSizes.radius),
  );
  const minimumSize = Size(AppSizes.touch, AppSizes.touch);
  // Keyboard focus. The default grey overlay is hard to see.
  WidgetStateProperty<BorderSide?> focusSide([BorderSide? normal]) =>
      WidgetStateProperty.resolveWith(
        (states) => _keyboardFocus(states)
            ? const BorderSide(
                color: AppColors.accent,
                width: AppSizes.focusRing,
              )
            : normal,
      );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 12);

  return ThemeData(
    colorScheme: scheme,
    fontFamily: _fontFamily,
    // By default, desktop browsers get smaller touch targets.
    visualDensity: VisualDensity.standard,
    textTheme: text,
    scaffoldBackgroundColor: AppColors.background,
    // Black by default, which looks cold on these backgrounds.
    iconTheme: const IconThemeData(color: AppColors.ink),
    hoverColor: AppColors.line.withValues(alpha: 0.16),
    focusColor: AppColors.line.withValues(alpha: 0.3),
    dividerTheme: const DividerThemeData(
      color: AppColors.line,
      thickness: 1,
      space: 1,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.paper,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge,
      shape: const Border(bottom: BorderSide(color: AppColors.line)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.paper,
      indicatorColor: AppColors.ink,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? AppColors.paper
              : AppColors.ink,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: AppColors.paper,
      indicatorColor: AppColors.ink,
      selectedLabelTextStyle: text.labelMedium,
      unselectedLabelTextStyle: text.labelMedium,
      selectedIconTheme: const IconThemeData(color: AppColors.paper),
      unselectedIconTheme: const IconThemeData(color: AppColors.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: minimumSize,
        padding: buttonPadding,
        shape: shape,
        textStyle: text.labelLarge,
        disabledBackgroundColor: AppColors.line,
        disabledForegroundColor: AppColors.inkSoft,
        // Inside the button, because the accent does not stand out on ink.
        backgroundBuilder: (context, states, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              side: _keyboardFocus(states)
                  ? const BorderSide(
                      color: AppColors.gold,
                      width: AppSizes.focusRing,
                      strokeAlign: -2,
                    )
                  : BorderSide.none,
            ),
          ),
          child: child,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            minimumSize: minimumSize,
            padding: buttonPadding,
            shape: shape,
            textStyle: text.labelLarge,
          ).copyWith(
            side: focusSide(
              const BorderSide(color: AppColors.outline, width: 1.5),
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.ink,
        minimumSize: minimumSize,
        shape: shape,
        textStyle: text.labelLarge,
      ).copyWith(side: focusSide()),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: minimumSize,
        foregroundColor: AppColors.ink,
      ).copyWith(side: focusSide()),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.paper,
      labelStyle: text.bodyMedium,
      helperStyle: text.bodySmall,
      counterStyle: text.bodySmall,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.paper,
      shape: shape,
      titleTextStyle: text.headlineSmall,
      contentTextStyle: text.bodyLarge,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.ink,
        // It often opens on top of a button of the same colour.
        border: Border.all(color: AppColors.paper),
        borderRadius: BorderRadius.circular(4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: AppColors.paper),
      actionTextColor: AppColors.gold,
      shape: shape,
    ),
  );
}
