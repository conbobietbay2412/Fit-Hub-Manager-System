-- SQL đo T4 của nhóm, sau T3. Tham số và ngữ nghĩa tương ứng T1.
-- Làm mới các MV trước khi đo trên dữ liệu đã thay đổi.

-- KB1: Xác thực gói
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

-- KB2: Tra cứu lịch sử theo FK ghép và partition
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
                             AND sd.ThoiGianVao = ci.ThoiGianVao
JOIN GoiDaMua gdm             ON gdm.MaGoiDaMua = sd.MaGoiDaMua
JOIN SanPhamDichVu sp         ON sp.MaSPDV = gdm.MaDV
WHERE ci.MaHV = 'HV00157'
  AND ci.ThoiGianVao >= TIMESTAMP '2026-04-01 00:00:00'
  AND ci.ThoiGianVao <  TIMESTAMP '2026-07-01 00:00:00'
ORDER BY ci.ThoiGianVao DESC;

-- KB3: Kiểm tra lịch bằng hai chỉ mục partial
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

-- KB4: Tổng chi tiêu theo chỉ mục covering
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

-- KB5: Lượt vào theo ngày, giờ, chi nhánh
EXPLAIN (ANALYZE, BUFFERS)
SELECT cn.MaCN, cn.TenCN, m.KhungGio,
       SUM(m.SoLuot) AS TongLuotCheckIn,
       COUNT(*)      AS SoNgayCoDuLieu,
       ROUND(SUM(m.SoLuot)::NUMERIC / NULLIF(COUNT(*) * sc.TongSucChua, 0) * 100, 2) AS TyLeLapDayTrungBinhPct
FROM mv_kb5_checkin_gio_cn m
JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
JOIN (SELECT MaCN, SUM(SucChua) AS TongSucChua FROM PhongTap GROUP BY MaCN) sc ON sc.MaCN = m.MaCN
WHERE m.Ngay >= DATE '2026-01-01' AND m.Ngay < DATE '2026-07-01'
GROUP BY cn.MaCN, cn.TenCN, m.KhungGio, sc.TongSucChua
ORDER BY cn.MaCN, m.KhungGio;

-- KB6: Doanh thu theo MV
EXPLAIN (ANALYZE, BUFFERS)
SELECT cn.MaCN, cn.TenCN, DATE_TRUNC('month', m.Ngay)::DATE AS Thang,
       SUM(m.SoHoaDon) AS SoHoaDonThanhCong, SUM(m.TongGoc) AS TongDoanhThuGoc,
       SUM(m.TongGiamGia) AS TongGiamGia, SUM(m.DoanhThuThucThu) AS DoanhThuThucThu
FROM mv_kb6_doanhthu_ngay_cn m JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
WHERE m.Ngay >= DATE '2025-07-01' AND m.Ngay < DATE '2026-07-01'
GROUP BY cn.MaCN, cn.TenCN, DATE_TRUNC('month', m.Ngay)
ORDER BY Thang DESC, DoanhThuThucThu DESC;

-- KB7: Top mặt hàng theo MV
EXPLAIN (ANALYZE, BUFFERS)
SELECT dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai,
       SUM(m.TongSoLuong) AS TongSoLuongBan, SUM(m.TongDoanhThuGoc) AS TongDoanhThuGoc,
       SUM(m.SoHoaDon) AS SoHoaDonChuaMatHang
FROM mv_kb7_banhang_ngay_cn_spdv m
JOIN SanPhamDichVu sp ON sp.MaSPDV = m.MaSPDV
JOIN DanhMuc dm ON dm.MaDanhMuc = sp.MaDanhMuc
WHERE m.Ngay >= DATE '2026-01-01' AND m.Ngay < DATE '2026-07-01'
GROUP BY dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai
ORDER BY TongDoanhThuGoc DESC
LIMIT 15;

-- KB8: Hoa hồng dự kiến theo MV
EXPLAIN (ANALYZE, BUFFERS)
SELECT nv.MaNV AS MaHLV, nv.TenNV AS TenHLV, cn.MaCN, cn.TenCN,
       SUM(m.SoBuoiHoanThanh) AS SoBuoiPTHoanThanh, nv.MucHoaHongBuoi,
       SUM(m.SoBuoiHoanThanh) * COALESCE(nv.MucHoaHongBuoi, 0) AS TongHoaHongDuKien,
       ROUND(SUM(m.TongDiemDanhGia)::NUMERIC / NULLIF(SUM(m.SoLuotDanhGia), 0), 2) AS DiemDanhGiaTB,
       SUM(m.SoLuotDanhGia) AS SoLuotDanhGia
FROM mv_kb8_hoahong_thang_cn_pt m
JOIN NhanVien nv ON nv.MaNV = m.MaPT
JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
WHERE m.Thang >= DATE '2026-01-01' AND m.Thang <= DATE '2026-06-01'
GROUP BY nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, nv.MucHoaHongBuoi
ORDER BY TongHoaHongDuKien DESC
LIMIT 30;

-- KB9: Cảnh báo gói theo mốc check-in lưu sẵn và thứ tự ngày hết hạn
EXPLAIN (ANALYZE, BUFFERS)
SELECT hv.MaHV, hv.TenHV, hv.SoDienThoai, gdm.MaGoiDaMua, gdm.NgayHetHan, hv.LanCheckInCuoi,
       CASE WHEN gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
                 AND (hv.LanCheckInCuoi IS NULL OR hv.LanCheckInCuoi < TIMESTAMP '2026-05-31 00:00:00')
                 THEN 'Sắp hết hạn & Lâu chưa tập'
            WHEN gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14' THEN 'Sắp hết hạn gói'
            ELSE 'Lâu chưa quay lại (>30 ngày)' END AS PhanLoaiCanhBao
FROM HoiVien hv
JOIN GoiDaMua gdm ON gdm.MaHV = hv.MaHV
WHERE gdm.TrangThai = 'Đang dùng'
  AND (gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
       OR hv.LanCheckInCuoi IS NULL OR hv.LanCheckInCuoi < TIMESTAMP '2026-05-31 00:00:00')
ORDER BY gdm.NgayHetHan ASC NULLS LAST
LIMIT 100;

-- KB10: Gom nhóm lượt tham gia theo mã buổi trước khi nối
EXPLAIN (ANALYZE, BUFFERS)
WITH tham_gia AS (
    SELECT MaBuoiHoc, COUNT(*) AS Luot
    FROM ChiTietSuDungDichVu
    WHERE MaBuoiHoc IS NOT NULL
    GROUP BY MaBuoiHoc
)
SELECT
    cn.MaCN,
    cn.TenCN,
    lh.MaLopHoc,
    lh.TenLop,
    lh.SoLuongToiDa,
    lh.SoLuongDaDangKy,
    ROUND(lh.SoLuongDaDangKy::NUMERIC / NULLIF(lh.SoLuongToiDa, 0) * 100, 2) AS TyLeLapDayDangKyPct,
    COUNT(DISTINCT bh.MaBuoiHoc) FILTER (WHERE bh.TrangThai = 'Đã dạy') AS SoBuoiDaDay,
    COALESCE(SUM(s.Luot), 0)::bigint AS TongLuotThamGiaThucTe
FROM LopHoc lh
JOIN PhongTap pt        ON pt.MaPhong = lh.MaPhong
JOIN ChiNhanh cn        ON cn.MaCN = pt.MaCN
LEFT JOIN XepLichBuoiHoc bh ON bh.MaLopHoc = lh.MaLopHoc
LEFT JOIN tham_gia s ON s.MaBuoiHoc = bh.MaBuoiHoc
WHERE lh.NgayKetThuc >= DATE '2026-01-01'
GROUP BY cn.MaCN, cn.TenCN, lh.MaLopHoc, lh.TenLop, lh.SoLuongToiDa, lh.SoLuongDaDangKy
ORDER BY TyLeLapDayDangKyPct DESC, TongLuotThamGiaThucTe DESC
LIMIT 30;

