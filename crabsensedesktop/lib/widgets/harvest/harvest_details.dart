part of 'harvest_tab_widgets.dart';

class HarvestDetailPanel extends StatefulWidget {
  const HarvestDetailPanel({
    super.key,
    required this.slip,
    required this.onClose,
    required this.onTransfer,
    required this.onComplete,
    required this.onPrint,
    required this.onPdf,
    this.onViewCrab,
    this.loadPhoto,
  });

  final HarvestSlipDetail? slip;
  final VoidCallback onClose;
  final VoidCallback onTransfer;
  final VoidCallback onComplete;
  final VoidCallback onPrint;
  final VoidCallback onPdf;
  final ValueChanged<HarvestLineItem>? onViewCrab;
  final Future<Uint8List> Function(String)? loadPhoto;

  @override
  State<HarvestDetailPanel> createState() => _HarvestDetailPanelState();
}

class _HarvestDetailPanelState extends State<HarvestDetailPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.slip;
    if (s == null) {
      return Container(
        decoration: mgmtCardDeco(radius: 16),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chi tiết phiếu thu hoạch',
              style: bvText(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 20),
            Text(
              'Chọn một phiếu để xem cua và truy xuất nguồn gốc.',
              style: bvText(color: DashboardColors.textMuted),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: mgmtCardDeco(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Chi tiết phiếu thu hoạch',
                    style: bvText(fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          Expanded(
            child: ScrollConfiguration(
              behavior:
                  ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          s.code,
                          style: bvText(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        MgmtStatusBadge(
                          label: s.statusLabel,
                          color: harvestUiStatusColor(s.uiStatus),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.harvestedAt == null
                          ? s.harvestDate
                          : formatHarvestInstant(s.harvestedAt),
                      style: bvText(
                        fontSize: 12.5,
                        color: DashboardColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _kv(
                      'Khu vực',
                      '${s.areaCode.ifEmpty(s.farmingAreaId ?? '')}\n(${s.area})',
                    ),
                    _kv(
                      'Người thực hiện',
                      s.performedBy.isEmpty ? '—' : s.performedBy,
                    ),
                    _kv('Số cua thu hoạch', '${s.quantity} con'),
                    _kv(
                      'Tổng trọng lượng',
                      '${s.totalWeightKg.toStringAsFixed(2)} kg',
                    ),
                    _kv('Loại sản phẩm', s.productTypeLabel),
                    _kv(
                      'Ghi chú',
                      (s.note == null || s.note!.trim().isEmpty)
                          ? '—'
                          : s.note!,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Danh sách cua (${s.lines.length})',
                      style: bvText(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    for (final line in s.lines) ...[
                      _DetailCrabRow(
                          line: line,
                          onView: widget.onViewCrab,
                          loadPhoto: widget.loadPhoto),
                      const SizedBox(height: 8),
                    ],
                    if (s.photoUrls.isNotEmpty ||
                        s.lines.every((line) => line.photoUrls.isEmpty)) ...[
                      const SizedBox(height: 8),
                      Text('Hình ảnh',
                          style: bvText(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      if (s.photoUrls.isEmpty)
                        Text('Không có hình ảnh.',
                            style: bvText(color: DashboardColors.textMuted))
                      else
                        _HarvestPhotoThumbnails(
                            urls: s.photoUrls.take(4),
                            loadPhoto: widget.loadPhoto),
                    ],
                    const SizedBox(height: 16),
                    // Tạm ẩn thao tác chuyển phiếu sang bán hàng.
                    // if (s.canTransferToSale)
                    //   MgmtPrimaryButton(
                    //     icon: Icons.shopping_cart_outlined,
                    //     label: 'Chuyển sang bán hàng',
                    //     onTap: onTransfer,
                    //   ),
                    if (s.canComplete) ...[
                      const SizedBox(height: 8),
                      MgmtPrimaryButton(
                        icon: Icons.check_rounded,
                        label: 'Xác nhận kết quả',
                        onTap: widget.onComplete,
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (s.rejectionReason?.isNotEmpty == true)
                      Text('Lý do từ chối: ${s.rejectionReason}'),
                    if (s.adjustmentReason?.isNotEmpty == true)
                      Text('Lý do điều chỉnh: ${s.adjustmentReason}'),
                    if (s.approvedQuantity != null)
                      Text('Số cua đã duyệt: ${s.approvedQuantity}'),
                    if ((s.executionShortfallCount ?? 0) > 0)
                      Text(
                        'Thiếu so với duyệt: ${s.executionShortfallCount} · ${s.executionShortfallReason ?? "—"}',
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            k,
            style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
          ),
          Text(v, style: bvText(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _DetailCrabRow extends StatelessWidget {
  const _DetailCrabRow({required this.line, this.onView, this.loadPhoto});
  final HarvestLineItem line;
  final ValueChanged<HarvestLineItem>? onView;
  final Future<Uint8List> Function(String)? loadPhoto;

  @override
  Widget build(BuildContext context) {
    final size = line.widthMm != null && line.lengthMm != null
        ? '${line.widthMm!.round()} × ${line.lengthMm!.round()} mm'
        : '—';
    final gender = line.gender.isEmpty ? '' : ' • ${line.gender}';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _CrabThumb(url: line.imageUrl, size: 46),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.crabCode.isEmpty ? '—' : line.crabCode,
                  style: bvText(fontWeight: FontWeight.w800),
                ),
                Text(
                  '${line.boxCode.isEmpty ? '—' : line.boxCode}  ·  ${line.crabType.ifEmpty('Cua biển')}$gender',
                  style: bvText(
                    fontSize: 11.5,
                    color: DashboardColors.textMuted,
                  ),
                ),
                Text(
                  'Trọng lượng thu hoạch: ${line.weightG} g',
                  style: bvText(fontSize: 12),
                ),
                Text(
                  'Cỡ: ${line.grade.trim().toUpperCase().ifEmpty('—')}',
                  style: bvText(fontSize: 12),
                ),
                Text(
                  'Kích thước: $size',
                  style: bvText(fontSize: 12, color: DashboardColors.textMuted),
                ),
                const SizedBox(height: 4),
                _EligibilityBadge(
                  eligibility: line.passed
                      ? HarvestEligibility.eligible
                      : HarvestEligibility.notEligible,
                ),
                if (line.photoUrls.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _HarvestPhotoThumbnails(
                      urls: line.photoUrls, loadPhoto: loadPhoto),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: onView == null ? null : () => onView!(line),
            child: Text(
              'Xem cua →',
              style: bvText(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DashboardColors.brand,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HarvestPhotoThumbnails extends StatelessWidget {
  const _HarvestPhotoThumbnails({required this.urls, required this.loadPhoto});

  final Iterable<String> urls;
  final Future<Uint8List> Function(String)? loadPhoto;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final url in urls.toSet())
            if (RegExp(r'^/api/media/[a-fA-F0-9-]{36}/content$')
                .hasMatch(Uri.tryParse(url)?.path ?? ''))
              if (loadPhoto != null)
                _PrivateHarvestThumbnail(
                    key: ValueKey(url), load: () => loadPhoto!(url))
              else
                const Icon(Icons.image_not_supported_outlined)
            else if (Uri.tryParse(url)?.scheme case 'https' || 'http')
              InkWell(
                onTap: () => showHarvestLightbox(context, url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(url,
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stack) =>
                          const Icon(Icons.broken_image_outlined)),
                ),
              ),
        ],
      );
}

class _PrivateHarvestThumbnail extends StatefulWidget {
  const _PrivateHarvestThumbnail({super.key, required this.load});

  final Future<Uint8List> Function() load;

  @override
  State<_PrivateHarvestThumbnail> createState() =>
      _PrivateHarvestThumbnailState();
}

class _PrivateHarvestThumbnailState extends State<_PrivateHarvestThumbnail> {
  late Future<Uint8List> _photo = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: _photo,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return IconButton(
              tooltip: 'Tải lại ảnh thu hoạch',
              onPressed: () => setState(() => _photo = widget.load()),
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
          return InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => Dialog(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 720, maxHeight: 540),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes,
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  semanticLabel: 'Ảnh thu hoạch'),
            ),
          );
        },
      );
}

class HarvestMobileSlipCard extends StatelessWidget {
  const HarvestMobileSlipCard({
    super.key,
    required this.slip,
    required this.selected,
    required this.onTap,
  });

  final HarvestSlipDetail slip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? DashboardColors.mint : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: DashboardColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(slip.code, style: bvText(fontWeight: FontWeight.w800)),
                  MgmtStatusBadge(
                    label: slip.statusLabel,
                    color: harvestUiStatusColor(slip.uiStatus),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(slip.harvestedAt == null ? slip.harvestDate : formatHarvestInstant(slip.harvestedAt), style: bvText(fontSize: 12, color: DashboardColors.textMuted)),
              Text(
                '${slip.area} · ${slip.quantity} con · ${slip.totalWeightKg.toStringAsFixed(2)} kg',
                style: bvText(fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadySkeleton extends StatelessWidget {
  const _ReadySkeleton();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 1100 ? 4 : 2;
        return GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: cols,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.85,
          children: List.generate(
            4,
            (_) => Container(
              decoration: BoxDecoration(
                color: DashboardColors.lightMint,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TableSkeleton extends StatelessWidget {
  const _TableSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: List.generate(
          6,
          (_) => Container(
            height: 42,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: DashboardColors.lightMint,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionError extends StatelessWidget {
  const _SectionError({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kRed.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: _kRed),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: bvText(color: _kRed))),
          TextButton(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    );
  }
}

void showHarvestLightbox(BuildContext context, String url) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          InteractiveViewer(
            child: Image.network(url, fit: BoxFit.contain),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );
}

extension _EmptyStr on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}
