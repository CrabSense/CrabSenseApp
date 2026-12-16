import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_inspection_models.dart';

class RejectedCrabInspectionScreen extends StatefulWidget {
  const RejectedCrabInspectionScreen({this.lotId, this.lotCode, super.key});

  final String? lotId;
  final String? lotCode;

  @override
  State<RejectedCrabInspectionScreen> createState() =>
      _RejectedCrabInspectionScreenState();
}

class _RejectedCrabInspectionScreenState
    extends State<RejectedCrabInspectionScreen> {
  late Future<(String, CrabLotInspectionReport)> _report;

  @override
  void initState() {
    super.initState();
    _report = _load();
  }

  Future<(String, CrabLotInspectionReport)> _load() async {
    final response = await sl<ApiClient>().get<dynamic>(
      '/crab-lots/inspection-rejections',
      queryParameters: {
        if (widget.lotId != null) 'lotId': widget.lotId,
        if (widget.lotCode != null) 'lotCode': widget.lotCode,
      },
    );
    final envelope = response.data;
    if (envelope is! Map<String, dynamic> || envelope['success'] != true) {
      throw const FormatException('Invalid response');
    }
    final data = envelope['data'] as Map<String, dynamic>;
    return (
      data['lotCode'] as String,
      CrabLotInspectionReport.fromJson(data['report'] as Map<String, dynamic>),
    );
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  Widget _metric(String label, int value) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: CrabSenseColors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CrabSenseColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: CrabSenseColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$value con',
            style: const TextStyle(
              color: CrabSenseColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: CrabSenseColors.background,
    appBar: AppBar(
      title: const Text(
        'Báo cáo kiểm tra bị từ chối',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      ),
      backgroundColor: CrabSenseColors.headerBg,
      foregroundColor: Colors.white,
      iconTheme: const IconThemeData(color: Colors.white),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    body: FutureBuilder<(String, CrabLotInspectionReport)>(
      future: _report,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: CrabSenseColors.primary),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_outlined,
                    size: 44,
                    color: CrabSenseColors.textSecondary,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Không tải được báo cáo kiểm tra.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: CrabSenseColors.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => setState(() => _report = _load()),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          );
        }

        final (code, report) = snapshot.data!;
        final reviewed = report.reviewedAt;
        final isGood = report.result == CrabLotInspectionResult.good;
        final resultColor = isGood
            ? CrabSenseColors.primary
            : CrabSenseColors.danger;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: CrabSenseColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: CrabSenseColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          code,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: CrabSenseColors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CrabSenseColors.dangerLight,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cancel_rounded,
                              size: 15,
                              color: CrabSenseColors.danger,
                            ),
                            SizedBox(width: 5),
                            Text(
                              'Bị từ chối',
                              style: TextStyle(
                                color: CrabSenseColors.danger,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 17,
                        color: CrabSenseColors.textSecondary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          reviewed == null
                              ? 'Quản lý đã từ chối báo cáo.'
                              : 'Từ chối lúc ${_formatDate(reviewed)}',
                          style: const TextStyle(
                            color: CrabSenseColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: CrabSenseColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: CrabSenseColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Kết quả đã gửi',
                    style: TextStyle(
                      color: CrabSenseColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _metric('Tổng số cua', report.actualQuantity),
                      const SizedBox(width: 8),
                      _metric('Cua chết', report.actualDeadOnArrival),
                      const SizedBox(width: 8),
                      _metric('Cua sống', report.actualLiveQuantity),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: resultColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Kết quả: ${isGood ? 'Đạt' : 'Không đạt'}',
                      style: TextStyle(
                        color: resultColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (report.conditionNotes?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'Ghi chú tình trạng',
                      style: TextStyle(
                        color: CrabSenseColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      report.conditionNotes!,
                      style: const TextStyle(color: CrabSenseColors.textPrimary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: CrabSenseColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: CrabSenseColors.danger.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 19,
                        color: CrabSenseColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Phản hồi của quản lý',
                        style: TextStyle(
                          color: CrabSenseColors.danger,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    report.reviewNotes?.trim().isNotEmpty == true
                        ? report.reviewNotes!
                        : 'Quản lý chưa thêm ghi chú.',
                    style: const TextStyle(
                      color: CrabSenseColors.textPrimary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: CrabSenseColors.dangerLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: CrabSenseColors.danger,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Quản lý sẽ thực hiện kiểm tra trực tiếp.',
                            style: TextStyle(
                              color: CrabSenseColors.textPrimary,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
