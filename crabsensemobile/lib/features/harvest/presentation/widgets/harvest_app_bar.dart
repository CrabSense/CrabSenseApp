import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../app/theme.dart';

AppBar buildHarvestAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
  VoidCallback? onBack,
  bool backEnabled = true,
}) => AppBar(
  backgroundColor: CrabSenseColors.headerBg,
  foregroundColor: Colors.white,
  surfaceTintColor: Colors.transparent,
  title: Text(title, style: const TextStyle(color: Colors.white)),
  leading: IconButton(
    color: Colors.white,
    icon: const BackButtonIcon(),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: backEnabled ? onBack ?? () => _back(context) : null,
  ),
  actionsIconTheme: const IconThemeData(color: Colors.white),
  actions: actions,
);

void _back(BuildContext context) {
  final navigator = Navigator.of(context);
  final router = GoRouter.maybeOf(context);
  if (navigator.canPop()) {
    navigator.pop();
  } else if (router?.canPop() == true) {
    router!.pop();
  } else if (router != null) {
    router.go(RoutePaths.dashboard);
  }
}
