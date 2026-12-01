import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/app_back.dart';
import '../../../authentication/data/datasources/auth_local_data_source.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/models/crab_condition.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../data/models/crab_model.dart';
import 'crab_avatar.dart';

/// Phiếu hộp (1 hộp · 1 cua).
/// [embedded] = true: hiện luôn trên màn hộp (không sheet).
/// [mode]: `full` | `monitor` (tình trạng) | `feed` (ảnh thức ăn + loại + gam).
class DailyBoxCareSheet extends StatefulWidget {
  const DailyBoxCareSheet({
    super.key,
    required this.boxId,
    required this.boxCode,
    required this.crab,
    this.embedded = false,
    this.mode = 'full',
    this.farmId,
    this.onResult,
  });

  final String boxId;
  final String boxCode;
  final CrabModel crab;
  final bool embedded;
  final String mode;
  final String? farmId;
  final ValueChanged<String>? onResult;

  @override
  State<DailyBoxCareSheet> createState() => _DailyBoxCareSheetState();
}

class _DailyBoxCareSheetState extends State<DailyBoxCareSheet> {
  final _api = sl<ApiClient>();
  final _feedTypeCtrl = TextEditingController();
  final _feedGramCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _deadWeightCtrl = TextEditingController();
  final _deadLengthCtrl = TextEditingController();
  final _deadWidthCtrl = TextEditingController();

  String? _endCase;
  String _eat = 'many';
  String _condition = 'normal';
  String _activity = 'active';
  String _deadCause = 'Unknown';
  XFile? _pelletPhoto;
  XFile? _boxPhoto;
  bool _saving = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    // Prefill số đo hiện tại — người dùng chỉ sửa nếu cân lúc chết khác.
    _deadWeightCtrl.text = _num(widget.crab.weight);
    _deadLengthCtrl.text = _num(widget.crab.carapaceLengthMm);
    _deadWidthCtrl.text = _num(widget.crab.carapaceWidthMm);
  }

  static String _num(double? value) {
    if (value == null || value <= 0) return '';
    return value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
  }

  @override
  void dispose() {
    _feedTypeCtrl.dispose();
    _feedGramCtrl.dispose();
    _notesCtrl.dispose();
    _deadWeightCtrl.dispose();
    _deadLengthCtrl.dispose();
    _deadWidthCtrl.dispose();
    super.dispose();
  }

  bool get _isEnding => _endCase != null;

  Future<void> _openMoltForm() async {
    await context.push(
      RoutePaths.harvestForBox(
        widget.boxCode,
        farmId: widget.farmId,
        crabId: widget.crab.id,
        boxGuid: widget.boxId,
        weightBefore: widget.crab.weight,
        lengthBefore: widget.crab.carapaceLengthMm,
        widthBefore: widget.crab.carapaceWidthMm,
      ),
    );
    if (!mounted) return;
    widget.onResult?.call('molt');
  }

  Future<XFile?> _pickPhoto() async {
    final picker = ImagePicker();
    try {
      final shot = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 1920,
      );
      if (shot != null) return shot;
    } catch (_) {}
    if (kIsWeb) {
      return picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1920,
      );
    }
    return picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1920,
    );
  }

  Future<String?> _uploadFeedPhoto(XFile file, String kind) async {
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty
        ? file.name
        : '${kind}_${widget.boxCode}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: name),
      'boxId': widget.boxId,
      if (widget.crab.id.isNotEmpty) 'crabId': widget.crab.id,
      'relatedEntityType': 'CrabFeeding',
      'relatedEntityId': widget.crab.id,
      'photoKind': kind,
    });
    final res = await _api.dio.post<dynamic>('/operations/photo', data: form);
    final data = res.data;
    if (data is Map) {
      final nested = data['data'];
      if (nested is Map) {
        return (nested['url'] ?? nested['webViewLink'] ?? nested['shareLink'])
            ?.toString();
      }
      return data['url']?.toString();
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_endCase == 'escaped') {
      final reason = _notesCtrl.text.trim();
      if (reason.isEmpty || reason.length > 1000) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Nhập lý do thất lạc (1–1000 ký tự).'),
        ));
        return;
      }
      setState(() => _saving = true);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xác nhận cua thất lạc?'),
          content: const Text('Chỉ xác nhận sau khi kiểm tra thực tế. Hệ thống sẽ đóng phân bổ, giải phóng hộp và giữ lịch sử. Không phải ghi nhận tử vong.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xác nhận')),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) {
        setState(() => _saving = false);
        return;
      }
    } else {
      setState(() => _saving = true);
    }
    try {
      final tag = crabDisplayTag(widget.crab);
      final noteExtra = _notesCtrl.text.trim();

      if (_isEnding) {
        await _saveEndCase(tag: tag, extraNotes: noteExtra);
      } else {
        await _saveDaily(tag: tag, extraNotes: noteExtra);
      }

      if (!mounted) return;
      final result = _isEnding ? 'ended' : 'saved';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _endCase == 'escaped' ? 'Đã ghi nhận thất lạc và giải phóng hộp'
                : result == 'ended' ? 'Đã kết thúc hộp' : 'Đã lưu phiếu hôm nay',
          ),
          backgroundColor: CrabSenseColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
      widget.onResult?.call(result);
      if (widget.embedded) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        } else {
          appBack(context, fallback: RoutePaths.boxes);
        }
      } else {
        Navigator.pop(context, result);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không lưu được: ${_errText(error)}'),
          backgroundColor: kHomeDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveEndCase({
    required String tag,
    required String extraNotes,
  }) async {
    final crabId = widget.crab.id;
    if (crabId.isEmpty) throw StateError('Không xác định được cua.');
    final notes = [
      'Hộp ${widget.boxCode}', 'Cua: $tag',
      if (_endCase == 'dead') 'Cua chết',
      if (_endCase == 'escaped') 'Báo cáo cua xổng, cần quản lý xác minh',
      if (extraNotes.isNotEmpty) 'Ghi chú: $extraNotes',
    ].join('\n');
    if (_endCase == 'dead') {
      // Mortality performs the terminal transition and releases the box atomically.
      await _api.post<dynamic>('/mortality', data: {
        'crabId': crabId,
        'cause': _deadCause,
        'notes': notes,
        'weightGram': _toDouble(_deadWeightCtrl.text),
        'carapaceLengthMm': _toDouble(_deadLengthCtrl.text),
        'carapaceWidthMm': _toDouble(_deadWidthCtrl.text),
      });
    } else if (_endCase == 'escaped') {
      final result = await _api.safePost<dynamic>('/crabs/$crabId/missing', data: {
        'boxId': widget.boxId,
        'reason': extraNotes,
      });
      if (result.failure != null) throw result.failure!;
    } else {
      throw StateError('Sử dụng luồng thu hoạch được phân công.');
    }
  }

  Future<void> _saveDaily({
    required String tag,
    required String extraNotes,
  }) async {
    String? pelletUrl;
    String? boxUrl;
    try {
      setState(() => _uploading = true);
      if (_pelletPhoto != null) {
        pelletUrl = await _uploadFeedPhoto(_pelletPhoto!, 'feed_pellet');
      }
      if (_boxPhoto != null) {
        boxUrl = await _uploadFeedPhoto(_boxPhoto!, 'feed_box');
      }
    } catch (e) {
      if (!mounted) rethrow;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ảnh chưa lên được: $e — vẫn lưu phiếu.'),
          backgroundColor: kHomeWarning,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }

    final feedType = _feedTypeCtrl.text.trim();
    final grams = _feedGramCtrl.text.trim();
    final notes = [
      'Phiếu hộp ${widget.boxCode}',
      'Cua: $tag',
      'Ăn: ${_eatLabel(_eat)}',
      'Đánh dấu: ${_conditionLabel(_condition)}',
      if (feedType.isNotEmpty) 'Thức ăn: $feedType',
      if (grams.isNotEmpty) 'Lượng: ${grams}g',
      'Hoạt động: ${_activityLabel(_activity)}',
      if (pelletUrl != null && pelletUrl.isNotEmpty) 'Ảnh viên thức ăn: $pelletUrl',
      if (boxUrl != null && boxUrl.isNotEmpty) 'Ảnh hộp cho ăn: $boxUrl',
      if (extraNotes.isNotEmpty) 'Ghi chú: $extraNotes',
    ].join('\n');

    final qty = double.tryParse(grams);
    final photoUrls = [
      if (pelletUrl != null && pelletUrl.isNotEmpty) pelletUrl,
      if (boxUrl != null && boxUrl.isNotEmpty) boxUrl,
    ];
    await _api.post<dynamic>(
      '/operations',
      data: await _opBody(
        type: 'feeding',
        notes: notes,
        includeCare: true,
        photoUrls: photoUrls,
        foodType: feedType,
        quantity: qty,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tag = crabDisplayTag(widget.crab);
    final formBody = _buildFormBody(tag);

    if (widget.embedded) {
      return Container(
        decoration: BoxDecoration(
          color: CrabSenseColors.primaryMuted,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: CrabSenseColors.primaryLight),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: CrabSenseColors.primary),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: formBody,
            ),
          ],
        ),
      );
    }

    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        decoration: BoxDecoration(
          color: kHomeSurface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: kHomeBorder),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: kHomeBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: formBody,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormBody(String tag) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.embedded) ...[
          Row(
            children: [
              const CrabAvatar(size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hộp ${widget.boxCode}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: kHomeTextMain,
                      ),
                    ),
                    Text(
                      '$tag · ${widget.crab.weight.round()}g · '
                      '${crabSpeciesVi(widget.crab.species)}',
                      style: const TextStyle(fontSize: 13, color: kHomeTextSub),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ] else ...[
          Text(
            widget.mode == 'feed'
                ? 'Cho ăn'
                : widget.mode == 'monitor'
                ? 'Theo dõi'
                : 'Phiếu hôm nay',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: kHomePrimaryDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.mode == 'feed'
                ? 'Ảnh, loại thức ăn và gam — có thì ghi, không có thì vẫn lưu.'
                : widget.mode == 'monitor'
                ? 'Tình trạng nếu có. Hôm nào không rảnh chụp vẫn lưu được.'
                : 'Có gì ghi nấy — không bắt ảnh.',
            style: const TextStyle(fontSize: 12, color: kHomeTextSub),
          ),
          const SizedBox(height: 12),
        ],
        if (widget.mode != 'feed') ...[
          _section('Kết thúc hộp'),
          _pills(
            value: _endCase ?? '',
            options: const {
              '': 'Đang nuôi',
              'dead': 'Cua chết',
              'escaped': 'Cua thất lạc',
              'molting': 'Cua lột',
            },
            onChanged: (v) {
              if (v == 'molting') {
                _openMoltForm();
                return;
              }
              setState(() => _endCase = v.isEmpty ? null : v);
            },
          ),
        ],
        if (_isEnding && widget.mode != 'feed') ...[
          const SizedBox(height: 14),
          if (_endCase == 'dead') ...[
            const Text(
              'Ghi lại số đo lúc chết — không bắt buộc, mặc định lấy số đo hiện tại.',
              style: TextStyle(color: kHomeTextSub, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _field(_deadWeightCtrl, 'Cân lúc chết (g)'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(_deadLengthCtrl, 'Dài mai (mm)'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(_deadWidthCtrl, 'Rộng mai (mm)'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _section('Nguyên nhân'),
            _pillsGrid(
              value: _deadCause,
              options: const {
                'Unknown': 'Không rõ',
                'Disease': 'Bệnh',
                'WaterQuality': 'Chất lượng nước',
                'Cannibalism': 'Cắn nhau',
                'Temperature': 'Nhiệt độ',
                'Feeding': 'Cho ăn',
                'Handling': 'Vận chuyển',
                'Other': 'Khác',
              },
              onChanged: (v) => setState(() => _deadCause = v),
            ),
          ] else ...[
            const Text(
              'Kiểm tra hộp thực tế trước khi xác nhận. Hộp sẽ được giải phóng và hồ sơ cua được giữ lại.',
              style: TextStyle(color: kHomeTextSub, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          _field(_notesCtrl, _endCase == 'escaped' ? 'Lý do thất lạc (bắt buộc)' : 'Ghi chú (không bắt buộc)', lines: 2),
        ] else ...[
          if (widget.mode == 'monitor') ...[
            const SizedBox(height: 16),
            _section('Đánh giá lượng ăn'),
            _pills(
              value: _eat,
              options: const {
                'many': 'Ăn nhiều',
                'little': 'Ít',
                'none': 'Không ăn',
              },
              onChanged: (v) => setState(() => _eat = v),
            ),
          ],
          if (widget.mode == 'feed') ...[
            const SizedBox(height: 16),
            _section('Thông tin thức ăn'),
            // 2026-12-01 13:58 (+07): chọn loại thức ăn (cùng danh sách với phần cho ăn của cua).
            DropdownButtonFormField<String>(
              initialValue:
                  _feedTypeCtrl.text.isEmpty ? '' : _feedTypeCtrl.text,
              isExpanded: true,
              decoration: InputDecoration(
                filled: true,
                fillColor: kHomeBg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: kHomeBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: kHomeBorder),
                ),
              ),
              items: const [
                DropdownMenuItem(value: '', child: Text('Không ghi loại thức ăn')),
                DropdownMenuItem(value: 'Cá tạp', child: Text('Cá tạp')),
                DropdownMenuItem(value: 'Tôm', child: Text('Tôm')),
                DropdownMenuItem(value: 'Cua nhỏ', child: Text('Cua nhỏ')),
                DropdownMenuItem(
                  value: 'Thức ăn công nghiệp',
                  child: Text('Thức ăn công nghiệp'),
                ),
                DropdownMenuItem(value: 'Khác', child: Text('Khác')),
              ],
              onChanged: (v) => _feedTypeCtrl.text = v ?? '',
            ),
            const SizedBox(height: 10),
            _field(_feedGramCtrl, 'Bao nhiêu gam'),
            const SizedBox(height: 14),
            _section('Ảnh thức ăn'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _photoSlot(
                    title: 'Thức ăn',
                    file: _pelletPhoto,
                    onTap: () async {
                      final shot = await _pickPhoto();
                      if (shot != null && mounted) {
                        setState(() => _pelletPhoto = shot);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _photoSlot(
                    title: 'Hộp khi cho ăn',
                    file: _boxPhoto,
                    onTap: () async {
                      final shot = await _pickPhoto();
                      if (shot != null && mounted) {
                        setState(() => _boxPhoto = shot);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
          if (widget.mode != 'feed') ...[
            const SizedBox(height: 14),
            _section('Đánh dấu tình trạng'),
            _pillsGrid(
              value: _condition,
              options: {
                for (final c in CrabCondition.selectable)
                  c.apiKey: c.displayStatus.label,
              },
              onChanged: (v) => setState(() => _condition = v),
            ),
            if (_condition == 'molting') ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _openMoltForm(),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Mở phiếu lột / thu hoạch'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            _section('Hoạt động'),
            _pillsGrid(
              value: _activity,
              options: const {
                'active': 'Di chuyển nhiều',
                'still': 'Không di chuyển',
                'no_response': 'Không phản ứng khi tiếp xúc',
                'corner': 'Chui sâu vào góc hộp',
              },
              onChanged: (v) => setState(() => _activity = v),
            ),
          ],
          const SizedBox(height: 14),
          _section('Ghi chú'),
          _field(_notesCtrl, 'Nếu có…', lines: 2),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            onPressed: (_saving || _uploading) ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: _isEnding
                  ? kHomeDanger
                  : CrabSenseColors.primary,
              foregroundColor: _isEnding
                  ? Colors.white
                  : CrabSenseColors.textOnPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: (_saving || _uploading)
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _isEnding
                          ? Colors.white
                          : CrabSenseColors.textOnPrimary,
                    ),
                  )
                : Text(
                    _endCase == 'dead' ? 'Xác nhận cua chết' : _endCase == 'escaped' ? 'Xác nhận thất lạc' : 'Lưu phiếu hôm nay',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _photoSlot({
    required String title,
    required XFile? file,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _uploading ? null : onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          color: kHomeBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: file == null ? kHomeBorder : CrabSenseColors.primary,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: file == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.photo_camera_outlined, color: kHomeTextSub),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: kHomeTextMain,
                    ),
                  ),
                  const Text(
                    'Chụp',
                    style: TextStyle(fontSize: 11, color: kHomeTextSub),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_rounded, color: kHomeGreen),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: kHomeTextMain,
                    ),
                  ),
                  const Text(
                    'Chụp lại',
                    style: TextStyle(fontSize: 11, color: kHomeTextSub),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w800,
        color: kHomePrimaryDark,
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String hint, {
    int lines = 1,
  }) => TextField(
    controller: controller,
    maxLines: lines,
    keyboardType: _isNumericHint(hint)
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    inputFormatters: _isNumericHint(hint)
        ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
        : null,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: kHomeTextSub, fontSize: 13),
      filled: true,
      fillColor: kHomeBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kHomeBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kHomeBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: CrabSenseColors.primary,
          width: 1.5,
        ),
      ),
    ),
  );

  Widget _pills({
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Row(
      children: [
        for (final e in options.entries) ...[
          if (e.key != options.keys.first) const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => onChanged(e.key),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: value == e.key
                      ? CrabSenseColors.primary
                      : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: value == e.key
                        ? CrabSenseColors.primary
                        : kHomeBorder,
                    width: value == e.key ? 1.5 : 1,
                  ),
                ),
                child: Text(
                  e.value,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: value == e.key
                        ? CrabSenseColors.textOnPrimary
                        : kHomeTextMain,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 2 cột, cùng kiểu tick với [Kết thúc hộp] / [Đánh giá lượng ăn]:
  /// chọn = nền primary + chữ trắng, chưa chọn = trắng + viền.
  Widget _pillsGrid({
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) {
    final entries = options.entries.toList();
    return Column(
      children: [
        for (var i = 0; i < entries.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _pillCell(entries[i], value, onChanged),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: i + 1 < entries.length
                    ? _pillCell(entries[i + 1], value, onChanged)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _pillCell(
    MapEntry<String, String> e,
    String value,
    ValueChanged<String> onChanged,
  ) {
    final selected = value == e.key;
    return InkWell(
      onTap: () => onChanged(e.key),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? CrabSenseColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? CrabSenseColors.primary : kHomeBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          e.value,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: selected ? CrabSenseColors.textOnPrimary : kHomeTextMain,
          ),
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> _opBody({
    required String type,
    required String notes,
    required bool includeCare,
    List<String> photoUrls = const [],
    String foodType = '',
    double? quantity,
  }) async {
    final crabId = widget.crab.id;
    final ts = DateTime.now().toUtc().toIso8601String();
    final body = <String, dynamic>{
      'type': type,
      'boxIds': [widget.boxId],
      'notes': notes,
      'timestamp': ts.endsWith('Z') ? ts : '${ts}Z',
      'source': 'manual',
    };
    if (crabId.isNotEmpty) body['crabIds'] = [crabId];
    if (photoUrls.isNotEmpty) body['photoUrls'] = photoUrls;
    if (includeCare) {
      body['appetite'] = _eat;
      body['condition'] = switch (_condition) {
        'molting' => 'premolt',
        'problem' => 'attention',
        _ => _condition,
      };
      body['activityAfter'] = switch (_activity) {
        'still' || 'no_response' => 0,
        'corner' => 50,
        _ => 100,
      };
      if (foodType.isNotEmpty) body['foodType'] = foodType;
      if (quantity != null) {
        body['quantity'] = quantity;
        body['unit'] = 'g';
      }
    }
    try {
      final u = await sl<AuthLocalDataSource>().getCachedUser();
      if (u.id.isNotEmpty) body['operatorId'] = u.id;
      if (u.name.isNotEmpty) body['operatorName'] = u.name;
    } catch (_) {}
    return body;
  }

  String _errText(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final msg = data['message'] ?? data['title'] ?? data['error'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          return msg.toString();
        }
      }
      if (error.response?.statusCode != null) {
        return 'máy chủ ${error.response!.statusCode}';
      }
    }
    return error.toString();
  }

  String _eatLabel(String v) => switch (v) {
    'little' => 'ít',
    'none' => 'không ăn',
    _ => 'ăn nhiều',
  };

  String _conditionLabel(String v) =>
      CrabCondition.tryParse(v)?.displayStatus.label.toLowerCase() ??
      'bình thường';

  String _activityLabel(String v) => switch (v) {
    'still' => 'không di chuyển',
    'no_response' => 'không phản ứng khi tiếp xúc',
    'corner' => 'chui sâu vào góc hộp',
    _ => 'di chuyển nhiều',
  };

  static double? _toDouble(String raw) {
    final v = double.tryParse(raw.trim().replaceAll(',', '.'));
    return (v == null || v <= 0) ? null : v;
  }

  /// Ô nhập số: gam, (g), (mm)…
  static bool _isNumericHint(String hint) {
    final h = hint.toLowerCase();
    return h.contains('gam') || h.contains('(g)') || h.contains('(mm)');
  }
}
