part of 'harvest_sales_service.dart';

extension LegacySalesFilters on HarvestSalesService {
  List<Customer> get customers => List.unmodifiable(_customers);
  String get salesSearch => _salesSearch;
  SalesOrderUiStatus? get salesStatusFilter => _salesStatusFilter;
  SalesPaymentUi? get salesPaymentFilter => _salesPaymentFilter;
  String? get salesCustomer => _salesCustomer;
  HarvestProductType get salesProductFilter => _salesProductFilter;
  HarvestTimeRange get salesTimeRange => _salesTimeRange;
  SalesOrderSort get salesSort => _salesSort;
  int get salesPage => _salesPage;
  int get salesPageSize => _salesPageSize;

  List<InventoryCrab> get readyToSell {
    var list = _inventory.toList();
    if (_salesProductFilter == HarvestProductType.softshell) {
      list = list.where((c) => c.isSoftshell).toList();
    } else if (_salesProductFilter == HarvestProductType.meat) {
      list = list.where((c) => !c.isSoftshell).toList();
    }
    final q = _salesSearch.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((c) => _sellCrabMatches(c, q)).toList();
    }
    return list;
  }

  List<SalesOrderDetail> get filteredSalesOrders {
    var list = _orders.toList();
    final q = _salesSearch.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((o) => _saleMatches(o, q)).toList();
    }
    if (_salesStatusFilter != null) {
      list = list.where((o) => o.uiStatus == _salesStatusFilter).toList();
    }
    if (_salesPaymentFilter != null || _salesUnpaidOnly) {
      list = list.where((o) {
        if (_salesUnpaidOnly) {
          return o.paymentUi == SalesPaymentUi.unpaid ||
              o.paymentUi == SalesPaymentUi.partial;
        }
        return o.paymentUi == _salesPaymentFilter;
      }).toList();
    }
    if (_salesCustomer != null && _salesCustomer!.isNotEmpty) {
      list = list.where((o) => o.customerName == _salesCustomer).toList();
    }
    if (_salesProductFilter != HarvestProductType.all) {
      list = list.where((o) => o.productType == _salesProductFilter).toList();
    }
    if (_salesCompletedOnly) {
      list = list
          .where((o) => o.uiStatus == SalesOrderUiStatus.completed)
          .toList();
    }
    if (_salesTodayOnly || _salesTimeRange == HarvestTimeRange.today) {
      list = list.where((o) => _isToday(o.orderDate)).toList();
    } else {
      final from = _fromDate(_salesTimeRange);
      if (from != null) {
        list = list.where((o) => !o.orderDate.isBefore(from)).toList();
      }
    }
    list.sort((a, b) {
      switch (_salesSort) {
        case SalesOrderSort.oldest:
          return a.orderDate.compareTo(b.orderDate);
        case SalesOrderSort.mostAmount:
          return b.revenueVnd.compareTo(a.revenueVnd);
        case SalesOrderSort.mostCrabs:
          return b.crabCount.compareTo(a.crabCount);
        case SalesOrderSort.newest:
          return b.orderDate.compareTo(a.orderDate);
      }
    });
    return list;
  }

  int get filteredSalesCount => filteredSalesOrders.length;

  int get salesTotalPages {
    final n = filteredSalesCount;
    if (n == 0) return 1;
    return (n / _salesPageSize).ceil();
  }

  List<SalesOrderDetail> get pagedSalesOrders {
    final all = filteredSalesOrders;
    if (all.isEmpty) return const [];
    final start = (_salesPage * _salesPageSize).clamp(0, all.length);
    final end = (start + _salesPageSize).clamp(0, all.length);
    return all.sublist(start, end);
  }

  List<String> get customerNames => {
        for (final o in _orders)
          if (o.customerName.isNotEmpty) o.customerName
      }.toList()
        ..sort();
}
