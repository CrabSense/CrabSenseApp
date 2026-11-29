// 2026-11-30 01:04 (+07): trình xem ảnh theo thời gian: ảnh trước/sau, phóng to.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/rail.dart';
import '../../services/rail_api.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';
import 'rail_ui.dart';

/// [images] xếp mới nhất trước. Giữ nguyên ảnh đang xem khi danh sách cập nhật.
class RailImageViewer extends StatefulWidget {
  const RailImageViewer({
    super.key,
    required this.api,
    required this.images,
    required this.emptyText,
  });

  final RailApi api;
  final List<RailRun> images;
  final String emptyText;

  @override
  State<RailImageViewer> createState() => _RailImageViewerState();
}

class _RailImageViewerState extends State<RailImageViewer> {
  /// Null là luôn theo ảnh mới nhất.
  String? _runId;

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    if (images.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Text(
          widget.emptyText,
          textAlign: TextAlign.center,
          style: bvText(fontSize: 13, color: DashboardColors.textMuted),
        ),
      );
    }
    var index = images.indexWhere((r) => r.id == _runId);
    if (index < 0) index = 0;
    final run = images[index];
    // Danh sách mới nhất trước: "Ảnh trước" là ảnh cũ hơn.
    void show(int next) =>
        setState(() => _runId = next == 0 ? null : images[next].id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 16 / 10,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Tooltip(
              message: 'Bấm để phóng to',
              child: InkWell(
                onTap: () => showRailImage(context, widget.api, images, index),
                child: RailImage(
                  api: widget.api,
                  mediaId: run.mediaAssetId,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            MgmtOutlineButton(
              icon: Icons.chevron_left_rounded,
              label: 'Ảnh trước',
              color: index < images.length - 1
                  ? DashboardColors.brand
                  : DashboardColors.dead,
              onTap: index < images.length - 1 ? () => show(index + 1) : null,
            ),
            Expanded(
              child: Text(
                '${railWhen(run.takenAt, full: true)} · '
                '${railJobLabel(run.kind)} · '
                '${images.length - index}/${images.length}',
                textAlign: TextAlign.center,
                style: bvText(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ),
            MgmtOutlineButton(
              icon: Icons.chevron_right_rounded,
              label: 'Ảnh sau',
              color: index > 0 ? DashboardColors.brand : DashboardColors.dead,
              onTap: index > 0 ? () => show(index - 1) : null,
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Máy tính không kéo ngang bằng chuột sẵn, nên bật thêm để xem hết dải ảnh nhỏ.
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
            PointerDeviceKind.mouse,
            PointerDeviceKind.touch,
            PointerDeviceKind.trackpad,
          }),
          child: SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => InkWell(
                onTap: () => show(i),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 104,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: i == index
                          ? DashboardColors.brand
                          : DashboardColors.cardBorder,
                      width: i == index ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: SizedBox(
                            width: double.infinity,
                            child: RailImage(
                              api: widget.api,
                              mediaId: images[i].mediaAssetId,
                              cacheWidth: 220,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        railWhen(images[i].takenAt),
                        style: bvText(
                            fontSize: 10.5, color: DashboardColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Mở ảnh toàn cửa sổ: cuộn chuột để phóng to, kéo để dời, phím mũi tên để đổi ảnh.
Future<void> showRailImage(
  BuildContext context,
  RailApi api,
  List<RailRun> images,
  int index,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ZoomDialog(api: api, images: images, initial: index),
  );
}

class _ZoomDialog extends StatefulWidget {
  const _ZoomDialog({
    required this.api,
    required this.images,
    required this.initial,
  });

  final RailApi api;
  final List<RailRun> images;
  final int initial;

  @override
  State<_ZoomDialog> createState() => _ZoomDialogState();
}

class _ZoomDialogState extends State<_ZoomDialog> {
  final _zoom = TransformationController();
  late int _index = widget.initial;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _show(int next) {
    if (next < 0 || next >= widget.images.length) return;
    _zoom.value = Matrix4.identity();
    setState(() => _index = next);
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.images[_index];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _show(_index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _show(_index - 1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: const Color(0xFF0B1512),
          insetPadding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${run.boxCode ?? 'Hộp'} · '
                        '${railWhen(run.takenAt, full: true)}',
                        style: bvText(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ảnh trước',
                      color: Colors.white,
                      disabledColor: Colors.white24,
                      onPressed: _index < widget.images.length - 1
                          ? () => _show(_index + 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    IconButton(
                      tooltip: 'Ảnh sau',
                      color: Colors.white,
                      disabledColor: Colors.white24,
                      onPressed: _index > 0 ? () => _show(_index - 1) : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    IconButton(
                      tooltip: 'Vừa khung',
                      color: Colors.white,
                      onPressed: () => _zoom.value = Matrix4.identity(),
                      icon: const Icon(Icons.fit_screen_outlined),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      color: Colors.white,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  transformationController: _zoom,
                  maxScale: 8,
                  child: SizedBox.expand(
                    child: RailImage(
                      api: widget.api,
                      mediaId: run.mediaAssetId,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
