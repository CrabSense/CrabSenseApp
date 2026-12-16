import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/harvest_assignment.dart';
import '../../models/crab_status.dart';
import '../../models/production_models.dart';
import '../../services/harvest_assignment_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/harvest_time.dart';
import '../../widgets/shared/mgmt_ui.dart';

/// Trang riêng để Farm Manager giao cua cho nhân viên thu hoạch.
class HarvestAssignmentPage extends StatefulWidget {
  const HarvestAssignmentPage({
    super.key,
    required this.service,
    required this.areaId,
    this.initialTargetId,
    required this.areaLabel,
    required this.isManager,
  });

  final HarvestAssignmentService service;

  /// Truyền từ MainShell để trang nhận ra khi người dùng đổi khu.
  final String areaId;
  final String? initialTargetId;
  final String areaLabel;
  final bool isManager;

  @override
  State<HarvestAssignmentPage> createState() => _HarvestAssignmentPageState();
}

class _HarvestAssignmentPageState extends State<HarvestAssignmentPage> {
  final _searchController = TextEditingController();
  final _notesController = TextEditingController();
  final _selectedCrabIds = <String>{};
  final _rejectingCrabIds = <String>{};
  final _countdownClock = ValueNotifier<DateTime>(DateTime.now());
  Timer? _countdownTicker;
  List<Map<String, dynamic>> _aiCandidates = [];
  final Map<String, Future<Uint8List>> _candidateImageFutures = {};

  List<HarvestAssignmentStaff> _staff = [];
  String? _selectedStaffId;
  String? _error;
  bool _loading = false;
  bool _submitting = false;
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
      _staff = [];
      _aiCandidates = [];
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
    });

    try {
      final staff = await widget.service.loadStaff(
        farmingAreaId: area,
      );

      /// Lấy danh sách cua do AI gợi ý thu hoạch, để hiển thị ảnh phát hiện AI.
      final candidates = await widget.service.loadAiHarvestCandidates(
        farmingAreaId: area,
      );

      final assignments = await widget.service.loadAssignments(area);
      if (!mounted ||
          version != _loadVersion ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration) return;
      setState(() {
        _assignments = assignments;
        _staff = staff;
        _aiCandidates = candidates;
        _selectedCrabIds.retainAll(
          candidates.map((row) => _candidateValue(row, 'crabId')).toSet(),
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
    return 'Còn ${hours.toString().padLeft(2, '0')}:'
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
            child: const Text('Cua đã lột và vỏ mềm'),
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
    if (_submitting ||
        _loading ||
        _selectedStaffId == null ||
        _selectedCrabIds.isEmpty) {
      return;
    }

    final area = widget.areaId;
    final version = ++_submitVersion;
    final submittedIds = _selectedCrabIds.toList(growable: false);
    final generation = widget.service.scopeGeneration;

    if (!_staff.any((staff) => staff.id == _selectedStaffId) ||
        !submittedIds.every(
          (id) => _aiCandidates.any(
            (candidate) => _candidateValue(candidate, 'crabId') == id,
          ),
        )) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final result = await widget.service.createAssignment(
        farmingAreaId: area,
        assignedToUserId: _selectedStaffId!,
        crabIds: submittedIds,
        notes: _notesController.text,
      );

      final code = (result['assignmentCode'] ??
              result['AssignmentCode'] ??
              'Nhiệm vụ mới')
          .toString();

      if (!mounted ||
          area != widget.areaId ||
          version != _submitVersion ||
          generation != widget.service.scopeGeneration) return;

      // Bỏ cua vừa giao khỏi danh sách hiện tại để tránh chọn lại ngay.
      setState(() {
        _aiCandidates.removeWhere(
          (candidate) => submittedIds.contains(
            _candidateValue(candidate, 'crabId'),
          ),
        );
        _selectedCrabIds.clear();
        _selectedStaffId = null;
        _notesController.clear();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã giao nhiệm vụ $code.')),
      );
      await _loadData();
    } catch (e) {
      // Hiển thị lỗi BE, ví dụ cua đã nằm trong task khác.
      if (mounted && version == _submitVersion && area == widget.areaId)
        setState(() => _error = '$e');
    } finally {
      if (mounted && version == _submitVersion && area == widget.areaId)
        setState(() => _submitting = false);
    }
  }

  List<Map<String, dynamic>> get _visibleAiCandidates {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _aiCandidates;

    return _aiCandidates.where((candidate) {
      return _candidateValue(candidate, 'crabCode')
              .toLowerCase()
              .contains(query) ||
          _candidateValue(candidate, 'boxCode').toLowerCase().contains(query);
    }).toList(growable: false);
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
    final candidates = _visibleAiCandidates;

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
                      value: _selectedStaffId,
                      decoration: _decoration('Chọn nhân viên'),
                      items: [
                        for (final staff in _staff)
                          DropdownMenuItem(
                            value: staff.id,
                            child: Text(
                              staff.userCode == null || staff.userCode!.isEmpty
                                  ? staff.fullName
                                  : '${staff.fullName} · ${staff.userCode}',
                            ),
                          ),
                      ],
                      onChanged: _loading || _submitting
                          ? null
                          : (value) {
                              setState(() {
                                _selectedStaffId = value;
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
                                      color: Colors.transparent,
                                      child: CheckboxListTile(
                                        value:
                                            _selectedCrabIds.contains(crabId),
                                        onChanged: _loading ||
                                                _submitting ||
                                                crabId.isEmpty
                                            ? null
                                            : (checked) {
                                                setState(() {
                                                  if (checked == true) {
                                                    _selectedCrabIds
                                                        .add(crabId);
                                                  } else {
                                                    _selectedCrabIds
                                                        .remove(crabId);
                                                  }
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
                                                if (recordedAt != '—')
                                                  'Đã ghi nhận lúc $recordedAt (giờ Việt Nam)',
                                                if (statusLabel.isNotEmpty)
                                                  'Trạng thái: $statusLabel',
                                              ].join(' · '),
                                            ),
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
                    Text(
                      _error!,
                      style: bvText(
                        color: DashboardColors.risk,
                        fontWeight: FontWeight.w600,
                      ),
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
              color: Colors.white,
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
                          _staff.isEmpty ||
                          _selectedStaffId == null ||
                          _selectedCrabIds.isEmpty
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
                    _submitting ? 'Đang giao...' : 'Giao nhiệm vụ',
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

  Future<void> _showAssignmentHistory() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => Dialog(
          child: SizedBox(
            width: 760,
            height: MediaQuery.of(context).size.height * 0.8,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _assignmentHistory(dialogContext, setDialogState),
            ),
          ),
        ),
      ),
    );
  }

  Widget _assignmentHistory(
      BuildContext dialogContext, StateSetter setDialogState) {
    final query = _assignmentSearch.trim().toLowerCase();

    final filtered = _assignments.where((item) {
      final code = (item['assignmentCode'] ?? item['AssignmentCode'] ?? '')
          .toString()
          .toLowerCase();
      final id = (item['id'] ?? item['Id'] ?? '').toString().toLowerCase();

      final matchesText =
          query.isEmpty || code.contains(query) || id.contains(query);

      final createdAt = parseHarvestInstant(_field(item, 'createdAt'));

      final matchesDate = _assignmentDate == null ||
          (createdAt != null && DateUtils.isSameDay(
            harvestVietnamCalendarDay(createdAt), _assignmentDate,
          ));

      return matchesText && matchesDate;
    }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Theo dõi nhiệm vụ thu hoạch',
                style: bvText(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: 'Đóng',
              onPressed: () => Navigator.pop(dialogContext),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Tìm theo mã nhiệm vụ hoặc ID.
        TextField(
          onChanged: (value) {
            setDialogState(() => _assignmentSearch = value);
          },
          decoration: _decoration('Tìm theo mã hoặc ID nhiệm vụ').copyWith(
            prefixIcon: const Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 8),

        // Chọn ngày tạo nhiệm vụ; bấm lại nút Xóa ngày để bỏ lọc.
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                final today = harvestVietnamCalendarDay(DateTime.now());
                final selected = await showDatePicker(
                  context: dialogContext,
                  initialDate: _assignmentDate ?? today,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );

                if (selected != null && mounted) {
                  setDialogState(() => _assignmentDate = selected);
                }
              },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                _assignmentDate == null
                    ? 'Lọc theo ngày'
                    : 'Ngày ${harvestCalendarDate(_assignmentDate!)}',
              ),
            ),
            if (_assignmentDate != null) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setDialogState(() => _assignmentDate = null),
                child: const Text('Xóa ngày'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),

        if (_loading) const LinearProgressIndicator(),
        const SizedBox(height: 8),

        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    _assignments.isEmpty
                        ? 'Khu này chưa có nhiệm vụ.'
                        : 'Không tìm thấy nhiệm vụ phù hợp.',
                    style: bvText(color: DashboardColors.textMuted),
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = filtered[index];

                    String text(String lower, String upper) =>
                        (item[lower] ?? item[upper] ?? '').toString();

                    int number(String lower, String upper) {
                      final value = item[lower] ?? item[upper];
                      if (value is num) return value.toInt();
                      return int.tryParse(value?.toString() ?? '') ?? 0;
                    }

                    final id = text('id', 'Id');
                    final code = text('assignmentCode', 'AssignmentCode');
                    final status = text('status', 'Status');
                    final total = number('lineCount', 'LineCount');
                    final harvested =
                        number('harvestedCount', 'HarvestedCount');
                    final deferred = number('deferredCount', 'DeferredCount');
                    final completedLines = harvested + deferred;

                    final progress = total == 0
                        ? 0.0
                        : (completedLines / total).clamp(0.0, 1.0).toDouble();

                    final staffId =
                        text('assignedToUserId', 'AssignedToUserId');

                    final createdLabel = _timeLabel(item, 'createdAt', 'Tạo lúc');

                    return Card(
                      child: ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                code.isEmpty ? 'Nhiệm vụ' : code,
                                style: bvText(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Chip(label: Text(_assignmentStatusLabel(status))),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _personLabel('Nhân viên', staffId),
                            Text(
                              [createdLabel, '$completedLines/$total cua đã xử lý']
                                  .whereType<String>().join(' · '),
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(value: progress),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openAssignment(item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _assignmentStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'assigned':
        return 'Chờ nhận';
      case 'inprogress':
        return 'Đang thực hiện';
      case 'completed':
        return 'Hoàn tất';
      case 'cancelled':
        return 'Đã hủy';
      case 'pendingreview':
        return 'Chờ duyệt';
      default:
        return 'Chưa rõ trạng thái';
    }
  }

  Object? _field(Map row, String key) =>
      row[key] ?? row['${key[0].toUpperCase()}${key.substring(1)}'];

  String? _timeLabel(Map row, String key, String title) {
    final time = parseHarvestInstant(_field(row, key));
    return time == null ? null : '$title: ${formatHarvestInstant(time)}';
  }

  Widget _personLabel(String role, Object? rawId, {Object? suppliedName}) {
    final id = rawId?.toString().trim() ?? '';
    final name = suppliedName?.toString().trim() ?? '';
    final label = Text('$role: ${name.isNotEmpty && name != '—' ? name : _personName(id)}');
    return id.isEmpty ? label : Tooltip(message: 'ID tài khoản: $id', child: label);
  }

  String _personName(String id) {
    if (id.isEmpty) return 'Chưa ghi nhận';
    final currentName = widget.service.signedInUserName(id);
    if (currentName != null) return currentName;
    // Danh sách nhân viên đã được API giới hạn theo khu và quyền Manager.
    for (final staff in _staff) {
      if (staff.id.trim().toLowerCase() != id.toLowerCase()) continue;
      final name = staff.fullName.trim();
      return name.isNotEmpty ? name : 'Chưa có tên';
    }
    return 'Chưa tra được tên';
  }

  String _auditActionLabel(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'completed' => 'Hoàn tất nhiệm vụ',
        'cancelled' => 'Hủy nhiệm vụ',
        'reassigned' => 'Đổi người được giao',
        'line-skipped' => 'Bỏ qua cua',
        _ => 'Cập nhật nhiệm vụ',
      };

  String _voucherStatusLabel(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'pendingapproval' => 'Chờ duyệt',
        'approved' => 'Đã duyệt',
        'rejected' => 'Đã từ chối',
        'planned' => 'Đã lên kế hoạch',
        'inprogress' => 'Đang thực hiện',
        'completed' => 'Hoàn tất',
        'cancelled' => 'Đã hủy',
        _ => 'Chưa rõ trạng thái',
      };

  List<String> _lineTimes(Map line) => [
        if (_timeLabel(line, 'checkedAt', 'Kiểm tra lúc') case final time?) time,
        if ((_timeLabel(line, 'harvestedAt', 'Thu hoạch lúc') ??
                _timeLabel(line, 'pendingHarvestedAt', 'Giờ ghi nhận'))
            case final time?)
          time,
      ];

  String _assignmentLineStatusLabel(Object? raw) {
    final status = raw?.toString() ?? '';
    switch (status.trim().toLowerCase()) {
      case 'assigned':
        return 'Được giao';
      case 'eligible':
        return 'Đủ điều kiện';
      case 'inprogress':
        return 'Đang xử lý';
      case 'harvested':
        return 'Đã thu hoạch';
      case 'deferred':
        return 'Tiếp tục nuôi';
      case 'died':
        return 'Đã chết';
      case 'ineligible':
        return 'Không đủ điều kiện';
      case 'skipped':
        return 'Đã loại khỏi nhiệm vụ';
      case 'cancelled':
        return 'Đã hủy';
      default:
        return 'Chưa rõ trạng thái';
    }
  }

  String _assignmentOutcomeLabel(Object? raw) {
    final outcome = raw?.toString() ?? '';
    return switch (outcome.trim().toLowerCase()) {
      'harvested' => 'Thu hoạch',
      'continueraising' => 'Tiếp tục nuôi',
      'died' => 'Đã chết',
      _ => 'Chưa xử lý',
    };
  }

  Future<void> _openAssignment(Map<String, dynamic> item) async {
    final area = widget.areaId;
    final id = (item['id'] ?? '').toString();
    try {
      final generation = widget.service.scopeGeneration;
      final detail = await widget.service.loadAssignmentDetail(area, id);
      if (!mounted ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration) return;
      final lines = detail['lines'];
      final vouchers = detail['vouchers'];
      final status = (detail['status'] ?? '').toString().toLowerCase();
      final open = const {'assigned', 'inprogress'}.contains(status);
      final unworked = open &&
          detail['submittedAt'] == null &&
          lines is List &&
          lines.whereType<Map>().every((l) =>
              l['outcome'] == null &&
              l['checkedAt'] == null &&
              l['pendingMoltConfirmed'] != true);
      final audit = detail['workflowAudit'];
      final decision = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: Text((detail['assignmentCode'] ?? 'Chi tiết nhiệm vụ')
                    .toString()),
                content: SizedBox(
                    width: 600,
                    child: SingleChildScrollView(
                        child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Trạng thái: '
                          '${_assignmentStatusLabel((detail['status'] ?? '').toString())}',
                        ),
                        _personLabel('Nhân viên được giao', _field(detail, 'assignedToUserId')),
                        const Text('Giờ Việt Nam (UTC+7)'),
                        for (final (key, label) in const [
                          ('createdAt', 'Giao lúc'),
                          ('startedAt', 'Bắt đầu lúc'),
                          ('submittedAt', 'Gửi lúc'),
                          ('reviewedAt', 'Duyệt lúc'),
                          ('completedAt', 'Hoàn tất lúc'),
                        ])
                          if (_timeLabel(detail, key, label) case final time?) Text(time),
                        Text('Ghi chú: ${detail['notes'] ?? '—'}'),
                        if (detail['submissionNotes'] != null)
                          Text('Ghi chú Staff: ${detail['submissionNotes']}'),
                        if (detail['reviewNotes'] != null)
                          Text('Phản hồi Manager: ${detail['reviewNotes']}'),
                        const Divider(),
                        if (lines is List)
                          for (final line in lines.whereType<Map>())
                            ListTile(
                                title: Text(
                                    '${line['crabCode'] ?? line['CrabCode'] ?? '—'} · ${_assignmentLineStatusLabel(line['status'] ?? line['Status'])}'),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Hộp: ${_field(line, 'boxCode') ?? '—'} · Kết quả: ${_assignmentOutcomeLabel(_field(line, 'outcome'))} · ${_field(line, 'weightGram') ?? _field(line, 'pendingWeightGram') ?? '—'} g'),
                                    for (final time in _lineTimes(line)) Text(time),
                                    if (_field(line, 'checkedByUserId') case final checker?)
                                      _personLabel('Người kiểm tra', checker),
                                    if ((_field(line, 'notes') ?? _field(line, 'eligibilityReason')) case final note?)
                                      Text(note.toString()),
                                  ],
                                )),
                        if (audit is List && audit.isNotEmpty) ...[
                          const Divider(),
                          const Text('Lịch sử xử lý'),
                          for (final event
                              in audit.whereType<Map>().toList().reversed)
                            ListTile(
                                dense: true,
                                title: Text(_auditActionLabel(_field(event, 'action'))),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (_timeLabel(event, 'at', 'Thời điểm') case final time?) Text(time),
                                    _personLabel('Người xử lý', _field(event, 'actorId'),
                                      suppliedName: _field(event, 'actorName')),
                                    if (_field(event, 'reason') case final reason?) Text(reason.toString()),
                                  ],
                                )),
                        ],
                        const Divider(),
                        const Text('Phiếu thu hoạch liên quan'),
                        if (vouchers is List)
                          for (final rawVoucher in vouchers.whereType<Map>())
                            ListTile(
                              title: Text(
                                '${rawVoucher['voucherCode'] ?? rawVoucher['VoucherCode'] ?? '—'}'
                                ' · ${_voucherStatusLabel(_field(rawVoucher, 'status'))}',
                              ),
                              subtitle: Text(
                                [
                                  '${_field(rawVoucher, 'totalQuantity') ?? 0} cua'
                                      ' · ${_field(rawVoucher, 'totalWeightKg') ?? 0} kg',
                                  _timeLabel(rawVoucher, 'harvestDate', 'Thu hoạch lúc'),
                                ].whereType<String>().join('\n'),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _openVoucherDetail(
                                area,
                                Map<String, dynamic>.from(rawVoucher),
                              ),
                            ),
                      ],
                    ))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Đóng')),
                  if (unworked)
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, 'cancel'),
                        child: const Text('Hủy nhiệm vụ')),
                  if (unworked)
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, 'reassign'),
                        child: const Text('Giao lại')),
                ],
              ));
      if (decision == null ||
          !mounted ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration ||
          _submitting) return;
      if (decision == 'cancel' ||
          decision == 'reassign' ||
          decision.startsWith('skip:')) {
        await _handleAssignmentException(
            area, id, generation, decision, detail);
        return;
      }
      final confirm = decision == 'confirm';
      String? notes;
      if (confirm) {
        final yes = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('Xác nhận thu hoạch?'),
                  content: const Text(
                      'Kiểm tra kết quả thực tế trước khi xác nhận. Backend sẽ tạo phiếu và giải phóng hộp của cua thu hoạch.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Hủy')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Xác nhận'))
                  ],
                ));
        if (yes != true) return;
      } else {
        var reason = '';
        notes = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('Yêu cầu Staff bổ sung'),
                  content: TextField(
                      maxLength: 1000,
                      maxLines: 3,
                      onChanged: (v) => reason = v,
                      decoration:
                          const InputDecoration(labelText: 'Lý do bắt buộc')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Hủy')),
                    FilledButton(
                        onPressed: () {
                          if (reason.trim().isNotEmpty)
                            Navigator.pop(ctx, reason.trim());
                        },
                        child: const Text('Gửi yêu cầu'))
                  ],
                ));
        if (notes == null) return;
      }
      if (!mounted ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration ||
          _submitting) return;
      final version = ++_submitVersion;
      setState(() => _submitting = true);
      try {
        await widget.service
            .reviewAssignment(area, id, confirm: confirm, notes: notes);
        if (!mounted || version != _submitVersion || area != widget.areaId)
          return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(confirm
                ? 'Đã xác nhận nhiệm vụ.'
                : 'Đã gửi yêu cầu bổ sung.')));
        await _loadData();
      } finally {
        if (mounted && version == _submitVersion && area == widget.areaId)
          setState(() => _submitting = false);
      }
    } catch (e) {
      if (mounted && area == widget.areaId)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _openVoucherDetail(
    String areaId,
    Map<String, dynamic> voucher,
  ) async {
    final voucherId = (voucher['id'] ?? voucher['Id'] ?? '').toString();

    if (voucherId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voucher không có ID hợp lệ.')),
      );
      return;
    }

    try {
      final detail = await widget.service.loadVoucherDetail(
        areaId,
        voucherId,
      );

      if (!mounted || areaId != widget.areaId) return;

      String value(Map<String, dynamic> data, String key) {
        final pascalKey = '${key[0].toUpperCase()}${key.substring(1)}';
        final result = data[key] ?? data[pascalKey];
        return result == null || result.toString().isEmpty
            ? '—'
            : result.toString();
      }

      final rawLines = detail['lines'] ?? detail['Lines'];
      final lines = rawLines is List
          ? rawLines
              .whereType<Map>()
              .map((line) => Map<String, dynamic>.from(line))
              .toList()
          : <Map<String, dynamic>>[];

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(value(detail, 'voucherCode')),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trạng thái: ${_voucherStatusLabel(_field(detail, 'status'))}'),
                  if (_timeLabel(detail, 'harvestDate', 'Thu hoạch lúc') case final time?)
                    Text(time),
                  Text('Khu: ${value(detail, 'areaName')}'),
                  _personLabel('Người thực hiện', _field(detail, 'performedByUserId'),
                    suppliedName: _field(detail, 'performedByName')),
                  Text('Số lượng: ${value(detail, 'totalQuantity')} cua'),
                  Text('Tổng khối lượng: ${value(detail, 'totalWeightKg')} kg'),
                  if (value(detail, 'notes') != '—')
                    Text('Ghi chú: ${value(detail, 'notes')}'),
                  const Divider(),
                  const Text(
                    'Chi tiết từng cua',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (lines.isEmpty)
                    const Text('Voucher chưa có dòng cua.')
                  else
                    for (final line in lines)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${value(line, 'crabCode')} · '
                          '${value(line, 'weightGram')} g',
                        ),
                        subtitle: Text(
                          'Hộp: ${value(line, 'boxCode')} · '
                          'Phân loại: ${value(line, 'grade')} · '
                          'Mai: ${value(line, 'carapaceLengthMm')} × '
                          '${value(line, 'carapaceWidthMm')} mm · '
                          'Lột mềm: ${value(line, 'isSoftshell')}',
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không tải được chi tiết Voucher: $error')),
      );
    }
  }

  Future<void> _handleAssignmentException(String area, String id,
      int generation, String decision, Map<String, dynamic> detail) async {
    final action = decision.startsWith('skip:') ? 'skip' : decision;
    final lineId = action == 'skip' ? decision.substring(5) : null;
    final staff = action == 'reassign'
        ? (await widget.service.loadStaff(farmingAreaId: area))
            .where((s) => s.id != detail['assignedToUserId']?.toString())
            .toList()
        : <HarvestAssignmentStaff>[];
    if (!mounted ||
        area != widget.areaId ||
        generation != widget.service.scopeGeneration ||
        _submitting) return;
    var reason = '';
    String? staffId;
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
                  title: Text(action == 'cancel'
                      ? 'Hủy nhiệm vụ'
                      : action == 'reassign'
                          ? 'Giao lại nhiệm vụ'
                          : 'Xử lý ngoại lệ cua'),
                  content: SizedBox(
                      width: 480,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(action == 'skip'
                            ? 'Chỉ dùng khi cua đã được ghi nhận chết, thất lạc hoặc đổi vị trí. Kết quả cũ được giữ lại, không đưa dòng này vào phiếu.'
                            : 'Chỉ thực hiện khi nhiệm vụ chưa có kết quả. Không thay đổi trạng thái cua hoặc hộp.'),
                        if (action == 'reassign') ...[
                          DropdownButton<String>(
                              isExpanded: true,
                              value: staffId,
                              hint: const Text('Chọn Staff khác'),
                              items: staff
                                  .map((s) => DropdownMenuItem(
                                      value: s.id, child: Text(s.fullName)))
                                  .toList(),
                              onChanged: (value) =>
                                  setDialogState(() => staffId = value)),
                          if (staff.isEmpty)
                            const Text('Không có Staff khác trong khu.'),
                        ],
                        TextField(
                            maxLength: 1000,
                            maxLines: 3,
                            decoration: const InputDecoration(
                                labelText: 'Lý do bắt buộc'),
                            onChanged: (value) =>
                                setDialogState(() => reason = value)),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Quay lại')),
                    FilledButton(
                        onPressed: reason.trim().isEmpty ||
                                (action == 'reassign' && staffId == null)
                            ? null
                            : () => Navigator.pop(ctx, true),
                        child: const Text('Xác nhận')),
                  ],
                )));
    if (yes != true ||
        !mounted ||
        area != widget.areaId ||
        generation != widget.service.scopeGeneration ||
        _submitting) return;
    final version = ++_submitVersion;
    setState(() => _submitting = true);
    try {
      await widget.service.handleAssignmentException(area, id,
          action: action, reason: reason, staffId: staffId, lineId: lineId);
      if (!mounted || version != _submitVersion || area != widget.areaId)
        return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã cập nhật nhiệm vụ.')));
      await _loadData();
    } finally {
      if (mounted && version == _submitVersion && area == widget.areaId)
        setState(() => _submitting = false);
    }
  }

  /// Dùng chung kiểu input với các màn hình quản trị hiện tại.
  InputDecoration _decoration(String hint) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: DashboardColors.cardBorder),
    );

    return InputDecoration(
      hintText: hint,
      hintStyle: bvText(
        fontSize: 12.5,
        color: DashboardColors.textMuted,
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 12,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(
          color: DashboardColors.brand,
          width: 1.4,
        ),
      ),
    );
  }
}
