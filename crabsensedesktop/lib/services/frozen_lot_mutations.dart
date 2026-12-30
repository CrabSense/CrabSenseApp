part of 'harvest_sales_service.dart';

extension FrozenLotMutations on HarvestSalesService {
  String _requireFrozenRow(Map<String, dynamic> row) {
    _requireFrozenArea(HarvestSalesService.frozenText(row, 'farmingAreaId'));
    final id = HarvestSalesService.frozenText(row, 'id');
    if (id.trim().isEmpty) throw CloudApiException('Thiếu mã định danh.');
    return id;
  }

  void _validateFrozenMetadata(
      DateTime frozen, DateTime expiry, String? grade) {
    if (!expiry.isAfter(frozen) ||
        (grade != null &&
            grade.isNotEmpty &&
            !const {'S', 'M', 'L'}.contains(grade))) {
      throw CloudApiException(
          'Ngày hết hạn phải sau ngày cấp đông; phân loại chỉ S/M/L.');
    }
  }

  Future<({String id, String lotCode, String capacityWarning})> createFrozenLot({
    required String expectedArea,
    String? location,
    bool isOpenForInbound = true,
    num? capacityKg,
  }) async {
    _requireFrozenArea(expectedArea);
    final generation = scopeGeneration;
    final storageLocation = location?.trim();
    final response = await _api.createFrozenLot(
      token,
      farmingAreaId: expectedArea,
      storageLocation: storageLocation == null || storageLocation.isEmpty
          ? null
          : storageLocation,
      isOpenForInbound: isOpenForInbound,
      capacityKg: capacityKg,
    );
    if (!_current(generation)) {
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
    }
    _requireFrozenArea(expectedArea);
    // Dùng đúng mã lô do BE sinh khi hiển thị barcode.
    final id = HarvestSalesService.frozenText(response, 'id').trim();
    final lotCode = HarvestSalesService.frozenText(response, 'lotCode').trim();
    if (id.isEmpty || lotCode.isEmpty || id == '—' || lotCode == '—') {
      throw CloudApiException(
        'Lô đã được tạo nhưng phản hồi thiếu ID hoặc mã lô. Hãy hủy và tải lại danh sách.',
      );
    }
    return (id: id, lotCode: lotCode, capacityWarning: HarvestSalesService.frozenField(response, 'capacityWarning')?.toString() ?? '');
  }

  Future<void> editFrozenLot(
    Map<String, dynamic> lot, {
    required DateTime frozenDate,
    required DateTime expiryDate,
    String? grade,
    String? location,
    num? capacityKg,
  }) async {
    final id = _requireFrozenRow(lot);
    _validateFrozenMetadata(frozenDate, expiryDate, grade);
    final quantity = HarvestSalesService.frozenNumber(lot, 'quantity');
    final weight = HarvestSalesService.frozenNumber(lot, 'weightKg');
    final status = HarvestSalesService.frozenText(lot, 'status');
    if (quantity == null ||
        quantity < 0 ||
        quantity != quantity.toInt() ||
        weight == null ||
        !weight.isFinite ||
        weight < 0 ||
        status.isEmpty) {
      throw CloudApiException(
          'Thiếu dữ liệu tồn kho hiện tại. Hãy tải lại lô.');
    }
    await _api.updateFrozenLot(token, id,
        farmingAreaId: areaId,
        frozenDate: frozenDate,
        expiryDate: expiryDate,
        grade: grade,
        capacityKg: capacityKg,
        storageLocation: location,
        quantity: quantity.toInt(),
        weightKg: weight,
        status: status);
  }

}
