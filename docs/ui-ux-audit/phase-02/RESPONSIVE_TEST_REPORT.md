# Responsive Test Report — Desktop Windows

Màn hình vật lý 1536×864, DPI 120 (125%). Screenshot dùng Win32 PrintWindow trên HWND của native Flutter. Resize tạm thời; cửa sổ cuối được trả về outer 1400×820.

| Target client | Outer window | Client đo | Thực sự chạy? | Bằng chứng |
|---:|---:|---:|---|---|
| 1920×1080 | — | — | Không, vượt màn hình | — |
| 1600×900 | — | — | Không, vượt màn hình | — |
| 1536×864 | 1536×864 | 1518×817 | Gần max; client target không đạt | [ảnh](screenshots/inbound-client-at-outer-1536x864.png) |
| 1440×900 | — | — | Không, vượt chiều cao | — |
| 1366×768 | 1381×806 | 1366×768 | Có, chính xác | [ảnh](screenshots/inbound-baseline-client-1366x768.png) |
| 1280×720 | 1295×758 | 1280×720 | Có, chính xác | [ảnh](screenshots/inbound-baseline-client-1280x720.png) |
| 1024×768 | 1039×806 | 1024×768 | Có, chính xác | [ảnh](screenshots/inbound-baseline-client-1024x768.png) |
| Pilot outer 1400×820 | 1400×820 | 1382×773 | Có | [overflow](screenshots/inbound-session-overflow-at-outer-1400x820.png) |
| Baseline đầu | 1400×820 | 1385×782 lúc đo | Có | [ảnh](screenshots/inbound-baseline-client-1385x782.png) |

Outer max nằm trong bounds 0,0→1536,864. Client 1536×864 không thể đạt trên màn hình này do titlebar/viền.

## Observations

- **1024×768:** sidebar chiếm nhiều chiều ngang; filter wrap; table columns không cùng hiện; vùng dọc còn lại thiếu cho list đầy đủ.
- **1280×720, 1366×768:** filter vẫn wrap; table rộng hơn vùng nhìn thấy; body/pagination không hiện trọn.
- **1382×773:** debug overlay xác nhận **BOTTOM OVERFLOWED BY 111 PIXELS**.
- **1518×817:** KPI hai hàng, toolbar hai hàng; pagination còn thấy nhưng body bị ép thấp, row không đọc trọn.
- Table hỗ trợ scroll dọc/ngang bằng nested SingleChildScrollView; không có scrollbar hiển thị thường trực.
- Pagination không overlay theo source: body Expanded nằm trên bottomBar riêng. Kết luận là body/footer bị co/clipped, không phải footer đè row.

Không đổi resolution/DPI, không giả lập cửa sổ vượt màn hình, không thao tác form/dropdown/row action hay dữ liệu.
