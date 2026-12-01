// 2026-11-30 01:05 (+07): màn "Khung ray camera" của Quản lý trại: chụp theo hộp,
// trạng thái (chỉ xem) và lịch sử chụp.
// 2026-12-01 10:23 (+07): đổi người điều khiển khung ray thành Quản trị viên trại.
// 2026-12-01 19:26 (+07): tên ô lấy theo chỗ hộp được vẽ, xếp giống sơ đồ Hiệu chuẩn.
import 'package:flutter/material.dart';

import '../../models/rail.dart';
import '../../services/rail_api.dart';
import '../../services/rail_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/rail/rail_image_viewer.dart';
import '../../widgets/rail/rail_ui.dart';
import '../../widgets/shared/mgmt_ui.dart';

enum RailPageTab { capture, status, history }

class RailCameraPage extends StatefulWidget {
  const RailCameraPage({
    super.key,
    required this.api,
    required this.areaId,
    required this.areaName,
    required this.canOperate,
    required this.onOpenBox,
    this.initialTab = RailPageTab.capture,
    this.onTabChanged,
  });

  final RailApi api;
  final String areaId;
  final String areaName;

  /// Chỉ Quản lý trại được yêu cầu chụp, tạm dừng và bật lại hộp.
  final bool canOperate;

  /// Mở thẻ camera của hộp.
  final ValueChanged<String> onOpenBox;
  final RailPageTab initialTab;
  final ValueChanged<RailPageTab>? onTabChanged;

  @override
  State<RailCameraPage> createState() => _RailCameraPageState();
}

class _RailCameraPageState extends State<RailCameraPage> {
  late final RailService _service =
      RailService(api: widget.api, areaId: widget.areaId);
  late RailPageTab _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _service.start();
    if (mounted && _tab == RailPageTab.history) await _service.loadHistory();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  void _openTab(RailPageTab tab) {
    setState(() => _tab = tab);
    widget.onTabChanged?.call(tab);
    if (tab == RailPageTab.history) _service.loadHistory();
  }

  Future<void> _refresh() async {
    await _service.refresh(forceImages: true);
    if (mounted && _tab == RailPageTab.history) await _service.loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final s = _service;
        final rail = s.rail;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(s, rail),
              const SizedBox(height: 14),
              if (!s.loadedOnce && s.error != null)
                RailBanner(
                    message: s.error!, tone: RailTone.bad, onRetry: _refresh)
              else if (!s.loadedOnce)
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (rail == null) ...[
                RailMessages(service: s),
                MgmtEmptyState(
                  icon: Icons.view_comfy_alt_outlined,
                  title: 'Khu này chưa có khung ray camera',
                  message: 'Quản trị hệ thống đăng ký khung ray cho '
                      '${widget.areaName} trên web.',
                ),
              ] else ...[
                _tabs(),
                const SizedBox(height: 12),
                RailMessages(service: s),
                switch (_tab) {
                  RailPageTab.capture => _CaptureTab(
                      service: s,
                      rail: rail,
                      canOperate: widget.canOperate,
                      onOpenBox: widget.onOpenBox,
                    ),
                  RailPageTab.status => _StatusTab(service: s, rail: rail),
                  RailPageTab.history => _HistoryTab(service: s),
                },
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _header(RailService s, RailStatus? rail) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: DashboardColors.lightMint,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: const Icon(Icons.view_comfy_alt_outlined,
              color: DashboardColors.brand),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Khung ray camera',
              style: bvText(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: DashboardColors.textPrimary,
              ),
            ),
            Text(
              widget.areaName,
              style: bvText(fontSize: 12.5, color: DashboardColors.textMuted),
            ),
          ],
        ),
        const SizedBox(width: 8),
        if (s.rails.length > 1)
          MgmtDropdown<String>(
            width: 220,
            leading: Icons.view_comfy_alt_outlined,
            valueLabel: rail == null ? 'Chọn khung' : 'Khung ${rail.code}',
            items: [for (final r in s.rails) (r.id, 'Khung ${r.code}')],
            onSelected: (id) async {
              await s.selectRail(id);
              if (mounted && _tab == RailPageTab.history) {
                await s.loadHistory();
              }
            },
          ),
        if (rail != null) ...[
          IntrinsicWidth(child: RailPill(rail.state)),
          IntrinsicWidth(
            child: RailPill((
              '${s.requestByBox.values.where((r) => r.isOpen).length} yêu cầu chụp',
              RailTone.busy,
            )),
          ),
        ],
        MgmtOutlineButton(
          icon: Icons.refresh_rounded,
          label: 'Làm mới',
          onTap: _refresh,
        ),
      ],
    );
  }

  Widget _tabs() {
    const labels = {
      RailPageTab.capture: 'Chụp theo hộp',
      RailPageTab.status: 'Trạng thái',
      RailPageTab.history: 'Lịch sử chụp',
    };
    return Wrap(
      spacing: 8,
      children: [
        for (final entry in labels.entries)
          if (entry.key == _tab)
            MgmtPrimaryButton(label: entry.value, onTap: () {}, height: 38)
          else
            MgmtOutlineButton(
                label: entry.value, onTap: () => _openTab(entry.key)),
      ],
    );
  }
}

// ── Chụp theo hộp ──────────────────────────────────────────────────────────

class _CaptureTab extends StatelessWidget {
  const _CaptureTab({
    required this.service,
    required this.rail,
    required this.canOperate,
    required this.onOpenBox,
  });

  final RailService service;
  final RailStatus rail;
  final bool canOperate;
  final ValueChanged<String> onOpenBox;

  @override
  Widget build(BuildContext context) {
    if (service.slots.isEmpty) {
      return const MgmtEmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'Chưa xếp hộp lên khung ray',
        message: 'Quản trị viên trại xếp hộp vào ô của khung ray trên web.',
      );
    }
    final latest = <String, RailRun>{};
    for (final run in service.images) {
      if (run.boxId != null) latest.putIfAbsent(run.boxId!, () => run);
    }
    final requests = service.requestByBox;
    final grid = railGrid(rail.tiers, rail.columns, service.slots);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canOperate && rail.captureWarning != null)
          RailBanner(message: rail.captureWarning!, tone: RailTone.warn),
        if (rail.schedulePaused)
          const RailBanner(
            message:
                'Lịch chụp của khung đang dừng. Quản trị viên trại chạy lại trên web.',
            tone: RailTone.warn,
          ),
        _RackLayout(
          columns: rail.columns,
          minCell: 210,
          rows: [
            for (var tier = 0; tier < grid.length; tier++)
              [
                for (var column = 0; column < grid[tier].length; column++)
                  grid[tier][column] == null
                      ? _EmptyCell(tier: tier, column: column)
                      : _boxCard(
                          context,
                          grid[tier][column]!,
                          railCellName(tier, column),
                          latest[grid[tier][column]!.boxId],
                          requests[grid[tier][column]!.boxId],
                        ),
              ],
          ],
        ),
      ],
    );
  }

  Widget _boxCard(
    BuildContext context,
    RailSlot slot,
    String cellName,
    RailRun? image,
    RailCapture? request,
  ) {
    final reason = captureBlockReason(slot, request);
    final sending = service.busyBoxId != null;
    final badge = !slot.enabled
        ? ('Đã tắt', RailTone.neutral)
        : !slot.stopValid
            ? ('Cần hiệu chuẩn', RailTone.warn)
            : request != null && request.isOpen
                ? request.info
                : slot.paused
                    ? ('Tạm dừng', RailTone.warn)
                    : null;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: mgmtCardDeco(radius: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: 'Mở camera của hộp ${slot.boxCode}',
            child: InkWell(
              onTap: () => onOpenBox(slot.boxId),
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Opacity(
                    opacity: slot.enabled ? 1 : 0.45,
                    child: RailImage(
                      api: service.api,
                      mediaId: image?.mediaAssetId,
                      cacheWidth: 640,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // 2026-11-30 01:08 (+07): nhãn dài thì xuống dòng, không che mã hộp.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Text(
                slot.boxCode,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bvText(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
              if (badge != null) IntrinsicWidth(child: RailPill(badge)),
            ],
          ),
          Text(
            image == null
                ? '$cellName · chưa có ảnh'
                : '$cellName · chụp ${railWhen(image.takenAt)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
          ),
          if (slot.paused)
            Text(
              'Lý do tạm dừng: ${slot.pauseReason ?? '—'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: bvText(fontSize: 11.5, color: const Color(0xFFB45309)),
            ),
          if (canOperate) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (request != null && request.canCancel)
                  MgmtOutlineButton(
                    label: 'Hủy yêu cầu',
                    color: DashboardColors.risk,
                    height: 34,
                    onTap:
                        sending ? null : () => service.cancelRequest(request),
                  )
                else
                  MgmtPrimaryButton(
                    label: 'Chụp qua khung ray',
                    height: 34,
                    onTap: reason != null || sending
                        ? null
                        : () => service.requestCapture(slot.boxId),
                  ),
                if (slot.paused)
                  MgmtOutlineButton(
                    label: 'Bật lại',
                    height: 34,
                    onTap: sending
                        ? null
                        : () => service.setPaused(slot.boxId, paused: false),
                  )
                else
                  MgmtOutlineButton(
                    label: 'Tạm dừng',
                    height: 34,
                    color: slot.enabled
                        ? DashboardColors.brand
                        : DashboardColors.dead,
                    onTap: sending || !slot.enabled
                        ? null
                        : () async {
                            final text =
                                await askPauseReason(context, slot.boxCode);
                            if (text != null) {
                              await service.setPaused(slot.boxId,
                                  paused: true, reason: text);
                            }
                          },
                  ),
              ],
            ),
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  reason,
                  style:
                      bvText(fontSize: 11.5, color: DashboardColors.textMuted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Mặt trước giá: mỗi tầng một hàng; hẹp quá thì cuộn ngang.
class _RackLayout extends StatelessWidget {
  const _RackLayout({
    required this.columns,
    required this.minCell,
    required this.rows,
  });

  final int columns;
  final double minCell;
  final List<List<Widget>> rows;

  @override
  Widget build(BuildContext context) {
    const gap = 12.0;
    return LayoutBuilder(
      builder: (context, size) {
        final needed = columns * minCell + (columns - 1) * gap;
        // Ít cột thì không kéo ô quá to trên màn hình rộng.
        final widest = columns * 380.0 + (columns - 1) * gap;
        final width = size.maxWidth < needed
            ? needed
            : (size.maxWidth > widest ? widest : size.maxWidth);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: gap),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < row.length; i++) ...[
                          if (i > 0) const SizedBox(width: gap),
                          Expanded(child: row[i]),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EmptyCell extends StatelessWidget {
  const _EmptyCell({required this.tier, required this.column});

  final int tier;
  final int column;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Text(
        '${railCellName(tier, column)}\nÔ trống',
        textAlign: TextAlign.center,
        style: bvText(fontSize: 12, color: DashboardColors.textMuted),
      ),
    );
  }
}

// ── Trạng thái (chỉ xem) ───────────────────────────────────────────────────

class _StatusTab extends StatelessWidget {
  const _StatusTab({required this.service, required this.rail});

  final RailService service;
  final RailStatus rail;

  @override
  Widget build(BuildContext context) {
    final open = service.requestByBox.values.where((r) => r.isOpen).toList();
    final current =
        service.slots.where((s) => s.boxId == rail.currentBoxId).firstOrNull;

    final cards = [
      MgmtKpiCard(
        icon: Icons.home_outlined,
        label: 'Về gốc',
        value: rail.homed ? 'Rồi' : 'Chưa',
        color: rail.homed ? DashboardColors.healthy : kMgmtAmber,
      ),
      MgmtKpiCard(
        icon: Icons.error_outline,
        label: 'Lỗi',
        value: rail.error ? 'Có' : 'Không',
        color: rail.error ? DashboardColors.risk : DashboardColors.healthy,
      ),
      MgmtKpiCard(
        icon: Icons.event_repeat_outlined,
        label: 'Lịch chụp',
        value: rail.schedulePaused ? 'Tạm dừng' : 'Hoạt động',
        color: rail.schedulePaused ? kMgmtAmber : DashboardColors.healthy,
      ),
      MgmtKpiCard(
        icon: Icons.photo_camera_outlined,
        label: 'Yêu cầu chờ',
        value: '${rail.waiting}',
        color: kMgmtBlue,
      ),
    ];

    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: bvText(
                        fontSize: 12.5, color: DashboardColors.textMuted)),
              ),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: bvText(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
    String mm(double? v) => v == null ? '—' : '${v.toStringAsFixed(0)} mm';

    final job = RailCard(
      title: 'Việc đang chạy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line(
              'Việc',
              rail.currentKind == null
                  ? 'Khung ray đang rảnh'
                  : railJobLabel(rail.currentKind)),
          line('Hộp', current?.boxCode ?? '—'),
          line(
              'Bước',
              rail.currentPhase == null
                  ? '—'
                  : railPhaseInfo(rail.currentPhase!).$1),
          line('Vị trí ngang', mm(rail.positionX)),
          line('Vị trí đứng', mm(rail.positionZ)),
          line('Kết nối', rail.online ? 'Đang kết nối' : 'Mất kết nối'),
          line('Liên lạc gần nhất', railWhen(rail.lastSeenAt, full: true)),
          line('Về gốc gần nhất', railWhen(rail.lastHomedAt, full: true)),
          if (open.isNotEmpty) ...[
            const Divider(height: 20),
            for (final request in open)
              line(
                service.slots
                        .where((s) => s.boxId == request.boxId)
                        .firstOrNull
                        ?.boxCode ??
                    'Hộp',
                request.info.$1,
              ),
          ],
          const SizedBox(height: 8),
          Text(
            'Điều khiển khung ray do Quản trị viên trại thực hiện trên web.',
            style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
          ),
        ],
      ),
    );

    final grid = railGrid(rail.tiers, rail.columns, service.slots);
    final rack = RailCard(
      title: 'Vị trí đang xử lý',
      child: _RackLayout(
        columns: rail.columns,
        minCell: 92,
        rows: [
          for (var tier = 0; tier < grid.length; tier++)
            [
              for (var column = 0; column < grid[tier].length; column++)
                grid[tier][column] == null
                    ? _EmptyCell(tier: tier, column: column)
                    : _statusCell(grid[tier][column]!),
            ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rail.gap)
          const RailBanner(
            message:
                'Khung ray có lượt chụp bị hụt ảnh. Xem ở thẻ Lịch sử chụp.',
            tone: RailTone.warn,
          ),
        LayoutBuilder(
          builder: (context, size) {
            final perRow = size.maxWidth >= 1000 ? 4 : 2;
            final width = (size.maxWidth - (perRow - 1) * 12) / perRow;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards) SizedBox(width: width, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, size) => size.maxWidth < 860
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [rack, const SizedBox(height: 12), job],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: rack),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: job),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _statusCell(RailSlot slot) {
    final request = service.requestByBox[slot.boxId];
    final running = slot.boxId == rail.currentBoxId;
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: running ? DashboardColors.mint : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: running ? DashboardColors.brand : DashboardColors.cardBorder,
          width: running ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            slot.boxCode,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bvText(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          if (running)
            const IntrinsicWidth(child: RailPill(('Đang chạy', RailTone.busy)))
          else if (request != null && request.isOpen)
            IntrinsicWidth(child: RailPill(request.info))
          else if (!slot.enabled)
            Text('Đã tắt',
                style: bvText(fontSize: 11.5, color: DashboardColors.textMuted))
          else if (slot.paused)
            Text('Tạm dừng',
                style: bvText(fontSize: 11.5, color: const Color(0xFFB45309))),
        ],
      ),
    );
  }
}

// ── Lịch sử chụp ───────────────────────────────────────────────────────────

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.service});

  final RailService service;

  @override
  Widget build(BuildContext context) {
    final s = service;
    void apply(VoidCallback change) {
      change();
      s.loadHistory();
    }

    final boxes = [
      ('', 'Tất cả hộp'),
      for (final slot in s.slots) (slot.boxId, slot.boxCode),
    ];
    final results = [
      ('', 'Tất cả kết quả'),
      for (final entry in railPhases.entries) (entry.key, entry.value.$1),
    ];
    String labelOf(List<(String, String)> items, String? value) => items
        .firstWhere((e) => e.$1 == (value ?? ''), orElse: () => items.first)
        .$2;
    final pictures = runsWithImage(s.history);

    return RailCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MgmtDropdown<String>(
                width: 180,
                valueLabel: labelOf(boxes, s.historyBoxId),
                items: boxes,
                onSelected: (v) =>
                    apply(() => s.historyBoxId = v.isEmpty ? null : v),
              ),
              MgmtDropdown<String>(
                width: 200,
                valueLabel: labelOf(results, s.historyPhase),
                items: results,
                onSelected: (v) =>
                    apply(() => s.historyPhase = v.isEmpty ? null : v),
              ),
              RailDateButton(
                label: 'Từ ngày',
                value: s.historyFrom,
                last: s.historyTo,
                onChanged: (d) => apply(() => s.historyFrom = d),
              ),
              RailDateButton(
                label: 'Đến ngày',
                value: s.historyTo,
                first: s.historyFrom,
                onChanged: (d) => apply(() => s.historyTo = d),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (s.historyError != null)
            RailBanner(
                message: s.historyError!,
                tone: RailTone.bad,
                onRetry: s.loadHistory),
          if (s.historyLoading) const LinearProgressIndicator(minHeight: 2),
          if (s.history.isEmpty && !s.historyLoading && s.historyError == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Text(
                'Không có lượt chụp nào khớp bộ lọc.',
                textAlign: TextAlign.center,
                style: bvText(fontSize: 13, color: DashboardColors.textMuted),
              ),
            )
          else if (s.history.isNotEmpty)
            LayoutBuilder(
              builder: (context, size) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: size.maxWidth),
                  child: _table(context, s.history, pictures),
                ),
              ),
            ),
          if (s.history.length >= 100)
            Text(
              'Đang hiện 100 lượt mới nhất. Lọc theo ngày để xem lượt cũ hơn.',
              style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
            ),
        ],
      ),
    );
  }

  Widget _table(
      BuildContext context, List<RailRun> runs, List<RailRun> pictures) {
    DataCell cell(String text) => DataCell(Text(text,
        style: bvText(fontSize: 12.5, color: DashboardColors.textPrimary)));
    return DataTable(
      columnSpacing: 22,
      headingTextStyle: bvText(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: DashboardColors.textMuted,
      ),
      columns: const [
        DataColumn(label: Text('Hộp')),
        DataColumn(label: Text('Loại')),
        DataColumn(label: Text('Kết quả')),
        DataColumn(label: Text('Số lần thử lại')),
        DataColumn(label: Text('Bắt đầu')),
        DataColumn(label: Text('Kết thúc')),
        DataColumn(label: Text('Lý do')),
        DataColumn(label: Text('Ảnh')),
      ],
      rows: [
        for (final run in runs)
          DataRow(cells: [
            cell(run.boxCode ?? '—'),
            cell(railJobLabel(run.kind)),
            DataCell(IntrinsicWidth(child: RailPill(railPhaseInfo(run.phase)))),
            cell('${run.attempts}'),
            cell(railWhen(run.startedAt, full: true)),
            cell(railWhen(run.finishedAt, full: true)),
            DataCell(ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Tooltip(
                message: run.reason ?? '',
                child: Text(
                  run.reason ?? '—',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      bvText(fontSize: 12, color: DashboardColors.textPrimary),
                ),
              ),
            )),
            DataCell(run.mediaAssetId == null
                ? Text('—', style: bvText(color: DashboardColors.textMuted))
                : TextButton(
                    onPressed: () => showRailImage(
                        context, service.api, pictures, pictures.indexOf(run)),
                    child: const Text('Xem'),
                  )),
          ]),
      ],
    );
  }
}
