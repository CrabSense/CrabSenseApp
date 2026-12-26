part of 'harvest_sales_service.dart';

extension HarvestLoading on HarvestSalesService {
  Future<void> _loadHarvests(String farmId, int generation, int version) async {
    bool active() => _current(generation) && version == _harvestRead;
    try {
      final results = await Future.wait([
        _api.fetchHarvestVouchers(_session.token, farmingAreaId: farmId),
        _api.fetchHarvestOverview(_session.token, farmingAreaId: farmId),
        _loadPendingInboundCounts(farmId),
      ]);
      if (!active()) return;
      final vouchers = (results[0] as List<Map<String, dynamic>>)
          .where((v) =>
              (v['farmingAreaId'] ?? v['FarmingAreaId']).toString() == farmId)
          .toList();
      final harvestOverview = results[1] as Map<String, dynamic>;
      final pendingInbound = results[2] as Map<String, int>?;
      _harvests = vouchers.map((j) => _voucherToSlip(j, pendingInbound)).toList();
      _harvestKpi = HarvestKpi(
        harvestable: _num(harvestOverview, const [
              'harvestableCount',
              'HarvestableCount',
            ])?.toInt() ??
            _harvestable.length,
        softshellWaiting: _num(harvestOverview, const [
              'softshellWaiting',
              'SoftshellWaiting',
            ])?.toInt() ??
            _harvestable.where((c) => c.readyForSoftshellExport).length,
        harvestedToday: _num(harvestOverview, const [
              'harvestedToday',
              'HarvestedToday',
            ])?.toInt() ??
            0,
        waitingSale: _num(harvestOverview, const [
              'waitingSale',
              'WaitingSale',
            ])?.toInt() ??
            _inventory.length,
        totalWeightKg: _num(harvestOverview, const [
              'totalHarvestWeightKg',
              'TotalHarvestWeightKg',
            ])?.toDouble() ??
            0,
      );
      harvestsError = null;
    } on CloudApiException catch (e) {
      if (active()) harvestsError = e.message;
    } catch (e) {
      if (active()) harvestsError = '$e';
    }
  }

  Future<Map<String, int>?> _loadPendingInboundCounts(String area) async {
    final currentToken = token;
    try {
      final lots = await _api.fetchFrozenLots(currentToken, farmingAreaId: area);
      final itemsByLot = await Future.wait([
        for (final lot in lots)
          if (HarvestSalesService.frozenText(lot, 'farmingAreaId') == area &&
              HarvestSalesService.frozenText(lot, 'id').isNotEmpty)
            _api.fetchFrozenCrabItems(currentToken, HarvestSalesService.frozenText(lot, 'id'),
                farmingAreaId: area),
      ]);
      // Đếm cua đang chờ nhập, kể cả khi phiếu nhập chưa được duyệt.
      final counts = <String, int>{};
      final seen = <String>{};
      for (final item in itemsByLot.expand((items) => items)) {
        if (HarvestSalesService.frozenText(item, 'stockState').toLowerCase() != 'pendinginbound') continue;
        final code = HarvestSalesService.frozenText(item, 'harvestVoucherCode').trim().toUpperCase();
        final id = HarvestSalesService.frozenText(item, 'id');
        if (code.isEmpty || (id.isNotEmpty && !seen.add(id))) continue;
        counts.update(code, (count) => count + 1, ifAbsent: () => 1);
      }
      return counts;
    } on CloudApiException catch (error) {
      debugPrint('Không tải được trạng thái nhập kho: $error');
      return null;
    }
  }

  Future<void> reloadSales() async {
    if (_disposed || !_assignedArea(areaId)) return;
    final generation = _generation;
    final version = ++_salesRead;
    salesLoading = true;
    salesError = null;
    _notifyChanges();
    try {
      await _loadSales(areaId, generation, version);
    } finally {
      if (_current(generation) && version == _salesRead) {
        salesLoading = false;
        _notifyChanges();
      }
    }
  }

  Future<void> _loadSales(String farmId, int generation, int version) async {
    bool active() => _current(generation) && version == _salesRead;
    try {
      final results = await Future.wait([
        _api.fetchSalesOrders(_session.token, farmingAreaId: farmId),
        _api.fetchSalesOrderOverview(_session.token, farmingAreaId: farmId),
        _api.fetchCustomers(_session.token),
      ]);
      if (!active()) return;
      _orders = (results[0] as List<Map<String, dynamic>>)
          .map(_orderFromJson)
          .toList();
      final salesOverview = results[1] as Map<String, dynamic>;
      _customers = (results[2] as List<Map<String, dynamic>>)
          .map(_customerFromJson)
          .toList();
      _salesKpi = SalesKpi(
        revenueTodayVnd: _num(salesOverview, const [
              'revenueToday',
              'RevenueToday',
            ])?.toInt() ??
            0,
        soldToday: _num(salesOverview, const [
              'soldToday',
              'SoldToday',
            ])?.toInt() ??
            0,
        inventory: _num(salesOverview, const [
              'inventoryCount',
              'InventoryCount',
            ])?.toInt() ??
            _inventory.length,
        ordersToday: _num(salesOverview, const [
              'ordersToday',
              'OrdersToday',
            ])?.toInt() ??
            0,
        unpaidVnd: _num(salesOverview, const [
              'unpaidAmount',
              'UnpaidAmount',
            ])?.toInt() ??
            0,
        revenueTrendPercent: _num(salesOverview, const [
              'revenueChangePercent',
              'RevenueChangePercent',
            ])?.toDouble() ??
            0,
        soldTrend: _num(salesOverview, const [
              'soldChange',
              'SoldChange',
            ])?.toInt() ??
            0,
        unpaidOrdersTrend: _num(salesOverview, const [
              'unpaidOrdersChange',
              'UnpaidOrdersChange',
            ])?.toInt() ??
            0,
      );
      salesError = null;
    } on CloudApiException catch (e) {
      if (active()) salesError = e.message;
    } catch (e) {
      if (active()) salesError = '$e';
    }
  }

  Future<void> _loadReady(String farmId, int generation, int version) async {
    bool active() => _current(generation) && version == _readyRead;
    try {
      final farmCrabs = await _api.fetchFarmCrabs(_session.token, farmId);
      if (!active()) return;
      final busy = _busyCrabIds();
      if (_session.user.role == UserRoles.farmManager) {
        busy.addAll(await _api.fetchOpenHarvestAssignmentCrabIds(token,
            farmingAreaId: farmId));
        if (!active()) return;
      }
      if (harvestsError != null) {
        _harvestable = [];
        readyError = 'Không xác minh được phiếu đang mở.';
        return;
      }
      _harvestable = farmCrabs.crabs
          .where((c) {
            final s = c.status.toLowerCase();
            return c.areaId == farmId &&
                c.boxId.isNotEmpty &&
                (s == 'alive' || s == 'molting');
          })
          .map((c) => _mapReadyCrab(c, busy.contains(c.id)))
          .toList();
      readyError = null;
    } on CloudApiException catch (e) {
      if (active()) {
        _harvestable = [];
        readyError = e.message;
      }
    } catch (e) {
      if (active()) {
        _harvestable = [];
        readyError = '$e';
      }
    }
  }

  Set<String> _busyCrabIds() {
    final ids = <String>{};
    for (final h in _harvests) {
      if (h.uiStatus == HarvestUiStatus.completed ||
          h.uiStatus == HarvestUiStatus.waitingInbound ||
          h.uiStatus == HarvestUiStatus.transferred ||
          h.uiStatus == HarvestUiStatus.cancelled) {
        continue;
      }
      for (final l in h.lines) {
        final id = l.crabId;
        if (id != null && id.isNotEmpty) ids.add(id);
      }
    }
    return ids;
  }

  HarvestableCrab _mapReadyCrab(CrabManagementListItem c, bool busy) {
    return HarvestableCrab(
      id: c.id,
      code: c.crabCode.isEmpty ? c.id : c.crabCode,
      boxCode: c.boxCode,
      weightG: (c.weight ?? 0).round(),
      condition: _conditionLabel(c.status, c.healthStatus),
      areaId: c.areaId,
      areaName: c.areaName.isEmpty ? c.areaCode : c.areaName,
      rowName: c.rowName.isEmpty ? c.rowCode : c.rowName,
      lotCode: c.batchCode,
      isSoftshell: _isSoftshell(c.status, c.healthStatus, c.growthStage),
      boxId: c.boxId,
      batchId: c.batchId,
      widthMm: c.shellWidth,
      lengthMm: c.shellLength,
      gender: _genderLabel(c.gender),
      crabType: 'Cua biển',
      healthRaw: c.healthStatus ?? '',
      lastWeightAt: DateTime.tryParse(c.updatedAt ?? ''),
      eligibility: _eligibility(c),
      busyInSlip: busy,
      statusRaw: c.status,
    );
  }

  HarvestEligibility _eligibility(CrabManagementListItem c) {
    final s = c.status.toLowerCase();
    final h = (c.healthStatus ?? '').toLowerCase();
    final g = (c.growthStage ?? '').toLowerCase();
    if (s == 'dead' || s == 'harvested' || s == 'sold' || s == 'missing') {
      return HarvestEligibility.notEligible;
    }
    if (h.contains('problem') ||
        h.contains('sick') ||
        h.contains('dead') ||
        h.contains('yếu') ||
        h.contains('bệnh') ||
        h.contains('risk')) {
      return HarvestEligibility.notEligible;
    }
    if (s == 'quarantined' ||
        s == 'molting' ||
        h.contains('monitor') ||
        h.contains('premolt') ||
        h.contains('theo dõi') ||
        h.contains('watch') ||
        h.contains('molt')) {
      return HarvestEligibility.monitoring;
    }
    if (g.contains('harvest') ||
        h.contains('good') ||
        h.contains('healthy') ||
        h.contains('khỏe') ||
        h.contains('tốt') ||
        h.contains('normal') ||
        h.isEmpty) {
      return HarvestEligibility.eligible;
    }
    return HarvestEligibility.monitoring;
  }

}
