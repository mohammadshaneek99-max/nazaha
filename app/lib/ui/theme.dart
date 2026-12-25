import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Palette derived from the logo: navy shield, green check.
class Nz {
  static const navy = Color(0xFF0E1B3D);
  /// Behind the exam screen, which stays open for hours in a dim hall.
  static const night = Color(0xFF0B1636);
  static const navySoft = Color(0xFF1C2E5C);
  static const blue = Color(0xFF2F5BEA);
  static const green = Color(0xFF14A44D);
  /// Green for text on white; the plain one is too light to read.
  static const greenInk = Color(0xFF0C6F34);
  static const greenSoft = Color(0xFFE7F6EE);
  static const red = Color(0xFFD92D20);
  static const redSoft = Color(0xFFFDECEA);
  static const amber = Color(0xFFB54708);
  static const amberSoft = Color(0xFFFEF4E6);
  static const border = Color(0xFFE6E9F0);
  static const surface = Color(0xFFF4F6FA);
  static const card = Colors.white;
  static const ink = Color(0xFF101828);
  static const muted = Color(0xFF667085);
  /// Icons and lines only: too light for text.
  static const gray = Color(0xFF98A2B3);

  static const radius = 16.0;


  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: 'Plex',
      scaffoldBackgroundColor: surface,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: navy,
        primary: navy,
        secondary: green,
        // Selected chips and segments; the generated tone is a lavender the palette does not have.
        secondaryContainer: const Color(0xFFE1E6F1),
        onSecondaryContainer: navy,
        surface: Colors.white,
        error: red,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
    final r = BorderRadius.circular(radius);
    final button = ButtonStyle(shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink, fontFamily: 'Plex'),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Plex', fontSize: 18, fontWeight: FontWeight.w700, color: ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: navy, width: 1.6)),
        labelStyle: const TextStyle(color: muted),
        floatingLabelStyle: const TextStyle(color: navy, fontWeight: FontWeight.w600),
        prefixIconColor: muted,
      ),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button),
      textButtonTheme: TextButtonThemeData(style: button),
      segmentedButtonTheme: SegmentedButtonThemeData(style: button),
      dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        shape: RoundedRectangleBorder(borderRadius: r),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      drawerTheme: const DrawerThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: navy),
      cupertinoOverrideTheme: const CupertinoThemeData(primaryColor: navy),
    );
  }
}

class NzScrollBehavior extends MaterialScrollBehavior {
  const NzScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
