import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/harvest_assignment.dart';
import '../models/harvest_sales.dart';
import '../models/production_models.dart';
import 'cloud_api_client.dart';

part 'harvest_mapping.dart';
part 'legacy_sales_operations.dart';
part 'frozen_inventory.dart';
part 'frozen_lot_mutations.dart';
part 'harvest_loading.dart';
part 'legacy_sales_filters.dart';

class HarvestAreaOption {
  const HarvestAreaOption({required this.id, required this.label});
  final String id;
  final String label;
}

class HarvestSalesService extends ChangeNotifier {
  HarvestSalesService({required AuthSession session, CloudApiClient? api})
      : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;
  int _generation = 0, _harvestRead = 0, _readyRead = 0, _salesRead = 0;
  bool _disposed = false;
  final Set<String> _pendingWrites = {};
  int get scopeGeneration => _generation;
  bool _current(int generation) => !_disposed && generation == _generation;
  bool get canManageHarvest =>
      !_disposed &&
      _session.user.role == UserRoles.farmManager &&
      !_session.allAreasSelected &&
      areaId.isNotEmpty &&
      _session.farms.any((f) => f.id == areaId);
  bool canDecide(HarvestSlipDetail slip) =>
      canManageHarvest &&
      !harvestsLoading &&
      harvestsError == null &&
      slip.farmingAreaId == areaId &&
      slip.canApprove &&
      slip.createdBy != null &&
      slip.createdBy != _session.user.id &&
      slip.adjustmentRequestedByUserId != _session.user.id &&
      !_pendingWrites.contains(slip.id);
  bool canConfirm(HarvestSlipDetail slip) =>
      canManageHarvest &&
      !harvestsLoading &&
      harvestsError == null &&
      slip.farmingAreaId == areaId &&
      slip.canComplete &&
      !_pendingWrites.contains(slip.id);
  bool canDeleteHarvest(HarvestSlipDetail slip) =>
      canManageHarvest &&
      !harvestsLoading &&
      harvestsError == null &&
      slip.farmingAreaId == areaId &&
      slip.canDelete &&
      !_pendingWrites.contains(slip.id);
  bool canAdjustHarvest(HarvestSlipDetail slip) =>
      canManageHarvest &&
      !harvestsLoading &&
      !readyLoading &&
      harvestsError == null &&
      readyError == null &&
      slip.farmingAreaId == areaId &&
      slip.status.toLowerCase() == 'approved' &&
      slip.executionCompletedAt == null &&
      !_pendingWrites.contains(slip.id);
  Future<void> requestAdjustment(
      String id, Set<String> selectedIds, String reason, int generation) async {
    _requireHarvestArea();
    final slip = _harvests.where((v) => v.id == id).firstOrNull;
    if (slip == null ||
        !canAdjustHarvest(slip) ||
        !_current(generation) ||
        selectedIds.isEmpty ||
        reason.trim().isEmpty)
      throw CloudApiException('Phiếu hoặc yêu cầu điều chỉnh không hợp lệ.');
    final oldIds = slip.lines.map((l) => l.crabId).whereType<String>().toSet();
    final candidates = {
      for (final c in _harvestable)
        if (c.areaId == areaId && c.canSelect) c.id: c
    };
    if (!selectedIds
        .every((id) => oldIds.contains(id) || candidates.containsKey(id)))
      throw CloudApiException('Danh sách cua đã thay đổi.');
    final area = areaId;
    final capturedToken = token;
    _pendingWrites.add(id);
    notifyListeners();
    try {
      final source = await _api.fetchHarvestAdjustmentSource(capturedToken, id,
          areaId: area);
      if (!_current(generation) ||
          frozenText(source, 'farmingAreaId') != area ||
          frozenText(source, 'status').toLowerCase() != 'approved' ||
          frozenField(source, 'executionCompletedAt') != null)
        throw CloudApiException('Phiếu đã thay đổi; hãy tải lại.');
      final raw = frozenField(source, 'lines');
      if (raw is! List) throw CloudApiException('Không đọc được dòng phiếu.');
      final originals = <String, Map<String, dynamic>>{};
      for (final row in raw.whereType<Map>()) {
        final m = Map<String, dynamic>.from(row);
        final crab = frozenText(m, 'crabId');
        if (crab.isEmpty || originals.containsKey(crab))
          throw CloudApiException('Phiếu có dòng legacy cần kiểm tra.');
        originals[crab] = m;
      }
      if (originals.keys.toSet().difference(oldIds).isNotEmpty ||
          oldIds.difference(originals.keys.toSet()).isNotEmpty)
        throw CloudApiException('Danh sách phiếu đã thay đổi.');
      final lines = <Map<String, dynamic>>[];
      for (final crab in selectedIds) {
        final old = originals[crab];
        if (old != null) {
          lines.add({
            'crabId': crab,
            for (final key in [
              'weightGram',
              'grade',
              'isSoftshell',
              'notes',
              'conditionLabel',
              'photoUrls',
              'result'
            ])
              if (frozenField(old, key) != null) key: frozenField(old, key)
          });
        } else {
          final c = candidates[crab]!;
          lines.add({
            'crabId': crab,
            'weightGram': 0,
            'grade': 'A',
            'isSoftshell': c.isSoftshell,
            'conditionLabel': c.condition
          });
        }
      }
      if (!_current(generation)) throw CloudApiException('Khu đã thay đổi.');
      await _api.requestHarvestAdjustment(capturedToken, id,
          areaId: area, reason: reason, lines: lines);
      if (_current(generation)) await load();
    } finally {
      if (_current(generation)) {
        _pendingWrites.remove(id);
        notifyListeners();
      }
    }
  }

  void _requireHarvestArea() {
    if (!canManageHarvest)
      throw CloudApiException('Chỉ Manager trong khu được phân công.');
  }

  bool _assignedArea(String id) =>
      id.isNotEmpty && _session.farms.any((f) => f.id == id);

  List<HarvestableCrab> _harvestable = [];
  List<InventoryCrab> _inventory = [];
  List<HarvestSlipDetail> _harvests = [];
  List<SalesOrderDetail> _orders = [];
  HarvestKpi _harvestKpi = const HarvestKpi(
    harvestable: 0,
    softshellWaiting: 0,
    harvestedToday: 0,
    waitingSale: 0,
    totalWeightKg: 0,
  );
  SalesKpi _salesKpi = const SalesKpi(
    revenueTodayVnd: 0,
    soldToday: 0,
    inventory: 0,
  );
  List<Customer> _customers = [];
  String _search = '';
  String? _areaFilterId;
  HarvestUiStatus? _statusFilter;
  HarvestProductType _productFilter = HarvestProductType.all;
  HarvestTimeRange _timeRange = HarvestTimeRange.d7;
  HarvestSlipSort _sort = HarvestSlipSort.newest;
  int _page = 0;
  int _pageSize = 10;
  bool _readySoftshellOnly = false;
  bool _completedTodayOnly = false;
  String _salesSearch = '';
  SalesOrderUiStatus? _salesStatusFilter;
  SalesPaymentUi? _salesPaymentFilter;
  String? _salesCustomer;
  HarvestProductType _salesProductFilter = HarvestProductType.all;
  HarvestTimeRange _salesTimeRange = HarvestTimeRange.d7;
  SalesOrderSort _salesSort = SalesOrderSort.newest;
  int _salesPage = 0;
  int _salesPageSize = 10;
  bool _salesTodayOnly = false;
  bool _salesCompletedOnly = false;
  bool _salesUnpaidOnly = false;
  bool loading = false;
  bool harvestsLoading = false;
  bool readyLoading = false;
  bool salesLoading = false;
  String? error;
  String? harvestsError;
  String? readyError;
  String? salesError;

  String get performerName => _session.user.displayName;
  String get areaCode => _session.selectedFarm.code;
  String get areaLabel {
    final code = areaCode.trim();
    final name = areaName.trim();
    if (code.isNotEmpty && name.isNotEmpty && code != name) {
      return '$code — $name';
    }
    return name.isEmpty ? code : name;
  }

  String get nextVoucherPreview {
    var max = 0;
    for (final h in _harvests) {
      final code = h.code.toUpperCase();
      if (!code.startsWith('HAR-')) continue;
      final n = int.tryParse(code.substring(4));
      if (n != null && n > max) max = n;
    }
    return 'HAR-${(max + 1).toString().padLeft(3, '0')}';
  }

  String get nextSalePreview {
    var max = 0;
    for (final o in _orders) {
      final code = o.code.toUpperCase();
      if (!code.startsWith('SALE-')) continue;
      final n = int.tryParse(code.substring(5));
      if (n != null && n > max) max = n;
    }
    return 'SALE-${(max + 1).toString().padLeft(3, '0')}';
  }

  /// Ảnh phiếu chỉ upload được SAU khi phiếu có id — thư mục đích là
  /// {khu}/ThuHoach/{mã phiếu} do BE sinh mã.
  Future<List<String>> uploadVoucherPhotos(
    String voucherId,
    List<String> paths,
  ) =>
      _api.uploadHarvestVoucherPhotos(_session.token, voucherId, paths);
  bool get allAreasSelected => _session.allAreasSelected;
  AuthSession get session => _session;
  String get areaName => _session.selectedFarm.name;
  String get areaId => _session.selectedFarm.id;
  String get token => _session.token;
  Future<List<Map<String, dynamic>>> loadHarvestWeightReviews() =>
      _api.fetchHarvestWeightReviews(token, farmingAreaId: allAreasSelected ? null : areaId);

  Future<void> decideHarvestWeight(String id, String reviewAreaId, bool approve, {String? note}) async {
    if ((!allAreasSelected && reviewAreaId != areaId) ||
        !_session.farms.any((farm) => farm.id == reviewAreaId)) {
      throw CloudApiException('Yêu cầu duyệt không thuộc khu đang mở.');
    }
    await _api.decideHarvestWeight(token, id, farmingAreaId: reviewAreaId, approved: approve, note: note);
  }

  HarvestKpi get harvestKpi => _harvestKpi;
  SalesKpi get salesKpi => _salesKpi;
  List<HarvestableCrab> get harvestableCrabs => List.unmodifiable(_harvestable);
  List<HarvestableCrab> get softshellHarvestable =>
      _harvestable.where((c) => c.readyForSoftshellExport).toList();
  List<InventoryCrab> get inventory => List.unmodifiable(_inventory);

  String get search => _search;
  String? get areaFilterId => _areaFilterId;
  HarvestUiStatus? get statusFilter => _statusFilter;
  HarvestProductType get productFilter => _productFilter;
  HarvestTimeRange get timeRange => _timeRange;
  HarvestSlipSort get sort => _sort;
  int get page => _page;
  int get pageSize => _pageSize;
  bool get readySoftshellOnly => _readySoftshellOnly;
  bool get completedTodayOnly => _completedTodayOnly;

  List<HarvestAreaOption> get areaOptions {
    final map = <String, String>{
      if (areaId.isNotEmpty) areaId: areaName,
    };
    for (final h in _harvests) {
      final id = (h.farmingAreaId ?? '').trim();
      if (id.isEmpty) continue;
      map.putIfAbsent(id, () => h.area.isEmpty ? h.areaCode : h.area);
    }
    for (final c in _harvestable) {
      if (c.areaId.isEmpty) continue;
      map.putIfAbsent(
          c.areaId, () => c.areaName.isEmpty ? c.areaId : c.areaName);
    }
    return [
      for (final e in map.entries) HarvestAreaOption(id: e.key, label: e.value),
    ];
  }

  List<HarvestableCrab> get readyCrabs {
    var list = _harvestable.toList();
    if (_readySoftshellOnly) {
      list = list.where((c) => c.readyForSoftshellExport).toList();
    }
    if (_areaFilterId != null && _areaFilterId!.isNotEmpty) {
      list = list.where((c) => c.areaId == _areaFilterId).toList();
    }
    if (_search.trim().isNotEmpty) {
      final q = _search.trim().toLowerCase();
      list = list.where((c) => _crabMatches(c, q)).toList();
    }
    return list;
  }

  HarvestSalesKpi get kpi => HarvestSalesKpi(
        qualifiedCrabCount: _harvestKpi.harvestable,
        yieldKg: _harvestKpi.totalWeightKg,
        monthlyRevenueVnd: _salesKpi.revenueTodayVnd,
        monthlyCostVnd: 0,
        monthlyProfitVnd: _salesKpi.revenueTodayVnd,
        orderCount: _orders.length,
        revenueTrendPercent: 0,
        profitTrendPercent: 0,
      );

  String get aiInsight => _orders.isEmpty
      ? 'Chưa có đơn bán. Thu hoạch xong cua vào tồn kho, chưa tự bán.'
      : 'Có ${_orders.length} đơn, ${_harvests.length} phiếu thu hoạch.';
  String get aiRecommendation =>
      'Thu hoạch lấy cua ra khỏi nuôi. Bán hàng mới chuyển Đã bán.';
  MarketInfo get market => const MarketInfo(
        priceLabel: '—',
        pricePerKg: 0,
        priceTrendPercent: 0,
        frozenStockKg: 0,
      );
  List<CrabSizeSegment> get sizeDistribution => const [];
  List<MonthlyFinancePoint> get monthlyFinance => const [];
  List<BatchProfitPoint> get batchProfits => const [];
  List<HarvestSlip> get harvests => List.unmodifiable(_harvests);
  List<HarvestSlipDetail> get allHarvestSlips => List.unmodifiable(_harvests);
  List<HarvestSlipDetail> get harvestSlips => filteredHarvests;

  List<HarvestSlipDetail> get filteredHarvests {
    var list = _harvests.toList();
    final q = _search.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((h) => _slipMatches(h, q)).toList();
    }
    if (_areaFilterId != null && _areaFilterId!.isNotEmpty) {
      list =
          list.where((h) => (h.farmingAreaId ?? '') == _areaFilterId).toList();
    }
    if (_statusFilter != null) {
      list = list.where((h) => h.uiStatus == _statusFilter).toList();
    }
    if (_productFilter != HarvestProductType.all) {
      list = list.where((h) => h.productType == _productFilter).toList();
    }
    if (_completedTodayOnly) {
      list =
          list.where((h) => h.isCompleted && _isToday(h.harvestedAt)).toList();
    } else {
      final from = _fromDate(_timeRange);
      if (from != null) {
        list = list
            .where(
                (h) => h.harvestedAt == null || !h.harvestedAt!.isBefore(from))
            .toList();
      }
    }
    list.sort((a, b) {
      switch (_sort) {
        case HarvestSlipSort.oldest:
          return (a.harvestedAt ?? DateTime(1970))
              .compareTo(b.harvestedAt ?? DateTime(1970));
        case HarvestSlipSort.mostCrabs:
          return b.quantity.compareTo(a.quantity);
        case HarvestSlipSort.mostWeight:
          return b.totalWeightKg.compareTo(a.totalWeightKg);
        case HarvestSlipSort.newest:
          return (b.harvestedAt ?? DateTime(1970))
              .compareTo(a.harvestedAt ?? DateTime(1970));
      }
    });
    return list;
  }

  int get filteredHarvestCount => filteredHarvests.length;

  int get totalPages {
    final n = filteredHarvestCount;
    if (n == 0) return 1;
    return (n / _pageSize).ceil();
  }

  List<HarvestSlipDetail> get pagedHarvests {
    final all = filteredHarvests;
    if (all.isEmpty) return const [];
    final start = (_page * _pageSize).clamp(0, all.length);
    final end = (start + _pageSize).clamp(0, all.length);
    return all.sublist(start, end);
  }

  List<QualifiedCrab> get qualifiedCrabs {
    return _harvestable
        .map(
          (c) => QualifiedCrab(
            id: c.id,
            code: c.code,
            weightG: c.weightG,
            size: CrabSizeGrade.fromWeightG(c.weightG),
            healthScore: 80,
            batchId: c.batchId,
            area: c.areaName,
          ),
        )
        .toList();
  }

  List<SalesOrder> get orders => _orders
      .map(
        (o) => SalesOrder(
          id: o.id,
          code: o.code,
          customerName: o.customerName,
          customerCode: o.customerPhone,
          orderDate: formatHarvestDate(o.orderDate),
          totalWeightKg:
              o.lines.fold<double>(0, (s, l) => s + l.weightG / 1000),
          pricePerKg: o.lines.isEmpty ? 0 : o.lines.first.unitPricePerKg,
          revenueVnd: o.revenueVnd,
          status: o.isCancelled
              ? SalesOrderStatus.cancelled
              : o.isPaid
                  ? SalesOrderStatus.paid
                  : SalesOrderStatus.newOrder,
          productType: 'Cua sống',
          batchId: '',
        ),
      )
      .toList();

  List<SalesOrderDetail> get allSalesOrders => List.unmodifiable(_orders);

  List<SalesOrderDetail> get salesOrders {
    if (_search.trim().isEmpty) return List.unmodifiable(_orders);
    final q = _search.toLowerCase();
    return _orders
        .where((o) =>
            o.code.toLowerCase().contains(q) ||
            o.customerName.toLowerCase().contains(q))
        .toList();
  }

  List<InventoryCrab> inventoryForSlip(HarvestSlipDetail slip) {
    final ids = {
      for (final l in slip.lines)
        if ((l.crabId ?? '').isNotEmpty) l.crabId!,
    };
    final codes = {
      for (final l in slip.lines)
        if (l.crabCode.isNotEmpty) l.crabCode.toLowerCase(),
    };
    final found = _inventory
        .where(
            (c) => ids.contains(c.id) || codes.contains(c.code.toLowerCase()))
        .toList();
    if (found.isNotEmpty) return found;
    return [
      for (final l in slip.lines)
        InventoryCrab(
          id: l.crabId ?? l.crabCode,
          code: l.crabCode,
          boxCode: l.boxCode,
          weightG: l.weightG,
          grade: l.grade,
          crabType: l.crabType,
        ),
    ];
  }

  void _notifyChanges() => notifyListeners();

  void updateSession(AuthSession session) {
    ++_generation;
    loading = harvestsLoading = readyLoading = salesLoading = false;
    error = harvestsError = readyError = salesError = null;
    _pendingWrites.clear();
    _areaFilterId = null;
    _page = 0;
    _salesPage = 0;
    _harvestKpi = const HarvestKpi(
        harvestable: 0,
        softshellWaiting: 0,
        harvestedToday: 0,
        waitingSale: 0,
        totalWeightKg: 0);
    _salesKpi = const SalesKpi(revenueTodayVnd: 0, soldToday: 0, inventory: 0);
    _session = session;
    _harvestable = [];
    _inventory = [];
    _harvests = [];
    _orders = [];
    _customers = [];
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }

  void setSearch(String v) {
    _search = v;
    _page = 0;
    notifyListeners();
  }

  void setAreaFilter(String? id) {
    _areaFilterId = id;
    _page = 0;
    notifyListeners();
  }

  void setStatusFilter(HarvestUiStatus? status) {
    _statusFilter = status;
    _completedTodayOnly = false;
    _page = 0;
    notifyListeners();
  }

  void setProductFilter(HarvestProductType type) {
    _productFilter = type;
    _readySoftshellOnly = type == HarvestProductType.softshell;
    _page = 0;
    notifyListeners();
  }

  void setTimeRange(HarvestTimeRange range) {
    _timeRange = range;
    _completedTodayOnly = range == HarvestTimeRange.today;
    _page = 0;
    notifyListeners();
  }

  void setSort(HarvestSlipSort sort) {
    _sort = sort;
    notifyListeners();
  }

  void setPage(int page) {
    _page = page.clamp(0, totalPages - 1);
    notifyListeners();
  }

  void setPageSize(int size) {
    _pageSize = size;
    _page = 0;
    notifyListeners();
  }

  void clearFilters() {
    _search = '';
    _areaFilterId = null;
    _statusFilter = null;
    _productFilter = HarvestProductType.all;
    _timeRange = HarvestTimeRange.d7;
    _sort = HarvestSlipSort.newest;
    _page = 0;
    _readySoftshellOnly = false;
    _completedTodayOnly = false;
    notifyListeners();
  }

  void setSalesSearch(String v) {
    _salesSearch = v;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesStatusFilter(SalesOrderUiStatus? status) {
    _salesStatusFilter = status;
    _salesCompletedOnly = false;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesPaymentFilter(SalesPaymentUi? status) {
    _salesPaymentFilter = status;
    _salesUnpaidOnly = false;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesCustomer(String? name) {
    _salesCustomer = name;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesProductFilter(HarvestProductType type) {
    _salesProductFilter = type;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesTimeRange(HarvestTimeRange range) {
    _salesTimeRange = range;
    _salesTodayOnly = range == HarvestTimeRange.today;
    _salesPage = 0;
    notifyListeners();
  }

  void setSalesSort(SalesOrderSort sort) {
    _salesSort = sort;
    notifyListeners();
  }

  void setSalesPage(int page) {
    _salesPage = page.clamp(0, salesTotalPages - 1);
    notifyListeners();
  }

  void setSalesPageSize(int size) {
    _salesPageSize = size;
    _salesPage = 0;
    notifyListeners();
  }

  void clearSalesFilters() {
    _salesSearch = '';
    _salesStatusFilter = null;
    _salesPaymentFilter = null;
    _salesCustomer = null;
    _salesProductFilter = HarvestProductType.all;
    _salesTimeRange = HarvestTimeRange.d7;
    _salesSort = SalesOrderSort.newest;
    _salesPage = 0;
    _salesTodayOnly = false;
    _salesCompletedOnly = false;
    _salesUnpaidOnly = false;
    notifyListeners();
  }

  void applySalesKpi(SalesKpiFocus focus) {
    _salesTodayOnly = false;
    _salesCompletedOnly = false;
    _salesUnpaidOnly = false;
    _salesStatusFilter = null;
    _salesPaymentFilter = null;
    switch (focus) {
      case SalesKpiFocus.waitingSale:
        break;
      case SalesKpiFocus.sold:
        _salesCompletedOnly = true;
        _salesStatusFilter = SalesOrderUiStatus.completed;
      case SalesKpiFocus.ordersToday:
        _salesTimeRange = HarvestTimeRange.today;
        _salesTodayOnly = true;
      case SalesKpiFocus.unpaid:
        _salesUnpaidOnly = true;
    }
    _salesPage = 0;
    notifyListeners();
  }

  void applyKpi(HarvestKpiFocus focus) {
    _readySoftshellOnly = false;
    _completedTodayOnly = false;
    _statusFilter = null;
    _productFilter = HarvestProductType.all;
    switch (focus) {
      case HarvestKpiFocus.harvestable:
        break;
      case HarvestKpiFocus.softshell:
        _productFilter = HarvestProductType.softshell;
        _readySoftshellOnly = true;
      case HarvestKpiFocus.harvestedToday:
        _timeRange = HarvestTimeRange.today;
        _completedTodayOnly = true;
        _statusFilter = null;
      case HarvestKpiFocus.waitingSale:
        _statusFilter = HarvestUiStatus.waitingInbound;
    }
    _page = 0;
    notifyListeners();
  }

  Future<void> load() async {
    if (allAreasSelected) return _loadAllAreas();
    if (_disposed || !_assignedArea(areaId)) return;
    final generation = _generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      await reloadHarvests();
      if (!_current(generation)) return;
      await reloadReady();
      if (_current(generation)) error = harvestsError ?? readyError;
    } finally {
      if (_current(generation)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  int _aggregateRead = 0;

  Future<void> _loadAllAreas() async {
    if (_disposed) return;
    final generation = _generation;
    final version = ++_aggregateRead;
    bool active() => _current(generation) && version == _aggregateRead;
    final farms = {for (final f in _session.farms) if (f.id.isNotEmpty) f.id: f}.values.toList();
    loading = harvestsLoading = readyLoading = true;
    error = harvestsError = readyError = null;
    notifyListeners();
    final children = <HarvestSalesService>[];
    try {
      for (var i = 0; i < farms.length; i += 3) {
        final group = [
          for (final farm in farms.skip(i).take(3))
            HarvestSalesService(
              session: _session.copyWith(selectedFarm: farm, allAreasSelected: false),
              api: _api,
            ),
        ];
        children.addAll(group);
        await Future.wait(group.map((child) => child.load()))
            .timeout(const Duration(seconds: 60));
        if (!active()) return;
      }
      if (!active()) return;
      final failure = children.map((c) => c.error).whereType<String>().firstOrNull;
      if (failure != null) throw CloudApiException(failure);
      _harvests = [for (final child in children) ...child._harvests];
      _harvestable = [for (final child in children) ...child._harvestable];
      _inventory = [for (final child in children) ...child._inventory];
      _harvestKpi = HarvestKpi(
        harvestable: children.fold(0, (n, c) => n + c._harvestKpi.harvestable),
        softshellWaiting: children.fold(0, (n, c) => n + c._harvestKpi.softshellWaiting),
        harvestedToday: children.fold(0, (n, c) => n + c._harvestKpi.harvestedToday),
        waitingSale: children.fold(0, (n, c) => n + c._harvestKpi.waitingSale),
        totalWeightKg: children.fold(0.0, (n, c) => n + c._harvestKpi.totalWeightKg),
      );
    } catch (e) {
      if (active()) {
        error = harvestsError = e is CloudApiException ? e.message : '$e';
        _harvests = [];
        _harvestable = [];
        _inventory = [];
        _harvestKpi = const HarvestKpi(harvestable: 0, softshellWaiting: 0,
          harvestedToday: 0, waitingSale: 0, totalWeightKg: 0);
      }
    } finally {
      for (final child in children) { child.dispose(); }
      if (active()) {
        loading = harvestsLoading = readyLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> reloadHarvests() async {
    if (allAreasSelected) return load();
    if (_disposed || !_assignedArea(areaId)) return;
    final generation = _generation;
    final version = ++_harvestRead;
    harvestsLoading = true;
    harvestsError = null;
    notifyListeners();
    try {
      await _loadHarvests(areaId, generation, version);
    } finally {
      if (_current(generation) && version == _harvestRead) {
        harvestsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> reloadReady() async {
    if (allAreasSelected) return load();
    if (_disposed || !_assignedArea(areaId)) return;
    final generation = _generation;
    final version = ++_readyRead;
    readyLoading = true;
    readyError = null;
    notifyListeners();
    try {
      await _loadReady(areaId, generation, version);
    } finally {
      if (_current(generation) && version == _readyRead) {
        readyLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> createHarvestSlip({
    required String harvestDate,
    required String batchId,
    required String area,
    required int quantity,
    required double totalWeightKg,
    required String performedBy,
    String? note,
  }) async {
    throw CloudApiException(
        'Cần chọn cá thể cua cụ thể để tạo phiếu thu hoạch.');
  }

  Future<({String id, String code})> createHarvestFromCrabs({
    required DateTime harvestDate,
    required String performedBy,
    String? note,
    required List<HarvestableCrab> crabs,
    required Map<String, String> grades,
    required Map<String, String> conditions,
    required Map<String, int> weights,
    Map<String, String> results = const {},
    Map<String, bool> softshell = const {},
    List<String> photoUrls = const [],
    String status = 'InProgress',
  }) async {
    _requireHarvestArea();
    final generation = _generation;
    final selectedArea = areaId;
    if (crabs.isEmpty ||
        crabs.map((c) => c.id).toSet().length != crabs.length ||
        harvestDate.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      throw CloudApiException(
          'Danh sách cua hoặc ngày thu hoạch không hợp lệ.');
    }
    if (harvestsLoading ||
        readyLoading ||
        harvestsError != null ||
        readyError != null ||
        _pendingWrites.contains('create'))
      throw CloudApiException(
          'Vui lòng tải lại danh sách trước khi tạo phiếu.');
    for (final c in crabs) {
      if (c.areaId != selectedArea ||
          !_harvestable.any(
              (v) => v.id == c.id && v.canSelect && v.areaId == selectedArea) ||
          !c.canSelect ||
          (weights[c.id] ?? 0) < 0) {
        throw CloudApiException(
            'Cua không còn đủ điều kiện hoặc không thuộc khu hiện tại.');
      }
    }
    _pendingWrites.add('create');
    try {
      final created = await _api.createHarvestVoucher(
        _session.token,
        harvestDate: harvestDate,
        notes: note,
        quantity: crabs.length,
        totalWeightKg: crabs.fold<double>(
          0,
          (s, c) => s + (weights[c.id] ?? 0) / 1000,
        ),
        farmingAreaId: _session.selectedFarm.id,
        performedByName: performedBy,
        photoUrls: photoUrls,
        status: 'PendingApproval',
        lines: [
          for (final c in crabs)
            {
              'crabId': c.id,
              'weightGram': weights[c.id] ?? 0,
              'grade': grades[c.id] ?? 'A',
              'isSoftshell': softshell[c.id] ?? c.isSoftshell,
              'conditionLabel': conditions[c.id] ?? c.condition,
              'result': results[c.id] ?? 'passed',
            },
        ],
      );
      if (_current(generation)) await load();
      final code = (created['voucherCode'] ??
              created['VoucherCode'] ??
              created['code'] ??
              created['Code'] ??
              '')
          .toString();
      final id = (created['id'] ?? created['Id'] ?? '').toString();
      if (id.isEmpty || code.isEmpty)
        throw CloudApiException(
            'Backend không trả mã phiếu; hãy tải lại trước khi thử lại.');
      return (id: id, code: code);
    } finally {
      if (_current(generation)) _pendingWrites.remove('create');
    }
  }

  Future<void> _decideHarvest(String id, String action,
      {String? reason}) async {
    _requireHarvestArea();
    final slip = _harvests.where((v) => v.id == id).firstOrNull;
    if (slip == null || slip.farmingAreaId != areaId) {
      throw CloudApiException('Phiếu không thuộc danh sách khu hiện tại.');
    }
    if (!const {'approve', 'reject', 'confirm'}.contains(action) ||
        (action == 'confirm' ? !canConfirm(slip) : !canDecide(slip)) ||
        (action == 'approve' && slip.lines.isEmpty) ||
        (action == 'reject' && (reason ?? '').trim().isEmpty)) {
      throw CloudApiException(
          'Không có quyền, đang xử lý hoặc trạng thái phiếu không hợp lệ. Người tạo không được tự duyệt.');
    }
    final generation = _generation;
    _pendingWrites.add(id);
    notifyListeners();
    try {
      await _api.decideHarvestVoucher(token, id,
          action: action, reason: reason, farmingAreaId: areaId);
      if (_current(generation)) await load();
    } finally {
      if (_current(generation)) {
        _pendingWrites.remove(id);
        notifyListeners();
      }
    }
  }

  Future<void> approveHarvest(String id) => _decideHarvest(id, 'approve');
  Future<void> rejectHarvest(String id, String reason) =>
      _decideHarvest(id, 'reject', reason: reason);
  Future<void> completeHarvest(String id) => _decideHarvest(id, 'confirm');
  Future<void> startHarvest(String id) => approveHarvest(id);
  Future<void> cancelHarvest(String id) async {
    throw CloudApiException('Vui lòng từ chối phiếu chờ duyệt và nhập lý do.');
  }

  bool get canManageFrozen =>
      !_session.allAreasSelected &&
      _session.user.role == UserRoles.farmManager &&
      areaId.isNotEmpty &&
      _session.farms.any((f) => f.id == areaId);

  void _requireFrozenArea(String expectedArea) {
    if (!canManageFrozen || expectedArea != areaId) {
      throw CloudApiException('Khu nuôi hoặc quyền Manager không hợp lệ.');
    }
  }

  static Object? frozenField(Map<String, dynamic> row, String key) =>
      row[key] ?? row[key[0].toUpperCase() + key.substring(1)];
  static String frozenText(Map<String, dynamic> row, String key) =>
      frozenField(row, key)?.toString() ?? '';
  static num? frozenNumber(Map<String, dynamic> row, String key) =>
      num.tryParse(frozenText(row, key));

  static bool isEmptyDeletableFrozenLot(Map<String, dynamic> lot) =>
      frozenNumber(lot, 'quantity') == 0 &&
      frozenNumber(lot, 'weightKg') == 0 &&
      !const {'reserved', 'shipped'}
          .contains(frozenText(lot, 'status').toLowerCase());

  Future<void> deleteHarvest(String id) async {
    _requireHarvestArea();
    final slip = _harvests.where((v) => v.id == id).firstOrNull;
    if (slip == null || !canDeleteHarvest(slip))
      throw CloudApiException('Phiếu không được phép xóa.');
    final generation = _generation;
    _pendingWrites.add(id);
    notifyListeners();
    try {
      await _api.deleteHarvestVoucher(token, id);
      if (_current(generation)) await load();
    } finally {
      if (_current(generation)) {
        _pendingWrites.remove(id);
        notifyListeners();
      }
    }
  }

  String exportCsv() {
    final buf = StringBuffer();
    buf.writeln(
      'Ma phieu,Thoi gian,Khu vuc,So cua,Tong KL (kg),Loai san pham,Phan loai,Nguoi thuc hien,Trang thai',
    );
    for (final h in filteredHarvests) {
      buf.writeln(
        [
          h.code,
          h.harvestDate,
          h.area,
          h.quantity,
          h.totalWeightKg.toStringAsFixed(2),
          h.productTypeLabel,
          h.classificationLabel,
          h.performedBy,
          h.statusLabel,
        ].map(_csv).join(','),
      );
    }
    return buf.toString();
  }

  String exportSalesCsv() {
    final buf = StringBuffer();
    buf.writeln(
      'Ma don,Ngay ban,Khach hang,So cua,Tong KL (kg),Tong tien,Thanh toan,Trang thai',
    );
    for (final o in filteredSalesOrders) {
      buf.writeln(
        [
          o.code,
          formatHarvestDateTime(o.orderDate),
          o.customerName,
          o.crabCount,
          o.totalWeightKg.toStringAsFixed(2),
          o.revenueVnd,
          o.paymentStatusLabel,
          o.orderStatusLabel,
        ].map(_csv).join(','),
      );
    }
    return buf.toString();
  }

}

enum HarvestKpiFocus { harvestable, softshell, harvestedToday, waitingSale }
