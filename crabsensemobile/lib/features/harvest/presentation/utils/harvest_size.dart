// Cỡ theo TAS 7021-2010, bổ sung XS cho cua dưới 70 g.
String? harvestSizeCode(num? grams) {
  if (grams == null || !grams.isFinite || grams <= 0) {
    return null;
  }
  if (grams < 70) {
    return 'XS';
  }
  if (grams <= 100) {
    return 'S';
  }
  if (grams <= 120) {
    return 'M';
  }
  if (grams <= 150) {
    return 'L';
  }
  if (grams <= 200) {
    return 'XL';
  }
  return 'XXL';
}
