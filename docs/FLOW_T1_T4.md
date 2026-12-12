# Luồng thực hiện Giai đoạn 2: Thiết kế CSDL mức Vật lý (`T1 → T4`)

**Đồ án:** Hệ thống Quản lý Phòng Gym FitLife Hub (`CSC12002` — Cơ sở dữ liệu nâng cao)  
**Nhóm:** `ADB.24C03.17` (5 thành viên; xem phân công ôn tập trong docs/on-tap)

---

> Trạng thái và phân công hiện hành: T1, T2 đã hoàn thành; xem bảng phân công cập nhật ở cuối tài liệu. Các bước dưới mô tả quy trình thực hiện.

## Tổng quan quy trình (`T1 → T4`)

```text
[01..07 SQL + Docker] ──► [T1: Đo Baseline 10 KB] ──► [T2: Thiết kế Vật lý (Ch.09)]
                                                                 │
                                                                 ▼
[T4: Đo lại & So sánh Trước/Sau] ◄── [T3: Triển khai Index, Partition, MV, Trigger, Role]
```

| Giai đoạn | Tên gọi | Đầu vào (Input) | Đầu ra (Output) | Trạng thái |
| :--- | :--- | :--- | :--- | :---: |
| **Nền tảng** | Schema & Seed dữ liệu chuẩn | `sql/01` → `07`, `docker/docker-compose.yml` | DB `fitlife_hub` (35 bảng, `block_size = 8192` bytes, 18/18 check = `0`) | ✅ Xong |
| **Task T1** | Đo hiệu năng gốc (Baseline) | `sql/08_baseline_benchmark_queries.sql` | `docs/T1/T1_Bao_Cao_Baseline_10_Kich_Ban_FitLifeHub.docx` | ✅ Xong |
| **Task T2** | Phân tích giao tác & Thiết kế vật lý | Báo cáo T1 + `01_create_schema.sql` + `docs/T2_Huong_Dan...docx` | Báo cáo T2 (CRUD, Đồ thị truy xuất, 10 Phiếu, Ước lượng đĩa, Bảng chốt giải pháp) | ✅ Xong |
| **Task T3** | Triển khai SQL tối ưu lên PostgreSQL | Bảng chốt giải pháp từ T2 | Bộ script SQL tối ưu (`sql/optimization/09..15`), log & báo cáo T3 (83/83 PASS) | ✅ Xong |
| **Task T4** | Đo lại & So sánh hiệu năng Trước/Sau | 10 câu SQL `queries_t4.sql` trên DB đã tối ưu ở T3 | Báo cáo T4 ([`T4_Bao_Cao_Doi_Chieu_Hieu_Nang_T1_vs_T4.md`](T4/T4_Bao_Cao_Doi_Chieu_Hieu_Nang_T1_vs_T4.md)) + log `docs/T4/run/` | ✅ Xong |

---

## Bước 0: Dựng Database đồng nhất cho cả 5 thành viên

Mỗi thành viên khi pull repo về chỉ cần chạy đúng 2 lệnh trong thư mục dự án (đã cố định `setseed()` nên dữ liệu 100% giống nhau trên mọi máy):

```powershell
docker compose -f docker/docker-compose.yml down -v
docker compose -f docker/docker-compose.yml up -d --build
```

Sau khi `docker logs -f fitlife-pg` báo 18 dòng kiểm tra toàn vẹn đều bằng `0` và PostgreSQL sẵn sàng, chạy `ANALYZE;` 1 lần:

```powershell
docker exec fitlife-pg psql -U postgres -d fitlife_hub -c "ANALYZE;"
```

### Quy mô dữ liệu chuẩn hiện tại (dùng thống nhất cho T1 → T4)

| Bảng trọng tâm | Số dòng | Bảng trọng tâm | Số dòng |
| :--- | ---: | :--- | ---: |
| `ChiTietSuDungDichVu` | `571.819` | `LichHen` | `96.512` |
| `CheckIn` | `500.000` | `ThanhToan` | `94.999` |
| `ChiTietHoaDon` | `241.667` | `GoiDaMua` | `74.586` |
| `LichSuHang` | `132.774` | `DanhGiaHLV` | `53.589` |
| `HoaDon` | `100.000` | `HoiVien` | `40.000` |

---

## Task T1 — Đo hiệu năng gốc (Baseline) ✅

* **File SQL:** `sql/08_baseline_benchmark_queries.sql` (10 kịch bản: `KB1..KB10`, mỗi thành viên 2 KB).
* **Quy ước đo:** Chạy `EXPLAIN (ANALYZE, BUFFERS)` 3 lần liên tiếp; lấy trung bình **Lần 2–3** làm kết quả đại diện ổn định (kèm ảnh chụp và full `QUERY PLAN` Lần 3).
* **Kết quả đại diện Baseline đã chốt:**

| Mã KB | Phụ trách | Vấn đề đề bài | Buffers TB (Lần 2–3) | Exec TB (ms) | Điểm nghẽn chính |
| :---: | :---: | :--- | :--- | :---: | :--- |
| **KB1** | Nguyễn Quang Vinh | VĐ 1 (Check-in cao điểm) | `hit=1047, read=0` | `8.978` | `Seq Scan` 74.586 dòng `GoiDaMua` (`Est 11.103` vs `Act 32.931`) |
| **KB2** | Nguyễn Quang Vinh | QT03, QT06 | `hit=1813, read=8068` | `50.637` | `Parallel Seq Scan` 500k `CheckIn` + 571.819 `CTSD` (3 luồng) + Ring Buffer |
| **KB3** | Trương Văn Phong | VĐ 2 (Overbooking PT) | `hit=1378, read=0` | `9.748` | `Seq Scan` 96.512 dòng `LichHen` + phép `OR` trên 2 cột |
| **KB4** | Phan Thành Lộc | VĐ 4 (Hạng hội viên) | `hit=2535, read=0` | `12.381` | `Seq Scan` 100.000 dòng `HoaDon` chỉ để giữ 3 dòng |
| **KB5** | Lê Văn Học | VĐ 3 (Log lấp đầy) | `hit=1026, read=4294, temp=2950` | `660.489` | `Seq Scan` 500k `CheckIn` + `External Merge Disk Sort` (~23,05 MiB) |
| **KB6** | Lê Việt Hải | VĐ 3 (Doanh thu chậm) | `hit=3768, temp=0–352` | `118.467` | `Parallel Seq Scan` 100k `HĐ` + 95k `TT` + Sort chạm ngưỡng `work_mem` |
| **KB7** | Lê Việt Hải | QT10 (Top bán chạy) | `hit=5651, temp=1140` | `480.099` | `Seq Scan` 3 bảng (436.666 dòng) + `Disk Sort` (~8,91 MiB) |
| **KB8** | Trương Văn Phong | VĐ 5 (Điều chuyển & HH) | `hit=2347, read=0` | `50.466` | `Seq Scan` 96.5k `LH` + 53.6k `ĐG` + lệch Range Join `~31,9×` |
| **KB9** | Phan Thành Lộc | QT10 (Churn / Hết hạn) | `hit=3371, read=4182` | `165.963` | `Seq Scan` 3 bảng + `MAX(ThoiGianVao)` trên 500k `CheckIn` (~75% TG) |
| **KB10** | Lê Văn Học | QT05, QT10 (Lớp học) | `hit=1234, read=3374` | `129.835` | `Seq Scan` 571.819 dòng `CTSD` (>93% `MaBuoiHoc IS NULL`) |

---

## Task T2 — Phân tích giao tác & Thiết kế CSDL mức Vật lý ✅

* **Tài liệu hướng dẫn & Báo cáo:** `docs/T2/T2_Bao_Cao_Thiet_Ke_Vat_Ly_FitLifeHub.docx` (theo chuẩn 6 bước Chương 09).
* **4 phần việc cần hoàn thành:**
  1. **Dữ liệu suy diễn & Ràng buộc mức DB** * (phân công hiện hành xem bảng cuối tài liệu): Chốt phương án lưu trữ thật (Trigger) vs tính lúc truy vấn cho `TongDiem`, `MaHangHienTai`, `LanCheckInCuoi`, `TongHoaDonGoc/KhuyenMai`, `SoLuongDaDangKy`, `TongHoaHong` + danh sách ràng buộc nghiệp vụ.
  2. **Ma trận CRUD & Đồ thị truy xuất** * (phân công hiện hành xem bảng cuối tài liệu): Lập ma trận `I/R/U/D` 10 KB × các bảng lớn, vẽ đồ thị truy xuất theo đúng số dòng mới ở Bước 0.
  3. **10 Phiếu phân tích chi tiết truy vấn (`KB1..KB10`)** * (phân công hiện hành xem bảng cuối tài liệu): Trích rõ câu SQL, `WHERE`, `JOIN`, `GROUP BY`, `ORDER BY`, tần suất TB/Cao điểm.
  4. **Ước lượng không gian đĩa & Chốt giải pháp Vật lý** * (phân công hiện hành xem bảng cuối tài liệu): Tính $R$, $\text{bfr} = \lfloor 8192/R \rfloor$, dung lượng hiện tại và dự báo 1–3 năm; chốt danh sách **Index**, **Partition**, **Materialized View**, **Trigger**, **Constraint** và **Role/GRANT**.

---

## Task T3 — Triển khai thiết kế vật lý bằng SQL ✅

* **Mục tiêu:** Hiện thực hóa toàn bộ bảng chốt giải pháp từ Task T2 thành các file SQL chạy sạch, có thể tái tạo trên PostgreSQL (gợi ý đặt trong `sql/optimization/`):
  1. **Secondary / Composite / Partial / Covering (`INCLUDE`) Index** cho các bảng nóng (`GoiDaMua`, `CheckIn`, `ChiTietSuDungDichVu`, `LichHen`, `HoaDon`, `ThanhToan`, `ChiTietHoaDon`, `DanhGiaHLV`) — không tạo Index thừa trên bảng danh mục nhỏ.
  2. **Range Partitioning** cho bảng Log lớn (`CheckIn` theo `ThoiGianVao`, cân nhắc `HoaDon`/`ThanhToan`) để kích hoạt Partition Pruning (KB2, KB5, KB9).
  3. **Materialized View / Bảng tổng hợp** cho các truy vấn OLAP nặng (KB5, KB6, KB7, KB8).
  4. **Dữ liệu suy diễn & Toàn vẹn:** Trigger cập nhật `HoiVien.LanCheckInCuoi`, `HoiVien.TongDiem/MaHangHienTai` (`SELECT ... FOR UPDATE`), và `EXCLUDE USING GIST` trên `LichHen` chống Overbooking.
  5. **Bảo mật & Phân quyền:** `VIEW` che cột nhạy cảm và `ROLE` / `GRANT` cho `QLT`, `QLCN`, `LETAN`, `HLV`, `NVBH`.

---

## Task T4 — Đo hiệu năng sau tối ưu & Đối chiếu Trước/Sau ✅

* **Mục tiêu:** Chạy lại chính xác 10 câu truy vấn trong `sql/08_baseline_benchmark_queries.sql` (hoặc truy vấn đọc qua Materialized View/cột suy diễn tương ứng đã thống nhất ở T2–T3) trên cơ sở dữ liệu sau khi áp dụng T3.
* **Quy ước đo (bắt buộc nhất quán với T1):**
  * Chạy `ANALYZE;` trước khi đo.
  * Đo **3 lần liên tiếp**, lấy **Lần 2–3** làm kết quả đại diện, kèm ảnh chụp và full `QUERY PLAN` Lần 3.
  * Lập **Bảng so sánh T1 (Baseline) vs T4 (Sau tối ưu)** theo từng kịch bản: `Planning Time`, `Execution Time` (% giảm), `Execution & Temp Buffers`, và sự thay đổi `Scan & Join Strategy` (`Seq Scan` → `Index Scan` / `Index Only Scan` / `Partition Pruning`, loại bỏ `External Merge Disk Sort`).


## Phân công nắm nội dung T1 và T2 (bản cập nhật)

T1 và T2 đã hoàn thành. T3 triển khai từ T2; T4 đo lại bản triển khai theo quy ước T1. Bảng dưới phân công trách nhiệm nắm nội dung và vấn đáp.

| Thành viên | T1 | T2 |
| --- | --- | --- |
| Nguyễn Quang Vinh | KB1, KB2 | Phiếu, đánh giá và giải pháp của 2 KB; CRUD, đường truy xuất và phân vùng CheckIn |
| Trương Văn Phong | KB3, KB8 | Phiếu, đánh giá và giải pháp của 2 KB; Lịch PT, phân công và hoa hồng |
| Phan Thành Lộc | KB4, KB9 | Phiếu, đánh giá và giải pháp của 2 KB; Điểm/hạng và dữ liệu suy diễn hội viên |
| Lê Việt Hải | KB6, KB7 | Phiếu, đánh giá và giải pháp của 2 KB; Doanh thu, bán chạy và dung lượng lưu trữ |
| Lê Văn Học | KB5, KB10 | Phiếu, đánh giá và giải pháp của 2 KB; Báo cáo lưu lượng, lớp học và phân quyền |
