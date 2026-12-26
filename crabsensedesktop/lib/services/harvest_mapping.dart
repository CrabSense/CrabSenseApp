part of 'harvest_sales_service.dart';

extension _HarvestMapping on HarvestSalesService {
  HarvestSlipDetail _voucherToSlip(
    Map<String, dynamic> json,
    Map<String, int>? pendingInboundCounts,
  ) {
    final at = DateTime.tryParse(
          (json['harvestDate'] ?? json['HarvestDate'] ?? '').toString(),
        ) ??
        DateTime.now();
    final rawLines = json['lines'] ?? json['Lines'];
    final lines = <HarvestLineItem>[];
    if (rawLines is List) {
      for (final row in rawLines) {
        if (row is! Map) continue;
        final m = Map<String, dynamic>.from(row);
        final photos = m['photoUrls'] ?? m['PhotoUrls'];
        lines.add(
          HarvestLineItem(
            crabId: (m['crabId'] ?? m['CrabId'])?.toString(),
            crabCode: (m['crabCode'] ?? m['CrabCode'] ?? '').toString(),
            boxCode: (m['boxCode'] ?? m['BoxCode'] ?? '').toString(),
            boxId: (m['boxId'] ?? m['BoxId'] ?? '').toString(),
            batchId: (m['batchId'] ?? m['BatchId'] ?? '').toString(),
            weightG: (m['weightGram'] ?? m['WeightGram'] as num?)?.toInt() ?? 0,
            widthMm: _num(m, ['carapaceWidthMm', 'CarapaceWidthMm'])?.toDouble(),
            lengthMm: _num(m, ['carapaceLengthMm', 'CarapaceLengthMm'])?.toDouble(),
            grade: (m['grade'] ?? m['Grade'] ?? '').toString(),
            condition:
                (m['conditionLabel'] ?? m['ConditionLabel'] ?? '').toString(),
            photoCount: photos is List ? photos.length : 0,
            photoUrls: photos is List
                ? photos.whereType<String>().where((url) => url.isNotEmpty).toList()
                : const [],
            areaName: (m['areaName'] ?? m['AreaName'] ?? '').toString(),
            rowName: (m['rowName'] ?? m['RowName'] ?? '').toString(),
            lotCode: (m['lotCode'] ?? m['LotCode'] ?? '').toString(),
            result: (m['result'] ?? m['Result'] ?? 'passed').toString(),
            isSoftshell: m['isSoftshell'] == true || m['IsSoftshell'] == true,
          ),
        );
      }
    }
    final rawStatus = (json['status'] ?? json['Status'] ?? '').toString();
    final code = HarvestSalesService.frozenText(json, 'voucherCode').trim();
    final pendingInboundCount = pendingInboundCounts == null
        ? null
        : pendingInboundCounts[code.toUpperCase()] ?? 0;
    final areaId = (json['farmingAreaId'] ?? json['FarmingAreaId'])?.toString();
    final areaName = (json['areaName'] ?? json['AreaName'] ?? '').toString().trim();
    return HarvestSlipDetail(
      id: (json['id'] ?? json['Id']).toString(),
      code: (json['voucherCode'] ?? json['VoucherCode'] ?? '').toString(),
      harvestDate: formatHarvestDateTime(at),
      batchId: '',
      area: areaName.isNotEmpty
          ? areaName
          : (areaId == _session.selectedFarm.id ? _session.selectedFarm.name : ''),
      quantity:
          (json['totalQuantity'] ?? json['TotalQuantity'] as num?)?.toInt() ??
              lines.length,
      totalWeightKg: (json['totalWeightKg'] ?? json['TotalWeightKg'] as num?)
              ?.toDouble() ??
          0,
      performedBy:
          (json['performedByName'] ?? json['PerformedByName'] ?? '').toString(),
      note: (json['notes'] ?? json['Notes'])?.toString(),
      status: rawStatus,
      createdBy: (json['createdBy'] ?? json['CreatedBy'])?.toString(),
      adjustmentRequestedByUserId: (json['adjustmentRequestedByUserId'] ??
              json['AdjustmentRequestedByUserId'])
          ?.toString(),
      adjustmentReason:
          (json['adjustmentReason'] ?? json['AdjustmentReason'])?.toString(),
      approvedQuantity:
          _num(json, const ['approvedQuantity', 'ApprovedQuantity'])?.toInt(),
      executionShortfallCount: _num(json, const [
        'executionShortfallCount',
        'ExecutionShortfallCount'
      ])?.toInt(),
      executionShortfallReason:
          (json['executionShortfallReason'] ?? json['ExecutionShortfallReason'])
              ?.toString(),
      executionCompletedAt: DateTime.tryParse(
          (json['executionCompletedAt'] ?? json['ExecutionCompletedAt'] ?? '')
              .toString()),
      rejectionReason:
          (json['rejectionReason'] ?? json['RejectionReason'])?.toString(),
      lines: lines,
      passedCount:
          (json['passedCount'] ?? json['PassedCount'] as num?)?.toInt() ??
              lines.where((l) => l.passed).length,
      failedCount:
          (json['failedCount'] ?? json['FailedCount'] as num?)?.toInt() ??
              lines.where((l) => !l.passed).length,
      averageWeightG:
          (json['averageWeightGram'] ?? json['AverageWeightGram'] as num?)
                  ?.toDouble() ??
              (lines.isEmpty
                  ? 0
                  : lines.fold<int>(0, (s, l) => s + l.weightG) / lines.length),
      photoUrls: [
        for (final p
            in (json['photoUrls'] ?? json['PhotoUrls'] as List? ?? const []))
          p.toString(),
      ],
      harvestedAt: at,
      farmingAreaId: areaId,
      areaCode: (json['areaCode'] ?? json['AreaCode'] ?? '').toString(),
      pendingInboundCount: pendingInboundCount,
      uiStatus: parseHarvestUiStatus(rawStatus, hasPendingInbound: (pendingInboundCount ?? 0) > 0),
    );
  }

  SalesOrderDetail _orderFromJson(Map<String, dynamic> json) {
    final at = DateTime.tryParse(
          (json['orderDate'] ?? json['OrderDate'] ?? '').toString(),
        ) ??
        DateTime.now();
    final rawLines = json['lines'] ?? json['Lines'];
    final lines = <SalesOrderLineItem>[];
    if (rawLines is List) {
      for (final row in rawLines) {
        if (row is! Map) continue;
        final m = Map<String, dynamic>.from(row);
        lines.add(
          SalesOrderLineItem(
            crabId: (m['crabId'] ?? m['CrabId'])?.toString(),
            crabCode: (m['crabCode'] ?? m['CrabCode'] ?? '').toString(),
            crabType: (m['crabType'] ?? m['CrabType'] ?? '').toString(),
            grade: (m['grade'] ?? m['Grade'] ?? '').toString(),
            quantity: (m['quantity'] ?? m['Quantity'] as num?)?.toInt() ?? 1,
            weightG: (m['weightGram'] ?? m['WeightGram'] as num?)?.toInt() ?? 0,
            unitPricePerKg:
                (m['unitPricePerKg'] ?? m['UnitPricePerKg'] as num?)?.toInt() ??
                    0,
            totalVnd:
                (m['totalAmount'] ?? m['TotalAmount'] as num?)?.toInt() ?? 0,
            harvestCode:
                (m['harvestSlipCode'] ?? m['HarvestSlipCode'] ?? '').toString(),
            boxCode: (m['boxCode'] ?? m['BoxCode'] ?? '').toString(),
            lotCode: (m['lotCode'] ?? m['LotCode'] ?? '').toString(),
          ),
        );
      }
    }
    return SalesOrderDetail(
      id: (json['id'] ?? json['Id']).toString(),
      code: (json['orderCode'] ?? json['OrderCode'] ?? '').toString(),
      orderDate: at,
      customerName:
          (json['customerName'] ?? json['CustomerName'] ?? '').toString(),
      customerPhone:
          (json['customerPhone'] ?? json['CustomerPhone'] ?? '').toString(),
      customerAddress:
          (json['customerAddress'] ?? json['CustomerAddress'] ?? '').toString(),
      sellerName: (json['sellerName'] ?? json['SellerName'] ?? '').toString(),
      orderStatus: (json['status'] ?? json['Status'] ?? 'Completed').toString(),
      paymentStatus:
          (json['paymentStatus'] ?? json['PaymentStatus'] ?? '').toString(),
      paymentMethod:
          (json['paymentMethod'] ?? json['PaymentMethod'] ?? '').toString(),
      deliveryStatus:
          (json['deliveryStatus'] ?? json['DeliveryStatus'] ?? 'pickup')
              .toString(),
      crabCount: (json['crabCount'] ?? json['CrabCount'] as num?)?.toInt() ??
          lines.length,
      subtotalVnd:
          (json['subtotalAmount'] ?? json['SubtotalAmount'] as num?)?.toInt() ??
              (json['totalAmount'] ?? json['TotalAmount'] as num?)?.toInt() ??
              0,
      discountVnd:
          (json['discountAmount'] ?? json['DiscountAmount'] as num?)?.toInt() ??
              0,
      shippingVnd:
          (json['shippingFee'] ?? json['ShippingFee'] as num?)?.toInt() ?? 0,
      revenueVnd:
          (json['totalAmount'] ?? json['TotalAmount'] as num?)?.toInt() ?? 0,
      paidVnd: (json['paidAmount'] ?? json['PaidAmount'] as num?)?.toInt() ?? 0,
      totalWeightKg: (json['totalWeightKg'] ?? json['TotalWeightKg'] as num?)
              ?.toDouble() ??
          lines.fold<double>(0, (s, l) => s + l.weightG / 1000),
      notes: (json['notes'] ?? json['Notes'])?.toString(),
      lines: lines,
      customerType:
          (json['customerType'] ?? json['CustomerType'] ?? '').toString(),
      customerId: (json['customerId'] ?? json['CustomerId'] ?? '').toString(),
    );
  }


  Customer _customerFromJson(Map<String, dynamic> json) {
    final type =
        (json['customerType'] ?? json['CustomerType'] ?? '').toString();
    return Customer(
      id: (json['id'] ?? json['Id']).toString(),
      code: (json['id'] ?? json['Id'] ?? '').toString(),
      name: (json['name'] ?? json['Name'] ?? '').toString(),
      phone: (json['phone'] ?? json['Phone'] ?? '').toString(),
      address: (json['address'] ?? json['Address'] ?? '').toString(),
      typeLabel: type,
    );
  }

  num? _num(Map<String, dynamic> json, List<String> keys) {
    for (final k in keys) {
      final v = json[k];
      if (v is num) return v;
    }
    return null;
  }

  String _conditionLabel(String status, String? health) {
    final t = '${status.toLowerCase()} ${(health ?? '').toLowerCase()}';
    if (_isSoftshell(status, health, null)) return 'Cua lột';
    if (t.contains('molt') || t.contains('lột')) return 'Đang lột';
    if (t.contains('monitor') ||
        t.contains('theo dõi') ||
        t.contains('watch')) {
      return 'Cần theo dõi';
    }
    if (t.contains('problem') || t.contains('risk') || t.contains('yếu')) {
      return 'Cần theo dõi';
    }
    if (t.contains('tốt') ||
        t.contains('good') ||
        t.contains('healthy') ||
        t.contains('khỏe')) {
      return 'Khỏe mạnh';
    }
    return 'Khỏe mạnh';
  }

  bool _isSoftshell(String status, String? health, String? growth) {
    final t =
        '${status.toLowerCase()} ${(health ?? '').toLowerCase()} ${(growth ?? '').toLowerCase()}';
    return t.contains('soft') ||
        t.contains('postmolt') ||
        t.contains('cua lột') ||
        t.contains('lột mềm');
  }

  String _genderLabel(String raw) {
    final t = raw.toLowerCase();
    if (t.contains('female') || t.contains('cái') || t == 'f') return 'Cái';
    if (t.contains('male') || t.contains('đực') || t == 'm') return 'Đực';
    return '';
  }

  bool _crabMatches(HarvestableCrab c, String q) {
    return c.code.toLowerCase().contains(q) ||
        c.boxCode.toLowerCase().contains(q) ||
        c.lotCode.toLowerCase().contains(q) ||
        c.areaName.toLowerCase().contains(q) ||
        c.areaId.toLowerCase().contains(q) ||
        c.batchId.toLowerCase().contains(q);
  }

  bool _sellCrabMatches(InventoryCrab c, String q) {
    return c.code.toLowerCase().contains(q) ||
        c.boxCode.toLowerCase().contains(q) ||
        c.harvestCode.toLowerCase().contains(q) ||
        c.lotCode.toLowerCase().contains(q);
  }

  bool _saleMatches(SalesOrderDetail o, String q) {
    if (o.code.toLowerCase().contains(q) ||
        o.customerName.toLowerCase().contains(q) ||
        o.customerPhone.toLowerCase().contains(q)) {
      return true;
    }
    return o.lines.any((l) =>
        l.crabCode.toLowerCase().contains(q) ||
        l.harvestCode.toLowerCase().contains(q) ||
        l.boxCode.toLowerCase().contains(q) ||
        l.lotCode.toLowerCase().contains(q));
  }

  bool _slipMatches(HarvestSlipDetail h, String q) {
    if (h.code.toLowerCase().contains(q) ||
        h.area.toLowerCase().contains(q) ||
        h.areaCode.toLowerCase().contains(q) ||
        (h.farmingAreaId ?? '').toLowerCase().contains(q) ||
        h.performedBy.toLowerCase().contains(q)) {
      return true;
    }
    return h.lines.any((l) =>
        l.crabCode.toLowerCase().contains(q) ||
        l.boxCode.toLowerCase().contains(q) ||
        l.lotCode.toLowerCase().contains(q) ||
        (l.crabId ?? '').toLowerCase().contains(q));
  }

  DateTime? _fromDate(HarvestTimeRange range) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (range) {
      HarvestTimeRange.today => today,
      HarvestTimeRange.d7 => today.subtract(const Duration(days: 7)),
      HarvestTimeRange.d30 => today.subtract(const Duration(days: 30)),
      HarvestTimeRange.all => null,
    };
  }

  bool _isToday(DateTime? at) {
    if (at == null) return false;
    final n = DateTime.now();
    final l = at.isUtc ? at.toLocal() : at;
    return l.year == n.year && l.month == n.month && l.day == n.day;
  }

  String _csv(Object v) {
    final s = '$v';
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }
}
