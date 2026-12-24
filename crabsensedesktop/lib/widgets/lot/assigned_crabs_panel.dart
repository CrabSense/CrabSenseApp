import '../../theme/lot_detail_design.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/crab_individual.dart';
import '../dashboard/glass_card.dart';

class AssignedCrabsPanel extends StatefulWidget {
  const AssignedCrabsPanel({
    super.key,
    required this.crabs,
    this.onOpenCrab,
    this.onManageAssignment,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final List<CrabIndividual> crabs;
  final void Function(String)? onOpenCrab;
  final VoidCallback? onManageAssignment;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  @override
  State<AssignedCrabsPanel> createState() => _AssignedCrabsPanelState();
}

class _AssignedCrabsPanelState extends State<AssignedCrabsPanel> {
  int _page = 1;
  int _pageSize = 10;
  String _query = '';
  String? _area;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _areaKey(CrabIndividual crab) =>
      crab.areaId.isNotEmpty ? crab.areaId : crab.areaName;

  void _clearFilters() {
    setState(() {
      _search.clear();
      _query = '';
      _area = null;
      _page = 1;
    });
  }

  static int _compareNewest(CrabIndividual a, CrabIndividual b) {
    final at = a.registeredAt;
    final bt = b.registeredAt;
    if (at != null && bt != null) {
      final time = bt.compareTo(at);
      if (time != 0) return time;
    } else if (at != null || bt != null) {
      return at != null ? -1 : 1;
    }
    // Registrations in the same batch can share a timestamp.
    final digits = RegExp(r'(\d+)$');
    final an = BigInt.tryParse(digits.firstMatch(a.code)?.group(1) ?? '');
    final bn = BigInt.tryParse(digits.firstMatch(b.code)?.group(1) ?? '');
    if (an != null && bn != null) {
      final code = bn.compareTo(an);
      if (code != 0) return code;
    }
    final code = b.code.compareTo(a.code);
    return code != 0 ? code : b.id.compareTo(a.id);
  }

  String _registeredTime(DateTime time) {
    final d = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Widget _code(CrabIndividual crab) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(crab.code, style: _text(strong: true)),
          if (crab.registeredAt != null)
            Text(_registeredTime(crab.registeredAt!),
                style: _text(size: 12, muted: true)),
        ],
      );

  TextStyle _text(
          {double size = 14, bool strong = false, bool muted = false}) =>
      GoogleFonts.beVietnamPro(
        fontSize: size,
        fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
        color: muted ? LotDetailTokens.textSecondary : LotDetailTokens.textPrimary,
      );

  Widget _columns(List<Widget> cells) => Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: const [3, 3, 2, 3, 2, 3][i],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: cells[i],
              ),
            ),
        ],
      );

  Widget _initialConditionBadge(CrabIndividual crab) {
    final value = crab.initialCondition?.trim() ?? '';
    final (label, foreground, background) = switch (value.toLowerCase()) {
      'khỏe' => ('Khỏe', const Color(0xFF166534), const Color(0xFFDCFCE7)),
      'yếu' => ('Yếu', const Color(0xFF854D0E), const Color(0xFFFEF3C7)),
      'bị thương' => ('Bị thương', const Color(0xFF991B1B), const Color(0xFFFEE2E2)),
      _ => (value.isEmpty ? 'Chưa ghi nhận' : value,
          const Color(0xFF475569), const Color(0xFFF1F5F9)),
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: _text(size: 12, strong: true).copyWith(color: foreground),
        ),
      ),
    );
  }

  Widget _row(CrabIndividual crab) => _columns([
        _code(crab),
        Text(crab.areaName, style: _text()),
        Text(crab.rowName, style: _text()),
        Text(crab.boxName ?? '—', style: _text(strong: true)),
        Text('${crab.weightGram.toStringAsFixed(0)} g',
            style: _text(strong: true)),
        _initialConditionBadge(crab),
      ]);

  Widget _mobileRow(CrabIndividual crab) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _code(crab),
          const SizedBox(height: 6),
          Text('${crab.areaName} · ${crab.rowName}', style: _text(muted: true)),
          Text(
              'Hộp: ${crab.boxName ?? '—'} · ${crab.weightGram.toStringAsFixed(0)} g',
              style: _text()),
          const SizedBox(height: 4),
          Text('Tình trạng lúc thả', style: _text(muted: true)),
          _initialConditionBadge(crab),
        ],
      );

  Widget _emptyState() {
    if (widget.loading) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (widget.error != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Không tải được danh sách cua đã phân hộp.',
            style: _text(muted: true)),
        if (widget.onRetry != null)
          TextButton(onPressed: widget.onRetry, child: const Text('Tải lại')),
      ]);
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: LotDetailTokens.primary.withValues(alpha: .05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LotDetailTokens.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.inventory_2_outlined, color: LotDetailTokens.primary),
        const SizedBox(height: 8),
        Text('Chưa có cua được phân vào hộp',
            style: _text(size: 16, strong: true)),
        const SizedBox(height: 6),
        Text(
          widget.onManageAssignment != null
              ? 'Khi nhân viên đăng ký cua vào hộp, danh sách sẽ được cập nhật. '
                  'Bạn có thể mở phân công để giao công việc cho khu còn lại.'
              : 'Danh sách sẽ hiển thị khi cua được đăng ký vào hộp.',
          style: _text(muted: true),
        ),
        if (widget.onManageAssignment != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: widget.onManageAssignment,
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('Đến phân công thả cua'),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final areas = <String, String>{
      for (final crab in widget.crabs) _areaKey(crab): crab.areaName,
    };
    final selectedArea = areas.containsKey(_area) ? _area : null;
    final query = _query.trim().toLowerCase();
    final sorted = widget.crabs.where((crab) {
      final matchesArea =
          selectedArea == null || _areaKey(crab) == selectedArea;
      final matchesQuery = query.isEmpty ||
          [
            crab.code,
            crab.areaName,
            crab.areaCode,
            crab.rowName,
            crab.boxName ?? '',
            crab.boxId
          ].any((value) => value.toLowerCase().contains(query));
      return matchesArea && matchesQuery;
    }).toList()
      ..sort(_compareNewest);
    final pages =
        sorted.isEmpty ? 1 : (sorted.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(1, pages);
    final start = (page - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, sorted.length);
    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: LotDetailTokens.primary.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.grid_view_rounded,
                  color: LotDetailTokens.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Cua đã phân vào hộp',
                    style: _text(size: 18, strong: true)),
              ],
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: LotDetailTokens.primary.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('${widget.crabs.length} con',
                  style: _text(strong: true)),
            ),
          ]),
          const SizedBox(height: 16),
          if (widget.crabs.isEmpty)
            _emptyState()
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      labelText: 'Tìm mã cua, hộp hoặc dãy',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Xóa tìm kiếm',
                              onPressed: () => setState(() {
                                _search.clear();
                                _query = '';
                                _page = 1;
                              }),
                              icon: const Icon(Icons.clear),
                            ),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (value) => setState(() {
                      _query = value;
                      _page = 1;
                    }),
                  ),
                ),
                DropdownButton<String>(
                  value: selectedArea,
                  hint: const Text('Tất cả khu vực'),
                  items: [
                    const DropdownMenuItem<String>(
                        value: '', child: Text('Tất cả khu vực')),
                    for (final entry in areas.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) => setState(() {
                    _area = value == null || value.isEmpty ? null : value;
                    _page = 1;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (sorted.isEmpty)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Không có cua phù hợp với bộ lọc.',
                    style: _text(muted: true)),
                TextButton(
                    onPressed: _clearFilters, child: const Text('Xóa bộ lọc')),
              ])
            else
              LayoutBuilder(builder: (context, constraints) {
                final wide = constraints.maxWidth >= 680;
                return Column(
                  children: [
                    if (wide)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color:
                              LotDetailTokens.border.withValues(alpha: .25),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: _columns([
                          for (final label in [
                            'Mã cua',
                            'Khu vực',
                            'Dãy',
                            'Hộp',
                            'Trọng lượng',
                            'Tình trạng lúc thả',
                          ])
                            Text(label,
                                style:
                                    _text(size: 12, strong: true, muted: true)),
                        ]),
                      ),
                    for (final crab in sorted.sublist(start, end))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: widget.onOpenCrab == null
                                ? null
                                : () => widget.onOpenCrab!(crab.id),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 12, horizontal: 4),
                              decoration: BoxDecoration(
                                border: Border(
                                    bottom: BorderSide(
                                        color: LotDetailTokens.border)),
                              ),
                              child: wide ? _row(crab) : _mobileRow(crab),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              }),
          ],
          if (sorted.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: LotDetailTokens.border.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      DropdownButton<int>(
                        value: _pageSize,
                        underline: const SizedBox.shrink(),
                        style: _text(),
                        borderRadius: BorderRadius.circular(12),
                        items: [
                          for (final size in [10, 20, 50])
                            DropdownMenuItem(
                                value: size, child: Text('$size / trang')),
                        ],
                        onChanged: (size) {
                          if (size != null) {
                            setState(() {
                              _pageSize = size;
                              _page = 1;
                            });
                          }
                        },
                      ),
                      IconButton(
                        tooltip: 'Trang trước',
                        style: IconButton.styleFrom(
                          side: BorderSide(color: LotDetailTokens.border),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: page > 1
                            ? () => setState(() => _page = page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('Trang $page / $pages', style: _text(strong: true)),
                      IconButton(
                        tooltip: 'Trang sau',
                        style: IconButton.styleFrom(
                          side: BorderSide(color: LotDetailTokens.border),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: page < pages
                            ? () => setState(() => _page = page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
