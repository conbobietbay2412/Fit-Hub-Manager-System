-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 07_verify_integrity.sql
-- Mô tả: Thống kê số dòng toàn bộ 35 bảng, kiểm tra 18 ràng buộc toàn vẹn nghiệp vụ
--        chéo (tất cả kỳ vọng error_count = 0) và kiểm tra phân phối dữ liệu.
-- =============================================================================

-- Tắt tạm parallel worker trong phiên kiểm tra gộp để tránh tràn /dev/shm (64MB mặc định của Docker)
SET max_parallel_workers_per_gather = 0;

-- 1. Thống kê số lượng bản ghi của toàn bộ 35 bảng
SELECT table_name, row_count
FROM (VALUES
    ('HangHoiVien',         (SELECT COUNT(*) FROM HangHoiVien)),
    ('ChiNhanh',            (SELECT COUNT(*) FROM ChiNhanh)),
    ('VaiTro',              (SELECT COUNT(*) FROM VaiTro)),
    ('DanhMuc',             (SELECT COUNT(*) FROM DanhMuc)),
    ('HoiVien',             (SELECT COUNT(*) FROM HoiVien)),
    ('PhongTap',            (SELECT COUNT(*) FROM PhongTap)),
    ('NhanVien',            (SELECT COUNT(*) FROM NhanVien)),
    ('SanPhamDichVu',       (SELECT COUNT(*) FROM SanPhamDichVu)),
    ('KhuyenMai',           (SELECT COUNT(*) FROM KhuyenMai)),
    ('LichSuHang',          (SELECT COUNT(*) FROM LichSuHang)),
    ('PhanCong',            (SELECT COUNT(*) FROM PhanCong)),
    ('BangHoaHong',         (SELECT COUNT(*) FROM BangHoaHong)),
    ('SanPham',             (SELECT COUNT(*) FROM SanPham)),
    ('ThoiHanDichVu',       (SELECT COUNT(*) FROM ThoiHanDichVu)),
    ('KhuyenMaiHoiVien',    (SELECT COUNT(*) FROM KhuyenMaiHoiVien)),
    ('KhuyenMaiChiNhanh',   (SELECT COUNT(*) FROM KhuyenMaiChiNhanh)),
    ('PhieuNhap',           (SELECT COUNT(*) FROM PhieuNhap)),
    ('PhieuDieuChuyen',     (SELECT COUNT(*) FROM PhieuDieuChuyen)),
    ('ChiTietDichVu',       (SELECT COUNT(*) FROM ChiTietDichVu)),
    ('LoHang',              (SELECT COUNT(*) FROM LoHang)),
    ('HoaDon',              (SELECT COUNT(*) FROM HoaDon)),
    ('LopHoc',              (SELECT COUNT(*) FROM LopHoc)),
    ('CheckIn',             (SELECT COUNT(*) FROM CheckIn)),
    ('TonKhoTheoLo',        (SELECT COUNT(*) FROM TonKhoTheoLo)),
    ('ChiTietDieuChuyen',   (SELECT COUNT(*) FROM ChiTietDieuChuyen)),
    ('ChiTietHoaDon',       (SELECT COUNT(*) FROM ChiTietHoaDon)),
    ('ThanhToan',           (SELECT COUNT(*) FROM ThanhToan)),
    ('LichLop',             (SELECT COUNT(*) FROM LichLop)),
    ('XepLichBuoiHoc',      (SELECT COUNT(*) FROM XepLichBuoiHoc)),
    ('LoDangBan',           (SELECT COUNT(*) FROM LoDangBan)),
    ('GoiDaMua',            (SELECT COUNT(*) FROM GoiDaMua)),
    ('LichHen',             (SELECT COUNT(*) FROM LichHen)),
    ('ChiTietLopHoc',       (SELECT COUNT(*) FROM ChiTietLopHoc)),
    ('ChiTietSuDungDichVu', (SELECT COUNT(*) FROM ChiTietSuDungDichVu)),
    ('DanhGiaHLV',          (SELECT COUNT(*) FROM DanhGiaHLV))
) AS t(table_name, row_count)
ORDER BY row_count DESC;

-- 2. Kiểm tra 18 ràng buộc toàn vẹn nghiệp vụ chéo (TẤT CẢ PHẢI TRẢ VỀ 0)
SELECT check_name, error_count
FROM (VALUES
    ('01. GoiDaMua.MaHV khác HoaDon.MaHV',
        (SELECT COUNT(*) FROM GoiDaMua g JOIN HoaDon h ON h.MaHD = g.MaHD WHERE g.MaHV <> h.MaHV)),

    ('02. GoiDaMua sinh từ HoaDon chưa thanh toán',
        (SELECT COUNT(*) FROM GoiDaMua g JOIN HoaDon h ON h.MaHD = g.MaHD WHERE h.TrangThai <> 'Đã thanh toán')),

    ('03. ChiTietHoaDon là dịch vụ nhưng có MaLo',
        (SELECT COUNT(*) FROM ChiTietHoaDon c JOIN SanPhamDichVu s ON s.MaSPDV = c.MaSPDV WHERE s.Loai = 'DichVu' AND c.MaLo IS NOT NULL)),

    ('04. ChiTietHoaDon sản phẩm sai MaSP, nhập sau hoặc hết hạn trước ngày lập HĐ',
        (SELECT COUNT(*)
         FROM ChiTietHoaDon c
         JOIN HoaDon h ON h.MaHD = c.MaHD
         JOIN LoHang l ON l.MaLo = c.MaLo
         JOIN PhieuNhap pn ON pn.MaPhieu = l.MaPhieu
         WHERE l.MaSP <> c.MaSPDV
            OR pn.NgayNhap > h.NgayLap::DATE
            OR (l.HanSuDung IS NOT NULL AND l.HanSuDung < h.NgayLap::DATE))),

    ('05. LoDangBan sai MaSP, hết tồn kho hoặc đã hết hạn tại 2026-06-30',
        (SELECT COUNT(*)
         FROM LoDangBan b
         JOIN LoHang l ON l.MaLo = b.MaLo
         JOIN TonKhoTheoLo tk ON tk.MaCN = b.MaCN AND tk.MaLo = b.MaLo
         WHERE b.MaSP <> l.MaSP
            OR tk.SoLuongTon <= 0
            OR (l.HanSuDung IS NOT NULL AND l.HanSuDung < DATE '2026-06-30'))),

    ('06. TonKhoTheoLo âm hoặc lệch cân bằng (Nhập - Xuất ĐC + Nhận ĐC - Bán đã thanh toán)',
        (WITH ledger AS (
            SELECT pn.MaCNNhap AS MaCN, lh.MaLo, lh.SoLuongNhap AS delta
            FROM LoHang lh JOIN PhieuNhap pn ON pn.MaPhieu = lh.MaPhieu
            UNION ALL
            SELECT dc.MaCNXuat, ct.MaLo, -ct.SoLuong
            FROM ChiTietDieuChuyen ct JOIN PhieuDieuChuyen dc ON dc.MaPhieuDieuChuyen = ct.MaPhieuDieuChuyen
            UNION ALL
            SELECT dc.MaCNNhan, ct.MaLo, ct.SoLuong
            FROM ChiTietDieuChuyen ct JOIN PhieuDieuChuyen dc ON dc.MaPhieuDieuChuyen = ct.MaPhieuDieuChuyen
            UNION ALL
            SELECT hd.MaCN, ct.MaLo, -ct.SoLuong
            FROM ChiTietHoaDon ct JOIN HoaDon hd ON hd.MaHD = ct.MaHD
            WHERE ct.MaLo IS NOT NULL AND hd.TrangThai = 'Đã thanh toán'
         ),
         expected_tk AS (
            SELECT MaCN, MaLo, SUM(delta) AS expected_ton
            FROM ledger
            GROUP BY MaCN, MaLo
         )
         SELECT COUNT(*)
         FROM expected_tk e
         FULL OUTER JOIN TonKhoTheoLo tk ON tk.MaCN = e.MaCN AND tk.MaLo = e.MaLo
         WHERE COALESCE(tk.SoLuongTon, -1) < 0
            OR COALESCE(tk.SoLuongTon, 0) <> COALESCE(e.expected_ton, 0))),

    ('07. HoaDon.NgayLap xảy ra trước HoiVien.NgayDangKy',
        (SELECT COUNT(*) FROM HoaDon hd JOIN HoiVien hv ON hv.MaHV = hd.MaHV WHERE hd.NgayLap::DATE < hv.NgayDangKy)),

    ('08. HoaDon áp dụng KhuyenMai sai chi nhánh, ngoài thời hạn hoặc chưa đủ giá tối thiểu',
        (SELECT COUNT(*)
         FROM HoaDon hd
         JOIN KhuyenMai km ON km.MaKM = hd.MaKM
         WHERE hd.NgayLap::DATE < km.NgayBatDau
            OR hd.NgayLap::DATE > km.NgayKetThuc
            OR hd.TongHoaDonGoc < COALESCE(km.GiaToiThieuApDung, 0)
            OR (EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh x WHERE x.MaKM = km.MaKM)
                AND NOT EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh x WHERE x.MaKM = km.MaKM AND x.MaCN = hd.MaCN)))),

    ('09. ThanhToan.SoTien khác HoaDon.TongHoaDonKhuyenMai',
        (SELECT COUNT(*) FROM ThanhToan tt JOIN HoaDon hd ON hd.MaHD = tt.MaHD WHERE tt.SoTien <> hd.TongHoaDonKhuyenMai)),

    ('10. LopHoc vượt sức chứa PhongTap hoặc lệch SoLuongDaDangKy',
        (SELECT COUNT(*)
         FROM LopHoc lh
         JOIN PhongTap pt ON pt.MaPhong = lh.MaPhong
         LEFT JOIN (
             SELECT MaLopHoc, COUNT(*) AS dk_cnt
             FROM ChiTietLopHoc
             WHERE TrangThai IN ('Đang học', 'Hoàn thành')
             GROUP BY MaLopHoc
         ) dk ON dk.MaLopHoc = lh.MaLopHoc
         WHERE lh.SoLuongToiDa > pt.SucChua
            OR lh.SoLuongDaDangKy > lh.SoLuongToiDa
            OR lh.SoLuongDaDangKy <> COALESCE(dk.dk_cnt, 0))),

    ('11. ChiTietLopHoc đăng ký trước ngày kích hoạt gói hoặc trước HoiVien.NgayDangKy',
        (SELECT COUNT(*)
         FROM ChiTietLopHoc ct
         JOIN GoiDaMua gdm ON gdm.MaGoiDaMua = ct.MaGoiDaMua
         JOIN HoiVien hv ON hv.MaHV = ct.MaHV
         WHERE ct.MaHV <> gdm.MaHV
            OR ct.NgayDangKy < hv.NgayDangKy
            OR (gdm.NgayKichHoat IS NOT NULL AND ct.NgayDangKy < gdm.NgayKichHoat))),

    ('12. LichHen sai chủ sở hữu hoặc NgayTap ngoài thời hạn GoiDaMua',
        (SELECT COUNT(*)
         FROM LichHen lh
         JOIN GoiDaMua g ON g.MaGoiDaMua = lh.MaGoiDaMua
         WHERE lh.MaHV <> g.MaHV
            OR g.NgayKichHoat IS NULL
            OR lh.NgayTap < g.NgayKichHoat
            OR lh.NgayTap > g.NgayHetHan)),

    ('13. LichHen trùng lịch PT hoặc trùng lịch Hội viên (Overbooking)',
        (SELECT (
            SELECT COUNT(*) FROM (
                SELECT MaPT, NgayTap, BatDau FROM LichHen GROUP BY MaPT, NgayTap, BatDau HAVING COUNT(*) > 1
            ) x
        ) + (
            SELECT COUNT(*) FROM (
                SELECT MaHV, NgayTap, BatDau FROM LichHen GROUP BY MaHV, NgayTap, BatDau HAVING COUNT(*) > 1
            ) y
        ))),

    ('14. LichHen.MaCN không khớp PhanCong của PT tại NgayTap',
        (SELECT COUNT(*) FROM LichHen lh
         WHERE NOT EXISTS (
             SELECT 1 FROM PhanCong pc
             WHERE pc.MaNV = lh.MaPT AND pc.MaCN = lh.MaCN
               AND lh.NgayTap >= pc.NgayBatDau
               AND (pc.NgayKetThuc IS NULL OR lh.NgayTap <= pc.NgayKetThuc)
         ))),

    ('15. CheckIn xảy ra trước HoiVien.NgayDangKy',
        (SELECT COUNT(*) FROM CheckIn ci JOIN HoiVien hv ON hv.MaHV = ci.MaHV WHERE ci.ThoiGianVao::DATE < hv.NgayDangKy)),

    ('16. ChiTietSuDungDichVu sai chủ sở hữu hoặc ngoài thời hạn GoiDaMua',
        (SELECT COUNT(*)
         FROM ChiTietSuDungDichVu sd
         JOIN CheckIn ci ON ci.MaCheckIn = sd.MaCheckIn
         JOIN GoiDaMua g ON g.MaGoiDaMua = sd.MaGoiDaMua
         WHERE ci.MaHV <> g.MaHV
            OR g.NgayKichHoat IS NULL
            OR ci.ThoiGianVao::DATE < g.NgayKichHoat
            OR ci.ThoiGianVao::DATE > g.NgayHetHan)),

    ('17. ChiTietSuDungDichVu lệch ngày hoặc chi nhánh với LichHen / XepLichBuoiHoc',
        (SELECT COUNT(*)
         FROM ChiTietSuDungDichVu sd
         JOIN CheckIn ci ON ci.MaCheckIn = sd.MaCheckIn
         LEFT JOIN LichHen lh ON lh.MaLichHen = sd.MaLichHenPT
         LEFT JOIN XepLichBuoiHoc bh ON bh.MaBuoiHoc = sd.MaBuoiHoc
         LEFT JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
         WHERE (sd.MaLichHenPT IS NOT NULL AND (ci.ThoiGianVao::DATE <> lh.NgayTap OR ci.MaCN <> lh.MaCN OR ci.MaHV <> lh.MaHV))
            OR (sd.MaBuoiHoc IS NOT NULL AND (ci.ThoiGianVao::DATE <> bh.NgayHoc OR ci.MaCN <> pt.MaCN)))),

    ('18. BangHoaHong lệch số buổi hoặc tổng hoa hồng so với nguồn thực tế',
        (WITH src AS (
            SELECT MaPT AS MaHLV, MaCN, EXTRACT(MONTH FROM NgayTap)::SMALLINT AS thang, EXTRACT(YEAR FROM NgayTap)::SMALLINT AS nam
            FROM LichHen WHERE TrangThai = 'Đã hoàn thành'
            UNION ALL
            SELECT bh.MaHLV, pt.MaCN, EXTRACT(MONTH FROM bh.NgayHoc)::SMALLINT, EXTRACT(YEAR FROM bh.NgayHoc)::SMALLINT
            FROM XepLichBuoiHoc bh JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong WHERE bh.TrangThai = 'Đã dạy'
         ),
         expected_hh AS (
            SELECT s.MaHLV, s.MaCN, s.thang, s.nam,
                   COUNT(*) AS so_buoi,
                   COUNT(*) * COALESCE(nv.MucHoaHongBuoi, 150000) AS tong_hh
            FROM src s JOIN NhanVien nv ON nv.MaNV = s.MaHLV
            GROUP BY s.MaHLV, s.MaCN, s.thang, s.nam, nv.MucHoaHongBuoi
         )
         SELECT COUNT(*)
         FROM expected_hh e
         FULL OUTER JOIN BangHoaHong b
           ON b.MaHLV = e.MaHLV AND b.MaCN = e.MaCN AND b.Thang = e.thang AND b.Nam = e.nam
         WHERE COALESCE(b.SoBuoiHoanThanh, -1) <> COALESCE(e.so_buoi, -2)
            OR COALESCE(b.TongHoaHong, -1) <> COALESCE(e.tong_hh, -2)))
) AS checks(check_name, error_count);

-- 3. Thống kê nhanh phân phối các chỉ số từng bị lỗi ở phiên bản cũ
SELECT metric, value
FROM (VALUES
    ('Số mặt hàng SanPhamDichVu có phát sinh bán (kỳ vọng = 64/64)',
        (SELECT COUNT(DISTINCT MaSPDV) FROM ChiTietHoaDon)),
    ('Tổng số lớp có học viên đăng ký toàn hệ thống (kỳ vọng = 384/384)',
        (SELECT COUNT(*) FROM LopHoc WHERE SoLuongDaDangKy > 0)),
    ('Số lớp Khóa 4 có học viên đăng ký (kỳ vọng = 96/96)',
        (SELECT COUNT(*) FROM LopHoc WHERE NgayBatDau >= DATE '2026-01-01' AND SoLuongDaDangKy > 0)),
    ('Số lịch hẹn PT trạng thái Đã hủy (kỳ vọng > 0)',
        (SELECT COUNT(*) FROM LichHen WHERE TrangThai = 'Đã hủy')),
    ('Số lịch hẹn PT trạng thái Không đến lớp (kỳ vọng > 0)',
        (SELECT COUNT(*) FROM LichHen WHERE TrangThai = 'Không đến lớp')),
    ('Số lượt CheckIn đang tập (ThoiGianRa IS NULL) ngày 2026-06-30 (kỳ vọng > 0)',
        (SELECT COUNT(*) FROM CheckIn WHERE ThoiGianRa IS NULL)),
    ('Số đánh giá lớp Yoga/GroupX trong năm 2025',
        (SELECT COUNT(*) FROM DanhGiaHLV WHERE MaBuoiHoc IS NOT NULL AND EXTRACT(YEAR FROM ThoiGianDanhGia) = 2025)),
    ('Số đánh giá lớp Yoga/GroupX trong 6 tháng đầu 2026 (kỳ vọng > 0)',
        (SELECT COUNT(*) FROM DanhGiaHLV WHERE MaBuoiHoc IS NOT NULL AND EXTRACT(YEAR FROM ThoiGianDanhGia) = 2026))
) AS m(metric, value);

RESET max_parallel_workers_per_gather;
