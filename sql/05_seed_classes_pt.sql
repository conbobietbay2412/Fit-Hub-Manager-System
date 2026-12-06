-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 05_seed_classes_pt.sql
-- Mô tả: Sinh dữ liệu phân hệ Lớp học Yoga/GroupX, Lịch hẹn PT 1:1,
--        Đánh giá HLV và Bảng tổng hợp hoa hồng:
--        - LopHoc: 384 (đủ học viên cho cả 8 gói DV17..DV24) | LichLop: 1.152
--        - XepLichBuoiHoc: ~15.000
--        - ChiTietLopHoc: ~8.000+ (NgayDangKy >= NgayKichHoat >= HoiVien.NgayDangKy)
--        - LichHen (PT 1:1): ~90.000 (>= 80.000, cố định PT theo gói, không dồn ngày cuối,
--          đủ 4 trạng thái Đã đặt / Đã hoàn thành / Đã hủy / Không đến lớp)
--        - DanhGiaHLV: ~50.000 (đánh giá lớp trải đều cả 2025 lẫn 2026)
--        - BangHoaHong: ~2.500 (tổng hợp chính xác từ LichHen & XepLichBuoiHoc)
-- =============================================================================

SELECT setseed(0.505050);

-- 1. LopHoc (12 CN x 8 gói lớp DV17..DV24 x 4 khóa trong 18 tháng = 384 lớp)
INSERT INTO LopHoc (
    MaLopHoc, TenLop, MaPhong, MaDV, SoLuongToiDa, SoLuongDaDangKy, NgayBatDau, NgayKetThuc
)
SELECT
    'LH_' || LPAD(cn::TEXT, 2, '0') || '_' || LPAD(dv_idx::TEXT, 2, '0') || '_K' || cohort,
    sp.TenSPDV || ' - CN' || LPAD(cn::TEXT, 2, '0') || ' K' || cohort,
    'P_CN' || LPAD(cn::TEXT, 2, '0') || '_' ||
        CASE
            WHEN dv_idx <= 4 THEN CASE WHEN dv_idx % 2 = 1 THEN 'YG1' ELSE 'YG2' END
            ELSE                  CASE WHEN dv_idx % 2 = 1 THEN 'GX1' ELSE 'GX2' END
        END,
    'DV' || LPAD((16 + dv_idx)::TEXT, 2, '0'),
    CASE WHEN dv_idx <= 4 THEN 20 ELSE 25 END, -- <= SucChua phòng (20..30)
    0,
    DATE '2025-01-06' + ((cohort - 1) * 155),
    DATE '2025-01-06' + ((cohort - 1) * 155) + 90
FROM generate_series(1, 12) AS cn
CROSS JOIN generate_series(1, 8) AS dv_idx
CROSS JOIN generate_series(1, 4) AS cohort
JOIN SanPhamDichVu sp ON sp.MaSPDV = 'DV' || LPAD((16 + dv_idx)::TEXT, 2, '0');

-- 2. LichLop (3 buổi/tuần mỗi lớp = 1.152 dòng quy luật chuẩn 1NF, khung giờ không trùng phòng)
INSERT INTO LichLop (MaLichLop, MaLopHoc, ThuTrongTuan, GioBatDau, GioKetThuc)
SELECT
    'LL_' || lh.MaLopHoc || '_T' || thu.thu,
    lh.MaLopHoc,
    thu.thu,
    CASE
        WHEN SUBSTRING(lh.MaDV FROM 3)::INT IN (17, 18, 21, 22) THEN TIME '07:00'
        ELSE TIME '18:00'
    END,
    CASE
        WHEN SUBSTRING(lh.MaDV FROM 3)::INT IN (17, 18, 21, 22) THEN TIME '08:00'
        ELSE TIME '19:00'
    END
FROM LopHoc lh
CROSS JOIN LATERAL (
    SELECT unnest(
        CASE WHEN SUBSTRING(lh.MaDV FROM 3)::INT % 2 = 1 THEN ARRAY[2, 4, 6] ELSE ARRAY[3, 5, 7] END
    ) AS thu
) AS thu;

-- 3. XepLichBuoiHoc (~15.000 buổi học thực tế sinh ra từ LopHoc + LichLop, 1 HLV/buổi đúng chuyên môn & CN)
WITH hlv_lop AS (
    SELECT MaCN, MaVaiTro, MaNV,
           ROW_NUMBER() OVER (PARTITION BY MaCN, MaVaiTro ORDER BY MaNV) AS rn,
           COUNT(*) OVER (PARTITION BY MaCN, MaVaiTro) AS cnt
    FROM NhanVien
    WHERE MaVaiTro IN ('YOGA', 'GROUPX') AND MaCN IS NOT NULL
),
buoi_raw AS (
    SELECT
        lh.MaLopHoc,
        lh.MaPhong,
        lh.MaDV,
        pt.MaCN,
        CASE WHEN pt.LoaiPhong = 'Yoga' THEN 'YOGA' ELSE 'GROUPX' END AS vai_tro_hlv,
        d::DATE AS ngay_hoc,
        ll.GioBatDau,
        ll.GioKetThuc,
        ROW_NUMBER() OVER (PARTITION BY lh.MaLopHoc ORDER BY d::DATE, ll.GioBatDau) AS stt_buoi
    FROM LopHoc lh
    JOIN PhongTap pt ON pt.MaPhong = lh.MaPhong
    JOIN LichLop ll ON ll.MaLopHoc = lh.MaLopHoc
    CROSS JOIN LATERAL generate_series(lh.NgayBatDau, lh.NgayKetThuc, INTERVAL '1 day') AS d
    WHERE (EXTRACT(ISODOW FROM d)::INT + 1) = ll.ThuTrongTuan
)
INSERT INTO XepLichBuoiHoc (
    MaBuoiHoc, MaLopHoc, MaPhong, MaCTDV, MaHLV, NgayHoc, GioBatDau, GioKetThuc, TrangThai
)
SELECT
    'BH' || LPAD(ROW_NUMBER() OVER (ORDER BY br.ngay_hoc, br.MaLopHoc)::TEXT, 6, '0'),
    br.MaLopHoc,
    br.MaPhong,
    br.MaDV || '_B' || LPAD((1 + ((br.stt_buoi - 1) % 10))::TEXT, 2, '0'),
    hlv.MaNV,
    br.ngay_hoc,
    br.GioBatDau,
    br.GioKetThuc,
    CASE
        WHEN br.ngay_hoc >= DATE '2026-06-30' THEN 'Chưa diễn ra'
        WHEN (br.stt_buoi % 25) = 0 THEN 'Hủy'
        WHEN (br.stt_buoi % 25) = 1 THEN 'Hoãn'
        ELSE 'Đã dạy'
    END
FROM buoi_raw br
JOIN hlv_lop hlv
  ON hlv.MaCN = br.MaCN
 AND hlv.MaVaiTro = br.vai_tro_hlv
 AND hlv.rn = 1 + ((br.stt_buoi - 1) % hlv.cnt);

-- 4. ChiTietLopHoc (~8.000+ đăng ký lớp bằng gói Lớp cố định đã kích hoạt)
--    Ghép đúng khóa học (cohort 1..4) tương ứng thời điểm kích hoạt gói để NgayDangKy hợp lệ
WITH gdm_lop AS (
    SELECT
        gdm.MaGoiDaMua,
        gdm.MaDV,
        gdm.MaHV,
        hd.MaCN,
        gdm.NgayKichHoat AS ngay_dk,
        CASE
            WHEN gdm.NgayKichHoat <= DATE '2025-03-25' THEN 1
            WHEN gdm.NgayKichHoat <= DATE '2025-08-25' THEN 2
            WHEN gdm.NgayKichHoat <= DATE '2026-01-31' THEN 3
            ELSE 4
        END AS target_cohort,
        ROW_NUMBER() OVER (PARTITION BY hd.MaCN, gdm.MaDV ORDER BY gdm.NgayKichHoat, gdm.MaGoiDaMua) AS rn_gdm
    FROM GoiDaMua gdm
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    JOIN HoaDon hd ON hd.MaHD = gdm.MaHD
    WHERE dv.HinhThucSuDung = 'Lớp cố định'
      AND gdm.NgayKichHoat IS NOT NULL
),
lop_ranked AS (
    SELECT
        lh.MaLopHoc,
        pt.MaCN,
        lh.MaDV,
        lh.SoLuongToiDa,
        lh.NgayBatDau,
        lh.NgayKetThuc,
        ROW_NUMBER() OVER (PARTITION BY pt.MaCN, lh.MaDV ORDER BY lh.NgayBatDau) AS cohort_no
    FROM LopHoc lh
    JOIN PhongTap pt ON pt.MaPhong = lh.MaPhong
),
dedup_hv_lop AS (
    SELECT
        l.MaLopHoc,
        g.MaGoiDaMua,
        g.MaHV,
        g.ngay_dk AS ngay_dang_ky,
        g.rn_gdm,
        l.NgayKetThuc,
        l.SoLuongToiDa,
        ROW_NUMBER() OVER (PARTITION BY l.MaLopHoc, g.MaHV ORDER BY g.MaGoiDaMua) AS rn_hv
    FROM gdm_lop g
    JOIN lop_ranked l
      ON l.MaCN = g.MaCN
     AND l.MaDV = g.MaDV
     AND l.cohort_no = g.target_cohort
),
matched_dk AS (
    SELECT
        MaLopHoc,
        MaGoiDaMua,
        MaHV,
        ngay_dang_ky,
        CASE
            WHEN NgayKetThuc < DATE '2026-06-30' AND (rn_gdm % 15) <> 0 THEN 'Hoàn thành'
            WHEN (rn_gdm % 15) = 0 THEN 'Đã hủy chỗ'
            ELSE 'Đang học'
        END AS trang_thai,
        ROW_NUMBER() OVER (PARTITION BY MaLopHoc ORDER BY ngay_dang_ky, MaGoiDaMua) AS slot_in_class,
        SoLuongToiDa
    FROM dedup_hv_lop
    WHERE rn_hv = 1
)
INSERT INTO ChiTietLopHoc (MaDangKy, MaLopHoc, MaGoiDaMua, MaHV, NgayDangKy, TrangThai)
SELECT
    'DK' || LPAD(ROW_NUMBER() OVER (ORDER BY MaLopHoc, MaGoiDaMua)::TEXT, 6, '0'),
    MaLopHoc, MaGoiDaMua, MaHV, ngay_dang_ky, trang_thai
FROM matched_dk
WHERE slot_in_class <= SoLuongToiDa;

-- Đồng bộ LopHoc.SoLuongDaDangKy (sĩ số học viên thực tế không hủy chỗ, luôn <= SoLuongToiDa)
WITH cnt_dk AS (
    SELECT MaLopHoc, COUNT(*) AS so_dk
    FROM ChiTietLopHoc
    WHERE TrangThai IN ('Đang học', 'Hoàn thành')
    GROUP BY MaLopHoc
)
UPDATE LopHoc lh
SET SoLuongDaDangKy = c.so_dk
FROM cnt_dk c
WHERE lh.MaLopHoc = c.MaLopHoc;

-- 5. LichHen (~90.000 lịch hẹn PT 1:1)
--    - Cố định 1 PT xuyên suốt gói (không đổi PT giữa chừng)
--    - Nằm gọn trong [NgayKichHoat, LEAST('2026-06-30', NgayHetHan)], KHÔNG dồn ngày cuối bằng LEAST
--    - Phân bổ TrangThai theo thứ tự dòng rn_lh để đủ cả 4 trạng thái (có 'Đã hủy' ~8.3%)
WITH pt_list AS (
    SELECT MaNV, ROW_NUMBER() OVER (ORDER BY MaNV) AS pt_idx, COUNT(*) OVER () AS pt_cnt
    FROM NhanVien
    WHERE MaVaiTro = 'GYM'
),
gdm_pt AS (
    SELECT
        gdm.MaGoiDaMua,
        gdm.MaHV,
        gdm.NgayKichHoat AS start_dt,
        gdm.NgayHetHan AS end_dt,
        LEAST(COALESCE(dv.SoBuoi, 10), 7) AS sessions_to_gen, -- 5 buổi (DV16) hoặc 7 buổi (DV09..DV15)
        ROW_NUMBER() OVER (ORDER BY gdm.MaGoiDaMua) AS gdm_rn
    FROM GoiDaMua gdm
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    WHERE dv.HinhThucSuDung = 'Kèm PT 1:1'
      AND gdm.NgayKichHoat IS NOT NULL
      AND gdm.NgayKichHoat <= DATE '2026-06-30'
),
raw_pt AS (
    SELECT
        pt.MaNV AS MaPT,
        g.MaGoiDaMua,
        g.MaHV,
        (g.start_dt + ((s - 1) * 3) + ((g.gdm_rn + s) % 2)::INT) AS ngay_tap,
        (TIME '06:00' + ((g.gdm_rn * 5 + s * 3) % 15)::INT * INTERVAL '1 hour')::TIME AS bat_dau,
        g.end_dt
    FROM gdm_pt g
    CROSS JOIN LATERAL generate_series(1, g.sessions_to_gen) AS s
    JOIN pt_list pt ON pt.pt_idx = 1 + (g.gdm_rn % pt.pt_cnt)
    WHERE (g.start_dt + ((s - 1) * 3) + ((g.gdm_rn + s) % 2)::INT) <= LEAST(DATE '2026-06-30', g.end_dt)
),
dedup_pt AS (
    -- Loại bỏ mọi khả năng trùng giờ của cùng 1 PT hoặc cùng 1 Hội viên (chống Overbooking tuyệt đối)
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY MaPT, ngay_tap, bat_dau ORDER BY MaGoiDaMua) AS rn_pt,
           ROW_NUMBER() OVER (PARTITION BY MaHV, ngay_tap, bat_dau ORDER BY MaGoiDaMua) AS rn_hv
    FROM raw_pt
),
final_pt AS (
    SELECT
        ROW_NUMBER() OVER (ORDER BY d.ngay_tap, d.bat_dau, d.MaPT) AS rn_lh,
        d.MaPT,
        d.MaGoiDaMua,
        d.MaHV,
        pc.MaCN, -- Lấy ĐÚNG chi nhánh mà PT đang được phân công vào NgayTap (Vấn đề 5)
        d.ngay_tap,
        d.bat_dau
    FROM dedup_pt d
    JOIN PhanCong pc
      ON pc.MaNV = d.MaPT
     AND d.ngay_tap >= pc.NgayBatDau
     AND (pc.NgayKetThuc IS NULL OR d.ngay_tap <= pc.NgayKetThuc)
    WHERE d.rn_pt = 1 AND d.rn_hv = 1
)
INSERT INTO LichHen (
    MaLichHen, MaPT, MaGoiDaMua, MaHV, MaCN, NgayTap, BatDau, KetThuc, TrangThai
)
SELECT
    'PT' || LPAD(f.rn_lh::TEXT, 6, '0'),
    f.MaPT,
    f.MaGoiDaMua,
    f.MaHV,
    f.MaCN,
    f.ngay_tap,
    f.bat_dau,
    (f.bat_dau + INTERVAL '1 hour')::TIME,
    CASE
        WHEN f.ngay_tap >= DATE '2026-06-28' THEN 'Đã đặt'
        WHEN (f.rn_lh % 12) = 0 THEN 'Đã hủy'
        WHEN (f.rn_lh % 15) = 1 THEN 'Không đến lớp'
        ELSE 'Đã hoàn thành'
    END
FROM final_pt f;

-- Cập nhật GoiDaMua.SoBuoiConLai sau các buổi PT đã hoàn thành / đã đặt (da_dung luôn <= SoBuoi)
WITH used_pt AS (
    SELECT MaGoiDaMua, COUNT(*) AS da_dung
    FROM LichHen
    WHERE TrangThai IN ('Đã hoàn thành', 'Đã đặt')
    GROUP BY MaGoiDaMua
)
UPDATE GoiDaMua gdm
SET SoBuoiConLai = gdm.SoBuoiConLai - u.da_dung,
    TrangThai = CASE
        WHEN (gdm.SoBuoiConLai - u.da_dung) = 0 THEN 'Đã dùng hết'
        ELSE gdm.TrangThai
    END
FROM used_pt u
WHERE gdm.MaGoiDaMua = u.MaGoiDaMua AND gdm.SoBuoiConLai IS NOT NULL;

-- 6. DanhGiaHLV (~50.000 đánh giá: PT hoàn thành + Lớp đã dạy)
-- 6a. Đánh giá PT 1:1 (~55% các buổi PT Đã hoàn thành)
INSERT INTO DanhGiaHLV (
    MaDanhGia, MaHV, MaHLV, MaLichHen, MaBuoiHoc, DiemDanhGia, NhanXet, ThoiGianDanhGia
)
SELECT
    'DG_PT_' || SUBSTRING(lh.MaLichHen FROM 3),
    lh.MaHV,
    lh.MaPT,
    lh.MaLichHen,
    NULL,
    (ARRAY[4, 5, 5, 5, 4, 3, 5, 4, 5, 2])[1 + (SUBSTRING(lh.MaLichHen FROM 3)::INT % 10)],
    (ARRAY[
        'HLV hướng dẫn rất tận tâm và chỉnh kỹ thuật chuẩn.',
        'Buổi tập hiệu quả, đúng giáo án mục tiêu.',
        'Nhiệt tình, đúng giờ, động viên học viên tốt.',
        'Cường độ tập hơi nặng nhưng rất đã.',
        'Rất hài lòng với tiến độ cải thiện thể lực.'
    ])[1 + (SUBSTRING(lh.MaLichHen FROM 3)::INT % 5)],
    lh.NgayTap::TIMESTAMP + lh.KetThuc + INTERVAL '30 minutes'
FROM LichHen lh
WHERE lh.TrangThai = 'Đã hoàn thành'
  AND (SUBSTRING(lh.MaLichHen FROM 3)::INT % 9) < 5;

-- 6b. Đánh giá HLV Lớp Yoga/GroupX (10.000 đánh giá rải đều toàn kỳ 2025 - 2026)
--     Xếp hạng theo hàm băm số học tiền định thay vì MaBuoiHoc để không bị lệch về năm 2025
WITH dg_lop AS (
    SELECT
        ct.MaHV,
        bh.MaHLV,
        bh.MaBuoiHoc,
        bh.NgayHoc,
        bh.GioKetThuc,
        ROW_NUMBER() OVER (
            ORDER BY
                ((SUBSTRING(bh.MaBuoiHoc FROM 3)::BIGINT * 2654435761 + SUBSTRING(ct.MaHV FROM 3)::BIGINT * 40503) % 1000003),
                bh.MaBuoiHoc,
                ct.MaHV
        ) AS rn
    FROM XepLichBuoiHoc bh
    JOIN ChiTietLopHoc ct
      ON ct.MaLopHoc = bh.MaLopHoc
     AND ct.TrangThai IN ('Đang học', 'Hoàn thành')
    JOIN GoiDaMua gdm ON gdm.MaGoiDaMua = ct.MaGoiDaMua
    WHERE bh.TrangThai = 'Đã dạy'
      AND bh.NgayHoc >= ct.NgayDangKy
      AND bh.NgayHoc BETWEEN gdm.NgayKichHoat AND gdm.NgayHetHan
      AND ((SUBSTRING(bh.MaBuoiHoc FROM 3)::INT + SUBSTRING(ct.MaDangKy FROM 3)::INT) % 5) = 0
)
INSERT INTO DanhGiaHLV (
    MaDanhGia, MaHV, MaHLV, MaLichHen, MaBuoiHoc, DiemDanhGia, NhanXet, ThoiGianDanhGia
)
SELECT
    'DG_LH_' || LPAD(rn::TEXT, 6, '0'),
    MaHV,
    MaHLV,
    NULL,
    MaBuoiHoc,
    (ARRAY[5, 5, 4, 5, 4, 3])[1 + (rn % 6)],
    'Lớp học vui, không khí năng động, HLV hướng dẫn rõ ràng.',
    NgayHoc::TIMESTAMP + GioKetThuc + INTERVAL '20 minutes'
FROM dg_lop
WHERE rn <= 10000
ON CONFLICT (MaHV, MaBuoiHoc, MaHLV) DO NOTHING;

-- 7. BangHoaHong (Tổng hợp chính xác từ LichHen 'Đã hoàn thành' & XepLichBuoiHoc 'Đã dạy' theo Chi nhánh + Tháng/Năm)
WITH all_sessions AS (
    SELECT MaPT AS MaHLV, MaCN, EXTRACT(MONTH FROM NgayTap)::SMALLINT AS thang, EXTRACT(YEAR FROM NgayTap)::SMALLINT AS nam
    FROM LichHen
    WHERE TrangThai = 'Đã hoàn thành'
    UNION ALL
    SELECT bh.MaHLV, pt.MaCN, EXTRACT(MONTH FROM bh.NgayHoc)::SMALLINT AS thang, EXTRACT(YEAR FROM bh.NgayHoc)::SMALLINT AS nam
    FROM XepLichBuoiHoc bh
    JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
    WHERE bh.TrangThai = 'Đã dạy'
),
agg AS (
    SELECT
        s.MaHLV,
        s.MaCN,
        s.thang,
        s.nam,
        COUNT(*) AS so_buoi,
        COUNT(*) * COALESCE(nv.MucHoaHongBuoi, 150000) AS tong_hh
    FROM all_sessions s
    JOIN NhanVien nv ON nv.MaNV = s.MaHLV
    GROUP BY s.MaHLV, s.MaCN, s.thang, s.nam, nv.MucHoaHongBuoi
)
INSERT INTO BangHoaHong (MaBangHH, MaHLV, MaCN, Thang, Nam, SoBuoiHoanThanh, TongHoaHong, NgayChot)
SELECT
    'HH_' || MaHLV || '_' || MaCN || '_' || nam || LPAD(thang::TEXT, 2, '0'),
    MaHLV,
    MaCN,
    thang,
    nam,
    so_buoi,
    tong_hh,
    (MAKE_DATE(nam::INT, thang::INT, 1) + INTERVAL '1 month' - INTERVAL '1 day')::DATE
FROM agg;
