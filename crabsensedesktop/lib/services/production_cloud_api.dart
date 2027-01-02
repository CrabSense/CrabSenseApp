part of 'cloud_api_client.dart';

extension AreaInspectionCloudApi on CloudApiClient {
  Future<Map<String, dynamic>> _areaInspectionRequest(
      String token, String path, String method, Map<String, dynamic>? data) async {
    final request = http.Request(method, Uri.parse('${AppEnv.cloudApiUrl}$path'));
    request.headers.addAll(authHeaders(token));
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    final response = await http.Response.fromStream(await _client.send(request));
    final body = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || _isApiFailure(response, body)) {
      throw CloudApiException(_errorMessage(body) ?? 'Không thực hiện được thao tác kiểm tra.',
          statusCode: response.statusCode);
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> fetchAreaInspections(String token, String lotId) async {
    final body = await _areaInspectionRequest(token, '/api/crab-lots/$lotId/area-inspections', 'GET', null);
    final data = _dataOf(body);
    if (data is! List) throw CloudApiException('Dữ liệu kiểm tra theo khu không hợp lệ.');
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> assignAreaInspection(String token, String lotId, String areaId,
      String staffId, int? version) async {
    await _areaInspectionRequest(token, '/api/crab-lots/$lotId/area-inspections/$areaId/assignment',
        'PUT', {'staffUserId': staffId, 'expectedVersion': version});
  }

  Future<void> submitOwnAreaInspection(String token, String lotId, String areaId, Map<String, dynamic> payload) async {
    await _areaInspectionRequest(token, '/api/crab-lots/$lotId/area-inspections/$areaId/confirm', 'POST', payload);
  }

  Future<void> decideAreaInspection(String token, String lotId, String areaId,
      int version, String decision, int accepted, String notes) async {
    await _areaInspectionRequest(token, '/api/crab-lots/$lotId/area-inspections/$areaId/disposition',
        'POST', {'expectedVersion': version, 'decision': decision, 'acceptedLiveQuantity': accepted, 'notes': notes});
  }

  Future<void> reviewAreaInspection(String token, String lotId, String areaId,
      int version, bool accept, String notes) async {
    await _areaInspectionRequest(token, '/api/crab-lots/$lotId/area-inspections/$areaId/review',
        'POST', {'expectedVersion': version, 'accept': accept, 'notes': notes});
  }
}


/// CRUD phân cấp Khu → Dãy → Hộp → Đợt → Cua (domain Cloud).
extension ProductionCloudApi on CloudApiClient {
  Future<String> fetchNextAreaCode(String token, String farmId) async {
    final areas = await fetchAreas(token, farmId);
    return 'Khu-${areas.length + 1}';
  }

  Future<String> fetchNextRowCode(String token, String areaId) async {
    return fetchNextDayCode(token);
  }

  Future<String> fetchNextBoxCode(String token, String rowId) async {
    final boxes = await fetchBoxes(token, rowId);
    return 'BOX-${(boxes.length + 1).toString().padLeft(4, '0')}';
  }

  Future<String> fetchNextBatchCode(String token, String boxId) async {
    return 'LOT-${DateTime.now().millisecondsSinceEpoch % 10000}';
  }

  Future<({String code, String qrCode})> fetchNextCrabIdentity(
      String token) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/next-code');
    final res = await _client.get(uri, headers: authHeaders(token));
    final body = _decode(res);
    if (_isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Không lấy được mã cua',
        statusCode: res.statusCode,
      );
    }
    final data = _dataOf(body);
    if (data is Map) {
      final code = (data['code'] ?? data['Code'])?.toString() ?? '';
      final qr = (data['qrCode'] ?? data['QrCode'])?.toString() ?? '';
      if (code.isNotEmpty) {
        return (code: code, qrCode: qr.isNotEmpty ? qr : 'QR-$code');
      }
    }
    return (code: 'CRAB-0001', qrCode: 'QR-CRAB-0001');
  }

  Future<String> fetchNextBatchCrabCode(String token, String batchId) async {
    final next = await fetchNextCrabIdentity(token);
    return next.code;
  }

  Future<List<AreaRecord>> fetchAreas(String token, String farmId) async {
    final result = await fetchAreasWithSummary(token, farmId);
    return result.areas;
  }

  Future<({List<AreaRecord> areas, AreaSummaryStats summary})>
      fetchAreasWithSummary(String token, String farmId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas');
    final res = await _client.get(
      uri,
      headers: authHeaders(token, farmId: farmId.isEmpty ? null : farmId),
    );
    final map = _decode(res);
    _ensureOk(res);
    final items = _itemsOf(map);
    final areas = items
        .whereType<Map>()
        .map((e) => AreaRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final active = areas.where((a) => a.status == 'active').length;
    final disabled = areas.where((a) => a.status == 'disabled').length;
    final summary = AreaSummaryStats(
      total: areas.length,
      active: active,
      maintenance: areas.length - active - disabled,
      disabled: disabled,
      totalBoxes: areas.fold<int>(0, (s, a) => s + a.boxCount),
    );
    return (areas: areas, summary: summary);
  }

  Future<({AreaRecord detail, List<RowRecord> rows, List<BoxRecord> boxes})>
      fetchAreaDetail(String token, String areaId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas/$areaId');
    final res = await _client.get(uri, headers: authHeaders(token));
    final map = _decode(res);
    _ensureOk(res);
    final data = _asMap(_dataOf(map) ?? map);
    final detail = AreaRecord.fromJson(data);
    final rows = await fetchRows(token, areaId);
    final boxes = <BoxRecord>[];
    for (final row in rows) {
      boxes.addAll(await fetchBoxes(token, row.id));
    }
    return (detail: detail, rows: rows, boxes: boxes);
  }

  Future<AreaRecord> createArea(
    String token,
    String farmId, {
    required String areaName,
    String? areaCode,
    String? description,
    String status = 'active',
    String? location,
    String? address,
    DateTime? establishedAt,
    double? latitude,
    double? longitude,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': areaName,
        if (description != null) 'description': description,
        'status': status.toLowerCase() == 'disabled' ||
                status.toLowerCase() == 'closed'
            ? 'Closed'
            : status.toLowerCase() == 'suspended' ||
                    status.toLowerCase() == 'maintenance'
                ? 'Suspended'
                : 'Active',
        if (location != null) 'location': location,
        if (address != null) 'address': address,
        if (establishedAt != null)
          'establishedAt': establishedAt.toUtc().toIso8601String(),
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
      }),
    );
    return _parseSingle(res, 'area', AreaRecord.fromJson);
  }

  Future<AreaRecord> updateArea(
    String token,
    String areaId, {
    required String areaCode,
    required String areaName,
    String? description,
    String? status,
    String? location,
    String? address,
    DateTime? establishedAt,
    double? latitude,
    double? longitude,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas/$areaId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': areaName,
        'description': description,
        'status': status == null
            ? 'Active'
            : (status.toLowerCase() == 'disabled' ||
                    status.toLowerCase() == 'closed')
                ? 'Closed'
                : (status.toLowerCase() == 'suspended' ||
                        status.toLowerCase() == 'maintenance')
                    ? 'Suspended'
                    : 'Active',
        'isActive': status == null ||
            (status.toLowerCase() != 'disabled' &&
                status.toLowerCase() != 'closed'),
        if (location != null) 'location': location,
        if (address != null) 'address': address,
        if (establishedAt != null)
          'establishedAt': establishedAt.toUtc().toIso8601String(),
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
      }),
    );
    return _parseSingle(res, 'area', AreaRecord.fromJson);
  }

  /// Xoá khu. [cascade] = true xoá luôn dãy, hộp và cua bên trong.
  Future<void> deleteArea(String token, String areaId,
      {bool cascade = false}) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas/$areaId')
        .replace(queryParameters: cascade ? const {'cascade': 'true'} : null);
    final res = await _client.delete(uri, headers: authHeaders(token));
    _ensureOk(res);
  }

  Future<List<RowRecord>> fetchRows(String token, String areaId) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas/$areaId/rows');
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseList(res, 'rows', RowRecord.fromJson);
  }

  Future<List<RowRecord>> fetchAllRows(String token, {String? areaId}) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows').replace(
      queryParameters:
          areaId == null || areaId.isEmpty ? null : {'farmingAreaId': areaId},
    );
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseList(res, 'rows', RowRecord.fromJson);
  }

  Future<String> fetchNextDayCode(String token) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/next-code');
    final res = await _client.get(uri, headers: authHeaders(token));
    final body = _decode(res);
    if (_isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Không lấy được mã dãy',
        statusCode: res.statusCode,
      );
    }
    final data = _dataOf(body);
    if (data is Map) {
      final code = (data['code'] ?? data['Code'])?.toString();
      if (code != null && code.isNotEmpty) return code;
    }
    return 'DAY-A01';
  }

  Future<RowRecord> fetchRowById(String token, String rowId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId');
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseSingle(res, 'row', RowRecord.fromJson);
  }

  Future<RowRecord> createRow(
    String token,
    String areaId, {
    required String rowName,
    String? location,
    int capacity = 0,
    String? description,
    FarmStatus status = FarmStatus.active,
    int sortOrder = 1,
  }) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/farming-areas/$areaId/rows');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmingAreaId': areaId,
        'name': rowName,
        if (location != null && location.isNotEmpty) 'location': location,
        'capacity': capacity,
        if (description != null && description.isNotEmpty)
          'description': description,
        'status': status.apiValue,
        'sortOrder': sortOrder,
      }),
    );
    return _parseSingle(res, 'row', RowRecord.fromJson);
  }

  Future<RowRecord> updateRow(
    String token,
    String rowId, {
    required String rowName,
    String? location,
    int? capacity,
    String? description,
    FarmStatus status = FarmStatus.active,
    int? sortOrder,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': rowName,
        'location': location ?? '',
        if (capacity != null) 'capacity': capacity,
        'description': description ?? '',
        'status': status.apiValue,
        if (sortOrder != null) 'sortOrder': sortOrder,
      }),
    );
    return _parseSingle(res, 'row', RowRecord.fromJson);
  }

  Future<void> deleteRow(String token, String rowId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId');
    final res = await _client.delete(uri, headers: authHeaders(token));
    _ensureOk(res);
  }

  Future<List<BoxRecord>> fetchBoxes(String token, String rowId) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId/boxes');
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseList(res, 'boxes', BoxRecord.fromJson);
  }

  Future<List<BoxRecord>> fetchAllBoxes(
    String token, {
    String? areaId,
    String? rowId,
  }) async {
    final q = <String, String>{};
    if (areaId != null && areaId.isNotEmpty) q['farmingAreaId'] = areaId;
    if (rowId != null && rowId.isNotEmpty) q['farmingRowId'] = rowId;
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/boxes').replace(
      queryParameters: q.isEmpty ? null : q,
    );
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseList(res, 'boxes', BoxRecord.fromJson);
  }

  Future<BoxRecord> createBox(
    String token,
    String rowId, {
    String? boxCode,
    String? position,
    double? volume,
    String status = 'empty',
  }) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId/boxes');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmingRowId': rowId,
        if (boxCode != null && boxCode.isNotEmpty) 'code': boxCode,
      }),
    );
    return _parseSingle(res, 'box', BoxRecord.fromJson);
  }

  Future<List<BoxRecord>> createBoxesBulk(
    String token,
    String rowId, {
    required int count,
    String? positionPrefix,
    double? volume,
    String status = 'empty',
  }) async {
    if (count <= 0) return const [];
    try {
      return await createBoxesQuantity(token, rowId, count);
    } on CloudApiException catch (e) {
      if (e.statusCode == 404) {
        final created = <BoxRecord>[];
        for (var i = 0; i < count; i++) {
          created.add(await createBox(token, rowId));
        }
        return created;
      }
      rethrow;
    }
  }

  Future<List<BoxRecord>> createBoxesQuantity(
    String token,
    String rowId,
    int quantity,
  ) async {
    if (quantity <= 0) return const [];
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/farming-rows/$rowId/boxes/bulk');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'quantity': quantity}),
    );
    if (res.statusCode == 404) {
      final created = <BoxRecord>[];
      for (var i = 0; i < quantity; i++) {
        created.add(await createBox(token, rowId));
      }
      return created;
    }
    return _parseList(res, 'boxes', BoxRecord.fromJson);
  }

  Future<BoxRecord> updateBox(
    String token,
    String boxId, {
    required String boxCode,
    String? position,
    double? volume,
    required String status,
  }) async {
    final occupied = status.toLowerCase() != 'empty';
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/boxes/$boxId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'code': boxCode,
        'status': status,
        'isOccupied': occupied,
      }),
    );
    return _parseSingle(res, 'box', BoxRecord.fromJson);
  }

  Future<void> deleteBox(String token, String boxId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/boxes/$boxId');
    final res = await _client.delete(uri, headers: authHeaders(token));
    _ensureOk(res);
  }

  Future<List<FarmingBatchRecord>> fetchCrabLots(String token) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots');
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseList(res, 'items', FarmingBatchRecord.fromJson);
  }

  Future<FarmingBatchRecord> fetchCrabLot(String token, String lotId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$lotId');
    final res = await _client.get(uri, headers: authHeaders(token));
    return _parseSingle(res, 'batch', FarmingBatchRecord.fromJson);
  }

  /// WF-01 STEP 04: perform an immediate Manager Direct Inspection.
  ///
  /// The backend owns authorization, acceptance and workflow transitions.
  /// No automatic mutation retry is performed.
  Future<CrabLotDirectInspectionResponse> createDirectCrabLotInspection(
    String token,
    String lotId,
    CreateDirectCrabLotInspectionRequest request,
  ) async {
    if (lotId.trim().isEmpty || lotId != lotId.trim()) {
      throw ArgumentError('Invalid crab lot ID.');
    }

    final uri = Uri.parse(
      '${AppEnv.cloudApiUrl}/api/crab-lots/'
      '${Uri.encodeComponent(lotId)}/inspections/direct',
    );

    final httpRequest = http.Request('POST', uri)
      ..followRedirects = false
      ..headers.addAll({
        ...authHeaders(token),
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode(request.toJson());

    final response =
        await _client.send(httpRequest).then(http.Response.fromStream);

    final data = _parseWf01InspectionData(response);
    final result = CrabLotDirectInspectionResponse.fromJson(data);

    if (result.crabLotId != lotId ||
        result.inspectionMode != 'SelfInspection' ||
        result.assignmentStatus != 'Completed' ||
        !result.isAccepted ||
        result.actualQuantity != request.actualQuantity ||
        result.actualDeadOnArrival != request.actualDeadOnArrival ||
        result.actualLiveQuantity != request.actualLiveQuantity ||
        result.result != request.result ||
        result.inspectorUserId != result.responsibleManagerId ||
        result.reviewedByUserId != result.responsibleManagerId ||
        result.reviewedAt == null) {
      throw const FormatException(
        'Unverified direct inspection response.',
      );
    }

    // Verify the server-reported transition without deriving local state.
    final accepted = request.acceptedQuantity;
    final shouldStock = accepted == null
        ? request.result == CrabLotInspectionResult.good
        : accepted > 0;
    final expectedStatuses = shouldStock
        ? const {'PendingStocking', 'Allocating'}
        : const {'Cancelled'};

    if (!expectedStatuses.contains(result.crabLotStatus) ||
        (accepted != null && result.acceptedQuantity != accepted)) {
      throw const FormatException(
        'Unexpected direct inspection workflow transition.',
      );
    }

    return result;
  }

  /// WF-01 inspection details: successful empty data is distinct
  /// from failed, unauthorized or malformed responses.
  Future<CrabLotInspectionDetails> fetchCrabLotInspectionDetails(
    String token,
    String lotId,
  ) async {
    if (lotId.trim().isEmpty || lotId != lotId.trim()) {
      throw ArgumentError('Invalid crab lot ID.');
    }

    final uri = Uri.parse(
      '${AppEnv.cloudApiUrl}/api/crab-lots/'
      '${Uri.encodeComponent(lotId)}/inspections',
    );

    final httpRequest = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(authHeaders(token));

    final response =
        await _client.send(httpRequest).then(http.Response.fromStream);

    final data = _parseWf01InspectionData(response);
    final details = CrabLotInspectionDetails.fromJson(data);

    if (details.crabLotId != lotId) {
      throw const FormatException(
        'Inspection details lot mismatch.',
      );
    }

    return details;
  }

  /// WF-01 STEP 05: assign an eligible Staff inspector.
  ///
  /// The backend resolves ownership, Manager identity and area scope.
  Future<CrabLotInspectionDetails> assignCrabLotInspection(
    String token,
    String lotId,
    AssignCrabLotInspectionRequest request,
  ) async {
    if (!_isWf01StaffInspectionGuid(lotId) ||
        !_isWf01StaffInspectionGuid(request.staffUserId) ||
        (request.notes?.length ?? 0) > 1000) {
      throw ArgumentError('Invalid inspection assignment request.');
    }

    final details = await _postWf01StaffInspection(
      token,
      lotId,
      'assign',
      request.toJson(),
    );

    final assignment = details.assignment;

    if (assignment == null ||
        assignment.inspectionMode != 'StaffInspection' ||
        assignment.status != 'Assigned' ||
        assignment.inspectorUserId.toLowerCase() !=
            request.staffUserId.toLowerCase() ||
        assignment.concurrencyVersion != 0 ||
        !const {'Pending', 'Inspecting'}.contains(details.crabLotStatus) ||
        details.latestReport != null ||
        details.reports.isNotEmpty) {
      throw const FormatException(
        'Unverified Staff inspection assignment response.',
      );
    }

    return details;
  }

  /// WF-01 STEP 05: accept the latest submitted Staff inspection report.
  ///
  /// Report version is supplied by the authoritative server snapshot.
  /// No client-side workflow mutation or automatic retry is performed.
  Future<CrabLotInspectionDetails> reviewCrabLotInspectionReport(
    String token,
    String lotId,
    String reportId,
    ReviewCrabLotInspectionReportRequest request,
  ) async {
    if (!_isWf01StaffInspectionGuid(lotId) ||
        !_isWf01StaffInspectionGuid(reportId) ||
        request.expectedReportVersion < 0 ||
        request.expectedReportVersion >= 9007199254740991 ||
        (request.reviewNotes?.length ?? 0) > 2000) {
      throw ArgumentError('Invalid inspection review request.');
    }

    final details = await _postWf01StaffInspection(
      token,
      lotId,
      'reports/${Uri.encodeComponent(reportId)}/review',
      request.toJson(),
    );

    final assignment = details.assignment;
    final report = details.latestReport;
    final accepted = request.action == CrabLotInspectionReviewAction.accept;

    if (assignment == null ||
        report == null ||
        assignment.inspectionMode != 'StaffInspection' ||
        assignment.status != (accepted ? 'Completed' : 'Assigned') ||
        report.id.toLowerCase() != reportId.toLowerCase() ||
        report.inspectionAssignmentId != assignment.id ||
        report.inspectorUserId != assignment.inspectorUserId ||
        report.status != (accepted ? 'Accepted' : 'ChangesRequested') ||
        report.reviewedByUserId != assignment.responsibleManagerId ||
        report.reviewedAt == null ||
        report.concurrencyVersion != request.expectedReportVersion + 1) {
      throw const FormatException(
        'Unverified Staff inspection review response.',
      );
    }

    final matchingReports = details.reports
        .where((item) => item.id == report.id)
        .toList(growable: false);

    if (matchingReports.length != 1 ||
        matchingReports.single.status != report.status ||
        matchingReports.single.concurrencyVersion !=
            report.concurrencyVersion ||
        matchingReports.single.result != report.result ||
        matchingReports.single.revisionNumber != report.revisionNumber) {
      throw const FormatException(
        'Inconsistent accepted inspection report history.',
      );
    }

    final expectedStatuses = !accepted
        ? const {'Pending', 'Inspecting'}
        : report.result == CrabLotInspectionResult.good
            ? const {'PendingStocking', 'Allocating'}
            : const {'Cancelled'};

    if (!expectedStatuses.contains(details.crabLotStatus)) {
      throw const FormatException(
        'Unexpected Staff inspection workflow transition.',
      );
    }

    return details;
  }

  /// Strict authenticated transport for STEP 05 mutations.
  ///
  /// Mutation responses are not a substitute for an authoritative read.
  Future<CrabLotInspectionDetails> _postWf01StaffInspection(
    String token,
    String lotId,
    String actionPath,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse(
      '${AppEnv.cloudApiUrl}/api/crab-lots/'
      '${Uri.encodeComponent(lotId)}/inspections/$actionPath',
    );

    final httpRequest = http.Request('POST', uri)
      ..followRedirects = false
      ..headers.addAll({
        ...authHeaders(token),
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode(payload);

    final response =
        await _client.send(httpRequest).then(http.Response.fromStream);

    final details = CrabLotInspectionDetails.fromJson(
      _parseWf01InspectionData(response),
    );

    if (details.crabLotId.toLowerCase() != lotId.toLowerCase()) {
      throw const FormatException(
        'Staff inspection response lot mismatch.',
      );
    }

    return details;
  }

  bool _isWf01StaffInspectionGuid(String value) {
    final guid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
      r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    return guid.hasMatch(value) &&
        value != '00000000-0000-0000-0000-000000000000';
  }

  /// Dedicated strict envelope parser for WF-01 inspection endpoints.
  /// Existing shared parsers remain unchanged for other modules.
  Map<String, dynamic> _parseWf01InspectionData(
    http.Response response,
  ) {
    final body = _decode(response);

    if (response.statusCode != 200 || _isApiFailure(response, body)) {
      throw CloudApiException(
        _errorMessage(body) ??
            'Inspection request failed (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final data = body['data'];

    if (body['success'] != true ||
        data is! Map<String, dynamic> ||
        data.isEmpty) {
      throw const FormatException(
        'Invalid inspection response envelope.',
      );
    }

    return data;
  }

  Future<FarmingBatchRecord> updateCrabLot(
    String token,
    String lotId, {
    String? name,
    DateTime? importDate,
    int? quantity,
    String? supplierName,
    String? notes,
    String? transportationMethod,
    String? otherTransportationMethod,
    double? totalWeightKg,
    double? weightMinGram,
    double? weightMaxGram,
    double? unitPriceVndPerKg,
    double? shippingCostVnd,
    double? otherCostVnd,
    String? condition,
    int? deadOnArrival,
    String? status,
    List<String>? farmingAreaIds,
  }) async {
    // Workflow transitions belong to dedicated WF-01 operations.
    // Keep the parameter for source compatibility, but never send it.
    if (status != null) {
      throw ArgumentError(
        'Workflow status cannot be changed by generic lot update.',
      );
    }

    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$lotId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        if (farmingAreaIds != null) 'farmingAreaIds': farmingAreaIds,
        if (name != null) 'name': name,
        if (importDate != null)
          'importDate': importDate.toUtc().toIso8601String(),
        if (quantity != null) 'quantity': quantity,
        if (supplierName != null) 'supplierName': supplierName,
        if (notes != null) 'notes': notes,
        if (transportationMethod != null)
          'transportationMethod': transportationMethod,
        if (otherTransportationMethod != null)
          'otherTransportationMethod': otherTransportationMethod,
        if (totalWeightKg != null) 'totalWeightKg': totalWeightKg,
        if (weightMinGram != null) 'weightMinGram': weightMinGram,
        if (weightMaxGram != null) 'weightMaxGram': weightMaxGram,
        if (unitPriceVndPerKg != null) 'unitPriceVndPerKg': unitPriceVndPerKg,
        if (shippingCostVnd != null) 'shippingCostVnd': shippingCostVnd,
        if (otherCostVnd != null) 'otherCostVnd': otherCostVnd,
        if (condition != null) 'condition': condition,
        if (deadOnArrival != null) 'deadOnArrival': deadOnArrival,
      }),
    );
    return _parseSingle(res, 'batch', FarmingBatchRecord.fromJson);
  }

  Future<List<FarmingBatchRecord>> fetchBatches(String token, String boxId) =>
      fetchCrabLots(token);

  Future<List<FarmingBatchRecord>> fetchBatchesByRow(
    String token,
    String rowId,
  ) =>
      fetchCrabLots(token);

  Future<List<FarmingBatchRecord>> createBatchesBulk(
    String token,
    String rowId, {
    required List<String> boxIds,
    required DateTime startDate,
    required DateTime expectedHarvestDate,
    int initialQuantity = 0,
    bool startNow = true,
    String status = 'active',
  }) async {
    final lot = await createBatch(
      token,
      boxIds.isNotEmpty ? boxIds.first : rowId,
      startDate: startDate,
      expectedHarvestDate: expectedHarvestDate,
      initialQuantity: initialQuantity,
      status: status,
      startNow: startNow,
    );
    return [lot];
  }

  Future<String> fetchNextLotCode(String token, {DateTime? importDate}) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/next-code').replace(
      queryParameters: importDate == null
          ? null
          : {'importDate': importDate.toUtc().toIso8601String()},
    );
    final res = await _client.get(uri, headers: authHeaders(token));
    final body = _decode(res);
    if (_isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Không lấy được mã lô',
        statusCode: res.statusCode,
      );
    }
    final data = _dataOf(body);
    if (data is Map) {
      final rawCode = data['code'] ?? data['Code'];

      if (rawCode is String) {
        final code = rawCode.trim();

        if (code.isNotEmpty && code.length <= 32) {
          return code;
        }
      }
    }
    throw CloudApiException(
      'API kh\u00F4ng tr\u1EA3 v\u1EC1 m\u00E3 l\u00F4 d\u1EF1 ki\u1EBFn h\u1EE3p l\u1EC7.',
    );
  }

  Future<FarmingBatchRecord> createCrabLot(
    String token, {
    String? farmingAreaId,
    List<String>? farmingAreaIds,
    Map<String, int>? areaPlan,
    required String name,
    required DateTime importDate,
    required int quantity,
    String? lotCode,
    String? supplierName,
    double? totalWeightKg,
    double? weightMinGram,
    double? weightMaxGram,
    double? unitPriceVndPerKg,
    double? shippingCostVnd,
    double? otherCostVnd,
    String condition = 'Good',
    int deadOnArrival = 0,
    String? notes,
    String? transportationMethod,
    String? otherTransportationMethod,
    String? idempotencyKey,
    List<String>? temporaryAttachmentIds,
    Future<void> Function(Map<String, dynamic>)? beforeSend,
  }) async {
    if (farmingAreaId != null && farmingAreaIds != null) {
      throw ArgumentError(
        'Specify farmingAreaId or farmingAreaIds, not both.',
      );
    }

    bool invalidAreaId(String id) =>
        id.isEmpty || id == '00000000-0000-0000-0000-000000000000';

    final singleAreaId = farmingAreaId?.trim();

    if (singleAreaId != null && invalidAreaId(singleAreaId)) {
      throw ArgumentError('Invalid farmingAreaId.');
    }

    final normalizedAreaIds =
        farmingAreaIds?.map((id) => id.trim()).toList(growable: false);

    if (normalizedAreaIds != null &&
        (normalizedAreaIds.isEmpty || normalizedAreaIds.any(invalidAreaId))) {
      throw ArgumentError('Invalid farmingAreaIds.');
    }

    final distinctAreaIds = normalizedAreaIds == null
        ? null
        : {
            for (final id in normalizedAreaIds) id.toLowerCase(): id,
          }.values.toList(growable: false);

    final payload = <String, dynamic>{
        'name': name,
        if (temporaryAttachmentIds != null)
          'temporaryAttachmentIds': temporaryAttachmentIds,
        if (singleAreaId != null) 'farmingAreaId': singleAreaId,
        if (distinctAreaIds != null) 'farmingAreaIds': distinctAreaIds,
        if (areaPlan != null) 'areaPlan': [
          for (final e in areaPlan.entries)
            if (e.value > 0) {'farmingAreaId': e.key, 'quantity': e.value},
        ],
        'importDate': importDate.toUtc().toIso8601String(),
        'quantity': quantity,
        if (lotCode != null && lotCode.isNotEmpty) 'lotCode': lotCode,
        if (supplierName != null && supplierName.isNotEmpty)
          'supplierName': supplierName,
        if (totalWeightKg != null) 'totalWeightKg': totalWeightKg,
        if (weightMinGram != null) 'weightMinGram': weightMinGram,
        if (weightMaxGram != null) 'weightMaxGram': weightMaxGram,
        if (unitPriceVndPerKg != null) 'unitPriceVndPerKg': unitPriceVndPerKg,
        if (shippingCostVnd != null) 'shippingCostVnd': shippingCostVnd,
        if (otherCostVnd != null) 'otherCostVnd': otherCostVnd,
        'condition': condition,
        'deadOnArrival': deadOnArrival,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        if (transportationMethod != null)
          'transportationMethod': transportationMethod,
        if (otherTransportationMethod != null)
          'otherTransportationMethod': otherTransportationMethod,
      };
    if (beforeSend != null) await beforeSend(payload);
    return postCrabLotPayload(token, idempotencyKey, payload);
  }

  Future<FarmingBatchRecord> postCrabLotPayload(
    String token, String? key, Map<String, dynamic> payload,
  ) async {
    final res = await _client.post(
      Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots'),
      headers: {
        ...authHeaders(token),
        'Content-Type': 'application/json',
        if (key != null) 'Idempotency-Key': key,
      },
      body: jsonEncode(payload),
    );
    return _parseSingle(res, 'batch', FarmingBatchRecord.fromJson);
  }

  Future<FarmingBatchRecord> createBatch(
    String token,
    String boxId, {
    String? batchCode,
    required DateTime startDate,
    DateTime? expectedHarvestDate,
    int initialQuantity = 0,
    int currentQuantity = 0,
    String status = 'active',
    bool startNow = false,
  }) async {
    final name = (batchCode != null && batchCode.isNotEmpty)
        ? batchCode
        : 'Lô nhập ${_dateOnly(startDate)}';
    return createCrabLot(
      token,
      name: name,
      importDate: startDate,
      quantity: initialQuantity > 0 ? initialQuantity : 1,
      lotCode: (batchCode != null && batchCode.isNotEmpty) ? batchCode : null,
      notes: expectedHarvestDate != null
          ? 'Dự kiến thu: ${_dateOnly(expectedHarvestDate)}'
          : null,
    );
  }

  Future<FarmingBatchRecord> updateBatch(
    String token,
    String batchId, {
    required String batchCode,
    required DateTime startDate,
    DateTime? expectedHarvestDate,
    DateTime? actualHarvestDate,
    required int initialQuantity,
    required int currentQuantity,
    required String status,
    bool startNow = false,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$batchId');
    final notes = [
      if (status.isNotEmpty) 'status=$status',
      if (expectedHarvestDate != null)
        'harvest=${_dateOnly(expectedHarvestDate)}',
      if (actualHarvestDate != null) 'actual=${_dateOnly(actualHarvestDate)}',
    ].join('; ');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'notes': notes.isEmpty ? null : notes,
      }),
    );
    return _parseSingle(res, 'batch', FarmingBatchRecord.fromJson);
  }

  Future<FarmingBatchRecord> closeCrabLot(
    String token,
    String lotId, {
    required String disposition,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$lotId/close');
    final res = await _client.post(uri,
        headers: {...authHeaders(token), 'Content-Type': 'application/json'},
        body: jsonEncode({'disposition': disposition}));
    return _parseSingle(res, 'batch', FarmingBatchRecord.fromJson);
  }

  Future<void> softDeleteBatch(String token, String batchId, String reason) async {
    final res = await _client.post(
      Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/${Uri.encodeComponent(batchId)}/soft-delete'),
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason}),
    );
    _ensureOk(res);
  }

  Future<void> deleteBatch(String token, String batchId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$batchId');
    final res = await _client.delete(uri, headers: authHeaders(token));
    _ensureOk(res);
  }

  Future<List<BatchCrabRecord>> fetchBatchCrabs(
      String token, String batchId) async {
    final all = await _fetchAllCrabs(token);
    return all
        .where((c) => c.batchId == batchId)
        .map(
          (c) => BatchCrabRecord(
            id: c.id,
            batchId: c.batchId,
            crabCode: c.crabCode,
            gender: c.gender,
            weight: c.weight,
            shellWidth: c.shellWidth,
            status: c.status,
          ),
        )
        .toList();
  }

  Future<BatchCrabRecord> createBatchCrab(
    String token,
    String batchId, {
    String? crabCode,
    String gender = 'unknown',
    double? weight,
    double? shellWidth,
    String status = 'alive',
    String? boxId,
    String? farmingAreaId,
  }) {
    return createBatchCrabExtended(
      token,
      batchId,
      crabCode: crabCode,
      gender: gender,
      weight: weight,
      shellWidth: shellWidth,
      status: status,
      boxId: boxId,
      farmingAreaId: farmingAreaId,
    );
  }

  Future<BatchCrabRecord> updateBatchCrab(
    String token,
    String crabId, {
    required String crabCode,
    required String gender,
    double? weight,
    double? shellWidth,
    required String status,
  }) {
    return updateBatchCrabExtended(
      token,
      crabId,
      crabCode: crabCode,
      gender: gender,
      weight: weight,
      shellWidth: shellWidth,
      status: status,
    );
  }

  Future<void> recoverMissingCrab(
    String token,
    String crabId, {
    required String boxId,
    required String reason,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/recover');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'boxId': boxId, 'reason': reason}),
    );
    _ensureOk(res);
  }

  Future<void> deleteBatchCrab(String token, String crabId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId');
    final res = await _client.delete(uri, headers: authHeaders(token));
    _ensureOk(res);
  }

  Future<void> transferCrab(
    String token, {
    required String crabId,
    required String destinationBoxId,
    String? sourceBoxId,
    String? notes,
    String? targetFarmAreaId,
    String? targetRowId,
    String? reasonCode,
    String? reasonText,
    String? note,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/allocations/transfer');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'crabId': crabId,
        'destinationBoxId': destinationBoxId,
        'targetBoxId': destinationBoxId,
        if (sourceBoxId != null && sourceBoxId.isNotEmpty)
          'sourceBoxId': sourceBoxId,
        if (targetFarmAreaId != null && targetFarmAreaId.isNotEmpty)
          'targetFarmAreaId': targetFarmAreaId,
        if (targetRowId != null && targetRowId.isNotEmpty)
          'targetRowId': targetRowId,
        if (reasonCode != null && reasonCode.isNotEmpty)
          'reasonCode': reasonCode,
        if (reasonText != null && reasonText.isNotEmpty)
          'reasonText': reasonText,
        if (note != null && note.isNotEmpty) 'note': note,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      }),
    );
    _ensureOk(res);
  }

  // ── Tab "Ăn & Vận động" ───────────────────────────────────────────────

  /// `GET /api/operations/crab/{crabId}/feeding-activity?from&to&page&limit`
  Future<CrabFeedingActivityData> fetchCrabFeedingActivity(
    String token,
    String crabId, {
    required DateTime from,
    required DateTime to,
    int page = 1,
    int limit = 10,
  }) async {
    final uri = Uri.parse(
      '${AppEnv.cloudApiUrl}/api/operations/crab/$crabId/feeding-activity',
    ).replace(queryParameters: {
      'from': from.toUtc().toIso8601String(),
      'to': to.toUtc().toIso8601String(),
      'page': '$page',
      'limit': '$limit',
    });
    final res = await _client.get(uri, headers: authHeaders(token));
    _ensureOk(res);
    final body = _decode(res);
    return CrabFeedingActivityData.fromJson(_asMap(_dataOf(body) ?? body));
  }

  /// `POST /api/operations` với type=feeding gắn crabId + boxId.
  Future<FeedingEvent> createFeedingEvent(
    String token, {
    required String crabId,
    required String boxId,
    required NewFeedingInput input,
    String? operatorName,
    String? locationLabel,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/operations');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'type': 'feeding',
        'crabIds': [crabId],
        if (boxId.isNotEmpty) 'boxIds': [boxId],
        'foodType': input.foodType,
        'quantity': input.servedGram,
        'unit': 'g',
        if (input.eatenGram != null) 'eatenQuantity': input.eatenGram,
        if (input.activityBefore != null)
          'activityBefore': input.activityBefore,
        if (input.activityAfter != null) 'activityAfter': input.activityAfter,
        if (input.cameraId != null && input.cameraId!.isNotEmpty)
          'cameraId': input.cameraId,
        'notes': input.note ?? '',
        if (input.photoUrls.isNotEmpty) 'photoUrls': input.photoUrls,
        'timestamp': input.time.toUtc().toIso8601String(),
        if (operatorName != null && operatorName.isNotEmpty)
          'operatorName': operatorName,
        'source': 'manual',
        if (locationLabel != null && locationLabel.isNotEmpty)
          'locationLabel': locationLabel,
      }),
    );
    _ensureOk(res);
    final body = _decode(res);
    return FeedingEvent.fromJson(_asMap(_dataOf(body) ?? body));
  }

  /// `PUT /api/operations/{id}` — chỉ sửa ghi chú (BE giới hạn 24h, có audit UpdatedAt).
  Future<FeedingEvent> updateFeedingNote(
    String token,
    String operationId,
    String note,
  ) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/operations/$operationId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'notes': note}),
    );
    _ensureOk(res);
    final body = _decode(res);
    return FeedingEvent.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<List<CrabManagementListItem>> _fetchAllCrabs(
    String token, {
    String? farmId,
    String? lotId,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs').replace(
      queryParameters: {
        if (lotId != null) 'crabLotId': lotId,
        'page': '1',
        'pageSize': '0',
        if (farmId != null && farmId.isNotEmpty) 'farmingAreaId': farmId,
      },
    );
    final res = await _client.get(
      uri,
      headers: authHeaders(token, farmId: farmId),
    );
    return _parseList(res, 'items', CrabManagementListItem.fromJson);
  }

  Future<List<CrabManagementListItem>> fetchPlacedCrabsForLot(
    String token, String lotId, {String? areaId}
  ) => _fetchAllCrabs(token, farmId: areaId, lotId: lotId);

  // The server scopes an unfiltered request to the manager's assigned areas.
  Future<List<CrabManagementListItem>> fetchCrabManagementList(String token,
          {String? areaId}) =>
      _fetchAllCrabs(token, farmId: areaId);

  Future<
      ({
        CrabManagementSummaryDto summary,
        List<CrabManagementListItem> crabs
      })> fetchFarmCrabs(String token, String farmId) async {
    var crabs = await _fetchAllCrabs(token, farmId: farmId);
    final rows = await fetchAllRows(
      token,
      areaId: farmId.isEmpty ? null : farmId,
    );
    final boxes = await fetchAllBoxes(
      token,
      areaId: farmId.isEmpty ? null : farmId,
    );
    final rowById = {for (final r in rows) r.id: r};
    final boxById = {for (final b in boxes) b.id: b};
    crabs = [
      for (final c in crabs) _withRowFromBox(c, rowById, boxById),
    ];
    if (farmId.isNotEmpty) {
      crabs = crabs.where((c) => c.areaId == farmId).toList();
    }
    final lots = await fetchCrabLots(token);
    final lotCodes = {for (final l in lots) l.id: l.batchCode};
    crabs = crabs
        .map(
          (c) => CrabManagementListItem(
            id: c.id,
            batchId: c.batchId,
            batchCode: lotCodes[c.batchId] ?? c.batchCode,
            boxId: c.boxId,
            boxCode: c.boxCode,
            rowId: c.rowId,
            rowCode: c.rowCode,
            rowName: c.rowName,
            areaId: c.areaId,
            areaCode: c.areaCode,
            areaName: c.areaName,
            crabCode: c.crabCode,
            gender: c.gender,
            weight: c.weight,
            shellWidth: c.shellWidth,
            shellLength: c.shellLength,
            status: c.status,
            rawStatus: c.rawStatus,
            moltCount: c.moltCount,
            lastMoltDate: c.lastMoltDate,
            healthStatus: c.healthStatus,
            growthStage: c.growthStage,
            profileNote: c.profileNote,
            batchStartDate: c.batchStartDate,
            stockedAt: c.stockedAt,
            updatedAt: c.updatedAt,
            moltingStartedAt: c.moltingStartedAt,
          ),
        )
        .toList();
    final dead = crabs.where((c) => c.status == 'dead').length;
    final molting = crabs
        .where((c) =>
            c.status == 'molting' ||
            (c.healthStatus ?? '').toLowerCase().contains('molt'))
        .length;
    final harvested = crabs
        .where((c) => c.status == 'harvested' || c.status == 'sold')
        .length;
    final ready = crabs.where((c) {
      final g = (c.growthStage ?? '').toLowerCase();
      return g.contains('harvest') &&
          c.status != 'harvested' &&
          c.status != 'sold' &&
          c.status != 'dead';
    }).length;
    final alive = crabs.length - dead - harvested;
    return (
      summary: CrabManagementSummaryDto(
        total: crabs.length,
        alive: alive,
        dead: dead,
        molting: molting,
        readyHarvest: ready,
      ),
      crabs: crabs,
    );
  }

  Future<CrabProfile> fetchCrabProfile(String token, String crabId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/profile');
    final res = await _client.get(uri, headers: authHeaders(token));
    _ensureOk(res);
    final body = _decode(res);
    return CrabProfile.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<Map<String, dynamic>> fetchCrabDetail(
      String token, String crabId) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId');
    final res = await _client.get(uri, headers: authHeaders(token));
    _ensureOk(res);
    final body = _decode(res);
    final data = _asMap(_dataOf(body) ?? body);
    List<dynamic> molts = const [];
    try {
      final moltUri =
          Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/moltings');
      final moltRes = await _client.get(moltUri, headers: authHeaders(token));
      if (moltRes.statusCode >= 200 && moltRes.statusCode < 300) {
        molts = _itemsOf(_decode(moltRes));
      }
    } catch (_) {}
    return {
      ...data,
      'moltLogs': molts.whereType<Map>().map((m) {
        final map = Map<String, dynamic>.from(m);
        return {
          'id': map['id'] ?? map['Id'],
          'moltDate': map['moltTime'] ?? map['MoltTime'],
          'condition': map['result'] ?? map['Result'] ?? 'normal',
          'note': map['notes'] ?? map['Notes'],
          'photoUrls': map['photoUrls'] ?? map['PhotoUrls'] ?? const [],
        };
      }).toList(),
    };
  }

  Future<void> recordCrabHealth(
    String token,
    String crabId, {
    double? weight,
    double? shellWidth,
    String? shellStatus,
    String? diseaseStatus,
    DateTime? recordedAt,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'weightGram': weight,
        'isAlive': true,
        if (shellStatus != null || diseaseStatus != null)
          'moltingStage': [shellStatus, diseaseStatus]
              .whereType<String>()
              .where((s) => s.isNotEmpty)
              .join(' — '),
      }),
    );
    _ensureOk(res);
  }

  Future<CrabGrowthMoltData> fetchCrabGrowthMolt(
    String token,
    String crabId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/growth-molt')
        .replace(
      queryParameters: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
      },
    );
    final res = await _client.get(uri, headers: authHeaders(token));
    _ensureOk(res);
    final body = _decode(res);
    return CrabGrowthMoltData.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<CrabLifecyclePage> fetchCrabLifecycleEvents(
    String token,
    String crabId, {
    DateTime? from,
    DateTime? to,
    String? eventType,
    String? search,
    String? sort,
    int skip = 0,
    int take = 20,
  }) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/lifecycle-events')
            .replace(
      queryParameters: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        if (eventType != null && eventType.isNotEmpty) 'eventType': eventType,
        if (search != null && search.isNotEmpty) 'search': search,
        if (sort != null && sort.isNotEmpty) 'sort': sort,
        'skip': '$skip',
        'take': '$take',
      },
    );
    final res = await _client.get(uri, headers: authHeaders(token));
    _ensureOk(res);
    final body = _decode(res);
    return CrabLifecyclePage.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<GrowthMeasurement> recordCrabWeight(
    String token,
    String crabId, {
    required DateTime measuredAt,
    required double weightGram,
    double? shellWidthMm,
    double? shellLengthMm,
    String? notes,
    String? recordedByName,
    List<String> photoUrls = const [],
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/weights');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'measuredAt': measuredAt.toUtc().toIso8601String(),
        'weightGram': weightGram,
        if (shellWidthMm != null) 'carapaceWidthMm': shellWidthMm,
        if (shellLengthMm != null) 'carapaceLengthMm': shellLengthMm,
        if (notes != null) 'notes': notes,
        if (recordedByName != null && recordedByName.isNotEmpty)
          'recordedByName': recordedByName,
        if (photoUrls.isNotEmpty) 'photoUrls': photoUrls,
        'source': 'manual',
      }),
    );
    _ensureOk(res);
    final body = _decode(res);
    return GrowthMeasurement.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<GrowthMeasurement> updateCrabWeightNote(
    String token,
    String crabId,
    String weightId,
    String note,
  ) async {
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/weights/$weightId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'notes': note}),
    );
    _ensureOk(res);
    final body = _decode(res);
    return GrowthMeasurement.fromJson(_asMap(_dataOf(body) ?? body));
  }

  Future<String?> recordCrabMolt(
    String token,
    String crabId, {
    required String moltDate,
    required int moltNumber,
    String condition = 'success',
    String? note,
    String? boxId,
    DateTime? startedAt,
    DateTime? completedAt,
    double? weightBeforeGram,
    double? weightAfterGram,
    double? shellWidthBeforeMm,
    double? shellLengthBeforeMm,
    double? shellWidthAfterMm,
    double? shellLengthAfterMm,
    String? cameraId,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId/moltings');
    final at = DateTime.tryParse(moltDate)?.toUtc().toIso8601String() ??
        (completedAt ?? startedAt)?.toUtc().toIso8601String();
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'crabId': crabId,
        if (at != null) 'moltTime': at,
        if (boxId != null && boxId.isNotEmpty) 'boxId': boxId,
        'result': condition,
        'source': 'desktop',
        if (note != null) 'notes': note,
        if (startedAt != null) 'startedAt': startedAt.toUtc().toIso8601String(),
        if (completedAt != null)
          'completedAt': completedAt.toUtc().toIso8601String(),
        if (weightBeforeGram != null) 'weightBeforeGram': weightBeforeGram,
        if (weightAfterGram != null) 'weightAfterGram': weightAfterGram,
        if (shellWidthBeforeMm != null)
          'shellWidthBeforeMm': shellWidthBeforeMm,
        if (shellLengthBeforeMm != null)
          'shellLengthBeforeMm': shellLengthBeforeMm,
        if (shellWidthAfterMm != null) 'shellWidthAfterMm': shellWidthAfterMm,
        if (shellLengthAfterMm != null)
          'shellLengthAfterMm': shellLengthAfterMm,
        if (cameraId != null && cameraId.isNotEmpty) 'cameraId': cameraId,
      }),
    );
    _ensureOk(res);
    final data = _asMap(_dataOf(_decode(res)) ?? _decode(res));
    final id = (data['id'] ?? data['Id'])?.toString();
    return id != null && id.isNotEmpty ? id : null;
  }

  Future<BatchCrabRecord> updateBatchCrabExtended(
    String token,
    String crabId, {
    required String crabCode,
    required String gender,
    double? weight,
    double? shellWidth,
    double? shellLength,
    required String status,
    String? healthStatus,
    String? growthStage,
    String? profileNote,
    int? moltCount,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'weightGram': weight,
        'isAlive': status.toLowerCase() != 'dead',
        'moltingStage': healthStatus ?? growthStage,
        if (shellWidth != null) 'carapaceWidthMm': shellWidth,
        if (shellLength != null) 'carapaceLengthMm': shellLength,
        if (profileNote != null) 'notes': profileNote,
        'gender': gender,
      }),
    );
    return _parseSingle(res, 'crab', BatchCrabRecord.fromJson);
  }

  /// Chỉ cập nhật hồ sơ cơ bản — không ghi đè cân nặng / kích thước / hộp.
  Future<void> updateCrabProfile(
    String token,
    String crabId, {
    required String gender,
    required String crabType,
    required String growthStage,
    required String condition,
    required String notes,
    bool isAlive = true,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/$crabId');
    final res = await _client.put(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'gender': gender,
        'crabType': crabType,
        'moltingStage': growthStage,
        'condition': condition,
        'notes': notes,
        'isAlive': isAlive,
      }),
    );
    _ensureOk(res);
  }

  Future<BatchCrabRecord> createBatchCrabExtended(
    String token,
    String batchId, {
    String? crabCode,
    String gender = 'unknown',
    double? weight,
    double? shellWidth,
    String status = 'alive',
    String? healthStatus,
    String? growthStage,
    String? profileNote,
    String? boxId,
    String? farmingAreaId,
    String? farmingRowId,
    String? crabType,
    String? initialCondition,
    String? condition,
    DateTime? stockedAt,
    List<String>? imageUrls,
    double? carapaceLengthMm,
  }) async {
    final hasBox = boxId != null && boxId.isNotEmpty;
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'crabLotId': batchId,
        if (hasBox) 'boxId': boxId,
        if (farmingAreaId != null && farmingAreaId.isNotEmpty)
          'farmingAreaId': farmingAreaId,
        if (farmingRowId != null && farmingRowId.isNotEmpty)
          'farmingRowId': farmingRowId,
        'autoAssignEmptyBox': !hasBox,
        if (crabCode != null && crabCode.isNotEmpty) 'tag': crabCode,
        'gender': gender,
        if (weight != null) 'weightGram': weight,
        if (weight != null) 'initialWeightGram': weight,
        if (shellWidth != null) 'carapaceWidthMm': shellWidth,
        if (carapaceLengthMm != null) 'carapaceLengthMm': carapaceLengthMm,
        if (profileNote != null && profileNote.isNotEmpty) 'notes': profileNote,
        if (crabType != null && crabType.isNotEmpty) 'crabType': crabType,
        if (initialCondition != null && initialCondition.isNotEmpty)
          'initialCondition': initialCondition,
        if (condition != null && condition.isNotEmpty) 'condition': condition,
        if (stockedAt != null) 'stockedAt': stockedAt.toUtc().toIso8601String(),
        if (imageUrls != null && imageUrls.isNotEmpty) 'imageUrls': imageUrls,
      }),
    );
    return _parseSingle(res, 'crab', BatchCrabRecord.fromJson);
  }

  Future<int> createCrabsBulk(
    String token, {
    required String batchId,
    String? farmingAreaId,
    String? farmingRowId,
    String? crabType,
    String? condition,
    String? initialCondition,
    DateTime? stockedAt,
    required List<Map<String, dynamic>> items,
  }) async {
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/bulk');
    final res = await _client.post(
      uri,
      headers: {...authHeaders(token), 'Content-Type': 'application/json'},
      body: jsonEncode({
        'crabLotId': batchId,
        if (farmingAreaId != null && farmingAreaId.isNotEmpty)
          'farmingAreaId': farmingAreaId,
        if (farmingRowId != null && farmingRowId.isNotEmpty)
          'farmingRowId': farmingRowId,
        if (crabType != null && crabType.isNotEmpty) 'crabType': crabType,
        if (condition != null && condition.isNotEmpty) 'condition': condition,
        if (initialCondition != null && initialCondition.isNotEmpty)
          'initialCondition': initialCondition,
        if (stockedAt != null) 'stockedAt': stockedAt.toUtc().toIso8601String(),
        'items': items,
      }),
    );
    _ensureOk(res);
    final body = _decode(res);
    final data = _dataOf(body);
    if (data is Map) {
      final n = data['createdCount'] ?? data['CreatedCount'];
      if (n is num) return n.toInt();
      final crabs = data['crabs'] ?? data['Crabs'];
      if (crabs is List) return crabs.length;
    }
    return items.length;
  }

  /// POST /api/crabs/images — field `files`. Returns public URLs for CreateCrab.imageUrls.
  Future<List<String>> uploadCrabImages(
    String token,
    List<String> filePaths,
  ) async {
    if (filePaths.isEmpty) return const [];
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crabs/images');
    return _uploadImageFiles(token, uri, filePaths);
  }

  /// POST /api/crab-lots/{id}/images — lưu Drive CrabSense/CrabLots/{id}/, URL ghi DB.
  Future<void> removeTemporaryLotImage(String token, String id) async {
    final response = await _client.delete(
      Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/temporary-images/$id'),
      headers: authHeaders(token),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CloudApiException('Không xóa được ảnh tạm.',
          statusCode: response.statusCode);
    }
  }

  Future<String> uploadTemporaryLotImage(String token, String path) async {
    final request = http.MultipartRequest('POST',
        Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/temporary-images'));
    request.headers.addAll(authHeaders(token));
    request.files.add(await http.MultipartFile.fromPath('file', path));
    final response =
        await http.Response.fromStream(await _client.send(request));
    final body = _decode(response);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        _isApiFailure(response, body)) {
      throw CloudApiException(_errorMessage(body) ?? 'Không tải được ảnh',
          statusCode: response.statusCode);
    }
    final id = (body['data'] ?? body['Data'])?.toString();
    if (id == null || id.isEmpty)
      throw const FormatException('Thiếu mã ảnh tạm.');
    return id;
  }

  Future<List<String>> uploadLotImages(
    String token,
    String lotId,
    List<String> filePaths,
  ) async {
    if (filePaths.isEmpty) return const [];
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/crab-lots/$lotId/images');
    return _uploadImageFiles(token, uri, filePaths);
  }

  /// POST /api/moltings/{id}/images — {khu}/{dãy}/{hộp}/{cua}/LotXac/{ngày}.
  Future<List<String>> uploadMoltImages(
    String token,
    String moltingId,
    List<String> filePaths,
  ) async {
    if (filePaths.isEmpty) return const [];
    final uri =
        Uri.parse('${AppEnv.cloudApiUrl}/api/moltings/$moltingId/images');
    return _uploadImageFiles(token, uri, filePaths);
  }

  Future<List<String>> _uploadImageFiles(
    String token,
    Uri uri,
    List<String> filePaths,
  ) async {
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(authHeaders(token));
    for (final path in filePaths.take(10)) {
      req.files.add(await http.MultipartFile.fromPath('files', path));
    }
    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);
    final body = _decode(res);
    if (res.statusCode == 401) {
      throw CloudApiException('Phiên đăng nhập hết hạn', statusCode: 401);
    }
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        _isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Không tải được ảnh (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    final urls = <String>[];
    for (final item in _itemsOf(body).whereType<Map>()) {
      final url =
          (item['url'] ?? item['Url'] ?? item['shareLink'] ?? item['ShareLink'])
              ?.toString();
      if (url != null && url.isNotEmpty) urls.add(url);
    }
    if (urls.isEmpty && filePaths.isNotEmpty) {
      throw CloudApiException(
          'Upload ảnh thành công nhưng không nhận được URL');
    }
    return urls;
  }

  String? _dateOnly(DateTime? dt) {
    if (dt == null) return null;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  List<T> _parseList<T>(
    http.Response res,
    String listKey,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    final body = _decode(res);
    if (res.statusCode == 401) {
      throw CloudApiException('Phiên đăng nhập hết hạn', statusCode: 401);
    }
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        _isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Lỗi API (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    final items = _itemsOf(body);
    if (items.isNotEmpty) {
      return items
          .whereType<Map>()
          .map((e) => fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    final raw = body[listKey];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  T _parseSingle<T>(
    http.Response res,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    final body = _decode(res);
    if (res.statusCode == 401) {
      throw CloudApiException('Phiên đăng nhập hết hạn', statusCode: 401);
    }
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        _isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Thao tác thất bại (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    final data = _dataOf(body);
    final raw = data is Map ? data : body[key];
    if (raw is! Map) throw CloudApiException('Phản hồi thiếu $key');
    return fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<WaterTrendPoint>> fetchAreaSensorTrend(
    String token,
    String areaId, {
    int minutes = 30,
  }) async {
    try {
      final live = await fetchIotLive(token, farmingAreaId: areaId);
      if (live.isEmpty) return [];
      final data = AreaSensorLatestData.fromIotLive(areaId: areaId, live: live);
      final now = DateTime.now();
      double v(String key) {
        for (final m in data.metrics) {
          final t = (m.sensorType ?? '').toLowerCase();
          if (t.contains(key)) return m.value;
        }
        return 0;
      }

      return [
        WaterTrendPoint(
          xMinutes: 0,
          label:
              '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
          timestamp: now,
          ph: v('ph') == 0 ? 7.8 : v('ph'),
          temperature: v('temp') == 0 ? 28 : v('temp'),
          tds: v('tds') == 0 ? 400 : v('tds'),
          flow: v('flow') == 0 ? 1 : v('flow'),
          dissolvedOxygen: () {
            for (final m in data.metrics) {
              final t = (m.sensorType ?? '').toLowerCase();
              if (t == 'do' || t.contains('oxygen') || t.contains('oxy')) {
                return m.value;
              }
            }
            return null;
          }(),
        ),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<AreaSensorLatestData?> fetchAreaSensorLatest(
    String token,
    String areaId,
  ) async {
    try {
      final live = await fetchIotLive(token, farmingAreaId: areaId);
      if (live.isEmpty) return null;
      return AreaSensorLatestData.fromIotLive(areaId: areaId, live: live);
    } catch (_) {
      return null;
    }
  }

  Future<FarmDashboardOverview> fetchFarmDashboardOverview(
    String token,
    String farmId,
  ) async {
    if (farmId.isEmpty || farmId == 'default' || token.isEmpty) {
      throw CloudApiException('Chưa xác minh khu nuôi hoặc phiên đăng nhập.');
    }
    final uri = Uri.parse('${AppEnv.cloudApiUrl}/api/dashboard/overview')
        .replace(queryParameters: {'farmingAreaId': farmId});
    final res =
        await _client.get(uri, headers: authHeaders(token, farmId: farmId));
    _ensureOk(res);
    final body = _decode(res);
    final overview = _asMap(_dataOf(body));
    if (body['success'] != true || overview.isEmpty) {
      throw CloudApiException('Dữ liệu tổng quan không hợp lệ.');
    }
    // Only canonical business counters. Do not consume /metrics, old
    // aggregate assessment DTOs, or unqualified live-water snapshots.
    return FarmDashboardOverview.fromCrabSense(
      totalBoxes: dashboardCount(overview['totalBoxes']),
      totalCrabs: dashboardCount(overview['totalCrabs']),
      activeBoxes: dashboardCount(overview['activeBoxes']),
      openAlerts: dashboardCount(overview['openAlerts']),
      iotOnlinePercentage: null,
      primaryAreaId: farmId,
    );
  }

  Future<FeedManagementOverview> fetchFeedManagementOverview(
    String token,
    String farmId, {
    required int year,
    required int month,
    required int day,
  }) async {
    throw CloudApiException(
      'CrabSenseBE không có module thức ăn. Ghi cho ăn trong Nhật ký nuôi.',
    );
  }

  Future<void> completeFeedSchedule(
    String token,
    String farmId,
    String scheduleId,
  ) async {
    throw CloudApiException('CrabSenseBE không có lịch thức ăn.');
  }

  Future<void> createFeedSchedule(
    String token,
    String farmId, {
    required String batchId,
    required String date,
    required String time,
    required String feedName,
    required double portionKg,
    String repeatRule = 'Hàng ngày',
  }) async {
    throw CloudApiException('CrabSenseBE không có lịch thức ăn.');
  }

  Future<void> importFeedStock(
    String token,
    String farmId, {
    required String code,
    required double kg,
  }) async {
    throw CloudApiException('CrabSenseBE không có kho thức ăn.');
  }

  Future<void> exportFeedStock(
    String token,
    String farmId, {
    required String code,
    required double kg,
  }) async {
    throw CloudApiException('CrabSenseBE không có kho thức ăn.');
  }

  void _ensureOk(http.Response res) {
    if (res.statusCode == 401) {
      throw CloudApiException('Phiên đăng nhập hết hạn', statusCode: 401);
    }
    if (res.statusCode == 204) return;
    final body = _decode(res);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        _isApiFailure(res, body)) {
      throw CloudApiException(
        _errorMessage(body) ?? 'Xóa thất bại (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
  }
}

bool _hasGuid(String? id) {
  if (id == null) return false;
  final v = id.trim();
  return v.isNotEmpty && v != '00000000-0000-0000-0000-000000000000';
}

CrabManagementListItem _withRowFromBox(
  CrabManagementListItem c,
  Map<String, RowRecord> rowById,
  Map<String, BoxRecord> boxById,
) {
  final box = _hasGuid(c.boxId) ? boxById[c.boxId] : null;
  final row = _hasGuid(c.rowId)
      ? rowById[c.rowId]
      : (box == null ? null : rowById[box.rowId]);
  return CrabManagementListItem(
    id: c.id,
    batchId: c.batchId,
    batchCode: c.batchCode,
    boxId: c.boxId,
    boxCode: c.boxCode.isNotEmpty ? c.boxCode : (box?.boxCode ?? ''),
    rowId: _hasGuid(c.rowId) ? c.rowId : (row?.id ?? box?.rowId ?? ''),
    rowCode:
        c.rowCode.isNotEmpty ? c.rowCode : (row?.rowCode ?? box?.rowCode ?? ''),
    rowName:
        c.rowName.isNotEmpty ? c.rowName : (row?.rowName ?? box?.rowName ?? ''),
    areaId: _hasGuid(c.areaId) ? c.areaId : (row?.areaId ?? box?.areaId ?? ''),
    areaCode: c.areaCode.isNotEmpty ? c.areaCode : (box?.areaCode ?? ''),
    areaName: c.areaName.isNotEmpty
        ? c.areaName
        : (row?.areaName ?? box?.areaName ?? ''),
    crabCode: c.crabCode,
    gender: c.gender,
    weight: c.weight,
    shellWidth: c.shellWidth,
    shellLength: c.shellLength,
    status: c.status,
    rawStatus: c.rawStatus,
    moltCount: c.moltCount,
    lastMoltDate: c.lastMoltDate,
    healthStatus: c.healthStatus,
    growthStage: c.growthStage,
    profileNote: c.profileNote,
    batchStartDate: c.batchStartDate,
    stockedAt: c.stockedAt,
    updatedAt: c.updatedAt,
    moltingStartedAt: c.moltingStartedAt,
  );
}

/// WF-01 STEP 06: Manager stocking transport. Read errors never
/// establish absence. The service owns current scope and eligibility.
extension Wf01StockingCloudApi on CloudApiClient {
  Future<StockingReviewResult> reviewStockingSummary(
    String token,
    StockingReviewRequest request,
  ) async {
    final r = request.review;
    final id = r.currentSummaryMetadata!.summaryId;
    _requireStockingGuid(r.crabLotId);
    _requireStockingGuid(id);
    final operation = request.approve ? 'approve' : 'reject';
    final data = await _sendStockingRequest(token, 'POST',
        '/api/crab-lots/${Uri.encodeComponent(r.crabLotId)}/stocking/summary/${Uri.encodeComponent(id)}/$operation',
        payload: request.toJson());
    return StockingReviewResult.verify(_stockingObject(data), request);
  }

  // WF-01 STEP 08: read-only Manager summary monitoring.
  Future<CrabLotStockingSummaryReviewDto> fetchStockingSummaryReview(
    String token,
    String lotId,
  ) async {
    _requireStockingGuid(lotId);
    final data = await _sendStockingRequest(token, 'GET',
        '/api/crab-lots/${Uri.encodeComponent(lotId)}/stocking/summary');
    return CrabLotStockingSummaryReviewDto.fromJson(_stockingObject(data));
  }

  Future<CrabLotStockingSummaryHistoryDto> fetchStockingSummaryHistory(
    String token,
    String lotId,
  ) async {
    _requireStockingGuid(lotId);
    final data = await _sendStockingRequest(token, 'GET',
        '/api/crab-lots/${Uri.encodeComponent(lotId)}/stocking/summary/history');
    return CrabLotStockingSummaryHistoryDto.fromJson(_stockingObject(data));
  }

  Future<CrabLotStockingDetails> fetchCrabLotStockingDetails(
    String token,
    String lotId, {
    required String managerUserId,
    String? areaId,
  }) async {
    _requireStockingGuid(lotId);
    _requireStockingGuid(managerUserId);
    final data = await _sendStockingRequest(
      token,
      'GET',
      '/api/crab-lots/${Uri.encodeComponent(lotId)}/stocking${areaId == null ? "" : "?areaId=${Uri.encodeQueryComponent(areaId)}"}',
    );
    final details = CrabLotStockingDetails.fromJson(_stockingObject(data));
    if (!_stockingSameId(details.crabLotId, lotId) ||
        !_stockingSameId(details.assignment.assignedByUserId, managerUserId) ||
        !details.isResponsibleManager) {
      throw const FormatException('Stocking detail identity mismatch.');
    }
    return details;
  }

  Future<List<CrabLotStockingTask>> fetchCrabLotStockingTasks(
    String token, {
    required String managerUserId,
    String? lotId,
  }) async {
    _requireStockingGuid(managerUserId);
    if (lotId != null) _requireStockingGuid(lotId);
    final data = await _sendStockingRequest(
      token,
      'GET',
      lotId == null
          ? '/api/crab-lots/stocking-tasks'
          : '/api/crab-lots/stocking-tasks?lotId=${Uri.encodeQueryComponent(lotId)}',
    );
    if (data is! List) {
      throw const FormatException('Invalid stocking task collection.');
    }
    final tasks = <CrabLotStockingTask>[];
    final lotAreas = <String>{};
    final assignmentIds = <String>{};
    for (final item in data) {
      final task = CrabLotStockingTask.fromJson(_stockingObject(item));
      if (!task.isResponsibleManager ||
          !_stockingSameId(task.responsibleManagerId, managerUserId) ||
          !lotAreas.add('${task.crabLotId.toLowerCase()}:${task.farmingAreaId.toLowerCase()}') ||
          !assignmentIds.add(task.assignmentId.toLowerCase())) {
        throw const FormatException('Invalid or duplicate stocking task.');
      }
      if (lotId == null || _stockingSameId(task.crabLotId, lotId)) tasks.add(task);
    }
    return List<CrabLotStockingTask>.unmodifiable(tasks);
  }

  /// Context parameters verify the response only; they are not payload fields.
  Future<CrabLotStockingOperation> assignCrabLotStocking(
    String token,
    String lotId,
    AssignCrabLotStockingRequest request, {
    required String managerUserId,
    required String expectedInspectionReportId,
    required int expectedTargetQuantity,
    required String expectedLotCode,
  }) async {
    final error = CrabLotStockingValidator.validateAssignRequest(
      lotId: lotId,
      request: request,
    );
    if (error != null) throw ArgumentError(error);
    _requireStockingGuid(managerUserId);
    _requireStockingGuid(expectedInspectionReportId);
    if (expectedLotCode.trim().isEmpty ||
        CrabLotStockingValidator.validateTargetQuantity(
              expectedTargetQuantity,
            ) !=
            null) {
      throw ArgumentError('Invalid stocking verification context.');
    }
    final data = await _sendStockingRequest(
      token,
      'POST',
      '/api/crab-lots/${Uri.encodeComponent(lotId)}/stocking/assign',
      payload: request.toJson(),
    );
    final result = CrabLotStockingOperation.fromJson(_stockingObject(data));
    final assignment = result.assignment;
    if (!_stockingSameId(result.crabLotId, lotId) ||
        result.lotCode != expectedLotCode ||
        !_stockingSameId(assignment.assignedByUserId, managerUserId) ||
        !_stockingSameId(assignment.assignedStaffUserId, request.staffUserId) ||
        !_stockingSameId(assignment.farmingAreaId, request.farmingAreaId) ||
        !_stockingSameId(
          assignment.inspectionReportId,
          expectedInspectionReportId,
        ) ||
        assignment.targetQuantity != expectedTargetQuantity ||
        !assignment.isAssigned ||
        assignment.concurrencyVersion != 0 ||
        assignment.startedAt != null ||
        (result.stockedAt != null && result.lotStatus != 'Allocating') ||
        result.closedAt != null ||
        result.lotStatus != 'Allocating' ||
        result.lotConcurrencyVersion != request.expectedLotVersion + 1 ||
        !result.changed) {
      throw const FormatException('Unverified stocking assignment response.');
    }
    return result;
  }

  Future<List<({String id, int missing, String reason, String? reporter, DateTime? reportedAt})>> fetchStockingShortfalls(
      String token, CrabLotStockingTask task) async {
    final data = await _sendStockingRequest(token, 'GET',
        '/api/crab-lots/${task.crabLotId}/stocking/shortfalls/${task.farmingAreaId}');
    if (data is! List) throw const FormatException('Invalid stocking shortfalls.');
    return data.map((value) {
      final row = _stockingObject(value);
      return (
        id: row['id'] as String,
        missing: row['missingQuantity'] as int,
        reason: row['reason'] as String,
        reporter: row['reportedByName'] as String?,
        reportedAt: DateTime.tryParse(row['reportedAt'] as String? ?? ''),
      );
    }).toList();
  }

  Future<List<({String? reason, int before, int after, String? approver, DateTime approvedAt, String? reporter, DateTime? reportedAt})>>
      fetchStockingShortfallHistory(String token, CrabLotStockingTask task) async {
    final data = await _sendStockingRequest(token, 'GET',
        '/api/crab-lots/${task.crabLotId}/stocking/shortfalls/${task.farmingAreaId}/history');
    if (data is! List) throw const FormatException('Invalid shortfall history.');
    return data.map((value) {
      final row = _stockingObject(value);
      return (
        reason: row['reason'] as String?,
        before: row['previousTargetQuantity'] as int,
        after: row['targetQuantity'] as int,
        approver: row['approvedByName'] as String?,
        approvedAt: DateTime.parse(row['approvedAt'] as String),
        reporter: row['reportedByName'] as String?,
        reportedAt: DateTime.tryParse(row['reportedAt'] as String? ?? ''),
      );
    }).toList();
  }

  Future<void> approveStockingShortfall(String token, CrabLotStockingTask task, String reportId) async {
    await _sendStockingRequest(token, 'POST',
        '/api/crab-lots/${task.crabLotId}/stocking/shortfalls/${task.farmingAreaId}/$reportId/approve',
        payload: {
          'expectedLotVersion': task.lotConcurrencyVersion,
          'expectedAssignmentVersion': task.assignmentConcurrencyVersion,
        });
  }

  Future<void> updateCrabLotStockingTeam(String token, CrabLotStockingTask task,
      List<String> staffIds, {String? reason}) async {
    _requireStockingGuid(task.crabLotId);
    final data = await _sendStockingRequest(token, 'PATCH',
      '/api/crab-lots/${Uri.encodeComponent(task.crabLotId)}/stocking/team',
      payload: {'farmingAreaId': task.farmingAreaId, 'staffUserIds': staffIds,
        'expectedLotVersion': task.lotConcurrencyVersion,
        'expectedAssignmentVersion': task.assignmentConcurrencyVersion, 'reason': reason});
    final row = _stockingObject(data);
    if (!_stockingSameId(row['id']?.toString() ?? '', task.assignmentId)) {
      throw const FormatException('Invalid stocking team response.');
    }
  }

  Future<void> adjustCrabLotAreaPlan(String token, String lotId, int version, Map<String, int> plan) async {
    _requireStockingGuid(lotId);
    final data = await _sendStockingRequest(token, 'PUT',
      '/api/crab-lots/${Uri.encodeComponent(lotId)}/area-plan',
      payload: {'expectedLotVersion': version, 'areaPlan': [
        for (final e in plan.entries) {'farmingAreaId': e.key, 'quantity': e.value}
      ]});
    if (_stockingObject(data)['id']?.toString().toLowerCase() != lotId.toLowerCase()) {
      throw const FormatException('Invalid area plan response.');
    }
  }

  Future<Map<String, int>> fetchImportCapacity(
      String token, Set<String> areaIds,
      {String? lotId, void Function(int)? onTotalBoxes}) async {
    if (areaIds.isEmpty) return {};
    for (final id in areaIds) {
      _requireStockingGuid(id);
    }
    if (lotId != null) _requireStockingGuid(lotId);
    final query = <String>[
      for (final id in areaIds) 'areaIds=${Uri.encodeQueryComponent(id)}',
      if (lotId != null) 'lotId=${Uri.encodeQueryComponent(lotId)}',
    ].join('&');
    final data = await _sendStockingRequest(
        token, 'GET', '/api/crab-lots/import-capacity?$query');
    if (data is! List) throw const FormatException('Invalid import capacity.');
    final result = <String, int>{};
    var total = 0;
    for (final item in data) {
      final row = _stockingObject(item);
      final id = row['farmingAreaId'];
      final count = row['availableQuantity'];
      if (id is! String ||
          count is! int ||
          count < 0 ||
          !areaIds.contains(id.toLowerCase()) ||
          result.containsKey(id.toLowerCase())) {
        throw const FormatException('Invalid import capacity.');
      }
      if (onTotalBoxes != null) {
        final boxes = row['totalBoxCount'];
        if (boxes is! int || boxes < count) {
          throw const FormatException('Invalid total box count.');
        }
        total += boxes;
      }
      result[id.toLowerCase()] = count;
    }
    if (result.length != areaIds.length)
      throw const FormatException('Incomplete import capacity.');
    onTotalBoxes?.call(total);
    return result;
  }

  Future<int> fetchStockingCapacity(
      String token, String lotId, String areaId) async {
    _requireStockingGuid(lotId);
    _requireStockingGuid(areaId);
    final data = await _sendStockingRequest(token, 'GET',
        '/api/crab-lots/${Uri.encodeComponent(lotId)}/stocking/capacity?areaId=${Uri.encodeQueryComponent(areaId)}');
    if (data is! int || data < 0) {
      throw const FormatException('Invalid stocking capacity.');
    }
    return data;
  }

  Future<String> uploadStockingRegistrationPhoto(
    String token, StockingRegistrationPhoto photo,
  ) async {
    final request = http.MultipartRequest('POST', apiUri('/api/crabs/images'))
      ..followRedirects = false
      ..headers.addAll(authHeaders(token))
      ..files.add(http.MultipartFile.fromBytes(
        'files', photo.bytes, filename: photo.filename,
        contentType: MediaType('image', photo.subtype),
      ));
    final response = await http.Response.fromStream(await _client.send(request));
    final body = _decode(response);
    if (response.statusCode != 200 || _isApiFailure(response, body)) {
      throw CloudApiException(_errorMessage(body) ?? 'Không tải được ảnh lúc thả.',
        statusCode: response.statusCode);
    }
    final data = _dataOf(body);
    final url = data is List && data.length == 1 && data.single is Map
        ? (data.single as Map)['url'] : null;
    if (url is! String || !RegExp(
        r'^/api/media/[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}/content$',
      ).hasMatch(url)) {
      throw const FormatException('Máy chủ chưa trả về đường dẫn ảnh lúc thả.');
    }
    return url;
  }

  Future<List<({String id, String code, String rowId, String rowName})>> managerStockingBoxes(
      String token, String areaId) async {
    _requireStockingGuid(areaId);
    final data = _stockingObject(await _sendStockingRequest(
      token, 'GET', '/api/boxes/available?farmingAreaId=$areaId',
    ));
    return (data['emptyBoxes'] as List).map((row) {
      final box = _stockingObject(row);
      return (
        id: box['id'] as String,
        code: box['code'] as String,
        rowId: box['farmingRowId'] as String,
        rowName: (box['rowName'] as String?)?.trim() ?? '',
      );
    }).toList();
  }

  Future<String> holdManagerStockingBoxes(String token, CrabLotStockingDetails details,
      List<String> boxes, String? previous) async {
    final a = details.assignment;
    final response = _stockingObject(await _sendStockingRequest(
      token, 'POST', '/api/crab-lots/${details.crabLotId}/stocking/box-hold?areaId=${a.farmingAreaId}',
      payload: {
        'expectedLotVersion': details.lotConcurrencyVersion,
        'expectedAssignmentVersion': a.concurrencyVersion,
        'quantity': boxes.length,
        'boxIds': boxes,
        'activeSession': true,
        if (previous != null) 'replaceHoldId': previous,
      },
    ));
    final id = response['id'] as String;
    _requireStockingGuid(id);
    return id;
  }

  Future<void> releaseManagerStockingBoxes(String token, String holdId) async {
    _requireStockingGuid(holdId);
    await _sendStockingRequest(token, 'DELETE', '/api/crab-lots/stocking/box-hold/$holdId');
  }

  Future<void> executeManagerStocking(
    String token,
    CrabLotStockingDetails details,
    String action, {
    Map<String, dynamic> fields = const {},
  }) async {
    final a = details.assignment;
    final path = '/api/crab-lots/${details.crabLotId}/stocking/$action?areaId=${a.farmingAreaId}';
    await _sendStockingRequest(token, 'POST', path, payload: {
      ...fields,
      'expectedLotVersion': details.lotConcurrencyVersion,
      'expectedAssignmentVersion': a.concurrencyVersion,
    }, acceptNoContent: action == 'complete-area');
  }

  Future<dynamic> _sendStockingRequest(
    String token,
    String method,
    String path, {
    Map<String, dynamic>? payload,
    bool acceptNoContent = false,
  }) async {
    if (token.trim().isEmpty || token != token.trim()) {
      throw ArgumentError('Missing stocking authentication.');
    }
    final request = http.Request(method, apiUri(path))
      ..followRedirects = false
      ..headers.addAll({
        ...authHeaders(token),
        'Accept': 'application/json',
        if (payload != null) 'Content-Type': 'application/json',
      });
    if (payload != null) request.body = jsonEncode(payload);
    final response = await _client.send(request).then(http.Response.fromStream);
    if (acceptNoContent && response.statusCode == 204) return null;
    // Preserve status, including 404. Do not turn any failure into null.
    if (response.statusCode != 200) {
      throw CloudApiException(
        _errorMessage(_decode(response)) ??
            'Stocking request failed (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    final body = _stockingObject(jsonDecode(utf8.decode(response.bodyBytes)));
    if (body['success'] != true ||
        !body.containsKey('data') ||
        body['data'] == null) {
      throw const FormatException('Invalid stocking response envelope.');
    }
    return body['data'];
  }

  Map<String, dynamic> _stockingObject(dynamic value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid stocking response object.');
    }
    return value;
  }

  void _requireStockingGuid(String value) {
    if (!CrabLotStockingValidator.isValidGuid(value)) {
      throw ArgumentError('Invalid stocking identifier.');
    }
  }

  bool _stockingSameId(String first, String second) =>
      first.toLowerCase() == second.toLowerCase();
}
