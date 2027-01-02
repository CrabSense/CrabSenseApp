part of 'harvest_assignments_screen.dart';

extension _AssignmentSubmission on _HarvestAssignmentsScreenState {
  Future<void> _edit(Map<String, dynamic> line) async {
    // Chỉ sửa cua khi Staff đã nhận Assignment và dòng cua còn được xử lý.
    if (_busy ||
        _detail == null ||
        !_allowed(_detail!) ||
        _status(_detail!) != 'inprogress' ||
        !_activeLine(line) ||
        _outcome(line) == 'died')
      return;
    final taskId = _detail!['id'].toString();
    final lineId = (line['id'] ?? line['Id'] ?? '').toString();
    final crabId = (line['crabId'] ?? line['CrabId'] ?? '').toString();
    if (lineId.isEmpty ||
        crabId.isEmpty ||
        lineId == 'null' ||
        crabId == 'null')
      return;
    final areaId = _detail!['farmingAreaId'].toString();
    final FarmHarvestSizeConfig config;
    try {
      config = await FarmHarvestSizeConfig.load(_api, areaId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không tải được bảng cỡ của khu nuôi.')),
        );
      }
      return;
    }
    if (!mounted || _detail?['id'] != taskId) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LineEditor(
        line: line,
        loadBeforeMetrics: () async {
          final response = await _api.get<dynamic>(
            '/crabs/${Uri.encodeComponent(crabId)}',
          );
          final crab = _data(response.data);
          if (crab is! Map) throw StateError('Hồ sơ cua không hợp lệ.');
          return Map<String, dynamic>.from(crab);
        },
        areaId: areaId,
        sizeConfig: config,
        onSave: (result) => _saveLine(
          result,
          taskId: taskId,
          lineId: lineId,
          crabId: crabId,
          areaId: areaId,
        ),
      ),
    );
  }

  Future<String?> _saveLine(
    _LineResult result, {
    required String taskId,
    required String lineId,
    required String crabId,
    required String areaId,
  }) async {
    if (_busy ||
        !mounted ||
        _detail?['id'] != taskId ||
        !_allowed(_detail!) ||
        _status(_detail!) != 'inprogress') {
      return 'Nhiệm vụ đã thay đổi. Hãy mở lại nhiệm vụ trước khi lưu.';
    }
    if (result.body['outcome'] == 'Died') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Xác nhận cua đã chết?'),
          content: const Text(
            'Thao tác này sẽ ghi nhận tử vong trước khi gửi kết quả '
            'Assignment.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return '';
    }
    var saved = false;
    await _run(() async {
      final body = Map<String, dynamic>.from(result.body);
      if (body['outcome'] == 'Died') {
        final alreadyRecorded = await _assignmentLineAlreadyDied(
          taskId: taskId,
          lineId: lineId,
        );
        if (alreadyRecorded) {
          saved = true;
          await _fetchDetail(taskId);
          return;
        }
      }
      final newPhotos = result.photos
          .where((photo) => !result.uploaded.containsKey(photo))
          .toList();
      if (newPhotos.isNotEmpty) {
        // Ảnh được tải lên trước; chỉ gửi kết quả sau khi nhận đủ URL ảnh.
        // Nhờ vậy payload kết quả không lưu URL rỗng hoặc thiếu ảnh.
        final form = FormData();
        for (final (index, photo) in newPhotos.indexed) {
          final bytes = await photo.readAsBytes();
          if (bytes.isEmpty) {
            throw StateError('Ảnh đã chọn không có dữ liệu. Hãy chọn lại ảnh.');
          }
          if (bytes.length > 8 * 1024 * 1024)
            throw StateError('Mỗi ảnh tối đa 8 MB.');
          final mime = _harvestPhotoMime(bytes);
          // Dùng tên tệp có đuôi hợp lệ kể cả khi camera Web trả tên rỗng.
          form.files.add(
            MapEntry(
              'files',
              MultipartFile.fromBytes(
                bytes,
                filename: 'evidence-${index + 1}.${mime.subtype}',
                contentType: mime,
              ),
            ),
          );
        }
        if (!mounted || !_allowed(_detail!))
          throw StateError('Phiên đã thay đổi.');
        final uploaded = await _api.post<dynamic>(
          '/crabs/$crabId/images?forHarvest=true',
          data: form,
        );
        dynamic raw = _data(uploaded.data);
        if (raw is Map) raw = raw['items'] ?? raw['data'];
        final urls = _rows(raw)
            .map(
              (x) =>
                  (x['url'] ??
                          x['Url'] ??
                          x['storageKey'] ??
                          x['StorageKey'] ??
                          '')
                      .toString(),
            )
            .where((u) => u.isNotEmpty)
            .toList();
        if (urls.length != newPhotos.length)
          throw StateError(
            'Không xác nhận được toàn bộ ảnh. Chưa gửi kết quả.',
          );
        for (var index = 0; index < newPhotos.length; index++) {
          result.uploaded[newPhotos[index]] = urls[index];
        }
      }
      if (result.photos.isNotEmpty) {
        body['photoUrls'] = {
          ...((body['photoUrls'] as List?) ?? []),
          for (final photo in result.photos) result.uploaded[photo]!,
        }.toList();
      }
      if (!mounted || !_allowed(_detail!))
        throw StateError('Phiên đã thay đổi.');
      if (body['outcome'] == 'Died') {
        final mortalityDate = body.remove('mortalityDate')?.toString();
        final mortalityNotes = body.remove('mortalityNotes')?.toString();
        if (mortalityDate == null || mortalityNotes == null) {
          throw StateError('Thiếu thông tin ghi nhận tử vong.');
        }
        await _recordMortality(
          taskId: taskId,
          lineId: lineId,
          crabId: crabId,
          mortalityDate: mortalityDate,
          notes: mortalityNotes,
        );
        body['notes'] = body['moltConfirmed'] == true
            ? 'Đã ghi nhận tử vong; có dấu hiệu cua đã lột trước khi chết'
            : 'Đã ghi nhận tử vong';
      }
      // Endpoint results lưu kết quả tạm trên từng dòng. Các thay đổi cua và
      // phiếu thu hoạch chỉ được áp dụng khi Staff gọi complete bên dưới.
      while (mounted && _detail?['id'] == taskId && _allowed(_detail!)) {
        try {
          final res = await _api.post<dynamic>(
            '/harvest-assignments/$taskId/results',
            data: {
              'lines': [body],
            },
          );
          _data(res.data);
          break;
        } on DioException catch (error) {
          if (body['outcome'] != 'Harvested' ||
              error.response?.statusCode != 409 ||
              !error.response!.data.toString().contains(
                harvestSizeChangedMessage,
              )) {
            rethrow;
          }
          final updated = await FarmHarvestSizeConfig.load(_api, areaId);
          if (!mounted || _detail?['id'] != taskId) return;
          final size = harvestSizeCode(
            body['weightGram'] as num?,
            updated.limits,
          );
          final accepted = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Bảng cỡ đã thay đổi'),
              content: Text(
                'Cỡ hiện tại của cua là $size. Xác nhận gửi kết quả?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Gửi kết quả'),
                ),
              ],
            ),
          );
          if (accepted != true) return;
          body['sizeConfigVersion'] = updated.version;
        }
      }
      saved = true;
      if (mounted && _user?.id == _owner) await _fetchDetail(taskId);
    });
    return saved ? null : (_error ?? '');
  }

  Future<void> _complete() async {
    final row = _detail;
    // Không cho hoàn tất khi chưa nhận việc, không còn quyền truy cập hoặc
    // còn bất kỳ dòng cua nào chưa được phân loại outcome.
    if (row == null ||
        !_allowed(row) ||
        _status(row) != 'inprogress' ||
        !_readyToSubmit)
      return;
    var notes = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hoàn tất nhiệm vụ?'),
        content: SizedBox(
          width: 400,
          child: TextField(
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Ghi chú phiếu thu hoạch (tùy chọn)',
            ),
            onChanged: (value) => notes = value,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kiểm tra lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hoàn tất'),
          ),
        ],
      ),
    );
    // BE thực hiện các thay đổi nghiệp vụ trong bước này: tạo voucher cho cua
    // Harvested, ghi MoltingRecord khi ContinueRaising đã xác nhận lột và
    // chuyển Assignment sang Completed.
    if (confirmed == true &&
        mounted &&
        identical(row, _detail) &&
        _allowed(row)) {
      await _write('complete', {'voucherNotes': notes.trim()});
    }
  }

}
