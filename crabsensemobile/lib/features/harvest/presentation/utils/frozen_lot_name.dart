/// Tên hiển thị dựa vào tháng của lô. Mã lô vẫn dùng để tra cứu.
String frozenLotDisplayName(Map<String, dynamic> lot) {
  String read(String key) =>
      (lot[key] ?? lot['${key[0].toUpperCase()}${key.substring(1)}'] ?? '')
          .toString();
  final code = read('lotCode');
  final monthly = RegExp(r'^FZM-(\d{4})-?(\d{2})(?:-|$)').firstMatch(code);
  final legacy = RegExp(r'^FZ-(\d{4})(\d{2})(\d{2})(?:-|$)').firstMatch(code);
  final date = DateTime.tryParse(read('frozenDate'));
  final year = monthly?.group(1) ?? legacy?.group(1) ?? date?.year.toString();
  final month =
      monthly?.group(2) ??
      legacy?.group(2) ??
      date?.month.toString().padLeft(2, '0');
  if (year == null || month == null) return 'Lô cấp đông';
  final day = legacy?.group(3);
  return 'Lô cấp đông tháng $month/$year${day == null ? '' : ' · Ngày $day/$month'}';
}
