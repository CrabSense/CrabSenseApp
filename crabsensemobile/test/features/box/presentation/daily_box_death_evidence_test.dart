import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/box/data/models/crab_model.dart';
import 'package:crabsensemobile/features/box/presentation/widgets/daily_box_care_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class _Camera extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    expect(source, ImageSource.camera);
    return XFile.fromData(
      base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg=='),
      path: 'minh-chung.png',
      mimeType: 'image/png',
    );
  }
}

class _Api extends Fake implements ApiClient {
  final requests = <String>[];

  @override
  late final Dio dio = Dio()..interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      requests.add(options.path);
      final form = options.data as FormData;
      expect(form.files.single.key, 'file');
      expect(Map.fromEntries(form.fields)['crabId'], 'test-crab');
      handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {'data': {'url': '/api/media/test-photo/content'}},
      ));
    },
  ));

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add(path);
    expect((data as Map)['crabId'], 'test-crab');
    return Response<T>(requestOptions: RequestOptions(path: path), statusCode: 200);
  }
}

void main() {
  testWidgets('Cua chết yêu cầu ảnh và tải ảnh trước khi lưu', (tester) async {
    const captures = String.fromEnvironment('DEATH_CAPTURE_DIR');
    final boundary = GlobalKey();
    final api = _Api();
    final previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _Camera();
    sl.registerSingleton<ApiClient>(api);
    addTearDown(() async {
      ImagePickerPlatform.instance = previousPicker;
      await sl.reset();
    });
    await tester.binding.setSurfaceSize(const Size(480, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? result;
    await tester.pumpWidget(ProviderScope(
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('Chi tiết hộp nuôi')),
            body: DailyBoxCareSheet(
              boxId: 'test-box',
              boxCode: 'BOX-TEST',
              crab: CrabModel.fromJson({'id': 'test-crab', 'weight': 150}),
              embedded: true,
              mode: 'monitor',
              onResult: (value) => result = value,
            ),
          ),
        ),
      ),
    ));
    Future<void> capture(String name) async {
      if (captures.isEmpty) return;
      await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await render.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await Directory(captures).create(recursive: true);
        await File('$captures/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Cua chết');
    await tap('Ghi nhận cua chết');
    expect(find.text('Vui lòng chụp hoặc chọn ít nhất 1 ảnh minh chứng.'), findsOneWidget);
    expect(api.requests, isEmpty);
    await capture('thieu-anh');

    await tap('Chụp ảnh');
    expect(find.text('minh-chung.png'), findsOneWidget);
    final save = find.text('Ghi nhận cua chết');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(api.requests, ['/operations/photo', '/mortality']);
    expect(result, 'ended');
    expect(find.text('Đã ghi nhận cua chết và giải phóng hộp'), findsOneWidget);
    await capture('luu-thanh-cong');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}
