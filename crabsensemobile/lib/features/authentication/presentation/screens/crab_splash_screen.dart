import 'package:flutter/material.dart';
import '../../../../shared/widgets/backgrounds/fe_wave_background.dart';

import '../bloc/auth_bloc.dart';
import '../bloc/auth_event.dart';
import '../bloc/auth_state.dart';

class CrabSplashScreen extends StatefulWidget {
  const CrabSplashScreen({required this.authBloc, super.key});

  final AuthBloc authBloc;

  @override
  State<CrabSplashScreen> createState() => _CrabSplashScreenState();
}

class _CrabSplashScreenState extends State<CrabSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.authBloc.add(const AuthenticationStatusRequested());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        // 2026-12-06 15:05 (+07): bỏ ảnh nền AI, dùng nền sóng như web.
        const FeWaveBackground(base: Color(0xFFF7FBFB), blur: false, opacity: 1),
        SafeArea(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => Column(
              children: [
                const Spacer(flex: 2),
                Transform.translate(offset: const Offset(0, 48), child: child!),
                const Spacer(),
                SizedBox(
                  width: 220,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      minHeight: 10,
                      value: _controller.value,
                      backgroundColor: const Color(0xFFDCEBE8),
                      valueColor: const AlwaysStoppedAnimation(
                        Color(0xFF147E75),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Đang khởi động...',
                  style: TextStyle(
                    color: Color(0xFF153B56),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/crabsense_web_logo.png',
                  width: 178,
                  height: 178,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Vì một tương lai xanh',
                  style: TextStyle(
                    color: Color(0xFF147E75),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
