import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/cloud_auth_service.dart';
import '../utils/ascii_input_formatter.dart';
import 'farm_select_screen.dart';
import 'login_waves.dart';

/// Palette theo UI_Login.png — xanh lá / teal / navy.
abstract final class _LoginInk {
  static const brand = Color(0xFF0D5C3D);
  static const title = Color(0xFF163A5C);
  static const body = Color(0xFF5A6B75);
  static const muted = Color(0xFF8A9BA3);
  static const teal = Color(0xFF147E75);
  static const leaf = Color(0xFF147E75);
  static const fieldFill = Color(0xFFF3F6F5);
  static const fieldBorder = Color(0xFFD0DDD6);
  static const onImage = Color(0xFF0F2A1C);

  static List<Shadow> get softGlow => [
        Shadow(color: Colors.white.withValues(alpha: 0.9), blurRadius: 10),
        Shadow(color: Colors.white.withValues(alpha: 0.55), blurRadius: 18),
      ];
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authService = CloudAuthService();

  bool _rememberMe = true;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _loginError;

  @override
  void initState() {
    super.initState();
    _prefillRememberedUsername();
  }

  Future<void> _prefillRememberedUsername() async {
    final username = await _authService.loadRememberedUsername();
    if (!mounted || username == null) return;
    _usernameController.text = username;
    setState(() => _rememberMe = true);
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _loginError = null;
    });

    final result = await _authService.signIn(
      username: _usernameController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result.success) {
      if (!_rememberMe) {
        await _authService.clearSession(keepUsername: false);
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => FarmSelectScreen(
            token: result.token!,
            refreshToken: result.refreshToken,
            user: result.user!,
            persistSession: _rememberMe,
            username: _usernameController.text.trim(),
          ),
        ),
      );
      return;
    }

    setState(() {
      _loginError = result.errorMessage ??
          'Tên đăng nhập hoặc mật khẩu không chính xác. Vui lòng kiểm tra và thử lại.';
    });
  }

  void _clearLoginError() {
    if (_loginError == null) return;
    setState(() => _loginError = null);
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 960;
                return Column(
                  children: [
                    Expanded(
                      child: wide
                          ? _WideLayout(
                              formKey: _formKey,
                              usernameController: _usernameController,
                              passwordController: _passwordController,
                              rememberMe: _rememberMe,
                              obscurePassword: _obscurePassword,
                              isLoading: _isLoading,
                              loginError: _loginError,
                              onRememberMeChanged: (v) =>
                                  setState(() => _rememberMe = v ?? false),
                              onTogglePassword: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              onDismissError: _clearLoginError,
                              onLogin: _handleLogin,
                              onFieldChanged: _clearLoginError,
                            )
                          : _CompactLayout(
                              formKey: _formKey,
                              usernameController: _usernameController,
                              passwordController: _passwordController,
                              rememberMe: _rememberMe,
                              obscurePassword: _obscurePassword,
                              isLoading: _isLoading,
                              loginError: _loginError,
                              onRememberMeChanged: (v) =>
                                  setState(() => _rememberMe = v ?? false),
                              onTogglePassword: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              onDismissError: _clearLoginError,
                              onLogin: _handleLogin,
                              onFieldChanged: _clearLoginError,
                            ),
                    ),
                    const _LoginFooter(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WideLayout extends StatelessWidget {
  const _WideLayout({
    required this.formKey,
    required this.usernameController,
    required this.passwordController,
    required this.rememberMe,
    required this.obscurePassword,
    required this.isLoading,
    required this.loginError,
    required this.onRememberMeChanged,
    required this.onTogglePassword,
    required this.onDismissError,
    required this.onLogin,
    required this.onFieldChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final bool rememberMe;
  final bool obscurePassword;
  final bool isLoading;
  final String? loginError;
  final ValueChanged<bool?> onRememberMeChanged;
  final VoidCallback onTogglePassword;
  final VoidCallback onDismissError;
  final VoidCallback onLogin;
  final VoidCallback onFieldChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 40, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(flex: 12, child: _BrandColumn()),
          const SizedBox(width: 12),
          Expanded(
            flex: 10,
            child: Align(
              alignment: Alignment.center,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: _LoginCard(
                    formKey: formKey,
                    usernameController: usernameController,
                    passwordController: passwordController,
                    rememberMe: rememberMe,
                    obscurePassword: obscurePassword,
                    isLoading: isLoading,
                    loginError: loginError,
                    onRememberMeChanged: onRememberMeChanged,
                    onTogglePassword: onTogglePassword,
                    onDismissError: onDismissError,
                    onLogin: onLogin,
                    onFieldChanged: onFieldChanged,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactLayout extends StatelessWidget {
  const _CompactLayout({
    required this.formKey,
    required this.usernameController,
    required this.passwordController,
    required this.rememberMe,
    required this.obscurePassword,
    required this.isLoading,
    required this.loginError,
    required this.onRememberMeChanged,
    required this.onTogglePassword,
    required this.onDismissError,
    required this.onLogin,
    required this.onFieldChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final bool rememberMe;
  final bool obscurePassword;
  final bool isLoading;
  final String? loginError;
  final ValueChanged<bool?> onRememberMeChanged;
  final VoidCallback onTogglePassword;
  final VoidCallback onDismissError;
  final VoidCallback onLogin;
  final VoidCallback onFieldChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        children: [
          const _BrandColumn(compact: true),
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: _LoginCard(
              formKey: formKey,
              usernameController: usernameController,
              passwordController: passwordController,
              rememberMe: rememberMe,
              obscurePassword: obscurePassword,
              isLoading: isLoading,
              loginError: loginError,
              onRememberMeChanged: onRememberMeChanged,
              onTogglePassword: onTogglePassword,
              onDismissError: onDismissError,
              onLogin: onLogin,
              onFieldChanged: onFieldChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// Cột branding trái theo UI_Login.png — lưới 3×3 (cột 1 trống).
class _BrandColumn extends StatelessWidget {
  const _BrandColumn({this.compact = false});

  final bool compact;

  /// Cột 1 hẹp (để trống nhìn thấy cua nền), cột 2–3 chứa nội dung.
  static const _col1 = 2;
  static const _col23 = 7;

  Widget _row1({required bool expand}) {
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Expanded(flex: _col1, child: SizedBox.shrink()),
        Expanded(
          flex: _col23,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Image.asset(
              'assets/images/logo.png',
              height: compact ? 132 : 180,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
      ],
    );
    if (!expand) return content;
    return Expanded(flex: 4, child: content);
  }

  Widget _row2({required bool expand}) {
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Expanded(flex: _col1, child: SizedBox.shrink()),
        Expanded(
          flex: _col23,
          child: Align(
            alignment: Alignment.topCenter,
            child: _BrandCopy(compact: compact),
          ),
        ),
      ],
    );
    if (!expand) return content;
    return Expanded(flex: 5, child: content);
  }

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row1(expand: false),
          const SizedBox(height: 12),
          _row2(expand: false),
        ],
      );
    }

    return Column(
      children: [
        _row1(expand: true),
        const SizedBox(height: 8),
        _row2(expand: true),
      ],
    );
  }
}

class _BrandCopy extends StatelessWidget {
  const _BrandCopy({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color(0xFF3FA83F),
              Color(0xFF147E75),
              Color(0xFF0F6F86),
            ],
          ).createShader(bounds),
          child: Text(
            'CrabSense',
            textAlign: TextAlign.center,
            style: GoogleFonts.beVietnamPro(
              color: Colors.white,
              fontSize: compact ? 40 : 52,
              fontWeight: FontWeight.w800,
              height: 1.05,
              letterSpacing: -0.6,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'TRẠI NUÔI CUA LỘT THÔNG MINH',
          textAlign: TextAlign.center,
          style: GoogleFonts.beVietnamPro(
            color: _LoginInk.title,
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            shadows: _LoginInk.softGlow,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Công nghệ đồng hành — Cua khỏe mỗi ngày',
          textAlign: TextAlign.center,
          style: GoogleFonts.beVietnamPro(
            color: _LoginInk.body,
            fontSize: compact ? 13 : 14.5,
            fontWeight: FontWeight.w500,
            shadows: _LoginInk.softGlow,
          ),
        ),
        Container(
          margin: const EdgeInsets.only(top: 8, bottom: 22),
          width: 180,
          height: 2.5,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                _LoginInk.leaf,
                _LoginInk.leaf.withValues(alpha: 0.12),
              ],
            ),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const _FeatureRow(),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow();

  // Khớp FeatureRow trong CrabSenseFE/src/pages/Login.jsx
  static const _items = [
    (Icons.bar_chart_outlined, 'Giám sát\nthông minh'),
    (Icons.settings_outlined, 'Quản lý\ndễ dàng'),
    (Icons.spa_outlined, 'Môi trường\nổn định'),
    (Icons.verified_user_outlined, 'Năng suất\nbền vững'),
  ];

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 3.1,
        children: [
          for (final item in _items)
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xCCFFFFFF),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFFCFE6E0)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A147E75),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDFF3EA),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(item.$1, color: const Color(0xFF147E75), size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.$2,
                        style: GoogleFonts.beVietnamPro(
                          color: const Color(0xFF153B56),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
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
}

class _LoginCard extends StatelessWidget {
  const _LoginCard({
    required this.formKey,
    required this.usernameController,
    required this.passwordController,
    required this.rememberMe,
    required this.obscurePassword,
    required this.isLoading,
    required this.loginError,
    required this.onRememberMeChanged,
    required this.onTogglePassword,
    required this.onDismissError,
    required this.onLogin,
    required this.onFieldChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final bool rememberMe;
  final bool obscurePassword;
  final bool isLoading;
  final String? loginError;
  final ValueChanged<bool?> onRememberMeChanged;
  final VoidCallback onTogglePassword;
  final VoidCallback onDismissError;
  final VoidCallback onLogin;
  final VoidCallback onFieldChanged;

  @override
  Widget build(BuildContext context) {
    final hasAuthError = loginError != null;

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
          clipBehavior: Clip.antiAlias,
          child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 26, 32, 26),
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Đăng nhập quản trị',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.beVietnamPro(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF153B56),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Theo dõi hệ thống ngay trên bảng quản trị.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.beVietnamPro(
                          fontSize: 13,
                          color: _LoginInk.body,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: SizedBox(
                          width: 120,
                          height: 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFFE4EEEB),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Center(
                              child: Container(
                                width: 60,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF147E75),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const _FieldLabel('Tên đăng nhập'),
                      const SizedBox(height: 7),
                      _AuthTextField(
                        controller: usernameController,
                        username: true,
                        hint: 'Tên tài khoản quản trị',
                        icon: Icons.person_outline_rounded,
                        showAuthError: hasAuthError,
                        onChanged: (_) => onFieldChanged(),
                        onSubmitted: (_) => onLogin(),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Vui lòng nhập tên đăng nhập';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      const _FieldLabel('Mật khẩu'),
                      const SizedBox(height: 7),
                      _AuthTextField(
                        controller: passwordController,
                        hint: 'Nhập mật khẩu',
                        icon: Icons.lock_outline_rounded,
                        obscureText: obscurePassword,
                        showAuthError: hasAuthError,
                        onChanged: (_) => onFieldChanged(),
                        onSubmitted: (_) => onLogin(),
                        suffix: IconButton(
                          icon: Icon(
                            obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: _LoginInk.muted,
                            size: 20,
                          ),
                          onPressed: onTogglePassword,
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) {
                            return 'Vui lòng nhập mật khẩu';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            height: 24,
                            width: 24,
                            child: Checkbox(
                              value: rememberMe,
                              onChanged: onRememberMeChanged,
                              activeColor: _LoginInk.brand,
                              side: const BorderSide(color: Color(0xFFB5C9BF)),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Ghi nhớ đăng nhập',
                              style: GoogleFonts.beVietnamPro(
                                fontSize: 12.5,
                                color: _LoginInk.body,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                scrollable: true,
                                title: const Text('Đặt lại mật khẩu'),
                                content: const Text(
                                  '1. Liên hệ quản trị viên trang trại qua kênh nội bộ. Cung cấp tên đăng nhập để xác minh danh tính. Không gửi mật khẩu cũ.\n\n'
                                  '2. Nhận mật khẩu mới từ quản trị viên qua kênh riêng.\n\n'
                                  '3. Đăng nhập và chọn Hồ sơ → Đổi mật khẩu để đặt mật khẩu riêng.',
                                ),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('Đã hiểu')),
                                ],
                              ),
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF147E75),
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Quên mật khẩu?',
                              style: GoogleFonts.beVietnamPro(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (loginError != null) ...[
                        const SizedBox(height: 16),
                        _LoginErrorAlert(
                          message: loginError!,
                          onDismiss: onDismissError,
                        ),
                      ],
                      const SizedBox(height: 16),
                      _LoginButton(isLoading: isLoading, onPressed: onLogin),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(
                            child: Divider(color: Color(0xFFD5DED8)),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'hoặc',
                              style: GoogleFonts.beVietnamPro(
                                fontSize: 12,
                                color: _LoginInk.muted,
                              ),
                            ),
                          ),
                          const Expanded(
                            child: Divider(color: Color(0xFFD5DED8)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text('Liên hệ quản trị viên trang trại để được cấp tài khoản.'),
                    ],
                  ),
                ),
          ),
    );
  }
}

class _LoginErrorAlert extends StatelessWidget {
  const _LoginErrorAlert({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  static const _bg = Color(0xFFFEF2F2);
  static const _border = Color(0xFFFECACA);
  static const _icon = Color(0xFFDC2626);
  static const _title = Color(0xFF991B1B);
  static const _body = Color(0xFFB91C1C);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.error_outline_rounded,
              color: _icon,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đăng nhập không thành công',
                  style: GoogleFonts.beVietnamPro(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _title,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: GoogleFonts.beVietnamPro(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: _body,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18, color: _icon),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            splashRadius: 16,
            tooltip: 'Đóng',
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: GoogleFonts.beVietnamPro(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: _LoginInk.title,
      ),
    );
  }
}

class _AuthTextField extends StatelessWidget {
  const _AuthTextField({
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.username = false,
    this.suffix,
    this.validator,
    this.showAuthError = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final bool username;
  final Widget? suffix;
  final String? Function(String?)? validator;
  final bool showAuthError;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  static const _errorBorder = Color(0xFFFECACA);
  static const _errorFocus = Color(0xFFF87171);

  @override
  Widget build(BuildContext context) {
    final borderColor =
        showAuthError ? _errorBorder : _LoginInk.fieldBorder;
    final focusColor = showAuthError ? _errorFocus : _LoginInk.teal;

    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      // Preserve the exact password, including UTF-8 characters, even when visible.
      inputFormatters: username ? const [AsciiTextInputFormatter()] : null,
      validator: validator,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      textInputAction: TextInputAction.done,
      style: GoogleFonts.beVietnamPro(
        fontSize: 14.5,
        color: _LoginInk.title,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.beVietnamPro(color: _LoginInk.muted),
        filled: true,
        fillColor: showAuthError ? const Color(0xFFFFF7F7) : _LoginInk.fieldFill,
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        prefixIcon: Icon(
          icon,
          color: showAuthError ? const Color(0xFFDC2626) : _LoginInk.teal,
          size: 21,
        ),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: focusColor, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _errorBorder),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _errorFocus, width: 1.5),
        ),
      ),
    );
  }
}

class _LoginButton extends StatelessWidget {
  const _LoginButton({required this.isLoading, required this.onPressed});

  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0xFF147E75), Color(0xFF1C9B78)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40147E75),
              blurRadius: 14,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: isLoading ? null : onPressed,
            borderRadius: BorderRadius.circular(16),
            child: Center(
              child: isLoading
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Đăng nhập',
                          style: GoogleFonts.beVietnamPro(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginFooter extends StatelessWidget {
  const _LoginFooter();

  @override
  Widget build(BuildContext context) {
    final linkStyle = GoogleFonts.beVietnamPro(
      color: _LoginInk.onImage,
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: _LoginInk.brand,
      shadows: _LoginInk.softGlow,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 4, 36, 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 720;
          final links = [
            Text('Chính sách', style: linkStyle),
            Text('Điều khoản', style: linkStyle),
            Text('Trợ giúp', style: linkStyle),
            Text('Liên hệ', style: linkStyle),
          ];

          final copyright = Text(
            '© 2026 CrabSense • Trại nuôi cua lột',
            style: GoogleFonts.beVietnamPro(
              color: _LoginInk.onImage,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              shadows: _LoginInk.softGlow,
            ),
            textAlign: narrow ? TextAlign.center : TextAlign.left,
          );

          if (narrow) {
            return Column(
              children: [
                copyright,
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  children: links,
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: copyright),
              Wrap(spacing: 16, children: links),
            ],
          );
        },
      ),
    );
  }
}

