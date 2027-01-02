import '../models/crab_lot_status.dart';
import '../models/production_models.dart';
import 'app_formatters.dart';

String buildInboundLotCsv(Iterable<FarmingBatchRecord> lots) {
  final csv = StringBuffer()
    ..writeln(
      'Mã lô,Tên lô,Ngày nhập,Nhà cung cấp,Số lượng giao,Thực nhận,'
      'Chết khi kiểm tra,Thiếu khi thả,Đã phân hộp,Tiến độ phân hộp,Trạng thái',
    );
  for (final lot in lots) {
    final progress = lot.inboundStockingProgressPercent;
    csv.writeln([
      _csvCell(lot.batchCode),
      _csvCell(lot.lotName),
      _csvCell(formatDate(lot.startDate)),
      _csvCell(lot.supplierName ?? ''),
      lot.initialQuantity,
      lot.actualReceivedQuantity ?? '',
      lot.inspectionDeadQuantity ?? '',
      lot.approvedStockingShortfallQuantity ?? '',
      lot.inboundStockedQuantity,
      progress == null ? '' : '$progress%',
      _csvCell(lot.isClosed ? 'Đã kết thúc' : lot.inboundDisplayStatus.label),
    ].join(','));
  }
  return csv.toString();
}

String _csvCell(String value) => value.contains(RegExp(r'[,"\r\n]'))
    ? '"${value.replaceAll('"', '""')}"'
    : value;
