-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.1)
-- File: 09_t3_indexes.sql
-- Mô tả: Tạo Secondary / Composite / Partial / Covering (INCLUDE) Index cho các
--        bảng nóng của KB1..KB10 theo "Bảng chốt giải pháp" Báo cáo T2 (mục VI).
-- Điều kiện: Chạy SAU bộ script nền sql/01..07 (DB đủ dữ liệu gốc T1).
-- Chạy lại nhiều lần được (idempotent): dùng CREATE INDEX IF NOT EXISTS.
-- KHÔNG tạo index cho bảng danh mục nhỏ (HangHoiVien, ChiNhanh, VaiTro, DanhMuc,
-- PhongTap, ThoiHanDichVu, SanPhamDichVu): Seq Scan 1-2 page rẻ hơn đọc index.
-- KHÔNG sửa/xóa dòng dữ liệu nào.
-- =============================================================================

-- [KB1, KB9] Gói ĐANG DÙNG của 1 hội viên (74.586 dòng -> vài dòng).
-- HoiVien(SoDienThoai) đã có UNIQUE -> không tạo thêm.
CREATE INDEX IF NOT EXISTS idx_gdm_mahv_dangdung
    ON GoiDaMua (MaHV)
    WHERE TrangThai = 'Đang dùng';

-- [KB9] Đọc gói đang dùng theo hạn tăng dần, dừng sớm ở LIMIT 100.
CREATE INDEX IF NOT EXISTS idx_gdm_hethan_dangdung
    ON GoiDaMua (NgayHetHan ASC NULLS LAST)
    WHERE TrangThai = 'Đang dùng';

-- [KB2, KB9] Lịch sử check-in của 1 hội viên theo thời gian giảm dần.
-- MaHV lọc '=', ThoiGianVao lọc khoảng + ORDER BY DESC; hỗ trợ tìm MAX(ThoiGianVao)
-- khi đồng bộ HoiVien.LanCheckInCuoi. (Ở T3.2 sẽ tái tạo trên bảng phân vùng.)
CREATE INDEX IF NOT EXISTS idx_checkin_mahv_tgvao
    ON CheckIn (MaHV, ThoiGianVao DESC);

-- [KB2] Dò chi tiết sử dụng dịch vụ từ tập nhỏ CheckIn của hội viên.
-- (Ở T3.2 đổi thành (MaCheckIn, ThoiGianVao) để khớp FK ghép.)
CREATE INDEX IF NOT EXISTS idx_ctsd_macheckin
    ON ChiTietSuDungDichVu (MaCheckIn);

-- [KB3] Kiểm tra trùng lịch PT: điều kiện OR trên MaPT / MaHV -> BitmapOr 2 index.
CREATE INDEX IF NOT EXISTS idx_lh_pt_ngay
    ON LichHen (MaPT, NgayTap)
    WHERE TrangThai IN ('Đã đặt', 'Đã hoàn thành');

CREATE INDEX IF NOT EXISTS idx_lh_hv_ngay
    ON LichHen (MaHV, NgayTap)
    WHERE TrangThai IN ('Đã đặt', 'Đã hoàn thành');

-- [KB4] Tổng chi tiêu 12 tháng của 1 hội viên: bỏ Seq Scan 100.000 dòng HoaDon.
-- INCLUDE (MaHD) để có thể Index-Only Scan. ThanhToan(MaHD) đã có UNIQUE.
CREATE INDEX IF NOT EXISTS idx_hd_mahv_ngaylap_inc
    ON HoaDon (MaHV, NgayLap) INCLUDE (MaHD)
    WHERE TrangThai = 'Đã thanh toán';

-- [KB6, KB7] Lọc thanh toán thành công theo kỳ; phục vụ cả lúc REFRESH MV.
-- Lưu ý: kỳ dài 6-12 tháng (>70% dữ liệu) planner vẫn có thể chọn Seq Scan.
CREATE INDEX IF NOT EXISTS idx_tt_thoigian_inc
    ON ThanhToan (ThoiGian) INCLUDE (MaHD, SoTien)
    WHERE TrangThai = 'Thành Công';

-- [KB8] Dò đánh giá theo lịch hẹn: UNIQUE partial (R6) được tạo ở file 10.

-- [KB10] Đi từ lớp -> buổi học -> lượt sử dụng (bỏ quét >93% CTSD có MaBuoiHoc NULL).
CREATE INDEX IF NOT EXISTS idx_bh_malophoc
    ON XepLichBuoiHoc (MaLopHoc);

CREATE INDEX IF NOT EXISTS idx_ctsd_mabuoihoc_inc
    ON ChiTietSuDungDichVu (MaBuoiHoc) INCLUDE (MaSuDung)
    WHERE MaBuoiHoc IS NOT NULL;

-- Cập nhật thống kê + visibility map (cần cho Index-Only Scan).
-- Lưu ý: VACUUM không chạy được trong transaction block. Nếu dùng DBeaver hãy để
-- chế độ Auto-Commit (mặc định).
VACUUM (ANALYZE) GoiDaMua;
VACUUM (ANALYZE) CheckIn;
VACUUM (ANALYZE) ChiTietSuDungDichVu;
VACUUM (ANALYZE) LichHen;
VACUUM (ANALYZE) HoaDon;
VACUUM (ANALYZE) ThanhToan;
VACUUM (ANALYZE) XepLichBuoiHoc;

-- Báo cáo kiểm tra: danh sách index T3.1 và kích thước (chụp ảnh kết quả này).
SELECT i.tablename AS bang,
       i.indexname AS chi_muc,
       pg_size_pretty(pg_relation_size(format('%I.%I', i.schemaname, i.indexname)::regclass)) AS kich_thuoc,
       i.indexdef AS dinh_nghia
FROM pg_indexes i
WHERE i.schemaname = 'public'
  AND i.indexname IN ('idx_gdm_mahv_dangdung', 'idx_checkin_mahv_tgvao', 'idx_ctsd_macheckin',
                      'idx_gdm_hethan_dangdung', 'idx_lh_pt_ngay', 'idx_lh_hv_ngay', 'idx_hd_mahv_ngaylap_inc',
                      'idx_tt_thoigian_inc', 'idx_bh_malophoc', 'idx_ctsd_mabuoihoc_inc')
ORDER BY i.tablename, i.indexname;

-- Tổng dung lượng index theo bảng nóng (theo dõi chi phí ghi/lưu trữ).
SELECT relname AS bang,
       pg_size_pretty(pg_relation_size(oid))  AS du_lieu,
       pg_size_pretty(pg_indexes_size(oid))   AS tong_index
FROM pg_class
WHERE relname IN ('goidamua', 'checkin', 'chitietsudungdichvu', 'lichhen',
                  'hoadon', 'thanhtoan', 'xeplichbuoihoc')
  AND relkind IN ('r', 'p')
ORDER BY relname;
