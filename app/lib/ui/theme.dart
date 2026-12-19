import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// هوية نزاهة: كريمي وأسود، ولون الشعار (كحلي) للأزرار المهمة والتنبيهات، وأخضر الشعار لحالة «تمام».
/// بدون ظلال ولا تدرجات؛ خطوط رفيعة بتفصل الأقسام ومساحات واسعة.
class Nz {
  static const cream = Color(0xFFF2EDE7);
  static const ink = Color(0xFF0C0C0C);
  static const accent = Color(0xFF0E1B3D);

  /// نص ثانوي وثالثي: من نفس الأسود مخفّف على الكريمي (مش رمادي بارد).
  static const muted = Color(0xFF66625C);
  static const gray = Color(0xFF8E8A83);

  /// الخط الرفيع اللي بيفصل الأقسام.
  static const border = Color(0x290C0C0C);

  static const surface = cream;
  static const card = cream;

  // الحالات بألوان الشعار بس:
  // «تمام» أخضر الشعار، «انتبه» إطار كحلي، «مخالفة» كحلي معبّى.
  static const navy = accent;
  static const navySoft = Color(0xFF1C2E5C);
  static const blue = accent;
  static const green = Color(0xFF14A44D);
  static const greenSoft = Color(0x1414A44D);
  static const red = accent;
  static const redSoft = Color(0x140E1B3D);
  static const amber = navySoft;
  static const amberSoft = Color(0x0F0E1B3D);

  static const radius = 6.0;

  /// الأرقام والعناوين الكبيرة (العدّاد، المقعد، عدد الطلاب) بخط Anton.
  static TextStyle display(double size, {Color color = ink}) => TextStyle(
        fontFamily: 'Anton',
        fontSize: size,
        height: 1.0,
        color: color,
        letterSpacing: size * 0.01,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// عنوان عربي: وزن خفيف 300.
  static TextStyle heading(double size, {Color color = ink}) =>
      TextStyle(fontFamily: 'Plex', fontSize: size, fontWeight: FontWeight.w300, height: 1.25, color: color);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: 'Plex',
      scaffoldBackgroundColor: cream,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: const ColorScheme.light(
        primary: ink,
        onPrimary: cream,
        secondary: accent,
        onSecondary: cream,
        surface: cream,
        onSurface: ink,
        error: accent,
        onError: cream,
        outline: border,
      ),
      // انتقال iOS الناعم على كل الأجهزة.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
    final r = BorderRadius.circular(radius);
    const line = BorderSide(color: border);
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink, fontFamily: 'Plex'),
      appBarTheme: const AppBarTheme(
        backgroundColor: cream,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: Border(bottom: line),
        titleTextStyle: TextStyle(fontFamily: 'Plex', fontSize: 17, fontWeight: FontWeight.w400, color: ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: r, borderSide: line),
        enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: line),
        focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: const BorderSide(color: ink, width: 1.4)),
        labelStyle: const TextStyle(color: muted),
        floatingLabelStyle: const TextStyle(color: ink, fontWeight: FontWeight.w500),
        prefixIconColor: muted,
      ),
      textSelectionTheme: const TextSelectionThemeData(cursorColor: ink, selectionColor: Color(0x330E1B3D), selectionHandleColor: accent),
      dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: const TextStyle(fontFamily: 'Plex', color: cream),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: r),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cream,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: border,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12)), side: line),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cream,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: line),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cream,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: r, side: line),
      ),
      drawerTheme: const DrawerThemeData(backgroundColor: cream, surfaceTintColor: Colors.transparent, elevation: 0),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: cream, shape: RoundedRectangleBorder(borderRadius: r)),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: ink)),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: cream,
        surfaceTintColor: Colors.transparent,
        side: line,
        shape: RoundedRectangleBorder(borderRadius: r),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink),
      cupertinoOverrideTheme: const CupertinoThemeData(primaryColor: ink),
    );
  }
}

/// تمرير مرن مثل iOS على كل الأجهزة.
class NzScrollBehavior extends MaterialScrollBehavior {
  const NzScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
