import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../utils/harvest_time.dart';

class InboundTransactionDetail extends StatefulWidget {
  const InboundTransactionDetail({super.key, required this.id, required this.areaId});
  final String id;
  final String areaId;

  @override
  State<InboundTransactionDetail> createState() => _InboundTransactionDetailState();
}

class _InboundTransactionDetailState extends State<InboundTransactionDetail> {
  late final Future<Map> _detail = _load();

  Future<Map> _load() async {
    // Tra theo mã giao dịch để đọc trạng thái mới nhất của phiếu nhập.
    final result = await sl<ApiClient>().get<dynamic>(
      '/frozen-storage-transactions/${widget.id}',
    );
    final body = result.data;
    final row = body is Map ? body['data'] ?? body['Data'] : null;
    if (row is! Map || row['id'] != widget.id ||
        row['farmingAreaId'] != widget.areaId ||
        row['type'].toString().toLowerCase() != 'inbound') {
      throw StateError('Không tìm thấy phiếu nhập trong khu nuôi.');
    }
    return row;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Không thể mở phiếu nhập. Phiếu có thể đã bị xóa hoặc bạn không còn quyền truy cập.'));
        }
        final row = snapshot.data;
        if (row == null) return const Center(child: CircularProgressIndicator());
        final status = switch (row['status'].toString().toLowerCase()) {
          'pendingapproval' => 'Chờ duyệt',
          'completed' => 'Đã nhập kho',
          'rejected' => 'Bị từ chối',
          'cancelled' => 'Đã hủy',
          _ => 'Đang xử lý',
        };
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Phiếu nhập ${row['transactionCode']}', style: Theme.of(context).textTheme.titleLarge),
            Text(status),
            Text('Đề nghị nhập ${row['requestedQuantity']} cua · ${row['requestedWeightKg']} kg'),
            if (row['actualQuantity'] != null)
              Text('Thực nhập ${row['actualQuantity']} cua · ${row['actualWeightKg']} kg'),
            if (row['createdAt'] != null)
              Text('Ngày gửi ${harvestTimeLabel(row['createdAt'].toString())}'),
            if (row['rejectionReason'] != null)
              Text('Lý do từ chối ${row['rejectionReason']}'),
          ],
        );
      },
    );
  }
}
