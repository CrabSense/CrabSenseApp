import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/crab_individual.dart';
import '../../theme/dashboard_theme.dart';
import '../dashboard/glass_card.dart';

class AssignedCrabsPanel extends StatefulWidget {
  const AssignedCrabsPanel({
    super.key,
    required this.crabs,
    this.onOpenCrab,
  });

  final List<CrabIndividual> crabs;
  final void Function(String)? onOpenCrab;

  @override
  State<AssignedCrabsPanel> createState() => _AssignedCrabsPanelState();
}

class _AssignedCrabsPanelState extends State<AssignedCrabsPanel> {
  int _page = 1;
  int _pageSize = 10;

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
      GoogleFonts.notoSans(
        fontSize: size,
        fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
        color: muted ? DashboardColors.textMuted : DashboardColors.textPrimary,
      );

  Widget _columns(List<Widget> cells) => Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: const [3, 3, 2, 3, 2][i],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: cells[i],
              ),
            ),
        ],
      );

  Widget _row(CrabIndividual crab) => _columns([
        _code(crab),
        Text(crab.areaName, style: _text()),
        Text(crab.rowName, style: _text()),
        Text(crab.boxName ?? '—', style: _text(strong: true)),
        Text('${crab.weightGram.toStringAsFixed(0)} g',
            style: _text(strong: true)),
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
        ],
      );

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.crabs]..sort(_compareNewest);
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
                color: DashboardColors.brand.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.grid_view_rounded,
                  color: DashboardColors.brand),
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
                color: DashboardColors.brand.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('${widget.crabs.length} con',
                  style: _text(strong: true)),
            ),
          ]),
          const SizedBox(height: 16),
          if (widget.crabs.isEmpty)
            Text('Chưa có cua được phân vào hộp.', style: _text(muted: true))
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
                            DashboardColors.cardBorder.withValues(alpha: .25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _columns([
                        for (final label in [
                          'Mã cua',
                          'Khu vực',
                          'Dãy',
                          'Hộp',
                          'Khối lượng'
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
                                      color: DashboardColors.cardBorder)),
                            ),
                            child: wide ? _row(crab) : _mobileRow(crab),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }),
          if (sorted.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: DashboardColors.cardBorder.withValues(alpha: .16),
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
                          side: BorderSide(
                              color: DashboardColors.cardBorder),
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
                          side: BorderSide(
                              color: DashboardColors.cardBorder),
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
