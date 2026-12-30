import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../utils/harvest_time.dart';
import 'harvest_feedback.dart';

class InboundTransactionDetail extends StatefulWidget {
  const InboundTransactionDetail({
    super.key,
    required this.id,
    required this.areaId,
  });
  final String id;
  final String areaId;

  @override
  State<InboundTransactionDetail> createState() =>
      _InboundTransactionDetailState();
}

class _InboundTransactionDetailState extends State<InboundTransactionDetail> {
  late var _detail = _load();

  @override
  void didUpdateWidget(covariant InboundTransactionDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.areaId != widget.areaId) {
      _detail = _load();
    }
  }

  Object? _value(Map row, String key) =>
      row[key] ?? row['${key[0].toUpperCase()}${key.substring(1)}'];

  String _text(Map row, String key) =>
      _value(row, key)?.toString().trim() ?? '';

  Future<Map> _loadRow(String path) async {
    final result = await sl<ApiClient>().get<dynamic>(path);
    final body = result.data;
    final row = body is Map && _value(body, 'success') != false
        ? _value(body, 'data')
        : null;
    if (row is! Map)
      throw StateError('Máy chủ trả về dữ liệu phiếu không hợp lệ.');
    return row;
  }

  Future<({Map row, Map? voucher, String? error})> _load() async {
    final id = widget.id;
    final area = widget.areaId;
    final row = await _loadRow('/frozen-storage-transactions/$id');
    if (_text(row, 'id') != id ||
        _text(row, 'farmingAreaId') != area ||
        _text(row, 'type').toLowerCase() != 'inbound') {
      throw StateError('Không tìm thấy phiếu nhập trong khu nuôi.');
    }
    final voucherId = _text(row, 'harvestVoucherId');
    if (voucherId.isEmpty) return (row: row, voucher: null, error: null);
    try {
      final voucher = await _loadRow('/harvest-vouchers/$voucherId');
      if (_text(voucher, 'id') != voucherId ||
          _text(voucher, 'farmingAreaId') != area ||
          _value(voucher, 'lines') is! List) {
        throw StateError(
          'Không tìm thấy chi tiết cua của phiếu thu hoạch trong khu nuôi.',
        );
      }
      return (row: row, voucher: voucher, error: null);
    } on Exception catch (error) {
      return (row: row, voucher: null, error: harvestErrorMessage(error));
    } on StateError catch (error) {
      return (row: row, voucher: null, error: error.message);
    }
  }

  void _retry() => setState(() => _detail = _load());

  String _quantityWeight(Map row, String quantityKey, String weightKey) => [
    if (_text(row, quantityKey).isNotEmpty) '${_text(row, quantityKey)} cua',
    if (_text(row, weightKey).isNotEmpty) '${_text(row, weightKey)} kg',
  ].join(' · ');

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text('$label: $value'),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final detail = snapshot.data;
        if (detail == null) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              HarvestFeedback(
                title: 'Không thể mở phiếu nhập',
                message: harvestErrorMessage(
                  snapshot.error ?? StateError('Không tải được phiếu nhập.'),
                ),
              ),
              TextButton(onPressed: _retry, child: const Text('Thử lại')),
            ],
          );
        }
        final row = detail.row;
        final status = switch (_text(row, 'status').toLowerCase()) {
          'pendingapproval' => 'Chờ duyệt',
          'completed' => 'Đã nhập kho',
          'rejected' => 'Bị từ chối',
          'cancelled' => 'Đã hủy',
          _ => 'Đang xử lý',
        };
        final requested = _quantityWeight(
          row,
          'requestedQuantity',
          'requestedWeightKg',
        );
        final actual = _quantityWeight(row, 'actualQuantity', 'actualWeightKg');
        final createdAt = harvestTimeLabel(_value(row, 'createdAt'));
        final deadline = harvestTimeLabel(_value(row, 'inboundDeadlineUtc'));
        final voucher = detail.voucher;
        final voucherCode = voucher == null
            ? ''
            : _text(voucher, 'voucherCode');
        final crabs = voucher == null
            ? <Map>[]
            : (_value(voucher, 'lines') as List)
                  .whereType<Map>()
                  .where((line) => _text(line, 'crabCode').isNotEmpty)
                  .toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Phiếu nhập', style: theme.textTheme.labelLarge),
                    Text(
                      _text(row, 'transactionCode'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Chip(
                      label: Text(status),
                      backgroundColor: theme.colorScheme.secondaryContainer,
                    ),
                    if (voucherCode.isNotEmpty)
                      _field('Phiếu thu hoạch', voucherCode),
                    if (requested.isNotEmpty) _field('Đề nghị nhập', requested),
                    if (actual.isNotEmpty) _field('Thực nhập', actual),
                    if (_text(row, 'softshellStorageLocation').isNotEmpty)
                      _field('Vị trí cua lột', _text(row, 'softshellStorageLocation')),
                    if (_text(row, 'hardshellStorageLocation').isNotEmpty)
                      _field('Vị trí cua thịt', _text(row, 'hardshellStorageLocation')),
                    if (_text(row, 'softshellStorageLocation').isEmpty &&
                        _text(row, 'hardshellStorageLocation').isEmpty &&
                        _text(row, 'storageLocation').isNotEmpty)
                      _field('Vị trí lưu kho', _text(row, 'storageLocation')),
                    if (createdAt.isNotEmpty) _field('Ngày gửi', createdAt),
                    if (deadline.isNotEmpty)
                      _field('Hạn nhập kho', '$deadline'
                          '${_value(row, "inboundSubmittedLate") == true ? " · Quá hạn" : ""}'),
                    if (_text(row, 'rejectionReason').isNotEmpty)
                      _field('Lý do từ chối', _text(row, 'rejectionReason')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Danh sách cua', style: theme.textTheme.titleMedium),
                    if (detail.error case final error?) ...[
                      const SizedBox(height: 8),
                      HarvestFeedback(
                        title: 'Không tải được danh sách cua',
                        message: error,
                      ),
                      TextButton(
                        onPressed: _retry,
                        child: const Text('Thử lại'),
                      ),
                    ] else if (crabs.isEmpty)
                      _field('Mã cua', '')
                    else
                      for (final crab in crabs)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(_text(crab, 'crabCode')),
                          subtitle: _text(crab, 'weightGram').isEmpty
                              ? null
                              : Text('${_text(crab, 'weightGram')} g'),
                        ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
