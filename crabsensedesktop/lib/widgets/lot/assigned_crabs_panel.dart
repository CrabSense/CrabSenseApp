import '../../theme/lot_detail_design.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../config/app_env.dart';
import '../../models/crab_individual.dart';
import '../../models/crab_profile.dart';
import '../../models/crab_status.dart';
import '../crab/crab_auth_image.dart';
import '../dashboard/glass_card.dart';
import '../../utils/app_formatters.dart';

class AssignedCrabsPanel extends StatefulWidget {
  const AssignedCrabsPanel({
    super.key,
    required this.crabs,
    this.loadStockingProfile,
    this.photoToken = '',
    this.onOpenStockingDetails,
    this.onManageAssignment,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final List<CrabIndividual> crabs;
  final ValueChanged<CrabIndividual>? onOpenStockingDetails;
  final Future<CrabProfile> Function(String)? loadStockingProfile;
  final String photoToken;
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
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _search.clear();
      _query = '';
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
              flex: const [3, 2, 2, 2, 2, 3, 3][i],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: cells[i],
              ),
            ),
        ],
      );

  Widget _initialConditionBadge(CrabIndividual crab) {
    return _stockingConditionBadge(crab, _text(size: 12, strong: true));
  }

  void _showStockingDetails(CrabIndividual crab) {
    final open = widget.onOpenStockingDetails;
    if (open != null) {
      open(crab);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CrabStockingDetailsPage(
          crab: crab,
          loadProfile: widget.loadStockingProfile,
          photoToken: widget.photoToken,
        ),
      ),
    );
  }

  String _currentStatus(CrabIndividual crab) {
    if (crab.lifecycleStatus == CrabLifecycleStatus.harvested) {
      return 'Đã thu hoạch';
    }
    if (crab.lifecycleStatus == CrabLifecycleStatus.dead) return 'Đã chết';
    return (crab.hasCurrentBox ?? (crab.boxName?.isNotEmpty == true))
        ? 'Còn trong hộp'
        : 'Rời hộp';
  }

  Widget _row(CrabIndividual crab) => _columns([
        _code(crab),
        Text(crab.areaName, style: _text()),
        Text(crab.rowName, style: _text()),
        Text(crab.initialBoxCode ?? '—', style: _text(strong: true)),
        Text('${crab.weightGram.toStringAsFixed(0)} g',
            style: _text(strong: true)),
        _initialConditionBadge(crab),
        Text(_currentStatus(crab), style: _text(strong: true)),
      ]);

  Widget _mobileRow(CrabIndividual crab) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _code(crab),
          const SizedBox(height: 6),
          Text('${crab.areaName} · ${crab.rowName}', style: _text(muted: true)),
          Text(
              'Hộp lúc thả: ${crab.initialBoxCode ?? '—'} · ${crab.weightGram.toStringAsFixed(0)} g',
              style: _text()),
          const SizedBox(height: 4),
          Text('Tình trạng lúc thả', style: _text(muted: true)),
          _initialConditionBadge(crab),
          Text(_currentStatus(crab), style: _text(strong: true)),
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
    final query = _query.trim().toLowerCase();
    final sorted = widget.crabs.where((crab) {
      final matchesQuery = query.isEmpty ||
          [
            crab.code,
            crab.areaName,
            crab.areaCode,
            crab.rowName,
            crab.initialBoxCode ?? '',
            crab.boxId
          ].any((value) => value.toLowerCase().contains(query));
      return matchesQuery;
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
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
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
                            'Hộp lúc thả',
                            'Trọng lượng',
                            'Tình trạng lúc thả',
                            'Trạng thái hiện tại',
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
                            onTap: () => _showStockingDetails(crab),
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

class CrabStockingDetailsPage extends StatefulWidget {
  const CrabStockingDetailsPage({
    super.key,
    this.breadcrumb,
    this.onBack,
    required this.crab,
    required this.loadProfile,
    required this.photoToken,
  });

  final CrabIndividual crab;
  final Widget? breadcrumb;
  final VoidCallback? onBack;
  final Future<CrabProfile> Function(String)? loadProfile;
  final String photoToken;

  @override
  State<CrabStockingDetailsPage> createState() => _StockingDetailsPageState();
}

class _StockingDetailsPageState extends State<CrabStockingDetailsPage> {
  late var _profile = widget.loadProfile?.call(widget.crab.id);

  @override
  Widget build(BuildContext context) {
    final crab = widget.crab;
    final stockedAt = crab.registeredAt?.toLocal();
    final weight = crab.initialWeightGram;
    final injured = crab.initialCondition?.trim().toLowerCase() == 'bị thương';
    final theme = Theme.of(context).textTheme;
    final headingStyle = theme.titleMedium?.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );
    const labelStyle = TextStyle(
      fontSize: 13,
      color: LotDetailTokens.textSecondary,
    );
    const valueStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: LotDetailTokens.textPrimary,
    );

    Widget field(String label, Widget value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: 4),
        DefaultTextStyle(style: valueStyle, child: value),
      ],
    );

    return Scaffold(
      backgroundColor: LotDetailTokens.background,
      appBar: widget.breadcrumb == null
          ? AppBar(title: const Text('Thông tin lúc thả'))
          : null,
      body: FutureBuilder<CrabProfile>(
        future: _profile,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          final loading = snapshot.connectionState == ConnectionState.waiting;
          final photos = profile?.stockingPhotos ?? const <String>[];
          final notes = profile?.initialRegistrationNotes;
          const missing = 'Chưa ghi nhận';
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (widget.breadcrumb case final breadcrumb?) ...[
                breadcrumb,
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  if (widget.onBack != null) BackButton(onPressed: widget.onBack),
                  Expanded(child: Text(crab.displayCode ?? crab.id, style: theme.headlineSmall)),
                ],
              ),
              const SizedBox(height: 16),
              if (loading) const LinearProgressIndicator(),
              if (snapshot.hasError)
                TextButton.icon(
                  onPressed: () => setState(() => _profile = widget.loadProfile?.call(crab.id)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Không tải được hồ sơ · Thử lại'),
                ),
              LayoutBuilder(builder: (context, constraints) {
                final details = GlassCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Thông tin thả cua', style: headingStyle),
                      const SizedBox(height: 16),
                      LayoutBuilder(builder: (context, detailsConstraints) {
                        const gap = 16.0;
                        final wide = detailsConstraints.maxWidth >= 360;
                        final fieldWidth = wide
                            ? (detailsConstraints.maxWidth - gap) / 2
                            : detailsConstraints.maxWidth;
                        final time = stockedAt == null
                            ? missing
                            : '${formatDate(stockedAt)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(stockedAt), alwaysUse24HourFormat: true)}';
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (final item in [
                              field('Thời điểm thả', Text(time)),
                              field('Người thả', Text(profile?.initialStockingStaffName ?? missing)),
                              field('Loại cua', Text(profile?.initialCrabType ?? missing)),
                              field('Trọng lượng lúc thả', Text(weight == null || weight <= 0
                                  ? missing : '${weight.toStringAsFixed(weight == weight.roundToDouble() ? 0 : 2)} g')),
                              field('Tình trạng lúc thả', _stockingConditionBadge(crab, valueStyle.copyWith(fontSize: 13))),
                            ])
                              SizedBox(width: fieldWidth, child: item),
                          ],
                        );
                      }),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: LotDetailTokens.border),
                      const SizedBox(height: 12),
                      field('Ghi chú lúc thả', Text(
                        notes ?? (injured ? 'Chưa ghi nhận chi tiết vết thương' : missing),
                        style: theme.bodyMedium?.copyWith(fontSize: 14, height: 1.4),
                      )),
                    ],
                  ),
                );
                final photo = GlassCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Ảnh lúc thả', style: headingStyle),
                      const SizedBox(height: 16),
                      if (photos.isNotEmpty)
                        _StockingPhotos(
                          crabId: crab.id,
                          profile: profile!,
                          token: widget.photoToken,
                        )
                      else if (snapshot.hasError)
                        const Text('Không tải được ảnh lúc thả')
                      else if (!loading)
                        const Text('Chưa có ảnh lúc thả'),
                    ],
                  ),
                );
                return constraints.maxWidth >= 720
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 3, child: details),
                        const SizedBox(width: 16),
                        Expanded(flex: 2, child: photo),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        details, const SizedBox(height: 16), photo,
                      ]);
              }),
            ],
          );
        },
      ),
    );
  }
}

class _StockingPhotos extends StatelessWidget {
  const _StockingPhotos({
    required this.crabId,
    required this.profile,
    required this.token,
  });

  final String crabId;
  final CrabProfile profile;
  final String token;

  Widget _image(String url) {
    final index = profile.imageUrls.indexOf(url);
    final isStoredAsset =
        RegExp(r'^/api/media/[0-9a-fA-F-]{36}/content$').hasMatch(url);
    return CrabAuthImage(
      crabId: index < 0 ? '' : crabId,
      index: index,
      token: token,
      proxyUrl: isStoredAsset ? Uri.parse(AppEnv.cloudApiUrl).resolve(url).toString() : null,
      fallbackUrl: url,
      fit: BoxFit.contain,
      error: const Center(child: Text('Không tải được ảnh')),
    );
  }

  void _showPhoto(BuildContext context, String url, int number) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 900,
            height: MediaQuery.sizeOf(context).height * .75,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Ảnh $number / ${profile.stockingPhotos.length}'),
                    ),
                    IconButton(
                      tooltip: 'Đóng ảnh',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: SizedBox.expand(child: _image(url)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = profile.stockingPhotos;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 440 ? 3 : 2;
        const spacing = 10.0;
        final width = (constraints.maxWidth - (columns - 1) * spacing) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < photos.length; i++)
              SizedBox(
                width: width,
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Material(
                    color: LotDetailTokens.background,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: Tooltip(
                      message: 'Xem ảnh lúc thả ${i + 1}',
                      child: InkWell(
                        onTap: () => _showPhoto(context, photos[i], i + 1),
                        child: _image(photos[i]),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

Widget _stockingConditionBadge(CrabIndividual crab, TextStyle style) {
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
          style: style.copyWith(color: foreground),
        ),
      ),
    );
  }
