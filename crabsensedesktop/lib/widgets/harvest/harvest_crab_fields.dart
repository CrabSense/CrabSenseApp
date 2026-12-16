part of 'create_harvest_modal.dart';

extension _HarvestCrabFields on _CreateHarvestModalState {
  Widget _crabTable() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 1080),
            child: Column(
              children: [
                _tableHeader(),
                for (var i = 0; i < _selected.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: DashboardColors.mint),
                  _tableRow(i, _selected[i]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tableHeader() {
    const labels = [
      '#',
      'Mã cua',
      'Hộp',
      'KL gần nhất',
      'Trọng lượng thực tế *',
      'Chênh lệch',
      'Loại sản phẩm',
      'Phân loại *',
      'Tình trạng',
      'Thao tác',
    ];
    const widths = [36.0, 168.0, 110.0, 110.0, 168.0, 100.0, 140.0, 130.0, 150.0, 56.0];
    return Container(
      color: DashboardColors.lightMint,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            SizedBox(
              width: widths[i],
              child: Text(
                labels[i],
                style: bvText(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tableRow(int index, HarvestableCrab c) {
    final delta = _deltaOf(c);
    final warn = _deltaWarn(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  '${index + 1}',
                  style: bvText(
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.textMuted,
                  ),
                ),
              ),
              SizedBox(width: 168, child: _crabIdentity(c)),
              SizedBox(
                width: 110,
                child: Text(
                  c.boxCode.isEmpty ? '—' : c.boxCode,
                  style: bvText(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(width: 110, child: _latestWeight(c)),
              SizedBox(width: 168, child: _actualField(c)),
              SizedBox(width: 100, child: _deltaText(delta, warn)),
              SizedBox(
                width: 140,
                child: MgmtDropdown<HarvestProductType>(
                  valueLabel: _productLabel(
                    _productById[c.id] ?? _productOf(c.isSoftshell, _product),
                  ),
                  items: const [
                    (HarvestProductType.meat, 'Cua thịt'),
                    (HarvestProductType.softshell, 'Cua lột'),
                    (HarvestProductType.other, 'Khác'),
                  ],
                  onSelected: (v) => _refreshUi(() => _productById[c.id] = v),
                ),
              ),
              SizedBox(
                width: 130,
                child: MgmtDropdown<String>(
                  valueLabel: _gradeLabel(_gradesById[c.id] ?? _gradeAll),
                  items: _grades,
                  onSelected: (v) => _refreshUi(() => _gradesById[c.id] = v),
                ),
              ),
              SizedBox(width: 150, child: _eligibilityBadge(c)),
              SizedBox(
                width: 56,
                child: IconButton(
                  tooltip: 'Gỡ khỏi phiếu',
                  onPressed: _saving
                      ? null
                      : () => _refreshUi(() => _removeCrab(c.id)),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  color: _kRed,
                ),
              ),
            ],
          ),
          if (warn)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 36),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '⚠ Trọng lượng thực tế chênh lệch lớn so với lần cân gần nhất. Vui lòng kiểm tra lại.',
                  style: bvText(fontSize: 11.5, color: _kAmber, height: 1.35),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _crabCard(int index, HarvestableCrab c) {
    final delta = _deltaOf(c);
    final warn = _deltaWarn(c);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '${index + 1}.',
                style: bvText(color: DashboardColors.textMuted),
              ),
              const SizedBox(width: 8),
              Expanded(child: _crabIdentity(c)),
              IconButton(
                onPressed: _saving
                    ? null
                    : () => _refreshUi(() => _removeCrab(c.id)),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: _kRed,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Hộp ${c.boxCode.isEmpty ? '—' : c.boxCode}',
            style: bvText(fontSize: 12.5, color: DashboardColors.textMuted),
          ),
          const SizedBox(height: 8),
          _latestWeight(c),
          const SizedBox(height: 8),
          _actualField(c),
          const SizedBox(height: 8),
          _deltaText(delta, warn),
          const SizedBox(height: 8),
          MgmtDropdown<String>(
            valueLabel: _gradeLabel(_gradesById[c.id] ?? _gradeAll),
            items: _grades,
            onSelected: (v) => _refreshUi(() => _gradesById[c.id] = v),
          ),
          const SizedBox(height: 8),
          _eligibilityBadge(c),
          if (warn) ...[
            const SizedBox(height: 8),
            Text(
              '⚠ Trọng lượng thực tế chênh lệch lớn so với lần cân gần nhất.',
              style: bvText(fontSize: 11.5, color: _kAmber),
            ),
          ],
        ],
      ),
    );
  }

  Widget _crabIdentity(HarvestableCrab c) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 34,
            height: 34,
            child: c.imageUrl == null || c.imageUrl!.isEmpty
                ? const ColoredBox(
                    color: DashboardColors.lightMint,
                    child: Icon(
                      Icons.set_meal_outlined,
                      size: 18,
                      color: DashboardColors.brand,
                    ),
                  )
                : Image.network(
                    c.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, error, stackTrace) => const ColoredBox(
                      color: DashboardColors.lightMint,
                      child: Icon(
                        Icons.set_meal_outlined,
                        size: 18,
                        color: DashboardColors.brand,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            c.code,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bvText(fontWeight: FontWeight.w800, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _latestWeight(HarvestableCrab c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${c.weightG} g',
          style: bvText(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        if (c.lastWeightAt != null)
          Text(
            formatHarvestDate(c.lastWeightAt!),
            style: bvText(fontSize: 11, color: DashboardColors.textMuted),
          ),
      ],
    );
  }

  Widget _actualField(HarvestableCrab c) {
    return TextField(
      controller: _weights[c.id],
      enabled: !_saving,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => _refreshUi(() {}),
      style: bvText(fontSize: 13.5, color: DashboardColors.textPrimary),
      decoration: _inputDeco(null).copyWith(
        suffixText: 'g',
        hintText: '—',
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
    );
  }

  Widget _deltaText(int? delta, bool warn) {
    if (delta == null) {
      return Text('—', style: bvText(color: DashboardColors.textMuted));
    }
    final sign = delta > 0 ? '+' : '';
    return Text(
      '$sign$delta g',
      style: bvText(
        fontWeight: FontWeight.w700,
        color: warn
            ? _kAmber
            : delta == 0
                ? DashboardColors.textMuted
                : (delta < 0 ? _kRed : DashboardColors.brand),
      ),
    );
  }

  Widget _eligibilityBadge(HarvestableCrab c) {
    final color = harvestEligibilityColor(c.eligibility);
    final icon = switch (c.eligibility) {
      HarvestEligibility.eligible => Icons.check_circle_outline_rounded,
      HarvestEligibility.monitoring => Icons.warning_amber_rounded,
      HarvestEligibility.notEligible => Icons.cancel_outlined,
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            harvestEligibilityLabel(c.eligibility),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bvText(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _summary() {
    final g1 = _selected.where((c) => (_gradesById[c.id] ?? 'A') == 'A').length;
    final g2 = _selected.where((c) => (_gradesById[c.id] ?? 'A') == 'B').length;
    final g3 = _selected.where((c) => (_gradesById[c.id] ?? 'A') == 'C').length;
    final expectedKg = _expectedG / 1000;
    final actualKg = _actualG / 1000;
    final deltaKg = _actualComplete ? (actualKg - expectedKg) : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.mint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tổng hợp',
            style: bvText(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _metric(Icons.link_rounded, 'Số cua', '${_selected.length} con'),
              _metric(
                Icons.monitor_weight_outlined,
                'Tổng KL dự kiến',
                '${expectedKg.toStringAsFixed(3)} kg',
              ),
              _metric(
                Icons.inventory_2_outlined,
                'Tổng KL thực tế',
                _actualComplete
                    ? '${actualKg.toStringAsFixed(3)} kg'
                    : 'Chưa hoàn tất',
                warn: !_actualComplete && _selected.isNotEmpty,
              ),
              _metric(
                Icons.trending_down_rounded,
                'Chênh lệch',
                deltaKg == null
                    ? '—'
                    : '${deltaKg > 0 ? '+' : ''}${deltaKg.toStringAsFixed(3)} kg',
              ),
              const SizedBox(width: 12),
              _gradeDot(_kBlue, 'Loại 1', '$g1 con'),
              _gradeDot(DashboardColors.brand, 'Loại 2', '$g2 con'),
              _gradeDot(_kAmber, 'Loại 3', '$g3 con'),
            ],
          ),
          if (_missingActual > 0) ...[
            const SizedBox(height: 10),
            Text(
              '⚠ Còn $_missingActual cua chưa nhập trọng lượng thực tế.',
              style: bvText(fontSize: 12.5, color: _kAmber, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metric(IconData icon, String label, String value, {bool warn = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: DashboardColors.brand),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: bvText(fontSize: 11.5, color: DashboardColors.textMuted)),
            Text(
              value,
              style: bvText(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: warn ? _kAmber : DashboardColors.textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _gradeDot(Color color, String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: bvText(fontSize: 12, color: DashboardColors.textMuted)),
        const SizedBox(width: 6),
        Text(
          value,
          style: bvText(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ],
    );
  }

  Widget _photosSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ảnh thu hoạch (không bắt buộc)',
          style: bvText(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: DashboardColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Tối đa $_kMaxPhotos ảnh. Hỗ trợ JPG, PNG, dung lượng tối đa 5MB/ảnh.',
          style: bvText(fontSize: 12, color: DashboardColors.textMuted),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _addPhotoTile(),
            for (var i = 0; i < _photos.length; i++) _photoTile(_photos[i], i),
          ],
        ),
      ],
    );
  }

  Widget _addPhotoTile() {
    final full = _photos.length >= _kMaxPhotos;
    return InkWell(
      onTap: _saving || full ? null : _pickPhotos,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          color: DashboardColors.lightMint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DashboardColors.cardBorder),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_rounded, color: DashboardColors.brand.withValues(alpha: full ? 0.4 : 1)),
            Text(
              'Thêm ảnh',
              style: bvText(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: DashboardColors.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoTile(_HarvestPhoto p, int index) {
    return Stack(
      children: [
        InkWell(
          onTap: p.hasPreview ? () => _openPhoto(p) : null,
          borderRadius: BorderRadius.circular(12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 88,
              height: 88,
              child: _photoImage(p),
            ),
          ),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: InkWell(
            onTap: _saving ? null : () => _refreshUi(() => _photos.removeAt(index)),
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 13, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _noteSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Ghi chú',
          style: bvText(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: DashboardColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          maxLength: _kNoteMax,
          maxLines: 3,
          enabled: !_saving,
          onChanged: (_) => _refreshUi(() {}),
          style: bvText(fontSize: 13.5, color: DashboardColors.textPrimary),
          decoration: _inputDeco('Nhập ghi chú về đợt thu hoạch...').copyWith(
            counterText: '${_note.text.length}/$_kNoteMax',
            counterStyle: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _footer(bool compact) {
    final createLabel = _saving && _submittingCreate
        ? 'Đang tạo...'
        : 'Tạo phiếu thu hoạch';
    final actions = [
      MgmtOutlineButton(
        onTap: _saving ? null : () => Navigator.pop(context),
        icon: Icons.close_rounded,
        label: 'Hủy',
        color: DashboardColors.textMuted,
      ),
      const SizedBox(width: 8),
      MgmtPrimaryButton(
        onTap: _saving ? null : () => _submit(draft: false),
        icon: Icons.check_rounded,
        label: createLabel,
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      child: compact
          ? Wrap(
              alignment: WrapAlignment.end,
              runSpacing: 8,
              children: actions,
            )
          : Row(
              children: [
                const Spacer(),
                ...actions,
              ],
            ),
    );
  }

  Widget _errorBanner(String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _kRed.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kRed.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: bvText(fontSize: 13, color: _kRed, height: 1.4),
      ),
    );
  }

  Widget _labeled(String label, Widget child, {String? helper}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: bvText(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: DashboardColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        child,
        if (helper != null) ...[
          const SizedBox(height: 4),
          Text(helper, style: bvText(fontSize: 11, color: DashboardColors.textMuted)),
        ],
      ],
    );
  }

  Widget _readonlyField(String value, IconData icon) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: DashboardColors.brand),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bvText(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tapField(String value, IconData icon, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DashboardColors.cardBorder),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: DashboardColors.brand),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                style: bvText(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _countChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: DashboardColors.mint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: bvText(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: DashboardColors.brand,
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String? hint) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: bvText(color: DashboardColors.textMuted, fontSize: 13),
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border(DashboardColors.cardBorder),
      enabledBorder: border(DashboardColors.cardBorder),
      focusedBorder: border(DashboardColors.brand, 1.4),
    );
  }
}
