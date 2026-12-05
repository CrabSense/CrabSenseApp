import 'package:flutter/material.dart';

import '../../screens/login_waves.dart';

/// Nền trong app: cùng sóng mint với màn login, không dùng ảnh PNG.
class WaveBackground extends StatelessWidget {
  const WaveBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: loginWaveBase,
      child: LoginWaves(),
    );
  }
}
