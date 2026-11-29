// Linang brand for the mobile app. Values match the web tokens in
// web/field/static/field/workspace.css; docs/brand/LINANG.md describes both.
import 'package:flutter/material.dart';

abstract final class LinangColors {
  static const forest900 = Color(0xff0e2a1f);
  static const forest = Color(0xff163c2d); // primary
  static const forest700 = Color(0xff24523f);
  static const forest100 = Color(0xffdfe9e1);
  static const paddy = Color(0xff5d8a3c); // secondary, used sparingly
  static const harvest = Color(
    0xffe7ad35,
  ); // accent: primary actions, the brand point
  static const harvest600 = Color(0xff9b6500); // accent text on light surfaces
  static const harvest100 = Color(0xfff8e8bf);
  static const paper = Color(0xfff5f6f0);
  static const paper200 = Color(0xffe9ede3);
  static const ink = Color(0xff18231e);
  static const inkMuted = Color(0xff5a665f);
  static const line = Color(0xffd8ded6);
  static const lineStrong = Color(0xff9ca89f);

  static const success = Color(0xff276643);
  static const warning = Color(0xff8a5a00);
  static const danger = Color(0xff9f2f2f);
  static const info = Color(0xff2d5d7b);
}

const linangDisplayFont = 'InstrumentSans';

ThemeData linangTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: LinangColors.forest,
    onPrimary: Colors.white,
    primaryContainer: LinangColors.forest100,
    onPrimaryContainer: LinangColors.forest,
    secondary: LinangColors.harvest,
    onSecondary: LinangColors.forest,
    secondaryContainer: LinangColors.harvest100,
    onSecondaryContainer: LinangColors.forest900,
    tertiary: LinangColors.paddy,
    onTertiary: Colors.white,
    error: LinangColors.danger,
    onError: Colors.white,
    surface: LinangColors.paper,
    onSurface: LinangColors.ink,
    onSurfaceVariant: LinangColors.inkMuted,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: LinangColors.paper,
    surfaceContainerHigh: LinangColors.paper200,
    surfaceContainerHighest: LinangColors.paper200,
    outline: LinangColors.lineStrong,
    outlineVariant: LinangColors.line,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  TextStyle? display(TextStyle? style, double size) => style?.copyWith(
    fontFamily: linangDisplayFont,
    fontWeight: FontWeight.w600,
    fontSize: size,
    height: 1.15,
    color: LinangColors.forest,
    letterSpacing: -size * 0.025,
  );
  final text = base.textTheme;
  final radius = BorderRadius.circular(10);
  OutlineInputBorder outline(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
      );
  return base.copyWith(
    scaffoldBackgroundColor: LinangColors.paper,
    textTheme: text.copyWith(
      displaySmall: display(text.displaySmall, 36),
      headlineLarge: display(text.headlineLarge, 32),
      headlineMedium: display(text.headlineMedium, 28),
      headlineSmall: display(text.headlineSmall, 22),
      titleLarge: display(text.titleLarge, 18),
      titleMedium: text.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: LinangColors.ink,
      ),
      bodyLarge: text.bodyLarge?.copyWith(height: 1.5, color: LinangColors.ink),
      bodyMedium: text.bodyMedium?.copyWith(
        fontSize: 15,
        height: 1.45,
        color: LinangColors.ink,
      ),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: LinangColors.paper,
      foregroundColor: LinangColors.forest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: linangDisplayFont,
        fontWeight: FontWeight.w600,
        fontSize: 20,
        letterSpacing: -0.4,
        color: LinangColors.forest,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: LinangColors.harvest,
        foregroundColor: LinangColors.forest900,
        disabledBackgroundColor: LinangColors.paper200,
        disabledForegroundColor: LinangColors.inkMuted,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(
          fontFamily: linangDisplayFont,
          fontWeight: FontWeight.w600,
          fontSize: 17,
          letterSpacing: -0.2,
        ),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: LinangColors.forest,
        backgroundColor: Colors.white,
        minimumSize: const Size(48, 50),
        side: const BorderSide(color: LinangColors.lineStrong),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: LinangColors.forest700,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      labelStyle: const TextStyle(
        color: LinangColors.inkMuted,
        fontWeight: FontWeight.w600,
      ),
      floatingLabelStyle: const TextStyle(
        color: LinangColors.forest,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(color: LinangColors.inkMuted),
      border: outline(LinangColors.lineStrong),
      enabledBorder: outline(LinangColors.lineStrong),
      focusedBorder: outline(LinangColors.forest, 2),
      errorBorder: outline(LinangColors.danger),
      focusedErrorBorder: outline(LinangColors.danger, 2),
      errorStyle: const TextStyle(color: LinangColors.danger, fontSize: 13),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: LinangColors.forest100,
      indicatorShape: RoundedRectangleBorder(borderRadius: radius),
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 13,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? LinangColors.forest
              : LinangColors.inkMuted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? LinangColors.forest
              : LinangColors.inkMuted,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: LinangColors.forest900,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      actionTextColor: LinangColors.harvest,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: LinangColors.paper,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: LinangColors.lineStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: LinangColors.line,
      thickness: 1,
      space: 1,
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: LinangColors.forest,
      headerForegroundColor: Colors.white,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: LinangColors.harvest,
      linearTrackColor: Colors.transparent,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}

/// The Linang mark: three terraces stepping up a hillside, with the recorded point in amber.
class LinangMark extends StatelessWidget {
  const LinangMark({super.key, this.size = 40, this.reverse = false});
  final double size;

  /// Paper tile with forest terraces, for dark backgrounds.
  final bool reverse;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Linang',
    image: true,
    child: CustomPaint(size: Size.square(size), painter: _MarkPainter(reverse)),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.reverse);
  final bool reverse;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    final tile = Paint()
      ..color = reverse ? LinangColors.paper : LinangColors.forest;
    final terrace = Paint()
      ..color = reverse ? LinangColors.forest : LinangColors.paper;
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(11)),
      tile,
    );
    canvas.drawRect(const Rect.fromLTWH(11, 31, 26, 6), terrace);
    canvas.drawRect(const Rect.fromLTWH(18, 23, 19, 6), terrace);
    canvas.drawRect(const Rect.fromLTWH(25, 15, 12, 6), terrace);
    canvas.drawRect(
      const Rect.fromLTWH(11, 15, 6, 6),
      Paint()..color = LinangColors.harvest,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.reverse != reverse;
}

/// The Linang wordmark: Instrument Sans SemiBold outlines with a square amber point over the i.
/// Outlines come from the same build as web/field/static/field/brand/linang-wordmark.svg.
class LinangWordmark extends StatelessWidget {
  const LinangWordmark({
    super.key,
    this.height = 28,
    this.color = LinangColors.forest,
  });

  /// Height of the whole wordmark, descender included.
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Linang',
    image: true,
    child: CustomPaint(
      size: Size(height * _viewWidth / _viewHeight, height),
      painter: _WordmarkPainter(color),
    ),
  );
}

const _viewX = 65.0, _viewY = -737.0, _viewWidth = 2734.0, _viewHeight = 952.0;
const _wordmarkPath =
    'M65 0V-720H197V0ZM313 0V-510H445V0ZM561 0V-510H689V-390H693V0ZM919 0V-321Q919 -367 895 -390Q872 -413 827 -413Q788 -413 757 -396Q727 -378 710 -347Q693 -316 693 -275L680 -397Q705 -453 755 -487Q805 -520 875 -520Q958 -520 1004 -473Q1050 -426 1050 -348V0ZM1480 0Q1475 -21 1472 -45Q1470 -69 1470 -102H1466V-344Q1466 -382 1444 -402Q1422 -423 1377 -423Q1333 -423 1308 -407Q1282 -391 1276 -361H1150Q1159 -432 1219 -476Q1279 -520 1381 -520Q1487 -520 1542 -472Q1597 -424 1597 -333V-102Q1597 -78 1600 -53Q1604 -28 1611 0ZM1303 10Q1226 10 1181 -28Q1135 -67 1135 -132Q1135 -202 1187 -244Q1238 -285 1332 -299L1489 -322V-241L1354 -220Q1310 -213 1288 -196Q1266 -178 1266 -147Q1266 -119 1286 -104Q1307 -89 1343 -89Q1395 -89 1430 -116Q1466 -142 1466 -180L1480 -103Q1459 -47 1414 -19Q1369 10 1303 10ZM1708 0V-510H1836V-390H1840V0ZM2066 0V-321Q2066 -367 2042 -390Q2019 -413 1974 -413Q1935 -413 1904 -396Q1874 -378 1857 -347Q1840 -316 1840 -275L1827 -397Q1852 -453 1902 -487Q1952 -520 2022 -520Q2105 -520 2151 -473Q2197 -426 2197 -348V0ZM2535 215Q2433 215 2368 171Q2303 126 2291 51H2415Q2424 76 2454 89Q2483 103 2531 103Q2602 103 2635 73Q2668 42 2668 -20V-130L2677 -128Q2665 -72 2616 -39Q2568 -6 2497 -6Q2429 -6 2378 -38Q2328 -69 2300 -127Q2272 -184 2272 -261Q2272 -339 2301 -397Q2330 -455 2382 -488Q2435 -520 2505 -520Q2577 -520 2623 -485Q2669 -451 2680 -391L2672 -390V-510H2800V-21Q2800 88 2729 152Q2658 215 2535 215ZM2540 -109Q2599 -109 2635 -149Q2671 -190 2671 -263Q2671 -337 2635 -377Q2598 -417 2539 -417Q2480 -417 2444 -376Q2408 -336 2408 -262Q2408 -189 2444 -149Q2481 -109 2540 -109Z';

Path _parseWordmark() {
  final path = Path();
  final tokens = RegExp(r'[MVHLQZ]|-?\d+(?:\.\d+)?')
      .allMatches(_wordmarkPath)
      .map((m) => m[0]!)
      .toList();
  var i = 0, x = 0.0, y = 0.0;
  double next() => double.parse(tokens[i++]);
  String command = 'M';
  while (i < tokens.length) {
    if (RegExp(r'[A-Z]').hasMatch(tokens[i])) command = tokens[i++];
    switch (command) {
      case 'M':
        x = next();
        y = next();
        path.moveTo(x, y);
        command = 'L';
      case 'L':
        x = next();
        y = next();
        path.lineTo(x, y);
      case 'H':
        x = next();
        path.lineTo(x, y);
      case 'V':
        y = next();
        path.lineTo(x, y);
      case 'Q':
        final cx = next(), cy = next();
        x = next();
        y = next();
        path.quadraticBezierTo(cx, cy, x, y);
      case 'Z':
        path.close();
    }
  }
  return path;
}

final _wordmark = _parseWordmark();

class _WordmarkPainter extends CustomPainter {
  const _WordmarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / _viewHeight);
    canvas.translate(-_viewX, -_viewY);
    canvas.drawPath(_wordmark, Paint()..color = color);
    canvas.drawRect(
      const Rect.fromLTWH(313, -737, 131, 131),
      Paint()..color = LinangColors.harvest,
    );
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.color != color;
}
