part of 'create_harvest_modal.dart';

class SelectHarvestCrabsDialog extends StatefulWidget {
  const SelectHarvestCrabsDialog({
    super.key,
    required this.crabs,
    required this.already,
    this.softshellOnly = false,
  });

  final List<HarvestableCrab> crabs;
  final Set<String> already;
  final bool softshellOnly;

  @override
  State<SelectHarvestCrabsDialog> createState() =>
      _SelectHarvestCrabsDialogState();
}

class _SelectHarvestCrabsDialogState extends State<SelectHarvestCrabsDialog> {
  late final Set<String> _sel;
  final _q = TextEditingController();
  String? _row;
  String? _box;
  HarvestEligibility? _elig;

  @override
  void initState() {
    super.initState();
    _sel = {...widget.already};
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  List<HarvestableCrab> get _filtered {
    final q = _q.text.trim().toLowerCase();
    return widget.crabs.where((c) {
      if (widget.softshellOnly && !c.readyForSoftshellExport) return false;
      if (_row != null && c.rowName != _row) return false;
      if (_box != null && c.boxCode != _box) return false;
      if (_elig != null && c.eligibility != _elig) return false;
      if (q.isEmpty) return true;
      return c.code.toLowerCase().contains(q) ||
          c.boxCode.toLowerCase().contains(q) ||
          c.rowName.toLowerCase().contains(q) ||
          c.locationLine.toLowerCase().contains(q);
    }).toList();
  }

  Iterable<HarvestableCrab> get _chosen =>
      widget.crabs.where((c) => _sel.contains(c.id));

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    final rows = {
      for (final c in widget.crabs)
        if (c.rowName.trim().isNotEmpty) c.rowName,
    }.toList()
      ..sort();
    final boxes = {
      for (final c in widget.crabs)
        if (c.boxCode.trim().isNotEmpty) c.boxCode,
    }.toList()
      ..sort();
    final selectedG = _chosen.fold<int>(0, (s, c) => s + c.weightG);
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.softshellOnly
                          ? 'Chọn cua lột'
                          : 'Chọn cua thu hoạch',
                      style: bvText(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: MgmtSearchField(
                      controller: _q,
                      onChanged: (_) => setState(() {}),
                      hint: 'Tìm mã cua...',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MgmtDropdown<String?>(
                      valueLabel: _row ?? 'Dãy',
                      items: [
                        (null, 'Tất cả dãy'),
                        for (final r in rows) (r, r),
                      ],
                      onSelected: (v) => setState(() => _row = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MgmtDropdown<String?>(
                      valueLabel: _box ?? 'Hộp',
                      items: [
                        (null, 'Tất cả hộp'),
                        for (final b in boxes) (b, b),
                      ],
                      onSelected: (v) => setState(() => _box = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MgmtDropdown<HarvestEligibility?>(
                      valueLabel: _elig == null
                          ? 'Điều kiện'
                          : harvestEligibilityLabel(_elig!),
                      items: const [
                        (null, 'Tất cả'),
                        (HarvestEligibility.eligible, 'Đạt điều kiện'),
                        (HarvestEligibility.monitoring, 'Cần xem xét'),
                        (HarvestEligibility.notEligible, 'Không đủ điều kiện'),
                      ],
                      onSelected: (v) => setState(() => _elig = v),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        widget.softshellOnly
                            ? 'Chưa có cua lột phù hợp.'
                            : 'Không còn cua phù hợp.',
                        style: bvText(color: DashboardColors.textMuted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      itemCount: items.length,
                      separatorBuilder: (_, index) =>
                          const Divider(height: 1, color: DashboardColors.mint),
                      itemBuilder: (_, i) {
                        final c = items[i];
                        final enabled = c.canSelect;
                        return CheckboxListTile(
                          dense: true,
                          value: _sel.contains(c.id),
                          onChanged: !enabled
                              ? null
                              : (v) => setState(() {
                                    if (v == true) {
                                      _sel.add(c.id);
                                    } else {
                                      _sel.remove(c.id);
                                    }
                                  }),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            c.code,
                            style: bvText(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: enabled
                                  ? DashboardColors.textPrimary
                                  : DashboardColors.textMuted,
                            ),
                          ),
                          subtitle: Text(
                            enabled
                                ? '${c.boxCode.isEmpty ? '—' : c.boxCode}  ·  ${c.weightG} g  ·  ${c.condition}'
                                : '${c.code}  ·  ${c.disableReason}',
                            style: bvText(
                              fontSize: 12,
                              color: enabled
                                  ? DashboardColors.textMuted
                                  : _kRed,
                            ),
                          ),
                          secondary: _miniElig(c),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              decoration: const BoxDecoration(
                color: DashboardColors.lightMint,
                border: Border(top: BorderSide(color: DashboardColors.mint)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Đã chọn: ${_sel.length} cua\nTổng KL gần nhất: ${(selectedG / 1000).toStringAsFixed(2)} kg',
                      style: bvText(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                  MgmtOutlineButton(
                    onTap: () => Navigator.pop(context),
                    label: 'Hủy',
                    color: DashboardColors.textMuted,
                  ),
                  const SizedBox(width: 8),
                  MgmtPrimaryButton(
                    onTap: () => Navigator.pop(context, _sel),
                    label: 'Thêm ${_sel.length} cua',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniElig(HarvestableCrab c) {
    final color = harvestEligibilityColor(c.eligibility);
    return Text(
      c.canSelect ? harvestEligibilityLabel(c.eligibility) : 'Không thể chọn',
      style: bvText(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
    );
  }
}
