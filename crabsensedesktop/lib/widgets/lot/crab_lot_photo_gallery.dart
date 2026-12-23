import '../../theme/lot_detail_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/production_models.dart';
import '../crab/crab_auth_image.dart';

class CrabLotPhotoGallery extends StatelessWidget {
  const CrabLotPhotoGallery({
    super.key,
    required this.lot,
    required this.urls,
    required this.token,
    this.onAdd,
  });

  final FarmingBatchRecord lot;
  final List<String> urls;
  final String token;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final photos = urls.where((url) => url.trim().isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
              child: Text(
                  lot.imageUrls.isEmpty && photos.isNotEmpty
                      ? 'Hình ảnh cua đã phân hộp'
                      : 'Hình ảnh lô nhập',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700))),
          Text('${photos.length} ảnh'),
          if (onAdd != null)
            TextButton(onPressed: onAdd, child: const Text('Thêm ảnh')),
        ]),
        const SizedBox(height: 16),
        if (photos.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: LotDetailTokens.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: LotDetailTokens.border),
            ),
            child: const Column(children: [
              Icon(Icons.photo_library_outlined,
                  size: 36, color: LotDetailTokens.primary),
              SizedBox(height: 8),
              Text('Chưa có ảnh lô nhập',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Ảnh sẽ xuất hiện tại đây khi được lưu cùng lô.',
                  textAlign: TextAlign.center),
            ]),
          )
        else
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width >= 1000
                ? 4
                : width >= 600
                    ? 3
                    : width >= 340
                        ? 2
                        : 1;
            final tileWidth = (width - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, runSpacing: 16, children: [
              for (var i = 0; i < photos.length; i++)
                SizedBox(
                  width: tileWidth,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: AspectRatio(
                            aspectRatio: 4 / 3,
                            child: InkWell(
                              onTap: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _PhotoLightbox(
                                      lot: lot,
                                      urls: photos,
                                      token: token,
                                      initialIndex: i)),
                              child: _LotPhoto(
                                  lot: lot, url: photos[i], token: token),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text('Ảnh ${i + 1}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                ),
            ]);
          }),
      ],
    );
  }
}

class _LotPhoto extends StatefulWidget {
  const _LotPhoto({required this.lot, required this.url, required this.token});
  final FarmingBatchRecord lot;
  final String url;
  final String token;
  @override
  State<_LotPhoto> createState() => _LotPhotoState();
}

class _LotPhotoState extends State<_LotPhoto> {
  int _attempt = 0;
  @override
  Widget build(BuildContext context) {
    final index = widget.lot.imageUrls.indexOf(widget.url);
    return ColoredBox(
      color: LotDetailTokens.background,
      child: SizedBox.expand(
        child: CrabAuthImage(
          key: ValueKey((widget.url, _attempt)),
          crabId: '',
          index: index < 0 ? 0 : index,
          token: widget.token,
          fallbackUrl: widget.url,
          proxyUrl: index < 0
              ? null
              : CrabAuthImage.lotProxyUrl(widget.lot.id, index),
          fit: BoxFit.contain,
          error: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.broken_image_outlined),
            const Text('Không tải được ảnh'),
            TextButton.icon(
                onPressed: () => setState(() => _attempt++),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Thử lại')),
          ])),
        ),
      ),
    );
  }
}

class _PhotoLightbox extends StatefulWidget {
  const _PhotoLightbox(
      {required this.lot,
      required this.urls,
      required this.token,
      required this.initialIndex});
  final FarmingBatchRecord lot;
  final List<String> urls;
  final String token;
  final int initialIndex;
  @override
  State<_PhotoLightbox> createState() => _PhotoLightboxState();
}

class _PhotoLightboxState extends State<_PhotoLightbox> {
  late int index = widget.initialIndex;
  void move(int delta) {
    final next = index + delta;
    if (next >= 0 && next < widget.urls.length) setState(() => index = next);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => move(1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 1000,
            height: MediaQuery.sizeOf(context).height * .8,
            child: Column(children: [
              Row(children: [
                const SizedBox(width: 16),
                Expanded(
                    child: Text('Ảnh ${index + 1} / ${widget.urls.length}',
                        style: const TextStyle(fontWeight: FontWeight.w700))),
                IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close)),
              ]),
              Expanded(
                child: ClipRect(
                  child: InteractiveViewer(
                    key: ValueKey(index),
                    minScale: 1,
                    maxScale: 5,
                    child: _LotPhoto(
                        lot: widget.lot,
                        url: widget.urls[index],
                        token: widget.token),
                  ),
                ),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: 'Ảnh trước',
                    onPressed: index > 0 ? () => move(-1) : null,
                    icon: const Icon(Icons.chevron_left)),
                const Text('Cuộn hoặc chụm để phóng to'),
                IconButton(
                    tooltip: 'Ảnh sau',
                    onPressed:
                        index + 1 < widget.urls.length ? () => move(1) : null,
                    icon: const Icon(Icons.chevron_right)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
