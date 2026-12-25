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

      final name = (_field(item, 'displayName') ?? '').toString().toLowerCase();
      final matchesText = query.isEmpty || name.contains(query) ||
          code.contains(query) || id.contains(query);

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

        // Tìm theo tên hoặc mã nhiệm vụ.
        TextField(
          onChanged: (value) {
            setDialogState(() => _assignmentSearch = value);
          },
          decoration: _decoration('Tìm theo tên hoặc mã HA').copyWith(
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



                    final name = text('displayName', 'DisplayName');
                    final status = text('status', 'Status');
                    final total = number('lineCount', 'LineCount');
                    final harvested =
                        number('harvestedCount', 'HarvestedCount');
                    final deferred = number('deferredCount', 'DeferredCount');
                    final died = number('diedCount', 'DiedCount');
                    final completedLines = harvested + deferred + died;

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
                                name.isEmpty ? 'Nhiệm vụ thu hoạch' : name,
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
      case 'partiallycompleted':
        return 'Hoàn thành một phần';
      case 'completed':
        return 'Hoàn tất';
      case 'expired':
        return 'Hết hạn';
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
    if (id.isEmpty) return '';
    final currentName = widget.service.signedInUserName(id);
    if (currentName != null) return currentName;
    // Danh sách nhân viên đã được API giới hạn theo khu và quyền Manager.
    for (final staff in _staff) {
      if (staff.id.trim().toLowerCase() != id.toLowerCase()) continue;
      final name = staff.fullName.trim();
      return name;
    }
    return '';
  }

  String _auditActionLabel(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'completed' => 'Hoàn tất nhiệm vụ',
        'cancelled' => 'Hủy nhiệm vụ',
        'reassigned' => 'Đổi người được giao',
        'self-assigned' => 'Manager tự nhận nhiệm vụ',
        'taken-over' => 'Manager tiếp nhận nhiệm vụ',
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
        if (_timeLabel(line, 'moltDeadlineUtc', 'Hạn thu hoạch') case final time?) time,
        if (_timeLabel(line, 'expiredAtUtc', 'Hết hạn lúc') case final time?) time,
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
      case 'expired':
        return 'Hết hạn';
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

  Future<T?> _showHarvestDetail<T>({
    required String title,
    required String area,
    required String id,
    required int generation,
    required Future<Map<String, dynamic>> Function() load,
    required Widget Function(BuildContext, Map<String, dynamic>) buildDetail,
  }) {
    final service = widget.service;
    bool inScope() =>
        mounted &&
        area == widget.areaId &&
        service == widget.service &&
        generation == service.scopeGeneration;

    Future<({Map<String, dynamic>? detail, Object? error})> loadDetail() async {
      try {
        if (id.trim().isEmpty) {
          throw CloudApiException('Thiếu mã để tải chi tiết.', statusCode: 400);
        }
        final detail = await load().timeout(const Duration(seconds: 15));
        final returnedId = _field(detail, 'id')?.toString().trim();
        if (returnedId?.toLowerCase() != id.toLowerCase()) {
          throw const FormatException('Mã chi tiết trong phản hồi không khớp.');
        }
        return (detail: detail, error: null);
      } catch (error, stackTrace) {
        developer.log(
          'Không tải được chi tiết thu hoạch.',
          name: 'HarvestAssignmentPage',
          error: error,
          stackTrace: stackTrace,
        );
        // Giữ lỗi trong kết quả để hộp thoại xử lý cả khi API trả về ngay.
        return (detail: null, error: error);
      }
    }

    var future = loadDetail();
    return showDialog<T>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) =>
            FutureBuilder<({Map<String, dynamic>? detail, Object? error})>(
          future: future,
          builder: (ctx, snapshot) {
            final scopeChanged = !inScope();
            final loading =
                !scopeChanged &&
                snapshot.connectionState != ConnectionState.done;
            final detail = snapshot.data?.detail;
            if (!scopeChanged && !loading && detail != null) {
              return buildDetail(ctx, detail);
            }

            final error = snapshot.data?.error;
            final status = error is CloudApiException ? error.statusCode : null;
            final canRetry =
                !scopeChanged &&
                !loading &&
                !const {400, 401, 403, 404}.contains(status);
            final message = scopeChanged
                ? 'Khu nuôi hoặc phiên làm việc đã thay đổi. Đóng và mở lại từ khu hiện tại.'
                : switch (status) {
                    400 => 'Mã chi tiết không hợp lệ. Hãy mở lại từ danh sách.',
                    401 => 'Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại.',
                    403 =>
                      'Bạn không có quyền xem dữ liệu này trong khu hiện tại.',
                    404 =>
                      'Không tìm thấy dữ liệu. Hãy kiểm tra lại danh sách.',
                    429 =>
                      'Máy chủ đang nhận quá nhiều yêu cầu. Hãy thử lại sau.',
                    _ when error is TimeoutException =>
                      'Máy chủ phản hồi quá lâu. Hãy thử tải lại.',
                    _ when error is http.ClientException =>
                      'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.',
                    _ when error is FormatException =>
                      'Dữ liệu trả về không hợp lệ. Hãy thử tải lại.',
                    _ => 'Chưa tải được dữ liệu từ máy chủ. Hãy thử lại.',
                  };
            return AlertDialog(
              backgroundColor: DashboardColors.card,
              surfaceTintColor: Colors.transparent,
              title: Text(title),
              content: SizedBox(
                width: 560,
                child: loading
                    ? const Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LinearProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Đang tải dữ liệu…'),
                        ],
                      )
                    : ManagerHarvestFeedback(
                        title: 'Không tải được dữ liệu',
                        message: message,
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Đóng'),
                ),
                if (canRetry)
                  FilledButton.icon(
                    onPressed: () {
                      if (!inScope()) return;
                      final next = loadDetail();
                      setDialogState(() {
                        future = next;
                      });
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Thử lại'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _openAssignment(Map<String, dynamic> item) async {
    if (_openingAssignment) return;
    _openingAssignment = true;
    final area = widget.areaId;
    final id = (_field(item, 'id') ?? '').toString().trim();
    var reopen = false;
    final service = widget.service;
    final generation = service.scopeGeneration;
    bool sameScope() => mounted && widget.service == service &&
        area == widget.areaId && generation == service.scopeGeneration;
    try {
      Map<String, dynamic>? loadedDetail;
      final decision = await _showHarvestDetail<String>(
        title: 'Chi tiết nhiệm vụ thu hoạch',
        area: area,
        id: id,
        generation: generation,
        load: () async {
          final detail = await widget.service.loadAssignmentDetail(area, id);
          final lines = _field(detail, 'lines');
          final vouchers = _field(detail, 'vouchers');
          final audit = _field(detail, 'workflowAudit');
          if (lines is! List ||
              lines.any((line) => line is! Map) ||
              (vouchers != null &&
                  (vouchers is! List || vouchers.any((v) => v is! Map))) ||
              (audit != null &&
                  (audit is! List || audit.any((event) => event is! Map)))) {
            throw const FormatException(
              'Dòng nhiệm vụ hoặc lịch sử không hợp lệ.',
            );
          }
          return detail;
        },
        buildDetail: (ctx, detail) {
          loadedDetail = detail;
          final lines = _field(detail, 'lines');
          final vouchers = _field(detail, 'vouchers');
          final status = (_field(detail, 'status') ?? '')
              .toString()
              .toLowerCase();
          final open = const {'assigned', 'inprogress'}.contains(status);
          final assignedToManager = service.isSignedInUser(_field(detail, 'assignedToUserId'));
          final canWork = status == 'inprogress' && assignedToManager;
          final readyToComplete = canWork && lines is List && lines.isNotEmpty &&
              lines.whereType<Map>().every((line) =>
                  _field(line, 'outcome') != null ||
                  const {'skipped', 'expired'}.contains(_field(line, 'status')?.toString().toLowerCase()));
          final unworked =
              open &&
              _field(detail, 'submittedAt') == null &&
              lines is List &&
              lines.isNotEmpty &&
              lines.whereType<Map>().every(
                (l) =>
                    _field(l, 'outcome') == null &&
                    _field(l, 'checkedAt') == null &&
                    _field(l, 'pendingMoltConfirmed') != true &&
                    _field(l, 'pendingHarvestedAt') == null,
              );
          final canTakeOver = unworked && !assignedToManager &&
              _field(detail, 'assignedToRole')?.toString().toLowerCase() == 'farmstaff';
          final audit = _field(detail, 'workflowAudit');
          // Lấy tài khoản thực sự hoàn tất nhiệm vụ từ lịch sử.
          final completedEvent = audit is List
              ? audit
                    .whereType<Map>()
                    .toList()
                    .reversed
                    .where((event) => _field(event, 'action') == 'completed')
                    .firstOrNull
              : null;
          return AlertDialog(
            backgroundColor: DashboardColors.card,
            surfaceTintColor: Colors.transparent,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_field(detail, 'displayName')?.toString() ?? 'Chi tiết nhiệm vụ thu hoạch'),
                if (_field(detail, 'assignmentCode') case final code?)
                  SelectableText(
                    code.toString(),
                    style: bvText(color: DashboardColors.textMuted),
                  ),
              ],
            ),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _detailSection(
                        ctx, Icons.assignment_outlined, 'Tổng quan', [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          'Trạng thái: '
                          '${_assignmentStatusLabel(status)}',
                          style: bvText(
                            color: DashboardColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _personLabel(
                        'Người giao việc',
                        _field(detail, 'assignedByUserId'),
                        suppliedName: _field(detail, 'assignedByName'),
                      ),
                      if (status == 'completed')
                        _personLabel(
                          'Người xử lý',
                          completedEvent == null
                              ? null
                              : _field(completedEvent, 'actorId'),
                          suppliedName: completedEvent == null
                              ? null
                              : _field(completedEvent, 'actorName'),
                        )
                      else if (open)
                        _personLabel(
                          assignedToManager
                              ? 'Manager thực hiện'
                              : 'Nhân viên được giao',
                          _field(detail, 'assignedToUserId'),
                          suppliedName: _field(detail, 'assignedToName'),
                        ),
                    ]),
                    _detailSection(
                        ctx, Icons.schedule_outlined, 'Mốc thời gian', [
                      Text(
                        'Giờ Việt Nam (UTC+7)',
                        style: bvText(color: DashboardColors.textMuted),
                      ),
                      for (final (key, label) in const [
                        ('createdAt', 'Giao lúc'),
                        ('startedAt', 'Bắt đầu lúc'),
                        ('submittedAt', 'Gửi lúc'),
                        ('reviewedAt', 'Duyệt lúc'),
                        ('completedAt', 'Hoàn tất lúc'),
                      ])
                        if (_timeLabel(detail, key, label) case final time?)
                          Text(time),
                    ]),
                    if (['notes', 'submissionNotes', 'reviewNotes'].any(
                      (key) =>
                          _field(detail, key)?.toString().trim().isNotEmpty ==
                          true,
                    ))
                      _detailSection(ctx, Icons.notes_outlined, 'Ghi chú', [
                        if (_field(detail, 'notes')?.toString().trim()
                            case final String note when note.isNotEmpty)
                          Text(note),
                        if (detail['submissionNotes'] != null)
                          Text('Ghi chú Staff: ${detail['submissionNotes']}'),
                        if (detail['reviewNotes'] != null)
                          Text('Phản hồi Manager: ${detail['reviewNotes']}'),
                      ]),
                    _detailSection(
                        ctx, Icons.list_alt_outlined, 'Danh sách cua', [
                      if (lines is List)
                        for (final line in lines.whereType<Map>())
                          ListTile(
                            trailing: canWork &&
                                    (DateTime.tryParse(
                                                '${_field(line, "moltDeadlineUtc")}')
                                            ?.isAfter(DateTime.now()) ??
                                        true) &&
                                    const {'assigned', 'eligible', 'inprogress'}
                                        .contains(_field(line, 'status')
                                            ?.toString()
                                            .toLowerCase()) &&
                                    _field(line, 'outcome')
                                            ?.toString()
                                            .toLowerCase() !=
                                        'died'
                                ? TextButton(
                                    onPressed: () => Navigator.pop(
                                        ctx, 'results:${_field(line, 'id')}'),
                                    child: const Text('Xử lý'),
                                  )
                                : null,
                            title: Text(
                              '${line['crabCode'] ?? line['CrabCode'] ?? ''} · ${_assignmentLineStatusLabel(line['status'] ?? line['Status'])}',
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  [
                                    'Hộp: ${_field(line, 'boxCode') ?? ''}',
                                    'Kết quả: ${_assignmentOutcomeLabel(_field(line, 'outcome'))}',
                                    if ((_field(line, 'weightGram') ??
                                            _field(line, 'pendingWeightGram'))
                                        case final weight?)
                                      '$weight g',
                                  ].join(' · '),
                                ),
                                for (final time in _lineTimes(line)) Text(time),
                                if (_field(line, 'checkedByUserId')
                                    case final checker?)
                                  _personLabel(
                                    'Người kiểm tra',
                                    checker,
                                    suppliedName: _field(line, 'checkedByName'),
                                  ),
                                if ((_field(line, 'notes') ??
                                        _field(line, 'eligibilityReason'))
                                    case final note?)
                                  Text(note.toString()),
                              ],
                            ),
                          ),
                    ]),
                    if (audit is List && audit.isNotEmpty)
                      _detailSection(ctx, Icons.history, 'Lịch sử xử lý', [
                        for (final event
                            in audit.whereType<Map>().toList().reversed)
                          ListTile(
                            dense: true,
                            title: Text(
                              _auditActionLabel(_field(event, 'action')),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (_timeLabel(event, 'at', 'Thời điểm')
                                    case final time?)
                                  Text(time),
                                _personLabel(
                                  'Người xử lý',
                                  _field(event, 'actorId'),
                                  suppliedName: _field(event, 'actorName'),
                                ),
                                if (_field(event, 'reason') case final reason?)
                                  Text(reason.toString()),
                              ],
                            ),
                          ),
                      ]),
                    if (vouchers is List && vouchers.isNotEmpty)
                      _detailSection(ctx, Icons.receipt_long_outlined,
                          'Phiếu thu hoạch liên quan', [
                        for (final rawVoucher in vouchers.whereType<Map>())
                          ListTile(
                            title: Text(
                              '${rawVoucher['voucherCode'] ?? rawVoucher['VoucherCode'] ?? ''}'
                              ' · ${_voucherStatusLabel(_field(rawVoucher, 'status'))}',
                            ),
                            subtitle: Text(
                              [
                                '${_field(rawVoucher, 'totalQuantity') ?? 0} cua'
                                    ' · ${_field(rawVoucher, 'totalWeightKg') ?? 0} kg',
                                _timeLabel(
                                  rawVoucher,
                                  'harvestDate',
                                  'Thu hoạch lúc',
                                ),
                              ].whereType<String>().join('\n'),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openVoucherDetail(
                              area,
                              Map<String, dynamic>.from(rawVoucher),
                            ),
                          ),
                      ]),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
              if (unworked)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'cancel'),
                  child: const Text('Hủy nhiệm vụ'),
                ),
              if (unworked)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'reassign'),
                  child: const Text('Giao lại'),
                ),
              if (canTakeOver)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'take-over'),
                  child: const Text('Tiếp nhận để tự thực hiện'),
                ),
              if (assignedToManager && status == 'assigned')
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'accept'),
                  child: const Text('Bắt đầu'),
                ),
              if (canWork)
                FilledButton(
                  onPressed: readyToComplete ? () => Navigator.pop(ctx, 'complete') : null,
                  child: const Text('Hoàn tất nhiệm vụ'),
                ),
            ],
          );
        },
      );
      final detail = loadedDetail;
      if (decision == null ||
          detail == null ||
          !mounted ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration ||
          _submitting)
        return;
      if (const {'take-over', 'accept', 'complete'}.contains(decision) ||
          decision.startsWith('results:')) {
        final lineId = decision.startsWith('results:') ? decision.substring(8) : null;
        final rows = _field(detail, 'lines');
        final line = lineId == null || rows is! List ? null :
            rows.whereType<Map>().where((row) => _field(row, 'id') == lineId).firstOrNull;
        final action = lineId == null ? decision : 'results';
        if (action == 'results' && line == null) return;
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ManagerAssignmentActionDialog(
            action: action,
            line: line,
            assignmentCode: _field(detail, 'assignmentCode')?.toString(),
            onSubmit: (body, deadCrabId) async {
              if (!sameScope()) {
                throw CloudApiException('Khu nuôi đã thay đổi. Hãy mở lại nhiệm vụ.', statusCode: 409);
              }
              if (action == 'take-over') {
                await service.handleAssignmentException(area, id,
                    action: action, reason: body['reason'] as String);
                return;
              }
              if (action == 'results') {
                final result = (body['lines'] as List<Map<String, dynamic>>).single;
                if (result['outcome'] == 'Harvested') {
                  result['sizeConfigVersion'] = await service.loadAssignmentSizeVersion(area);
                  if (!sameScope()) {
                    throw CloudApiException('Khu nuôi đã thay đổi. Hãy mở lại nhiệm vụ.', statusCode: 409);
                  }
                }
              }
              await service.performAssignment(area, id, action, body, deadCrabId: deadCrabId);
            },
          ),
        );
        reopen = sameScope();
        if (saved == true && sameScope()) await _loadData();
        return;
      }
      if (decision == 'cancel' ||
          decision == 'reassign' ||
          decision.startsWith('skip:')) {
        await _handleAssignmentException(
          area,
          id,
          generation,
          decision,
          detail,
        );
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
              'Kiểm tra kết quả thực tế trước khi xác nhận. Backend sẽ tạo phiếu và giải phóng hộp của cua thu hoạch.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Xác nhận'),
              ),
            ],
          ),
        );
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
              decoration: const InputDecoration(labelText: 'Lý do bắt buộc'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () {
                  if (reason.trim().isNotEmpty)
                    Navigator.pop(ctx, reason.trim());
                },
                child: const Text('Gửi yêu cầu'),
              ),
            ],
          ),
        );
        if (notes == null) return;
      }
      if (!mounted ||
          area != widget.areaId ||
          generation != widget.service.scopeGeneration ||
          _submitting)
        return;
      final version = ++_submitVersion;
      _refreshUi(() => _submitting = true);
      try {
        await widget.service.reviewAssignment(
          area,
          id,
          confirm: confirm,
          notes: notes,
        );
        if (!mounted || version != _submitVersion || area != widget.areaId)
          return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              confirm ? 'Đã xác nhận nhiệm vụ.' : 'Đã gửi yêu cầu bổ sung.',
            ),
          ),
        );
        await _loadData();
      } finally {
        if (mounted && version == _submitVersion && area == widget.areaId)
          _refreshUi(() => _submitting = false);
      }
    } catch (error, stackTrace) {
      developer.log(
        'Không xử lý được nhiệm vụ thu hoạch.',
        name: 'HarvestAssignmentPage',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted && area == widget.areaId)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(managerHarvestError(error))));
    } finally {
      _openingAssignment = false;
      if (reopen && sameScope()) unawaited(_openAssignment(item));
    }
  }

  Widget _detailSection(
      BuildContext ctx, IconData icon, String title, List<Widget> children) {
    final color = Theme.of(ctx).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: color.withValues(alpha: 0.045),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: DashboardColors.cardBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: bvText(
                      color: DashboardColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Future<void> _openVoucherDetail(
    String areaId,
    Map<String, dynamic> voucher,
  ) async {
    if (!mounted || areaId != widget.areaId) return;
    final voucherId = (_field(voucher, 'id') ?? '').toString().trim();
    await _showHarvestDetail<void>(
      title: 'Chi tiết phiếu thu hoạch',
      area: areaId,
      id: voucherId,
      generation: widget.service.scopeGeneration,
      load: () async {
        final detail = await widget.service.loadVoucherDetail(
          areaId,
          voucherId,
        );
        final lines = _field(detail, 'lines');
        if (lines != null &&
            (lines is! List || lines.any((line) => line is! Map))) {
          throw const FormatException('Dòng phiếu không hợp lệ.');
        }
        return detail;
      },
      buildDetail: (dialogContext, detail) {
        String value(Map<String, dynamic> data, String key) {
          final pascalKey = '${key[0].toUpperCase()}${key.substring(1)}';
          final result = data[key] ?? data[pascalKey];
          return result == null || result.toString().isEmpty
              ? ''
              : result.toString();
        }

        final rawLines = detail['lines'] ?? detail['Lines'];
        final lines = rawLines is List
            ? rawLines
                .whereType<Map>()
                .map((line) => Map<String, dynamic>.from(line))
                .toList()
            : <Map<String, dynamic>>[];

        return AlertDialog(
          backgroundColor: DashboardColors.card,
          surfaceTintColor: Colors.transparent,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Chi tiết phiếu thu hoạch'),
              if (value(detail, 'voucherCode').isNotEmpty)
                SelectableText(
                  value(detail, 'voucherCode'),
                  style: bvText(color: DashboardColors.textMuted),
                ),
            ],
          ),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _detailSection(
                      dialogContext, Icons.receipt_long_outlined, 'Tổng quan', [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                          'Trạng thái: ${_voucherStatusLabel(_field(detail, 'status'))}'),
                    ),
                    if (_timeLabel(detail, 'harvestDate', 'Thu hoạch lúc')
                        case final time?)
                      Text(time),
                    if (value(detail, 'areaName').isNotEmpty)
                      Text('Khu: ${value(detail, 'areaName')}'),
                    _personLabel(
                      'Người thực hiện',
                      _field(detail, 'performedByUserId'),
                      suppliedName: _field(detail, 'performedByName'),
                    ),
                  ]),
                  _detailSection(dialogContext, Icons.scale_outlined,
                      'Số lượng và khối lượng', [
                    if (value(detail, 'totalQuantity').isNotEmpty)
                      Text('Số lượng: ${value(detail, 'totalQuantity')} cua'),
                    if (value(detail, 'totalWeightKg').isNotEmpty)
                      Text(
                          'Tổng khối lượng: ${value(detail, 'totalWeightKg')} kg'),
                  ]),
                  if (value(detail, 'notes').trim().isNotEmpty)
                    _detailSection(
                        dialogContext, Icons.notes_outlined, 'Ghi chú', [
                      Text(value(detail, 'notes')),
                    ]),
                  _detailSection(dialogContext, Icons.list_alt_outlined,
                      'Chi tiết từng cua', [
                    if (lines.isEmpty)
                      const Text('Phiếu chưa có thông tin từng cua.'),
                    for (final (index, line) in lines.indexed) ...[
                      if (index > 0) Divider(color: DashboardColors.cardBorder),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          value(line, 'crabCode'),
                          style: bvText(
                              color: DashboardColors.textPrimary,
                              fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (value(line, 'boxCode').isNotEmpty)
                              'Hộp: ${value(line, 'boxCode')}',
                            if (value(line, 'grade').isNotEmpty)
                              'Cỡ: ${value(line, 'grade')}',
                            if (value(line, 'carapaceLengthMm').isNotEmpty &&
                                value(line, 'carapaceWidthMm').isNotEmpty)
                              'Mai: ${value(line, 'carapaceLengthMm')} × ${value(line, 'carapaceWidthMm')} mm',
                            if (value(line, 'isSoftshell').toLowerCase() ==
                                'true')
                              'Vỏ mềm'
                            else if (value(line, 'isSoftshell').toLowerCase() ==
                                'false')
                              'Không ghi nhận vỏ mềm',
                          ].join(' · '),
                        ),
                        trailing: value(line, 'weightGram').isEmpty
                            ? null
                            : Text(
                                '${value(line, 'weightGram')} g',
                                style: bvText(
                                    color: DashboardColors.textPrimary,
                                    fontWeight: FontWeight.w700),
                              ),
                      ),
                    ],
                  ]),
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
        );
      },
    );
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
                          const Text('Hạn thu hoạch giữ nguyên. Xác nhận giao khẩn cấp nếu còn từ 15 đến 30 phút.'),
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
