import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/device_preferences.dart';
import '../../../../core/di/injection.dart';
import '../../../../shared/services/background_sync_service.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../widgets/profile_hub_scaffold.dart';

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  final prefs = DevicePreferences.instance;
  bool saving = false;

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> save(String key, Object value) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await prefs.save(key, value);
      if (key == 'autoSync' &&
          !kIsWeb &&
          sl.isRegistered<BackgroundSyncService>()) {
        final background = sl<BackgroundSyncService>();
        if (prefs.autoSync) {
          await background.schedulePeriodicSync();
        } else {
          await background.cancelSync();
        }
      }
    } catch (_) {
      message('Không thể áp dụng cài đặt. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> pick<T extends Object>(
    String key,
    Map<T, String> options,
  ) async {
    final next = await showModalBottomSheet<T>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in options.entries)
              ListTile(
                title: Text(entry.value),
                onTap: () => Navigator.pop(ctx, entry.key),
              ),
          ],
        ),
      ),
    );
    if (mounted && next != null) await save(key, next);
  }

  Future<void> clearImages() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa bộ nhớ đệm ảnh?'),
        content: const Text(
          'Chỉ giải phóng ảnh tạm trong RAM. Ảnh gốc và dữ liệu chờ đồng bộ được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    PaintingBinding.instance.imageCache.clear();
    setState(() {});
    message('Đã giải phóng bộ nhớ đệm ảnh.');
  }

  @override
  Widget build(BuildContext context) {
    final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
    return ProfileHubScaffold(
      title: 'Cài đặt ứng dụng',
      body: AbsorbPointer(
        absorbing: saving,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            const HubSectionLabel(label: 'Hiển thị trên thiết bị'),
            HubCard(
              child: Column(
                children: [
                  HubTile(
                    icon: Icons.dark_mode_outlined,
                    title: 'Chế độ tối',
                    subtitle:
                        'Áp dụng cho các thành phần dùng giao diện hệ thống',
                    trailing: Switch(
                      value: prefs.dark,
                      activeTrackColor: kHomePrimary,
                      onChanged: (v) => save('dark', v),
                    ),
                  ),
                  HubTile(
                    icon: Icons.language_rounded,
                    title: 'Ngôn ngữ',
                    subtitle: 'Hộp thoại hệ thống và bộ chọn ngày',
                    value: prefs.english ? 'English' : 'Tiếng Việt',
                    onTap: () =>
                        pick('english', {false: 'Tiếng Việt', true: 'English'}),
                  ),
                  HubTile(
                    icon: Icons.straighten_rounded,
                    title: 'Nhiệt độ trên trang chủ',
                    value: prefs.fahrenheit ? '°F' : '°C',
                    onTap: () => pick('fahrenheit', {false: '°C', true: '°F'}),
                    showDivider: false,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const HubSectionLabel(label: 'Vận hành'),
            HubCard(
              child: Column(
                children: [
                  HubTile(
                    icon: Icons.notifications_none_rounded,
                    title: 'Cài đặt thông báo',
                    subtitle: 'Cảnh báo, nhắc việc, âm thanh',
                    onTap: () => context.push(RoutePaths.notificationSettings),
                  ),
                  HubTile(
                    icon: Icons.camera_alt_outlined,
                    title: 'Ảnh cua và chăm sóc hộp',
                    subtitle: 'Chiều rộng ảnh tối đa',
                    value: '${prefs.photoWidth} px',
                    onTap: () => pick('photoWidth', {
                      1280: '1280 px',
                      1920: '1920 px',
                      2560: '2560 px',
                    }),
                  ),
                  HubTile(
                    icon: Icons.storage_rounded,
                    title: 'Xóa bộ nhớ đệm ảnh',
                    subtitle: 'Ảnh tạm trong RAM',
                    value: '${(bytes / 1048576).toStringAsFixed(1)} MB',
                    onTap: clearImages,
                  ),
                  HubTile(
                    icon: Icons.autorenew_rounded,
                    title: 'Tự động đồng bộ',
                    subtitle: 'Khi đăng nhập hoặc kết nối lại',
                    trailing: Switch(
                      value: prefs.autoSync,
                      activeTrackColor: kHomePrimary,
                      onChanged: (v) => save('autoSync', v),
                    ),
                  ),
                  HubTile(
                    icon: Icons.timer_outlined,
                    title: 'Làm mới trang chủ',
                    value: '${prefs.refreshSeconds} giây',
                    onTap: () => pick('refreshSeconds', {
                      for (final sec in [15, 30, 60, 120]) sec: '$sec giây',
                    }),
                    showDivider: false,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
