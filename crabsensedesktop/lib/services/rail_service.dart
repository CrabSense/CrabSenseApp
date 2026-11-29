// 2026-11-30 01:03 (+07): trạng thái dùng chung cho màn "Khung ray camera" và thẻ camera của hộp.
import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/rail.dart';
import 'rail_api.dart';

class RailService extends ChangeNotifier {
  /// Có [boxId] thì tự tìm khung ray đang chứa hộp đó; không có thì xem cả khu [areaId].
  RailService({required this.api, required this.areaId, this.boxId});

  final RailApi api;
  final String areaId;
  final String? boxId;

  static const busyInterval = Duration(seconds: 3);
  static const idleInterval = Duration(seconds: 10);
  static const _runsMaxAge = Duration(seconds: 30);

  /// Chỉ các khung của khu đang chọn.
  List<RailStatus> rails = [];
  List<RailSlot> slots = [];

  /// Lượt chụp đã xong (có ảnh), mới nhất trước.
  List<RailRun> images = [];
  List<RailRun> history = [];

  bool loading = false;
  bool loadedOnce = false;
  bool historyLoading = false;
  String? error;
  String? historyError;
  String? actionError;
  String? notice;
  String? busyBoxId;

  DateTime? imageFrom;
  DateTime? imageTo;

  String? historyBoxId;
  String? historyPhase;
  DateTime? historyFrom;
  DateTime? historyTo;

  String? _railId;
  final Map<String, RailCapture> _requests = {};
  Timer? _timer;
  DateTime? _imagesAt;
  String _signature = '';
  int _generation = 0;
  Future<void>? _running;
  bool _watching = false;
  bool _disposed = false;

  RailStatus? get rail => rails.where((r) => r.id == _railId).firstOrNull;

  /// Ô của hộp đang xem (chế độ một hộp).
  RailSlot? get boxSlot => slots.where((s) => s.boxId == boxId).firstOrNull;

  Map<String, RailCapture> get requestByBox =>
      latestRequestByBox(_requests.values);

  bool get _busy =>
      rail?.currentKind != null || _requests.values.any((r) => r.isOpen);

  /// Bắt đầu tải và tự cập nhật; gọi [dispose] để dừng.
  Future<void> start() {
    _watching = true;
    return refresh(forceImages: true);
  }

  Future<void> refresh({bool forceImages = false}) {
    // Lượt tải trước chưa xong thì chờ nó, trừ khi cần tải lại ảnh.
    final running = _running;
    if (running != null && !forceImages) return running;
    late final Future<void> next;
    next = _load(++_generation, forceImages).whenComplete(() {
      // Lượt cũ bị thay thế thì không được xóa lượt mới đang chạy.
      if (!identical(_running, next)) return;
      _running = null;
      _schedule();
    });
    _running = next;
    return next;
  }

  void _schedule() {
    _timer?.cancel();
    if (!_watching || _disposed) return;
    _timer = Timer(_busy ? busyInterval : idleInterval, () => refresh());
  }

  Future<void> _load(int generation, bool forceImages) async {
    bool stale() => _disposed || generation != _generation;
    loading = true;
    _notify();
    try {
      final all = await api.rails();
      if (stale()) return;
      // Hộp mở từ nơi không biết khu thì tìm trong mọi khung được xem.
      final inArea = boxId != null && areaId.isEmpty
          ? all
          : all.where((r) => r.farmingAreaId == areaId).toList();
      var railId = _railId;
      List<RailSlot>? found;
      if (boxId != null) {
        railId = null;
        // Thử khung đang giữ trước để khỏi hỏi hết mọi khung.
        final ordered = [...inArea]
          ..sort((a, b) => a.id == _railId ? -1 : (b.id == _railId ? 1 : 0));
        for (final candidate in ordered) {
          final cells = await api.slots(candidate.id);
          if (stale()) return;
          if (cells.any((s) => s.boxId == boxId)) {
            railId = candidate.id;
            found = cells;
            break;
          }
        }
      } else if (!inArea.any((r) => r.id == railId)) {
        railId = inArea.firstOrNull?.id;
      }

      if (railId != _railId) {
        _clearRailData();
        forceImages = true;
      }
      rails = inArea;
      _railId = railId;
      final current = rail;
      if (current == null) {
        slots = [];
      } else {
        final cells = found ?? await api.slots(current.id);
        final open = await api.openCaptures(current.id);
        if (stale()) return;
        slots = cells;
        final changed = await _mergeRequests(current.id, open, stale);
        if (stale()) return;

        // Khung vừa đổi việc hoặc yêu cầu vừa kết thúc thì ảnh có thể đã mới.
        final signature =
            '${current.currentKind}|${current.currentBoxId}|${current.currentPhase}';
        final old = _imagesAt == null ||
            DateTime.now().difference(_imagesAt!) > _runsMaxAge;
        if (forceImages || changed || signature != _signature || old) {
          final runs = await api.runs(current.id,
              boxId: boxId,
              phase: 'done',
              from: imageFrom,
              to: imageTo,
              take: kRailMaxDateRangeTake);
          if (stale()) return;
          images = runsWithImage(runs);
          _imagesAt = DateTime.now();
          _signature = signature;
        }
      }
      error = null;
      loadedOnce = true;
    } catch (e) {
      if (stale()) return;
      error = '$e';
    } finally {
      if (!stale()) {
        loading = false;
        _notify();
      }
    }
  }

  /// Ghép danh sách đang mở; yêu cầu vừa biến mất thì hỏi lại kết quả cuối.
  Future<bool> _mergeRequests(
      String railId, List<RailCapture> open, bool Function() stale) async {
    final openIds = {for (final r in open) r.id};
    final gone = _requests.values
        .where((r) => r.isOpen && !openIds.contains(r.id))
        .toList();
    for (final request in gone) {
      // 2026-11-30 01:08 (+07): yêu cầu không còn trên máy chủ thì bỏ, không để hỏng cả lượt tải.
      try {
        final result = await api.capture(request.railId, request.id);
        if (stale()) return false;
        _requests[request.id] = result;
      } on RailApiException catch (e) {
        if (e.statusCode != 404) rethrow;
        if (stale()) return false;
        _requests.remove(request.id);
      }
    }
    for (final request in open) {
      _requests[request.id] = request;
    }
    return gone.isNotEmpty;
  }

  void _clearRailData() {
    slots = [];
    images = [];
    history = [];
    historyBoxId = null;
    historyError = null;
    // 2026-11-30 01:08 (+07): đổi khung giữa lúc tải lịch sử thì không để quay mãi.
    historyLoading = false;
    actionError = null;
    notice = null;
    _requests.clear();
    _imagesAt = null;
    _signature = '';
  }

  Future<void> selectRail(String id) async {
    if (id == _railId) return;
    _clearRailData();
    _railId = id;
    loadedOnce = false;
    _notify();
    await refresh(forceImages: true);
  }

  Future<void> setImageRange(DateTime? from, DateTime? to) {
    imageFrom = from;
    imageTo = to;
    images = [];
    _imagesAt = null;
    return refresh(forceImages: true);
  }

  Future<void> loadHistory() async {
    final id = _railId;
    if (id == null) return;
    historyLoading = true;
    historyError = null;
    _notify();
    final filter = (historyBoxId, historyPhase, historyFrom, historyTo);
    bool stale() =>
        _disposed ||
        id != _railId ||
        filter != (historyBoxId, historyPhase, historyFrom, historyTo);
    try {
      final runs = await api.runs(id,
          boxId: historyBoxId,
          phase: historyPhase,
          from: historyFrom,
          to: historyTo,
          take: 100);
      if (stale()) return;
      history = runs;
    } catch (e) {
      if (stale()) return;
      historyError = '$e';
    }
    historyLoading = false;
    _notify();
  }

  Future<bool> requestCapture(String targetBoxId) => _act(
        targetBoxId,
        'Đã gửi yêu cầu chụp. Hộp đang chụp dở sẽ xong trước.',
        (railId) async {
          final id = await api.requestCapture(railId, targetBoxId);
          _keep(await api.capture(railId, id));
        },
      );

  Future<bool> cancelRequest(RailCapture request) => _act(
        request.boxId,
        'Đã hủy yêu cầu chụp.',
        (railId) async {
          await api.cancelCapture(railId, request.id);
          _keep(await api.capture(railId, request.id));
        },
      );

  // 2026-11-30 01:08 (+07): đã chuyển sang khung khác thì không giữ yêu cầu của khung cũ.
  void _keep(RailCapture request) {
    if (request.railId == _railId) _requests[request.id] = request;
  }

  Future<bool> setPaused(String targetBoxId,
          {required bool paused, String? reason}) =>
      _act(
        targetBoxId,
        paused
            ? 'Đã tạm dừng chụp theo lịch cho hộp.'
            : 'Đã bật lại chụp theo lịch cho hộp.',
        (railId) =>
            api.setPaused(railId, targetBoxId, paused: paused, reason: reason),
      );

  Future<bool> _act(String targetBoxId, String done,
      Future<void> Function(String railId) action) async {
    final id = _railId;
    if (id == null || busyBoxId != null) return false;
    busyBoxId = targetBoxId;
    actionError = null;
    notice = null;
    _notify();
    var ok = false;
    try {
      await action(id);
      ok = true;
      notice = done;
    } catch (e) {
      actionError = '$e';
    }
    if (_disposed) return ok;
    // Tải lại ngay, không dùng kết quả của lượt tải bắt đầu trước thao tác.
    await refresh(forceImages: true);
    busyBoxId = null;
    _notify();
    return ok;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
