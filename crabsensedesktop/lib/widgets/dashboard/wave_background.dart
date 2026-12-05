import 'package:flutter/material.dart';

import '../../screens/login_waves.dart';

/// 2026-12-05 13:20 (+07): nền dashboard = mint #edf6f5 như FE, sóng nhẹ (opacity 0.5, blur 6) thay vì nền trắng.
const dashboardMintBase = Color(0xFFEDF6F5);

class WaveBackground extends StatelessWidget {
  const WaveBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: dashboardMintBase,
      child: LoginWaves(opacity: 0.5, drawBase: false),
    );
  }
}
