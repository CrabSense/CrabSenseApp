import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/auth_models.dart';
import '../services/cloud_api_client.dart';
import '../services/cloud_auth_service.dart';
import 'login_screen.dart';
import 'login_waves.dart';
import 'main_shell_screen.dart';

/// Palette CrabSense — smart aquaculture.
abstract final class _FarmInk {
  static const primary = Color(0xFF087F5B);
  static const green = Color(0xFF12A87A);
  static const mint = Color(0xFFDDF7EE);
  static const lightMint = Color(0xFFF1FBF7);
  static const darkText = Color(0xFF12332D);
  static const secondary = Color(0xFF66847C);
  static const warning = Color(0xFFF97316);
  static const muted = Color(0xFF94A8A2);
  static const risk = Color(0xFFDC2626);
}

class FarmSelectScreen extends StatefulWidget {
  const FarmSelectScreen({
    super.key,
    required this.token,
    required this.user,
    this.refreshToken,
    this.persistSession = true,
    this.username,
  });

  final String token;
  final String? refreshToken;
  final AuthUser user;
  final bool persistSession;
  final String? username;

  @override
  State<FarmSelectScreen> createState() => _FarmSelectScreenState();
}

class _FarmSelectScreenState extends State<FarmSelectScreen> {
  final _auth = CloudAuthService();
  bool _loading = true;
  String? _error;
  AuthMePayload? _me;
  FarmSummary? _selected;

  @override
  void initState() {
    super.initState();
    _loadMe();
  }

  Future<void> _loadMe() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final me = await _auth.fetchMe(widget.token);
      if (!mounted) return;
      // Dùng cùng chính sách role với bước đăng nhập.
      if (!UserRoles.canUseDesktop(me.user.role)) {
        setState(() {
          _loading = false;
          _error = 'Desktop chỉ dành cho Farm Manager.';
        });
        return;
      }

      final farms = me.farms.where((farm) => !farm.isUnassigned).toList();
      final selected = _auth.resolveDefaultFarm(farms, me);
      if (selected == null || me.user.id != widget.user.id) {
        await _auth.clearSession();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error =
              'Chưa có khu nuôi được phân công. Vui lòng liên hệ quản trị viên trang trại.';
        });
        return;
      }
      setState(() {
        _me = AuthMePayload(
          user: me.user,
          farms: farms,
          isOrgAdmin: me.isOrgAdmin,
          canViewAllFarms: me.canViewAllFarms,
          defaultFarmId: me.defaultFarmId,
        );
        _selected = selected;
        _loading = false;
      });
    } on CloudApiException catch (e) {
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Lỗi tải farm: $e';
      });
    }
  }

  Future<void> _continue() async {
    final me = _me;
    final farm = _selected;
    if (me == null || farm == null || me.farms.isEmpty) return;
    final all = farm.isAllAssigned && me.user.role == UserRoles.farmManager;
    if (!all && (farm.isUnassigned || !me.farms.contains(farm))) return;

    final session = AuthSession(
      token: widget.token,
      refreshToken: widget.refreshToken,
      user: me.user,
      farms: me.farms,
      selectedFarm: all ? me.farms.first : farm,
      allAreasSelected: all,
      isOrgAdmin: me.isOrgAdmin,
    );

    if (widget.persistSession) {
      await _auth.persistSession(
        session,
        username: widget.username ?? me.user.username ?? me.user.email,
      );
    } else {
      await _auth.clearSession(keepUsername: false);
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => MainShellScreen(session: session)),
    );
  }

  /// Login dùng `pushReplacement` nên không còn route để `pop`.
  Future<void> _goBackToLogin() async {
    await _auth.clearSession(keepUsername: true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: loginWaveBase,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const LoginWaves(),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextButton.icon(
                    onPressed: _goBackToLogin,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Color(0xFF147E75),
                      size: 20,
                    ),
                    label: Text(
                      'Quay lại',
                      style: GoogleFonts.beVietnamPro(
                        color: const Color(0xFF147E75),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF147E75),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 700),
                        child: _FarmSelectCard(
                          loading: _loading,
                          error: _error,
                          user: widget.user,
                          me: _me,
                          selected: _selected,
                          onRetry: _loadMe,
                          onBack: _goBackToLogin,
                          onFarmChanged: (v) => setState(() => _selected = v),
                          onContinue: _continue,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FarmSelectCard extends StatelessWidget {
  const _FarmSelectCard({
    required this.loading,
    required this.error,
    required this.user,
    required this.me,
    required this.selected,
    required this.onRetry,
    required this.onBack,
    required this.onFarmChanged,
    required this.onContinue,
  });

  final bool loading;
  final String? error;
  final AuthUser user;
  final AuthMePayload? me;
  final FarmSummary? selected;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final ValueChanged<FarmSummary> onFarmChanged;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFE1EFEB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A164850),
            blurRadius: 50,
            offset: Offset(0, 20),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 28, 36, 30),
        child: _buildContent(context),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    if (loading) {
      return const SizedBox(
        height: 240,
        child: Center(
          child: CircularProgressIndicator(
            color: _FarmInk.green,
            strokeWidth: 2.5,
          ),
        ),
      );
    }

    if (error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: _FarmInk.risk),
          const SizedBox(height: 14),
          Text(
            error!,
            textAlign: TextAlign.center,
            style: GoogleFonts.beVietnamPro(
              fontSize: 14,
              color: _FarmInk.darkText,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onBack,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _FarmInk.secondary,
                    backgroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(
                      color: _FarmInk.mint.withValues(alpha: 0.9),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    'Quay lại',
                    style:
                        GoogleFonts.beVietnamPro(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _CtaButton(
                  label: 'Thử lại',
                  onPressed: onRetry,
                ),
              ),
            ],
          ),
        ],
      );
    }

    final payload = me!;
    final farms = [
      if (payload.user.role == UserRoles.farmManager &&
          payload.farms.isNotEmpty)
        FarmSummary.allAssigned,
      ...payload.farms,
    ];
    final greeting =
        user.displayName.trim().isEmpty ? 'Chủ trại' : user.displayName;
    final selectedFarm = selected;
    final ctaLabel = selectedFarm == null || selectedFarm.isUnassigned
        ? 'Tiếp tục'
        : selectedFarm.isAllAssigned
            ? 'Tiếp tục với tất cả khu'
            : 'Tiếp tục vào ${selectedFarm.name}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Image.asset(
            'assets/images/logo.png',
            height: 88,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Chọn khu nuôi',
          textAlign: TextAlign.center,
          style: GoogleFonts.beVietnamPro(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            color: _FarmInk.darkText,
            letterSpacing: -0.4,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Xin chào, $greeting!',
          textAlign: TextAlign.center,
          style: GoogleFonts.beVietnamPro(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: _FarmInk.secondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Bạn muốn quản lý khu nuôi nào hôm nay?',
          textAlign: TextAlign.center,
          style: GoogleFonts.beVietnamPro(
            fontSize: 13.5,
            color: _FarmInk.muted,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 22),
        Text(
          'DANH SÁCH KHU NUÔI',
          style: GoogleFonts.beVietnamPro(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: _FarmInk.secondary,
          ),
        ),
        const SizedBox(height: 10),
        ...List.generate(farms.length, (i) {
          final farm = farms[i];
          final isSelected = selected?.id == farm.id;
          return Padding(
            padding: EdgeInsets.only(bottom: i == farms.length - 1 ? 0 : 10),
            child: _AreaCard(
              farm: farm,
              selected: isSelected,
              status: _FarmAreaStatus.normal,
              onTap: () => onFarmChanged(farm),
            ),
          );
        }),
        const SizedBox(height: 16),
        const _SystemStatusBar(),
        const SizedBox(height: 22),
        _CtaButton(
          label: ctaLabel,
          onPressed: selectedFarm == null ? null : onContinue,
        ),
      ],
    );
  }
}

enum _FarmAreaStatus { normal, warning, paused }

class _AreaCard extends StatelessWidget {
  const _AreaCard({
    required this.farm,
    required this.selected,
    required this.status,
    required this.onTap,
  });

  final FarmSummary farm;
  final bool selected;
  final _FarmAreaStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = switch (status) {
      _FarmAreaStatus.normal => ('Bình thường', _FarmInk.green),
      _FarmAreaStatus.warning => ('Có cảnh báo', _FarmInk.warning),
      _FarmAreaStatus.paused => ('Tạm ngưng', _FarmInk.muted),
    };

    final subtitle = farm.isAllAssigned
        ? 'Xem tổng quan các khu được giao'
        : farm.isUnassigned
            ? 'Chưa gán mã khu nuôi'
            : (farm.code.isEmpty || farm.code == farm.name
                ? 'Khu nuôi CrabSense'
                : farm.code);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: selected ? _FarmInk.lightMint : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? _FarmInk.green : const Color(0xFFD7EBE3),
              width: selected ? 1.6 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _FarmInk.green.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected
                      ? _FarmInk.mint
                      : _FarmInk.lightMint.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  farm.isAllAssigned
                      ? Icons.dashboard_outlined
                      : Icons.home_work_outlined,
                  color: selected ? _FarmInk.primary : _FarmInk.green,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      farm.name,
                      style: GoogleFonts.beVietnamPro(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: _FarmInk.darkText,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: GoogleFonts.beVietnamPro(
                        fontSize: 12.5,
                        color: _FarmInk.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    statusLabel,
                    style: GoogleFonts.beVietnamPro(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: selected ? _FarmInk.primary : _FarmInk.muted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SystemStatusBar extends StatelessWidget {
  const _SystemStatusBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: _FarmInk.lightMint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _FarmInk.mint.withValues(alpha: 0.9)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.sensors_rounded,
            size: 18,
            color: _FarmInk.green,
          ),
          const SizedBox(width: 8),
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: _FarmInk.green,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Hệ thống hoạt động bình thường',
              style: GoogleFonts.beVietnamPro(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _FarmInk.darkText,
              ),
            ),
          ),
          Text(
            'Cập nhật: vừa xong',
            style: GoogleFonts.beVietnamPro(
              fontSize: 12,
              color: _FarmInk.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CtaButton extends StatelessWidget {
  const _CtaButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;

    return SizedBox(
      width: double.infinity,
      height: 58,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: enabled
              ? const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xFF087F5B),
                    Color(0xFF12A87A),
                    Color(0xFF35C997),
                  ],
                )
              : null,
          color: enabled ? null : const Color(0xFFD0E5DC),
          borderRadius: BorderRadius.circular(14),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: _FarmInk.green.withValues(alpha: 0.32),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(14),
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.beVietnamPro(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: enabled ? Colors.white : _FarmInk.muted,
                    ),
                  ),
                  if (enabled) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
