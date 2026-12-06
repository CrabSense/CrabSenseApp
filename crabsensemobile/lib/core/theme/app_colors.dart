import 'package:flutter/material.dart';

/// CrabSense Design System — đồng bộ CrabSenseFE web (teal #147E75, mint #EDF6F5).
/// 2026-12-06 14:00 (+07): đổi bảng màu từ lime/forest sang teal như FE; giữ nguyên tên token.
class CrabSenseColors {
  CrabSenseColors._();

  // ── Primary — Lime (accent) + Forest (ink) ────────────────────────
  static const Color primary = Color(0xFF147E75);
  static const Color primaryDark = Color(0xFF153B56);
  static const Color primaryLight = Color(0xFFE4F5ED);
  static const Color primaryMuted = Color(0xFFF7FBFA);

  // ── Secondary — Sage (nước / IoT), không dùng xanh dương marketing ─
  static const Color secondary = Color(0xFF13796E);
  static const Color secondaryLight = Color(0xFFDCEBE8);
  static const Color teal = Color(0xFF106A62);

  // ── Background & Surface ─────────────────────────────────────────────
  static const Color background = Color(0xFFEDF6F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceAlt = Color(0xFFF7FBFA);
  static const Color headerBg = Color(0xFF153B56);

  // ── Text ───────────────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFF153B56);
  static const Color textSecondary = Color(0xFF526F79);
  static const Color textHint = Color(0xFF8FA5AD);
  static const Color textOnPrimary = Color(0xFF153B56); // Chữ đậm trên nút lime
  static const Color textOnDark = Color(0xFFFFFFFF);

  // ── Borders & Dividers ─────────────────────────────────────────────
  static const Color border = Color(0xFFDCEBE8);
  static const Color divider = Color(0xFFE3EFEC);

  // ── Status Colors ──────────────────────────────────────────────────
  static const Color success = Color(0xFF2ECC71); // Xanh lá = OK
  static const Color successLight = Color(0xFFD5F5E3);
  static const Color warning = Color(0xFFF39C12); // Cam vàng = Cần chú ý
  static const Color warningLight = Color(0xFFFEF5E7);
  static const Color danger = Color(0xFFE74C3C); // Đỏ = Nguy hiểm
  static const Color dangerLight = Color(0xFFFDECEC);
  static const Color info = Color(0xFF3498DB); // Xanh = Thông tin
  static const Color infoLight = Color(0xFFD6EFF9);
  static const Color normal = Color(0xFF2ECC71); // Bình thường

  // ── Trạng thái cua / hộp ───────────────────────────────────────────
  //
  // Mã màu LẤY ĐÚNG từ app desktop (`DashboardColors`) chứ không dùng lại bộ
  // success/warning/danger ở trên: bộ đó là tông cũ nên xanh/đỏ/vàng của hai app
  // lệch nhau (desktop #22C55E vs #2ECC71, #EF4444 vs #E74C3C, #EAB308 vs
  // #F39C12) — nhìn song song thấy rõ là khác màu.
  //
  // Nguồn duy nhất: `shared/models/crab_condition.dart` + `BoxStatus` trong
  // `features/box_management/domain/models/boxes_models.dart`.
  static const Color statusNormal = Color(0xFF22C55E);
  static const Color statusWatch = Color(0xFFEAB308);
  static const Color statusRisk = Color(0xFFEF4444);
  static const Color statusIdle = Color(0xFF64748B);

  static const Color statusNormalBg = Color(0xFFDCFCE7);
  static const Color statusWatchBg = Color(0xFFFEF3C7);
  static const Color statusRiskBg = Color(0xFFFEE2E2);
  static const Color statusIdleBg = Color(0xFFEEF2F6);

  /// Tím = cua đang lột (desktop `moltPurple`). Dùng chung cho thẻ hộp, chú giải
  /// và chi tiết cua.
  static const Color molt = Color(0xFFA78BFA);
  static const Color moltLight = Color(0xFFF3EEFF);

  // ── Water Quality Indicator Colors ────────────────────────────────
  static const Color wqGood = Color(0xFF2ECC71);
  static const Color wqWarning = Color(0xFFF39C12);
  static const Color wqBad = Color(0xFFE74C3C);

  // ── Bottom Navigation ─────────────────────────────────────────────
  static const Color navActive = Color(0xFF147E75);
  static const Color navInactive = Color(0xFF8FA5AD);
  static const Color navBackground = Color(0xFFFFFFFF);

  // ── Shadow ────────────────────────────────────────────────────────
  static const Color shadow = Color(0x14000000); // rgba(0,0,0,0.08)
  static const Color shadowMedium = Color(0x1F000000); // rgba(0,0,0,0.12)

  // ── Gradients ─────────────────────────────────────────────────────
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF3FA83F), Color(0xFF147E75), Color(0xFF0F6F86)],
  );

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A9A8F), Color(0xFF147E75)],
  );

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF1A9A8F),
      Color(0xFF147E75),
      Color(0xFF106A62),
    ], // 2026-12-06 15:05 (+07): lime -> teal
  );

  static const LinearGradient waterGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF147E75),
      Color(0xFF153B56),
    ], // 2026-12-06 15:05 (+07): -> teal/navy FE
  );

  static const LinearGradient splashGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFFE4F5ED),
      Color(0xFFEDF6F5),
    ], // 2026-12-06 15:05 (+07): -> mint FE
  );
  // ── Legacy aliases — tương thích với code cũ ─────────────────────
  static const Color container = Color(0xFFF0F4F8);
  static const Color surfaceVariant = Color(0xFFF0F4F8);
  static const Color textDisabled = Color(0xFF9DB3C2);
  static const Color error = Color(0xFFE74C3C);
  static const Color accent = Color(
    0xFF147E75,
  ); // 2026-12-06 15:05 (+07): lime -> teal FE
  static const Color outline = Color(0xFFDDE4EB);
  static const Color outlineVariant = Color(0xFFEBEFF3);
  static const Color hintText = Color(0xFF9DB3C2);
  static const Color card = Color(0xFFFFFFFF);
}
