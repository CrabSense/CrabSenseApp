import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_photo_gallery.dart';

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));
  final lot = FarmingBatchRecord(
    id: 'lot',
    boxId: '',
    batchCode: 'LOT-1',
    startDate: DateTime(2026),
    initialQuantity: 2,
    currentQuantity: 2,
    status: 'Allocating',
    imageUrls: const ['file:///missing-one.jpg', 'file:///missing-two.jpg'],
  );

  testWidgets('Empty gallery explains missing photos', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: CrabLotPhotoGallery(lot: lot, urls: const [], token: ''),
    )));
    expect(find.text('Chưa có ảnh lô nhập'), findsOneWidget);
  });

  testWidgets('Gallery opens, navigates and closes with Escape',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: CrabLotPhotoGallery(lot: lot, urls: lot.imageUrls, token: ''),
    )));
    await tester.pump();
    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    expect(find.text('Ảnh 1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Ảnh sau'));
    await tester.pump();
    expect(find.text('Ảnh 2 / 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Ảnh 2 / 2'), findsNothing);
  });
}
