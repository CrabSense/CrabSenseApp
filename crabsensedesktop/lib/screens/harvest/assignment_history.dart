part of 'harvest_assignment_page.dart';

extension _AssignmentHistory on _HarvestAssignmentPageState {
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
      _refreshUi(() => _submitting = true);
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
          _refreshUi(() => _submitting = false);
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
    _refreshUi(() => _submitting = true);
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
        _refreshUi(() => _submitting = false);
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
