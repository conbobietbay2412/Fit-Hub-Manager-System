-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 06_seed_checkin_usage.sql
-- Mô tả: Sinh dữ liệu Log lớn phục vụ benchmark Index & Partition (Vấn đề 1 & 3):
--        - CheckIn: 500.000 lượt (~55% tập trung khung giờ cao điểm 17:00 - 19:59,
--          70% quét QR tự động MaLeTan = NULL, 30% qua Lễ tân, có hội viên đang tập
--          ThoiGianRa IS NULL vào ngày 2026-06-30)
--        - ChiTietSuDungDichVu: ~540.000 dòng (Gym tự tập + PT 1:1 + Lớp nhóm + tập kết hợp)
-- Đảm bảo 100% toàn vẹn thời gian & không gian:
--   - CheckIn.ThoiGianVao::DATE >= HoiVien.NgayDangKy
--   - CheckIn.ThoiGianVao::DATE BETWEEN GoiDaMua.NgayKichHoat AND GoiDaMua.NgayHetHan
--   - Buổi PT & Lớp gắn ĐÚNG lượt CheckIn cùng ngày, cùng khung giờ, cùng chi nhánh
-- =============================================================================

SELECT setseed(0.606060);

DROP TABLE IF EXISTS tmp_checkin_raw;
DROP TABLE IF EXISTS tmp_checkin_plan;

CREATE TEMP TABLE tmp_checkin_raw (
    src_type        SMALLINT        NOT NULL, -- 1: PT, 2: Lớp, 3: Gym theo lượt, 4: Gym không giới hạn
    MaHV            VARCHAR(20)     NOT NULL,
    MaCN            VARCHAR(10)     NOT NULL,
    ThoiGianVao     TIMESTAMP       NOT NULL,
    ThoiGianRa      TIMESTAMP,
    MaGoiDaMua      VARCHAR(25)     NOT NULL,
    MaLichHenPT     VARCHAR(25),
    MaBuoiHoc       VARCHAR(25)
);

-- 1a. Check-in thực tế cho 60.000 buổi PT 1:1 Đã hoàn thành (đúng ngày, đúng chi nhánh, đến trước 10-19 phút)
INSERT INTO tmp_checkin_raw (src_type, MaHV, MaCN, ThoiGianVao, ThoiGianRa, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    1,
    lh.MaHV,
    lh.MaCN,
    lh.NgayTap::TIMESTAMP + lh.BatDau - ((10 + (SUBSTRING(lh.MaLichHen FROM 3)::INT % 10)) * INTERVAL '1 minute'),
    lh.NgayTap::TIMESTAMP + lh.KetThuc + ((10 + (SUBSTRING(lh.MaLichHen FROM 3)::INT % 15)) * INTERVAL '1 minute'),
    lh.MaGoiDaMua,
    lh.MaLichHen,
    NULL
FROM (
    SELECT *
    FROM LichHen
    WHERE TrangThai = 'Đã hoàn thành'
    ORDER BY ((SUBSTRING(MaLichHen FROM 3)::BIGINT * 2654435761) % 1000003), MaLichHen
    LIMIT 60000
) lh;

-- 1b. Check-in thực tế cho 40.000 lượt học Lớp Yoga/GroupX Đã dạy (đúng ngày, đúng CN, trong hạn gói, <= SoBuoi của gói)
INSERT INTO tmp_checkin_raw (src_type, MaHV, MaCN, ThoiGianVao, ThoiGianRa, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    2,
    sub.MaHV,
    sub.MaCN,
    sub.NgayHoc::TIMESTAMP + sub.GioBatDau - ((8 + (sub.dk_num % 12)) * INTERVAL '1 minute'),
    sub.NgayHoc::TIMESTAMP + sub.GioKetThuc + ((10 + (sub.dk_num % 15)) * INTERVAL '1 minute'),
    sub.MaGoiDaMua,
    NULL,
    sub.MaBuoiHoc
FROM (
    SELECT *
    FROM (
        SELECT
            ct.MaHV,
            pt.MaCN,
            bh.NgayHoc,
            bh.GioBatDau,
            bh.GioKetThuc,
            ct.MaGoiDaMua,
            bh.MaBuoiHoc,
            SUBSTRING(ct.MaDangKy FROM 3)::INT AS dk_num,
            dv.SoBuoi AS max_buoi,
            ROW_NUMBER() OVER (PARTITION BY ct.MaGoiDaMua ORDER BY bh.NgayHoc, bh.MaBuoiHoc) AS buoi_seq
        FROM XepLichBuoiHoc bh
        JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
        JOIN ChiTietLopHoc ct
          ON ct.MaLopHoc = bh.MaLopHoc
         AND ct.TrangThai IN ('Đang học', 'Hoàn thành')
        JOIN GoiDaMua gdm ON gdm.MaGoiDaMua = ct.MaGoiDaMua
        JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
        WHERE bh.TrangThai = 'Đã dạy'
          AND bh.NgayHoc >= ct.NgayDangKy
          AND bh.NgayHoc BETWEEN gdm.NgayKichHoat AND gdm.NgayHetHan
    ) cand
    WHERE (cand.buoi_seq % 2) = (cand.dk_num % 2)
      AND cand.buoi_seq <= cand.max_buoi * 2
    ORDER BY
        ((SUBSTRING(cand.MaBuoiHoc FROM 3)::BIGINT * 2654435761 + cand.dk_num::BIGINT * 40503) % 1000003),
        cand.MaBuoiHoc,
        cand.MaGoiDaMua
    LIMIT 40000
) sub;

-- 1c. Check-in cho gói Gym tự tập giới hạn số buổi (DV05: 15 lượt, DV06: 30 lượt -> sinh 4..11 lượt <= SoBuoi)
WITH gdm_gym_luot AS (
    SELECT
        gdm.MaGoiDaMua,
        gdm.MaHV,
        hd.MaCN AS home_cn,
        gdm.NgayKichHoat AS start_dt,
        LEAST(DATE '2026-06-30', gdm.NgayHetHan) AS max_dt,
        ROW_NUMBER() OVER (ORDER BY gdm.MaGoiDaMua) AS rn
    FROM GoiDaMua gdm
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    JOIN HoaDon hd ON hd.MaHD = gdm.MaHD
    WHERE dv.HinhThucSuDung = 'Gym tự tập'
      AND dv.SoBuoi IS NOT NULL
      AND gdm.NgayKichHoat IS NOT NULL
      AND gdm.NgayKichHoat <= DATE '2026-06-30'
),
luot_gen AS (
    SELECT
        g.MaHV,
        CASE
            WHEN ((g.rn + s) % 4) <> 0 THEN g.home_cn
            ELSE 'CN' || LPAD((1 + ((g.rn + s) % 12))::TEXT, 2, '0')
        END AS macn,
        (g.start_dt + (((g.rn * 7 + s * 11) % ((g.max_dt - g.start_dt) + 1))::INT)) AS ci_date,
        g.rn * 13 + s * 17 AS seed_val,
        g.MaGoiDaMua
    FROM gdm_gym_luot g
    CROSS JOIN LATERAL generate_series(1, 4 + (g.rn % 8)::INT) AS s
)
INSERT INTO tmp_checkin_raw (src_type, MaHV, MaCN, ThoiGianVao, ThoiGianRa, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    3,
    lg.MaHV,
    lg.macn,
    lg.ci_date::TIMESTAMP + (
        CASE
            WHEN (lg.seed_val % 20) < 12 THEN (17 * 60 + (lg.seed_val % 180)) * INTERVAL '1 minute'
            WHEN (lg.seed_val % 20) < 18 THEN (6  * 60 + (lg.seed_val % 600)) * INTERVAL '1 minute'
            ELSE                              (20 * 60 + (lg.seed_val % 60))  * INTERVAL '1 minute'
        END
    ) AS tg_vao,
    CASE
        WHEN lg.ci_date = DATE '2026-06-30' AND (lg.seed_val % 4) = 0 THEN NULL
        ELSE lg.ci_date::TIMESTAMP + (
            CASE
                WHEN (lg.seed_val % 20) < 12 THEN (17 * 60 + (lg.seed_val % 180)) * INTERVAL '1 minute'
                WHEN (lg.seed_val % 20) < 18 THEN (6  * 60 + (lg.seed_val % 600)) * INTERVAL '1 minute'
                ELSE                              (20 * 60 + (lg.seed_val % 60))  * INTERVAL '1 minute'
            END
        ) + ((45 + (lg.seed_val % 75)) * INTERVAL '1 minute')
    END AS tg_ra,
    lg.MaGoiDaMua,
    NULL,
    NULL
FROM luot_gen lg;

-- 1d. Bù chính xác phần còn lại tới đúng 500.000 lượt CheckIn từ các gói Gym tự tập không giới hạn buổi
--     (Trong đó 800 lượt đầu gán thẳng vào ngày 2026-06-30 trên các gói còn hạn để luôn có khách 'đang tập')
WITH rem_cnt AS (
    SELECT GREATEST(0, 500000 - COUNT(*)) AS need_rows FROM tmp_checkin_raw
),
gdm_unl_all AS (
    SELECT
        gdm.MaGoiDaMua,
        gdm.MaHV,
        hd.MaCN AS home_cn,
        gdm.NgayKichHoat AS start_dt,
        LEAST(DATE '2026-06-30', gdm.NgayHetHan) AS max_dt,
        ROW_NUMBER() OVER (ORDER BY gdm.MaGoiDaMua)::INT AS rn
    FROM GoiDaMua gdm
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    JOIN HoaDon hd ON hd.MaHD = gdm.MaHD
    WHERE dv.HinhThucSuDung = 'Gym tự tập'
      AND dv.SoBuoi IS NULL
      AND gdm.NgayKichHoat IS NOT NULL
      AND gdm.NgayKichHoat <= DATE '2026-06-30'
),
gdm_unl_today AS (
    SELECT
        gdm.MaGoiDaMua,
        gdm.MaHV,
        hd.MaCN AS home_cn,
        ROW_NUMBER() OVER (ORDER BY gdm.MaGoiDaMua)::INT AS rn
    FROM GoiDaMua gdm
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    JOIN HoaDon hd ON hd.MaHD = gdm.MaHD
    WHERE dv.HinhThucSuDung = 'Gym tự tập'
      AND dv.SoBuoi IS NULL
      AND gdm.NgayKichHoat <= DATE '2026-06-30'
      AND gdm.NgayHetHan >= DATE '2026-06-30'
),
today_meta AS (
    SELECT COUNT(*)::INT AS today_cnt FROM gdm_unl_today
),
all_meta AS (
    SELECT COUNT(*)::INT AS total_cnt FROM gdm_unl_all
),
today_pick AS (
    SELECT
        g,
        1 + ((g * 19) % tm.today_cnt) AS target_rn
    FROM generate_series(1, LEAST(800, (SELECT need_rows FROM rem_cnt))) AS g
    CROSS JOIN today_meta tm
    WHERE tm.today_cnt > 0
),
today_visits AS (
    SELECT
        t.MaHV,
        CASE WHEN (p.g % 4) <> 0 THEN t.home_cn ELSE 'CN' || LPAD((1 + (p.g % 12))::TEXT, 2, '0') END AS macn,
        DATE '2026-06-30' AS ci_date,
        p.g AS seed_val,
        t.MaGoiDaMua
    FROM today_pick p
    JOIN gdm_unl_today t ON t.rn = p.target_rn
),
hist_pick AS (
    SELECT
        g,
        1 + ((g * 31) % am.total_cnt) AS target_rn
    FROM generate_series(801, (SELECT need_rows FROM rem_cnt)) AS g
    CROSS JOIN all_meta am
    WHERE am.total_cnt > 0
),
hist_visits AS (
    SELECT
        a.MaHV,
        CASE WHEN (p.g % 4) <> 0 THEN a.home_cn ELSE 'CN' || LPAD((1 + (p.g % 12))::TEXT, 2, '0') END AS macn,
        (a.start_dt + (((p.g * 23) % ((a.max_dt - a.start_dt) + 1))::INT)) AS ci_date,
        p.g AS seed_val,
        a.MaGoiDaMua
    FROM hist_pick p
    JOIN gdm_unl_all a ON a.rn = p.target_rn
),
combined_unl AS (
    SELECT * FROM today_visits
    UNION ALL
    SELECT * FROM hist_visits
)
INSERT INTO tmp_checkin_raw (src_type, MaHV, MaCN, ThoiGianVao, ThoiGianRa, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    4,
    c.MaHV,
    c.macn,
    c.ci_date::TIMESTAMP + (
        CASE
            WHEN (c.seed_val % 20) < 12 THEN (17 * 60 + ((c.seed_val * 13) % 180)) * INTERVAL '1 minute'
            WHEN (c.seed_val % 20) < 18 THEN (6  * 60 + ((c.seed_val * 17) % 600)) * INTERVAL '1 minute'
            ELSE                             (20 * 60 + ((c.seed_val * 11) % 60))  * INTERVAL '1 minute'
        END
    ),
    CASE
        WHEN c.ci_date = DATE '2026-06-30' AND (c.seed_val % 3) = 0 THEN NULL -- Đang tập trong phòng tại 2026-06-30
        ELSE c.ci_date::TIMESTAMP + (
            CASE
                WHEN (c.seed_val % 20) < 12 THEN (17 * 60 + ((c.seed_val * 13) % 180)) * INTERVAL '1 minute'
                WHEN (c.seed_val % 20) < 18 THEN (6  * 60 + ((c.seed_val * 17) % 600)) * INTERVAL '1 minute'
                ELSE                             (20 * 60 + ((c.seed_val * 11) % 60))  * INTERVAL '1 minute'
            END
        ) + ((45 + ((c.seed_val * 5) % 85)) * INTERVAL '1 minute')
    END,
    c.MaGoiDaMua,
    NULL,
    NULL
FROM combined_unl c;

-- Đánh mã tuần tự CI0000001..CI0500000 theo thời gian vào thực tế
CREATE TEMP TABLE tmp_checkin_plan AS
SELECT
    ROW_NUMBER() OVER (ORDER BY ThoiGianVao, MaHV, MaGoiDaMua) AS ci_seq,
    'CI' || LPAD(ROW_NUMBER() OVER (ORDER BY ThoiGianVao, MaHV, MaGoiDaMua)::TEXT, 7, '0') AS MaCheckIn,
    src_type,
    MaHV,
    MaCN,
    ThoiGianVao,
    ThoiGianRa,
    MaGoiDaMua,
    MaLichHenPT,
    MaBuoiHoc
FROM tmp_checkin_raw;

-- 2. INSERT 500.000 dòng vào bảng CheckIn
WITH letan_cn AS (
    SELECT MaCN, MaNV,
           ROW_NUMBER() OVER (PARTITION BY MaCN ORDER BY MaNV) AS rn,
           COUNT(*) OVER (PARTITION BY MaCN) AS cnt
    FROM NhanVien
    WHERE MaVaiTro = 'LETAN' AND MaCN IS NOT NULL
)
INSERT INTO CheckIn (MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, ThoiGianRa, CuaKiemSoat)
SELECT
    p.MaCheckIn,
    p.MaHV,
    p.MaCN,
    CASE WHEN (p.ci_seq % 10) < 7 THEN NULL ELSE lt.MaNV END, -- 70% quét QR tự động tại cửa quay
    p.ThoiGianVao,
    p.ThoiGianRa,
    CASE
        WHEN (p.ci_seq % 10) < 7 THEN 'QR_GATE_' || p.MaCN || '_0' || (1 + (p.ci_seq % 4))
        ELSE 'QUAY_LETAN_' || p.MaCN
    END
FROM tmp_checkin_plan p
LEFT JOIN letan_cn lt
  ON (p.ci_seq % 10) >= 7
 AND lt.MaCN = p.MaCN
 AND lt.rn = 1 + (p.ci_seq % lt.cnt);

-- 3. ChiTietSuDungDichVu (~535.000+ dòng)
-- 3a. 500.000 dòng sử dụng dịch vụ chính khớp 1-1 với từng lượt CheckIn (Gym / PT / Lớp)
INSERT INTO ChiTietSuDungDichVu (MaSuDung, MaCheckIn, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    'SD' || LPAD(p.ci_seq::TEXT, 7, '0'),
    p.MaCheckIn,
    p.MaGoiDaMua,
    p.MaLichHenPT,
    p.MaBuoiHoc
FROM tmp_checkin_plan p;

-- 3b. Dòng sử dụng kết hợp (~60.000+ dòng -> tổng ChiTietSuDungDichVu ~560.000 dòng):
--     (i) Hội viên đi tập PT/Lớp đồng thời có gói Gym tự tập không giới hạn đang còn hạn đúng ngày CheckIn
--     (ii) Hội viên gói dài hạn / VIP (DV03, DV04, DV07, DV08) sử dụng thêm phân khu tiện ích (Cardio/Sauna/InBody) trong cùng lượt CheckIn
WITH combo_usage AS (
    SELECT
        p.MaCheckIn,
        gdm.MaGoiDaMua
    FROM tmp_checkin_plan p
    JOIN GoiDaMua gdm ON gdm.MaHV = p.MaHV
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    WHERE p.src_type IN (1, 2)
      AND dv.HinhThucSuDung = 'Gym tự tập'
      AND dv.SoBuoi IS NULL
      AND p.ThoiGianVao::DATE BETWEEN gdm.NgayKichHoat AND gdm.NgayHetHan
    UNION ALL
    SELECT
        p.MaCheckIn,
        p.MaGoiDaMua
    FROM tmp_checkin_plan p
    JOIN GoiDaMua gdm ON gdm.MaGoiDaMua = p.MaGoiDaMua
    WHERE p.src_type = 4
      AND gdm.MaDV IN ('DV03', 'DV04', 'DV07', 'DV08')
      AND (p.ci_seq % 3) = 0
)
INSERT INTO ChiTietSuDungDichVu (MaSuDung, MaCheckIn, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
SELECT
    'SD_CB_' || LPAD(ROW_NUMBER() OVER (ORDER BY MaCheckIn, MaGoiDaMua)::TEXT, 6, '0'),
    MaCheckIn,
    MaGoiDaMua,
    NULL,
    NULL
FROM combo_usage;

-- 4. Đồng bộ lại GoiDaMua.SoBuoiConLai & TrangThai cho các gói Gym theo lượt (DV05, DV06) và Lớp cố định (DV17..DV24)
WITH used_luot_va_lop AS (
    SELECT
        sd.MaGoiDaMua,
        COUNT(*) AS da_dung
    FROM ChiTietSuDungDichVu sd
    JOIN GoiDaMua gdm ON gdm.MaGoiDaMua = sd.MaGoiDaMua
    JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
    WHERE dv.HinhThucSuDung IN ('Gym tự tập', 'Lớp cố định')
      AND dv.SoBuoi IS NOT NULL
    GROUP BY sd.MaGoiDaMua
)
UPDATE GoiDaMua gdm
SET SoBuoiConLai = gdm.SoBuoiConLai - u.da_dung,
    TrangThai = CASE
        WHEN (gdm.SoBuoiConLai - u.da_dung) = 0 THEN 'Đã dùng hết'
        ELSE gdm.TrangThai
    END
FROM used_luot_va_lop u
WHERE gdm.MaGoiDaMua = u.MaGoiDaMua
  AND gdm.SoBuoiConLai IS NOT NULL;

DROP TABLE IF EXISTS tmp_checkin_plan;
DROP TABLE IF EXISTS tmp_checkin_raw;
