part of 'harvest_sales_service.dart';

extension LegacySalesOperations on HarvestSalesService {
  Future<Customer> upsertCustomer({
    required String name,
    String? phone,
    String? address,
    String? customerType,
  }) async {
    final created = await _api.upsertCustomer(
      _session.token,
      name: name,
      phone: phone,
      address: address,
      customerType: customerType,
    );
    final customer = _customerFromJson(created);
    final idx = _customers
        .indexWhere((c) => c.id == customer.id || c.name == customer.name);
    if (idx >= 0) {
      _customers[idx] = customer;
    } else {
      _customers = [..._customers, customer];
    }
    _notifyChanges();
    return customer;
  }

  ({int orders, int crabs, int weightG, int revenue}) customerStats(
      Customer c) {
    final rows = _orders.where((o) =>
        (c.id.isNotEmpty && o.customerId == c.id) ||
        o.customerName.trim().toLowerCase() == c.name.trim().toLowerCase());
    var crabs = 0;
    var weightG = 0;
    var revenue = 0;
    var n = 0;
    for (final o in rows) {
      if (o.isCancelled) continue;
      n += 1;
      crabs += o.crabCount;
      weightG += (o.totalWeightKg * 1000).round();
      revenue += o.revenueVnd;
    }
    return (orders: n, crabs: crabs, weightG: weightG, revenue: revenue);
  }

  Future<String> createSaleOrder({
    required DateTime orderDate,
    required String customerName,
    String? customerPhone,
    String? customerAddress,
    required String paymentStatus,
    String? paymentMethod,
    String orderStatus = 'Completed',
    required String sellerName,
    String? notes,
    int discountAmount = 0,
    int shippingFee = 0,
    int paidAmount = 0,
    String deliveryStatus = 'pickup',
    String? customerType,
    required List<InventoryCrab> crabs,
    required Map<String, int> weights,
    required Map<String, String> grades,
    required Map<String, int> prices,
  }) async {
    final isDraft = orderStatus.toLowerCase() == 'draft';
    if (!isDraft && crabs.isEmpty) {
      throw CloudApiException('Chọn ít nhất một con cua tồn kho');
    }
    if (customerName.trim().isEmpty) {
      throw CloudApiException('Nhập tên khách hàng');
    }
    for (final c in crabs) {
      if (!c.canSelect) throw CloudApiException(c.disableReason);
    }
    final preview = nextSalePreview;
    final created = await _api.createSalesOrder(
      _session.token,
      orderDate: orderDate,
      customerName: customerName.trim(),
      customerPhone:
          customerPhone?.trim().isEmpty == true ? null : customerPhone?.trim(),
      customerAddress: customerAddress?.trim().isEmpty == true
          ? null
          : customerAddress?.trim(),
      paymentStatus: paymentStatus,
      paymentMethod: paymentMethod,
      orderStatus: orderStatus,
      sellerName: sellerName,
      farmingAreaId: _session.selectedFarm.id,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      discountAmount: discountAmount,
      shippingFee: shippingFee,
      paidAmount: paidAmount,
      deliveryStatus: deliveryStatus,
      customerType: customerType,
      lines: [
        for (final c in crabs)
          {
            'crabId': c.id,
            'unitPricePerKg': prices[c.id] ?? 0,
            'weightGram': weights[c.id] ?? c.weightG,
            'grade': grades[c.id] ?? c.grade,
          },
      ],
    );
    await load();
    final code = (created['orderCode'] ??
            created['OrderCode'] ??
            created['code'] ??
            created['Code'] ??
            '')
        .toString();
    return code.isEmpty ? preview : code;
  }

  Future<void> completeSaleOrder(String id) async {
    await _api.completeSalesOrder(_session.token, id);
    await load();
  }

  Future<void> cancelSaleOrder(String id) async {
    await _api.cancelSalesOrder(_session.token, id);
    await load();
  }

}
