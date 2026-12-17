import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/water_analysis.dart';
import 'cloud_api_client.dart';

class WaterAnalysisService extends ChangeNotifier {
  WaterAnalysisService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;

  WaterAnalysisSnapshot? _snapshot;
  bool _loading = false;
  bool _starting = false;
  bool _stopping = false;
  bool _savingSample = false;
  String? _error;
  String? _historyError;
  String? _systemError;
  Timer? _poll;
  int _epoch = 0;
  bool get _writing => _starting || _stopping || _savingSample;

  WaterAnalysisSnapshot? get snapshot => _snapshot;
  bool get loading => _loading;
  bool get starting => _starting;
  bool get stopping => _stopping;
  bool get savingSample => _savingSample;
  String? get error => _error;
  String? get historyError => _historyError;
  String? get systemError => _systemError ?? _snapshot?.systemError;
  bool get isRunning => _snapshot?.active?.isRunning == true;
  bool get canStart => _snapshot?.canStart == true && !isRunning && !_starting;

  List<WaterAnalysisBlocker> get blockers =>
      _snapshot?.blockers ?? const <WaterAnalysisBlocker>[];

  void updateSession(AuthSession session) {
    ++_epoch;
    _poll?.cancel();
    _error = _systemError = _historyError = null;
    _loading = _starting = _stopping = _savingSample = false;
    _session = session;
    _snapshot = null;
    notifyListeners();
  }

  Future<void> load({bool silent = false}) async {
    if (_loading || _writing) return;
    final epoch = _epoch;
    _loading = true;
    if (!silent) {
      _error = null;
      _historyError = null;
      _systemError = null;
      notifyListeners();
    }
    try {
      final raw = await _api.fetchWaterAnalysis(
        _session.token,
        _session.selectedFarm.id,
      );
      if (epoch != _epoch) return;
      _snapshot = WaterAnalysisSnapshot.fromJson(raw);
      _error = null;
      _historyError = null;
      _systemError = _snapshot?.systemError;
      if (!silent || !isRunning) _syncPoll();
    } on CloudApiException catch (e) {
      if (epoch != _epoch) return;
      if (e.statusCode == 401 || e.statusCode == 403) {
        _poll?.cancel();
        _snapshot = null;
      }
      _error = e.message;
    } catch (e) {
      if (epoch != _epoch) return;
      _error = '$e';
    } finally {
      if (epoch == _epoch) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> start({
    required String analyte,
    String? sampleSource,
    String? sampleLocation,
    String? notes,
  }) async {
    if (_loading || _writing || isRunning) return false;
    if (_snapshot?.canStart != true) {
      _error = _snapshot?.blockers.isNotEmpty == true
          ? 'Chưa thể bắt đầu: ${_snapshot!.blockers.map((b) => '${b.label}: ${b.reason}').join(' • ')}'
          : 'Hệ thống chưa sẵn sàng.';
      notifyListeners();
      return false;
    }
    final epoch = _epoch;
    _starting = true;
    _error = null;
    notifyListeners();
    try {
      final raw = await _api.startWaterAnalysis(
        _session.token,
        _session.selectedFarm.id,
        analyte: analyte,
        sampleSource: sampleSource,
        sampleLocation: sampleLocation,
        notes: notes,
      );
      if (epoch != _epoch) return false;
      _snapshot = WaterAnalysisSnapshot.fromJson(raw);
      _syncPoll();
      return true;
    } on CloudApiException catch (e) {
      if (epoch != _epoch) return false;
      _error = e.message;
      return false;
    } catch (e) {
      if (epoch != _epoch) return false;
      _error = '$e';
      return false;
    } finally {
      if (epoch == _epoch) {
        _starting = false;
        notifyListeners();
      }
    }
  }

  Future<bool> stop() async {
    if (_loading || _writing || !isRunning) return false;
    final epoch = _epoch;
    _stopping = true;
    _error = null;
    notifyListeners();
    try {
      final raw = await _api.stopWaterAnalysis(
        _session.token,
        _session.selectedFarm.id,
      );
      if (epoch != _epoch) return false;
      _snapshot = WaterAnalysisSnapshot.fromJson(raw);
      _syncPoll();
      return true;
    } on CloudApiException catch (e) {
      if (epoch != _epoch) return false;
      _error = e.message;
      return false;
    } catch (e) {
      if (epoch != _epoch) return false;
      _error = '$e';
      return false;
    } finally {
      if (epoch == _epoch) {
        _stopping = false;
        notifyListeners();
      }
    }
  }

  Future<WaterAnalysisDetail> fetchDetail(String runId) async {
    final epoch = _epoch;
    final raw = await _api.fetchWaterAnalysisDetail(
      _session.token,
      _session.selectedFarm.id,
      runId,
    );
    if (epoch != _epoch) throw StateError('Khu nuôi đã thay đổi.');
    return WaterAnalysisDetail.fromJson(raw);
  }

  Future<bool> updateSample({
    required String sampleSource,
    String? sampleLocation,
    String? notes,
  }) async {
    if (_loading || _writing) return false;
    final epoch = _epoch;
    _savingSample = true;
    _error = null;
    notifyListeners();
    try {
      final raw = await _api.updateWaterAnalysisSample(
        _session.token,
        _session.selectedFarm.id,
        sampleSource: sampleSource,
        sampleLocation: sampleLocation,
        notes: notes,
      );
      if (epoch != _epoch) return false;
      _snapshot = WaterAnalysisSnapshot.fromJson(raw);
      return true;
    } on CloudApiException catch (e) {
      if (epoch != _epoch) return false;
      _error = e.message;
      return false;
    } catch (e) {
      if (epoch != _epoch) return false;
      _error = '$e';
      return false;
    } finally {
      if (epoch == _epoch) {
        _savingSample = false;
        notifyListeners();
      }
    }
  }

  void _syncPoll() {
    _poll?.cancel();
    if (!isRunning) return;
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_tick());
    });
  }

  Future<void> _tick() => load(silent:true);

  @override
  void dispose() {
    ++_epoch;
    _poll?.cancel();
    super.dispose();
  }
}
