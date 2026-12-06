-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 08_baseline_benchmark_queries.sql
-- Mô tả: 10 kịch bản truy vấn trọng tâm (chia đều cho nhóm 5 người: 2 KB/người)
--        dùng để ĐO HIỆU NĂNG GỐC (BASELINE) TRƯỚC KHI áp dụng Index, Partition,
--        Materialized View, Trigger/Constraint tối ưu ở Giai đoạn 2.
--
-- HƯỚNG DẪN CHẠY ĐO THỜI GIAN:
--   1. Trong DBeaver: Bôi đen từng khối EXPLAIN (ANALYZE, BUFFERS) ... ; và nhấn Ctrl + Enter.
--   2. Trong psql:    Bật `\timing on` rồi chạy từng truy vấn.
--   3. Ghi nhận các chỉ số:
--        - Execution Time (ms)
--        - Planning Time (ms)
--        - Shared Hit / Read Blocks (Disk I/O)
--        - Chiến lược quét (Seq Scan vs Index Scan / Partition Pruning)
--   4. Chạy mỗi câu 3 lần để lấy trung bình (lần 1: cold/warm cache, lần 2-3: warm cache).
--   Lưu ý: Dữ liệu mẫu trải dài từ 01/01/2025 đến 30/06/2026 (lấy mốc hiện tại = '2026-06-30').
-- =============================================================================


-- =============================================================================
-- KỊCH BẢN 1 (OLTP - Tần suất RẤT CAO | Vấn đề 1: Nghẽn Check-in giờ cao điểm)
-- Chức năng: F-001, F-015, F-034 - Xác thực hội viên & kiểm tra gói hợp lệ tại cổng QR
-- Bảng truy cập: HoiVien (40k), GoiDaMua (~75k), ThoiHanDichVu (24), SanPhamDichVu (64), HangHoiVien (4)
-- Kỳ vọng mục tiêu sau tối ưu: < 50ms (dưới 5ms khi có Index)
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    hv.MaHV,
    hv.TenHV,
    hhv.TenHang,
    gdm.MaGoiDaMua,
    sp.TenSPDV,
    dv.HinhThucSuDung,
    gdm.NgayKichHoat,
    gdm.NgayHetHan,
    gdm.SoBuoiConLai,
    gdm.TrangThai
FROM HoiVien hv
JOIN HangHoiVien hhv   ON hhv.MaHang = hv.MaHangHienTai
JOIN GoiDaMua gdm      ON gdm.MaHV = hv.MaHV
JOIN ThoiHanDichVu dv  ON dv.MaDV = gdm.MaDV
JOIN SanPhamDichVu sp  ON sp.MaSPDV = dv.MaDV
WHERE hv.SoDienThoai = '0910001234'
  AND gdm.TrangThai = 'Đang dùng'
  AND (gdm.NgayHetHan IS NULL OR gdm.NgayHetHan >= DATE '2026-06-30')
  AND (gdm.SoBuoiConLai IS NULL OR gdm.SoBuoiConLai > 0);


-- =============================================================================
-- KỊCH BẢN 2 (OLTP - Tần suất CAO | QT03, QT06)
-- Chức năng: F-017 - Tra cứu lịch sử Check-in và dịch vụ đã sử dụng của 1 hội viên trong 3 tháng gần nhất
-- Bảng truy cập: CheckIn (500k), ChiTietSuDungDichVu (~572k), GoiDaMua (~75k), SanPhamDichVu (64), ChiNhanh (12)
-- Điểm nghẽn gốc: Parallel Seq Scan trên cả CheckIn (500k) và ChiTietSuDungDichVu (~572k)
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    ci.MaCheckIn,
    ci.ThoiGianVao,
    ci.ThoiGianRa,
    cn.TenCN,
    ci.CuaKiemSoat,
    sp.TenSPDV,
    sd.MaLichHenPT,
    sd.MaBuoiHoc
FROM CheckIn ci
JOIN ChiNhanh cn              ON cn.MaCN = ci.MaCN
JOIN ChiTietSuDungDichVu sd   ON sd.MaCheckIn = ci.MaCheckIn
JOIN GoiDaMua gdm             ON gdm.MaGoiDaMua = sd.MaGoiDaMua
JOIN SanPhamDichVu sp         ON sp.MaSPDV = gdm.MaDV
WHERE ci.MaHV = 'HV00157'
  AND ci.ThoiGianVao >= TIMESTAMP '2026-04-01 00:00:00'
  AND ci.ThoiGianVao <  TIMESTAMP '2026-07-01 00:00:00'
ORDER BY ci.ThoiGianVao DESC;


-- =============================================================================
-- KỊCH BẢN 3 (OLTP - Tần suất CAO | Vấn đề 2: Xung đột đặt lịch HLV cá nhân)
-- Chức năng: F-020, F-021 - Kiểm tra xung đột lịch (Overbooking) trước khi đặt lịch PT 1:1
-- Bảng truy cập: LichHen (~96.5k)
-- Điểm nghẽn gốc: Quét toàn bảng LichHen (~96.5k) theo điều kiện OR trên (MaPT, NgayTap) và (MaHV, NgayTap)
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    lh.MaLichHen,
    lh.MaPT,
    lh.MaHV,
    lh.MaCN,
    lh.NgayTap,
    lh.BatDau,
    lh.KetThuc,
    lh.TrangThai
FROM LichHen lh
WHERE lh.NgayTap = DATE '2026-06-15'
  AND lh.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
  AND (lh.MaPT = 'NV016' OR lh.MaHV = 'HV00100')
  AND lh.BatDau < TIME '19:00:00'
  AND lh.KetThuc > TIME '18:00:00';


-- =============================================================================
-- KỊCH BẢN 4 (OLTP - Tần suất TRUNG BÌNH-CAO | Vấn đề 4: Tích điểm & xét nâng hạng)
-- Chức năng: F-011, F-044..F-047 - Tính lại tổng chi tiêu 12 tháng gần nhất từ bảng gốc
--            (mô phỏng cách tính thời gian thực gây nghẽn trước khi tối ưu lưu trữ/Trigger)
-- Bảng truy cập: HoaDon (100k), ThanhToan (95k), HoiVien (40k), HangHoiVien (4)
-- Điểm nghẽn gốc: Seq Scan trên HoaDon mỗi lần khách thanh toán
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    hv.MaHV,
    hv.TenHV,
    hv.TongDiem AS DiemLuuHienTai,
    hhv.TenHang AS HangHienTai,
    COUNT(hd.MaHD) AS SoHoaDon12Thang,
    COALESCE(SUM(tt.SoTien), 0) AS TongChiTieu12Thang,
    FLOOR(COALESCE(SUM(tt.SoTien), 0) / 100000) AS DiemTinhLai
FROM HoiVien hv
JOIN HangHoiVien hhv ON hhv.MaHang = hv.MaHangHienTai
LEFT JOIN HoaDon hd  ON hd.MaHV = hv.MaHV
                    AND hd.TrangThai = 'Đã thanh toán'
                    AND hd.NgayLap >= TIMESTAMP '2025-07-01 00:00:00'
                    AND hd.NgayLap <  TIMESTAMP '2026-07-01 00:00:00'
LEFT JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
                      AND tt.TrangThai = 'Thành Công'
WHERE hv.MaHV = 'HV00019'
GROUP BY hv.MaHV, hv.TenHV, hv.TongDiem, hhv.TenHang;


-- =============================================================================
-- KỊCH BẢN 5 (OLAP - Báo cáo nặng | Vấn đề 3: Bùng nổ Log & Tỷ lệ lấp đầy phòng tập)
-- Chức năng: F-056, F-057 - Thống kê lượt check-in & tỷ lệ lấp đầy phòng tập theo khung giờ/chi nhánh
-- Bảng truy cập: CheckIn (500k), ChiNhanh (12), PhongTap (72)
-- Điểm nghẽn gốc: Quét toàn bộ 500k dòng CheckIn, gom nhóm theo chi nhánh & giờ
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
WITH suc_chua_cn AS (
    SELECT MaCN, SUM(SucChua) AS TongSucChua
    FROM PhongTap
    GROUP BY MaCN
)
SELECT
    cn.MaCN,
    cn.TenCN,
    EXTRACT(HOUR FROM ci.ThoiGianVao)::INT AS KhungGio,
    COUNT(ci.MaCheckIn) AS TongLuotCheckIn,
    COUNT(DISTINCT ci.ThoiGianVao::DATE) AS SoNgayCoDuLieu,
    ROUND(
        COUNT(ci.MaCheckIn)::NUMERIC
        / NULLIF(COUNT(DISTINCT ci.ThoiGianVao::DATE) * sc.TongSucChua, 0) * 100,
        2
    ) AS TyLeLapDayTrungBinhPct
FROM CheckIn ci
JOIN ChiNhanh cn    ON cn.MaCN = ci.MaCN
JOIN suc_chua_cn sc ON sc.MaCN = ci.MaCN
WHERE ci.ThoiGianVao >= TIMESTAMP '2026-01-01 00:00:00'
  AND ci.ThoiGianVao <  TIMESTAMP '2026-07-01 00:00:00'
GROUP BY cn.MaCN, cn.TenCN, EXTRACT(HOUR FROM ci.ThoiGianVao), sc.TongSucChua
ORDER BY cn.MaCN, KhungGio;


-- =============================================================================
-- KỊCH BẢN 6 (OLAP - Báo cáo nặng | Vấn đề 3: Báo cáo doanh thu chậm)
-- Chức năng: F-054 - Thống kê doanh thu theo tháng & so sánh giữa 12 chi nhánh
-- Bảng truy cập: HoaDon (100k), ThanhToan (95k), ChiNhanh (12)
-- Điểm nghẽn gốc: Hash Join / Seq Scan 100k HoaDon + 95k ThanhToan + Sort/Aggregate
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    cn.MaCN,
    cn.TenCN,
    DATE_TRUNC('month', tt.ThoiGian)::DATE AS Thang,
    COUNT(hd.MaHD) AS SoHoaDonThanhCong,
    SUM(hd.TongHoaDonGoc) AS TongDoanhThuGoc,
    SUM(hd.TongHoaDonGoc - hd.TongHoaDonKhuyenMai) AS TongGiamGia,
    SUM(tt.SoTien) AS DoanhThuThucThu
FROM HoaDon hd
JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
JOIN ChiNhanh cn  ON cn.MaCN = hd.MaCN
WHERE tt.TrangThai = 'Thành Công'
  AND tt.ThoiGian >= TIMESTAMP '2025-07-01 00:00:00'
  AND tt.ThoiGian <  TIMESTAMP '2026-07-01 00:00:00'
GROUP BY cn.MaCN, cn.TenCN, DATE_TRUNC('month', tt.ThoiGian)
ORDER BY Thang DESC, DoanhThuThucThu DESC;


-- =============================================================================
-- KỊCH BẢN 7 (OLAP - Báo cáo Kinh doanh | QT10)
-- Chức năng: F-055 - Top gói dịch vụ & sản phẩm bán chạy mang lại doanh thu cao nhất 6 tháng gần nhất
-- Bảng truy cập: ChiTietHoaDon (~242k), HoaDon (100k), ThanhToan (95k), SanPhamDichVu (64), DanhMuc (8)
-- Điểm nghẽn gốc: Join đa bảng trên ~242k dòng ChiTietHoaDon không có Secondary Index trên FK
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    dm.TenDanhMuc,
    sp.MaSPDV,
    sp.TenSPDV,
    sp.Loai,
    SUM(ct.SoLuong) AS TongSoLuongBan,
    SUM(ct.SoLuong * ct.DonGia) AS TongDoanhThuGoc,
    COUNT(DISTINCT hd.MaHD) AS SoHoaDonChuaMatHang
FROM ChiTietHoaDon ct
JOIN HoaDon hd         ON hd.MaHD = ct.MaHD
JOIN ThanhToan tt      ON tt.MaHD = hd.MaHD
JOIN SanPhamDichVu sp  ON sp.MaSPDV = ct.MaSPDV
JOIN DanhMuc dm        ON dm.MaDanhMuc = sp.MaDanhMuc
WHERE tt.TrangThai = 'Thành Công'
  AND tt.ThoiGian >= TIMESTAMP '2026-01-01 00:00:00'
  AND tt.ThoiGian <  TIMESTAMP '2026-07-01 00:00:00'
GROUP BY dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai
ORDER BY TongDoanhThuGoc DESC
LIMIT 15;


-- =============================================================================
-- KỊCH BẢN 8 (OLAP / Đối soát | Vấn đề 5: Lịch sử điều chuyển nhân sự & Hoa hồng PT)
-- Chức năng: F-052, F-053, F-062 - Tính hoa hồng PT theo đúng chi nhánh công tác tại ngày tập
--            kèm điểm đánh giá trung bình từ hội viên
-- Bảng truy cập: LichHen (~96.5k), PhanCong (376), NhanVien (279), ChiNhanh (12), DanhGiaHLV (~53.6k)
-- Điểm nghẽn gốc: Join không bằng (range join NgayTap BETWEEN NgayBatDau AND NgayKetThuc) + ~53.6k DanhGiaHLV
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    nv.MaNV AS MaHLV,
    nv.TenNV AS TenHLV,
    cn.MaCN,
    cn.TenCN,
    COUNT(lh.MaLichHen) AS SoBuoiPTHoanThanh,
    nv.MucHoaHongBuoi,
    COUNT(lh.MaLichHen) * COALESCE(nv.MucHoaHongBuoi, 0) AS TongHoaHongDuKien,
    ROUND(AVG(dg.DiemDanhGia), 2) AS DiemDanhGiaTB,
    COUNT(dg.MaDanhGia) AS SoLuotDanhGia
FROM LichHen lh
JOIN NhanVien nv ON nv.MaNV = lh.MaPT
JOIN PhanCong pc ON pc.MaNV = lh.MaPT
                AND pc.MaCN = lh.MaCN
                AND lh.NgayTap >= pc.NgayBatDau
                AND (pc.NgayKetThuc IS NULL OR lh.NgayTap <= pc.NgayKetThuc)
JOIN ChiNhanh cn ON cn.MaCN = pc.MaCN
LEFT JOIN DanhGiaHLV dg ON dg.MaLichHen = lh.MaLichHen
WHERE lh.TrangThai = 'Đã hoàn thành'
  AND lh.NgayTap >= DATE '2026-01-01'
  AND lh.NgayTap <= DATE '2026-06-30'
GROUP BY nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, nv.MucHoaHongBuoi
ORDER BY TongHoaHongDuKien DESC
LIMIT 30;


-- =============================================================================
-- KỊCH BẢN 9 (OLAP - Chăm sóc khách hàng / Churn | QT10)
-- Chức năng: F-059 - Thống kê hội viên sắp hết hạn gói (trong 14 ngày tới)
--            hoặc lâu chưa quay lại tập (> 30 ngày kể từ lần check-in gần nhất)
-- Bảng truy cập: HoiVien (40k), GoiDaMua (~75k), CheckIn (500k)
-- Điểm nghẽn gốc: Tính MAX(ThoiGianVao) trên 500k dòng CheckIn + join ~75k GoiDaMua
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
WITH last_checkin AS (
    SELECT MaHV, MAX(ThoiGianVao) AS LanCheckInCuoi
    FROM CheckIn
    GROUP BY MaHV
)
SELECT
    hv.MaHV,
    hv.TenHV,
    hv.SoDienThoai,
    gdm.MaGoiDaMua,
    gdm.NgayHetHan,
    lc.LanCheckInCuoi,
    CASE
        WHEN gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
             AND (lc.LanCheckInCuoi IS NULL OR lc.LanCheckInCuoi < TIMESTAMP '2026-05-31 00:00:00')
            THEN 'Sắp hết hạn & Lâu chưa tập'
        WHEN gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
            THEN 'Sắp hết hạn gói'
        ELSE 'Lâu chưa quay lại (>30 ngày)'
    END AS PhanLoaiCanhBao
FROM HoiVien hv
JOIN GoiDaMua gdm    ON gdm.MaHV = hv.MaHV
LEFT JOIN last_checkin lc ON lc.MaHV = hv.MaHV
WHERE gdm.TrangThai = 'Đang dùng'
  AND (
      gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
      OR lc.LanCheckInCuoi IS NULL
      OR lc.LanCheckInCuoi < TIMESTAMP '2026-05-31 00:00:00'
  )
ORDER BY gdm.NgayHetHan ASC NULLS LAST
LIMIT 100;


-- =============================================================================
-- KỊCH BẢN 10 (OLAP - Vận hành Lớp học | QT05, QT10)
-- Chức năng: F-058 - Công suất đăng ký & tỷ lệ tham gia thực tế các lớp Yoga/GroupX
--            có hoạt động trong 6 tháng đầu năm 2026 (Khóa 3 & Khóa 4 = 192 lớp)
-- Bảng truy cập: LopHoc (384), PhongTap (72), ChiNhanh (12), XepLichBuoiHoc (~15k),
--                ChiTietSuDungDichVu (~572k)
-- Điểm nghẽn gốc: Quét ~572k dòng ChiTietSuDungDichVu để lọc kết MaBuoiHoc
-- =============================================================================
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    cn.MaCN,
    cn.TenCN,
    lh.MaLopHoc,
    lh.TenLop,
    lh.SoLuongToiDa,
    lh.SoLuongDaDangKy,
    ROUND(lh.SoLuongDaDangKy::NUMERIC / NULLIF(lh.SoLuongToiDa, 0) * 100, 2) AS TyLeLapDayDangKyPct,
    COUNT(DISTINCT bh.MaBuoiHoc) FILTER (WHERE bh.TrangThai = 'Đã dạy') AS SoBuoiDaDay,
    COUNT(sd.MaSuDung) AS TongLuotThamGiaThucTe
FROM LopHoc lh
JOIN PhongTap pt        ON pt.MaPhong = lh.MaPhong
JOIN ChiNhanh cn        ON cn.MaCN = pt.MaCN
LEFT JOIN XepLichBuoiHoc bh ON bh.MaLopHoc = lh.MaLopHoc
LEFT JOIN ChiTietSuDungDichVu sd ON sd.MaBuoiHoc = bh.MaBuoiHoc
WHERE lh.NgayKetThuc >= DATE '2026-01-01'
GROUP BY cn.MaCN, cn.TenCN, lh.MaLopHoc, lh.TenLop, lh.SoLuongToiDa, lh.SoLuongDaDangKy
ORDER BY TyLeLapDayDangKyPct DESC, TongLuotThamGiaThucTe DESC
LIMIT 30;
