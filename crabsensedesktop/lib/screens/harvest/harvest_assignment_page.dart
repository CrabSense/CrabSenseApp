import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../models/harvest_assignment.dart';
import '../../models/crab_status.dart';


import '../../services/cloud_api_client.dart';
import '../../services/harvest_assignment_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/harvest_time.dart';
import '../../widgets/shared/mgmt_ui.dart';
import 'manager_harvest_feedback.dart';
import 'manager_assignment_action_dialog.dart';

part 'assignment_history.dart';

/// Trang riêng để Farm Manager giao cua cho nhân viên thu hoạch.
class HarvestAssignmentPage extends StatefulWidget {
  const HarvestAssignmentPage({
    super.key,
    required this.service,
    required this.areaId,
    this.initialTargetId,
    this.openDueTab = false,
    required this.areaLabel,
    required this.isManager,
  });

  final HarvestAssignmentService service;

  /// Truyền từ MainShell để trang nhận ra khi người dùng đổi khu.
  final String areaId;
  final String? initialTargetId;
  final bool openDueTab;
  final String areaLabel;
  final bool isManager;

  @override
  State<HarvestAssignmentPage> createState() => _HarvestAssignmentPageState();
}

class _HarvestAssignmentPageState extends State<HarvestAssignmentPage> {
  void _refreshUi(VoidCallback change) => setState(change);

  final _searchController = TextEditingController();
  final _notesController = TextEditingController();
  final _selectedCrabIds = <String>{};
  final _rejectingCrabIds = <String>{};
  final _countdownClock = ValueNotifier<DateTime>(DateTime.now());
  Timer? _countdownTicker;
  List<Map<String, dynamic>> _aiCandidates = [];
  List<Map<String, dynamic>> _dueCrabs = [];
  String? _dueError;
  String? _aiError;
  late bool _showDue = widget.openDueTab;

  List<Map<String, dynamic>> get _activeCandidates =>
      _showDue ? _dueCrabs : _aiCandidates;
  final Map<String, Future<Uint8List>> _candidateImageFutures = {};

  List<HarvestAssignmentStaff> _staff = [];
  String? _selectedStaffId;
  String? _error;
  String? _staffError;
  String? _candidateError;
  String? _conflictingCrabCode;
  bool _loading = false;
  bool _submitting = false;
  bool _openingAssignment = false;
  int _loadVersion = 0;
  int _submitVersion = 0;
  List<Map<String, dynamic>> _assignments = [];
  String _assignmentSearch = '';
  DateTime? _assignmentDate;

  @override
  void initState() {
    super.initState();
    final targetId = widget.initialTargetId;
    if (targetId != null) {
      // Mở chi tiết một lần sau khi màn hình đã sẵn sàng.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAssignment({'id': targetId});
      });
    }
    if (widget.isManager) _loadData();
    debugPrint(
      '[harvest-assignment] load start: '
      'manager=${widget.isManager}, area=${widget.areaId}',
    );
  }

  @override
  void didUpdateWidget(covariant HarvestAssignmentPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Đổi khu thì tải lại dữ liệu và bỏ các lựa chọn thuộc khu cũ.
    if (oldWidget.areaId != widget.areaId && widget.isManager) {
      ++_submitVersion;
      _submitting = false;
      _notesController.clear();
      _selectedStaffId = null;
      _selectedCrabIds.clear();
      _staffError = null;
      _candidateError = null;
      _conflictingCrabCode = null;
      _staff = [];
      _aiCandidates = [];
      _dueCrabs = [];
      _dueError = null;
      _aiError = null;
      _candidateImageFutures.clear();
      _countdownTicker?.cancel();
      _assignments = [];
      _loadData();
    }
  }

  @override
  void dispose() {
    _countdownTicker?.cancel();
    _countdownClock.dispose();
    _searchController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final version = ++_loadVersion;
    final area = widget.areaId;
    final generation = widget.service.scopeGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _staffError = null;
      _candidateError = null;
      _conflictingCrabCode = null;
    });

    try {
      final staff = await widget.service.loadStaff(
        farmingAreaId: area,
      );

      // Tách lỗi từng nguồn để vẫn giao được cua đến hạn khi AI lỗi.
      List<Map<String, dynamic>> candidates = [], due = [];
      String? aiError, dueError;
      try {
        due = await widget.service.loadDueCrabs(area);
      } catch (e) {
        dueError = managerHarvestError(e);
      }
      try {
        candidates = await widget.service.loadAiHarvestCandidates(farmingAreaId: area);
      } catch (e) {
        aiError = managerHarvestError(e);
      }

      final assignments = await widget.service.loadAssignments(area);
      if (!mounted ||
          version != _loadVersion ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration) return;
      setState(() {
        _assignments = assignments;
        _dueCrabs = due;
        _dueError = dueError;
        _aiError = aiError;
        _staff = staff;
        // Ưu tiên các box có hạn gần nhất, giữ thứ tự cũ khi cùng hạn.
        _aiCandidates = [...candidates]..sort((a, b) =>
            (_deadline(a) ?? DateTime(9999)).compareTo(_deadline(b) ?? DateTime(9999)));
        _selectedCrabIds.retainAll(
          _activeCandidates.map((row) => _candidateValue(row, 'crabId')).toSet(),
        );
        _candidateImageFutures.clear();

        // Bảo đảm không giữ một nhân viên không thuộc khu đang chọn.
        if (!_staff.any((item) => item.id == _selectedStaffId)) {
          _selectedStaffId = null;
        }
      });
      _syncCountdownTicker();
    } catch (e) {
      if (mounted && version == _loadVersion) setState(() => _error = '$e');
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
    }
  }

  String _candidateValue(Map<String, dynamic> row, String key) {
    final pascal = '${key[0].toUpperCase()}${key.substring(1)}';
    return (row[key] ?? row[pascal] ?? '').toString();
  }

  DateTime? _deadline(Map<String, dynamic> row) =>
      DateTime.tryParse(_candidateValue(row, 'moltingReviewExpiresAt'));

  void _syncCountdownTicker() {
    _countdownTicker?.cancel();
    final now = DateTime.now();
    _countdownClock.value = now;
    final deadlines = _aiCandidates
        .map((row) => DateTime.tryParse(_candidateValue(row, 'moltingReviewExpiresAt')))
        .whereType<DateTime>()
        .where((deadline) => deadline.isAfter(now))
        .toList();
    if (deadlines.isEmpty) return;
    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      final tick = DateTime.now();
      final previous = _countdownClock.value;
      _countdownClock.value = tick;
      if (deadlines.any((end) => end.difference(previous).inMinutes >= 15 &&
          end.difference(tick).inMinutes < 15)) setState(() {});
      if (!deadlines.any((deadline) => deadline.isAfter(tick))) timer.cancel();
      if (deadlines.any((deadline) =>
          deadline.isAfter(previous) && !deadline.isAfter(tick))) {
        unawaited(_loadData());
      }
    });
  }

  String _moltingCountdownText(DateTime deadline, DateTime now) {
    final remaining = deadline.difference(now);
    if (remaining <= Duration.zero) return 'Cảnh báo đã hết hạn';
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);
    final level = remaining.inMinutes < 15 ? 'Không thể giao' :
        remaining <= const Duration(minutes: 30) ? 'Khẩn cấp' :
        remaining <= const Duration(hours: 1) ? 'Ưu tiên' : 'Bình thường';
    return '$level · Còn ${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _rejectMoltingCandidate(Map<String, dynamic> candidate) async {
    final crabId = _candidateValue(candidate, 'crabId');
    final notificationId = _candidateValue(candidate, 'notificationId');
    final detectionId = _candidateValue(candidate, 'detectionId');
    final isLocalReview = notificationId.isEmpty;
    if (crabId.isEmpty || (isLocalReview && detectionId.isEmpty)) {
      setState(() => _error = 'Thiếu ID cảnh báo hoặc cua để từ chối.');
      return;
    }

    setState(() {
      _rejectingCrabIds.add(crabId);
      _error = null;
    });

    try {
      if (isLocalReview) {
        widget.service.dismissUnlinkedCandidate(
          farmingAreaId: widget.areaId,
          detectionId: detectionId,
        );
      } else {
        await widget.service.rejectMoltingCandidate(
          farmingAreaId: widget.areaId,
          notificationId: notificationId,
          crabId: crabId,
        );
      }
      if (!mounted) return;
      setState(() {
        _aiCandidates.removeWhere(
          (row) => _candidateValue(row, 'crabId') == crabId,
        );
        _selectedCrabIds.remove(crabId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isLocalReview ? 'Đã bỏ qua kết quả AI.' : 'Đã ghi nhận AI báo sai.',
          ),
        ),
      );
      await _loadData();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _rejectingCrabIds.remove(crabId));
    }
  }

  Future<void> _confirmMoltingCandidate(Map<String, dynamic> candidate) async {
    final areaId = widget.areaId;
    final crabId = _candidateValue(candidate, 'crabId');
    final notificationId = _candidateValue(candidate, 'notificationId');
    final condition = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Xác nhận tình trạng cua'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'molting'),
            child: const Text('Cua đang lột'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'softshell'),
            child: const Text('Cua đã lột'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
        ],
      ),
    );
    if (!mounted ||
        condition == null ||
        areaId != widget.areaId ||
        _rejectingCrabIds.contains(crabId)) {
      return;
    }
    setState(() {
      _rejectingCrabIds.add(crabId);
      _error = null;
    });
    try {
      await widget.service.confirmMoltingCandidate(
        farmingAreaId: areaId,
        notificationId: notificationId,
        crabId: crabId,
        condition: condition,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã cập nhật tình trạng cua.')),
      );
      await _loadData();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _rejectingCrabIds.remove(crabId));
    }
  }

  Future<void> _submit() async {
    if (_submitting || _loading) return;
    if (_selectedStaffId == null || _selectedCrabIds.isEmpty) {
      setState(() {
        _staffError = _selectedStaffId == null
            ? 'Chọn nhân viên nhận việc.'
            : null;
        _candidateError = _selectedCrabIds.isEmpty
            ? 'Chọn ít nhất một con cua.'
            : null;
      });
      return;
    }

    final area = widget.areaId;
    final version = ++_submitVersion;
    final submittedIds = _selectedCrabIds.toList();
    final generation = widget.service.scopeGeneration;

    if (!_staff.any((staff) => staff.id == _selectedStaffId) ||
        !submittedIds.every(
          (id) => _activeCandidates.any(
            (candidate) => _candidateValue(candidate, 'crabId') == id,
          ),
        )) {
      setState(
        () => _error =
            'Danh sách nhân viên hoặc cua đã thay đổi. Hãy tải lại dữ liệu.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _conflictingCrabCode = null;
    });

    try {
      // Kiểm tra lại khi nhấn giao vì thời gian vẫn trôi trong lúc chọn.
      final now = DateTime.now();
      final invalid = <String>[];
      final urgent = <String>[];
      final moltIds = <String>[];
      for (final row in (_showDue ? <Map<String, dynamic>>[] : _aiCandidates)) {
        final id = _candidateValue(row, 'crabId');
        if (!submittedIds.contains(id)) continue;
        final end = _deadline(row);
        if (end == null) {
          if (_candidateValue(row, 'detectionType').toLowerCase() == 'molt') {
            invalid.add(_candidateValue(row, 'boxCode'));
            submittedIds.remove(id);
          }
          continue;
        }
        final box = _candidateValue(row, 'boxCode');
        if (end.difference(now).inMinutes < 15) {
          submittedIds.remove(id);
          invalid.add(box);
          continue;
        }
        moltIds.add(id);
        if (end.difference(now) <= const Duration(minutes: 30)) urgent.add(box);
      }
      if (submittedIds.isEmpty) {
        setState(() => _error = 'Không còn cua đủ 15 phút để phân công.');
        return;
      }
      if (urgent.isNotEmpty || invalid.isNotEmpty) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Xác nhận phân công thu hoạch'),
            content: Text([
              if (invalid.isNotEmpty) 'Loại box thiếu cảnh báo hợp lệ hoặc còn dưới 15 phút: ${invalid.join(", ")}.',
              if (urgent.isNotEmpty) 'Khẩn cấp, còn tối đa 30 phút: ${urgent.join(", ")}.',
            ].join('\n')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Quay lại')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Giao ${submittedIds.length} con')),
            ],
          ),
        );
        if (!mounted || confirm != true || version != _submitVersion ||
            area != widget.areaId || generation != widget.service.scopeGeneration) return;
      }
      final result = await widget.service.createAssignment(
        moltCrabIds: moltIds,
        rearingLimit: _showDue,
        confirmUrgent: urgent.isNotEmpty,
        farmingAreaId: area,
        assignedToUserId: _selectedStaffId!,
        crabIds: submittedIds,
        notes: _notesController.text,
      );

      final code =
          (result['displayName'] ??
                  result['DisplayName'] ??
                  'Nhiệm vụ mới')
              .toString();

      if (!mounted ||
          area != widget.areaId ||
          version != _submitVersion ||
          generation != widget.service.scopeGeneration)
        return;

      // Bỏ cua vừa giao khỏi danh sách hiện tại để tránh chọn lại ngay.
      setState(() {
        _aiCandidates.removeWhere(
          (candidate) =>
              submittedIds.contains(_candidateValue(candidate, 'crabId')),
        );
        _dueCrabs.removeWhere((row) => submittedIds.contains(_candidateValue(row, 'crabId')));
        _selectedCrabIds.clear();
        _selectedStaffId = null;
        _notesController.clear();
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Đã giao nhiệm vụ $code.')));
      await _loadData();
    } catch (e) {
      // Hiển thị lỗi BE, ví dụ cua đã nằm trong task khác.
      if (mounted &&
          version == _submitVersion &&
          area == widget.areaId &&
          generation == widget.service.scopeGeneration) {
        final message = managerHarvestError(e);
        final conflict = RegExp(
          r'^Cua (.+) đang nằm trong một task chưa hoàn tất\.$',
        ).firstMatch(message);
        setState(() {
          _error = conflict == null
              ? message
              : 'Cua ${conflict[1]} đã có nhiệm vụ đang xử lý. Bỏ chọn cua này rồi giao lại.';
          _conflictingCrabCode = conflict?[1];
        });
      }
    } finally {
      if (mounted && version == _submitVersion && area == widget.areaId)
        setState(() => _submitting = false);
    }
  }

  List<Map<String, dynamic>> get _visibleCandidates {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _activeCandidates;

    return _activeCandidates
        .where((candidate) {
          return _candidateValue(
                candidate,
                'crabCode',
              ).toLowerCase().contains(query) ||
              _candidateValue(
                candidate,
                'boxCode',
              ).toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isManager) {
      return Center(
        child: Text(
          'Chỉ Manager mới được giao nhiệm vụ thu hoạch.',
          style: bvText(color: DashboardColors.textMuted),
        ),
      );
    }

    if (widget.areaId.isEmpty)
      return const Center(child: Text('Chưa được phân công khu nuôi.'));
    return MgmtScrollablePage(
      minimumHeight: 560,
      child: _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final candidates = _visibleCandidates;

    return Column(
      children: [
        // Tiêu đề đứng yên, không nằm trong vùng cuộn.
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Row(
            children: [
              const Icon(
                Icons.assignment_add,
                color: DashboardColors.brand,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phân công thu hoạch',
                      style: bvText(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: DashboardColors.textPrimary,
                      ),
                    ),
                    Text(
                      widget.areaLabel,
                      style: bvText(color: DashboardColors.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Theo dõi nhiệm vụ đã giao',
                onPressed:
                    _loading || _submitting ? null : _showAssignmentHistory,
                icon: const Icon(Icons.history_rounded),
              ),
              IconButton(
                tooltip: 'Tải lại',
                onPressed: _loading || _submitting ? null : _loadData,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),

        // Phần form chiếm khoảng trống giữa tiêu đề và footer.
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: mgmtCardDeco(radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Nhân viên nhận việc',
                    style: bvText(
                      fontWeight: FontWeight.w700,
                      color: DashboardColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),

                  if (_loading)
                    const LinearProgressIndicator()
                  else if (_staff.isEmpty)
                    Text(
                      'Khu này chưa có nhân viên được phân công.',
                      style: bvText(color: DashboardColors.textMuted),
                    )
                  else
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _selectedStaffId,
                      decoration: _decoration('Chọn nhân viên').copyWith(
                        errorText: _staffError,
                      ),
                      items: [
                        for (final staff in _staff)
                          DropdownMenuItem(
                            value: staff.id,
                            child: Text(
                              staff.userCode == null || staff.userCode!.isEmpty
                                  ? staff.fullName
                                  : '${staff.fullName} · ${staff.userCode}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _loading || _submitting
                          ? null
                          : (value) {
                              setState(() {
                                _selectedStaffId = value;
                                _staffError = null;
                                _error = null;
                              });
                            },
                    ),

                  const SizedBox(height: 16),
                  Text(
                    'Chọn cua cần giao nhiệm vụ',
                    style: bvText(
                      fontWeight: FontWeight.w700,
                      color: DashboardColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final dueTab in [false, true])
                        ChoiceChip(
                          label: Text(dueTab
                              ? 'Đến hạn 45 ngày (${_dueCrabs.length})'
                              : 'Đề xuất từ AI'),
                          selected: _showDue == dueTab,
                          onSelected: _submitting || _loading ? null : (_) {
                            if (_showDue == dueTab) return;
                            setState(() {
                              _showDue = dueTab;
                              _selectedCrabIds.clear();
                              _candidateError = null;
                            });
                          },
                        ),
                    ],
                  ),
                  if ((_showDue ? _dueError : _aiError) case final String message)
                    Text(message, style: bvText(color: Theme.of(context).colorScheme.error)),
                  if (_candidateError != null)
                    Text(_candidateError!, style: bvText(color: Theme.of(context).colorScheme.error)),
                  const SizedBox(height: 8),

                  // Tìm kiếm nằm ngoài ListView nên không cuộn theo danh sách.
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration:
                        _decoration('Tìm theo mã cua hoặc mã hộp').copyWith(
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Đây là vùng cuộn duy nhất trong trang.
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: DashboardColors.cardBorder),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : candidates.isEmpty
                              ? Center(
                                  child: Text(
                                    _showDue ? 'Không có cua đến hạn cần giao.' :
                                    'Không có cua được AI đề xuất trong khu này.',
                                    style: bvText(
                                        color: DashboardColors.textMuted),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: candidates.length,
                                  separatorBuilder: (_, __) => Divider(
                                    height: 1,
                                    color: DashboardColors.cardBorder,
                                  ),
                                  itemBuilder: (context, index) {
                                    final candidate = candidates[index];
                                    final crabId =
                                        _candidateValue(candidate, 'crabId');
                                    if (_showDue) {
                                      final dueAt = formatHarvestInstant(_candidateValue(candidate, 'dueAt'));
                                      final stocked = formatHarvestInstant(_candidateValue(candidate, 'stockedAt'));
                                      return Material(
                                        type: MaterialType.transparency,
                                        child: CheckboxListTile(
                                        title: Text(
                                          '${_candidateValue(candidate, 'crabCode')} · '
                                          'Hộp ${_candidateValue(candidate, 'boxCode')}',
                                        ),
                                        subtitle: Text('Ngày thả $stocked · Hạn thu hoạch $dueAt'),
                                        value: _selectedCrabIds.contains(crabId),
                                        onChanged: _submitting ? null : (selected) {
                                          setState(() {
                                            if (selected == true) {
                                              _selectedCrabIds.add(crabId);
                                            } else {
                                              _selectedCrabIds.remove(crabId);
                                            }
                                            _candidateError = null;
                                            _error = null;
                                          });
                                        },
                                        ),
                                      );
                                    }
                                    final detectionId = _candidateValue(
                                        candidate, 'detectionId');
                                    final uncertain = _candidateValue(
                                            candidate, 'detectionType') ==
                                        'uncertain';
                                    final hasNotification = _candidateValue(
                                            candidate, 'notificationId')
                                        .isNotEmpty;
                                    final condition = _candidateValue(
                                            candidate, 'condition')
                                        .toLowerCase();
                                    final hasConfirmedCondition = !hasNotification &&
                                        (condition == 'molting' || condition == 'softshell');
                                    final canReject = crabId.isNotEmpty &&
                                        !hasConfirmedCondition &&
                                        (hasNotification ||
                                            detectionId.isNotEmpty);
                                    final imageFuture = detectionId.isEmpty
                                        ? null
                                        : _candidateImageFutures.putIfAbsent(
                                            detectionId,
                                            () => widget.service
                                                .loadAiDetectionImage(
                                              farmingAreaId: widget.areaId,
                                              detectionId: detectionId,
                                            ),
                                          );
                                    final confidence = double.tryParse(
                                        _candidateValue(
                                            candidate, 'confidence'));
                                    final crabStatus = _candidateValue(
                                        candidate, 'crabStatus');
                                    final statusLabel = switch (
                                        crabStatus.toLowerCase()) {
                                      'alive' => CrabLifecycleStatus.growing.label,
                                      'molting' => CrabLifecycleStatus.molting.label,
                                      _ => '',
                                    };
                                    final recordedAt = formatHarvestInstant(
                                        _candidateValue(candidate, 'detectedAt'));
                                    final reviewDeadline = DateTime.tryParse(
                                        _candidateValue(candidate, 'moltingReviewExpiresAt'));
                                    final boxLevelMoltingDetection = candidate[
                                                'isBoxLevelMoltingDetection'] ==
                                            true ||
                                        candidate[
                                                'IsBoxLevelMoltingDetection'] ==
                                            true;

                                    return Material(
                                      color: _conflictingCrabCode ==
                                              _candidateValue(candidate, 'crabCode')
                                          ? DashboardColors.risk.withValues(alpha: 0.09)
                                          : Colors.transparent,
                                      child: CheckboxListTile(
                                        value:
                                            _selectedCrabIds.contains(crabId),
                                        onChanged: _loading ||
                                                _submitting ||
                                                (!hasConfirmedCondition && !_selectedCrabIds.contains(crabId)) ||
                                                (reviewDeadline == null &&
                                                    _candidateValue(candidate, 'detectionType').toLowerCase() == 'molt') ||
                                                (reviewDeadline != null &&
                                                    reviewDeadline.difference(DateTime.now()).inMinutes < 15 &&
                                                    !_selectedCrabIds.contains(crabId)) ||
                                                crabId.isEmpty
                                            ? null
                                            : (checked) {
                                                setState(() {
                                                  if (checked == true) {
                                                    _selectedCrabIds
                                                        .add(crabId);
                                                    _candidateError = null;
                                                  } else {
                                                    _selectedCrabIds
                                                        .remove(crabId);
                                                  }
                                                  _conflictingCrabCode = null;
                                                  _error = null;
                                                });
                                              },
                                        title: Text(
                                          '${_candidateValue(candidate, 'crabCode')} · '
                                          'Hộp ${_candidateValue(candidate, 'boxCode')}',
                                        ),
                                        subtitle: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_conflictingCrabCode == _candidateValue(candidate, 'crabCode'))
                                              Text('Đã có nhiệm vụ đang xử lý.',
                                                style: bvText(color: Theme.of(context).colorScheme.error)),
                                            Text(
                                              [
                                                if (uncertain)
                                                  'Phát hiện: Chưa chắc chắn'
                                                else if (hasConfirmedCondition)
                                                  condition == 'softshell'
                                                      ? 'Cua lột mềm'
                                                      : 'Cua đang lột'
                                                else if (hasNotification)
                                                  'Nghi lột · Chờ xác nhận'
                                                else if (boxLevelMoltingDetection)
                                                  'AI nghi lột ở cấp hộp'
                                                else
                                                  'AI nghi lột',
                                                if (confidence != null)
                                                  'Độ tin cậy: ${(confidence * 100).toStringAsFixed(0)}%',
                                                if (recordedAt.isNotEmpty)
                                                  'Đã ghi nhận lúc $recordedAt (giờ Việt Nam)',
                                                if (statusLabel.isNotEmpty)
                                                  'Trạng thái: $statusLabel',
                                              ].join(' · '),
                                            ),
                                            if (!hasConfirmedCondition && hasNotification)
                                              const Text('Xác nhận tình trạng trước khi chọn cua để giao.'),
                                            if (reviewDeadline == null &&
                                                _candidateValue(candidate, 'detectionType').toLowerCase() == 'molt')
                                              const Text('Không có cảnh báo lột còn hiệu lực'),
                                            if (reviewDeadline != null)
                                              ValueListenableBuilder<DateTime>(
                                                valueListenable: _countdownClock,
                                                builder: (_, now, __) => Text(
                                                  _moltingCountdownText(
                                                      reviewDeadline, now),
                                                ),
                                              ),
                                            if (hasNotification && crabId.isNotEmpty)
                                              TextButton(
                                                onPressed: _loading ||
                                                        _submitting ||
                                                        _rejectingCrabIds.contains(crabId)
                                                    ? null
                                                    : () => _confirmMoltingCandidate(candidate),
                                                child: const Text('Xác nhận tình trạng'),
                                              ),
                                            if (canReject)
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: TextButton.icon(
                                                  onPressed: _loading ||
                                                          _submitting ||
                                                          _rejectingCrabIds
                                                              .contains(crabId)
                                                      ? null
                                                      : () =>
                                                          _rejectMoltingCandidate(
                                                              candidate),
                                                  icon: _rejectingCrabIds
                                                          .contains(crabId)
                                                      ? const SizedBox(
                                                          width: 14,
                                                          height: 14,
                                                          child:
                                                              CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                          ),
                                                        )
                                                      : const Icon(
                                                          Icons
                                                              .thumb_down_alt_outlined,
                                                          size: 16,
                                                        ),
                                                  label: Text(hasNotification
                                                      ? 'AI báo sai'
                                                      : 'Bỏ qua'),
                                                ),
                                              ),
                                          ],
                                        ),
                                        secondary: imageFuture == null
                                            ? const SizedBox(
                                                width: 96,
                                                height: 72,
                                                child: Icon(
                                                  Icons.image_outlined,
                                                ),
                                              )
                                            : FutureBuilder<Uint8List>(
                                                future: imageFuture,
                                                builder: (context, snapshot) {
                                                  if (snapshot.hasData) {
                                                    return Image.memory(
                                                      snapshot.data!,
                                                      width: 96,
                                                      height: 72,
                                                      fit: BoxFit.cover,
                                                    );
                                                  }
                                                  if (snapshot.hasError) {
                                                    return SizedBox(
                                                      width: 96,
                                                      height: 72,
                                                      child: Tooltip(
                                                        message:
                                                            'Lỗi ảnh: ${snapshot.error}',
                                                        child: const Center(
                                                          child: Text(
                                                            'Lỗi ảnh',
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: TextStyle(
                                                                fontSize: 11),
                                                          ),
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                  return const SizedBox(
                                                    width: 96,
                                                    height: 72,
                                                    child: Center(
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ),

                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesController,
                    minLines: 1,
                    maxLines: 2,
                    decoration: _decoration('Ghi chú (không bắt buộc)'),
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    ManagerHarvestFeedback(
                      title: 'Chưa thể giao nhiệm vụ',
                      message: _error!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Footer nằm ngoài vùng cuộn.
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DashboardColors.card,
              border: Border(
                top: BorderSide(color: DashboardColors.cardBorder),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_selectedCrabIds.length} cua đã chọn',
                    style: bvText(
                      fontWeight: FontWeight.w700,
                      color: DashboardColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  onPressed: _loading ||
                          _submitting ||
                          _staff.isEmpty
                      ? null
                      : _submit,
                  icon: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.assignment_turned_in_outlined),
                  label: Text(
                    _submitting ? 'Đang lưu...' :
                      'Giao nhiệm vụ',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DashboardColors.brand,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

}
