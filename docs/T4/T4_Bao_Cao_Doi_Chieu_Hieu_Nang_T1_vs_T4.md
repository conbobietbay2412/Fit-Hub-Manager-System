# Báo cáo Task T4: Đo hiệu năng sau tối ưu & Đối chiếu Trước/Sau (`T1 vs T4`)

**Đồ án:** Hệ thống Quản lý Phòng Gym FitLife Hub (`CSC12002` — Cơ sở dữ liệu nâng cao)  
**Nhóm:** `ADB.24C03.17`  
**Mục tiêu:** Đo lại hiệu năng 10 kịch bản (`KB1..KB10`) sau khi triển khai thiết kế vật lý ở Task T3 (`sql/optimization/09..15`), đối chiếu trực tiếp với kết quả Baseline (Task T1) để đánh giá mức độ cải thiện về thời gian thực thi, I/O (`Buffers`) và chiến lược truy xuất (`Execution Plan`).

---

## 1. Điều kiện & Quy ước đo

- **Cơ sở dữ liệu:** `fitlife_hub` (PostgreSQL, `block_size = 8192` bytes), đã nạp đầy đủ dữ liệu chuẩn (`01..07`) và toàn bộ script tối ưu T3 ([run_t3_all.sql](../../sql/optimization/run_t3_all.sql): `09_t3_indexes.sql` → `15_t3_verify_t3.sql`, 83/83 ca kiểm thử `PASS`) kèm `ANALYZE;`.
- **Truy vấn đo:** 10 câu `EXPLAIN (ANALYZE, BUFFERS)` trong [queries_t4.sql](../../sql/optimization/queries_t4.sql), giữ nguyên ngữ nghĩa, tham số lọc và tập kết quả với [08_baseline_benchmark_queries.sql](../../sql/08_baseline_benchmark_queries.sql) ở T1.
- **Quy ước lấy mẫu (nhất quán với T1):** Mỗi kịch bản chạy **3 lần liên tiếp**; **Lần 1** làm nóng cache, lấy **trung bình Lần 2 và Lần 3** làm kết quả đại diện ổn định. Toàn bộ log 30 lần chạy lưu tại [docs/T4/run/](run/).

---

## 2. Bảng tổng hợp đối chiếu `T1 (Baseline)` vs `T4 (Sau tối ưu)`

*(Số liệu đại diện = trung bình **Lần 2–3**; riêng cột `Buffers` trích từ Lần 3 ổn định)*

| Mã KB | Nhóm / Vấn đề | Plan T1 → T4 (ms) | Exec T1 (ms) | Exec T4 (ms) | Giảm (%) | Tăng tốc | Buffers T1 → T4 (Lần 3) | Thay đổi chiến lược chính (`Scan & Join`) |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| **KB1** | OLTP — Check-in cao điểm (VĐ 1) | `0.403` → `0.484` | `8.978` | `0.148` | **98.35%** | **60.7x** | `hit=1047` → `hit=11` | `Seq Scan` `GoiDaMua` → Partial Index `idx_gdm_mahv_dangdung` |
| **KB2** | OLTP — Lịch sử Check-in 3 tháng | `0.390` → `0.728` | `50.637` | `0.236` | **99.53%** | **214.6x** | `hit=1909, read=7972` → `hit=127` | `Parallel Seq Scan` 500k `CheckIn` → **Partition Pruning** (`checkin_2026_04..06`) + `idx_ctsd_macheckin_tgvao` |
| **KB3** | OLTP — Trùng lịch PT (VĐ 2) | `0.072` → `0.165` | `9.747` | `0.051` | **99.48%** | **191.1x** | `hit=1378` → `hit=8` | `Seq Scan` 96.5k `LichHen` → **`BitmapOr`** 2 Partial Index (`idx_lh_pt_ngay`, `idx_lh_hv_ngay`) |
| **KB4** | OLTP — Chi tiêu & Xét hạng (VĐ 4) | `0.410` → `0.378` | `12.381` | `0.116` | **99.06%** | **106.7x** | `hit=2535` → `hit=20` | `Seq Scan` 100k `HoaDon` → **`Index Only Scan`** (`idx_hd_mahv_ngaylap_inc`, `Heap Fetches: 0`) |
| **KB5** | OLAP — Lấp đầy phòng tập (VĐ 3) | `0.322` → `0.277` | `660.489` | `23.431` | **96.45%** | **28.2x** | `hit=1058, read=4262, temp=2950` → `hit=518, temp=0` | `Seq Scan` 500k `CheckIn` + `Disk Sort` → đọc **`mv_kb5_checkin_gio_cn`**, xóa sạch tràn đĩa |
| **KB6** | OLAP — Doanh thu 12 chi nhánh (VĐ 3) | `0.496` → `0.201` | `118.467` | `2.198` | **98.14%** | **53.9x** | `hit=3768, temp=352` → `hit=29, temp=0` | `Parallel Seq Scan` `HoaDon`+`ThanhToan` → đọc **`mv_kb6_doanhthu_ngay_cn`**, xóa `temp` |
| **KB7** | OLAP — Top 15 bán chạy (QT10) | `0.923` → `0.288` | `480.099` | `28.005` | **94.17%** | **17.1x** | `hit=5651, temp=1140` → `hit=653, temp=0` | `Seq Scan` 3 bảng + `Disk Sort` → đọc **`mv_kb7_banhang_ngay_cn_spdv`**, xóa sạch tràn đĩa |
| **KB8** | OLAP — Hoa hồng & Đánh giá PT (VĐ 5) | `1.164` → `0.330` | `50.466` | `1.030` | **97.96%** | **49.0x** | `hit=2347` → `hit=27` | `Seq Scan` `LichHen`+`DanhGiaHLV`+Range Join → đọc **`mv_kb8_hoahong_thang_cn_pt`** |
| **KB9** | OLAP — Cảnh báo Churn / Hết hạn | `0.246` → `0.225` | `165.962` | `0.554` | **99.67%** | **299.6x** | `hit=3387, read=4166` → `hit=396` | Bỏ `MAX()` 500k `CheckIn` → `idx_gdm_hethan_dangdung` (`LIMIT 100`) + cột suy diễn **`hv.LanCheckInCuoi`** |
| **KB10** | OLAP — Công suất lớp học (QT05) | `0.458` → `0.646` | `129.834` | `56.069` | **56.81%** | **2.3x** | `hit=1250, read=3358` → `hit=2369` | `Seq Scan` 572k `CTSD` → **`Bitmap Index Scan`** Partial Index `idx_ctsd_mabuoihoc_inc` (chỉ đọc 40k dòng) |

---

## 3. Chi tiết 3 lần đo tại T4

| Mã KB | Lần 1 (Cold/Warm) | Lần 2 | Lần 3 | TB Lần 2–3 | Buffers Lần 1 | Buffers Lần 2 & 3 |
| :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| **KB1** | Plan `6.766` \| Exec `1.574` ms | Plan `0.422` \| Exec `0.124` ms | Plan `0.546` \| Exec `0.172` ms | **0.148 ms** | `hit=7 read=4` | `hit=11` |
| **KB2** | Plan `9.674` \| Exec `5.561` ms | Plan `0.796` \| Exec `0.242` ms | Plan `0.660` \| Exec `0.229` ms | **0.236 ms** | `hit=108 read=22` | `hit=127` |
| **KB3** | Plan `2.558` \| Exec `0.589` ms | Plan `0.161` \| Exec `0.052` ms | Plan `0.169` \| Exec `0.050` ms | **0.051 ms** | `hit=5 read=3` | `hit=8` |
| **KB4** | Plan `3.473` \| Exec `1.927` ms | Plan `0.406` \| Exec `0.144` ms | Plan `0.350` \| Exec `0.088` ms | **0.116 ms** | `hit=16 read=7` | `hit=20` |
| **KB5** | Plan `2.964` \| Exec `29.352` ms | Plan `0.314` \| Exec `23.470` ms | Plan `0.241` \| Exec `23.392` ms | **23.431 ms** | `hit=8 read=516` | `hit=518` |
| **KB6** | Plan `1.805` \| Exec `3.272` ms | Plan `0.225` \| Exec `2.166` ms | Plan `0.177` \| Exec `2.230` ms | **2.198 ms** | `hit=7 read=28` | `hit=29` |
| **KB7** | Plan `3.356` \| Exec `37.270` ms | Plan `0.303` \| Exec `27.861` ms | Plan `0.272` \| Exec `28.150` ms | **28.005 ms** | `hit=5 read=651` | `hit=653` |
| **KB8** | Plan `1.976` \| Exec `2.118` ms | Plan `0.320` \| Exec `1.043` ms | Plan `0.339` \| Exec `1.016` ms | **1.030 ms** | `hit=11 read=19` | `hit=27` |
| **KB9** | Plan `0.633` \| Exec `37.336` ms | Plan `0.225` \| Exec `0.534` ms | Plan `0.225` \| Exec `0.574` ms | **0.554 ms** | `hit=241 read=155` | `hit=396` |
| **KB10** | Plan `6.068` \| Exec `110.766` ms | Plan `0.674` \| Exec `63.533` ms | Plan `0.618` \| Exec `48.605` ms | **56.069 ms** | `hit=1781 read=597` | `hit=2369` |

---

## 4. Phân tích chi tiết từng kịch bản

1. **KB1 — Xác thực gói hội viên tại cổng check-in (`8.978 ms → 0.148 ms`, giảm `98.35%`):**
   - **T1:** Phải `Seq Scan` toàn bộ `74.586` dòng bảng `GoiDaMua` (`1040` buffers) chỉ để giữ lại gói của 1 hội viên.
   - **T4:** Partial Index `idx_gdm_mahv_dangdung` (trên `GoiDaMua(MaHV) WHERE TrangThai = 'Đang dùng'`) cùng PK index trên `SanPhamDichVu`, `ThoiHanDichVu` giúp truy xuất trực tiếp trong `11` blocks, đáp ứng tốt tải cao điểm check-in.

2. **KB2 — Tra cứu lịch sử check-in 3 tháng (`50.637 ms → 0.236 ms`, giảm `99.53%`):**
   - **T1:** `Parallel Seq Scan` cả `500.000` dòng `CheckIn` và `571.819` dòng `ChiTietSuDungDichVu` (`9.881` blocks).
   - **T4:** Phân vùng `RANGE` theo tháng trên `CheckIn` kích hoạt **Partition Pruning**: `Append` chỉ quét đúng 3 phân vùng `checkin_2026_04`, `checkin_2026_05`, `checkin_2026_06` qua index `(MaHV, ThoiGianVao DESC)`, rồi nối ghép bằng `idx_ctsd_macheckin_tgvao` (`127` blocks).

3. **KB3 — Kiểm tra trùng lịch PT 1:1 (`9.747 ms → 0.051 ms`, giảm `99.48%`):**
   - **T1:** Điều kiện `OR` trên 2 cột `(MaPT = ... OR MaHV = ...)` buộc PostgreSQL `Seq Scan` `96.512` dòng `LichHen`.
   - **T4:** Kết hợp **`BitmapOr`** từ 2 Partial Index `idx_lh_pt_ngay` và `idx_lh_hv_ngay` (`WHERE TrangThai IN ('Đã đặt', 'Đã hoàn thành')`), chỉ đọc `8` blocks. Kết hợp với ràng buộc `EXCLUDE USING GIST` ở mức DB để chống overbooking tuyệt đối.

4. **KB4 — Tính tổng chi tiêu 12 tháng & điểm thưởng (`12.381 ms → 0.116 ms`, giảm `99.06%`):**
   - **T1:** `Seq Scan` `100.000` dòng `HoaDon` (`2.535` blocks) để lấy 3 hóa đơn của 1 hội viên.
   - **T4:** Covering Partial Index `idx_hd_mahv_ngaylap_inc` (`INCLUDE (MaHD)`) cho phép **`Index Only Scan`** với `Heap Fetches: 0`, tổng I/O giảm xuống `20` blocks.

5. **KB5 — Thống kê lượt check-in & tỷ lệ lấp đầy (`660.489 ms → 23.431 ms`, giảm `96.45%`):**
   - **T1:** Quét `500.000` dòng `CheckIn` và bị tràn bộ nhớ `work_mem`, phải chạy `External Merge Disk Sort` (`temp read=2942 written=2950`, ~23 MiB).
   - **T4:** Đọc từ Materialized View `mv_kb5_checkin_gio_cn` (`518` blocks), `Sort` chạy hoàn toàn trên RAM (`quicksort Memory: 41kB`), **`temp = 0`**.

6. **KB6 — Doanh thu theo tháng & chi nhánh (`118.467 ms → 2.198 ms`, giảm `98.14%`):**
   - **T1:** `Parallel Seq Scan` + `Hash Join` `100.000` `HoaDon` và `94.999` `ThanhToan`, chạm ngưỡng `work_mem` (`temp=352` ở Lần 1 và Lần 3).
   - **T4:** Đọc trực tiếp `mv_kb6_doanhthu_ngay_cn` (`29` blocks), giảm thời gian từ `~118 ms` xuống `~2.2 ms`, **`temp = 0`**.

7. **KB7 — Top 15 sản phẩm/dịch vụ bán chạy (`480.099 ms → 28.005 ms`, giảm `94.17%`):**
   - **T1:** Join 3 bảng lớn (`241.667` `ChiTietHoaDon`, `100.000` `HoaDon`, `94.999` `ThanhToan`) kèm `Disk Sort` (`temp read=1137 written=1140`).
   - **T4:** Đọc từ `mv_kb7_banhang_ngay_cn_spdv` (`653` blocks) + `top-N heapsort Memory: 28kB`, **`temp = 0`**.

8. **KB8 — Hoa hồng & điểm đánh giá HLV (`50.466 ms → 1.030 ms`, giảm `97.96%`):**
   - **T1:** `Seq Scan` `LichHen` (`96.512`) + `DanhGiaHLV` (`53.589`) + Range Join `PhanCong`.
   - **T4:** Đọc từ `mv_kb8_hoahong_thang_cn_pt` (`27` blocks), loại bỏ hoàn toàn chi phí Range Join và quét bảng lớn khi xuất báo cáo.

9. **KB9 — Cảnh báo hội viên sắp hết hạn / lâu chưa tập (`165.962 ms → 0.554 ms`, giảm `99.67%`):**
   - **T1:** Phải quét toàn bộ `500.000` dòng `CheckIn` để tính `MAX(ThoiGianVao)` rồi mới join `GoiDaMua`.
   - **T4:** Nhờ cột suy diễn `HoiVien.LanCheckInCuoi` (được Trigger trên `CheckIn` tự động đồng bộ) kết hợp Partial Index `idx_gdm_hethan_dangdung`, truy vấn đọc theo thứ tự `NgayHetHan` và **dừng sớm ngay tại `LIMIT 100`** (`396` blocks).

10. **KB10 — Công suất & tỷ lệ tham gia lớp học (`129.834 ms → 56.069 ms`, giảm `56.81%`):**
    - **T1:** `Seq Scan` toàn bộ `571.819` dòng `ChiTietSuDungDichVu` trong khi >93% dòng có `MaBuoiHoc IS NULL`.
    - **T4:** Gom nhóm trước theo `MaBuoiHoc IS NOT NULL` tận dụng **`Bitmap Index Scan` trên Partial Index `idx_ctsd_mabuoihoc_inc`**, chỉ đọc đúng `40.000` dòng hợp lệ (`2.369` blocks) thay vì `571.819` dòng.

---

## 5. Kết luận

- **Nhóm OLTP (`KB1..KB4`):** Thời gian thực thi giảm xuống còn **`0.05 ms – 0.24 ms`** (giảm **98.35% – 99.53%**), giải quyết triệt để nghẽn check-in cao điểm (VĐ 1), kiểm tra overbooking PT (VĐ 2) và truy xuất điểm/hạng (VĐ 4).
- **Nhóm OLAP (`KB5..KB10`):** Thời gian báo cáo giảm **56.81% – 99.67%**, toàn bộ các truy vấn từng tràn đĩa (`KB5`, `KB6`, `KB7`) đều xử lý gọn trong RAM (`temp = 0`).
- **Tài liệu kèm theo:** Log đầy đủ 30 lần chạy nằm trong [docs/T4/run/](run/). *(Nếu nộp báo cáo Word, chụp ảnh minh họa từ DBeaver/`psql` tương ứng với các file `.3.txt` để đính kèm tương tự T1.)*
