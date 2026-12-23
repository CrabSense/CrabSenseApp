import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/harvest_sales.dart';
import '../lib/services/harvest_sales_service.dart';
import '../lib/widgets/harvest/harvest_tab_widgets.dart';

class _HarvestService extends HarvestSalesService {
  _HarvestService()
      : super(
          session: const AuthSession(
            token: '',
            user: AuthUser(
              id: 'manager',
              email: '',
              displayName: 'Manager',
              role: UserRoles.farmManager,
            ),
            farms: [],
            selectedFarm: FarmSummary(id: 'area', code: 'A', name: 'Khu d'),
            isOrgAdmin: false,
          ),
        );

  @override
  List<HarvestSlipDetail> get pagedHarvests => [
        HarvestSlipDetail(
          id: 'slip',
          code: 'HAR-TEST',
          harvestDate: '22/12/2026',
          batchId: 'batch',
          area: 'Khu d',
          quantity: 1,
          totalWeightKg: 0.2,
          performedBy: 'Staff',
          status: 'Completed',
          lines: [],
        ),
      ];

  @override
  int get filteredHarvestCount => 1;
}

void main() {
  testWidgets('populated harvest table fits a short fractional viewport',
      (tester) async {
    final service = _HarvestService();
    addTearDown(service.dispose);
    await tester.binding.setSurfaceSize(const Size(620, 102.735));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HarvestSlipTable(
          service: service,
          selectedId: null,
          onSelect: (_) {},
          onAction: (_, __) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('HAR-TEST'), findsOneWidget);
  });
}

