import 'package:flutter/material.dart';

abstract final class LotDetailTokens {
  static const primary = Color(0xFF087E65);
  static const background = Color(0xFFF4F7F6);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFDCE5E1);
  static const textPrimary = Color(0xFF16352F);
  static const textSecondary = Color(0xFF647871);
  static const success = Color(0xFF16866C);
  static const warning = Color(0xFFB7791F);
  static const danger = Color(0xFFC24141);
  static const information = Color(0xFF257DB5);
  static const disabled = Color(0xFFE5E9E7);
  static const activeTab = Color(0xFFE4F3EC);
  static const radius = 12.0;
  static const inputRadius = 8.0;
  static const pagePadding = 24.0;
  static const sectionGap = 16.0;
  static const cardPadding = 20.0;
  static const tableHeader = activeTab;
}

/// Limits the design system to the lot detail page and its dialogs.
class LotDetailDesignScope extends InheritedWidget {
  const LotDetailDesignScope({super.key, required super.child});

  static bool contains(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LotDetailDesignScope>() !=
      null;

  @override
  bool updateShouldNotify(LotDetailDesignScope oldWidget) => false;
}

class LotDetailDesign extends StatelessWidget {
  const LotDetailDesign({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final text = base.textTheme.apply(
      bodyColor: LotDetailTokens.textPrimary,
      displayColor: LotDetailTokens.textPrimary,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(LotDetailTokens.inputRadius),
    );
    return LotDetailDesignScope(
      child: Theme(
        data: base.copyWith(
          colorScheme:
              ColorScheme.fromSeed(seedColor: LotDetailTokens.primary).copyWith(
            primary: LotDetailTokens.primary,
            surface: LotDetailTokens.surface,
            onSurface: LotDetailTokens.textPrimary,
            error: LotDetailTokens.danger,
            outline: LotDetailTokens.border,
          ),
          scaffoldBackgroundColor: LotDetailTokens.background,
          textTheme: text.copyWith(
            headlineSmall: text.headlineSmall
                ?.copyWith(fontSize: 24, fontWeight: FontWeight.w700),
            titleLarge: text.titleLarge
                ?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
            titleMedium: text.titleMedium
                ?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
            bodyMedium: text.bodyMedium?.copyWith(fontSize: 14),
            bodySmall: text.bodySmall
                ?.copyWith(fontSize: 12, color: LotDetailTokens.textSecondary),
          ),
          dividerColor: LotDetailTokens.border,
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: LotDetailTokens.surface,
            border: OutlineInputBorder(
                borderRadius:
                    BorderRadius.circular(LotDetailTokens.inputRadius),
                borderSide: const BorderSide(color: LotDetailTokens.border)),
            enabledBorder: OutlineInputBorder(
                borderRadius:
                    BorderRadius.circular(LotDetailTokens.inputRadius),
                borderSide: const BorderSide(color: LotDetailTokens.border)),
            focusedBorder: OutlineInputBorder(
                borderRadius:
                    BorderRadius.circular(LotDetailTokens.inputRadius),
                borderSide:
                    const BorderSide(color: LotDetailTokens.primary, width: 2)),
          ),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
            backgroundColor: LotDetailTokens.primary,
            foregroundColor: LotDetailTokens.surface,
            shape: shape,
          )),
          outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
            foregroundColor: LotDetailTokens.primary,
            side: const BorderSide(color: LotDetailTokens.border),
            shape: shape,
          )),
          textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                  foregroundColor: LotDetailTokens.primary)),
          cardTheme: CardThemeData(
              color: LotDetailTokens.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LotDetailTokens.radius),
                  side: const BorderSide(color: LotDetailTokens.border))),
        ),
        child: ColoredBox(color: LotDetailTokens.background, child: child),
      ),
    );
  }
}
