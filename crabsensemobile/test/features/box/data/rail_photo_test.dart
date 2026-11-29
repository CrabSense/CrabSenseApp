// 2026-11-30 01:13 (+07): kiểm tra cách đọc ảnh khung ray của hộp.
import 'package:crabsensemobile/features/box/data/models/rail_photo.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> item(
  String id, {
  String name = 'rail-0a1b.jpg',
  String type = 'image/jpeg',
  String? at = '2026-11-30T01:00:00Z',
}) => {'id': id, 'fileName': name, 'contentType': type, 'createdAt': at};

void main() {
  test('keeps only rail images, newest first', () {
    final photos = railPhotosFrom({
      'success': true,
      'data': [
        item('old', at: '2026-11-29T01:00:00Z'),
        item('manual', name: 'crab.jpg'),
        item('video', name: 'rail-x.mp4', type: 'video/mp4'),
        item('new', at: '2026-11-30T01:00:00'),
        item('no-time', at: null),
      ],
    });
    expect(photos.map((p) => p.id), ['new', 'old']);
    expect(photos.first.takenAt.toUtc(), DateTime.utc(2026, 11, 30, 1));
  });

  test('a box without images gives an empty list', () {
    expect(railPhotosFrom({'success': true, 'data': <Object>[]}), isEmpty);
  });

  test('an unexpected answer is reported, not shown as empty', () {
    expect(() => railPhotosFrom('<html>'), throwsFormatException);
    expect(() => railPhotosFrom({'success': true}), throwsFormatException);
  });

  test('date filter covers the whole first and last day', () {
    RailPhoto at(String id, DateTime time) => RailPhoto(id: id, takenAt: time);
    final photos = [
      at('after', DateTime(2026, 11, 7)),
      at('last', DateTime(2026, 11, 6, 23, 59)),
      at('first', DateTime(2026, 11, 5)),
      at('before', DateTime(2026, 11, 4, 23, 59)),
    ];
    final day5 = DateTime(2026, 11, 5, 15);
    final day6 = DateTime(2026, 11, 6);
    expect(railPhotosBetween(photos, day5, day6).map((p) => p.id), [
      'last',
      'first',
    ]);
    expect(railPhotosBetween(photos, null, null).length, 4);
    expect(railPhotosBetween(photos, day6, null).map((p) => p.id), [
      'after',
      'last',
    ]);
    expect(railPhotosBetween(photos, null, day5).map((p) => p.id), [
      'first',
      'before',
    ]);
  });

  test('time is written in the Vietnamese order', () {
    expect(railPhotoTime(DateTime(2026, 11, 3, 8, 5)), '03/11/2026 08:05');
  });
}
