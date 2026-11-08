import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta "brasa": carbón cálido + fuego.
class C {
  static const bg = Color(0xFF0C0908);
  static const surface = Color(0xFF16110F);
  static const surface2 = Color(0xFF201815);
  static const surface3 = Color(0xFF2B211D);
  static const line = Color(0x16FFFFFF);
  static const text = Color(0xFFF7EFEA);
  static const muted = Color(0xFF9E8D85);
  static const ember = Color(0xFFFF6B1A);
  static const flame = Color(0xFFFFB224);
  static const crimson = Color(0xFFE8364F);
  static const danger = Color(0xFFFF5A5F);
  static const ok = Color(0xFF34D399);
  static const onEmber = Color(0xFF1C0D04);

  static const fire = LinearGradient(
    colors: [flame, ember, crimson],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Cada servicio tiene su color, icono y nombre.
enum Svc {
  firestore('Firestore', Icons.layers_rounded, Color(0xFFFFB224)),
  auth('Authentication', Icons.fingerprint_rounded, Color(0xFF5B9DFF)),
  functions('Functions', Icons.bolt_rounded, Color(0xFFB18CFF)),
  storage('Storage', Icons.cloud_rounded, Color(0xFF34D399)),
  hosting('Hosting', Icons.public_rounded, Color(0xFFFF6FA8)),
  rtdb('Realtime DB', Icons.account_tree_rounded, Color(0xFFFF8A3D)),
  remoteConfig('Remote Config', Icons.tune_rounded, Color(0xFF2DD4BF)),
  appCheck('App Check', Icons.verified_user_rounded, Color(0xFF9BE15D)),
  extensions('Extensions', Icons.extension_rounded, Color(0xFFFFD24D));

  const Svc(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

TextStyle display(double size, {FontWeight weight = FontWeight.w700, Color color = C.text, double? spacing}) =>
    GoogleFonts.spaceGrotesk(fontSize: size, fontWeight: weight, color: color, letterSpacing: spacing ?? -0.5);

ThemeData buildTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  final text = GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: C.text, displayColor: C.text);
  final scheme = const ColorScheme.dark(
    primary: C.ember,
    onPrimary: C.onEmber,
    secondary: C.flame,
    onSecondary: C.onEmber,
    tertiary: Color(0xFFB18CFF),
    surface: C.surface,
    onSurface: C.text,
    surfaceContainerLowest: C.bg,
    surfaceContainerLow: C.surface,
    surfaceContainer: C.surface,
    surfaceContainerHigh: C.surface2,
    surfaceContainerHighest: C.surface3,
    onSurfaceVariant: C.muted,
    outline: C.muted,
    outlineVariant: C.line,
    error: C.danger,
    onError: Colors.white,
  );
  final radius16 = BorderRadius.circular(16);
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    textTheme: text.copyWith(
      titleLarge: display(22, weight: FontWeight.w600),
      headlineSmall: display(26),
      headlineMedium: display(30),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(backgroundColor: C.bg),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleTextStyle: display(20, weight: FontWeight.w600),
      iconTheme: const IconThemeData(color: C.text),
    ),
    cardTheme: CardThemeData(
      color: C.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: C.line)),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: C.muted,
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
      subtitleTextStyle: TextStyle(color: C.muted, fontSize: 13),
    ),
    dividerTheme: const DividerThemeData(color: C.line, space: 24, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface2,
      hintStyle: const TextStyle(color: C.muted),
      labelStyle: const TextStyle(color: C.muted),
      border: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius16, borderSide: const BorderSide(color: C.line)),
      focusedBorder: OutlineInputBorder(borderRadius: radius16, borderSide: const BorderSide(color: C.ember, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.ember,
        foregroundColor: C.onEmber,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text,
        side: const BorderSide(color: C.line),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: C.flame)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: C.ember,
      foregroundColor: C.onEmber,
      elevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      extendedTextStyle: const TextStyle(fontWeight: FontWeight.w700),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: C.surface2,
      selectedColor: C.ember.withValues(alpha: 0.22),
      side: const BorderSide(color: C.line),
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(color: C.text, fontSize: 13),
      checkmarkColor: C.flame,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.surface3,
      contentTextStyle: const TextStyle(color: C.text),
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: display(22, weight: FontWeight.w600),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.surface,
      showDragHandle: true,
      dragHandleColor: C.surface3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: C.surface2,
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: C.text,
      unselectedLabelColor: C.muted,
      indicatorColor: C.ember,
      dividerColor: C.line,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.ember, linearTrackColor: C.surface2),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.onEmber : C.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.ember : C.surface3),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
  );
}
