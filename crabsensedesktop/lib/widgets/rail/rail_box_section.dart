// 2026-11-30 01:05 (+07): "Ảnh chụp qua khung ray" trong thẻ camera của hộp:
// ảnh theo thời gian, trạng thái yêu cầu, chụp ngay và hủy khi còn chờ.
// 2026-12-01 19:26 (+07): tên ô lấy theo chỗ hộp được vẽ, xếp giống sơ đồ Hiệu chuẩn.
import 'package:flutter/material.dart';

import '../../models/rail.dart';
import '../../services/rail_api.dart';
import '../../services/rail_service.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';
import 'rail_image_viewer.dart';
import 'rail_ui.dart';

class RailBoxSection extends StatefulWidget {
  const RailBoxSection({
    super.key,
    required this.api,
    required this.areaId,
    required this.boxId,
    required this.canOperate,
  });

  final RailApi api;
  final String areaId;
  final String boxId;

  /// Chỉ Quản lý trại được yêu cầu và hủy chụp.
  final bool canOperate;

  @override
  State<RailBoxSection> createState() => _RailBoxSectionState();
}

class _RailBoxSectionState extends State<RailBoxSection> {
  late RailService _service = _create();

  RailService _create() => RailService(
        api: widget.api,
        areaId: widget.areaId,
        boxId: widget.boxId,
      )..start();

  @override
  void didUpdateWidget(RailBoxSection old) {
    super.didUpdateWidget(old);
    if (old.boxId != widget.boxId ||
        old.areaId != widget.areaId ||
        old.api.token != widget.api.token) {
      _service.dispose();
      _service = _create();
    }
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final s = _service;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ảnh chụp qua khung ray',
                    style: bvText(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: DashboardColors.textPrimary,
                    ),
                  ),
                ),
                MgmtOutlineButton(
                  icon: Icons.refresh_rounded,
                  label: 'Làm mới',
                  onTap: () => s.refresh(forceImages: true),
                  height: 34,
                ),
              ],
            ),
            const SizedBox(height: 10),
            _body(s),
          ],
        );
      },
    );
  }

  Widget _body(RailService s) {
    if (!s.loadedOnce) {
      if (s.error != null) {
        return RailBanner(
          message: s.error!,
          tone: RailTone.bad,
          onRetry: () => s.refresh(forceImages: true),
        );
      }
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final rail = s.rail;
    final slot = s.boxSlot;
    if (rail == null || slot == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RailMessages(service: s),
          const MgmtEmptyState(
            icon: Icons.view_comfy_alt_outlined,
            title: 'Hộp chưa nằm trên khung ray',
            message: 'Quản trị viên trại xếp hộp vào ô của khung ray trên web.',
          ),
        ],
      );
    }

    final viewer = RailCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              RailDateButton(
                label: 'Từ ngày',
                value: s.imageFrom,
                last: s.imageTo,
                onChanged: (d) => s.setImageRange(d, s.imageTo),
              ),
              RailDateButton(
                label: 'Đến ngày',
                value: s.imageTo,
                first: s.imageFrom,
                onChanged: (d) => s.setImageRange(s.imageFrom, d),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (s.loading && s.images.isEmpty)
            const Padding(
              padding: EdgeInsets.all(36),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            RailImageViewer(
              api: widget.api,
              images: s.images,
              emptyText: s.imageFrom == null && s.imageTo == null
                  ? 'Hộp chưa có ảnh chụp qua khung ray.'
                  : 'Không có ảnh trong khoảng ngày này.',
            ),
        ],
      ),
    );
    final info = _info(s, rail, slot);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RailMessages(service: s),
        LayoutBuilder(
          builder: (context, size) => size.maxWidth < 860
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [info, const SizedBox(height: 12), viewer],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: viewer),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: info),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _info(RailService s, RailStatus rail, RailSlot slot) {
    final request = s.requestByBox[slot.boxId];
    final reason = captureBlockReason(slot, request);
    final sending = s.busyBoxId != null;

    Widget line(String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: bvText(
                        fontSize: 12.5, color: DashboardColors.textMuted)),
              ),
              Flexible(child: value),
            ],
          ),
        );
    Widget text(String value) => Text(
          value,
          textAlign: TextAlign.right,
          style: bvText(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: DashboardColors.textPrimary,
          ),
        );

    return RailCard(
      title: 'Khung ray ${rail.code}',
      trailing: RailPill(rail.state),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line(
              'Vị trí trên giá',
              text(railSlotCellName(rail.tiers, rail.columns, s.slots, slot))),
          line(
            'Chụp theo lịch',
            text(!slot.enabled
                ? 'Đã tắt'
                : slot.paused
                    ? 'Tạm dừng: ${slot.pauseReason ?? ''}'
                    : rail.schedulePaused
                        ? 'Lịch của khung đang dừng'
                        : 'Đang bật'),
          ),
          line(
            'Ảnh gần nhất',
            text(s.images.isEmpty
                ? 'Chưa có'
                : railWhen(s.images.first.takenAt, full: true)),
          ),
          line(
            'Yêu cầu chụp',
            request == null
                ? text('Chưa gửi')
                : Align(
                    alignment: Alignment.centerRight,
                    child: IntrinsicWidth(child: RailPill(request.info)),
                  ),
          ),
          if (request?.status == 'waiting')
            Text(
              'Hết hạn lúc ${railWhen(request!.expiresAt, full: true)} nếu khung chưa chạy tới.',
              style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
            ),
          if (widget.canOperate) ...[
            const SizedBox(height: 12),
            if (rail.captureWarning != null)
              RailBanner(message: rail.captureWarning!, tone: RailTone.warn),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                MgmtPrimaryButton(
                  icon: Icons.photo_camera_outlined,
                  label: 'Chụp qua khung ray',
                  onTap: reason != null || sending
                      ? null
                      : () => s.requestCapture(slot.boxId),
                ),
                if (request != null && request.canCancel)
                  MgmtOutlineButton(
                    icon: Icons.close_rounded,
                    label: 'Hủy yêu cầu',
                    color: DashboardColors.risk,
                    height: 42,
                    onTap: sending ? null : () => s.cancelRequest(request),
                  ),
              ],
            ),
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  reason,
                  style: bvText(fontSize: 12, color: DashboardColors.textMuted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
