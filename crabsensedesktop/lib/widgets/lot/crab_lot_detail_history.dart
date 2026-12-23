import 'package:flutter/widgets.dart';
import '../../models/production_models.dart';
import 'crab_lot_photo_gallery.dart';

class CrabLotDetailHistory {
  const CrabLotDetailHistory({required this.lot, required this.imageUrls,
    this.token = '', this.onAddPhotos});
  final FarmingBatchRecord lot;
  final List<String> imageUrls;
  final String token;
  final VoidCallback? onAddPhotos;
  Widget gallery() => CrabLotPhotoGallery(
      lot: lot, urls: imageUrls, token: token, onAdd: onAddPhotos);
}
