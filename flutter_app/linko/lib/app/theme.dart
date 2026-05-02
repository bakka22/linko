import "package:flutter/material.dart";

TextStyle linkoInputTextStyle(BuildContext context) {
  return Theme.of(context).textTheme.bodyLarge!.copyWith(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.35,
    color: const Color(0xFF111111),
    letterSpacing: 0.1,
  );
}

ThemeData buildLinkoTheme() {
  const ink = Color(0xFF111111);
  const paper = Color(0xFFFDFDFD);
  const mist = Color(0xFFF5F5F1);
  const line = Color(0xFFE6E6E0);
  const quiet = Color(0xFF6A6A64);
  const success = Color(0xFF1E8E5A);
  const danger = Color(0xFFD64545);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: ink,
        brightness: Brightness.light,
        surface: paper,
      ).copyWith(
        primary: ink,
        onPrimary: paper,
        secondary: ink,
        onSecondary: paper,
        tertiary: success,
        onTertiary: paper,
        error: danger,
        onError: paper,
        surface: paper,
        onSurface: ink,
        surfaceContainerHighest: mist,
        onSurfaceVariant: quiet,
        outline: line,
      );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
  );
  final textTheme = base.textTheme.apply(displayColor: ink, bodyColor: ink);

  return base.copyWith(
    textTheme: textTheme.copyWith(
      displaySmall: textTheme.displaySmall?.copyWith(
        fontSize: 34,
        height: 1.02,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.5,
      ),
      headlineMedium: textTheme.headlineMedium?.copyWith(
        fontSize: 28,
        height: 1.08,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.9,
      ),
      titleLarge: textTheme.titleLarge?.copyWith(
        fontSize: 22,
        height: 1.14,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: textTheme.titleMedium?.copyWith(
        fontSize: 17,
        height: 1.2,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: textTheme.bodyLarge?.copyWith(
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w500,
      ),
      bodyMedium: textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.46,
        fontWeight: FontWeight.w500,
      ),
      bodySmall: textTheme.bodySmall?.copyWith(
        fontSize: 13,
        height: 1.42,
        fontWeight: FontWeight.w500,
      ),
      labelLarge: textTheme.labelLarge?.copyWith(
        fontSize: 14,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
      labelSmall: textTheme.labelSmall?.copyWith(
        fontSize: 11,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(30),
        side: BorderSide(color: line.withValues(alpha: 0.9)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(
        color: Color(0xFF808078),
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      labelStyle: const TextStyle(
        color: ink,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      floatingLabelStyle: const TextStyle(
        color: ink,
        fontSize: 15,
        fontWeight: FontWeight.w800,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
        borderSide: BorderSide(color: ink, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: ink,
        foregroundColor: paper,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: ink,
        foregroundColor: paper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: line),
        foregroundColor: ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: ink,
        iconSize: 22,
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: ink,
      foregroundColor: paper,
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      backgroundColor: mist,
      selectedColor: ink,
      disabledColor: mist.withValues(alpha: 0.8),
      labelStyle: textTheme.labelLarge?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
      ),
      secondaryLabelStyle: textTheme.labelLarge?.copyWith(
        color: paper,
        fontWeight: FontWeight.w700,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      iconColor: ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: DividerThemeData(
      color: line,
      thickness: 1,
      space: 1,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: ink,
      selectionColor: Color(0x22111111),
      selectionHandleColor: ink,
    ),
  );
}
