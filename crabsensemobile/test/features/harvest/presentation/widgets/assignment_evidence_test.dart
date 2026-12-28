import 'dart:convert';

import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_bloc.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_state.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_assignments_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
);

class _Picker extends ImagePickerPlatform {
  final sources = <ImageSource>[];

  XFile _pick(ImageSource source) {
    sources.add(source);
    return XFile.fromData(_png, path: 'evidence.png', mimeType: 'image/png');
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => _pick(source);

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async => [_pick(ImageSource.gallery)];
}

class _Staff extends Fake implements AuthBloc {
  @override
  final AuthState state = Authenticated(
    User(
      id: 'staff',
      name: 'Staff',
      email: '',
      assignedFarmIds: const ['area-a'],
      role: UserRole.farmStaff,
      createdAt: DateTime.utc(2026),
    ),
  );

  @override
  Stream<AuthState> get stream => const Stream.empty();
}

class _AssignmentApi extends Fake implements ApiClient {
  bool mustHarvest = false;
  static const photoUrl =
      '/api/media/12345678-1234-1234-1234-123456789012/content';
  final writes = <String>[];
  Map<String, dynamic>? savedLine;
  FormData? upload;

  Response<T> _response<T>(String path, Object data) => Response<T>(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: data as T,
  );

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path == photoUrl || path == photoUrl.substring(4)) {
      return _response<T>(path, _png);
    }
    final data = switch (path) {
      '/harvest-assignments/task-1' => {
        'id': 'task-1',
        'farmingAreaId': 'area-a',
        'farmingAreaName': 'Khu test',
        'assignedToUserId': 'staff',
        'status': 'InProgress',
        'lines': [
          {
            'id': 'line-1',
            'mustHarvest': mustHarvest,
            'crabId': 'crab-1',
            'crabCode': 'CRAB-TEST',
            'boxCode': 'BOX-TEST',
            'checkedAt': '2026-12-26T08:05:00Z',
            'status': 'InProgress',
            if (savedLine != null) ...{
              'outcome': savedLine!['outcome'],
              'pendingPhotoUrls': savedLine!['photoUrls'],
            },
          },
        ],
        'vouchers': [],
      },
      '/farms/area-a/harvest-size-config' => {
        'version': 1,
        'thresholds': {
          'smallMinGram': 70,
          'smallMaxGram': 100,
          'mediumMaxGram': 120,
          'largeMaxGram': 150,
          'extraLargeMaxGram': 200,
        },
      },
      '/crabs/crab-1' => {'status': 'Alive'},
      _ => throw StateError('GET ngoài kịch bản: $path'),
    };
    return _response<T>(path, <String, dynamic>{'success': true, 'data': data});
  }

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    writes.add(path);
    if (path == '/harvest-weight-reviews/check') {
      return _response<T>(path, {
        'success': true,
        'data': {'status': 'Ready', 'weightGram': 180},
      });
    }
    if (path == '/crabs/crab-1/images?forHarvest=true') {
      upload = data as FormData;
      return _response<T>(path, {
        'success': true,
        'data': [
          {'url': photoUrl},
        ],
      });
    }
    if (path == '/mortality') {
      expect((data as Map)['crabId'], 'crab-1');
    } else if (path == '/harvest-assignments/task-1/results') {
      final lines = (data as Map)['lines'] as List;
      savedLine = Map<String, dynamic>.from(lines.single as Map);
    } else {
      throw StateError('POST ngoài kịch bản: $path');
    }
    return _response<T>(path, {'success': true, 'data': <String, dynamic>{}});
  }
}

void main() {
  for (final (outcome, label) in [
    ('Harvested', 'Thu hoạch'),
    ('Harvested', 'Thu hoạch tích vỏ mềm'),
    ('Died', 'Đã chết'),
  ]) {
    for (final (source, photoButton) in [
      (ImageSource.camera, 'Chụp ảnh'),
      (ImageSource.gallery, 'Chọn ảnh'),
    ]) {
      testWidgets('$label yêu cầu ảnh và lưu với $photoButton', (tester) async {
        final api = _AssignmentApi();
        final harvest = outcome == 'Harvested';
        final checkSoft = label == 'Thu hoạch tích vỏ mềm';
        api.mustHarvest = harvest && !checkSoft && source == ImageSource.gallery;
        final picker = _Picker();
        final previousPicker = ImagePickerPlatform.instance;
        ImagePickerPlatform.instance = picker;
        sl.registerSingleton<ApiClient>(api);
        addTearDown(() async {
          ImagePickerPlatform.instance = previousPicker;
          await sl.reset();
        });

        await tester.pumpWidget(
          BlocProvider<AuthBloc>.value(
            value: _Staff(),
            child: const MaterialApp(
              home: HarvestAssignmentsScreen(initialTargetId: 'task-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Kiểm tra:'), findsNothing);
        await tester.tap(find.text('Xử lý'));
        await tester.pumpAndSettle();
        if (harvest) {
          expect(find.text('Cua đã lột'),
              api.mustHarvest ? findsOneWidget : findsNothing);
          final soft = find.widgetWithText(CheckboxListTile, 'Vỏ mềm lúc thu hoạch');
          expect(tester.widget<CheckboxListTile>(soft).value, isFalse);
          if (checkSoft) {
            await tester.ensureVisible(soft);
            await tester.tap(soft);
            await tester.pumpAndSettle();
          }
          for (final (field, value) in [
            ('Cân nặng (g)', '180'),
            ('Chiều dài mai (mm)', '80'),
            ('Chiều rộng mai (mm)', '60'),
          ]) {
            await tester.enterText(find.widgetWithText(TextFormField, field), value);
          }
        } else {
          await tester.tap(find.text('Thu hoạch').last);
          await tester.pumpAndSettle();
          expect(find.text('Tiếp tục nuôi'), findsNothing);
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        Future<void> save() async {
          final button = find.text('Lưu kết quả');
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }

        await save();
        expect(
          find.text('Vui lòng chụp hoặc chọn ít nhất 1 ảnh minh chứng.'),
          findsOneWidget,
        );
        expect(api.writes, isEmpty);

        final addPhoto = find.text(photoButton);
        await tester.ensureVisible(addPhoto);
        await tester.tap(addPhoto);
        await tester.pumpAndSettle();
        expect(picker.sources, [source]);
        expect(find.textContaining('(bắt buộc) · 1/3'), findsOneWidget);
        expect(find.bySemanticsLabel('Ảnh vừa chụp hoặc chọn'), findsOneWidget);

        await save();
        if (outcome == 'Died') {
          expect(find.text('Xác nhận cua đã chết?'), findsOneWidget);
          expect(api.writes, isEmpty);
          await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận'));
          await tester.pumpAndSettle();
        }

        expect(api.writes, [
          if (harvest) '/harvest-weight-reviews/check',
          '/crabs/crab-1/images?forHarvest=true',
          if (outcome == 'Died') '/mortality',
          '/harvest-assignments/task-1/results',
        ]);
        final file = api.upload!.files.single;
        expect(file.key, 'files');
        expect(file.value.filename, 'evidence.png');
        expect(file.value.contentType.toString(), 'image/png');
        expect(api.savedLine, containsPair('assignmentLineId', 'line-1'));
        expect(api.savedLine, containsPair('outcome', outcome));
        if (harvest) {
          expect(api.savedLine!['moltConfirmed'], !api.mustHarvest);
          expect(api.savedLine!['isSoftshell'], checkSoft);
        }
        expect(api.savedLine!['photoUrls'], [_AssignmentApi.photoUrl]);
        expect(find.text('Lưu kết quả'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
