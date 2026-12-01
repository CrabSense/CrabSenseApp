// 2026-11-30 01:02 (+07): dữ liệu và chữ hiển thị của khung ray camera. Chỉ dùng Dart thuần.
// 2026-12-01 10:23 (+07): đổi người điều khiển khung ray thành Quản trị viên trại.

const kRailMaxDateRangeTake = 500;

String? _text(Object? value) {
  final s = value?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

int _int(Object? value, [int fallback = 0]) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

double? _num(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('${value ?? ''}');

/// Máy chủ trả giờ UTC; chuỗi thiếu múi giờ cũng hiểu là UTC.
DateTime? parseServerTime(Object? value) {
  final s = _text(value);
  if (s == null) return null;
  final zoned = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s) ? s : '${s}Z';
  return DateTime.tryParse(zoned)?.toLocal();
}

/// Giờ máy, dạng "30/11 08:02"; bật [full] để có năm và giây.
String railWhen(DateTime? time, {bool full = false}) {
  if (time == null) return '—';
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final day = '${two(t.day)}/${two(t.month)}';
  final clock = '${two(t.hour)}:${two(t.minute)}';
  return full ? '$day/${t.year} $clock:${two(t.second)}' : '$day $clock';
}

enum RailTone { ok, warn, bad, busy, neutral }

class RailStatus {
  const RailStatus({
    required this.id,
    required this.code,
    required this.farmingAreaId,
    required this.homed,
    required this.error,
    required this.schedulePaused,
    required this.waiting,
    required this.tiers,
    required this.columns,
    required this.gap,
    required this.online,
    this.currentKind,
    this.currentBoxId,
    this.currentPhase,
    this.positionX,
    this.positionZ,
    this.lastHomedAt,
    this.lastSeenAt,
  });

  factory RailStatus.fromJson(Map<String, dynamic> json) => RailStatus(
        id: '${json['id']}',
        code: _text(json['code']) ?? '—',
        farmingAreaId: '${json['farmingAreaId']}',
        homed: json['homed'] == true,
        error: json['error'] == true,
        schedulePaused: json['schedulePaused'] == true,
        waiting: _int(json['waiting']),
        tiers: _int(json['tiers'], 3),
        columns: _int(json['columns'], 2),
        gap: json['gap'] == true,
        online: json['online'] == true,
        currentKind: _text(json['currentKind']),
        currentBoxId: _text(json['currentBoxId']),
        currentPhase: _text(json['currentPhase']),
        positionX: _num(json['positionX']),
        positionZ: _num(json['positionZ']),
        lastHomedAt: parseServerTime(json['lastHomedAt']),
        lastSeenAt: parseServerTime(json['lastSeenAt']),
      );

  final String id;
  final String code;
  final String farmingAreaId;
  final bool homed;
  final bool error;
  final bool schedulePaused;
  final int waiting;
  final int tiers;
  final int columns;
  final bool gap;
  final bool online;
  final String? currentKind;
  final String? currentBoxId;
  final String? currentPhase;
  final double? positionX;
  final double? positionZ;
  final DateTime? lastHomedAt;
  final DateTime? lastSeenAt;

  /// Trạng thái chính, theo thứ tự cần chú ý.
  (String, RailTone) get state {
    if (error) return ('Đang lỗi', RailTone.bad);
    if (!online) return ('Mất kết nối', RailTone.neutral);
    if (currentKind != null) return ('Đang chạy', RailTone.busy);
    if (!homed) return ('Chưa về gốc', RailTone.warn);
    return ('Sẵn sàng', RailTone.ok);
  }

  /// Câu cảnh báo khi yêu cầu chụp gửi đi sẽ chưa chạy ngay.
  String? get captureWarning {
    const keep = 'Yêu cầu chụp chỉ chờ tối đa 5 phút.';
    if (error) return 'Khung ray đang lỗi, cần Quản trị viên trại xử lý. $keep';
    if (!online) return 'Khung ray đang mất kết nối. $keep';
    if (!homed && currentKind != 'home') return 'Khung ray chưa về gốc. $keep';
    return null;
  }
}

class RailSlot {
  const RailSlot({
    required this.boxId,
    required this.boxCode,
    required this.tier,
    required this.column,
    required this.enabled,
    required this.paused,
    required this.stopStatus,
    this.pauseReason,
    this.stopX,
    this.stopZ,
  });

  factory RailSlot.fromJson(Map<String, dynamic> json) => RailSlot(
        boxId: '${json['boxId']}',
        boxCode: _text(json['boxCode']) ?? '—',
        tier: _int(json['tier']),
        column: _int(json['column']),
        enabled: json['enabled'] == true,
        paused: json['paused'] == true,
        stopStatus: _text(json['stopStatus']) ?? 'missing',
        pauseReason: _text(json['pauseReason']),
        stopX: _num(json['stopX']),
        stopZ: _num(json['stopZ']),
      );

  final String boxId;
  final String boxCode;
  final int tier;
  final int column;
  final bool enabled;
  final bool paused;
  final String stopStatus;
  final String? pauseReason;
  final double? stopX;
  final double? stopZ;

  bool get stopValid => stopStatus == 'valid';
}

class RailRun {
  const RailRun({
    required this.id,
    required this.kind,
    required this.phase,
    required this.attempts,
    required this.gap,
    this.boxId,
    this.boxCode,
    this.startedAt,
    this.finishedAt,
    this.mediaAssetId,
    this.reason,
  });

  factory RailRun.fromJson(Map<String, dynamic> json) => RailRun(
        id: '${json['id']}',
        kind: _text(json['kind']) ?? '',
        phase: _text(json['phase']) ?? '',
        attempts: _int(json['attempts']),
        gap: json['gap'] == true,
        boxId: _text(json['boxId']),
        boxCode: _text(json['boxCode']),
        startedAt: parseServerTime(json['startedAt']),
        finishedAt: parseServerTime(json['finishedAt']),
        mediaAssetId: _text(json['mediaAssetId']),
        reason: _text(json['reason']),
      );

  final String id;
  final String kind;
  final String phase;
  final int attempts;
  final bool gap;
  final String? boxId;
  final String? boxCode;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? mediaAssetId;
  final String? reason;

  /// Giờ ghi trên ảnh: lúc lượt chụp xong, thiếu thì lấy lúc bắt đầu.
  DateTime? get takenAt => finishedAt ?? startedAt;
}

class RailCapture {
  const RailCapture({
    required this.id,
    required this.railId,
    required this.boxId,
    required this.status,
    this.requestedAt,
    this.expiresAt,
    this.mediaAssetId,
  });

  factory RailCapture.fromJson(Map<String, dynamic> json) => RailCapture(
        id: '${json['id']}',
        railId: '${json['railId']}',
        boxId: '${json['boxId']}',
        status: _text(json['status']) ?? 'unknown',
        requestedAt: parseServerTime(json['requestedAt']),
        expiresAt: parseServerTime(json['expiresAt']),
        mediaAssetId: _text(json['mediaAssetId']),
      );

  final String id;
  final String railId;
  final String boxId;
  final String status;
  final DateTime? requestedAt;
  final DateTime? expiresAt;
  final String? mediaAssetId;

  bool get isOpen =>
      status == 'waiting' || status == 'moving' || status == 'capturing';

  bool get canCancel => status == 'waiting';

  (String, RailTone) get info => switch (status) {
        'waiting' => ('Đang chờ', RailTone.warn),
        'moving' => ('Đang di chuyển tới hộp', RailTone.busy),
        'capturing' => ('Đang chụp', RailTone.busy),
        'done' => ('Đã chụp xong', RailTone.ok),
        'failed' => ('Chụp thất bại', RailTone.bad),
        'expired' => ('Hết hạn', RailTone.neutral),
        'cancelled' => ('Đã hủy', RailTone.neutral),
        _ => ('Không rõ kết quả', RailTone.neutral),
      };
}

String railJobLabel(String? kind) => switch (kind) {
      null || '' => 'Không có',
      'home' => 'Về gốc',
      'manual' => 'Dịch khung',
      // 2026-12-01 10:38 (+07): Quản trị viên trại đưa camera tới điểm từ web.
      'goto' => 'Đưa camera tới điểm',
      // 2026-11-30 17:29 (+07): việc đặt gốc do Quản trị viên trại gửi từ web.
      'setzero' => 'Đặt gốc',
      // 2026-11-30 23:17 (+07): chế độ chỉnh tay do Quản trị viên trại bật, tắt từ web.
      'release' => 'Nhả động cơ',
      'hold' => 'Khóa động cơ',
      'immediate' => 'Chụp theo yêu cầu',
      'scheduled' => 'Chụp theo lịch',
      _ => kind,
    };

const railPhases = <String, (String, RailTone)>{
  'done': ('Hoàn tất', RailTone.ok),
  'gap': ('Hụt ảnh', RailTone.warn),
  'failed': ('Thất bại', RailTone.bad),
  'fault': ('Lỗi chuyển động', RailTone.bad),
  'lost': ('Mất liên lạc', RailTone.bad),
  'unknown': ('Không rõ kết quả', RailTone.neutral),
  'cleared': ('Đã hủy', RailTone.neutral),
  'moving': ('Đang di chuyển', RailTone.busy),
  'received': ('Đã nhận việc', RailTone.busy),
  'stopped': ('Đã dừng, chờ ảnh', RailTone.busy),
};

(String, RailTone) railPhaseInfo(String phase) =>
    railPhases[phase] ?? (phase.isEmpty ? '—' : phase, RailTone.neutral);

/// Lý do không bấm được "Chụp qua khung ray"; null là bấm được.
String? captureBlockReason(RailSlot slot, RailCapture? request) {
  if (!slot.enabled) return 'Hộp đã tắt chụp qua khung ray';
  if (!slot.stopValid) return 'Điểm dừng chưa hợp lệ';
  if (request != null && request.isOpen) {
    return request.status == 'waiting' ? 'Đang chờ chụp' : 'Đang chụp';
  }
  return null;
}

/// Yêu cầu mới nhất của mỗi hộp.
Map<String, RailCapture> latestRequestByBox(Iterable<RailCapture> requests) {
  final result = <String, RailCapture>{};
  for (final request in requests) {
    final held = result[request.boxId];
    final newer = held == null ||
        (request.isOpen && !held.isOpen) ||
        (request.isOpen == held.isOpen &&
            (request.requestedAt?.isAfter(held.requestedAt ?? DateTime(0)) ??
                false));
    if (newer) result[request.boxId] = request;
  }
  return result;
}

/// Các lượt có ảnh, mới nhất trước.
List<RailRun> runsWithImage(Iterable<RailRun> runs, {String? boxId}) {
  final result = runs
      .where(
          (r) => r.mediaAssetId != null && (boxId == null || r.boxId == boxId))
      .toList()
    ..sort((a, b) =>
        (b.takenAt ?? DateTime(0)).compareTo(a.takenAt ?? DateTime(0)));
  return result;
}

// 2026-12-01 19:26 (+07): lưới vẽ hộp theo chỗ nằm thật (điểm dừng) giống sơ đồ Hiệu chuẩn trên web.
String railCellName(int tier, int column) =>
    'Tầng ${tier + 1} · Cột ${column + 1}';

// Hai điểm lệch nhau không quá mức này là cùng một hàng hoặc cột.
const _sameLineMm = 50.0;

List<double> _stopLines(Iterable<double> values) {
  final sorted = values.toList()..sort();
  return [
    for (var i = 0; i < sorted.length; i++)
      if (i == 0 || sorted[i] - sorted[i - 1] > _sameLineMm) sorted[i],
  ];
}

int _lineOf(List<double> starts, double value) =>
    starts.where((start) => start <= value).length - 1;

/// Xếp theo điểm dừng: Z lớn ở trên, X nhỏ bên trái. null khi điểm dừng không
/// tạo đúng số hàng, số cột hoặc hai hộp trùng chỗ.
List<List<RailSlot?>>? _gridByStop(
    int tiers, int columns, List<RailSlot> slots) {
  final taught =
      slots.where((s) => s.stopX != null && s.stopZ != null).toList();
  final xs = _stopLines(taught.map((s) => s.stopX!));
  final zs = _stopLines(taught.map((s) => s.stopZ!));
  if (taught.isEmpty || xs.length != columns || zs.length != tiers) return null;
  final grid = List.generate(
      tiers, (_) => List<RailSlot?>.filled(columns, null, growable: false));
  for (final s in taught) {
    final row = tiers - 1 - _lineOf(zs, s.stopZ!);
    final column = _lineOf(xs, s.stopX!);
    if (grid[row][column] != null) return null;
    grid[row][column] = s;
  }
  // Ô trống và hộp chưa có điểm dừng lấp vào các chỗ còn lại theo thứ tự.
  final free = [
    for (var cell = 0; cell < tiers * columns; cell++)
      if (grid[cell ~/ columns][cell % columns] == null) cell,
  ];
  var next = 0;
  for (var cell = 0; cell < tiers * columns; cell++) {
    final here = slots
        .where((s) => s.tier == cell ~/ columns && s.column == cell % columns)
        .firstOrNull;
    if (here != null && taught.contains(here)) continue;
    final at = free[next++];
    grid[at ~/ columns][at % columns] = here;
  }
  return grid;
}

/// Lưới tầng × cột; ô trống là null. Chưa đủ điểm dừng thì theo ô đã lưu.
List<List<RailSlot?>> railGrid(int tiers, int columns, List<RailSlot> slots) =>
    _gridByStop(tiers, columns, slots) ??
    [
      for (var tier = 0; tier < tiers; tier++)
        [
          for (var column = 0; column < columns; column++)
            slots
                .where((s) => s.tier == tier && s.column == column)
                .firstOrNull,
        ],
    ];

/// Tên ô của một hộp theo chỗ vẽ trên lưới.
String railSlotCellName(
    int tiers, int columns, List<RailSlot> slots, RailSlot slot) {
  final grid = railGrid(tiers, columns, slots);
  for (var tier = 0; tier < grid.length; tier++) {
    final column = grid[tier].indexWhere((s) => s?.boxId == slot.boxId);
    if (column >= 0) return railCellName(tier, column);
  }
  return railCellName(slot.tier, slot.column);
}

/// Giá trị gửi lên máy chủ cho bộ lọc ngày: giờ tại trại, không ghi múi giờ.
String railDayQuery(DateTime day, {required bool end}) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}T${end ? '23:59:59' : '00:00:00'}';
}

const _codeMessages = <String, String>{
  'BR-73': 'Tài khoản của bạn không có quyền làm thao tác này.',
  'BR-78': 'Khung ray đang bận.',
  'BR-82': 'Yêu cầu chụp không còn ở trạng thái chờ.',
  'BR-83': 'Chỉ Quản lý trại được yêu cầu chụp.',
  'BR-88': 'Hộp chưa nằm trong ô hoặc chưa có điểm dừng hợp lệ.',
  'BR-89': 'Cần nhập lý do khi tạm dừng hộp.',
  'BR-90': 'Hộp đang tắt hoặc chưa nằm trong ô của khung.',
};

/// Đổi mã luật hoặc lỗi máy chủ thành câu người dùng đọc được.
String railErrorMessage(String? message, [int? status]) {
  final text = (message ?? '').trim();
  if (RegExp(r'^BR-\d+$').hasMatch(text)) {
    return '${_codeMessages[text] ?? 'Máy chủ từ chối thao tác.'} ($text)';
  }
  if (status == 401) return 'Phiên đăng nhập hết hạn.';
  if (status == 403) {
    return 'Tài khoản của bạn không có quyền làm thao tác này.';
  }
  if (text.isEmpty) {
    return 'Máy chủ báo lỗi${status == null ? '' : ' ($status)'}.';
  }
  return text;
}
