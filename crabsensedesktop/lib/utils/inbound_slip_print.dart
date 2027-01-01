import 'dart:convert';

import '../models/production_models.dart';
import 'app_formatters.dart';

List<(String, String)> inboundSlipFields(FarmingBatchRecord lot) => [
      ('Ngày nhập', formatDate(lot.importedAt ?? lot.startDate)),
      (
        'Nhà cung cấp',
        switch (lot.supplierName?.trim()) {
          final name? when name.isNotEmpty => name,
          _ => '—'
        }
      ),
      ('Số lượng giao', '${formatInt(lot.initialQuantity)} con'),
      if (lot.actualReceivedQuantity case final received?)
        ('Thực nhận', '${formatInt(received)} con'),
      if (lot.inspectionDeadQuantity case final dead?)
        ('Chết khi kiểm tra', '${formatInt(dead)} con'),
    ];

String buildInboundSlipPrintDocument(List<FarmingBatchRecord> lots) {
  const escape = HtmlEscape();
  final slips = [
    for (final lot in lots.where((lot) => lot.canPrintInboundSlip))
      '''
<section>
  <h1>Phiếu nhập lô cua</h1>
  <p><strong>Mã lô</strong> ${escape.convert(lot.batchCode)}</p>
  <p><strong>Tên lô</strong> ${escape.convert(lot.lotName)}</p>
  <dl>
    ${inboundSlipFields(lot).map((field) => '<dt>${escape.convert(field.$1)}</dt><dd>${escape.convert(field.$2)}</dd>').join()}
  </dl>
</section>''',
  ];
  return '''
<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8">
<title>Phiếu nhập lô cua</title>
<style>
  @page { size: A4; margin: 18mm; }
  body { font: 15px "Segoe UI", Arial, sans-serif; color: #172421; }
  section + section { break-before: page; }
  h1 { border-bottom: 1px solid #627973; padding-bottom: 12px; }
  p, dd { overflow-wrap: anywhere; }
  dl { display: grid; grid-template-columns: 160px 1fr; gap: 12px; }
  dt { font-weight: 600; }
  dd { margin: 0; }
  @media print { button { display: none; } }
</style>
</head>
<body>
<button type="button" onclick="window.print()">In phiếu nhập</button>
${slips.join('\n')}
<script>window.addEventListener('load', () => window.print());</script>
</body>
</html>
''';
}
