-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 04_seed_members_sales.sql
-- Mô tả: Sinh dữ liệu Hội viên, Khuyến mãi HV, Hóa đơn, Thanh toán, Gói đã mua,
--        trừ tồn kho bán lẻ và đồng bộ Điểm tích lũy / Lịch sử hạng:
--        - HoiVien: 40.000
--        - KhuyenMaiHoiVien: 80.000 (NgayNhan >= NgayDangKy)
--        - HoaDon: 100.000 (NgayLap >= NgayDangKy, phủ đủ đến 2026-06-30, MaKM đúng hạn & CN)
--        - ChiTietHoaDon: ~241.667 (phủ đủ 24/24 gói DV01..DV24 & 40/40 SP01..SP40)
--        - TonKhoTheoLo & LoDangBan: Trừ tồn kho hóa đơn đã thanh toán & làm mới FEFO
--        - ThanhToan: ~95.000
--        - GoiDaMua: ~72.000
--        - LichSuHang: ~70.000+
-- =============================================================================

SELECT setseed(0.404040);

-- 1. HoiVien (40.000 hội viên)
--    - 70% đăng ký trong năm 2024 (nền tảng khách hàng sẵn có từ đầu kỳ 2025)
--    - 30% đăng ký mới xuyên suốt 01/2025 .. đầu 06/2026
INSERT INTO HoiVien (
    MaHV, TenHV, TongDiem, MaHangHienTai, Email, SoDienThoai, CCCD, GioiTinh, NgaySinh, NgayDangKy
)
SELECT
    'HV' || LPAD(g::TEXT, 5, '0'),
    (ARRAY['Nguyễn','Trần','Lê','Phạm','Hoàng','Huỳnh','Phan','Vũ','Võ','Đặng','Bùi','Đỗ'])[1 + (g % 12)] || ' ' ||
    (ARRAY['Văn','Thị','Minh','Gia','Thanh','Quốc','Ngọc','Hoài','Đức','Thùy'])[1 + ((g * 3) % 10)] || ' ' ||
    (ARRAY['Anh','Bình','Châu','Dũng','Hải','Hương','Khoa','Lan','Long','Mai','Nam','Nga','Phong','Quân','Thảo','Trang','Tuấn','Vy'])[1 + ((g * 7) % 18)],
    0,
    'H01',
    'hv' || LPAD(g::TEXT, 5, '0') || '@fitlife.vn',
    '09' || LPAD((10000000 + g)::TEXT, 8, '0'),
    '0790' || LPAD((10000000 + g)::TEXT, 8, '0'),
    CASE WHEN g % 2 = 0 THEN 'Nam' ELSE 'Nữ' END,
    DATE '1975-01-01' + ((g * 17) % 11500),
    CASE
        WHEN (g % 10) < 7 THEN DATE '2024-01-01' + ((g * 13) % 365)
        ELSE DATE '2025-01-01' + ((g * 13) % 520) -- Tối đa 2026-06-04
    END
FROM generate_series(1, 40000) AS g;

-- 2. KhuyenMaiHoiVien (80.000 dòng = mỗi HV lưu 2 mã KM phân biệt, NgayNhan >= NgayDangKy)
INSERT INTO KhuyenMaiHoiVien (MaKM, MaHV, NgayNhan, TrangThai)
SELECT
    'KM' || LPAD(
        CASE WHEN k = 1 THEN 1 + (g % 30) ELSE 1 + ((g + 11) % 30) END::TEXT,
        2, '0'
    ),
    hv.MaHV,
    GREATEST(DATE '2025-01-01', hv.NgayDangKy)
        + ((g * 3 + k * 7) % ((DATE '2026-06-30' - GREATEST(DATE '2025-01-01', hv.NgayDangKy)) + 1)),
    (ARRAY['ChuaSuDung', 'DaSuDung', 'QuaHan'])[1 + ((g + k) % 3)]
FROM generate_series(1, 40000) AS g
JOIN HoiVien hv ON hv.MaHV = 'HV' || LPAD(g::TEXT, 5, '0')
CROSS JOIN generate_series(1, 2) AS k;

-- 3. HoaDon (100.000 hóa đơn trải dài từ 01/01/2025 đến đúng 30/06/2026, luôn >= HoiVien.NgayDangKy)
--    - 90% Đã thanh toán, 5% Chờ thanh toán, 5% Đã hủy
--    - 20% Online (MaNV = NULL), 80% Tại quầy (MaNV thuộc NVBH/LETAN đúng chi nhánh)
--    - Khuyến mãi gán đúng chi nhánh VÀ đúng khoảng ngày hiệu lực (NgayBatDau .. NgayKetThuc)
WITH nv_ban AS (
    SELECT MaCN, MaNV,
           ROW_NUMBER() OVER (PARTITION BY MaCN ORDER BY MaNV) AS rn,
           COUNT(*) OVER (PARTITION BY MaCN) AS cnt
    FROM NhanVien
    WHERE MaVaiTro IN ('NVBH', 'LETAN') AND MaCN IS NOT NULL
),
km_cn AS (
    SELECT
        cn.MaCN,
        km.MaKM,
        SUBSTRING(km.MaKM FROM 3)::INT AS km_num,
        km.NgayBatDau,
        km.NgayKetThuc
    FROM ChiNhanh cn
    JOIN KhuyenMai km
      ON NOT EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh x WHERE x.MaKM = km.MaKM)
      OR EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh x WHERE x.MaKM = km.MaKM AND x.MaCN = cn.MaCN)
),
hd_base AS (
    SELECT
        g,
        (g - 1) / 12 AS cn_seq,
        (g - 1) % 12 AS cn_idx,
        'HD' || LPAD(g::TEXT, 6, '0') AS mahd,
        hv.MaHV AS mahv,
        'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0') AS macn,
        GREATEST(DATE '2025-01-01', hv.NgayDangKy)
            + (((g * 37) % ((DATE '2026-06-30' - GREATEST(DATE '2025-01-01', hv.NgayDangKy)) + 1))) AS hd_date
    FROM generate_series(1, 100000) AS g
    JOIN HoiVien hv ON hv.MaHV = 'HV' || LPAD((1 + ((g * 19) % 40000))::TEXT, 5, '0')
),
hd_km AS (
    SELECT DISTINCT ON (b.g)
        b.g,
        kc.MaKM
    FROM hd_base b
    JOIN km_cn kc
      ON ((b.cn_seq + b.cn_idx) % 4) = 0
     AND kc.MaCN = b.macn
     AND b.hd_date BETWEEN kc.NgayBatDau AND kc.NgayKetThuc
    ORDER BY b.g, ((b.g + kc.km_num) % 5), kc.MaKM
)
INSERT INTO HoaDon (
    MaHD, MaHV, MaCN, MaNV, NgayLap, MaKM, TongHoaDonGoc, TongHoaDonKhuyenMai, TrangThai
)
SELECT
    b.mahd,
    b.mahv,
    b.macn,
    CASE WHEN ((b.cn_seq + b.cn_idx) % 5) = 0 THEN NULL ELSE nv.MaNV END,
    b.hd_date::TIMESTAMP + TIME '07:00:00' + ((b.g * 13) % 840) * INTERVAL '1 minute',
    hk.MaKM,
    0,
    0,
    CASE
        WHEN ((b.cn_seq * 3 + b.cn_idx) % 20) = 0 THEN 'Chờ thanh toán'
        WHEN ((b.cn_seq * 3 + b.cn_idx) % 20) = 1 THEN 'Đã hủy'
        ELSE 'Đã thanh toán'
    END
FROM hd_base b
JOIN nv_ban nv
  ON nv.MaCN = b.macn
 AND nv.rn = 1 + (b.cn_seq % nv.cnt)
LEFT JOIN hd_km hk ON hk.g = b.g;

-- 4. ChiTietHoaDon (~241.667 dòng: 75.000 dòng gói dịch vụ + 166.667 dòng sản phẩm vật lý)
-- 4a. 75.000 dòng Gói dịch vụ (MaLo = NULL)
--     Khử hoàn toàn tương quan với MaCN (12 chi nhánh): mỗi chi nhánh đều có đúng 6.250 HĐ dịch vụ
--     phân bổ đều cho cả 24 gói DV01..DV24 (55% Gym, 25% PT, 20% Lớp cố định)
WITH hd_svc AS (
    SELECT
        hd.MaHD,
        SUBSTRING(hd.MaHD FROM 3)::INT AS hd_num,
        (ROW_NUMBER() OVER (PARTITION BY hd.MaCN ORDER BY hd.MaHD) - 1) AS rn_cn
    FROM HoaDon hd
    WHERE ((
        ((SUBSTRING(hd.MaHD FROM 3)::INT - 1) / 12)
        + (((SUBSTRING(hd.MaHD FROM 3)::INT - 1) % 12) * 3)
    ) % 4) <> 3
)
INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia, MaLo)
SELECT
    s.MaHD,
    sp.MaSPDV,
    CASE WHEN (s.rn_cn % 15) = 0 THEN 2 ELSE 1 END, -- ~6.7% mua 2 gói cùng dòng để test BR-MH06
    sp.GiaNiemYet,
    NULL
FROM hd_svc s
JOIN SanPhamDichVu sp
  ON sp.MaSPDV = CASE
        WHEN (s.rn_cn % 20) < 11 THEN 'DV' || LPAD((1  + (((s.rn_cn / 20) + (s.rn_cn % 20)) % 8))::TEXT, 2, '0')
        WHEN (s.rn_cn % 20) < 16 THEN 'DV' || LPAD((9  + (((s.rn_cn / 20) + (s.rn_cn % 20)) % 8))::TEXT, 2, '0')
        ELSE                          'DV' || LPAD((17 + (((s.rn_cn / 20) + (s.rn_cn % 20)) % 8))::TEXT, 2, '0')
     END;

-- 4b. ~166.667 dòng Sản phẩm vật lý
--     Dùng chỉ số riêng theo từng chi nhánh ((hd_num - 1) / 12) để khử tương quan gcd(12, 40) = 4,
--     và gán lô theo khoảng hiệu lực không giao nhau [valid_from, valid_to] (nhập <= NgayLap & còn hạn)
WITH lo_intervals AS (
    SELECT
        pn.MaCNNhap AS MaCN,
        lh.MaSP,
        lh.MaLo,
        pn.NgayNhap AS valid_from,
        COALESCE(
            LEAD(pn.NgayNhap) OVER (PARTITION BY pn.MaCNNhap, lh.MaSP ORDER BY pn.NgayNhap, lh.MaLo) - 1,
            DATE '2099-12-31'
        ) AS valid_to
    FROM LoHang lh
    JOIN PhieuNhap pn ON pn.MaPhieu = lh.MaPhieu
),
hd_sp_candidates AS (
    SELECT
        hd.MaHD,
        hd.MaCN,
        hd.NgayLap::DATE AS ngay_hd,
        SUBSTRING(hd.MaHD FROM 3)::INT AS hd_num,
        k,
        'SP' || LPAD((
            1 + ((
                ((SUBSTRING(hd.MaHD FROM 3)::INT - 1) / 12) * 3
                + (SUBSTRING(hd.MaHD FROM 3)::INT % 12)
                + (k - 1) * 17
            ) % 40)
        )::TEXT, 2, '0') AS masp
    FROM HoaDon hd
    CROSS JOIN generate_series(1, 2) AS k
    WHERE k = 1 OR (SUBSTRING(hd.MaHD FROM 3)::INT % 3) <> 0
)
INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia, MaLo)
SELECT
    c.MaHD,
    c.masp,
    1 + ((c.hd_num + c.k) % 3),
    sp.GiaNiemYet,
    lo.MaLo
FROM hd_sp_candidates c
JOIN lo_intervals lo
  ON lo.MaCN = c.MaCN
 AND lo.MaSP = c.masp
 AND c.ngay_hd BETWEEN lo.valid_from AND lo.valid_to
JOIN SanPhamDichVu sp ON sp.MaSPDV = c.masp;

-- 4c. Trừ tồn kho thực tế (TonKhoTheoLo) đối với sản phẩm bán ra trên hóa đơn Đã thanh toán
--     (Không dùng GREATEST(0, ...) để CHECK (SoLuongTon >= 0) bảo vệ tuyệt đối)
WITH ban_le AS (
    SELECT hd.MaCN, ct.MaLo, SUM(ct.SoLuong) AS tong_ban
    FROM ChiTietHoaDon ct
    JOIN HoaDon hd ON hd.MaHD = ct.MaHD
    WHERE ct.MaLo IS NOT NULL
      AND hd.TrangThai = 'Đã thanh toán'
    GROUP BY hd.MaCN, ct.MaLo
)
UPDATE TonKhoTheoLo tk
SET SoLuongTon = tk.SoLuongTon - b.tong_ban
FROM ban_le b
WHERE tk.MaCN = b.MaCN AND tk.MaLo = b.MaLo;

-- 4d. Làm mới bảng LoDangBan tại mốc hiện tại 2026-06-30 sau khi đã trừ tồn bán lẻ
--     (Ưu tiên FEFO: lô còn tồn > 0 và chưa hết hạn tại 2026-06-30)
DELETE FROM LoDangBan;

WITH ranked_lo AS (
    SELECT
        tk.MaCN,
        lh.MaSP,
        tk.MaLo,
        ROW_NUMBER() OVER (
            PARTITION BY tk.MaCN, lh.MaSP
            ORDER BY lh.HanSuDung ASC NULLS LAST, lh.NgaySanXuat ASC, tk.MaLo ASC
        ) AS rn
    FROM TonKhoTheoLo tk
    JOIN LoHang lh ON lh.MaLo = tk.MaLo
    WHERE tk.SoLuongTon > 0
      AND (lh.HanSuDung IS NULL OR lh.HanSuDung >= DATE '2026-06-30')
)
INSERT INTO LoDangBan (MaCN, MaSP, MaLo)
SELECT MaCN, MaSP, MaLo
FROM ranked_lo
WHERE rn = 1;

-- 5. Cập nhật TongHoaDonGoc, kiểm tra GiaToiThieuApDung của KM & tính TongHoaDonKhuyenMai
WITH tong AS (
    SELECT
        hd.MaHD,
        SUM(ct.SoLuong * ct.DonGia) AS tong_goc,
        km.PhanTramGiam,
        km.GiamToiDa,
        km.GiaToiThieuApDung
    FROM HoaDon hd
    JOIN ChiTietHoaDon ct ON ct.MaHD = hd.MaHD
    LEFT JOIN KhuyenMai km ON km.MaKM = hd.MaKM
    GROUP BY hd.MaHD, km.PhanTramGiam, km.GiamToiDa, km.GiaToiThieuApDung
)
UPDATE HoaDon hd
SET MaKM = CASE
        WHEN hd.MaKM IS NOT NULL AND t.tong_goc < COALESCE(t.GiaToiThieuApDung, 0) THEN NULL
        ELSE hd.MaKM
    END,
    TongHoaDonGoc = t.tong_goc,
    TongHoaDonKhuyenMai = CASE
        WHEN t.PhanTramGiam IS NULL OR t.tong_goc < COALESCE(t.GiaToiThieuApDung, 0) THEN t.tong_goc
        ELSE GREATEST(
            0,
            t.tong_goc - LEAST(
                ROUND(t.tong_goc * t.PhanTramGiam, 0),
                COALESCE(t.GiamToiDa, t.tong_goc)
            )
        )
    END
FROM tong t
WHERE hd.MaHD = t.MaHD;

-- Đồng bộ KhuyenMai.SoLuong & SoLuongDaDung từ các hóa đơn đã thanh toán
WITH km_used AS (
    SELECT MaKM, COUNT(*) AS used_cnt
    FROM HoaDon
    WHERE MaKM IS NOT NULL AND TrangThai = 'Đã thanh toán'
    GROUP BY MaKM
)
UPDATE KhuyenMai km
SET SoLuong = CASE
        WHEN km.SoLuong IS NOT NULL AND km.SoLuong < u.used_cnt THEN u.used_cnt + 500
        ELSE km.SoLuong
    END,
    SoLuongDaDung = u.used_cnt
FROM km_used u
WHERE km.MaKM = u.MaKM;

-- 6. ThanhToan (95.000 giao dịch: 90.000 Thành Công + 5.000 Thất Bại; Chờ thanh toán chưa có bản ghi)
INSERT INTO ThanhToan (MaThanhToan, MaHD, SoTien, PhuongThuc, MaGiaoDich, ThoiGian, TrangThai)
SELECT
    'TT' || SUBSTRING(hd.MaHD FROM 3),
    hd.MaHD,
    hd.TongHoaDonKhuyenMai,
    (ARRAY['Tiền mặt', 'VNPAY', 'Thẻ', 'Chuyển khoản'])[1 + (SUBSTRING(hd.MaHD FROM 3)::INT % 4)],
    CASE
        WHEN (SUBSTRING(hd.MaHD FROM 3)::INT % 4) = 0 THEN NULL
        ELSE 'GD' || TO_CHAR(hd.NgayLap, 'YYYYMMDD') || SUBSTRING(hd.MaHD FROM 3)
    END,
    hd.NgayLap + INTERVAL '2 minutes',
    CASE WHEN hd.TrangThai = 'Đã thanh toán' THEN 'Thành Công' ELSE 'Thất Bại' END
FROM HoaDon hd
WHERE hd.TrangThai IN ('Đã thanh toán', 'Đã hủy');

-- 7. GoiDaMua (~72.000 quyền gói độc lập — sinh từ các dòng dịch vụ của hóa đơn Đã thanh toán)
--    Mỗi đơn vị SoLuong = k sinh k dòng GoiDaMua độc lập (BR-MH06)
INSERT INTO GoiDaMua (
    MaGoiDaMua, MaHD, MaDV, MaHV, NgayKichHoat, NgayHetHan, SoBuoiConLai, TrangThai
)
SELECT
    'GDM' || LPAD(ROW_NUMBER() OVER (ORDER BY cthd.MaHD, cthd.MaSPDV, u.unit_no)::TEXT, 6, '0'),
    cthd.MaHD,
    cthd.MaSPDV,
    hd.MaHV,
    CASE
        WHEN hd.NgayLap::DATE >= DATE '2026-06-20' AND u.unit_no > 1 THEN NULL
        ELSE hd.NgayLap::DATE + (u.unit_no - 1) * 5
    END AS ngay_kh,
    CASE
        WHEN hd.NgayLap::DATE >= DATE '2026-06-20' AND u.unit_no > 1 THEN NULL
        ELSE (hd.NgayLap::DATE + (u.unit_no - 1) * 5) +
             (CASE
                 WHEN dv.ThoiHan LIKE '1 %'  THEN 30
                 WHEN dv.ThoiHan LIKE '2 %'  THEN 60
                 WHEN dv.ThoiHan LIKE '3 %'  THEN 90
                 WHEN dv.ThoiHan LIKE '4 %'  THEN 120
                 WHEN dv.ThoiHan LIKE '6 %'  THEN 180
                 WHEN dv.ThoiHan LIKE '8 %'  THEN 240
                 WHEN dv.ThoiHan LIKE '9 %'  THEN 270
                 WHEN dv.ThoiHan LIKE '12 %' THEN 365
                 ELSE 730
              END)
    END AS ngay_hh,
    dv.SoBuoi,
    CASE
        WHEN hd.NgayLap::DATE >= DATE '2026-06-20' AND u.unit_no > 1 THEN 'Chưa kích hoạt'
        WHEN (hd.NgayLap::DATE + (u.unit_no - 1) * 5) +
             (CASE
                 WHEN dv.ThoiHan LIKE '1 %'  THEN 30
                 WHEN dv.ThoiHan LIKE '2 %'  THEN 60
                 WHEN dv.ThoiHan LIKE '3 %'  THEN 90
                 WHEN dv.ThoiHan LIKE '4 %'  THEN 120
                 WHEN dv.ThoiHan LIKE '6 %'  THEN 180
                 WHEN dv.ThoiHan LIKE '8 %'  THEN 240
                 WHEN dv.ThoiHan LIKE '9 %'  THEN 270
                 WHEN dv.ThoiHan LIKE '12 %' THEN 365
                 ELSE 730
              END) < DATE '2026-06-30' THEN 'Hết hạn'
        ELSE 'Đang dùng'
    END
FROM ChiTietHoaDon cthd
JOIN HoaDon hd ON hd.MaHD = cthd.MaHD
JOIN ThoiHanDichVu dv ON dv.MaDV = cthd.MaSPDV
CROSS JOIN LATERAL generate_series(1, cthd.SoLuong) AS u(unit_no)
WHERE hd.TrangThai = 'Đã thanh toán';

-- 8. Cập nhật HoiVien.TongDiem & MaHangHienTai từ ThanhToan Thành Công (1 điểm = 100.000 VNĐ)
WITH diem_hv AS (
    SELECT hd.MaHV, FLOOR(SUM(tt.SoTien) / 100000.0)::INT AS tong_diem
    FROM ThanhToan tt
    JOIN HoaDon hd ON hd.MaHD = tt.MaHD
    WHERE tt.TrangThai = 'Thành Công'
    GROUP BY hd.MaHV
)
UPDATE HoiVien hv
SET TongDiem = d.tong_diem,
    MaHangHienTai = CASE
        WHEN d.tong_diem >= 150 THEN 'H04'
        WHEN d.tong_diem >= 50  THEN 'H03'
        WHEN d.tong_diem >= 20  THEN 'H02'
        ELSE 'H01'
    END
FROM diem_hv d
WHERE hv.MaHV = d.MaHV;

-- 9. LichSuHang (Chỉ nâng, không hạ — mốc nâng hạng tăng tuần tự từ NgayDangKy đến <= 2026-06-30)
INSERT INTO LichSuHang (MaHV, MaHang, NgayDatHang)
SELECT
    hv.MaHV,
    h.MaHang,
    CASE h.MaHang
        WHEN 'H01' THEN hv.NgayDangKy
        WHEN 'H02' THEN hv.NgayDangKy + GREATEST(1, ((DATE '2026-06-30' - hv.NgayDangKy) * 1) / 4)
        WHEN 'H03' THEN hv.NgayDangKy + GREATEST(2, ((DATE '2026-06-30' - hv.NgayDangKy) * 2) / 4)
        ELSE            hv.NgayDangKy + GREATEST(3, ((DATE '2026-06-30' - hv.NgayDangKy) * 3) / 4)
    END
FROM HoiVien hv
JOIN HangHoiVien h ON h.DiemToiThieu <= hv.TongDiem;
