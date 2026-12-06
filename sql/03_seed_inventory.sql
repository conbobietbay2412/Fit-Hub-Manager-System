-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 03_seed_inventory.sql
-- Mô tả: Sinh dữ liệu phân hệ Kho & Điều chuyển (Level 2 - 5):
--        PhieuNhap (960), LoHang (2.400), TonKhoTheoLo,
--        PhieuDieuChuyen (600), ChiTietDieuChuyen (1.800), LoDangBan (480).
-- Đảm bảo:
--   - Mọi sản phẩm tại mọi chi nhánh đều có lô đầu kỳ trước 01/01/2025
--     và các lô nối tiếp phủ kín 01/2025 -> 06/2026 không đứt quãng HSD.
--   - Điều chuyển chỉ lấy lô đã nhập & còn hạn tại ngày điều chuyển, trừ tồn thật
--     (không dùng GREATEST(0, ...) che tồn âm).
--   - LoDangBan chọn theo FEFO trong các lô còn tồn > 0 và chưa hết hạn tại 30/06/2026
--     (sẽ được cập nhật lại lần nữa ở cuối file 04 sau khi trừ bán lẻ).
-- =============================================================================

SELECT setseed(0.303030);

-- 1. PhieuNhap (12 chi nhánh x 80 phiếu nhập = 960 phiếu)
--    - p = 1..8:  Nhập tồn đầu kỳ cuối tháng 12/2024 (2024-12-21 .. 2024-12-28)
--    - p = 9..80: Nhập bổ sung định kỳ mỗi tuần xuyên suốt 01/2025 .. 05/2026
WITH nv_kho AS (
    SELECT MaCN, MaNV,
           ROW_NUMBER() OVER (PARTITION BY MaCN ORDER BY MaNV) AS rn,
           COUNT(*) OVER (PARTITION BY MaCN) AS cnt
    FROM NhanVien
    WHERE MaVaiTro IN ('QLCN', 'NVBH') AND MaCN IS NOT NULL
)
INSERT INTO PhieuNhap (MaPhieu, MaCNNhap, MaNV, NgayNhap)
SELECT
    'PN' || LPAD(((cn - 1) * 80 + p)::TEXT, 5, '0'),
    'CN' || LPAD(cn::TEXT, 2, '0'),
    nv.MaNV,
    CASE
        WHEN p <= 8 THEN DATE '2024-12-20' + p
        ELSE DATE '2025-01-05' + ((p - 9) * 7 + (cn % 4))
    END
FROM generate_series(1, 12) AS cn
CROSS JOIN generate_series(1, 80) AS p
JOIN nv_kho nv
  ON nv.MaCN = 'CN' || LPAD(cn::TEXT, 2, '0')
 AND nv.rn = 1 + ((p - 1) % nv.cnt);

-- 2. LoHang (2.400 lô hàng = 12 CN x 40 sản phẩm x 5 đợt lô/SP/CN)
--    - Đợt 1 nhập tháng 12/2024 (sẵn sàng bán từ 01/01/2025; TPCN hết hạn ~12/2025)
--    - Đợt 2..5 rải đều 2025-2026, gối đầu HSD để không ngày nào đứt hàng hợp lệ
--    - Đợt 5 của SP01..SP05 có HSD quanh đầu 07/2026 (sắp hết hạn để test cảnh báo kho)
WITH pn_ranked AS (
    SELECT MaPhieu, MaCNNhap, NgayNhap,
           ROW_NUMBER() OVER (PARTITION BY MaCNNhap ORDER BY NgayNhap, MaPhieu) AS rn
    FROM PhieuNhap
)
INSERT INTO LoHang (MaLo, MaSP, MaPhieu, SoLuongNhap, NgaySanXuat, HanSuDung)
SELECT
    'LO_' || LPAD(cn::TEXT, 2, '0') || '_' || LPAD(sp::TEXT, 2, '0') || '_' || batch,
    'SP' || LPAD(sp::TEXT, 2, '0'),
    pn.MaPhieu,
    500 + batch * 70 + ((cn * 13 + sp * 7 + batch * 19) % 150), -- 570..999 đơn vị/lô (tăng dần theo quy mô hội viên 2025->2026)
    pn.NgayNhap - (15 + (sp % 30)),
    CASE
        WHEN sp <= 15 THEN -- Thực phẩm chức năng có HSD
            CASE
                WHEN batch = 1 THEN pn.NgayNhap + 350 -- Hết hạn ~12/2025 (đã quá hạn trước 30/06/2026)
                WHEN batch = 2 THEN pn.NgayNhap + 380 -- Đa số hết hạn đầu 2026
                WHEN batch = 3 THEN pn.NgayNhap + 430 -- Còn hạn qua 07/2026
                WHEN batch = 4 THEN pn.NgayNhap + 450 -- Còn hạn sang 2027
                WHEN batch = 5 AND sp <= 5 THEN DATE '2026-07-05' + (cn % 10) -- Sắp hết hạn trong 15 ngày tới
                ELSE pn.NgayNhap + 480
            END
        ELSE NULL -- Dụng cụ / Phụ kiện không có HSD
    END
FROM generate_series(1, 12) AS cn
CROSS JOIN generate_series(1, 40) AS sp
CROSS JOIN generate_series(1, 5) AS batch
JOIN pn_ranked pn
  ON pn.MaCNNhap = 'CN' || LPAD(cn::TEXT, 2, '0')
 AND pn.rn = CASE batch
        WHEN 1 THEN 1  + ((sp - 1) % 8)
        WHEN 2 THEN 9  + ((sp - 1) % 18)
        WHEN 3 THEN 27 + ((sp - 1) % 18)
        WHEN 4 THEN 45 + ((sp - 1) % 18)
        ELSE        63 + ((sp - 1) % 18)
     END;

-- 3. TonKhoTheoLo (Tồn kho ban đầu tại chi nhánh nhập từ LoHang)
INSERT INTO TonKhoTheoLo (MaCN, MaLo, SoLuongTon)
SELECT pn.MaCNNhap, lh.MaLo, lh.SoLuongNhap
FROM LoHang lh
JOIN PhieuNhap pn ON pn.MaPhieu = lh.MaPhieu;

-- 4. PhieuDieuChuyen (600 phiếu điều chuyển nội bộ giữa các chi nhánh khác nhau)
WITH nv_kho AS (
    SELECT MaCN, MaNV,
           ROW_NUMBER() OVER (PARTITION BY MaCN ORDER BY MaNV) AS rn,
           COUNT(*) OVER (PARTITION BY MaCN) AS cnt
    FROM NhanVien
    WHERE MaVaiTro IN ('QLCN', 'NVBH') AND MaCN IS NOT NULL
)
INSERT INTO PhieuDieuChuyen (MaPhieuDieuChuyen, MaCNXuat, MaCNNhan, MaNV, NgayDieuChuyen)
SELECT
    'DC' || LPAD(g::TEXT, 5, '0'),
    'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0'),
    'CN' || LPAD((1 + ((g + 3) % 12))::TEXT, 2, '0'), -- Luôn khác MaCNXuat
    nv.MaNV,
    DATE '2025-01-15' + ((g * 3) % 520)
FROM generate_series(1, 600) AS g
JOIN nv_kho nv
  ON nv.MaCN = 'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0')
 AND nv.rn = 1 + (g % nv.cnt);

-- 5. ChiTietDieuChuyen (3 lô phân biệt mỗi phiếu = 1.800 dòng)
--    Chỉ điều chuyển các lô ĐÃ NHẬP tại MaCNXuat trước/tại NgayDieuChuyen và CHƯA HẾT HẠN
WITH dc_valid_lo AS (
    SELECT
        dc.MaPhieuDieuChuyen,
        SUBSTRING(dc.MaPhieuDieuChuyen FROM 3)::INT AS dc_num,
        lh.MaLo,
        ROW_NUMBER() OVER (PARTITION BY dc.MaPhieuDieuChuyen ORDER BY lh.MaLo) AS rn,
        COUNT(*) OVER (PARTITION BY dc.MaPhieuDieuChuyen) AS cnt
    FROM PhieuDieuChuyen dc
    JOIN PhieuNhap pn ON pn.MaCNNhap = dc.MaCNXuat AND pn.NgayNhap <= dc.NgayDieuChuyen
    JOIN LoHang lh ON lh.MaPhieu = pn.MaPhieu
    WHERE lh.HanSuDung IS NULL OR lh.HanSuDung >= dc.NgayDieuChuyen
)
INSERT INTO ChiTietDieuChuyen (MaPhieuDieuChuyen, MaLo, SoLuong)
SELECT
    v.MaPhieuDieuChuyen,
    v.MaLo,
    5 + ((v.dc_num + k.slot) % 10) -- 5..14 đơn vị
FROM dc_valid_lo v
JOIN LATERAL (
    VALUES (1, 0), (2, 7), (3, 19)
) AS k(slot, offset_val)
  ON v.rn = 1 + (((v.dc_num * 3 + k.offset_val) % v.cnt));

-- Cập nhật TonKhoTheoLo phản ánh điều chuyển (trừ thật kho xuất — KHÔNG dùng GREATEST che tồn âm)
WITH xuat AS (
    SELECT dc.MaCNXuat AS MaCN, ct.MaLo, SUM(ct.SoLuong) AS tong_xuat
    FROM ChiTietDieuChuyen ct
    JOIN PhieuDieuChuyen dc ON dc.MaPhieuDieuChuyen = ct.MaPhieuDieuChuyen
    GROUP BY dc.MaCNXuat, ct.MaLo
)
UPDATE TonKhoTheoLo tk
SET SoLuongTon = tk.SoLuongTon - x.tong_xuat
FROM xuat x
WHERE tk.MaCN = x.MaCN AND tk.MaLo = x.MaLo;

WITH nhap_dc AS (
    SELECT dc.MaCNNhan AS MaCN, ct.MaLo, SUM(ct.SoLuong) AS tong_nhan
    FROM ChiTietDieuChuyen ct
    JOIN PhieuDieuChuyen dc ON dc.MaPhieuDieuChuyen = ct.MaPhieuDieuChuyen
    GROUP BY dc.MaCNNhan, ct.MaLo
)
INSERT INTO TonKhoTheoLo (MaCN, MaLo, SoLuongTon)
SELECT MaCN, MaLo, tong_nhan FROM nhap_dc
ON CONFLICT (MaCN, MaLo) DO UPDATE
SET SoLuongTon = TonKhoTheoLo.SoLuongTon + EXCLUDED.SoLuongTon;

-- 6. LoDangBan khởi tạo theo FEFO (chỉ chọn lô còn tồn > 0 và chưa hết hạn tại mốc 30/06/2026)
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
