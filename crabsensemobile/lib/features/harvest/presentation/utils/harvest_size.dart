import '../../../../core/network/api_client.dart';

const harvestSizeKeys = [
  'smallMinGram',
  'smallMaxGram',
  'mediumMaxGram',
  'largeMaxGram',
  'extraLargeMaxGram',
];
const defaultHarvestSizeLimits = <num>[70, 100, 120, 150, 200];
const harvestSizeChangedMessage =
    'Bảng cỡ đã thay đổi. Hãy kiểm tra lại cỡ trước khi lưu.';

class FarmHarvestSizeConfig {
  const FarmHarvestSizeConfig(this.version, this.limits, {this.appliedAtUtc});

  factory FarmHarvestSizeConfig.fromJson(Map json) {
    final thresholds = json['thresholds'] as Map;
    return FarmHarvestSizeConfig(
      json['version'] as int,
      [for (final key in harvestSizeKeys) thresholds[key] as num],
      appliedAtUtc: DateTime.tryParse(json['appliedAtUtc']?.toString() ?? ''),
    );
  }

  final int version;
  final List<num> limits;
  final DateTime? appliedAtUtc;

  static String path(String farmId) => '/farms/$farmId/harvest-size-config';

  static Future<FarmHarvestSizeConfig> load(ApiClient api, String farmId) async {
    final response = await api.get<Map<String, dynamic>>(path(farmId));
    return FarmHarvestSizeConfig.fromJson(response.data!['data'] as Map);
  }
}

// Cỡ XS của CrabSense và các mốc cấu hình của khu nuôi.
String? harvestSizeCode(num? grams, [List<num> limits = defaultHarvestSizeLimits]) {
  if (grams == null || !grams.isFinite || grams <= 0) return null;
  if (grams < limits[0]) return 'XS';
  if (grams <= limits[1]) return 'S';
  if (grams <= limits[2]) return 'M';
  if (grams <= limits[3]) return 'L';
  if (grams <= limits[4]) return 'XL';
  return 'XXL';
}
