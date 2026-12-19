part of 'harvest_assignments_screen.dart';

extension _AssignmentEvidence on _HarvestAssignmentsScreenState {
  Future<void> _recordMortality({
    required String taskId,
    required String lineId,
    required String crabId,
    required String mortalityDate,
    required String notes,
  }) async {
    if (_mortalityRecordedLineIds.contains(lineId)) return;

    final crab = await _loadCrab(crabId);
    if (_isDeadCrab(crab)) {
      _mortalityRecordedLineIds.add(lineId);
      return;
    }

    try {
      final response = await _api.post<dynamic>(
        '/mortality',
        data: {
          'crabId': crabId,
          'harvestAssignmentId': taskId,
          'mortalityDate': mortalityDate,
          'cause': 'Unknown',
          'notes': notes,
        },
      );
      final body = response.data;
      if (body is Map && (body['success'] ?? body['Success']) == false) {
        throw StateError(
          (body['message'] ?? body['Message'] ?? 'Không ghi nhận được tử vong.')
              .toString(),
        );
      }
      _mortalityRecordedLineIds.add(lineId);
    } on DioException {
      // Xác minh trạng thái sau lỗi mạng để tránh tạo hồ sơ tử vong trùng
      // nếu máy chủ đã xử lý request nhưng phản hồi không tới được ứng dụng.
      final currentCrab = await _loadCrab(crabId);
      if (_isDeadCrab(currentCrab)) {
        _mortalityRecordedLineIds.add(lineId);
        return;
      }
      rethrow;
    }
  }

  Future<bool> _assignmentLineAlreadyDied({
    required String taskId,
    required String lineId,
  }) async {
    final assignment = await _loadAssignment(taskId);
    final rawLines = assignment['lines'] ?? assignment['Lines'];
    if (rawLines is! List) {
      throw StateError('Assignment không có danh sách dòng cua hợp lệ.');
    }
    for (final rawLine in rawLines.whereType<Map>()) {
      final line = Map<String, dynamic>.from(rawLine);
      if ((line['id'] ?? line['Id'])?.toString() != lineId) continue;
      return _outcome(line) == 'died' || _status(line) == 'skipped';
    }
    throw StateError('Không tìm thấy cua trong Assignment.');
  }

  Future<void> _refreshCompletedCrabInfo() async {
    final lines = _lines
        .where(
          (line) =>
              line['outcome'] != null &&
              line['outcome'].toString().trim().isNotEmpty,
        )
        .toList();
    final refreshed = <String, Map<String, dynamic>>{};
    final failures = <String>[];

    await Future.wait(
      lines.map((line) async {
        final crabId = (line['crabId'] ?? '').toString();
        if (crabId.isEmpty || crabId == 'null') return;

        try {
          final response = await _api.get<dynamic>('/crabs/$crabId');
          final data = _data(response.data);
          if (data is! Map) {
            throw StateError('Hồ sơ cua trả về không hợp lệ.');
          }
          refreshed[crabId] = Map<String, dynamic>.from(data);
        } catch (error) {
          failures.add('${line['crabCode'] ?? crabId}: $error');
        }
      }),
    );

    if (!mounted || _user?.id != _owner) return;
    _refreshUi(() {
      _completedCrabInfo
        ..clear()
        ..addAll(refreshed);
      _completedCrabInfoError = failures.isEmpty ? null : failures.join('\n');
    });
  }

  String _completedCrabSummary(Map<String, dynamic> line) {
    final crab = _completedCrabInfo[_field(line, 'crabId')?.toString()];
    if (crab == null) return '';

    final status = _crabStatus(
      _field(crab, 'crabStatus') ?? _field(crab, 'status'),
    );
    final condition = _conditionLabel(_field(crab, 'condition'));
    final stage = _stageLabel(_field(crab, 'moltingStage'));
    final labels = [
      'Trạng thái mới: $status',
      if (condition != null) 'Tình trạng: $condition',
      if (stage != null) 'Giai đoạn: $stage',
    ];
    return '\n${labels.join(' · ')}';
  }

  String _lineTimes(Map<String, dynamic> line) {
    final checked = _timeField(line, 'checkedAt', 'Kiểm tra');
    final harvested = _timeField(line, 'harvestedAt', 'Thu hoạch');
    final proposed = _timeField(line, 'pendingHarvestedAt', 'Giờ ghi nhận');
    return [
      if (checked != null) checked,
      if ((harvested ?? proposed) case final time?) time,
    ].map((time) => '\n$time').join();
  }

  String _labelValue(Map<String, dynamic> label, String key) =>
      (label[key] ?? label['${key[0].toUpperCase()}${key.substring(1)}'] ?? '')
          .toString();

  Future<void> _loadBarcodeImage(Map<String, dynamic> label) async {
    final barcode = _labelValue(label, 'barcodeValue');
    if (barcode.isEmpty) return;
    try {
      final response = await _api.dio.get<List<int>>(
        '/frozen-lots/crab-items/barcode/$barcode/image.png',
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Ảnh barcode rỗng.');
      }
      if (mounted) {
        _refreshUi(() => _barcodeImages[barcode] = Uint8List.fromList(bytes));
      }
    } catch (e) {
      // Mã chữ vẫn được hiển thị và có thể sao chép khi ảnh không tải được.
      if (mounted) _refreshUi(() => _barcodeImageErrors[barcode] = '$e');
    }
  }

  Future<void> _shareBarcode(
    Map<String, dynamic> label,
    Uint8List image,
  ) async {
    final barcode = _labelValue(label, 'barcodeValue');
    final crabCode = _labelValue(label, 'crabCode');
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              image,
              mimeType: 'image/png',
              name: '${crabCode.isEmpty ? barcode : crabCode}_barcode.png',
            ),
          ],
          text: 'Barcode cua ${crabCode.isEmpty ? barcode : crabCode}',
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể chia sẻ ảnh barcode: $e')),
        );
      }
    }
  }

  Widget _buildCompletedLabels() {
    if (_completedLabels.isEmpty) return const SizedBox.shrink();
    final lotId = _labelValue(_completedLabels.first, 'frozenLotId');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Barcode cua vừa thu hoạch${lotId.isEmpty ? '' : ' · Lô $lotId'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Chia sẻ hoặc lưu ảnh để in và dán lên từng cua. Mã chữ bên dưới '
              'có thể dùng nếu ảnh chưa tải được.',
            ),
            for (final label in _completedLabels) ...[
              const Divider(),
              Text(
                'Cua: ${_labelValue(label, 'crabCode')}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              SelectableText(_labelValue(label, 'barcodeValue')),
              if (_barcodeImages[_labelValue(label, 'barcodeValue')]
                  case final image?)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Image.memory(
                        image,
                        height: 100,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) => const Text(
                          'Không hiển thị được ảnh barcode; hãy dùng mã chữ.',
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _shareBarcode(label, image),
                        icon: const Icon(Icons.share),
                        label: const Text('Chia sẻ ảnh để in'),
                      ),
                    ),
                  ],
                )
              else if (_barcodeImageErrors.containsKey(
                _labelValue(label, 'barcodeValue'),
              ))
                Text(
                  'Không tải được ảnh; hãy dùng mã chữ phía trên. '
                  '${_barcodeImageErrors[_labelValue(label, 'barcodeValue')]}',
                )
              else
                const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }

}
