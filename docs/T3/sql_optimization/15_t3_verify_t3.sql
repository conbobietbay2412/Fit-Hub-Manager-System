\set ON_ERROR_STOP on
-- =============================================================================
-- FITLIFE HUB - TASK T3 (NGHIỆM THU)
-- File: 15_t3_verify_t3.sql
-- Mô tả: Bộ kiểm thử nghiệm thu T3 trước khi chuyển sang đo T4.
--   A. Dữ liệu sau phân vùng & suy diễn (số dòng, pruning, LanCheckInCuoi)
--   B. Trigger đồng bộ LanCheckInCuoi khi INSERT / UPDATE / DELETE CheckIn
--   C. Ràng buộc & thủ tục giao tác R1..R6 (+ chốt hoa hồng)
--   D. Materialized View: khớp đa tập kết quả với SQL gốc T1 + REFRESH CONCURRENTLY
--   E. Phân quyền: đăng nhập thử từng Role (SET ROLE) truy cập bảng gốc / chéo chi nhánh
--   F. 11 ca hồi quy bổ sung từ 15_regression_cases.sql
-- AN TOÀN DỮ LIỆU: mọi ca kiểm thử có GHI đều tự ROLLBACK (khối con ném mã lỗi T3RBK)
-- -> chạy xong dữ liệu vẫn y hệt T1 (chỉ sequence sinh mã bị nhảy số, không ảnh hưởng).
-- Kết quả: bảng t3_ket_qua (PASS/FAIL) ở cuối file -> chụp ảnh đưa vào báo cáo.
-- Chạy bằng psql -f để xử lý lệnh \ir nạp tệp hồi quy.
-- =============================================================================

-- ------------------------- HẠ TẦNG KIỂM THỬ ---------------------------------
CREATE TEMP TABLE IF NOT EXISTS t3_ket_qua (
    stt          SERIAL,
    nhom         TEXT,
    ca_kiem_thu  TEXT,
    ky_vong      TEXT,
    thuc_te      TEXT,
    ket_qua      TEXT
);
TRUNCATE t3_ket_qua RESTART IDENTITY;

-- Tạo 1 dòng kết quả (dạng jsonb để giữ được qua ROLLBACK của khối con)
CREATE OR REPLACE FUNCTION pg_temp.kq(p_nhom TEXT, p_ca TEXT, p_kv TEXT, p_tt TEXT, p_dat BOOLEAN)
RETURNS JSONB LANGUAGE sql AS $$
    SELECT jsonb_build_array(jsonb_build_object(
        'nhom', p_nhom, 'ca', p_ca, 'kv', p_kv, 'tt', left(COALESCE(p_tt, 'NULL'), 220),
        'kq', CASE WHEN COALESCE(p_dat, FALSE) THEN 'PASS' ELSE 'FAIL' END));
$$;

CREATE OR REPLACE FUNCTION pg_temp.luu(p JSONB)
RETURNS VOID LANGUAGE sql AS $$
    INSERT INTO t3_ket_qua (nhom, ca_kiem_thu, ky_vong, thuc_te, ket_qua)
    SELECT nhom, ca, kv, tt, kq FROM jsonb_to_recordset(p) AS x(nhom TEXT, ca TEXT, kv TEXT, tt TEXT, kq TEXT);
$$;

-- Chạy 1 câu SQL (tùy chọn dưới danh nghĩa 1 role). Trả về giá trị cột đầu tiên,
-- 'OK' nếu không trả dữ liệu, hoặc 'LỖI <SQLSTATE> [ràng buộc]: thông điệp'.
CREATE OR REPLACE FUNCTION pg_temp.chay(p_sql TEXT, p_role TEXT DEFAULT NULL)
RETURNS TEXT LANGUAGE plpgsql AS $$
DECLARE
    v     TEXT;
    v_con TEXT;
BEGIN
    IF p_role IS NOT NULL THEN
        EXECUTE format('SET LOCAL ROLE %I', p_role);
    END IF;
    IF p_sql ~* '^\s*(select|with|values)' THEN
        EXECUTE p_sql INTO v;
    ELSE
        EXECUTE p_sql;
    END IF;
    IF p_role IS NOT NULL THEN
        RESET ROLE;
    END IF;
    RETURN COALESCE(v, 'OK');
EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
    RETURN 'LỖI ' || SQLSTATE || COALESCE(' [' || NULLIF(v_con, '') || ']', '') || ': ' || SQLERRM;
END $$;

-- Đếm số partition CheckIn mà planner thực sự quét cho 1 câu truy vấn
CREATE OR REPLACE FUNCTION pg_temp.so_partition(p_sql TEXT)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    v_plan TEXT;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) ' || p_sql INTO v_plan;
    RETURN (SELECT COUNT(DISTINCT m[1])
            FROM regexp_matches(v_plan, '"Relation Name": "(checkin_[0-9]{4}_[0-9]{2})"', 'g') AS m);
END $$;

-- =============================================================================
-- A. DỮ LIỆU SAU PHÂN VÙNG & SUY DIỄN
-- =============================================================================
DO $$
DECLARE
    v  JSONB := '[]';
    n  BIGINT;
    t  TEXT;
BEGIN
    SELECT COUNT(*) INTO n FROM CheckIn;
    v := v || pg_temp.kq('A. Dữ liệu', 'Tổng dòng CheckIn (bảng phân vùng)', '500000', n::TEXT, n = 500000);
    SELECT COUNT(*) INTO n FROM CheckInKey;
    v := v || pg_temp.kq('A. Dữ liệu', 'Tổng dòng CheckInKey', '500000', n::TEXT, n = 500000);
    SELECT COUNT(*) INTO n FROM ChiTietSuDungDichVu;
    v := v || pg_temp.kq('A. Dữ liệu', 'Tổng dòng ChiTietSuDungDichVu', '571819', n::TEXT, n = 571819);
    SELECT COUNT(*) INTO n FROM ChiTietSuDungDichVu WHERE ThoiGianVao IS NULL;
    v := v || pg_temp.kq('A. Dữ liệu', 'CTSD có ThoiGianVao NULL', '0', n::TEXT, n = 0);
    SELECT COUNT(*) INTO n FROM ChiTietSuDungDichVu sd JOIN CheckInKey k ON k.MaCheckIn = sd.MaCheckIn
     WHERE k.ThoiGianVao <> sd.ThoiGianVao;
    v := v || pg_temp.kq('A. Dữ liệu', 'CTSD.ThoiGianVao lệch CheckIn', '0', n::TEXT, n = 0);

    SELECT c.relkind::TEXT INTO t FROM pg_class c WHERE c.oid = 'checkin'::regclass;
    v := v || pg_temp.kq('A. Phân vùng', 'CheckIn là bảng phân vùng (relkind)', 'p', t, t = 'p');
    SELECT COUNT(*) INTO n FROM pg_inherits WHERE inhparent = 'checkin'::regclass;
    v := v || pg_temp.kq('A. Phân vùng', 'Số partition (18 tháng + 1 dự phòng)', '19', n::TEXT, n = 19);
    SELECT COUNT(*) INTO n FROM CheckIn_2026_06;
    v := v || pg_temp.kq('A. Phân vùng', 'Dòng trong partition checkin_2026_06', '104182', n::TEXT, n = 104182);

    n := pg_temp.so_partition($q$SELECT * FROM CheckIn WHERE MaHV = 'HV00157'
        AND ThoiGianVao >= TIMESTAMP '2026-04-01' AND ThoiGianVao < TIMESTAMP '2026-07-01'$q$);
    v := v || pg_temp.kq('A. Phân vùng', 'Pruning KB2 (04-06/2026): số partition được quét', '3', n::TEXT, n = 3);
    n := pg_temp.so_partition($q$SELECT COUNT(*) FROM CheckIn
        WHERE ThoiGianVao >= TIMESTAMP '2026-01-01' AND ThoiGianVao < TIMESTAMP '2026-07-01'$q$);
    v := v || pg_temp.kq('A. Phân vùng', 'Pruning KB5 (01-06/2026): số partition được quét', '6', n::TEXT, n = 6);

    SELECT COUNT(*) INTO n FROM HoiVien hv
    LEFT JOIN (SELECT MaHV, MAX(ThoiGianVao) AS mx FROM CheckIn GROUP BY MaHV) x ON x.MaHV = hv.MaHV
    WHERE hv.LanCheckInCuoi IS DISTINCT FROM x.mx;
    v := v || pg_temp.kq('A. Suy diễn', 'HoiVien.LanCheckInCuoi lệch MAX(ThoiGianVao)', '0', n::TEXT, n = 0);

    SELECT COUNT(*) INTO n FROM pg_indexes WHERE schemaname = 'public' AND indexname IN
        ('idx_gdm_mahv_dangdung', 'idx_checkin_mahv_tgvao', 'idx_ctsd_macheckin_tgvao', 'idx_lh_pt_ngay',
         'idx_lh_hv_ngay', 'idx_hd_mahv_ngaylap_inc', 'idx_tt_thoigian_inc', 'idx_bh_malophoc',
         'idx_ctsd_mabuoihoc_inc', 'uq_danhgia_malichhen_nn');
    v := v || pg_temp.kq('A. Chỉ mục', 'Đủ 10 chỉ mục T3 trên bảng nóng', '10', n::TEXT, n = 10);
    SELECT COUNT(DISTINCT conname) INTO n FROM pg_constraint WHERE conname IN
        ('ex_lichhen_pt_khonggiao', 'ex_lichhen_hv_khonggiao', 'ex_phancong_khongchong',
         'fk_ctsd_checkin', 'fk_checkin_checkinkey');
    v := v || pg_temp.kq('A. Ràng buộc', 'Đủ 3 EXCLUDE + 2 FK ghép', '5', n::TEXT, n = 5);

    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- B. TRIGGER ĐỒNG BỘ HoiVien.LanCheckInCuoi
-- =============================================================================
DO $$
DECLARE
    v        JSONB := '[]';
    g        TEXT  := 'B. Trigger LanCheckInCuoi';
    v_cu157  TIMESTAMP;
    v_cu158  TIMESTAMP;
    v_x      TIMESTAMP;
    v_y      TIMESTAMP;
    r        TEXT;
    n        BIGINT;
BEGIN
    BEGIN
        SELECT LanCheckInCuoi INTO v_cu157 FROM HoiVien WHERE MaHV = 'HV00157';
        SELECT LanCheckInCuoi INTO v_cu158 FROM HoiVien WHERE MaHV = 'HV00158';

        INSERT INTO CheckInKey VALUES ('CI_T3_TEST_01', TIMESTAMP '2026-07-15 09:00');
        INSERT INTO CheckIn (MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, ThoiGianRa, CuaKiemSoat)
        VALUES ('CI_T3_TEST_01', 'HV00157', 'CN01', NULL, TIMESTAMP '2026-07-15 09:00', NULL, 'QR_TEST');
        SELECT LanCheckInCuoi INTO v_x FROM HoiVien WHERE MaHV = 'HV00157';
        v := v || pg_temp.kq(g, 'INSERT lượt mới hơn -> mốc tăng', '2026-07-15 09:00:00', v_x::TEXT,
                             v_x = TIMESTAMP '2026-07-15 09:00');

        UPDATE CheckIn SET MaHV = 'HV00158'
        WHERE MaCheckIn = 'CI_T3_TEST_01' AND ThoiGianVao = TIMESTAMP '2026-07-15 09:00';
        SELECT LanCheckInCuoi INTO v_x FROM HoiVien WHERE MaHV = 'HV00157';
        SELECT LanCheckInCuoi INTO v_y FROM HoiVien WHERE MaHV = 'HV00158';
        v := v || pg_temp.kq(g, 'UPDATE đổi MaHV: HV cũ tính lại MAX, HV mới nhận mốc',
                             v_cu157::TEXT || ' | 2026-07-15 09:00:00', v_x::TEXT || ' | ' || v_y::TEXT,
                             v_x IS NOT DISTINCT FROM v_cu157 AND v_y = TIMESTAMP '2026-07-15 09:00');

        r := pg_temp.chay($q$UPDATE CheckIn SET ThoiGianVao = TIMESTAMP '2026-07-16 09:00'
                             WHERE MaCheckIn = 'CI_T3_TEST_01'$q$);
        v := v || pg_temp.kq(g, 'Sửa ThoiGianVao (khóa phân vùng) bị chặn', 'LỖI 23514', r, r LIKE 'LỖI 23514%');

        DELETE FROM CheckIn WHERE MaCheckIn = 'CI_T3_TEST_01';
        SELECT LanCheckInCuoi INTO v_y FROM HoiVien WHERE MaHV = 'HV00158';
        SELECT COUNT(*) INTO n FROM CheckInKey WHERE MaCheckIn = 'CI_T3_TEST_01';
        v := v || pg_temp.kq(g, 'DELETE lượt cực đại -> trả về MAX cũ, xóa CheckInKey',
                             v_cu158::TEXT || ' | 0', v_y::TEXT || ' | ' || n,
                             v_y IS NOT DISTINCT FROM v_cu158 AND n = 0);

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C1. R1 - CHỐNG OVERBOOKING LỊCH PT (EXCLUDE GiST) - dữ liệu tổng hợp ngày 20/07/2026
-- =============================================================================
DO $$
DECLARE
    v    JSONB := '[]';
    g    TEXT  := 'C. R1 Overbooking PT';
    v_pt1 TEXT; v_pt2 TEXT; v_gdm TEXT;
    r    TEXT;
BEGIN
    BEGIN
        SELECT MaNV INTO v_pt1 FROM NhanVien WHERE MaVaiTro = 'GYM' ORDER BY MaNV LIMIT 1;
        SELECT MaNV INTO v_pt2 FROM NhanVien WHERE MaVaiTro = 'GYM' ORDER BY MaNV OFFSET 1 LIMIT 1;
        SELECT g2.MaGoiDaMua INTO v_gdm FROM GoiDaMua g2 JOIN ThoiHanDichVu d ON d.MaDV = g2.MaDV
        WHERE d.HinhThucSuDung = 'Kèm PT 1:1' ORDER BY g2.MaGoiDaMua LIMIT 1;

        r := pg_temp.chay(format($q$INSERT INTO LichHen VALUES ('T3_LH_A', %L, %L, 'HV00001', 'CN01',
             DATE '2026-07-20', TIME '18:00', TIME '19:00', 'Đã đặt')$q$, v_pt1, v_gdm));
        v := v || pg_temp.kq(g, 'Đặt ca [18:00,19:00) cho PT ' || v_pt1, 'OK', r, r = 'OK');

        r := pg_temp.chay(format($q$INSERT INTO LichHen VALUES ('T3_LH_B', %L, %L, 'HV00002', 'CN01',
             DATE '2026-07-20', TIME '19:00', TIME '20:00', 'Đã đặt')$q$, v_pt1, v_gdm));
        v := v || pg_temp.kq(g, 'Ca chạm mốc [19:00,20:00) cùng PT -> cho phép', 'OK', r, r = 'OK');

        r := pg_temp.chay(format($q$INSERT INTO LichHen VALUES ('T3_LH_C', %L, %L, 'HV00003', 'CN01',
             DATE '2026-07-20', TIME '18:30', TIME '19:30', 'Đã đặt')$q$, v_pt1, v_gdm));
        v := v || pg_temp.kq(g, 'Ca giao [18:30,19:30) cùng PT -> bị chặn', 'LỖI 23P01 [ex_lichhen_pt_khonggiao]',
                             r, r LIKE 'LỖI 23P01 [ex_lichhen_pt_khonggiao]%');

        r := pg_temp.chay(format($q$INSERT INTO LichHen VALUES ('T3_LH_D', %L, %L, 'HV00001', 'CN01',
             DATE '2026-07-20', TIME '18:30', TIME '19:30', 'Đã đặt')$q$, v_pt2, v_gdm));
        v := v || pg_temp.kq(g, 'Cùng hội viên, PT khác, giờ giao -> bị chặn', 'LỖI 23P01 [ex_lichhen_hv_khonggiao]',
                             r, r LIKE 'LỖI 23P01 [ex_lichhen_hv_khonggiao]%');

        r := pg_temp.chay(format($q$INSERT INTO LichHen VALUES ('T3_LH_E', %L, %L, 'HV00003', 'CN01',
             DATE '2026-07-20', TIME '18:30', TIME '19:30', 'Đã hủy')$q$, v_pt1, v_gdm));
        v := v || pg_temp.kq(g, 'Lịch "Đã hủy" giao giờ -> không chiếm chỗ', 'OK', r, r = 'OK');

        r := pg_temp.chay($q$UPDATE LichHen SET TrangThai = 'Đã đặt' WHERE MaLichHen = 'T3_LH_E'$q$);
        v := v || pg_temp.kq(g, 'Khôi phục lịch hủy thành "Đã đặt" khi trùng -> bị chặn', 'LỖI 23P01', r, r LIKE 'LỖI 23P01%');

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- C1b. R1 + R2 qua thủ tục đặt lịch fn_dat_lich_pt (ngày 21/07/2026)
DO $$
DECLARE
    v     JSONB := '[]';
    g     TEXT  := 'C. R1 qua fn_dat_lich_pt';
    v_pt  TEXT; v_cn TEXT; v_cn_khac TEXT;
    a     RECORD; b RECORD;
    r     TEXT;
BEGIN
    BEGIN
        SELECT pc.MaNV, pc.MaCN INTO v_pt, v_cn
        FROM PhanCong pc JOIN NhanVien nv ON nv.MaNV = pc.MaNV
        WHERE nv.MaVaiTro = 'GYM' AND nv.TrangThai = 'Đang làm' AND pc.NgayKetThuc IS NULL
        ORDER BY pc.MaNV LIMIT 1;
        SELECT MaCN INTO v_cn_khac FROM ChiNhanh WHERE MaCN <> v_cn ORDER BY MaCN LIMIT 1;

        SELECT g2.MaGoiDaMua, g2.MaHV INTO a FROM GoiDaMua g2 JOIN ThoiHanDichVu d ON d.MaDV = g2.MaDV
        WHERE d.HinhThucSuDung = 'Kèm PT 1:1' AND g2.TrangThai = 'Đang dùng'
          AND g2.NgayKichHoat <= DATE '2026-07-21' AND g2.NgayHetHan >= DATE '2026-07-21' AND g2.SoBuoiConLai > 0
        ORDER BY g2.MaGoiDaMua LIMIT 1;
        SELECT g2.MaGoiDaMua, g2.MaHV INTO b FROM GoiDaMua g2 JOIN ThoiHanDichVu d ON d.MaDV = g2.MaDV
        WHERE d.HinhThucSuDung = 'Kèm PT 1:1' AND g2.TrangThai = 'Đang dùng' AND g2.MaHV <> a.MaHV
          AND g2.NgayKichHoat <= DATE '2026-07-21' AND g2.NgayHetHan >= DATE '2026-07-21' AND g2.SoBuoiConLai > 0
        ORDER BY g2.MaGoiDaMua LIMIT 1;

        r := pg_temp.chay(format($q$SELECT fn_dat_lich_pt(%L, %L, %L, %L, DATE '2026-07-21', TIME '08:00', TIME '09:00')$q$,
                                 a.MaHV, a.MaGoiDaMua, v_pt, v_cn));
        v := v || pg_temp.kq(g, 'Đặt lịch hợp lệ PT ' || v_pt || ' tại ' || v_cn, 'Mã lịch PTxxxxxx', r, r LIKE 'PT%');

        r := pg_temp.chay(format($q$SELECT fn_dat_lich_pt(%L, %L, %L, %L, DATE '2026-07-21', TIME '08:30', TIME '09:30')$q$,
                                 b.MaHV, b.MaGoiDaMua, v_pt, v_cn));
        v := v || pg_temp.kq(g, 'Hội viên khác đặt trùng giờ cùng PT -> Overbooking bị chặn', 'LỖI 23P01', r, r LIKE 'LỖI 23P01%');

        r := pg_temp.chay(format($q$SELECT fn_dat_lich_pt(%L, %L, %L, %L, DATE '2026-07-21', TIME '10:00', TIME '11:00')$q$,
                                 b.MaHV, b.MaGoiDaMua, v_pt, v_cn_khac));
        v := v || pg_temp.kq(g, 'R2: đặt PT tại chi nhánh PT không được phân công -> bị chặn', 'LỖI 23514 (R2)', r,
                             r LIKE 'LỖI 23514%R2%');

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C2. R2 - PHÂN CÔNG KHÔNG CHỒNG NGÀY & THỦ TỤC ĐIỀU CHUYỂN NHÂN SỰ (VĐ5)
-- =============================================================================
DO $$
DECLARE
    v   JSONB := '[]';
    g   TEXT  := 'C. R2 Phân công / Điều chuyển';
    r   TEXT;
    n1  BIGINT; n2 BIGINT;
    c1  TEXT; c2 TEXT; v_cn TEXT; v_kt DATE;
BEGIN
    BEGIN
        r := pg_temp.chay($q$INSERT INTO PhanCong (MaPhanCong, MaNV, MaCN, NgayBatDau, NgayKetThuc)
                             VALUES ('PC_T3_TEST', 'NV016', 'CN01', DATE '2026-03-01', NULL)$q$);
        v := v || pg_temp.kq(g, 'Thêm đợt phân công chồng ngày cho NV016 -> bị chặn',
                             'LỖI 23P01 [ex_phancong_khongchong]', r, r LIKE 'LỖI 23P01 [ex_phancong_khongchong]%');

        r := pg_temp.chay($q$SELECT fn_dieu_chuyen_nhan_su('NV016', 'CN01', DATE '2026-08-01')$q$);
        SELECT NgayKetThuc INTO v_kt FROM PhanCong WHERE MaPhanCong = 'PC_NV016_03';
        SELECT COUNT(*), MAX(MaCN) INTO n1, c1 FROM PhanCong
         WHERE MaNV = 'NV016' AND daterange(NgayBatDau, NgayKetThuc, '[]') @> DATE '2026-07-31';
        SELECT COUNT(*), MAX(MaCN) INTO n2, c2 FROM PhanCong
         WHERE MaNV = 'NV016' AND daterange(NgayBatDau, NgayKetThuc, '[]') @> DATE '2026-08-01';
        SELECT MaCN INTO v_cn FROM NhanVien WHERE MaNV = 'NV016';
        v := v || pg_temp.kq(g, 'Điều chuyển NV016 CN09 -> CN01 từ 01/08/2026',
                             'đợt cũ đóng 2026-07-31; 31/07: 1 đợt CN09; 01/08: 1 đợt CN01; NhanVien.MaCN=CN01',
                             r || '; đóng ' || v_kt || '; 31/07: ' || n1 || ' ' || c1 || '; 01/08: ' || n2 || ' ' || c2 || '; MaCN=' || v_cn,
                             v_kt = DATE '2026-07-31' AND n1 = 1 AND c1 = 'CN09' AND n2 = 1 AND c2 = 'CN01' AND v_cn = 'CN01');

        r := pg_temp.chay($q$SELECT fn_dieu_chuyen_nhan_su('NV016', 'CN02', DATE '2026-08-01')$q$);
        v := v || pg_temp.kq(g, 'Điều chuyển lần 2 cùng ngày hiệu lực -> bị chặn', 'LỖI 23514', r, r LIKE 'LỖI 23514%');

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C3. R3 - THANH TOÁN IDEMPOTENT, TÍCH ĐIỂM QT08, NÂNG HẠNG, TRỪ KHO (VĐ4)
-- =============================================================================
DO $$
DECLARE
    v      JSONB := '[]';
    g      TEXT  := 'C. R3 Thanh toán & Hạng';
    v_hd   HoaDon%ROWTYPE;
    v_hd2  HoaDon%ROWTYPE;
    v_d0   INTEGER; v_d1 INTEGER; v_d2 INTEGER;
    v_ton0 BIGINT; v_ton1 BIGINT; v_sl BIGINT;
    v_gdm0 BIGINT; v_gdm1 BIGINT; v_dv BIGINT;
    n      BIGINT;
    r      TEXT;
    v_h0   TEXT; v_h1 TEXT;
BEGIN
    BEGIN
        -- Hóa đơn chờ thanh toán đủ điều kiện (lô còn tồn, còn hạn, khuyến mãi còn lượt)
        SELECT hd.* INTO v_hd FROM HoaDon hd
        WHERE hd.TrangThai = 'Chờ thanh toán'
          AND NOT EXISTS (SELECT 1 FROM ThanhToan t WHERE t.MaHD = hd.MaHD)
          AND hd.MaKM IS NULL
          AND EXISTS (SELECT 1 FROM ChiTietHoaDon ct WHERE ct.MaHD = hd.MaHD AND ct.MaLo IS NOT NULL)
          AND NOT EXISTS (SELECT 1 FROM ChiTietHoaDon ct
                          JOIN LoHang lo ON lo.MaLo = ct.MaLo
                          LEFT JOIN TonKhoTheoLo tk ON tk.MaCN = hd.MaCN AND tk.MaLo = ct.MaLo
                          WHERE ct.MaHD = hd.MaHD
                            AND (tk.SoLuongTon IS NULL OR tk.SoLuongTon < ct.SoLuong OR lo.MaSP <> ct.MaSPDV
                                 OR (lo.HanSuDung IS NOT NULL AND lo.HanSuDung < hd.NgayLap::DATE)))
        ORDER BY hd.MaHD LIMIT 1;

        SELECT TongDiem INTO v_d0 FROM HoiVien WHERE MaHV = v_hd.MaHV;
        SELECT COALESCE(SUM(tk.SoLuongTon), 0), COALESCE(SUM(ct.SoLuong), 0) INTO v_ton0, v_sl
        FROM ChiTietHoaDon ct JOIN TonKhoTheoLo tk ON tk.MaCN = v_hd.MaCN AND tk.MaLo = ct.MaLo
        WHERE ct.MaHD = v_hd.MaHD;
        SELECT COUNT(*) INTO v_gdm0 FROM GoiDaMua WHERE MaHD = v_hd.MaHD;
        SELECT COALESCE(SUM(ct.SoLuong), 0) INTO v_dv FROM ChiTietHoaDon ct
        JOIN SanPhamDichVu s ON s.MaSPDV = ct.MaSPDV AND s.Loai = 'DichVu' WHERE ct.MaHD = v_hd.MaHD;

        r := pg_temp.chay(format($q$SELECT o_ketqua || ' +' || o_diemcong || ' điểm' FROM
             fn_thanh_toan(%L, %s, 'VNPAY', 'GD_T3_TEST', %L::TIMESTAMP)$q$,
             v_hd.MaHD, v_hd.TongHoaDonKhuyenMai, v_hd.NgayLap + INTERVAL '10 minutes'));
        SELECT TongDiem INTO v_d1 FROM HoiVien WHERE MaHV = v_hd.MaHV;
        v := v || pg_temp.kq(g, 'Thanh toán lần 1 ' || v_hd.MaHD || ' (' || v_hd.TongHoaDonKhuyenMai || ' đ)',
                             'THANH_CONG; TongDiem tăng FLOOR(SoTien/100000)=' || FLOOR(v_hd.TongHoaDonKhuyenMai / 100000),
                             r || '; ' || v_d0 || ' -> ' || v_d1,
                             r LIKE 'THANH_CONG%' AND v_d1 - v_d0 = FLOOR(v_hd.TongHoaDonKhuyenMai / 100000));

        SELECT COALESCE(SUM(tk.SoLuongTon), 0) INTO v_ton1
        FROM ChiTietHoaDon ct JOIN TonKhoTheoLo tk ON tk.MaCN = v_hd.MaCN AND tk.MaLo = ct.MaLo
        WHERE ct.MaHD = v_hd.MaHD;
        SELECT COUNT(*) INTO v_gdm1 FROM GoiDaMua WHERE MaHD = v_hd.MaHD;
        v := v || pg_temp.kq(g, 'R5: trừ tồn lô đúng số lượng + cấp gói dịch vụ "Chưa kích hoạt"',
                             'tồn giảm ' || v_sl || '; +' || v_dv || ' gói',
                             'tồn ' || v_ton0 || ' -> ' || v_ton1 || '; gói ' || v_gdm0 || ' -> ' || v_gdm1,
                             v_ton0 - v_ton1 = v_sl AND v_gdm1 - v_gdm0 = v_dv);

        r := pg_temp.chay(format($q$SELECT o_ketqua FROM fn_thanh_toan(%L, %s, 'VNPAY', 'GD_T3_TEST', %L::TIMESTAMP)$q$,
             v_hd.MaHD, v_hd.TongHoaDonKhuyenMai, v_hd.NgayLap + INTERVAL '11 minutes'));
        SELECT TongDiem INTO v_d2 FROM HoiVien WHERE MaHV = v_hd.MaHV;
        SELECT COUNT(*) INTO n FROM ThanhToan WHERE MaHD = v_hd.MaHD;
        v := v || pg_temp.kq(g, 'Gửi lại tín hiệu thanh toán cùng MaHD -> idempotent',
                             'DA_THANH_TOAN_TRUOC; điểm giữ ' || v_d1 || '; 1 ThanhToan',
                             r || '; điểm ' || v_d2 || '; ' || n || ' ThanhToan',
                             r = 'DA_THANH_TOAN_TRUOC' AND v_d2 = v_d1 AND n = 1);

        -- Sai số tiền thực thu
        SELECT hd.* INTO v_hd2 FROM HoaDon hd
        WHERE hd.TrangThai = 'Chờ thanh toán' AND hd.MaHD <> v_hd.MaHD ORDER BY hd.MaHD LIMIT 1;
        r := pg_temp.chay(format($q$SELECT o_ketqua FROM fn_thanh_toan(%L, %s, 'Tiền mặt')$q$,
                                 v_hd2.MaHD, v_hd2.TongHoaDonKhuyenMai - 1000));
        v := v || pg_temp.kq(g, 'Thực thu khác tổng sau khuyến mãi -> bị chặn', 'LỖI 23514 (R3)', r, r LIKE 'LỖI 23514%R3%');

        -- Hóa đơn đã hủy
        SELECT MaHD INTO r FROM HoaDon WHERE TrangThai = 'Đã hủy' ORDER BY MaHD LIMIT 1;
        r := pg_temp.chay(format($q$SELECT o_ketqua FROM fn_thanh_toan(%L, (SELECT TongHoaDonKhuyenMai FROM HoaDon WHERE MaHD = %L), 'Thẻ')$q$, r, r));
        v := v || pg_temp.kq(g, 'Thanh toán hóa đơn "Đã hủy" -> bị chặn', 'LỖI 23514', r, r LIKE 'LỖI 23514%');

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;

    -- Ca nâng hạng: hội viên vượt ngưỡng hạng kế tiếp sau thanh toán
    BEGIN
        SELECT hd.* INTO v_hd FROM HoaDon hd
        JOIN HoiVien hv ON hv.MaHV = hd.MaHV
        JOIN HangHoiVien h ON h.MaHang = hv.MaHangHienTai
        WHERE hd.TrangThai = 'Chờ thanh toán'
          AND NOT EXISTS (SELECT 1 FROM ThanhToan t WHERE t.MaHD = hd.MaHD)
          AND hd.MaKM IS NULL
          AND NOT EXISTS (SELECT 1 FROM ChiTietHoaDon ct
                          JOIN LoHang lo ON lo.MaLo = ct.MaLo
                          LEFT JOIN TonKhoTheoLo tk ON tk.MaCN = hd.MaCN AND tk.MaLo = ct.MaLo
                          WHERE ct.MaHD = hd.MaHD
                            AND (tk.SoLuongTon IS NULL OR tk.SoLuongTon < ct.SoLuong
                                 OR (lo.HanSuDung IS NOT NULL AND lo.HanSuDung < hd.NgayLap::DATE)))
          AND EXISTS (SELECT 1 FROM HangHoiVien n2 WHERE n2.DiemToiThieu > h.DiemToiThieu
                        AND n2.DiemToiThieu <= hv.TongDiem + FLOOR(hd.TongHoaDonKhuyenMai / 100000))
          AND NOT EXISTS (SELECT 1 FROM LichSuHang ls JOIN HangHoiVien n3 ON n3.MaHang = ls.MaHang
                          WHERE ls.MaHV = hv.MaHV AND n3.DiemToiThieu > h.DiemToiThieu)
        ORDER BY hd.MaHD LIMIT 1;

        IF v_hd.MaHD IS NULL THEN
            v := v || pg_temp.kq(g, 'Nâng hạng khi vượt ngưỡng', 'có dữ liệu mẫu', 'Không tìm thấy ca phù hợp', FALSE);
        ELSE
            SELECT MaHangHienTai INTO v_h0 FROM HoiVien WHERE MaHV = v_hd.MaHV;
            r := pg_temp.chay(format($q$SELECT o_ketqua || ' -> ' || o_mahang FROM
                 fn_thanh_toan(%L, %s, 'Thẻ', NULL, %L::TIMESTAMP)$q$,
                 v_hd.MaHD, v_hd.TongHoaDonKhuyenMai, v_hd.NgayLap + INTERVAL '5 minutes'));
            SELECT MaHangHienTai INTO v_h1 FROM HoiVien WHERE MaHV = v_hd.MaHV;
            SELECT COUNT(*) INTO n FROM LichSuHang WHERE MaHV = v_hd.MaHV AND MaHang = v_h1;
            v := v || pg_temp.kq(g, 'Vượt ngưỡng điểm -> chỉ nâng hạng + ghi LichSuHang (' || v_hd.MaHV || ')',
                                 'hạng cao hơn ' || v_h0 || '; có dòng LichSuHang',
                                 r || '; hạng ' || v_h0 || ' -> ' || v_h1 || '; LichSuHang=' || n,
                                 v_h1 > v_h0 AND n = 1);
        END IF;
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến (nâng hạng)', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C4. R4 - CHECK-IN / CHECK-OUT, QUYỀN GÓI, TRANH CHỖ LỚP (QT05, QT06)
-- =============================================================================
DO $$
DECLARE
    v     JSONB := '[]';
    g     TEXT  := 'C. R4 Check-in & Lớp';
    a     RECORD; e RECORD; k RECORD; p1 RECORD; p2 RECORD;
    r     TEXT; r2 TEXT;
    v_ma  TEXT;
    v_b0  INTEGER; v_b1 INTEGER;
    v_lc  TIMESTAMP;
    n0    INTEGER; n1 INTEGER; n2 INTEGER; n_ct INTEGER;
BEGIN
    BEGIN
        -- Gói Gym tính lượt còn hiệu lực ngày 30/06/2026
        SELECT g2.MaGoiDaMua, g2.MaHV, g2.SoBuoiConLai INTO a
        FROM GoiDaMua g2 JOIN ThoiHanDichVu d ON d.MaDV = g2.MaDV
        WHERE d.HinhThucSuDung = 'Gym tự tập' AND g2.TrangThai = 'Đang dùng' AND g2.SoBuoiConLai > 1
          AND g2.NgayKichHoat <= DATE '2026-06-30' AND (g2.NgayHetHan IS NULL OR g2.NgayHetHan >= DATE '2026-06-30')
        ORDER BY g2.MaGoiDaMua LIMIT 1;

        r := pg_temp.chay(format($q$SELECT o_macheckin FROM fn_checkin(%L, 'CN01', %L, NULL, 'QR_GATE_CN01_01',
                                    NULL, NULL, TIMESTAMP '2026-06-30 21:30')$q$, a.MaHV, a.MaGoiDaMua));
        v_ma := r;
        SELECT SoBuoiConLai INTO v_b1 FROM GoiDaMua WHERE MaGoiDaMua = a.MaGoiDaMua;
        SELECT LanCheckInCuoi INTO v_lc FROM HoiVien WHERE MaHV = a.MaHV;
        SELECT COUNT(*) INTO n_ct FROM ChiTietSuDungDichVu WHERE MaCheckIn = v_ma;
        v := v || pg_temp.kq(g, 'Check-in hợp lệ gói ' || a.MaGoiDaMua || ' (ghi CheckInKey + CheckIn + CTSD)',
                             'CI mới; SoBuoiConLai ' || a.SoBuoiConLai || '->' || (a.SoBuoiConLai - 1) || '; 1 CTSD; LanCheckInCuoi=21:30',
                             r || '; SoBuoiConLai=' || v_b1 || '; CTSD=' || n_ct || '; ' || v_lc,
                             r LIKE 'CI%' AND v_b1 = a.SoBuoiConLai - 1 AND n_ct = 1
                             AND v_lc = TIMESTAMP '2026-06-30 21:30');

        r := pg_temp.chay(format($q$SELECT fn_checkout(%L, TIMESTAMP '2026-06-30 22:40')::TEXT$q$, v_ma));
        r2 := pg_temp.chay(format($q$SELECT fn_checkout(%L, TIMESTAMP '2026-06-30 22:50')::TEXT$q$, v_ma));
        v := v || pg_temp.kq(g, 'Check-out 1 lần OK, check-out lần 2 bị chặn', '2026-06-30 22:40:00 | LỖI 23514',
                             r || ' | ' || r2, r = '2026-06-30 22:40:00' AND r2 LIKE 'LỖI 23514%');

        -- Gói hết hạn
        SELECT g2.MaGoiDaMua, g2.MaHV INTO e FROM GoiDaMua g2 WHERE g2.TrangThai = 'Hết hạn' ORDER BY 1 LIMIT 1;
        r := pg_temp.chay(format($q$SELECT o_macheckin FROM fn_checkin(%L, 'CN01', %L, NULL, 'QR_GATE_CN01_01',
                                    NULL, NULL, TIMESTAMP '2026-06-30 21:35')$q$, e.MaHV, e.MaGoiDaMua));
        v := v || pg_temp.kq(g, 'Check-in bằng gói "Hết hạn" -> bị chặn', 'LỖI 23514 (R4)', r, r LIKE 'LỖI 23514%R4%');

        -- Gói của người khác
        r := pg_temp.chay(format($q$SELECT o_macheckin FROM fn_checkin('HV00001', 'CN01', %L, NULL, 'QR_GATE_CN01_01',
                                    NULL, NULL, TIMESTAMP '2026-06-30 21:40')$q$, a.MaGoiDaMua));
        v := v || pg_temp.kq(g, 'Check-in bằng gói không đúng chủ -> bị chặn', 'LỖI 23514 (R4)', r, r LIKE 'LỖI 23514%R4%');

        -- Tranh chỗ cuối cùng của lớp
        SELECT l.MaLopHoc, l.MaDV, l.SoLuongDaDangKy INTO k
        FROM LopHoc l WHERE l.NgayKetThuc >= DATE '2026-06-30' ORDER BY l.MaLopHoc LIMIT 1;
        SELECT g2.MaGoiDaMua, g2.MaHV INTO p1 FROM GoiDaMua g2 JOIN HoiVien hv ON hv.MaHV = g2.MaHV
        WHERE g2.MaDV = k.MaDV AND g2.TrangThai = 'Đang dùng' AND g2.NgayKichHoat <= DATE '2026-06-30'
          AND g2.NgayHetHan >= DATE '2026-06-30'
          AND NOT EXISTS (SELECT 1 FROM ChiTietLopHoc c WHERE c.MaLopHoc = k.MaLopHoc AND c.MaHV = g2.MaHV AND c.TrangThai = 'Đang học')
        ORDER BY g2.MaGoiDaMua LIMIT 1;
        SELECT g2.MaGoiDaMua, g2.MaHV INTO p2 FROM GoiDaMua g2 JOIN HoiVien hv ON hv.MaHV = g2.MaHV
        WHERE g2.MaDV = k.MaDV AND g2.TrangThai = 'Đang dùng' AND g2.NgayKichHoat <= DATE '2026-06-30'
          AND g2.NgayHetHan >= DATE '2026-06-30' AND g2.MaHV <> p1.MaHV
          AND NOT EXISTS (SELECT 1 FROM ChiTietLopHoc c WHERE c.MaLopHoc = k.MaLopHoc AND c.MaHV = g2.MaHV AND c.TrangThai = 'Đang học')
        ORDER BY g2.MaGoiDaMua LIMIT 1;

        UPDATE LopHoc SET SoLuongToiDa = SoLuongDaDangKy + 1 WHERE MaLopHoc = k.MaLopHoc;   -- còn đúng 1 chỗ
        n0 := k.SoLuongDaDangKy;
        r  := pg_temp.chay(format($q$SELECT fn_dang_ky_lop(%L, %L, DATE '2026-06-30')$q$, k.MaLopHoc, p1.MaGoiDaMua));
        r2 := pg_temp.chay(format($q$SELECT fn_dang_ky_lop(%L, %L, DATE '2026-06-30')$q$, k.MaLopHoc, p2.MaGoiDaMua));
        SELECT SoLuongDaDangKy INTO n1 FROM LopHoc WHERE MaLopHoc = k.MaLopHoc;
        v := v || pg_temp.kq(g, 'Lớp ' || k.MaLopHoc || ' còn 1 chỗ: người 1 OK, người 2 bị chặn',
                             'DKxxxxxx | LỖI 23514 (đủ chỗ) | SoLuongDaDangKy=' || (n0 + 1),
                             r || ' | ' || left(r2, 60) || ' | ' || n1,
                             r LIKE 'DK%' AND r2 LIKE 'LỖI 23514%đủ chỗ%' AND n1 = n0 + 1);

        r2 := pg_temp.chay(format($q$SELECT fn_huy_dang_ky_lop(%L)::TEXT$q$, r));
        SELECT SoLuongDaDangKy INTO n2 FROM LopHoc WHERE MaLopHoc = k.MaLopHoc;
        SELECT COUNT(*) INTO n_ct FROM LopHoc lh
        LEFT JOIN (SELECT MaLopHoc, COUNT(*) c FROM ChiTietLopHoc WHERE TrangThai IN ('Đang học', 'Hoàn thành')
                   GROUP BY MaLopHoc) d ON d.MaLopHoc = lh.MaLopHoc
        WHERE lh.SoLuongDaDangKy <> COALESCE(d.c, 0);
        v := v || pg_temp.kq(g, 'Hủy chỗ -> SoLuongDaDangKy giảm, bộ đếm khớp ChiTietLopHoc (kiểm tra 10)',
                             'SoLuongDaDangKy=' || n0 || '; lệch=0', 'SoLuongDaDangKy=' || n2 || '; lệch=' || n_ct,
                             n2 = n0 AND n_ct = 0);

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C5. R5 - ĐIỀU CHUYỂN KHO THEO LÔ: thiếu tồn -> ROLLBACK NGUYÊN TỬ cả phiếu
-- =============================================================================
DO $$
DECLARE
    v      JSONB := '[]';
    g      TEXT  := 'C. R5 Kho theo lô';
    l1     RECORD; l2 RECORD;
    r      TEXT;
    n_p0   BIGINT; n_p1 BIGINT;
    t1a    INTEGER; t1b INTEGER; t2a INTEGER; t2b INTEGER;
    v_lech BIGINT;
BEGIN
    BEGIN
        SELECT tk.MaLo, tk.SoLuongTon INTO l1 FROM TonKhoTheoLo tk JOIN LoHang lo ON lo.MaLo = tk.MaLo
        WHERE tk.MaCN = 'CN01' AND tk.SoLuongTon >= 10 AND (lo.HanSuDung IS NULL OR lo.HanSuDung >= DATE '2026-06-30')
        ORDER BY tk.MaLo LIMIT 1;
        SELECT tk.MaLo, tk.SoLuongTon INTO l2 FROM TonKhoTheoLo tk JOIN LoHang lo ON lo.MaLo = tk.MaLo
        WHERE tk.MaCN = 'CN01' AND tk.SoLuongTon >= 10 AND (lo.HanSuDung IS NULL OR lo.HanSuDung >= DATE '2026-06-30')
          AND tk.MaLo > l1.MaLo
        ORDER BY tk.MaLo LIMIT 1;
        SELECT COUNT(*) INTO n_p0 FROM PhieuDieuChuyen;

        -- Phiếu 2 dòng: dòng 1 hợp lệ, dòng 2 vượt tồn -> toàn bộ phải hủy
        r := pg_temp.chay(format($q$SELECT fn_dieu_chuyen_kho('CN01', 'CN02', 'NV004', DATE '2026-06-30',
             jsonb_build_array(jsonb_build_object('MaLo', %L, 'SoLuong', 5), jsonb_build_object('MaLo', %L, 'SoLuong', %s)))$q$,
             l1.MaLo, l2.MaLo, l2.SoLuongTon + 1));
        SELECT COUNT(*) INTO n_p1 FROM PhieuDieuChuyen;
        SELECT SoLuongTon INTO t1a FROM TonKhoTheoLo WHERE MaCN = 'CN01' AND MaLo = l1.MaLo;
        v := v || pg_temp.kq(g, 'Phiếu có 1 dòng thiếu tồn -> hủy cả phiếu (dòng hợp lệ cũng không trừ)',
                             'LỖI 23514; số phiếu giữ ' || n_p0 || '; tồn ' || l1.MaLo || ' giữ ' || l1.SoLuongTon,
                             left(r, 70) || '; phiếu ' || n_p1 || '; tồn ' || t1a,
                             r LIKE 'LỖI 23514%R5%' AND n_p1 = n_p0 AND t1a = l1.SoLuongTon);

        -- Phiếu hợp lệ
        SELECT COALESCE((SELECT SoLuongTon FROM TonKhoTheoLo WHERE MaCN = 'CN02' AND MaLo = l1.MaLo), 0) INTO t2a;
        r := pg_temp.chay(format($q$SELECT fn_dieu_chuyen_kho('CN01', 'CN02', 'NV004', DATE '2026-06-30',
             jsonb_build_array(jsonb_build_object('MaLo', %L, 'SoLuong', 5)))$q$, l1.MaLo));
        SELECT SoLuongTon INTO t1b FROM TonKhoTheoLo WHERE MaCN = 'CN01' AND MaLo = l1.MaLo;
        SELECT SoLuongTon INTO t2b FROM TonKhoTheoLo WHERE MaCN = 'CN02' AND MaLo = l1.MaLo;
        v := v || pg_temp.kq(g, 'Phiếu hợp lệ 5 đơn vị CN01 -> CN02',
                             'DCxxxxx; CN01 ' || l1.SoLuongTon || '->' || (l1.SoLuongTon - 5) || '; CN02 ' || t2a || '->' || (t2a + 5),
                             r || '; CN01 ' || t1b || '; CN02 ' || t2b,
                             r LIKE 'DC%' AND t1b = l1.SoLuongTon - 5 AND t2b = t2a + 5);

        -- Sổ cái tồn kho (kiểm tra 06 của sql/07) vẫn cân bằng
        WITH ledger AS (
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
            WHERE ct.MaLo IS NOT NULL AND hd.TrangThai = 'Đã thanh toán'),
        e AS (SELECT MaCN, MaLo, SUM(delta) AS ton FROM ledger GROUP BY MaCN, MaLo)
        SELECT COUNT(*) INTO v_lech
        FROM e FULL OUTER JOIN TonKhoTheoLo tk ON tk.MaCN = e.MaCN AND tk.MaLo = e.MaLo
        WHERE COALESCE(tk.SoLuongTon, -1) < 0 OR COALESCE(tk.SoLuongTon, 0) <> COALESCE(e.ton, 0);
        v := v || pg_temp.kq(g, 'Sổ cái tồn kho sau điều chuyển (kiểm tra 06)', '0', v_lech::TEXT, v_lech = 0);

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C6. R6 - ĐÁNH GIÁ PT HỢP LỆ (UNIQUE partial + Trigger)
-- =============================================================================
DO $$
DECLARE
    v   JSONB := '[]';
    g   TEXT  := 'C. R6 Đánh giá PT';
    d   RECORD; c RECORD; rr RECORD;
    r   TEXT;
BEGIN
    BEGIN
        SELECT * INTO d FROM LichHen WHERE TrangThai = 'Đã đặt' ORDER BY MaLichHen LIMIT 1;
        r := pg_temp.chay(format($q$INSERT INTO DanhGiaHLV (MaDanhGia, MaHV, MaHLV, MaLichHen, DiemDanhGia)
                                    VALUES ('DG_T3_T1', %L, %L, %L, 5)$q$, d.MaHV, d.MaPT, d.MaLichHen));
        v := v || pg_temp.kq(g, 'Đánh giá lịch "Đã đặt" (chưa hoàn thành) -> bị chặn', 'LỖI 23514 (R6)', r, r LIKE 'LỖI 23514%R6%');

        SELECT l.* INTO c FROM LichHen l
        WHERE l.TrangThai = 'Đã hoàn thành'
          AND NOT EXISTS (SELECT 1 FROM DanhGiaHLV x WHERE x.MaLichHen = l.MaLichHen)
        ORDER BY l.MaLichHen LIMIT 1;
        r := pg_temp.chay(format($q$INSERT INTO DanhGiaHLV (MaDanhGia, MaHV, MaHLV, MaLichHen, DiemDanhGia)
                                    VALUES ('DG_T3_T2', %L, 'NV001', %L, 5)$q$, c.MaHV, c.MaLichHen));
        v := v || pg_temp.kq(g, 'Đánh giá sai HLV của lịch -> bị chặn', 'LỖI 23514 (R6)', r, r LIKE 'LỖI 23514%R6%');

        r := pg_temp.chay(format($q$INSERT INTO DanhGiaHLV (MaDanhGia, MaHV, MaHLV, MaLichHen, DiemDanhGia)
                                    VALUES ('DG_T3_T3', %L, %L, %L, 4)$q$, c.MaHV, c.MaPT, c.MaLichHen));
        v := v || pg_temp.kq(g, 'Đánh giá hợp lệ lịch đã hoàn thành', 'OK', r, r = 'OK');

        r := pg_temp.chay(format($q$INSERT INTO DanhGiaHLV (MaDanhGia, MaHV, MaHLV, MaLichHen, DiemDanhGia)
                                    VALUES ('DG_T3_T4', %L, %L, %L, 1)$q$, c.MaHV, c.MaPT, c.MaLichHen));
        v := v || pg_temp.kq(g, 'Đánh giá lần 2 cùng 1 lịch -> bị chặn', 'LỖI 23505 (trùng)', r, r LIKE 'LỖI 23505%');

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- C7. CHỐT HOA HỒNG (QT09): chốt lại kỳ 06/2026 phải khớp BangHoaHong hiện có
-- =============================================================================
DO $$
DECLARE
    v    JSONB := '[]';
    g    TEXT  := 'C. Chốt hoa hồng';
    n0   BIGINT; n1 BIGINT; n_lech BIGINT; s0 NUMERIC; s1 NUMERIC;
BEGIN
    BEGIN
        SELECT COUNT(*), SUM(TongHoaHong) INTO n0, s0 FROM BangHoaHong WHERE Thang = 6 AND Nam = 2026;
        CREATE TEMP TABLE IF NOT EXISTS t3_hh_truoc AS SELECT * FROM BangHoaHong WHERE FALSE;
        TRUNCATE t3_hh_truoc;
        INSERT INTO t3_hh_truoc SELECT * FROM BangHoaHong WHERE Thang = 6 AND Nam = 2026;

        SELECT COUNT(*), SUM(o_tonghoahong) INTO n1, s1 FROM fn_chot_hoa_hong(6, 2026);
        SELECT COUNT(*) INTO n_lech FROM (
            (SELECT MaHLV, MaCN, SoBuoiHoanThanh, TongHoaHong FROM t3_hh_truoc
             EXCEPT ALL
             SELECT MaHLV, MaCN, SoBuoiHoanThanh, TongHoaHong FROM BangHoaHong WHERE Thang = 6 AND Nam = 2026)
            UNION ALL
            (SELECT MaHLV, MaCN, SoBuoiHoanThanh, TongHoaHong FROM BangHoaHong WHERE Thang = 6 AND Nam = 2026
             EXCEPT ALL
             SELECT MaHLV, MaCN, SoBuoiHoanThanh, TongHoaHong FROM t3_hh_truoc)) x;
        v := v || pg_temp.kq(g, 'fn_chot_hoa_hong(6, 2026) tái lập đúng bảng chốt',
                             n0 || ' dòng, tổng ' || s0 || ', lệch 0',
                             n1 || ' dòng, tổng ' || s1 || ', lệch ' || n_lech,
                             n0 = n1 AND s0 = s1 AND n_lech = 0);
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

-- =============================================================================
-- D. MATERIALIZED VIEW: KHỚP ĐA TẬP KẾT QUẢ VỚI SQL GỐC T1 (EXCEPT ALL hai chiều)
--    KB7, KB8, KB9 so toàn bộ xếp hạng (bỏ LIMIT) để tránh lệch do đồng hạng.
-- =============================================================================
DO $$
DECLARE
    v  JSONB := '[]';
    g  TEXT  := 'D. MV khớp SQL gốc';
    n  BIGINT; m BIGINT;
    r  TEXT;
BEGIN
    -- KB5
    WITH goc AS (
        SELECT cn.MaCN, cn.TenCN, EXTRACT(HOUR FROM ci.ThoiGianVao)::INT AS KhungGio,
               COUNT(ci.MaCheckIn) AS TongLuot, COUNT(DISTINCT ci.ThoiGianVao::DATE) AS SoNgay,
               ROUND(COUNT(ci.MaCheckIn)::NUMERIC / NULLIF(COUNT(DISTINCT ci.ThoiGianVao::DATE) * sc.TongSucChua, 0) * 100, 2) AS TyLe
        FROM CheckIn ci
        JOIN ChiNhanh cn ON cn.MaCN = ci.MaCN
        JOIN (SELECT MaCN, SUM(SucChua) AS TongSucChua FROM PhongTap GROUP BY MaCN) sc ON sc.MaCN = ci.MaCN
        WHERE ci.ThoiGianVao >= TIMESTAMP '2026-01-01' AND ci.ThoiGianVao < TIMESTAMP '2026-07-01'
        GROUP BY cn.MaCN, cn.TenCN, EXTRACT(HOUR FROM ci.ThoiGianVao), sc.TongSucChua),
    mv AS (
        SELECT cn.MaCN, cn.TenCN, m.KhungGio, SUM(m.SoLuot) AS TongLuot, COUNT(*) AS SoNgay,
               ROUND(SUM(m.SoLuot)::NUMERIC / NULLIF(COUNT(*) * sc.TongSucChua, 0) * 100, 2) AS TyLe
        FROM mv_kb5_checkin_gio_cn m
        JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
        JOIN (SELECT MaCN, SUM(SucChua) AS TongSucChua FROM PhongTap GROUP BY MaCN) sc ON sc.MaCN = m.MaCN
        WHERE m.Ngay >= DATE '2026-01-01' AND m.Ngay < DATE '2026-07-01'
        GROUP BY cn.MaCN, cn.TenCN, m.KhungGio, sc.TongSucChua)
    SELECT (SELECT COUNT(*) FROM goc),
           (SELECT COUNT(*) FROM ((SELECT * FROM goc EXCEPT ALL SELECT * FROM mv)
                                  UNION ALL (SELECT * FROM mv EXCEPT ALL SELECT * FROM goc)) x)
    INTO n, m;
    v := v || pg_temp.kq(g, 'KB5 qua mv_kb5_checkin_gio_cn', n || ' dòng, lệch 0', n || ' dòng, lệch ' || m, m = 0 AND n > 0);

    -- KB6
    WITH goc AS (
        SELECT cn.MaCN, cn.TenCN, DATE_TRUNC('month', tt.ThoiGian)::DATE AS Thang, COUNT(hd.MaHD) AS SoHD,
               SUM(hd.TongHoaDonGoc) AS Goc, SUM(hd.TongHoaDonGoc - hd.TongHoaDonKhuyenMai) AS Giam, SUM(tt.SoTien) AS Thu
        FROM HoaDon hd JOIN ThanhToan tt ON tt.MaHD = hd.MaHD JOIN ChiNhanh cn ON cn.MaCN = hd.MaCN
        WHERE tt.TrangThai = 'Thành Công'
          AND tt.ThoiGian >= TIMESTAMP '2025-07-01' AND tt.ThoiGian < TIMESTAMP '2026-07-01'
        GROUP BY cn.MaCN, cn.TenCN, DATE_TRUNC('month', tt.ThoiGian)),
    mv AS (
        SELECT cn.MaCN, cn.TenCN, DATE_TRUNC('month', m.Ngay)::DATE AS Thang, SUM(m.SoHoaDon) AS SoHD,
               SUM(m.TongGoc) AS Goc, SUM(m.TongGiamGia) AS Giam, SUM(m.DoanhThuThucThu) AS Thu
        FROM mv_kb6_doanhthu_ngay_cn m JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
        WHERE m.Ngay >= DATE '2025-07-01' AND m.Ngay < DATE '2026-07-01'
        GROUP BY cn.MaCN, cn.TenCN, DATE_TRUNC('month', m.Ngay))
    SELECT (SELECT COUNT(*) FROM goc),
           (SELECT COUNT(*) FROM ((SELECT * FROM goc EXCEPT ALL SELECT * FROM mv)
                                  UNION ALL (SELECT * FROM mv EXCEPT ALL SELECT * FROM goc)) x)
    INTO n, m;
    v := v || pg_temp.kq(g, 'KB6 qua mv_kb6_doanhthu_ngay_cn', n || ' dòng, lệch 0', n || ' dòng, lệch ' || m, m = 0 AND n > 0);

    -- KB7 (toàn bộ xếp hạng)
    WITH goc AS (
        SELECT dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai, SUM(ct.SoLuong) AS SL,
               SUM(ct.SoLuong * ct.DonGia) AS DT, COUNT(DISTINCT hd.MaHD) AS SoHD
        FROM ChiTietHoaDon ct JOIN HoaDon hd ON hd.MaHD = ct.MaHD JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
        JOIN SanPhamDichVu sp ON sp.MaSPDV = ct.MaSPDV JOIN DanhMuc dm ON dm.MaDanhMuc = sp.MaDanhMuc
        WHERE tt.TrangThai = 'Thành Công'
          AND tt.ThoiGian >= TIMESTAMP '2026-01-01' AND tt.ThoiGian < TIMESTAMP '2026-07-01'
        GROUP BY dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai),
    mv AS (
        SELECT dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai, SUM(m.TongSoLuong) AS SL,
               SUM(m.TongDoanhThuGoc) AS DT, SUM(m.SoHoaDon) AS SoHD
        FROM mv_kb7_banhang_ngay_cn_spdv m JOIN SanPhamDichVu sp ON sp.MaSPDV = m.MaSPDV
        JOIN DanhMuc dm ON dm.MaDanhMuc = sp.MaDanhMuc
        WHERE m.Ngay >= DATE '2026-01-01' AND m.Ngay < DATE '2026-07-01'
        GROUP BY dm.TenDanhMuc, sp.MaSPDV, sp.TenSPDV, sp.Loai)
    SELECT (SELECT COUNT(*) FROM goc),
           (SELECT COUNT(*) FROM ((SELECT * FROM goc EXCEPT ALL SELECT * FROM mv)
                                  UNION ALL (SELECT * FROM mv EXCEPT ALL SELECT * FROM goc)) x)
    INTO n, m;
    v := v || pg_temp.kq(g, 'KB7 qua mv_kb7_banhang_ngay_cn_spdv (toàn bộ xếp hạng)', n || ' dòng, lệch 0',
                         n || ' dòng, lệch ' || m, m = 0 AND n > 0);

    -- KB8 (toàn bộ, bỏ LIMIT 30)
    WITH goc AS (
        SELECT nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, COUNT(lh.MaLichHen) AS SoBuoi, nv.MucHoaHongBuoi,
               COUNT(lh.MaLichHen) * COALESCE(nv.MucHoaHongBuoi, 0) AS HH,
               ROUND(AVG(dg.DiemDanhGia), 2) AS DiemTB, COUNT(dg.MaDanhGia) AS SoDG
        FROM LichHen lh JOIN NhanVien nv ON nv.MaNV = lh.MaPT
        JOIN PhanCong pc ON pc.MaNV = lh.MaPT AND pc.MaCN = lh.MaCN AND lh.NgayTap >= pc.NgayBatDau
                        AND (pc.NgayKetThuc IS NULL OR lh.NgayTap <= pc.NgayKetThuc)
        JOIN ChiNhanh cn ON cn.MaCN = pc.MaCN
        LEFT JOIN DanhGiaHLV dg ON dg.MaLichHen = lh.MaLichHen
        WHERE lh.TrangThai = 'Đã hoàn thành' AND lh.NgayTap >= DATE '2026-01-01' AND lh.NgayTap <= DATE '2026-06-30'
        GROUP BY nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, nv.MucHoaHongBuoi),
    mv AS (
        SELECT nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, SUM(m.SoBuoiHoanThanh) AS SoBuoi, nv.MucHoaHongBuoi,
               SUM(m.SoBuoiHoanThanh) * COALESCE(nv.MucHoaHongBuoi, 0) AS HH,
               ROUND(SUM(m.TongDiemDanhGia)::NUMERIC / NULLIF(SUM(m.SoLuotDanhGia), 0), 2) AS DiemTB,
               SUM(m.SoLuotDanhGia) AS SoDG
        FROM mv_kb8_hoahong_thang_cn_pt m JOIN NhanVien nv ON nv.MaNV = m.MaPT JOIN ChiNhanh cn ON cn.MaCN = m.MaCN
        WHERE m.Thang >= DATE '2026-01-01' AND m.Thang <= DATE '2026-06-01'
        GROUP BY nv.MaNV, nv.TenNV, cn.MaCN, cn.TenCN, nv.MucHoaHongBuoi)
    SELECT (SELECT COUNT(*) FROM goc),
           (SELECT COUNT(*) FROM ((SELECT * FROM goc EXCEPT ALL SELECT * FROM mv)
                                  UNION ALL (SELECT * FROM mv EXCEPT ALL SELECT * FROM goc)) x)
    INTO n, m;
    v := v || pg_temp.kq(g, 'KB8 qua mv_kb8_hoahong_thang_cn_pt (toàn bộ)', n || ' dòng, lệch 0',
                         n || ' dòng, lệch ' || m, m = 0 AND n > 0);

    -- KB9 (cột suy diễn LanCheckInCuoi thay CTE MAX trên 500k CheckIn; bỏ LIMIT 100)
    WITH lc AS (SELECT MaHV, MAX(ThoiGianVao) AS LanCheckInCuoi FROM CheckIn GROUP BY MaHV),
    goc AS (
        SELECT hv.MaHV, gdm.MaGoiDaMua, gdm.NgayHetHan, lc.LanCheckInCuoi
        FROM HoiVien hv JOIN GoiDaMua gdm ON gdm.MaHV = hv.MaHV LEFT JOIN lc ON lc.MaHV = hv.MaHV
        WHERE gdm.TrangThai = 'Đang dùng'
          AND (gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
               OR lc.LanCheckInCuoi IS NULL OR lc.LanCheckInCuoi < TIMESTAMP '2026-05-31')),
    moi AS (
        SELECT hv.MaHV, gdm.MaGoiDaMua, gdm.NgayHetHan, hv.LanCheckInCuoi
        FROM HoiVien hv JOIN GoiDaMua gdm ON gdm.MaHV = hv.MaHV
        WHERE gdm.TrangThai = 'Đang dùng'
          AND (gdm.NgayHetHan BETWEEN DATE '2026-06-30' AND DATE '2026-07-14'
               OR hv.LanCheckInCuoi IS NULL OR hv.LanCheckInCuoi < TIMESTAMP '2026-05-31'))
    SELECT (SELECT COUNT(*) FROM goc),
           (SELECT COUNT(*) FROM ((SELECT * FROM goc EXCEPT ALL SELECT * FROM moi)
                                  UNION ALL (SELECT * FROM moi EXCEPT ALL SELECT * FROM goc)) x)
    INTO n, m;
    v := v || pg_temp.kq(g, 'KB9 qua cột suy diễn HoiVien.LanCheckInCuoi (toàn bộ)', n || ' dòng, lệch 0',
                         n || ' dòng, lệch ' || m, m = 0 AND n > 0);

    -- REFRESH CONCURRENTLY cả 4 MV
    SELECT string_agg(o_mv || '=' || o_so_dong, ', ') INTO r FROM fn_refresh_mv_bao_cao();
    v := v || pg_temp.kq(g, 'REFRESH MATERIALIZED VIEW CONCURRENTLY cả 4 MV', '4 MV làm mới thành công',
                         COALESCE(r, 'NULL'), r LIKE '%kb5%kb6%kb7%kb8%');

    PERFORM pg_temp.luu(v);
EXCEPTION WHEN OTHERS THEN
    PERFORM pg_temp.luu(v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE));
END $$;

-- =============================================================================
-- E. PHÂN QUYỀN: "đăng nhập thử" từng role bằng SET ROLE
-- =============================================================================
DO $$
DECLARE
    v     JSONB := '[]';
    g     TEXT  := 'E. Phân quyền';
    r     TEXT; r2 TEXT;
    a     RECORD;
    v_lh  TEXT; v_hd TEXT;
BEGIN
    -- LETAN CN01
    r := pg_temp.chay('SELECT COUNT(*) FROM HoiVien', 'tk_letan_cn01');
    v := v || pg_temp.kq(g, 'LETAN đọc trực tiếp bảng gốc HoiVien', 'LỖI 42501 (từ chối)', r, r LIKE 'LỖI 42501%');
    r := pg_temp.chay('SELECT CCCD FROM v_hoivien_co_ban LIMIT 1', 'tk_letan_cn01');
    v := v || pg_temp.kq(g, 'LETAN đọc cột CCCD qua view', 'LỖI 42703 (không có cột)', r, r LIKE 'LỖI 42703%');
    r  := pg_temp.chay($q$SELECT COUNT(*) FROM v_checkin_chi_nhanh WHERE MaCN <> 'CN01'$q$, 'tk_letan_cn01');
    r2 := pg_temp.chay($q$SELECT COUNT(*) FROM v_checkin_chi_nhanh WHERE MaCN = 'CN01'$q$, 'tk_letan_cn01');
    v := v || pg_temp.kq(g, 'LETAN CN01 xem check-in chi nhánh khác / của mình', '0 / > 0', r || ' / ' || r2,
                         r = '0' AND r2 ~ '^[0-9]+$' AND r2::BIGINT > 0);

    SELECT g2.MaGoiDaMua, g2.MaHV INTO a FROM GoiDaMua g2 JOIN ThoiHanDichVu d ON d.MaDV = g2.MaDV
    WHERE d.HinhThucSuDung = 'Gym tự tập' AND g2.TrangThai = 'Đang dùng'
      AND g2.NgayKichHoat <= DATE '2026-06-30' AND (g2.NgayHetHan IS NULL OR g2.NgayHetHan >= DATE '2026-06-30')
      AND (g2.SoBuoiConLai IS NULL OR g2.SoBuoiConLai > 0)
    ORDER BY g2.MaGoiDaMua LIMIT 1;
    r := pg_temp.chay(format($q$SELECT o_macheckin FROM fn_checkin(%L, 'CN02', %L, 'NV208', NULL, NULL, NULL,
                                TIMESTAMP '2026-06-30 21:45')$q$, a.MaHV, a.MaGoiDaMua), 'tk_letan_cn01');
    v := v || pg_temp.kq(g, 'LETAN CN01 check-in hộ tại CN02 (chéo chi nhánh)', 'LỖI 42501', r, r LIKE 'LỖI 42501%');

    BEGIN
        r := pg_temp.chay(format($q$SELECT o_macheckin FROM fn_checkin(%L, 'CN01', %L, 'NV208', NULL, NULL, NULL,
                                    TIMESTAMP '2026-06-30 21:45')$q$, a.MaHV, a.MaGoiDaMua), 'tk_letan_cn01');
        v := v || pg_temp.kq(g, 'LETAN CN01 check-in tại CN01 qua thủ tục (không cần quyền ghi bảng)', 'CIxxxxxxx', r, r LIKE 'CI%');
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION WHEN SQLSTATE 'T3RBK' THEN NULL;
    END;

    r := pg_temp.chay('SELECT COUNT(*) FROM fn_chot_hoa_hong(6, 2026)', 'tk_letan_cn01');
    v := v || pg_temp.kq(g, 'LETAN gọi thủ tục chốt hoa hồng', 'LỖI 42501', r, r LIKE 'LỖI 42501%');

    -- HLV NV016
    r  := pg_temp.chay($q$SELECT COUNT(*) FROM v_hlv_lich_cua_toi WHERE MaPT <> 'NV016'$q$, 'tk_hlv_nv016');
    r2 := pg_temp.chay($q$SELECT COUNT(*) FROM v_hlv_lich_cua_toi$q$, 'tk_hlv_nv016');
    v := v || pg_temp.kq(g, 'HLV NV016 chỉ thấy lịch của mình (lịch người khác / tổng)', '0 / > 0', r || ' / ' || r2,
                         r = '0' AND r2 ~ '^[0-9]+$' AND r2::BIGINT > 0);
    r := pg_temp.chay('SELECT COUNT(*) FROM LichHen', 'tk_hlv_nv016');
    v := v || pg_temp.kq(g, 'HLV đọc trực tiếp bảng LichHen', 'LỖI 42501', r, r LIKE 'LỖI 42501%');
    SELECT MaLichHen INTO v_lh FROM LichHen WHERE TrangThai = 'Đã đặt' AND MaPT <> 'NV016' ORDER BY MaLichHen LIMIT 1;
    r := pg_temp.chay(format('SELECT fn_xac_nhan_hoan_thanh_pt(%L)::TEXT', v_lh), 'tk_hlv_nv016');
    v := v || pg_temp.kq(g, 'HLV NV016 xác nhận buổi của PT khác', 'LỖI 42501', r, r LIKE 'LỖI 42501%');

    -- QLCN CN02
    r := pg_temp.chay($q$SELECT COUNT(*) FROM v_hoahong_chi_nhanh WHERE MaCN <> 'CN02'$q$, 'tk_qlcn_cn02');
    v := v || pg_temp.kq(g, 'QLCN CN02 xem hoa hồng chi nhánh khác', '0', r, r = '0');
    r := pg_temp.chay('SELECT LuongCoBan FROM v_nhanvien_chi_nhanh LIMIT 1', 'tk_qlcn_cn02');
    v := v || pg_temp.kq(g, 'QLCN đọc cột LuongCoBan qua view chi nhánh', 'LỖI 42703 (không có cột)', r, r LIKE 'LỖI 42703%');
    r := pg_temp.chay('SELECT COUNT(*) FROM v_nhanvien_luong_toan_chuoi', 'tk_qlcn_cn02');
    v := v || pg_temp.kq(g, 'QLCN đọc view lương toàn chuỗi (chỉ QLT)', 'LỖI 42501', r, r LIKE 'LỖI 42501%');
    r := pg_temp.chay($q$SELECT COUNT(DISTINCT MaCN) FROM v_bc_kb6_doanhthu_ngay_cn$q$, 'tk_qlcn_cn02');
    v := v || pg_temp.kq(g, 'QLCN CN02 xem báo cáo doanh thu (MV) -> chỉ 1 chi nhánh', '1', r, r = '1');

    -- NVBH CN01
    SELECT MaHD INTO v_hd FROM HoaDon WHERE TrangThai = 'Chờ thanh toán' AND MaCN = 'CN02' ORDER BY MaHD LIMIT 1;
    r := pg_temp.chay(format($q$SELECT o_ketqua FROM fn_thanh_toan(%L, (SELECT 0), 'Tiền mặt')$q$, v_hd), 'tk_nvbh_cn01');
    v := v || pg_temp.kq(g, 'NVBH CN01 thanh toán hóa đơn của CN02', 'LỖI 42501', r, r LIKE 'LỖI 42501%');
    r := pg_temp.chay('SELECT COUNT(*) FROM ThanhToan', 'tk_nvbh_cn01');
    v := v || pg_temp.kq(g, 'NVBH đọc trực tiếp bảng ThanhToan', 'LỖI 42501', r, r LIKE 'LỖI 42501%');

    -- QLT
    r := pg_temp.chay('SELECT COUNT(DISTINCT MaCN) FROM v_hoahong_chi_nhanh', 'tk_qlt_nv001');
    v := v || pg_temp.kq(g, 'QLT xem hoa hồng toàn chuỗi', '12', r, r = '12');
    r := pg_temp.chay('SELECT COUNT(*) FROM HoaDon', 'tk_qlt_nv001');
    v := v || pg_temp.kq(g, 'QLT cũng không đọc trực tiếp bảng gốc HoaDon', 'LỖI 42501', r, r LIKE 'LỖI 42501%');

    PERFORM pg_temp.luu(v);
EXCEPTION WHEN OTHERS THEN
    RESET ROLE;
    PERFORM pg_temp.luu(v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE));
END $$;

RESET ROLE;

\ir 15_regression_cases.sql

-- =============================================================================
-- KẾT QUẢ NGHIỆM THU (chụp ảnh 2 bảng này đưa vào báo cáo T3)
-- =============================================================================
SELECT stt, nhom, ca_kiem_thu, ky_vong, thuc_te, ket_qua
FROM t3_ket_qua
ORDER BY stt;

SELECT COUNT(*)                                   AS tong_so_ca,
       COUNT(*) FILTER (WHERE ket_qua = 'PASS')   AS so_pass,
       COUNT(*) FILTER (WHERE ket_qua = 'FAIL')   AS so_fail,
       CASE WHEN COUNT(*) = 83 AND COUNT(*) FILTER (WHERE ket_qua = 'PASS') = 83
            THEN 'ĐẠT - sẵn sàng chuyển sang T4' ELSE 'CHƯA ĐẠT - xem các dòng FAIL' END AS ket_luan
FROM t3_ket_qua;

DO $$
DECLARE
    expected CONSTANT integer := 83;
    total integer;
    passing integer;
BEGIN
    SELECT COUNT(*), COUNT(*) FILTER (WHERE ket_qua = 'PASS')
    INTO total, passing FROM t3_ket_qua;
    IF total <> expected OR passing <> expected THEN
        RAISE EXCEPTION 'Nghiệm thu T3: %/% ca PASS, kỳ vọng % ca', passing, total, expected;
    END IF;
END $$;
