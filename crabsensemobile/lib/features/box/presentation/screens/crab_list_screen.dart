
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/utils/app_back.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/models/crab_condition.dart';
import '../../data/datasources/box_remote_data_source.dart';
import '../../data/models/crab_model.dart';
import '../../../crab_lot_stocking/domain/models/crab_lot_stocking_models.dart';
import '../../../crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart';
import '../../../crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../widgets/box_history_panel.dart';
import '../widgets/crab_avatar.dart';
import '../widgets/daily_box_care_sheet.dart';

const _primary = kHomePrimary;
const _primaryDk = kHomePrimaryDark;
const _primaryBg = kHomePrimaryBg;
const _bg = kHomeBg;
const _surface = kHomeSurface;
const _textMain = kHomeTextMain;
const _textSub = kHomeTextSub;
const _border = kHomeBorder;
const _danger = kHomeDanger;

/// Trần ảnh mỗi lần nhập cua — khớp giới hạn desktop (take(10)) và request 30MB của BE.
const _maxImages = 6;

/// Dòng chính của một lựa chọn lô: "LOT-001 · Cua Cù Mau".
/// Mã lô một mình không đủ để người nuôi nhận ra lô nào.
String lotOptionLabel(({String id, String code, String name, String meta}) lot) =>
    lot.name.isEmpty ? lot.code : '${lot.code} · ${lot.name}';

/// Dòng phụ: "còn 0/2 · 04/09" — số còn lại trong lô + ngày nhập.
String lotOptionMeta(dynamic quantity, dynamic placed, String importDate) {
  final parts = <String>[];

  final q = int.tryParse('${quantity ?? ''}');
  if (q != null && q > 0) {
    final p = int.tryParse('${placed ?? ''}') ?? 0;
    parts.add('còn ${(q - p).clamp(0, q)}/$q');
  }

  final d = DateTime.tryParse(importDate);
  if (d != null) {
    parts.add(
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
    );
  }

  return parts.join(' · ');
}
/// Danh sách cua trong một hộp nuôi.
/// - Hộp trống: hiện FAB + empty state rõ ràng
/// - Có cua: danh sách + FAB thêm + nút di chuyển
class CrabListScreen extends StatefulWidget {
  const CrabListScreen({
    super.key,
    required this.boxId,
    this.boxCode,
  });

  final String boxId;
  final String? boxCode;

  @override
  State<CrabListScreen> createState() => _CrabListScreenState();
}

class _CrabListScreenState extends State<CrabListScreen> {
  List<CrabModel> _crabs = [];
  bool _loading = true;
  Object? _error;
  final _historyKey = GlobalKey<BoxHistoryPanelState>();

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await sl<BoxRemoteDataSource>().getCrabsByBox(widget.boxId);
      if (!mounted) return;
      setState(() {
        _crabs = list;
        _loading = false;
      });
      _historyKey.currentState?.reload();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _danger : _primary,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  // ── Thêm cua vào hộp ──────────────────────────────────────────────────────
  Future<void> _showAddCrabSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddCrabSheet(
        boxId: widget.boxId,
        boxCode: widget.boxCode ?? widget.boxId.substring(0, 8),
      ),
    );
    if (mounted) await _refresh();
  }

  void _showMoveCrabSheet(CrabModel crab) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MoveCrabSheet(
        crab: crab,
        currentBoxId: widget.boxId,
        onSuccess: (targetBoxCode) {
          _snack('Đã chuyển cua sang hộp $targetBoxCode');
          _refresh();
        },
      ),
    );
  }

  Future<void> _onCareResult(String result) async {
    if (mounted) await _refresh();
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final boxLabel = widget.boxCode?.isNotEmpty == true
        ? widget.boxCode!
        : widget.boxId.substring(0, 8).toUpperCase();

    return Scaffold(
      backgroundColor: _bg,
      appBar: _buildAppBar(boxLabel),
      floatingActionButton: null,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _primary))
          : _error != null
              ? _ErrorState(
                  message: _error.toString(),
                  onRetry: _refresh,
                )
              : RefreshIndicator(
                  color: _primary,
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      if (_crabs.isEmpty)
                        _EmptyState(onAdd: _showAddCrabSheet)
                      else ...[
                        _CrabTile(
                          crab: _crabs.first,
                          index: 1,
                          onTap: () => context.push(
                            RoutePaths.crabDetails(
                              _crabs.first.id,
                              boxId: widget.boxId,
                              boxCode: widget.boxCode,
                            ),
                            extra: _crabs.first,
                          ),
                          onMove: () => _showMoveCrabSheet(_crabs.first),
                        ),
                        const SizedBox(height: 12),
                        DailyBoxCareSheet(
                          key: ValueKey(_crabs.first.id),
                          boxId: widget.boxId,
                          boxCode: widget.boxCode ??
                              widget.boxId.substring(0, 8),
                          crab: _crabs.first,
                          embedded: true,
                          onResult: _onCareResult,
                        ),
                      ],
                      // Chưa có cua ⇒ KHÔNG hiện biểu đồ. Không có cua thì không có phiếu,
                      // và biểu đồ sẽ dựng 7 ngày giá trị 0 rồi vẽ thành đường phẳng ở
                      // "Không ăn"/"Yếu" — trông như đã theo dõi và cua bỏ ăn, trong khi
                      // thực tế hộp trống.
                      if (_crabs.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        BoxHistoryPanel(
                          key: _historyKey,
                          boxId: widget.boxId,
                          boxCode: widget.boxCode,
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }

  PreferredSizeWidget _buildAppBar(String boxLabel) {
    return PreferredSize(
      preferredSize: const Size.fromHeight(64),
      child: Material(
        color: _surface,
        elevation: 0,
        child: SafeArea(
          bottom: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 6, 8, 8),
            decoration: const BoxDecoration(
              color: _surface,
              border: Border(
                bottom: BorderSide(color: _border),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: _primaryDk,
                    size: 18,
                  ),
                  onPressed: () => appBack(context),
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _primaryBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border),
                  ),
                  child: const Icon(
                    Icons.inventory_2_rounded,
                    size: 18,
                    color: _primaryDk,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Hộp $boxLabel',
                        style: const TextStyle(
                          color: _primaryDk,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'Cua · phiếu · lịch sử',
                        style: TextStyle(
                          color: _textSub,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _refresh,
                    borderRadius: BorderRadius.circular(12),
                    child: Ink(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: CrabSenseColors.primaryMuted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _border),
                      ),
                      child: const Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: _primaryDk,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Crab tile ──────────────────────────────────────────────────────────────────
class _CrabTile extends StatelessWidget {
  const _CrabTile({
    required this.crab,
    required this.index,
    required this.onTap,
    required this.onMove,
  });

  final CrabModel crab;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final tag = crabDisplayTag(crab);
    final weightG = crab.weight.round();
    // Tình trạng cua lấy từ trường `Condition` của BE rồi quy về 5 nhãn của
    // [BoxStatus] — cùng bảng với thẻ hộp và app desktop. Trước đây huy hiệu in
    // nhãn chi tiết ("Đang lột", "Cua lột mềm", "Có vấn đề", "Cua yếu") nên
    // cùng một con cua lại mang chữ khác với thẻ hộp.
    final status = displayStatusOf(CrabCondition.tryParse(crab.condition));
    final statusColor = status.color;
    final statusLabel = status.label;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border),
            boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 6, offset: Offset(0, 2))],
          ),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              // Avatar
              const CrabAvatar(size: 46),
              const SizedBox(width: 12),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tag, style: const TextStyle(fontWeight: FontWeight.w700, color: _textMain, fontSize: 14)),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.monitor_weight_outlined, size: 13, color: _textSub),
                        const SizedBox(width: 4),
                        Text('${weightG}g', style: const TextStyle(color: _textSub, fontSize: 12)),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      // Bỏ "vỏ / lột" khỏi dòng phụ: BE không trả `moltingStage` nên
                      // trước đây lúc nào cũng in "Vỏ cứng", mà tình trạng lột đã có
                      // huy hiệu ngay trên rồi.
                      '${crabSpeciesVi(crab.species)} • ${crabSourceVi(crab.source)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _textSub, fontSize: 11),
                    ),
                  ],
                ),
              ),
              // Move button
              IconButton(
                tooltip: 'Di chuyển sang hộp khác',
                icon: const Icon(Icons.swap_horiz_rounded, color: _textSub, size: 22),
                onPressed: onMove,
              ),
              const Icon(Icons.chevron_right_rounded, color: _textSub, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Empty state ────────────────────────────────────────────────────────────────
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        children: [
          const CrabAvatar(size: 72),
          const SizedBox(height: 16),
          const Text(
            'Hộp chưa có cua',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _textMain,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Mỗi hộp chỉ nuôi 1 con. Nhấn nút bên dưới để nhập cua.',
            style: TextStyle(
              color: _textSub,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 22),
          ElevatedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, color: Colors.white),
            label: const Text(
              'Thêm cua ngay',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryDk,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Error state ────────────────────────────────────────────────────────────────
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: _danger, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: _textSub)),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              label: const Text('Thử lại', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Bottom sheet: Thêm cua ────────────────────────────────────────────────────
class _AddCrabSheet extends StatefulWidget {
  const _AddCrabSheet({required this.boxId, required this.boxCode});

  final String boxId;
  final String boxCode;

  @override
  State<_AddCrabSheet> createState() => _AddCrabSheetState();
}

class _AddCrabSheetState extends State<_AddCrabSheet> {
  final _provider = CrabLotStockingProvider.fromServices();
  String? _areaId;
  String? _selectedAssignmentId;
  String? _error;
  bool _loading = true;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _loadLots();
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }

  Future<void> _loadLots() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedAssignmentId = null;
    });
    try {
      final response = await sl<ApiClient>().get<dynamic>(
        ApiConstants.boxDetails(widget.boxId),
      );
      final body = response.data;
      final box = body is Map ? body['data'] : null;
      final areaId = box is Map ? box['farmingAreaId']?.toString() : null;
      if (areaId == null || areaId.isEmpty) {
        throw const FormatException('Missing farming area.');
      }
      if (!mounted) return;
      await _provider.loadTasks();
      if (!mounted) return;
      setState(() {
        _areaId = areaId;
        _error = _provider.taskError;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không tải được lô nhập. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openTask(CrabLotStockingTask task) async {
    if (_opening || !_provider.canOpenTask(task)) return;
    setState(() => _opening = true);
    final generation = _provider.scopeGeneration;
    try {
      final details = await _provider.loadDetails(task);
      if (!mounted || !_provider.isScopeCurrent(generation)) return;
      if (details == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Không tải được chi tiết thả cua.')),
        );
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CrabLotStockingDetailScreen(
            provider: _provider,
            task: task,
            expectedScopeGeneration: generation,
            registrationBoxId: widget.boxId,
          ),
        ),
      );
      if (!mounted || !_provider.isScopeCurrent(generation)) return;
      _provider.clearDetails();
      await _loadLots();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _provider,
    builder: (context, _) {
      final tasks = _provider.tasks.where((task) =>
          _provider.canOpenTask(task) &&
          task.farmingAreaId.toLowerCase() == _areaId?.toLowerCase() &&
          task.closedAt == null &&
          task.remainingQuantity > 0 &&
          (task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned ||
              task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress)
      ).toList();
      final selected = tasks
          .where((task) => task.assignmentId == _selectedAssignmentId)
          .firstOrNull ?? tasks.firstOrNull;

      return SafeArea(
        top: false,
        child: Material(
          color: _surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Nhập cua · ${widget.boxCode}',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                if (_loading)
                  const LinearProgressIndicator()
                else if (selected == null) ...[
                  Text(_error ?? 'Chưa có lô được giao thả cua tại khu của hộp này.'),
                  TextButton(onPressed: _loadLots, child: const Text('Tải lại')),
                ] else ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey(selected.assignmentId),
                    initialValue: selected.assignmentId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Lô nhập'),
                    items: [
                      for (final task in tasks)
                        DropdownMenuItem(
                          value: task.assignmentId,
                          child: Text(
                            '${task.lotCode} · còn ${task.remainingQuantity} con',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _opening
                        ? null
                        : (id) => setState(() => _selectedAssignmentId = id),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _opening ? null : () => _openTask(selected),
                    child: const Text('Mở nhiệm vụ thả cua'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

// ── Bottom sheet: Di chuyển cua ───────────────────────────────────────────────
class MoveCrabSheet extends StatefulWidget {
  const MoveCrabSheet({
    super.key,
    required this.crab,
    required this.currentBoxId,
    required this.onSuccess,
  });
  final CrabModel crab;
  final String currentBoxId;
  final void Function(String targetBoxCode) onSuccess;

  @override
  State<MoveCrabSheet> createState() => _MoveCrabSheetState();
}

class _MoveCrabSheetState extends State<MoveCrabSheet> {
  final _api = sl<ApiClient>();
  List<Map<String, dynamic>> _boxes = [];
  Map<String, dynamic>? _selectedBox;
  bool _loading = true;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _loadBoxes();
  }

  Future<void> _loadBoxes() async {
    try {
      final r = await _api.get<dynamic>('/boxes/available');
      final data = r.data;
      List<dynamic> items = [];
      if (data is List) {
        items = data;
      } else if (data is Map) {
        final nested = data['data'];
        if (nested is Map) {
          items = (nested['emptyBoxes'] as List?) ??
              (nested['items'] as List?) ??
              (nested['data'] as List?) ??
              const [];
        } else {
          items = (data['emptyBoxes'] as List?) ??
              (data['items'] as List?) ?? const [];
        }
      }
      setState(() {
        _boxes = items
            .where((b) => b is Map && b['id'] != widget.currentBoxId)
            .map((b) => {
                  'id': b['id'] as String,
                  'code': (b['code'] ?? b['id']) as String,
                  'rowName': b['rowName']?.toString(),
                  'areaName': b['areaName']?.toString(),
                })
            .toList();
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);
    }
  }

  Future<void> _move() async {
    if (_selectedBox == null) return;
    setState(() => _moving = true);
    try {
      // POST /allocations/transfer — di chuyển cua
      await _api.post<dynamic>('/allocations/transfer', data: {
        'crabId': widget.crab.id,
        'sourceBoxId': widget.currentBoxId,
        'destinationBoxId': _selectedBox!['id'],
      });
      if (mounted) {
        Navigator.pop(context);
        widget.onSuccess(_selectedBox!['code'] as String);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Lỗi chuyển cua: $e'),
          backgroundColor: _danger,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      decoration: const BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: _primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Di chuyển cua sang hộp khác',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _textMain),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Cân nặng: ${widget.crab.weight.round()}g',
            style: const TextStyle(color: _textSub),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: _primary))
          else if (_boxes.isEmpty)
            const Text('Không có hộp khác để chuyển', style: TextStyle(color: _textSub))
          else ...[
            const Text('Chọn hộp đích', style: TextStyle(fontWeight: FontWeight.w600, color: _textMain)),
            const SizedBox(height: 8),
            DropdownButtonFormField<Map<String, dynamic>>(
              value: _selectedBox,
              isExpanded: true,
              isDense: true,
              hint: const Text(
                'Chọn hộp...',
                style: TextStyle(color: Color(0xFF9DB3C2)),
                overflow: TextOverflow.ellipsis,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
              ),
              items: _boxes.map((b) {
                final label = [b['code'], b['rowName'], b['areaName']]
                    .whereType<String>()
                    .where((s) => s.trim().isNotEmpty)
                    .join(' • ');
                return DropdownMenuItem(
                  value: b,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (v) => setState(() => _selectedBox = v),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: (_selectedBox == null || _moving) ? null : _move,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primary,
                  disabledBackgroundColor: const Color(0xFFB2DFDB),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: _moving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Chuyển cua', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
