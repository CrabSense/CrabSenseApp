import 'package:flutter/material.dart';

import '../../screens/login_waves.dart';

const dashboardMintBase = Color(0xFFEDF6F5);

/// Nền dashboard: mint + sóng login nhẹ. Không tự vẽ lớp 43 dải.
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
