const _safeVersion = 9007199254740991;
const _uintMax = 4294967295;
const _intMax = 2147483647;

Never _bad(String key) => throw FormatException('Invalid summary field: $key');
Map<String, dynamic> _obj(Object? value, String key) =>
    value is Map<String, dynamic> ? value : _bad(key);
String _str(Object? value, String key) =>
    value is String && value.trim().isNotEmpty ? value : _bad(key);
String _guid(Object? value, String key) {
  final s = _str(value, key);
  if (!RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(s) ||
      s == '00000000-0000-0000-0000-000000000000')
    _bad(key);
  return s;
}

int _int(Object? value, String key, int max) =>
    value is int && value >= 0 && value <= max ? value : _bad(key);
num _num(Object? value, String key) =>
    value is num && value.isFinite && value >= 0 ? value : _bad(key);
bool _bool(Object? value, String key) => value is bool ? value : _bad(key);
DateTime _date(Object? value, String key) {
  final d = DateTime.tryParse(_str(value, key));
  if (d == null || !d.isUtc || d.year < 1 || d.year > 9999) _bad(key);
  return d;
}

String _enum(Object? value, String key, Set<String> allowed) {
  final s = _str(value, key);
  if (!allowed.contains(s)) _bad(key);
  return s;
}

List<T> _list<T>(Object? value, String key, T Function(Object?) parse) {
  if (value is! List) _bad(key);
  return List<T>.unmodifiable(value.map(parse));
}

Object? _freeze(Object? value) {
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable(
      value.map((k, v) => MapEntry(k, _freeze(v))),
    );
  }
  if (value is List) return List<Object?>.unmodifiable(value.map(_freeze));
  if (value == null ||
      value is String ||
      value is bool ||
      (value is num && value.isFinite))
    return value;
  return _bad('snapshot');
}

Map<String, dynamic> _snapshot(Object? value) {
  final j = _obj(value, 'snapshot');
  if (_int(j['schemaVersion'], 'schemaVersion', _intMax) != 1)
    _bad('schemaVersion');
  final source = _obj(j['source'], 'source');
  for (final k in [
    'crabLotId',
    'stockingAssignmentId',
    'inspectionReportId',
    'responsibleManagerId',
    'assignedStaffUserId',
    'farmingAreaId',
  ]) {
    _guid(source[k], k);
  }
  _str(source['lotCode'], 'lotCode');
  _date(source['stockedAt'], 'stockedAt');
  for (final k in [
    'targetQuantity',
    'registeredQuantity',
    'remainingQuantity',
  ]) {
    _int(source[k], k, _intMax);
  }
  final ids = <String>{};
  final crabs = _list(source['crabs'], 'crabs', (v) {
    final c = _obj(v, 'crab');
    for (final k in [
      'crabId',
      'initialAllocationId',
      'initialBoxId',
      'initialMeasurementId',
    ]) {
      _guid(c[k], k);
    }
    if (!ids.add((c['crabId'] as String).toLowerCase())) _bad('duplicate crab');
    for (final k in ['crabCode', 'qrCode', 'initialGender']) {
      _str(c[k], k);
    }
    _date(c['registeredAt'], 'registeredAt');
    _int(c['registrationDataVersion'], 'registrationDataVersion', _intMax);
    for (final k in [
      'initialWeightGram',
      'initialCarapaceWidthMm',
      'initialCarapaceLengthMm',
    ]) {
      _num(c[k], k);
    }
    for (final k in [
      'initialCrabType',
      'initialCondition',
      'initialRegistrationNotes',
    ]) {
      if (c[k] != null && c[k] is! String) _bad(k);
    }
    return c;
  });
  if (crabs.length != source['registeredQuantity']) _bad('snapshot crab count');
  _int(j['distinctInitialBoxCount'], 'distinctInitialBoxCount', _intMax);
  final m = _obj(j['measurements'], 'measurements');
  for (final k in [
    'totalInitialWeightGram',
    'averageInitialWeightGram',
    'minimumInitialWeightGram',
    'maximumInitialWeightGram',
    'averageInitialCarapaceWidthMm',
    'averageInitialCarapaceLengthMm',
  ]) {
    _num(m[k], k);
  }
  for (final k in [
    'genderDistribution',
    'crabTypeDistribution',
    'initialConditionDistribution',
  ]) {
    _list(j[k], k, (v) {
      final d = _obj(v, k);
      if (d['value'] != null && d['value'] is! String) _bad(k);
      _int(d['count'], 'count', _intMax);
      return d;
    });
  }
  return _freeze(j) as Map<String, dynamic>;
}

class CrabLotStockingSummaryDto {
  const CrabLotStockingSummaryDto._({
    required this.id,
    required this.crabLotId,
    required this.stockingAssignmentId,
    required this.inspectionReportId,
    required this.farmingAreaId,
    required this.responsibleManagerId,
    required this.generatedByUserId,
    required this.generatedAt,
    required this.revision,
    required this.status,
    required this.targetQuantity,
    required this.registeredCount,
    required this.remainingQuantity,
    required this.boxCount,
    required this.totalInitialWeightGram,
    required this.snapshot,
    required this.sourceFingerprint,
    required this.notes,
    required this.invalidatedAt,
    required this.isStale,
    required this.submittedByUserId,
    required this.submittedAt,
    required this.lotStatus,
    required this.assignmentStatus,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required this.summaryConcurrencyVersion,
    required this.createdAt,
    required this.updatedAt,
  });
  final String id;
  final String crabLotId;
  final String stockingAssignmentId;
  final String inspectionReportId;
  final String farmingAreaId;
  final String responsibleManagerId;
  final String generatedByUserId;
  final DateTime generatedAt;
  final int revision;
  final String status;
  final int targetQuantity;
  final int registeredCount;
  final int remainingQuantity;
  final int boxCount;
  final num totalInitialWeightGram;
  final Map<String, dynamic> snapshot;
  final String sourceFingerprint;
  final String? notes;
  final DateTime? invalidatedAt;
  final bool isStale;
  final String? submittedByUserId;
  final DateTime? submittedAt;
  final String lotStatus;
  final String assignmentStatus;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final int assignmentConcurrencyVersion;
  final int summaryConcurrencyVersion;
  final DateTime createdAt;
  final DateTime? updatedAt;
  factory CrabLotStockingSummaryDto.fromJson(Map<String, dynamic> j) {
    return CrabLotStockingSummaryDto._(
      id: _guid(j['id'], 'id'),
      crabLotId: _guid(j['crabLotId'], 'crabLotId'),
      stockingAssignmentId: _guid(
        j['stockingAssignmentId'],
        'stockingAssignmentId',
      ),
      inspectionReportId: _guid(j['inspectionReportId'], 'inspectionReportId'),
      farmingAreaId: _guid(j['farmingAreaId'], 'farmingAreaId'),
      responsibleManagerId: _guid(
        j['responsibleManagerId'],
        'responsibleManagerId',
      ),
      generatedByUserId: _guid(j['generatedByUserId'], 'generatedByUserId'),
      generatedAt: _date(j['generatedAt'], 'generatedAt'),
      revision: _int(j['revision'], 'revision', _intMax),
      status: _enum(j['status'], 'status', {
        'Draft',
        'Submitted',
        'Approved',
        'Rejected',
      }),
      targetQuantity: _int(j['targetQuantity'], 'targetQuantity', _intMax),
      registeredCount: _int(j['registeredCount'], 'registeredCount', _intMax),
      remainingQuantity: _int(
        j['remainingQuantity'],
        'remainingQuantity',
        _intMax,
      ),
      boxCount: _int(j['boxCount'], 'boxCount', _intMax),
      totalInitialWeightGram: _num(
        j['totalInitialWeightGram'],
        'totalInitialWeightGram',
      ),
      snapshot: _snapshot(j['snapshot']),
      sourceFingerprint: _str(j['sourceFingerprint'], 'sourceFingerprint'),
      notes: j['notes'] == null
          ? null
          : (j['notes'] is String ? j['notes'] as String : _bad('notes')),
      invalidatedAt: j['invalidatedAt'] == null
          ? null
          : _date(j['invalidatedAt'], 'invalidatedAt'),
      isStale: _bool(j['isStale'], 'isStale'),
      submittedByUserId: j['submittedByUserId'] == null
          ? null
          : _guid(j['submittedByUserId'], 'submittedByUserId'),
      submittedAt: j['submittedAt'] == null
          ? null
          : _date(j['submittedAt'], 'submittedAt'),
      lotStatus: _str(j['lotStatus'], 'lotStatus'),
      assignmentStatus: _str(j['assignmentStatus'], 'assignmentStatus'),
      stockedAt: j['stockedAt'] == null
          ? null
          : _date(j['stockedAt'], 'stockedAt'),
      closedAt: j['closedAt'] == null ? null : _date(j['closedAt'], 'closedAt'),
      lotConcurrencyVersion: _int(
        j['lotConcurrencyVersion'],
        'lotConcurrencyVersion',
        _uintMax,
      ),
      assignmentConcurrencyVersion: _int(
        j['assignmentConcurrencyVersion'],
        'assignmentConcurrencyVersion',
        _safeVersion,
      ),
      summaryConcurrencyVersion: _int(
        j['summaryConcurrencyVersion'],
        'summaryConcurrencyVersion',
        _safeVersion,
      ),
      createdAt: _date(j['createdAt'], 'createdAt'),
      updatedAt: j['updatedAt'] == null
          ? null
          : _date(j['updatedAt'], 'updatedAt'),
    );
  }
}

class CorrectedCrabRegistrationDto {
  const CorrectedCrabRegistrationDto._({
    required this.crabId,
    required this.crabCode,
    required this.qrCode,
    required this.initialBoxAllocationId,
    required this.initialBoxId,
    required this.initialWeightHistoryId,
    required this.weightGram,
    required this.carapaceWidthMm,
    required this.carapaceLengthMm,
    required this.gender,
    required this.crabType,
    required this.initialCondition,
    required this.notes,
    required this.registeredAt,
    required this.crabConcurrencyVersion,
  });
  final String crabId;
  final String crabCode;
  final String qrCode;
  final String initialBoxAllocationId;
  final String initialBoxId;
  final String initialWeightHistoryId;
  final num weightGram;
  final num carapaceWidthMm;
  final num carapaceLengthMm;
  final String gender;
  final String? crabType;
  final String? initialCondition;
  final String? notes;
  final DateTime registeredAt;
  final int crabConcurrencyVersion;
  factory CorrectedCrabRegistrationDto.fromJson(Map<String, dynamic> j) {
    return CorrectedCrabRegistrationDto._(
      crabId: _guid(j['crabId'], 'crabId'),
      crabCode: _str(j['crabCode'], 'crabCode'),
      qrCode: _str(j['qrCode'], 'qrCode'),
      initialBoxAllocationId: _guid(
        j['initialBoxAllocationId'],
        'initialBoxAllocationId',
      ),
      initialBoxId: _guid(j['initialBoxId'], 'initialBoxId'),
      initialWeightHistoryId: _guid(
        j['initialWeightHistoryId'],
        'initialWeightHistoryId',
      ),
      weightGram: _num(j['weightGram'], 'weightGram'),
      carapaceWidthMm: _num(j['carapaceWidthMm'], 'carapaceWidthMm'),
      carapaceLengthMm: _num(j['carapaceLengthMm'], 'carapaceLengthMm'),
      gender: _str(j['gender'], 'gender'),
      crabType: j['crabType'] == null
          ? null
          : (j['crabType'] is String
                ? j['crabType'] as String
                : _bad('crabType')),
      initialCondition: j['initialCondition'] == null
          ? null
          : (j['initialCondition'] is String
                ? j['initialCondition'] as String
                : _bad('initialCondition')),
      notes: j['notes'] == null
          ? null
          : (j['notes'] is String ? j['notes'] as String : _bad('notes')),
      registeredAt: _date(j['registeredAt'], 'registeredAt'),
      crabConcurrencyVersion: _int(
        j['crabConcurrencyVersion'],
        'crabConcurrencyVersion',
        _safeVersion,
      ),
    );
  }
}

class CrabLotRegistrationCorrectionResultDto {
  const CrabLotRegistrationCorrectionResultDto._({
    required this.crabLotId,
    required this.stockingAssignmentId,
    required this.changed,
    required this.correctionId,
    required this.correctedAt,
    required this.summaryId,
    required this.summaryInvalidated,
    required this.summaryInvalidatedAt,
    required this.summaryConcurrencyVersion,
    required this.targetQuantity,
    required this.registeredQuantity,
    required this.remainingQuantity,
    required this.lotStatus,
    required this.assignmentStatus,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required this.crab,
  });
  final String crabLotId;
  final String stockingAssignmentId;
  final bool changed;
  final String? correctionId;
  final DateTime? correctedAt;
  final String? summaryId;
  final bool summaryInvalidated;
  final DateTime? summaryInvalidatedAt;
  final int? summaryConcurrencyVersion;
  final int targetQuantity;
  final int registeredQuantity;
  final int remainingQuantity;
  final String lotStatus;
  final String assignmentStatus;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final int assignmentConcurrencyVersion;
  final CorrectedCrabRegistrationDto crab;
  factory CrabLotRegistrationCorrectionResultDto.fromJson(
    Map<String, dynamic> j,
  ) {
    return CrabLotRegistrationCorrectionResultDto._(
      crabLotId: _guid(j['crabLotId'], 'crabLotId'),
      stockingAssignmentId: _guid(
        j['stockingAssignmentId'],
        'stockingAssignmentId',
      ),
      changed: _bool(j['changed'], 'changed'),
      correctionId: j['correctionId'] == null
          ? null
          : _guid(j['correctionId'], 'correctionId'),
      correctedAt: j['correctedAt'] == null
          ? null
          : _date(j['correctedAt'], 'correctedAt'),
      summaryId: j['summaryId'] == null
          ? null
          : _guid(j['summaryId'], 'summaryId'),
      summaryInvalidated: _bool(j['summaryInvalidated'], 'summaryInvalidated'),
      summaryInvalidatedAt: j['summaryInvalidatedAt'] == null
          ? null
          : _date(j['summaryInvalidatedAt'], 'summaryInvalidatedAt'),
      summaryConcurrencyVersion: j['summaryConcurrencyVersion'] == null
          ? null
          : _int(
              j['summaryConcurrencyVersion'],
              'summaryConcurrencyVersion',
              _safeVersion,
            ),
      targetQuantity: _int(j['targetQuantity'], 'targetQuantity', _intMax),
      registeredQuantity: _int(
        j['registeredQuantity'],
        'registeredQuantity',
        _intMax,
      ),
      remainingQuantity: _int(
        j['remainingQuantity'],
        'remainingQuantity',
        _intMax,
      ),
      lotStatus: _str(j['lotStatus'], 'lotStatus'),
      assignmentStatus: _str(j['assignmentStatus'], 'assignmentStatus'),
      stockedAt: j['stockedAt'] == null
          ? null
          : _date(j['stockedAt'], 'stockedAt'),
      closedAt: j['closedAt'] == null ? null : _date(j['closedAt'], 'closedAt'),
      lotConcurrencyVersion: _int(
        j['lotConcurrencyVersion'],
        'lotConcurrencyVersion',
        _uintMax,
      ),
      assignmentConcurrencyVersion: _int(
        j['assignmentConcurrencyVersion'],
        'assignmentConcurrencyVersion',
        _safeVersion,
      ),
      crab: CorrectedCrabRegistrationDto.fromJson(_obj(j['crab'], 'crab')),
    );
  }
}

class CrabLotStockingSummaryFindingDto {
  const CrabLotStockingSummaryFindingDto._({
    required this.code,
    required this.message,
  });
  final String code;
  final String message;
  factory CrabLotStockingSummaryFindingDto.fromJson(Map<String, dynamic> j) {
    return CrabLotStockingSummaryFindingDto._(
      code: _str(j['code'], 'code'),
      message: _str(j['message'], 'message'),
    );
  }
}

class CrabLotStockingSummaryValidityDto {
  const CrabLotStockingSummaryValidityDto._({
    required this.status,
    required this.isValid,
    required this.isStale,
    required this.requiresRegeneration,
    required this.evaluatedAt,
    required this.findings,
  });
  final String status;
  final bool isValid;
  final bool isStale;
  final bool requiresRegeneration;
  final DateTime evaluatedAt;
  final List<CrabLotStockingSummaryFindingDto> findings;
  factory CrabLotStockingSummaryValidityDto.fromJson(Map<String, dynamic> j) {
    return CrabLotStockingSummaryValidityDto._(
      status: _enum(j['status'], 'status', {
        'Missing',
        'Valid',
        'Stale',
        'Invalid',
        'Ineligible',
      }),
      isValid: _bool(j['isValid'], 'isValid'),
      isStale: _bool(j['isStale'], 'isStale'),
      requiresRegeneration: _bool(
        j['requiresRegeneration'],
        'requiresRegeneration',
      ),
      evaluatedAt: _date(j['evaluatedAt'], 'evaluatedAt'),
      findings: _list(
        j['findings'],
        'findings',
        (v) => CrabLotStockingSummaryFindingDto.fromJson(_obj(v, 'findings')),
      ),
    );
  }
}

class CrabLotStockingSummaryReviewDto {
  const CrabLotStockingSummaryReviewDto._({
    required this.crabLotId,
    required this.stockingAssignmentId,
    required this.inspectionReportId,
    required this.farmingAreaId,
    required this.responsibleManagerId,
    required this.assignedStaffUserId,
    required this.lotName,
    required this.farmingAreaName,
    required this.responsibleManagerName,
    required this.assignedStaffName,
    required this.targetQuantity,
    required this.registeredQuantity,
    required this.remainingQuantity,
    required this.hasSummary,
    required this.summary,
    required this.validity,
    required this.lotStatus,
    required this.assignmentStatus,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required this.currentSummaryMetadata,
    required this.latestRejectedSummaryMetadata,
    required this.historyCount,
  });
  final String crabLotId;
  final String stockingAssignmentId;
  final String inspectionReportId;
  final String farmingAreaId;
  final String responsibleManagerId;
  final String assignedStaffUserId;
  final String? lotName;
  final String? farmingAreaName;
  final String? responsibleManagerName;
  final String? assignedStaffName;
  final int targetQuantity;
  final int registeredQuantity;
  final int remainingQuantity;
  final bool hasSummary;
  final CrabLotStockingSummaryDto? summary;
  final CrabLotStockingSummaryValidityDto validity;
  final String lotStatus;
  final String assignmentStatus;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final int assignmentConcurrencyVersion;
  final CrabLotStockingSummaryRevisionMetadataDto? currentSummaryMetadata;
  final CrabLotStockingSummaryRevisionMetadataDto?
  latestRejectedSummaryMetadata;
  final int? historyCount;
  factory CrabLotStockingSummaryReviewDto.fromJson(Map<String, dynamic> j) {
    return CrabLotStockingSummaryReviewDto._(
      crabLotId: _guid(j['crabLotId'], 'crabLotId'),
      stockingAssignmentId: _guid(
        j['stockingAssignmentId'],
        'stockingAssignmentId',
      ),
      inspectionReportId: _guid(j['inspectionReportId'], 'inspectionReportId'),
      farmingAreaId: _guid(j['farmingAreaId'], 'farmingAreaId'),
      responsibleManagerId: _guid(
        j['responsibleManagerId'],
        'responsibleManagerId',
      ),
      assignedStaffUserId: _guid(
        j['assignedStaffUserId'],
        'assignedStaffUserId',
      ),
      lotName: j['lotName'] as String?,
      farmingAreaName: j['farmingAreaName'] as String?,
      responsibleManagerName: j['responsibleManagerName'] as String?,
      assignedStaffName: j['assignedStaffName'] as String?,
      targetQuantity: _int(j['targetQuantity'], 'targetQuantity', _intMax),
      registeredQuantity: _int(
        j['registeredQuantity'],
        'registeredQuantity',
        _intMax,
      ),
      remainingQuantity: _int(
        j['remainingQuantity'],
        'remainingQuantity',
        _intMax,
      ),
      hasSummary: _bool(j['hasSummary'], 'hasSummary'),
      summary: j['summary'] == null
          ? null
          : CrabLotStockingSummaryDto.fromJson(_obj(j['summary'], 'summary')),
      validity: CrabLotStockingSummaryValidityDto.fromJson(
        _obj(j['validity'], 'validity'),
      ),
      lotStatus: _str(j['lotStatus'], 'lotStatus'),
      assignmentStatus: _str(j['assignmentStatus'], 'assignmentStatus'),
      stockedAt: j['stockedAt'] == null
          ? null
          : _date(j['stockedAt'], 'stockedAt'),
      closedAt: j['closedAt'] == null ? null : _date(j['closedAt'], 'closedAt'),
      lotConcurrencyVersion: _int(
        j['lotConcurrencyVersion'],
        'lotConcurrencyVersion',
        _uintMax,
      ),
      assignmentConcurrencyVersion: _int(
        j['assignmentConcurrencyVersion'],
        'assignmentConcurrencyVersion',
        _safeVersion,
      ),
      currentSummaryMetadata: j['currentSummaryMetadata'] == null
          ? null
          : CrabLotStockingSummaryRevisionMetadataDto.fromJson(
              _obj(j['currentSummaryMetadata'], 'currentSummaryMetadata'),
            ),
      latestRejectedSummaryMetadata: j['latestRejectedSummaryMetadata'] == null
          ? null
          : CrabLotStockingSummaryRevisionMetadataDto.fromJson(
              _obj(
                j['latestRejectedSummaryMetadata'],
                'latestRejectedSummaryMetadata',
              ),
            ),
      historyCount: j['historyCount'] == null
          ? null
          : _int(j['historyCount'], 'historyCount', _intMax),
    );
  }
}

class CrabLotStockingSummaryRevisionMetadataDto {
  const CrabLotStockingSummaryRevisionMetadataDto._({
    required this.summaryId,
    required this.revision,
    required this.status,
    required this.concurrencyVersion,
    required this.generatedByUserId,
    required this.generatedAt,
    required this.submittedByUserId,
    required this.submittedAt,
    required this.reviewedByUserId,
    required this.reviewedAt,
    required this.reviewNotes,
    required this.invalidatedAt,
    required this.createdAt,
    required this.updatedAt,
  });
  final String summaryId;
  final int revision;
  final String status;
  final int concurrencyVersion;
  final String generatedByUserId;
  final DateTime generatedAt;
  final String? submittedByUserId;
  final DateTime? submittedAt;
  final String? reviewedByUserId;
  final DateTime? reviewedAt;
  final String? reviewNotes;
  final DateTime? invalidatedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;
  factory CrabLotStockingSummaryRevisionMetadataDto.fromJson(
    Map<String, dynamic> j,
  ) {
    return CrabLotStockingSummaryRevisionMetadataDto._(
      summaryId: _guid(j['summaryId'], 'summaryId'),
      revision: _int(j['revision'], 'revision', _intMax),
      status: _enum(j['status'], 'status', {
        'Draft',
        'Submitted',
        'Approved',
        'Rejected',
      }),
      concurrencyVersion: _int(
        j['concurrencyVersion'],
        'concurrencyVersion',
        _safeVersion,
      ),
      generatedByUserId: _guid(j['generatedByUserId'], 'generatedByUserId'),
      generatedAt: _date(j['generatedAt'], 'generatedAt'),
      submittedByUserId: j['submittedByUserId'] == null
          ? null
          : _guid(j['submittedByUserId'], 'submittedByUserId'),
      submittedAt: j['submittedAt'] == null
          ? null
          : _date(j['submittedAt'], 'submittedAt'),
      reviewedByUserId: j['reviewedByUserId'] == null
          ? null
          : _guid(j['reviewedByUserId'], 'reviewedByUserId'),
      reviewedAt: j['reviewedAt'] == null
          ? null
          : _date(j['reviewedAt'], 'reviewedAt'),
      reviewNotes: j['reviewNotes'] == null
          ? null
          : (j['reviewNotes'] is String
                ? j['reviewNotes'] as String
                : _bad('reviewNotes')),
      invalidatedAt: j['invalidatedAt'] == null
          ? null
          : _date(j['invalidatedAt'], 'invalidatedAt'),
      createdAt: _date(j['createdAt'], 'createdAt'),
      updatedAt: j['updatedAt'] == null
          ? null
          : _date(j['updatedAt'], 'updatedAt'),
    );
  }
}

class CrabLotStockingSummaryHistoryDto {
  const CrabLotStockingSummaryHistoryDto._({
    required this.crabLotId,
    required this.stockingAssignmentId,
    required this.farmingAreaId,
    required this.responsibleManagerId,
    required this.assignedStaffUserId,
    required this.lotStatus,
    required this.assignmentStatus,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required this.currentSummaryId,
    required this.historyCount,
    required this.revisions,
  });
  final String crabLotId;
  final String stockingAssignmentId;
  final String farmingAreaId;
  final String responsibleManagerId;
  final String assignedStaffUserId;
  final String lotStatus;
  final String assignmentStatus;
  final int lotConcurrencyVersion;
  final int assignmentConcurrencyVersion;
  final String? currentSummaryId;
  final int historyCount;
  final List<CrabLotStockingSummaryRevisionMetadataDto> revisions;
  factory CrabLotStockingSummaryHistoryDto.fromJson(Map<String, dynamic> j) {
    return CrabLotStockingSummaryHistoryDto._(
      crabLotId: _guid(j['crabLotId'], 'crabLotId'),
      stockingAssignmentId: _guid(
        j['stockingAssignmentId'],
        'stockingAssignmentId',
      ),
      farmingAreaId: _guid(j['farmingAreaId'], 'farmingAreaId'),
      responsibleManagerId: _guid(
        j['responsibleManagerId'],
        'responsibleManagerId',
      ),
      assignedStaffUserId: _guid(
        j['assignedStaffUserId'],
        'assignedStaffUserId',
      ),
      lotStatus: _str(j['lotStatus'], 'lotStatus'),
      assignmentStatus: _str(j['assignmentStatus'], 'assignmentStatus'),
      lotConcurrencyVersion: _int(
        j['lotConcurrencyVersion'],
        'lotConcurrencyVersion',
        _uintMax,
      ),
      assignmentConcurrencyVersion: _int(
        j['assignmentConcurrencyVersion'],
        'assignmentConcurrencyVersion',
        _safeVersion,
      ),
      currentSummaryId: j['currentSummaryId'] == null
          ? null
          : _guid(j['currentSummaryId'], 'currentSummaryId'),
      historyCount: _int(j['historyCount'], 'historyCount', _intMax),
      revisions: _list(
        j['revisions'],
        'revisions',
        (v) => CrabLotStockingSummaryRevisionMetadataDto.fromJson(
          _obj(v, 'revisions'),
        ),
      ),
    );
  }
}

/// Built from the reviewed canonical context; never from local counters.
class SubmitStockingSummaryRequest {
  SubmitStockingSummaryRequest.fromReview(CrabLotStockingSummaryReviewDto r)
      : lotVersion = r.lotConcurrencyVersion,
        assignmentVersion = r.assignmentConcurrencyVersion,
        summaryVersion = r.currentSummaryMetadata?.concurrencyVersion ?? -1 {
    final m = r.currentSummaryMetadata;
    if (r.lotStatus != 'Allocating' || r.assignmentStatus != 'InProgress' ||
        r.stockedAt == null || r.closedAt != null || !r.hasSummary ||
        !r.validity.isValid || r.validity.requiresRegeneration ||
        r.summary == null || m == null || m.status != 'Draft' ||
        m.revision < 1 || m.submittedAt != null ||
        r.targetQuantity <= 0 || r.registeredQuantity != r.targetQuantity ||
        r.remainingQuantity != 0 || r.historyCount == null ||
        lotVersion < 0 || lotVersion >= _uintMax ||
        assignmentVersion < 0 || assignmentVersion >= _safeVersion ||
        summaryVersion < 0 || summaryVersion >= _safeVersion) {
      throw StateError('Submission context is not eligible.');
    }
  }
  final int lotVersion, assignmentVersion, summaryVersion;
  Map<String, dynamic> toJson() => {
    'expectedLotVersion': lotVersion,
    'expectedAssignmentVersion': assignmentVersion,
    'expectedSummaryVersion': summaryVersion,
  };
}

class StockingSubmissionResult {
  StockingSubmissionResult.verify(Map<String, dynamic> j,
      CrabLotStockingSummaryReviewDto r)
      : summaryId = _guid(j['summaryId'], 'summaryId'),
        revision = _int(j['revision'], 'revision', _intMax),
        lotVersion = _int(j['lotConcurrencyVersion'], 'lotConcurrencyVersion', _uintMax),
        assignmentVersion = _int(j['assignmentConcurrencyVersion'], 'assignmentConcurrencyVersion', _safeVersion),
        summaryVersion = _int(j['summaryConcurrencyVersion'], 'summaryConcurrencyVersion', _safeVersion),
        submittedAt = _date(j['submittedAt'], 'submittedAt') {
    final m = r.currentSummaryMetadata!;
    bool same(String a, String b) => a.toLowerCase() == b.toLowerCase();
    if (!same(summaryId, m.summaryId) || revision != m.revision ||
        !same(_guid(j['crabLotId'], 'crabLotId'), r.crabLotId) ||
        !same(_guid(j['stockingAssignmentId'], 'stockingAssignmentId'), r.stockingAssignmentId) ||
        !same(_guid(j['submittedByUserId'], 'submittedByUserId'), r.assignedStaffUserId) ||
        j['summaryStatus'] != 'Submitted' || j['lotStatus'] != 'PendingApproval' ||
        j['assignmentStatus'] != 'SummarySubmitted' ||
        j['reviewedByUserId'] != null || j['reviewedAt'] != null || j['reviewNotes'] != null ||
        _date(j['stockedAt'], 'stockedAt') != r.stockedAt || j['closedAt'] != null ||
        lotVersion <= r.lotConcurrencyVersion || assignmentVersion <= r.assignmentConcurrencyVersion ||
        summaryVersion <= m.concurrencyVersion) {
      throw const FormatException('Unverified submission response.');
    }
    if (j['updatedAt'] != null) _date(j['updatedAt'], 'updatedAt');
  }
  final String summaryId;
  final int revision, lotVersion, assignmentVersion, summaryVersion;
  final DateTime submittedAt;
}

class GenerateCrabLotStockingSummaryRequest {
  GenerateCrabLotStockingSummaryRequest.fromReview(
    CrabLotStockingSummaryReviewDto review, {
    this.notes,
  }) : expectedLotVersion = review.lotConcurrencyVersion,
       expectedAssignmentVersion = review.assignmentConcurrencyVersion,
       expectedSummaryVersion =
           review.currentSummaryMetadata?.concurrencyVersion {
    if (notes != null && notes!.length > 2000)
      throw ArgumentError('Notes exceed 2000 characters.');
    if (review.lotStatus != 'Allocating' ||
        review.assignmentStatus != 'InProgress' ||
        review.stockedAt == null ||
        review.closedAt != null ||
        review.targetQuantity <= 0 ||
        review.registeredQuantity != review.targetQuantity ||
        review.remainingQuantity != 0 ||
        review.historyCount == null ||
        (review.hasSummary && review.currentSummaryMetadata == null) ||
        (review.currentSummaryMetadata != null &&
            review.currentSummaryMetadata!.status != 'Draft')) {
      throw StateError('Summary generation context is not eligible.');
    }
  }
  final int expectedLotVersion, expectedAssignmentVersion;
  final int? expectedSummaryVersion;
  final String? notes;
  Map<String, dynamic> toJson() => {
    'expectedLotVersion': expectedLotVersion,
    'expectedAssignmentVersion': expectedAssignmentVersion,
    'expectedSummaryVersion': expectedSummaryVersion,
    'notes': notes,
  };
}

/// Transport contract only. Correction execution remains blocked by F08-02.
/// Never substitute registrationDataVersion for expectedCrabVersion.
class CorrectCrabLotRegistrationRequest {
  CorrectCrabLotRegistrationRequest({
    required this.expectedLotVersion,
    required this.expectedAssignmentVersion,
    required this.expectedCrabVersion,
    required this.expectedSummaryVersion,
    required this.weightGram,
    required this.carapaceWidthMm,
    required this.carapaceLengthMm,
    required this.gender,
    required this.crabType,
    required this.initialCondition,
    required this.notes,
    required this.reason,
  }) {
    _int(expectedLotVersion, 'expectedLotVersion', _uintMax);
    _int(expectedAssignmentVersion, 'expectedAssignmentVersion', _safeVersion);
    _int(expectedCrabVersion, 'expectedCrabVersion', _safeVersion);
    if (expectedSummaryVersion != null)
      _int(expectedSummaryVersion, 'expectedSummaryVersion', _safeVersion);
    void measurement(num value, num max, String key) {
      if (!value.isFinite ||
          value <= 0 ||
          value > max ||
          (value * 100 - (value * 100).round()).abs() > 0.00001) {
        throw ArgumentError('Invalid $key');
      }
    }

    measurement(weightGram, 99999999.99, 'weightGram');
    measurement(carapaceWidthMm, 999999.99, 'carapaceWidthMm');
    measurement(carapaceLengthMm, 999999.99, 'carapaceLengthMm');
    if (!{'female', 'male', 'unknown'}.contains(gender.trim().toLowerCase()) ||
        reason.trim().isEmpty ||
        reason.length > 500 ||
        (crabType?.length ?? 0) > 100 ||
        (initialCondition?.length ?? 0) > 100 ||
        (notes?.length ?? 0) > 1000)
      throw ArgumentError('Invalid correction fields.');
  }
  final int expectedLotVersion, expectedAssignmentVersion, expectedCrabVersion;
  final int? expectedSummaryVersion;
  final num weightGram, carapaceWidthMm, carapaceLengthMm;
  final String gender, reason;
  final String? crabType, initialCondition, notes;
  Map<String, dynamic> toJson() => {
    'expectedLotVersion': expectedLotVersion,
    'expectedAssignmentVersion': expectedAssignmentVersion,
    'expectedCrabVersion': expectedCrabVersion,
    'expectedSummaryVersion': expectedSummaryVersion,
    'weightGram': weightGram,
    'carapaceWidthMm': carapaceWidthMm,
    'carapaceLengthMm': carapaceLengthMm,
    'gender': gender,
    'crabType': crabType,
    'initialCondition': initialCondition,
    'notes': notes,
    'reason': reason,
  };
}

