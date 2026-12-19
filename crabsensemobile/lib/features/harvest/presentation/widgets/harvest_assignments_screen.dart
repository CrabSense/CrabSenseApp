import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../shared/models/crab_condition.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../utils/harvest_size.dart';
import '../utils/harvest_time.dart';
import 'harvest_feedback.dart';

/// Màn hình dành riêng cho Staff xử lý Assignment thu hoạch trực tuyến.
///
/// Mobile chỉ nhận việc và gửi kết quả từng cua; BE chịu trách nhiệm xác thực
/// quyền, chuyển trạng thái Assignment, tạo phiếu thu hoạch và ghi nhận lột.
class HarvestAssignmentsScreen extends StatefulWidget {
  const HarvestAssignmentsScreen({super.key, this.initialTargetId});

  final String? initialTargetId;
  @override
  State<HarvestAssignmentsScreen> createState() =>
      _HarvestAssignmentsScreenState();
}

class _HarvestAssignmentsScreenState extends State<HarvestAssignmentsScreen> {
  final _api = sl<ApiClient>();
  List<Map<String, dynamic>> _tasks = [];
  Map<String, dynamic>? _detail;
  bool _busy = false;
  String? _error;
  String? _owner;
  String? _area;
  final Map<String, String> _areaNames = {};
  String? _areaNameError;
  int _version = 0;
  List<Map<String, dynamic>> _completedLabels = [];
  final Map<String, Map<String, dynamic>> _voucherDetails = {};
  String? _voucherDetailsError;
  final Map<String, Map<String, dynamic>> _completedCrabInfo = {};
  String? _completedCrabInfoError;
  final Map<String, Uint8List> _barcodeImages = {};
  final Map<String, String> _barcodeImageErrors = {};
  final Set<String> _mortalityRecordedLineIds = {};

  User? get _user {
    final auth = context.read<AuthBloc>().state;
    return auth is Authenticated && auth.user.role == UserRole.farmStaff
        ? auth.user
        : null;
  }

  bool _allowed(Map<String, dynamic> row) {
    final u = _user;
    // Chỉ hiển thị/thao tác Assignment của đúng tài khoản đang đăng nhập,
    // được giao cho Staff đó và thuộc khu nuôi tài khoản được phép truy cập.
    return u != null &&
        u.id == _owner &&
        row['assignedToUserId']?.toString() == u.id &&
        u.assignedFarmIds.contains(row['farmingAreaId']?.toString()) &&
        (_area == null || row['farmingAreaId'] == _area);
  }

  dynamic _data(dynamic body) {
    if (body is! Map || body['success'] == false || !body.containsKey('data'))
      throw StateError('Phản hồi thu hoạch không hợp lệ.');
    return body['data'];
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) throw StateError('Thiếu danh sách kết quả.');
    return value.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  String _status(Map<String, dynamic> row) =>
      _field(row, 'status')?.toString().trim().toLowerCase() ?? '';

  Object? _field(Map<String, dynamic>? row, String key) =>
      row?[key] ?? row?['${key[0].toUpperCase()}${key.substring(1)}'];

  String? _timeField(Map<String, dynamic>? row, String key, String title) {
    final time = parseHarvestInstant(_field(row, key));
    return time == null ? null : '$title: ${harvestTimeLabel(time)}';
  }

  // Dịch mã nghiệp vụ ngay khi hiển thị, giữ nguyên giá trị gốc để gọi API.
  String _voucherStatus(Map<String, dynamic> row) => switch (_status(row)) {
    'pendingapproval' => 'Chờ duyệt',
    'approved' => 'Đã duyệt',
    'rejected' => 'Đã từ chối',
    'planned' => 'Đã lên kế hoạch',
    'inprogress' => 'Đang thực hiện',
    'completed' => 'Hoàn tất',
    'cancelled' => 'Đã hủy',
    _ => 'Chưa rõ trạng thái',
  };

  String _crabStatus(Object? value) =>
      switch (value?.toString().trim().toLowerCase()) {
        'alive' => 'Đang sống',
        'molting' => 'Đang lột xác',
        'dead' => 'Đã chết',
        'quarantined' => 'Đang cách ly',
        'harvested' => 'Đã thu hoạch',
        'missing' => 'Thất lạc',
        'sold' => 'Đã bán',
        'pendingdeath' => 'Chờ xác nhận cua chết',
        _ => 'Chưa rõ',
      };

  String? _conditionLabel(Object? value) {
    final raw = value?.toString().trim();
    return switch (raw?.toLowerCase()) {
      'dead' => 'Đã chết',
      'harvested' => 'Đã thu hoạch',
      'sold' => 'Đã bán',
      _ => switch (CrabCondition.tryParse(raw)) {
        CrabCondition.empty => null,
        CrabCondition.normal => 'Bình thường',
        CrabCondition.premolt => 'Sắp lột xác',
        CrabCondition.molting => 'Đang lột xác',
        CrabCondition.softshell => 'Cua lột mềm',
        CrabCondition.problem => 'Có vấn đề',
        CrabCondition.weak => 'Cua yếu',
        // Các phiếu cũ có thể lưu ghi chú tình trạng bằng tiếng Việt.
        null =>
          raw != null && RegExp(r'[^\x00-\x7F]').hasMatch(raw) ? raw : null,
      },
    };
  }

  String? _stageLabel(Object? value) =>
      switch (value?.toString().trim().toLowerCase()) {
        'hard-shell' || 'hardshell' => 'Vỏ cứng',
        'pre-molt' || 'premolt' => 'Sắp lột xác',
        'molting' => 'Đang lột xác',
        'softshell' || 'soft-shell' => 'Vỏ mềm',
        'post-molt' || 'postmolt' => 'Sau lột xác',
        _ => null,
      };

  Widget _auditTile(Map<String, dynamic> event) {
    final action = _field(event, 'action')?.toString().trim().toLowerCase();
    final title = switch (action) {
      'completed' => 'Hoàn tất nhiệm vụ',
      'cancelled' => 'Hủy nhiệm vụ',
      'reassigned' => 'Đổi người được giao',
      'line-skipped' => 'Bỏ qua cua',
      _ => 'Cập nhật nhiệm vụ',
    };
    var reason = _field(event, 'reason')?.toString().trim() ?? '';
    // API cũ ghép mã trạng thái cua vào đầu lý do khi bỏ qua một dòng.
    if (action == 'line-skipped' && reason.contains(';')) {
      final separator = reason.indexOf(';');
      final label = _crabStatus(reason.substring(0, separator));
      if (label != 'Chưa rõ') {
        reason = '$label · ${reason.substring(separator + 1).trim()}';
      }
    }
    final time = _timeField(event, 'at', 'Thời điểm');
    final subtitle = [if (time != null) time, if (reason.isNotEmpty) reason];
    return ListTile(
      dense: true,
      title: Text(title),
      subtitle: subtitle.isEmpty ? null : Text(subtitle.join('\n')),
    );
  }

  String _assignmentStatusLabel(Map<String, dynamic> row) =>
      switch (_status(row)) {
        'assigned' => 'Chờ nhận',
        'inprogress' => 'Đang thực hiện',
        'completed' => 'Hoàn tất',
        'cancelled' => 'Đã hủy',
        'pendingreview' => 'Chờ duyệt',
        _ => 'Chưa rõ trạng thái',
      };
  String _outcome(Map<String, dynamic> row) =>
      (row['outcome'] ?? row['Outcome'] ?? '').toString().toLowerCase();
  String _outcomeLabel(Map<String, dynamic> row) => switch (_outcome(row)) {
    'harvested' => 'Thu hoạch',
    'continueraising' => 'Tiếp tục nuôi',
    'died' => 'Đã chết',
    _ => 'Chưa xử lý',
  };
  String _lineStatusLabel(Map<String, dynamic> row) => switch (_status(row)) {
    'assigned' => 'Được giao',
    'eligible' => 'Đủ điều kiện',
    'inprogress' => 'Đang xử lý',
    'harvested' => 'Đã thu hoạch',
    'deferred' => 'Tiếp tục nuôi',
    'died' => 'Đã chết',
    'ineligible' => 'Không đủ điều kiện',
    'skipped' => 'Đã loại khỏi nhiệm vụ',
    'cancelled' => 'Đã hủy',
    _ => 'Chưa rõ trạng thái',
  };
  List<Map<String, dynamic>> get _lines =>
      _detail == null ? [] : _rows(_detail!['lines']);
  bool _activeLine(Map<String, dynamic> line) =>
      const {'assigned', 'eligible', 'inprogress'}.contains(_status(line));
  bool _canEditLine(
    Map<String, dynamic> line,
    Map<String, dynamic> assignment,
  ) =>
      _status(assignment) == 'inprogress' &&
      _activeLine(line) &&
      _outcome(line) != 'died';
  bool get _readyToSubmit =>
      _lines.isNotEmpty &&
      _lines.every(
        (line) => _outcome(line).isNotEmpty || _status(line) == 'skipped',
      );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = widget.initialTargetId;
      // Nạp chi tiết theo ID để giữ nguyên kiểm tra quyền của màn hình.
      if (target == null) {
        _refresh();
      } else {
        _run(() => _fetchDetail(target));
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    final user = _user;
    // Nếu đổi tài khoản trong lúc màn hình còn mở, xóa dữ liệu cũ để không
    // dùng nhầm quyền của phiên Staff trước đó.
    if (user == null || (_owner != null && _owner != user.id)) {
      setState(() {
        _tasks = [];
        _detail = null;
        _areaNames.clear();
        _areaNameError = null;
        _completedLabels = [];
        _voucherDetails.clear();
        _voucherDetailsError = null;
        _completedCrabInfo.clear();
        _completedCrabInfoError = null;
        _barcodeImages.clear();
        _barcodeImageErrors.clear();
        _mortalityRecordedLineIds.clear();
        _error = 'Phiên Staff đã thay đổi.';
      });
      return;
    }
    _owner = user.id;
    final version = ++_version;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted && version == _version) {
        setState(() => _error = harvestErrorMessage(e));
      }
    } finally {
      if (mounted && version == _version) setState(() => _busy = false);
    }
  }

  Future<void> _fetchList() async {
    final res = await _api.get<dynamic>(
      '/harvest-assignments',
      queryParameters: {if (_area != null) 'farmingAreaId': _area},
    );
    final rows = _rows(_data(res.data));
    if (!mounted || _user?.id != _owner) return;
    // API có thể trả về nhiều Assignment; lọc lại trên mobile theo cùng
    // tài khoản/khu nuôi trước khi đưa danh sách cho Staff xem.
    setState(() => _tasks = rows.where(_allowed).toList());
  }

  Future<void> _loadAreaNames() async {
    final user = _user;
    if (user == null || user.id != _owner) return;
    final missingIds = user.assignedFarmIds
        .toSet()
        .where((id) => !_areaNames.containsKey(id))
        .toList();
    if (missingIds.isEmpty) return;

    final names = <String, String>{};
    final errors = <String>[];
    await Future.wait(
      missingIds.map((id) async {
        try {
          final response = await _api.get<dynamic>('/farming-areas/$id');
          final data = _data(response.data);
          if (data is! Map) {
            throw StateError('Thông tin khu nuôi không hợp lệ.');
          }
          final name =
              (data['name'] ?? data['Name'] ?? data['code'] ?? data['Code'])
                  ?.toString()
                  .trim();
          if (name == null || name.isEmpty) {
            throw StateError('API không trả về tên khu nuôi.');
          }
          names[id] = name;
        } on Object catch (error) {
          errors.add(error.runtimeType.toString());
        }
      }),
    );

    if (!mounted || _user?.id != _owner) return;
    setState(() {
      _areaNames.addAll(names);
      _areaNameError = errors.isEmpty
          ? null
          : 'Không tải được tên của ${errors.length} khu nuôi. '
                'Vui lòng tải lại màn hình.';
    });
  }

  String _areaLabel(String? areaId) {
    if (areaId == null || areaId.isEmpty) return 'Khu nuôi';
    return _areaNames[areaId] ?? 'Tên khu chưa tải được';
  }

  Future<void> _fetchDetail(String id) async {
    final dynamic res;
    try {
      res = await _api.get<dynamic>('/harvest-assignments/$id');
    } on DioException catch (e) {
      if (mounted && const {403, 404}.contains(e.response?.statusCode))
        setState(() => _detail = null);
      rethrow;
    }
    final row = Map<String, dynamic>.from(_data(res.data) as Map);
    if (!mounted || _user?.id != _owner) return;
    // Không dựa riêng vào danh sách trước đó: kiểm tra lại quyền trên chi tiết
    // vừa tải để chặn mở Assignment ngoài phạm vi.
    if (!_allowed(row) || row['id']?.toString() != id) {
      setState(() => _detail = null);
      throw StateError('Nhiệm vụ ngoài phạm vi.');
    }
    if (_detail?['id']?.toString() != id) {
      _completedLabels = [];
      _voucherDetails.clear();
      _voucherDetailsError = null;
      _completedCrabInfo.clear();
      _completedCrabInfoError = null;
      _barcodeImages.clear();
      _barcodeImageErrors.clear();
    }
    setState(() => _detail = row);
    final pendingRefreshes = <Future<void>>[_loadVoucherDetails(row)];
    if (_status(row) == 'completed') {
      pendingRefreshes.add(_refreshCompletedCrabInfo());
    }
    await Future.wait(pendingRefreshes);
  }

  Future<void> _loadVoucherDetails(Map<String, dynamic> assignment) async {
    final rawVouchers = assignment['vouchers'] ?? assignment['Vouchers'];
    final vouchers = rawVouchers is List
        ? rawVouchers.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : <Map<String, dynamic>>[];
    final details = <String, Map<String, dynamic>>{};
    var failedCount = 0;

    await Future.wait(
      vouchers.map((voucher) async {
        final id = (voucher['id'] ?? voucher['Id'] ?? '').toString();
        if (id.isEmpty) {
          failedCount++;
          return;
        }
        try {
          final response = await _api.get<dynamic>('/harvest-vouchers/$id');
          final data = _data(response.data);
          if (data is! Map) {
            throw StateError('Chi tiết Voucher không hợp lệ.');
          }
          details[id] = Map<String, dynamic>.from(data);
        } on Object {
          failedCount++;
        }
      }),
    );

    if (!mounted || _user?.id != _owner) return;
    setState(() {
      _voucherDetails
        ..clear()
        ..addAll(details);
      _voucherDetailsError = failedCount == 0
          ? null
          : 'Không tải được chi tiết của $failedCount Voucher. '
                'Vui lòng tải lại Assignment.';
    });
  }

  bool _showFinished = false;

  // Chỉ nhiệm vụ đã hoàn tất hoặc đã hủy nằm trong nhóm đã kết thúc.
  bool _isFinished(Map<String, dynamic> task) =>
      const {'completed', 'cancelled'}.contains(_status(task));

  String _taskSubtitle(Map<String, dynamic> task) {
    final completed = _status(task) == 'completed';
    final rawTime = completed
        ? task['completedAt'] ?? task['CompletedAt']
        : task['createdAt'] ?? task['CreatedAt'];
    final time = harvestTimeLabel(rawTime, relative: true);
    return [
      '${_assignmentStatusLabel(task)} · ${task['lineCount']} cua',
      if (time != '—') '${completed ? 'Hoàn tất' : 'Giao'}: $time',
    ].join('\n');
  }

  Widget _voucherCard(Map<String, dynamic> voucher) {
    final id = (voucher['id'] ?? voucher['Id'] ?? '').toString();
    final detail = _voucherDetails[id];
    final rawLines = detail?['lines'] ?? detail?['Lines'];
    final lines = rawLines is List
        ? rawLines.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : <Map<String, dynamic>>[];
    final code = voucher['voucherCode'] ?? voucher['VoucherCode'] ?? 'Voucher';
    final status = _field(detail, 'status') == null
        ? _voucherStatus(voucher)
        : _voucherStatus(detail!);
    final time =
        _timeField(detail, 'harvestDate', 'Thu hoạch') ??
        _timeField(voucher, 'harvestDate', 'Thu hoạch');
    final quantity =
        voucher['totalQuantity'] ?? voucher['TotalQuantity'] ?? '—';
    final weight = voucher['totalWeightKg'] ?? voucher['TotalWeightKg'] ?? '—';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Phiếu $code',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text('$status · $quantity cua · $weight kg'),
            if (time != null) Text(time),
            if (detail == null)
              Text(
                _voucherDetailsError == null
                    ? 'Đang tải chi tiết cua...'
                    : 'Chưa tải được chi tiết cua của phiếu thu hoạch.',
              )
            else if (lines.isEmpty)
              const Text('Phiếu thu hoạch chưa có dòng chi tiết cua.')
            else ...[
              const SizedBox(height: 8),
              Text(
                'Chi tiết cua (${lines.length})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final line in lines) _voucherLine(line),
            ],
          ],
        ),
      ),
    );
  }

  Widget _voucherLine(Map<String, dynamic> line) {
    final condition = _conditionLabel(_field(line, 'conditionLabel'));
    final isSoftshell = (line['isSoftshell'] ?? line['IsSoftshell']) == true;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        (line['crabCode'] ?? line['CrabCode'] ?? 'Chưa có mã cua').toString(),
      ),
      subtitle: Text(
        'Hộp ${line['boxCode'] ?? line['BoxCode'] ?? '—'} · '
        '${line['weightGram'] ?? line['WeightGram'] ?? '—'} g · '
        'Hạng ${line['grade'] ?? line['Grade'] ?? '—'}'
        '${condition == null ? '' : ' · $condition'}'
        '${isSoftshell ? ' · Cua lột mềm' : ''}',
      ),
    );
  }

  Future<void> _refresh() => _run(() async {
    final id = _detail?['id']?.toString();
    await _fetchList();
    await _loadAreaNames();
    if (id != null && mounted) await _fetchDetail(id);
  });
  Future<void> _write(String action, Map<String, dynamic> body) =>
      _run(() async {
        final row = _detail;
        if (row == null || !_allowed(row))
          throw StateError('Nhiệm vụ ngoài phạm vi.');
        final id = row['id'].toString();
        // Gọi API accept/complete; sau khi thành công tải lại từ BE để trạng
        // thái trên màn hình phản ánh dữ liệu đã được máy chủ xác nhận.
        final res = await _api.post<dynamic>(
          '/harvest-assignments/$id/$action',
          data: body,
        );
        final responseData = _data(res.data);
        if (action == 'complete') {
          final result = Map<String, dynamic>.from(responseData as Map);
          final rawLabels = result['crabLabels'] ?? result['CrabLabels'];
          final labels = rawLabels is List
              ? rawLabels
                    .whereType<Map>()
                    .map((label) => Map<String, dynamic>.from(label))
                    .toList()
              : <Map<String, dynamic>>[];
          if (mounted) {
            setState(() {
              _completedLabels = labels;
              _barcodeImages.clear();
              _barcodeImageErrors.clear();
            });
            // Barcode chỉ được tải về để Staff xem/chia sẻ sau khi BE hoàn
            // tất Assignment và trả danh sách nhãn tương ứng.
            await Future.wait(labels.map(_loadBarcodeImage));
          }
        }
        if (!mounted || _user?.id != _owner) return;
        await _fetchDetail(id);
        await _fetchList();
      });

  Future<Map<String, dynamic>> _loadAssignment(String taskId) async {
    final response = await _api.get<dynamic>('/harvest-assignments/$taskId');
    final raw = _data(response.data);
    if (raw is! Map) {
      throw StateError('Chi tiết Assignment không hợp lệ.');
    }
    final assignment = Map<String, dynamic>.from(raw);
    if (!_allowed(assignment) ||
        (assignment['id'] ?? assignment['Id'])?.toString() != taskId) {
      throw StateError('Nhiệm vụ ngoài phạm vi.');
    }
    return assignment;
  }

  Future<Map<String, dynamic>> _loadCrab(String crabId) async {
    final response = await _api.get<dynamic>('/crabs/$crabId');
    final raw = _data(response.data);
    if (raw is! Map) {
      throw StateError('Hồ sơ cua trả về không hợp lệ.');
    }
    return Map<String, dynamic>.from(raw);
  }

  bool _isDeadCrab(Map<String, dynamic> crab) =>
      (crab['crabStatus'] ??
              crab['CrabStatus'] ??
              crab['status'] ??
              crab['Status'])
          ?.toString()
          .trim()
          .toLowerCase() ==
      'dead';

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
    setState(() {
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
        setState(() => _barcodeImages[barcode] = Uint8List.fromList(bytes));
      }
    } catch (e) {
      // Mã chữ vẫn được hiển thị và có thể sao chép khi ảnh không tải được.
      if (mounted) setState(() => _barcodeImageErrors[barcode] = '$e');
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
      final newPhotos = result.photos
          .where((photo) => !result.uploaded.containsKey(photo))
          .toList();
      if (newPhotos.isNotEmpty) {
        // Ảnh được tải lên trước; chỉ gửi kết quả sau khi nhận đủ URL ảnh.
        // Nhờ vậy payload kết quả không lưu URL rỗng hoặc thiếu ảnh.
        final form = FormData();
        for (final photo in newPhotos) {
          final bytes = await photo.readAsBytes();
          if (bytes.length > 8 * 1024 * 1024)
            throw StateError('Mỗi ảnh tối đa 8 MB.');
          form.files.add(
            MapEntry(
              'files',
              MultipartFile.fromBytes(
                bytes,
                filename: photo.name,
                contentType: _harvestPhotoMime(bytes),
              ),
            ),
          );
        }
        if (!mounted || !_allowed(_detail!))
          throw StateError('Phiên đã thay đổi.');
        final uploaded = await _api.post<dynamic>(
          '/crabs/$crabId/images',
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
    final notesController = TextEditingController();
    String? voucherNotes;
    try {
      voucherNotes = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hoàn tất nhiệm vụ?'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Cua thu hoạch tạo phiếu; cua nuôi tiếp được cập nhật theo '
                  'kết quả; cua chết được loại khỏi nhiệm vụ.',
                ),
                TextField(
                  controller: notesController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú phiếu thu hoạch (tùy chọn)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Kiểm tra lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, notesController.text.trim()),
              child: const Text('Hoàn tất'),
            ),
          ],
        ),
      );
    } finally {
      notesController.dispose();
    }
    // BE thực hiện các thay đổi nghiệp vụ trong bước này: tạo voucher cho cua
    // Harvested, ghi MoltingRecord khi ContinueRaising đã xác nhận lột và
    // chuyển Assignment sang Completed.
    if (voucherNotes != null &&
        mounted &&
        identical(row, _detail) &&
        _allowed(row)) {
      await _write('complete', {'voucherNotes': voucherNotes});
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    if (auth is! Authenticated ||
        auth.user.role != UserRole.farmStaff ||
        (_owner != null && auth.user.id != _owner))
      return const Scaffold(
        body: Center(
          child: Text('Chỉ Staff được giao nhiệm vụ mới có quyền truy cập.'),
        ),
      );
    final detail = _detail;
    final audit = _field(detail, 'workflowAudit');
    final allowed = _tasks.where(_allowed).toList();
    final todo = allowed.where((task) => !_isFinished(task)).toList();
    final finished = allowed.where(_isFinished).toList();
    final visible = _showFinished ? finished : todo;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nhiệm vụ thu hoạch'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            HarvestFeedback(
              title: 'Không thể xử lý nhiệm vụ',
              message: _error!,
            ),
          if (detail == null) ...[
            DropdownButton<String>(
              isExpanded: true,
              value: _area ?? '',
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Tất cả khu được giao'),
                ),
                for (final id in auth.user.assignedFarmIds.toSet())
                  DropdownMenuItem(value: id, child: Text(_areaLabel(id))),
              ],
              onChanged: _busy
                  ? null
                  : (id) {
                      setState(() {
                        _area = id == '' ? null : id;
                        _tasks = [];
                      });
                      _refresh();
                    },
            ),
            if (_areaNameError != null)
              Text(
                _areaNameError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('Cần xử lý (${todo.length})'),
                  selected: !_showFinished,
                  onSelected: (_) => setState(() => _showFinished = false),
                ),
                ChoiceChip(
                  label: Text('Đã kết thúc (${finished.length})'),
                  selected: _showFinished,
                  onSelected: (_) => setState(() => _showFinished = true),
                ),
              ],
            ),
            if (!_busy && visible.isEmpty)
              Text(
                _showFinished
                    ? 'Chưa có nhiệm vụ đã kết thúc.'
                    : 'Chưa có nhiệm vụ cần xử lý.',
              ),
            for (final task in visible)
              Card(
                child: ListTile(
                  title: Text(_areaLabel(task['farmingAreaId']?.toString())),
                  subtitle: Text(
                    '${_taskSubtitle(task)}\n${task['assignmentCode']}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy
                      ? null
                      : () => _run(() => _fetchDetail(task['id'].toString())),
                ),
              ),
          ] else if (_allowed(detail)) ...[
            TextButton.icon(
              onPressed: _busy ? null : () => setState(() => _detail = null),
              icon: const Icon(Icons.arrow_back),
              label: const Text('Danh sách nhiệm vụ'),
            ),
            Text(
              detail['assignmentCode'].toString(),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              'Khu: ${_areaLabel(detail['farmingAreaId']?.toString())} · '
              '${_assignmentStatusLabel(detail)}',
            ),
            for (final (key, title) in const [
              ('createdAt', 'Giao nhiệm vụ'),
              ('startedAt', 'Bắt đầu'),
              ('completedAt', 'Hoàn tất'),
            ])
              if (_timeField(detail, key, title) case final time?) Text(time),
            if (_areaNameError != null)
              Text(
                _areaNameError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (detail['notes'] != null) Text(detail['notes'].toString()),
            if (detail['reviewNotes'] != null)
              Text('Phản hồi Manager: ${detail['reviewNotes']}'),
            if (audit is List && audit.isNotEmpty) ...[
              Text(
                'Lịch sử nhiệm vụ',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final event in _rows(audit)) _auditTile(event),
            ],
            if (_status(detail) == 'assigned')
              FilledButton(
                onPressed: _busy ? null : () => _write('accept', {}),
                child: const Text('Nhận nhiệm vụ'),
              ),
            if (_lines.isNotEmpty)
              Text(
                'Đã xử lý ${_lines.where((line) => line['outcome'] != null).length}/${_lines.length} cua',
              ),
            if (_completedCrabInfoError != null)
              Text(
                'Nhiệm vụ đã hoàn tất, nhưng chưa tải được thông tin mới '
                'của một số cua:\n$_completedCrabInfoError',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_voucherDetailsError != null)
              Text(
                _voucherDetailsError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            for (final line in _lines)
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      title: Text('${line['crabCode']} · ${line['boxCode']}'),
                      subtitle: Text(
                        '${_lineStatusLabel(line)} · ${_outcomeLabel(line)} · ${line['pendingWeightGram'] ?? "—"} g'
                        '${_lineTimes(line)}'
                        '${_completedCrabSummary(line)}'
                        '${_outcome(line) == 'died' ? '\nĐã ghi nhận tử vong; không thể đổi sang thu hoạch.' : ''}',
                      ),
                      trailing: _canEditLine(line, detail)
                          ? TextButton.icon(
                              onPressed: _busy ? null : () => _edit(line),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Xử lý'),
                            )
                          : _outcome(line) == 'died'
                          ? const Icon(Icons.lock_outline)
                          : null,
                      onTap: _busy || !_canEditLine(line, detail)
                          ? null
                          : () => _edit(line),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 16, right: 16),
                      child: _HarvestPhotoStrip(
                        references: _photoReferences(
                          _field(line, 'pendingPhotoUrls'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_status(detail) == 'inprogress')
              FilledButton(
                onPressed: _busy || !_readyToSubmit ? null : _complete,
                child: const Text('Hoàn tất nhiệm vụ'),
              ),
            // Hiển thị các mã BE vừa tạo để Staff in và dán lên cua.
            _buildCompletedLabels(),
            if (detail['vouchers'] is List || detail['Vouchers'] is List)
              for (final voucher in _rows(
                detail['vouchers'] ?? detail['Vouchers'],
              ))
                _voucherCard(voucher),
          ],
        ],
      ),
    );
  }
}

class _LineResult {
  const _LineResult(this.body, this.photos, this.uploaded);
  final Map<String, dynamic> body;
  final List<XFile> photos;
  final Map<XFile, String> uploaded;
}

/// Hộp thoại nhập kết quả cho một cua trong Assignment.
///
/// Thu hoạch cần thông số thu hoạch; nuôi tiếp cần lý do; cua chết cần ghi nhận
/// tử vong trước khi gửi kết quả Assignment.
class _LineEditor extends StatefulWidget {
  const _LineEditor({
    required this.line,
    required this.sizeConfig,
    required this.onSave,
  });
  final Map<String, dynamic> line;
  final FarmHarvestSizeConfig sizeConfig;
  final Future<String?> Function(_LineResult result) onSave;
  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  static const _conditions = [
    'Normal',
    'Premolt',
    'Molting',
    'Softshell',
    'Problem',
    'Weak',
  ];
  static const _moltingStages = [
    'hard-shell',
    'pre-molt',
    'molting',
    'softshell',
    'post-molt',
  ];

  final _form = GlobalKey<FormState>();
  late String _outcome =
      (widget.line['outcome'] ?? widget.line['Outcome'] ?? 'Harvested')
          .toString();
  bool get _harvest => _outcome == 'Harvested';
  bool get _continueRaising => _outcome == 'ContinueRaising';
  bool get _died => _outcome == 'Died';
  late bool _molt =
      (_continueRaising || _harvest) &&
      widget.line['pendingMoltConfirmed'] == true;
  late bool _diedMoltObserved =
      _died && widget.line['pendingMoltConfirmed'] == true;
  late String? _currentCondition = _initialSelection(
    widget.line['pendingCurrentCondition'],
    _conditions,
  );
  late String? _currentMoltingStage = _initialSelection(
    widget.line['pendingCurrentMoltingStage'],
    _moltingStages,
  );
  late bool _soft = widget.line['pendingIsSoftshell'] == true;
  late final _weight = TextEditingController(
    text: widget.line['pendingWeightGram']?.toString() ?? '',
  );
  late final _length = TextEditingController(
    text: widget.line['pendingCarapaceLengthMm']?.toString() ?? '',
  );
  late final _width = TextEditingController(
    text: widget.line['pendingCarapaceWidthMm']?.toString() ?? '',
  );
  late final _reason = TextEditingController(
    text: widget.line['eligibilityReason']?.toString() ?? '',
  );
  late final _notes = TextEditingController(
    text: widget.line['pendingHarvestNotes']?.toString() ?? '',
  );
  late final _mortalityNotes = TextEditingController(
    text: 'Phát hiện chết khi kiểm tra Assignment',
  );
  final _photos = <XFile>[];
  final _localPhotoBytes = <XFile, Uint8List>{};
  final _uploadedPhotos = <XFile, String>{};
  late final List<String> _savedPhotos = _photoReferences(
    widget.line['pendingPhotoUrls'] ?? widget.line['PendingPhotoUrls'],
  );
  int get _photoCount => _savedPhotos.length + _photos.length;
  final _photoField = GlobalKey();
  bool _picking = false;
  String? _photoError;
  String? _timeError;
  String? _saveError;
  bool _saving = false;
  late DateTime _at =
      DateTime.tryParse(
        widget.line['pendingHarvestedAt']?.toString() ?? '',
      )?.toLocal() ??
      DateTime.now();
  @override
  void dispose() {
    for (final c in [
      _weight,
      _length,
      _width,
      _reason,
      _notes,
      _mortalityNotes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _number(String? v) => double.tryParse((v ?? '').replaceAll(',', '.'));

  static String? _initialSelection(Object? value, List<String> options) {
    final raw = value?.toString().trim().toLowerCase();
    if (raw == null || raw.isEmpty) return null;
    for (final option in options) {
      if (option.toLowerCase() == raw) return option;
    }
    return null;
  }

  String? _conditionForStage(String stage) => switch (stage) {
    'hard-shell' => 'Normal',
    'pre-molt' => 'Premolt',
    'molting' => 'Molting',
    'softshell' || 'post-molt' => 'Softshell',
    _ => null,
  };

  bool get _conditionStageMismatch {
    final condition = _currentCondition;
    final stage = _currentMoltingStage;
    if (condition == null || stage == null) return false;
    if (condition == 'Problem' || condition == 'Weak') return false;
    return condition != _conditionForStage(stage);
  }

  Widget _numeric(
    String title,
    TextEditingController c, {
    double max = 10000,
  }) => TextFormField(
    controller: c,
    decoration: InputDecoration(labelText: title, errorMaxLines: 2),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: (v) {
      final n = _number(v);
      if (v == null || v.trim().isEmpty) return 'Vui lòng nhập $title.';
      if (n == null || !n.isFinite || n <= 0) return 'Nhập số lớn hơn 0.';
      if (n > max) return 'Giá trị tối đa là ${max.toInt()}.';
      return null;
    },
  );
  Future<void> _pick(ImageSource source) async {
    if (_picking || _saving || _photoCount >= 3) return;
    setState(() => _picking = true);
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (source == ImageSource.camera || 3 - _photoCount == 1) {
        final file = await picker.pickImage(source: source, imageQuality: 80);
        files = file == null ? [] : [file];
      } else {
        files = await picker.pickMultiImage(
          imageQuality: 80,
          limit: 3 - _photoCount,
        );
      }
      final remaining = 3 - _photoCount;
      final previews = <XFile, Uint8List>{};
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        _harvestPhotoMime(bytes);
        if (bytes.length > 8 * 1024 * 1024) {
          throw StateError('Mỗi ảnh tối đa 8 MB.');
        }
        previews[file] = bytes;
      }
      if (!mounted) return;
      setState(() {
        if (files.isNotEmpty) {
          _photoError = files.length > remaining
              ? 'Mỗi con cua chỉ được lưu tối đa 3 ảnh thu hoạch.'
              : null;
        }
        _photos.addAll(previews.keys);
        _localPhotoBytes.addAll(previews);
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _photoError = error is StateError
              ? error.message
              : 'Không mở được ảnh. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _date() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (t != null && mounted)
      setState(() {
        _at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
        _timeError = null;
      });
  }

  Future<void> _save() async {
    if (_saving || _picking) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      Scrollable.ensureVisible(
        invalid.first.context,
        duration: const Duration(milliseconds: 180),
      );
      return;
    }
    if ((_harvest || _died) && _at.isAfter(DateTime.now())) {
      setState(
        () => _timeError = 'Thời điểm ghi nhận phải trước hoặc bằng hiện tại.',
      );
      return;
    }
    if (_harvest && (_photoCount < 1 || _photoCount > 3)) {
      FocusScope.of(context).unfocus();
      setState(
        () => _photoError = _photoCount == 0
            ? 'Vui lòng chụp hoặc chọn ít nhất 1 ảnh thu hoạch.'
            : 'Mỗi con cua chỉ được lưu tối đa 3 ảnh thu hoạch.',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = _photoField.currentContext;
        if (field != null) {
          Scrollable.ensureVisible(
            field,
            duration: const Duration(milliseconds: 180),
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final error = await widget.onSave(
      _LineResult(
        {
          'assignmentLineId': widget.line['id'] ?? widget.line['Id'],
          'outcome': _outcome,
          // Xác nhận đã lột và xác nhận vỏ còn mềm là hai lựa chọn riêng.
          if (_continueRaising || _harvest) 'moltConfirmed': _molt,
          if (_harvest) ...{
            'weightGram': _number(_weight.text),
            'sizeConfigVersion': widget.sizeConfig.version,
            'carapaceLengthMm': _number(_length.text),
            'carapaceWidthMm': _number(_width.text),
            'isSoftshell': _soft,
            'harvestedAt': _at.toUtc().toIso8601String(),
            'notes': _notes.text,
            'photoUrls': _savedPhotos,
          },
          if (_continueRaising) 'reason': _reason.text.trim(),
          if (_continueRaising && _currentCondition != null)
            'currentCondition': _currentCondition,
          if (_continueRaising && _currentMoltingStage != null)
            'currentMoltingStage': _currentMoltingStage,
          if (_died) ...{
            'mortalityDate': _at.toUtc().toIso8601String(),
            'mortalityNotes': _mortalityNotes.text.trim(),
            'moltConfirmed': _diedMoltObserved,
          },
        },
        _harvest ? List.of(_photos) : [],
        _uploadedPhotos,
      ),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveError = error?.isNotEmpty == true ? error : null;
    });
    if (error == null) Navigator.pop(context);
  }

  static const _outcomeOptions = {
    'Harvested': 'Thu hoạch',
    'ContinueRaising': 'Tiếp tục nuôi',
    'Died': 'Đã chết',
  };

  Future<void> _selectOutcome() async {
    FocusScope.of(context).unfocus();
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Chọn kết quả',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              for (final option in _outcomeOptions.entries)
                ListTile(
                  title: Text(option.value),
                  selected: _outcome == option.key,
                  trailing: _outcome == option.key
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, option.key),
                ),
            ],
          ),
        ),
      ),
    );

    // Chỉ đặt lại xác nhận lột khi nhân viên đổi kết quả.
    if (!mounted || selected == null || selected == _outcome) return;
    setState(() {
      _outcome = selected;
      _molt = false;
      _diedMoltObserved = false;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AbsorbPointer(absorbing: _saving, child: _buildDialog(context)),
  );

  Widget _buildDialog(BuildContext context) => AlertDialog(
    title: Text('Xử lý ${widget.line['crabCode']}'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: _selectOutcome,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kết quả',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          Text(_outcomeOptions[_outcome] ?? 'Chọn kết quả'),
                        ],
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down),
                  ],
                ),
              ),
              if (_continueRaising)
                CheckboxListTile(
                  title: const Text('Đã xác nhận cua lột'),
                  subtitle: const Text(
                    'Xác nhận sự kiện lột; không tự đổi condition hiện tại.',
                  ),
                  value: _molt,
                  onChanged: (v) => setState(() => _molt = v ?? false),
                ),
              if (_died)
                CheckboxListTile(
                  title: const Text('Có dấu hiệu cua đã lột trước khi chết'),
                  subtitle: const Text(
                    'Ghi nhận thời điểm kiểm tra này là thời điểm quan sát '
                    'dấu hiệu lột.',
                  ),
                  value: _diedMoltObserved,
                  onChanged: (v) =>
                      setState(() => _diedMoltObserved = v ?? false),
                ),
              if (_continueRaising) ...[
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _currentCondition,
                  decoration: const InputDecoration(
                    labelText: 'Tình trạng hiện tại',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Không thay đổi condition'),
                    ),
                    for (final condition in _conditions)
                      DropdownMenuItem<String?>(
                        value: condition,
                        child: Text(condition),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _currentCondition = value),
                  validator: (_) => _conditionStageMismatch
                      ? 'Condition không khớp với giai đoạn lột.'
                      : null,
                ),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _currentMoltingStage,
                  decoration: const InputDecoration(
                    labelText: 'Giai đoạn lột hiện tại',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Không thay đổi giai đoạn'),
                    ),
                    for (final stage in _moltingStages)
                      DropdownMenuItem<String?>(
                        value: stage,
                        child: Text(stage),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _currentMoltingStage = value),
                ),
              ],
              if (_harvest) ...[
                // Các trường này là dữ liệu đầu vào để BE tạo Harvest Line.
                _numeric('Cân nặng (g)', _weight),
                _numeric('Chiều dài mai (mm)', _length, max: 1000),
                _numeric('Chiều rộng mai (mm)', _width, max: 1000),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _weight,
                  builder: (context, value, child) => InputDecorator(
                    decoration: const InputDecoration(),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Cỡ')),
                        Text(
                          harvestSizeCode(
                                _number(value.text),
                                widget.sizeConfig.limits,
                              ) ??
                              '',
                        ),
                      ],
                    ),
                  ),
                ),
                CheckboxListTile(
                  title: const Text('Cua đã lột'),
                  value: _molt,
                  onChanged: (v) => setState(() => _molt = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('Vỏ mềm lúc thu hoạch'),
                  value: _soft,
                  onChanged: (v) => setState(() => _soft = v ?? false),
                ),
                TextButton.icon(
                  onPressed: _date,
                  icon: const Icon(Icons.schedule),
                  label: Text('Thời điểm: ${_at.toString().substring(0, 16)}'),
                ),
                TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
                Text(
                  'Ảnh thu hoạch (bắt buộc) · $_photoCount/3',
                  key: _photoField,
                ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: _saving || _picking || _photoCount >= 3
                          ? null
                          : () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Chụp ảnh'),
                    ),
                    TextButton.icon(
                      onPressed: _saving || _picking || _photoCount >= 3
                          ? null
                          : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Chọn ảnh'),
                    ),
                  ],
                ),
                if (_savedPhotos.isNotEmpty)
                  _HarvestPhotoStrip(
                    references: _savedPhotos,
                    onRemove: _saving || _picking
                        ? null
                        : (url) => setState(() {
                            _savedPhotos.remove(url);
                            _photoError = null;
                          }),
                  ),
                if (_photos.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final photo in _photos)
                        _EditablePhoto(
                          image: _HarvestPhotoImage(
                            bytes: _localPhotoBytes[photo]!,
                            label: 'Ảnh vừa chụp hoặc chọn',
                          ),
                          onRemove: _saving || _picking
                              ? null
                              : () => setState(() {
                                  _photos.remove(photo);
                                  _uploadedPhotos.remove(photo);
                                  _localPhotoBytes.remove(photo);
                                  _photoError = null;
                                }),
                        ),
                    ],
                  ),
                if (_photoError != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _photoError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ] else if (_continueRaising)
                TextFormField(
                  controller: _reason,
                  decoration: const InputDecoration(
                    labelText: 'Lý do nuôi tiếp (bắt buộc)',
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Nhập lý do' : null,
                ),
              if (_died) ...[
                const Text(
                  'Ứng dụng sẽ ghi nhận tử vong trước khi gửi kết quả Assignment.',
                ),
                TextButton.icon(
                  onPressed: _date,
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    'Thời điểm phát hiện: ${_at.toString().substring(0, 16)}',
                  ),
                ),
                TextFormField(
                  controller: _mortalityNotes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú tử vong',
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Nhập ghi chú tử vong'
                      : null,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (_timeError != null)
        HarvestFeedback(title: 'Kiểm tra thời điểm', message: _timeError!),
      if (_saveError != null)
        HarvestFeedback(title: 'Chưa lưu được kết quả', message: _saveError!),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Đang lưu...' : 'Lưu kết quả'),
      ),
    ],
  );
}

DioMediaType _harvestPhotoMime(Uint8List bytes) {
  bool startsWith(List<int> signature, [int offset = 0]) =>
      bytes.length >= offset + signature.length &&
      Iterable<int>.generate(
        signature.length,
      ).every((index) => bytes[offset + index] == signature[index]);

  if (startsWith([0xff, 0xd8, 0xff])) return DioMediaType('image', 'jpeg');
  if (startsWith([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return DioMediaType('image', 'png');
  }
  if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
      startsWith([0x57, 0x45, 0x42, 0x50], 8)) {
    return DioMediaType('image', 'webp');
  }
  throw StateError('Ảnh phải có định dạng JPEG, PNG hoặc WebP.');
}

List<String> _photoReferences(Object? value) => value is List
    ? value.whereType<String>().where((url) => url.trim().isNotEmpty).toList()
    : [];

class _HarvestPhotoStrip extends StatelessWidget {
  const _HarvestPhotoStrip({required this.references, this.onRemove});

  final List<String> references;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    if (references.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final url in references.toSet())
            _EditablePhoto(
              key: ValueKey(url),
              image: _HarvestPhotoPreview(url: url),
              onRemove: onRemove == null ? null : () => onRemove!(url),
            ),
        ],
      ),
    );
  }
}

class _EditablePhoto extends StatelessWidget {
  const _EditablePhoto({super.key, required this.image, this.onRemove});

  final Widget image;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      image,
      if (onRemove != null)
        IconButton(
          tooltip: 'Bỏ ảnh này',
          onPressed: onRemove,
          icon: const Icon(Icons.close, size: 18),
        ),
    ],
  );
}

class _HarvestPhotoPreview extends StatefulWidget {
  const _HarvestPhotoPreview({super.key, required this.url});

  final String url;

  @override
  State<_HarvestPhotoPreview> createState() => _HarvestPhotoPreviewState();
}

class _HarvestPhotoPreviewState extends State<_HarvestPhotoPreview> {
  late Future<Uint8List> _bytes = _load();

  Future<Uint8List> _load() async {
    final path = Uri.tryParse(widget.url)?.path ?? '';
    final match = RegExp(
      r'^/api/media/([0-9a-fA-F-]{36})/content$',
    ).firstMatch(path);
    if (match == null)
      throw StateError('Đường dẫn ảnh thu hoạch không hợp lệ.');
    final result = await sl<ApiClient>().get<List<int>>(
      '/media/${match[1]}/content',
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = result.data;
    if (bytes == null || bytes.isEmpty)
      throw StateError('Ảnh thu hoạch trống.');
    return Uint8List.fromList(bytes);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return IconButton(
          tooltip: 'Tải lại ảnh thu hoạch',
          onPressed: () => setState(() => _bytes = _load()),
          icon: const Icon(Icons.broken_image_outlined),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null) {
        return const SizedBox.square(
          dimension: 56,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return _HarvestPhotoImage(bytes: bytes, label: 'Ảnh thu hoạch');
    },
  );
}

class _HarvestPhotoImage extends StatelessWidget {
  const _HarvestPhotoImage({required this.bytes, required this.label});

  final Uint8List bytes;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ảnh thu hoạch'),
        content: Image.memory(bytes, fit: BoxFit.contain),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(
        bytes,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        semanticLabel: label,
      ),
    ),
  );
}
