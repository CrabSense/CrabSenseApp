import 'package:flutter/material.dart';
import '../shared/mgmt_ui.dart';
import '../../models/crab_lot_inspection_models.dart';
import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import '../crab/crab_auth_image.dart';

class CrabLotDetailHistory {
  const CrabLotDetailHistory({required this.lot, required this.imageUrls,
    this.token = '', this.inspectionDetails, this.onOpenImage, this.onAddPhotos});
  final FarmingBatchRecord lot;
  final List<String> imageUrls;
  final String token;
  final CrabLotInspectionDetails? inspectionDetails;
  final ValueChanged<String>? onOpenImage;
  final VoidCallback? onAddPhotos;
  Widget gallery() => _gallery();
  Widget timeline() => _timeline();
  Widget _gallery() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _imageGroup(
          title: 'Hình ảnh lô nhập',
          urls: imageUrls.where((url) => url.trim().isNotEmpty).toList(),
          onAdd: onAddPhotos,
          emptyMessage: 'Chưa có ảnh lô nhập.',
        ),
      ],
    );
  }

  Widget _imageGroup({
    required String title,
    required List<String> urls,
    required String emptyMessage,
    VoidCallback? onAdd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: bvText(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ),
            if (urls.isNotEmpty)
              Text(
                '${urls.length} ảnh',
                style: bvText(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DashboardColors.textMuted,
                ),
              ),
            if (onAdd != null)
              TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Chỉnh sửa thông tin'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (urls.isEmpty)
          Container(
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DashboardColors.lightMint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DashboardColors.cardBorder),
            ),
            child: Text(
              emptyMessage,
              style: bvText(fontSize: 12.5, color: DashboardColors.textMuted),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < urls.length; i++)
                    _imageTile(urls[i], tileWidth, i),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _imageTile(String url, double width, int displayIndex) {
    final originalIndex = lot.imageUrls.indexOf(url);
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: () => onOpenImage?.call(url),
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 116,
                width: double.infinity,
                child: originalIndex >= 0
                    ? _lotThumb(url, originalIndex)
                    : CrabAuthImage(
                        crabId: '',
                        index: displayIndex,
                        token: token,
                        fallbackUrl: url,
                        fit: BoxFit.cover,
                        error: _imgFallback(),
                      ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Ảnh ${displayIndex + 1}',
              style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lotThumb(String url, int index) {
    final useLotProxy = lot.imageUrls.isNotEmpty;
    return CrabAuthImage(
      crabId: '',
      index: index,
      token: token,
      fallbackUrl: url,
      proxyUrl: useLotProxy ? CrabAuthImage.lotProxyUrl(lot.id, index) : null,
      fit: BoxFit.cover,
      error: _imgFallback(),
    );
  }

  Widget _imgFallback() {
    return const ColoredBox(
      color: DashboardColors.mint,
      child: Center(
        child: Icon(Icons.image_outlined, color: DashboardColors.brand),
      ),
    );
  }

  Widget _timeline() {
    final events = _events();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tiến trình xử lý',
          style: bvText(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: DashboardColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < events.length; i++)
          _tlRow(events[i], last: i == events.length - 1),
      ],
    );
  }

  List<({String time, String title, bool done, bool rejected})> _events() {
    const unavailable = '—';
    final status = lot.workflowStatus;
    final assignment = inspectionDetails?.assignment;
    final report = inspectionDetails?.latestReport;
    final isManagerDirectInspection =
        assignment?.inspectionMode == 'SelfInspection';
    final historicalStaffReports = <CrabLotInspectionReport>[];
    if (isManagerDirectInspection) {
      historicalStaffReports.addAll(
        (inspectionDetails?.reports ?? const <CrabLotInspectionReport>[]).where(
            (item) => item.inspectorUserId != assignment!.inspectorUserId),
      );
      historicalStaffReports.sort(
        (a, b) => a.revisionNumber.compareTo(b.revisionNumber),
      );
    }
    final hasHistoricalStaffInspection = historicalStaffReports.isNotEmpty;
    final staffReportRejected =
        report?.status == 'ChangesRequested' && !isManagerDirectInspection;

    final list = <({String time, String title, bool done, bool rejected})>[
      (
        time: _importStamp(lot.startDate),
        title: 'Nhập kho',
        done: true,
        rejected: false,
      ),
    ];

    if (assignment != null &&
        (!isManagerDirectInspection || hasHistoricalStaffInspection)) {
      list.add((
        time: _importStamp(isManagerDirectInspection
            ? assignment.createdAt
            : assignment.assignedAt),
        title: 'Đã phân công nhân viên kiểm tra',
        done: true,
        rejected: false,
      ));
    }

    for (final historicalReport in historicalStaffReports) {
      list.add((
        time: _importStamp(historicalReport.submittedAt),
        title: historicalReport.revisionNumber == 1
            ? 'Nhân viên đã gửi báo cáo kiểm tra'
            : 'Nhân viên đã gửi lại báo cáo kiểm tra lần ${historicalReport.revisionNumber}',
        done: true,
        rejected: false,
      ));
      if (historicalReport.status == 'ChangesRequested') {
        list.add((
          time: historicalReport.reviewedAt == null
              ? unavailable
              : _importStamp(historicalReport.reviewedAt!),
          title: 'Quản lý đã từ chối báo cáo kiểm tra của nhân viên',
          done: false,
          rejected: true,
        ));
      }
    }

    void addCompletedInspectionEvent() {
      if (isManagerDirectInspection) {
        list.add((
          time: _importStamp(report?.inspectedAt ?? assignment!.assignedAt),
          title: 'Quản lý đã kiểm tra trực tiếp',
          done: true,
          rejected: false,
        ));
        return;
      }

      if (staffReportRejected) {
        list.add((
          time: report?.reviewedAt == null
              ? unavailable
              : _importStamp(report!.reviewedAt!),
          title: 'Quản lý đã kiểm tra trực tiếp',
          done: true,
          rejected: false,
        ));
        return;
      }

      list.add((
        time: report?.reviewedAt == null
            ? unavailable
            : _importStamp(report!.reviewedAt!),
        title: 'Đã kiểm tra và phê duyệt chất lượng',
        done: true,
        rejected: false,
      ));
    }

    // Scoped display information cannot establish full-lot milestones.
    if (lot.isPartialScope) {
      list.add((
        time: unavailable,
        title:
            'Trạng thái trong phạm vi được xem: ${lot.displayWorkflowStatus.label}',
        done: false,
        rejected: false,
      ));
    } else {
      switch (status) {
        case CrabLotWorkflowStatus.pending:
          if (staffReportRejected) {
            list.add((
              time: report?.submittedAt == null
                  ? unavailable
                  : _importStamp(report!.submittedAt),
              title: 'Nhân viên đã gửi báo cáo kiểm tra',
              done: true,
              rejected: false,
            ));
            list.add((
              time: report?.reviewedAt == null
                  ? unavailable
                  : _importStamp(report!.reviewedAt!),
              title: 'Quản lý đã từ chối báo cáo kiểm tra của nhân viên',
              done: false,
              rejected: true,
            ));
            list.add((
              time: unavailable,
              title: 'Chờ quản lý kiểm tra trực tiếp',
              done: false,
              rejected: false,
            ));
          } else {
            list.add((
              time: unavailable,
              title: 'Chờ kiểm tra và phê duyệt chất lượng',
              done: false,
              rejected: false,
            ));
          }
          break;

        case CrabLotWorkflowStatus.allocating:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đang trong giai đoạn phân hộp',
            done: false,
            rejected: false,
          ));
          if (lot.stockedAt != null) {
            list.add((
              time: _importStamp(lot.stockedAt!),
              title: 'Đã bắt đầu phân hộp',
              done: true,
              rejected: false,
            ));
          }
          break;

        case CrabLotWorkflowStatus.pendingApproval:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đã gửi báo cáo phân hộp',
            done: true,
            rejected: false,
          ));
          list.add((
            time: unavailable,
            title: 'Chờ phê duyệt báo cáo',
            done: false,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.completed:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Hoàn tất phân hộp',
            done: true,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.cancelled:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đã hủy lô',
            done: true,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.inspecting:
        case CrabLotWorkflowStatus.unknown:
          list.add((
            time: unavailable,
            title: 'Không xác định trạng thái xử lý',
            done: false,
            rejected: false,
          ));
          break;
      }
    }

    // Farming lifecycle is independent of stocking completion.
    if (lot.isClosed) {
      list.add((
        time: lot.closedAt == null ? unavailable : _importStamp(lot.closedAt!),
        title: 'Đã kết thúc vòng đời nuôi',
        done: true,
        rejected: false,
      ));
    }

    return list;
  }

  Widget _tlRow(({String time, String title, bool done, bool rejected}) e,
      {required bool last}) {
    final color = e.rejected
        ? DashboardColors.danger
        : e.done
            ? DashboardColors.brandGreen
            : kLotSlate;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 22,
          child: Column(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: e.done || e.rejected ? color : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.6),
                ),
                child: e.rejected
                    ? const Icon(Icons.close, size: 11, color: Colors.white)
                    : e.done
                        ? const Icon(Icons.check, size: 11, color: Colors.white)
                        : null,
              ),
              if (!last)
                Container(
                  width: 2,
                  height: 28,
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  color: DashboardColors.mint,
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.time,
                  style:
                      bvText(fontSize: 11.5, color: DashboardColors.textMuted),
                ),
                Text(
                  e.title,
                  style: bvText(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _importStamp(DateTime d) {
    final local = d.isUtc ? d.toLocal() : d;
    if (local.hour == 0 && local.minute == 0) return formatDate(local);
    return fmtDateTimeVn(local);
  }

}
