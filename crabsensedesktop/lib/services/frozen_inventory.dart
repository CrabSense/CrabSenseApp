part of 'harvest_sales_service.dart';

extension FrozenInventory on HarvestSalesService {
  Future<List<HarvestAssignmentStaff>> loadDispatchStaff() =>
      _api.fetchHarvestAssignmentStaff(token, farmingAreaId: areaId);

  Future<List<Map<String, dynamic>>> loadDispatches() =>
      _api.fetchFrozenDispatches(token, areaId);

  Future<void> cancelDispatch(String area, String id, String expectedStaffId,
      String reason, bool confirmedNotDispatched) {
    _requireFrozenArea(area);
    return _api.cancelFrozenDispatch(token, area, id, expectedStaffId,
        reason, confirmedNotDispatched);
  }

  Future<void> reassignDispatch(String area, String id, String expectedStaffId,
      String staffId) {
    _requireFrozenArea(area);
    return _api.reassignFrozenDispatch(token, area, id, expectedStaffId, staffId);
  }

  String get dispatchActorId => _session.user.id;

  Future<void> rescheduleDispatch(String id, String staffId,
          Object? previousAt, DateTime scheduledAt) =>
      _api.updateFrozenDispatch(token, areaId, id, 'reschedule', {
        'expectedStaffId': staffId,
        'expectedScheduledAt': previousAt,
        'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      });

  Future<void> confirmDispatch(String area, String id,
      List<Map<String, dynamic>> lines) {
    _requireFrozenArea(area);
    return _api.updateFrozenDispatch(token, area, id, 'confirm', {'lines': lines});
  }

  Future<Map<String, dynamic>> loadCabinets() => _api.fetchFrozenCabinets(token, areaId);

  Future<void> scanDispatch(String area, String id, String line, String barcode, {bool remove = false}) {
    _requireFrozenArea(area);
    return _api.updateFrozenDispatch(token, area, id, 'scan',
        {'transactionId': line, 'barcode': barcode, 'remove': remove});
  }

  Future<void> assignDispatch(String area, String staffId, bool? softshell,
      List<Map<String, dynamic>> lines, {DateTime? scheduledAt}) {
    _requireFrozenArea(area);
    return _api.assignFrozenDispatch(token, area, {
      'farmingAreaId': area,
      'staffId': staffId,
      'isSoftshell': softshell,
      if (scheduledAt != null) 'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      'lines': lines,
    });
  }
  Future<List<({FarmSummary farm, List<Map<String, dynamic>> lots,
      List<Map<String, dynamic>> transactions, List<Map<String, dynamic>> balances})>>
      loadAssignedFrozenOverview() async {
    final generation = _generation;
    final farms = {for (final f in _session.farms) if (f.id.isNotEmpty) f.id: f}.values.toList();
    final result = <({FarmSummary farm, List<Map<String, dynamic>> lots,
      List<Map<String, dynamic>> transactions, List<Map<String, dynamic>> balances})>[];
    for (var i = 0; i < farms.length; i += 3) {
      final group = await Future.wait([
        for (final farm in farms.skip(i).take(3))
          () async {
            final data = await Future.wait([
              _api.fetchFrozenLots(token, farmingAreaId: farm.id),
              _api.fetchFrozenTransactions(token, farmingAreaId: farm.id),
              _api.fetchFrozenOpeningBalances(token, farmingAreaId: farm.id),
            ]).timeout(const Duration(seconds: 30));
            List<Map<String, dynamic>> scoped(int index) => data[index].where(
              (r) => HarvestSalesService.frozenText(r, 'farmingAreaId') == farm.id
            ).toList();
            return (farm: farm, lots: scoped(0), transactions: scoped(1), balances: scoped(2));
          }(),
      ]);
      if (!_current(generation)) throw CloudApiException('Phạm vi khu đã thay đổi.');
      result.addAll(group);
    }
    return result;
  }

  Future<void> disposeExpiredFrozenLot(Map<String, dynamic> lot, String reason) =>
      _api.disposeExpiredFrozenLot(token, _requireFrozenRow(lot),
          farmingAreaId: areaId,
          quantity: int.parse((lot['quantity'] ?? lot['Quantity']).toString()),
          weightKg: num.parse((lot['weightKg'] ?? lot['WeightKg']).toString()),
          reason: reason);

  Future<void> deleteFrozenLot(Map<String, dynamic> lot) async {
    final id = _requireFrozenRow(lot);
    if (!HarvestSalesService.isEmptyDeletableFrozenLot(lot))
      throw CloudApiException(
          'Không thể xóa lô còn tồn hoặc đã xuất/đặt trước.');
    await _api.deleteFrozenLot(token, id, farmingAreaId: areaId);
  }

  Future<List<Map<String, dynamic>>> loadFrozenItems(
      Map<String, dynamic> lot) async {
    final id = _requireFrozenRow(lot);
    final area = areaId;
    final rows =
        await _api.fetchFrozenCrabItems(token, id, farmingAreaId: area);
    _requireFrozenArea(area);
    return rows;
  }

  Future<List<Map<String, dynamic>>> loadInboundVoucherItems(
    Map<String, dynamic> lot,
    String voucherId,
  ) async {
    final id = _requireFrozenRow(lot);
    final area = areaId;
    if (voucherId.trim().isEmpty) {
      throw CloudApiException('Phiếu nhập chưa liên kết voucher thu hoạch.');
    }

    final voucher = await _api.fetchHarvestVoucherDetails(
      token,
      voucherId,
      farmingAreaId: area,
    );
    _requireFrozenArea(area);
    if (HarvestSalesService.frozenText(voucher, 'id').toLowerCase() !=
            voucherId.toLowerCase() ||
        HarvestSalesService.frozenText(voucher, 'farmingAreaId') != area) {
      throw CloudApiException('Không tìm thấy voucher của phiếu nhập.');
    }
    final voucherCode = HarvestSalesService.frozenText(voucher, 'voucherCode').trim();
    if (voucherCode.isEmpty) {
      throw CloudApiException('Phiếu thu hoạch thiếu mã để đối chiếu danh sách cua.');
    }

    final items =
        await _api.fetchFrozenCrabItems(token, id, farmingAreaId: area);
    _requireFrozenArea(area);
    return items
        .where(
          (item) =>
              HarvestSalesService.frozenText(item, 'harvestVoucherCode').trim().toUpperCase() ==
              voucherCode.toUpperCase(),
        )
        .toList(growable: false);
  }

  Future<Uint8List> loadHarvestPhoto(String url) =>
      _api.fetchHarvestPhoto(token, url, farmId: areaId);

  Future<Uint8List> loadFrozenBarcodePng(String barcodeValue) async {
    final area = areaId;
    final generation = _generation;
    _requireFrozenArea(area);
    final bytes = await _api.fetchFrozenBarcodePng(token, barcodeValue);
    _requireFrozenArea(area);
    if (generation != _generation) {
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
    }
    return bytes;
  }

  Future<Uint8List> loadFrozenLotBarcodePng(
    String lotId, {
    required String expectedArea,
  }) async {
    _requireFrozenArea(expectedArea);
    final generation = _generation;
    final bytes = await _api.fetchFrozenLotBarcodePng(
      token,
      lotId,
      farmingAreaId: expectedArea,
    );
    _requireFrozenArea(expectedArea);
    if (generation != _generation) {
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
    }
    return bytes;
  }

  Future<List<Map<String, dynamic>>> loadFrozenAdjustments(
      Map<String, dynamic> lot) async {
    final id = _requireFrozenRow(lot);
    final area = areaId;
    final rows =
        await _api.fetchFrozenAdjustments(token, id, farmingAreaId: area);
    _requireFrozenArea(area);
    return rows
        .where((r) =>
            HarvestSalesService.frozenText(r, 'farmingAreaId') == area &&
            HarvestSalesService.frozenText(r, 'frozenLotId') == id)
        .toList();
  }

  Future<List<Map<String, dynamic>>> loadFrozenOpeningBalances() async {
    final area = areaId;
    _requireFrozenArea(area);
    final rows =
        await _api.fetchFrozenOpeningBalances(token, farmingAreaId: area);
    _requireFrozenArea(area);
    return rows.where((r) => HarvestSalesService.frozenText(r, 'farmingAreaId') == area).toList();
  }

  Future<void> reconcileFrozenLot(
      Map<String, dynamic> lot, List<String> available, String reason) async {
    final id = _requireFrozenRow(lot);
    final area = areaId;
    if (reason.trim().isEmpty ||
        reason.trim().length > 1000 ||
        available.toSet().length != available.length) {
      throw CloudApiException(
          'Nhập lý do kiểm tra và danh sách barcode không trùng.');
    }
    final items = await loadFrozenItems(lot);
    final picked =
        items.where((r) => available.contains(HarvestSalesService.frozenText(r, 'id'))).toList();
    if (items.isEmpty ||
        items.any(
            (r) => HarvestSalesService.frozenText(r, 'stockState').toLowerCase() != 'unverified') ||
        picked.length != available.length ||
        picked.length != HarvestSalesService.frozenNumber(lot, 'quantity') ||
        picked.any((r) => HarvestSalesService.frozenNumber(r, 'weightGram') == null) ||
        (picked.fold<num>(0, (sum, r) => sum + HarvestSalesService.frozenNumber(r, 'weightGram')!) /
                    1000 *
                    1000)
                .round() !=
            ((HarvestSalesService.frozenNumber(lot, 'weightKg') ?? -1) * 1000).round()) {
      throw CloudApiException(
          'Barcode chưa xác minh phải khớp tồn thực tế của lô.');
    }
    _requireFrozenArea(area);
    await _api.reconcileFrozenCrabItems(token, id,
        farmingAreaId: area,
        availableItemIds: available,
        reason: reason.trim());
  }

  Future<void> verifyFrozenOpeningBalance(
      Map<String, dynamic> row, int quantity, num weight, String reason) async {
    final id = _requireFrozenRow(row);
    if (HarvestSalesService.frozenText(row, 'verificationStatus').toLowerCase() == 'verified' ||
        quantity < 0 ||
        !weight.isFinite ||
        weight < 0 ||
        (quantity == 0) != (weight == 0) ||
        reason.trim().isEmpty) {
      throw CloudApiException('Số dư hoặc lý do xác nhận không hợp lệ.');
    }
    final qDelta = HarvestSalesService.frozenNumber(row, 'recordedQuantityDelta');
    final wDelta = HarvestSalesService.frozenNumber(row, 'recordedWeightDeltaKg');
    final actualQ = HarvestSalesService.frozenNumber(row, 'actualCurrentQuantity');
    final actualW = HarvestSalesService.frozenNumber(row, 'actualCurrentWeightKg');
    if (qDelta == null ||
        wDelta == null ||
        actualQ == null ||
        actualW == null ||
        quantity + qDelta != actualQ ||
        ((weight + wDelta) * 1000).round() != (actualW * 1000).round()) {
      throw CloudApiException(
          'Số dư đầu kỳ và biến động phải khớp tồn hiện tại.');
    }
    await _api.verifyFrozenOpeningBalance(token, id,
        farmingAreaId: areaId,
        quantity: quantity,
        weightKg: weight,
        reason: reason.trim());
  }

  Future<List<Map<String, dynamic>>> loadFrozenLots() async {
    final area = areaId;
    _requireFrozenArea(area);
    final rows =
        await _api.fetchFrozenLots(_session.token, farmingAreaId: area);
    _requireFrozenArea(area);
    return rows
        .where((r) =>
            (r['farmingAreaId'] ?? r['FarmingAreaId']).toString() == area)
        .toList();
  }

  Future<Map<String, dynamic>> loadFrozenTransaction(String id) async {
    final area = areaId;
    _requireFrozenArea(area);
    final row = await _api.fetchFrozenTransaction(_session.token, id, farmingAreaId: area);
    _requireFrozenArea(area);
    if ((row['farmingAreaId'] ?? row['FarmingAreaId']).toString() != area) {
      throw StateError('Phiếu kho không thuộc khu đang chọn.');
    }
    return row;
  }

  Future<List<Map<String, dynamic>>> loadFrozenTransactions() async {
    final area = areaId;
    _requireFrozenArea(area);
    final rows =
        await _api.fetchFrozenTransactions(_session.token, farmingAreaId: area);
    _requireFrozenArea(area);
    return rows
        .where((r) =>
            (r['farmingAreaId'] ?? r['FarmingAreaId']).toString() == area)
        .toList();
  }

  Future<HarvestSlipDetail> loadFrozenInboundVoucherDetail(
    String voucherId,
  ) async {
    final area = areaId;
    final generation = _generation;
    _requireFrozenArea(area);
    if (voucherId.trim().isEmpty) {
      throw CloudApiException('Thiếu mã Voucher nhập kho.');
    }

    final detail = await _api.fetchHarvestAdjustmentSource(
      _session.token,
      voucherId,
      areaId: area,
    );
    _requireFrozenArea(area);
    if (generation != _generation ||
        HarvestSalesService.frozenText(detail, 'farmingAreaId') != area ||
        HarvestSalesService.frozenText(detail, 'id') != voucherId) {
      throw CloudApiException('Voucher không thuộc khu đang xem.');
    }

    return _voucherToSlip(detail, null);
  }

  Future<void> decideFrozen(Map<String, dynamic> row,
      {required bool approve, String? reason}) async {
    if (!canManageFrozen ||
        (row['farmingAreaId'] ?? row['FarmingAreaId']).toString() != areaId ||
        (row['status'] ?? row['Status']).toString().toLowerCase() !=
            'pendingapproval') {
      throw CloudApiException('Không có quyền hoặc phiếu không còn chờ duyệt.');
    }
    await _api.decideFrozenTransaction(
        _session.token, (row['id'] ?? row['Id'] ?? '').toString(),
        farmingAreaId: areaId, approve: approve, reason: reason);
    await load();
  }

  Future<void> cancelFrozenOutbound(
    Map<String, dynamic> row, {
    required String reason,
  }) async {
    final id = _requireFrozenRow(row);
    if (HarvestSalesService.frozenText(row, 'type').trim().toLowerCase() != 'outbound' ||
        HarvestSalesService.frozenText(row, 'status').trim().toLowerCase() != 'approved') {
      throw CloudApiException('Chỉ được hủy phiếu xuất đã duyệt.');
    }
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty || trimmedReason.length > 500) {
      throw CloudApiException('Cần nhập lý do hủy từ 1 đến 500 ký tự.');
    }
    await _api.cancelFrozenOutbound(
      token,
      id,
      farmingAreaId: areaId,
      reason: trimmedReason,
    );
  }

}
