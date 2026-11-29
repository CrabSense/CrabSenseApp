// 2026-11-30 01:04 (+07): mảnh giao diện dùng chung cho khung ray camera.
import 'package:flutter/material.dart';

import '../../models/rail.dart';
import '../../services/rail_api.dart';
import '../../services/rail_service.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';

Color railToneColor(RailTone tone) => switch (tone) {
      RailTone.ok => DashboardColors.healthy,
      RailTone.warn => const Color(0xFFB45309),
      RailTone.bad => DashboardColors.risk,
      RailTone.busy => kMgmtBlue,
      RailTone.neutral => DashboardColors.dead,
    };

class RailPill extends StatelessWidget {
  const RailPill(this.info, {super.key});

  final (String, RailTone) info;

  @override
  Widget build(BuildContext context) =>
      MgmtStatusBadge(label: info.$1, color: railToneColor(info.$2));
}

class RailCard extends StatelessWidget {
  const RailCard({super.key, required this.child, this.title, this.trailing});

  final String? title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: mgmtCardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: bvText(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: DashboardColors.textPrimary,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }
}

/// Dòng báo lỗi, cảnh báo hoặc thành công.
class RailBanner extends StatelessWidget {
  const RailBanner({
    super.key,
    required this.message,
    required this.tone,
    this.onRetry,
  });

  final String message;
  final RailTone tone;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final color = railToneColor(tone);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            tone == RailTone.ok
                ? Icons.check_circle_outline
                : Icons.info_outline,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: bvText(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: DashboardColors.textPrimary,
              ),
            ),
          ),
          if (onRetry != null)
            MgmtOutlineButton(label: 'Thử lại', onTap: onRetry, height: 32),
        ],
      ),
    );
  }
}

/// Lỗi cập nhật, lỗi thao tác và thông báo thao tác của [service].
class RailMessages extends StatelessWidget {
  const RailMessages({super.key, required this.service});

  final RailService service;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (service.error != null && service.loadedOnce)
          RailBanner(
            message: 'Không cập nhật được: ${service.error}',
            tone: RailTone.bad,
            onRetry: () => service.refresh(forceImages: true),
          ),
        if (service.actionError != null)
          RailBanner(message: service.actionError!, tone: RailTone.bad),
        if (service.notice != null)
          RailBanner(message: service.notice!, tone: RailTone.ok),
      ],
    );
  }
}

/// Ảnh trong kho của máy chủ, tải kèm phiên đăng nhập.
class RailImage extends StatelessWidget {
  const RailImage({
    super.key,
    required this.api,
    required this.mediaId,
    this.fit = BoxFit.cover,
    this.cacheWidth,
  });

  final RailApi api;
  final String? mediaId;
  final BoxFit fit;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    Widget placeholder(IconData icon, String text) => ColoredBox(
          color: DashboardColors.lightMint,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: DashboardColors.textMuted),
                const SizedBox(height: 4),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: bvText(fontSize: 11, color: DashboardColors.textMuted),
                ),
              ],
            ),
          ),
        );
    final id = mediaId;
    if (id == null) {
      return placeholder(Icons.image_not_supported_outlined, 'Chưa có ảnh');
    }
    return Image.network(
      api.mediaUrl(id),
      headers: api.headers,
      fit: fit,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      loadingBuilder: (_, child, progress) => progress == null
          ? child
          : const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
      errorBuilder: (_, __, ___) =>
          placeholder(Icons.broken_image_outlined, 'Không tải được ảnh'),
    );
  }
}

/// Hỏi lý do tạm dừng; null là người dùng đóng hộp thoại.
Future<String?> askPauseReason(BuildContext context, String boxCode) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PauseDialog(boxCode: boxCode),
  );
}

class _PauseDialog extends StatefulWidget {
  const _PauseDialog({required this.boxCode});

  final String boxCode;

  @override
  State<_PauseDialog> createState() => _PauseDialogState();
}

class _PauseDialogState extends State<_PauseDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Tạm dừng hộp ${widget.boxCode}',
        style: bvText(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: DashboardColors.textPrimary,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hộp sẽ không chụp theo lịch cho tới khi bật lại. '
              'Chụp theo yêu cầu vẫn dùng được.',
              style: bvText(fontSize: 12.5, color: DashboardColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              autofocus: true,
              maxLength: 200,
              style: bvText(color: DashboardColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Lý do (bắt buộc)',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) {
                  Navigator.pop(context, value.trim());
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: DashboardColors.brand),
          onPressed: text.isEmpty ? null : () => Navigator.pop(context, text),
          child: const Text('Tạm dừng'),
        ),
      ],
    );
  }
}

/// Nút chọn ngày có nút xóa.
class RailDateButton extends StatelessWidget {
  const RailDateButton({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.first,
    this.last,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) {
    String two(int v) => v.toString().padLeft(2, '0');
    final day = value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MgmtOutlineButton(
          icon: Icons.calendar_today_outlined,
          label: day == null
              ? label
              : '$label: ${two(day.day)}/${two(day.month)}/${day.year}',
          borderColor: DashboardColors.cardBorder,
          onTap: () async {
            final lower = first ?? DateTime(2020);
            final upper = last ?? DateTime.now();
            var start = value ?? upper;
            if (start.isBefore(lower)) start = lower;
            if (start.isAfter(upper)) start = upper;
            final picked = await showDatePicker(
              context: context,
              initialDate: start,
              firstDate: lower,
              lastDate: upper,
            );
            if (picked != null) onChanged(picked);
          },
        ),
        if (day != null)
          IconButton(
            tooltip: 'Bỏ lọc $label',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 16),
            onPressed: () => onChanged(null),
          ),
      ],
    );
  }
}
