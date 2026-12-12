-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.2)
-- File: 12_t3_derived_triggers_procs.sql
-- Mô tả: Dữ liệu suy diễn + Trigger đồng bộ + Thủ tục giao tác (Stored Function)
--   0. Ánh xạ danh tính đăng nhập -> nhân viên (TaiKhoanNhanVien) + hàm kiểm tra quyền
--   1. HoiVien.LanCheckInCuoi + Trigger đồng bộ trên CheckIn            (KB9, VĐ3)
--   2. Check-in / Check-out nguyên tử                       (QT06, R4, KB1, VĐ1)
--   3. Thanh toán idempotent + tích điểm + nâng hạng + trừ kho (QT02, QT08, R3, R5, VĐ4)
--   4. Đăng ký / Hủy / Chuyển lớp                                (QT05, R4)
--   5. Điều chuyển kho theo lô                                    (QT07, R5)
--   6. Đặt / Hủy / Xác nhận lịch PT                          (QT04, R1, VĐ2)
--   7. Điều chuyển nhân sự + Chốt hoa hồng                    (QT09, R2, VĐ5)
-- Điều kiện: đã chạy 09, 10, 11 (cần CheckInKey và CheckIn phân vùng).
-- Idempotent: CREATE OR REPLACE / IF NOT EXISTS. Phần cập nhật dữ liệu duy nhất là
-- nạp lần đầu cột suy diễn HoiVien.LanCheckInCuoi (không đổi dữ liệu gốc T1).
-- Quy ước: tham số p_*, biến v_*, cột kết quả o_*. Mọi thủ tục là FUNCTION
-- SECURITY DEFINER (chạy với quyền chủ sở hữu) và TỰ KIỂM TRA vai trò/chi nhánh
-- của người gọi -> role vận hành không cần quyền ghi trực tiếp lên bảng gốc.
-- =============================================================================

-- =============================================================================
-- 0. ÁNH XẠ DANH TÍNH & KIỂM TRA QUYỀN
-- =============================================================================
-- Bảng bảo mật (ngoài 35 bảng nghiệp vụ): tài khoản đăng nhập PostgreSQL <-> MaNV.
CREATE TABLE IF NOT EXISTS TaiKhoanNhanVien (
    TenDangNhap     VARCHAR(63)     PRIMARY KEY,          -- = tên ROLE đăng nhập
    MaNV            VARCHAR(15)     NOT NULL UNIQUE REFERENCES NhanVien(MaNV)
);

-- Người gọi thực sự. Trong hàm SECURITY DEFINER, current_user = chủ hàm, nên dùng
-- tham số 'role' (khi SET ROLE) hoặc session_user (khi đăng nhập trực tiếp).
CREATE OR REPLACE FUNCTION fn_nguoi_goi()
RETURNS TEXT
LANGUAGE sql STABLE
AS $$
    SELECT COALESCE(NULLIF(current_setting('role'), 'none'), session_user::TEXT);
$$;

-- Kiểm tra quyền: trả về MaNV của người gọi (NULL nếu là DBA/superuser).
--  * QLT: được phép mọi thủ tục, mọi chi nhánh.
--  * Vai trò khác: phải nằm trong p_vaitro; nếu p_macn khác NULL thì phải đúng chi nhánh.
CREATE OR REPLACE FUNCTION fn_kiem_tra_quyen(p_vaitro TEXT[], p_macn VARCHAR DEFAULT NULL)
RETURNS VARCHAR
LANGUAGE plpgsql STABLE
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_user TEXT := fn_nguoi_goi();
    v_nv   NhanVien%ROWTYPE;
BEGIN
    SELECT nv.* INTO v_nv
    FROM TaiKhoanNhanVien tk JOIN NhanVien nv ON nv.MaNV = tk.MaNV
    WHERE tk.TenDangNhap = v_user;

    IF NOT FOUND THEN
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_user AND rolsuper) THEN
            RETURN NULL;                                   -- DBA / quản trị hệ thống
        END IF;
        RAISE EXCEPTION 'Tài khoản "%" chưa được ánh xạ tới nhân viên', v_user
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    IF v_nv.TrangThai <> 'Đang làm' THEN
        RAISE EXCEPTION 'Nhân viên % đã nghỉ việc', v_nv.MaNV USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF v_nv.MaVaiTro = 'QLT' THEN
        RETURN v_nv.MaNV;
    END IF;
    IF NOT (v_nv.MaVaiTro = ANY (p_vaitro)) THEN
        RAISE EXCEPTION 'Vai trò % của % không được phép thực hiện thao tác này', v_nv.MaVaiTro, v_nv.MaNV
            USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF p_macn IS NOT NULL AND v_nv.MaCN IS DISTINCT FROM p_macn THEN
        RAISE EXCEPTION 'Nhân viên % (chi nhánh %) không được thao tác dữ liệu chi nhánh %',
            v_nv.MaNV, v_nv.MaCN, p_macn USING ERRCODE = 'insufficient_privilege';
    END IF;
    RETURN v_nv.MaNV;
END $$;

-- Sinh mã cho bản ghi mới (nối tiếp mã lớn nhất của dữ liệu T1, không trùng).
CREATE SEQUENCE IF NOT EXISTS seq_ma_checkin;
CREATE SEQUENCE IF NOT EXISTS seq_ma_sudung;
CREATE SEQUENCE IF NOT EXISTS seq_ma_goidamua;
CREATE SEQUENCE IF NOT EXISTS seq_ma_dangky;
CREATE SEQUENCE IF NOT EXISTS seq_ma_lichhen;
CREATE SEQUENCE IF NOT EXISTS seq_ma_phieudc;

SELECT setval('seq_ma_checkin',  GREATEST(COALESCE((SELECT MAX(substring(MaCheckIn  FROM '^CI([0-9]+)$')::BIGINT) FROM CheckInKey), 0), (SELECT last_value FROM seq_ma_checkin)));
SELECT setval('seq_ma_sudung',   GREATEST(COALESCE((SELECT MAX(substring(MaSuDung   FROM '^SD_T3_([0-9]+)$')::BIGINT) FROM ChiTietSuDungDichVu), 0), 1));
SELECT setval('seq_ma_goidamua', GREATEST(COALESCE((SELECT MAX(substring(MaGoiDaMua FROM '^GDM([0-9]+)$')::BIGINT) FROM GoiDaMua), 0), (SELECT last_value FROM seq_ma_goidamua)));
SELECT setval('seq_ma_dangky',   GREATEST(COALESCE((SELECT MAX(substring(MaDangKy   FROM '^DK([0-9]+)$')::BIGINT) FROM ChiTietLopHoc), 0), (SELECT last_value FROM seq_ma_dangky)));
SELECT setval('seq_ma_lichhen',  GREATEST(COALESCE((SELECT MAX(substring(MaLichHen  FROM '^PT([0-9]+)$')::BIGINT) FROM LichHen), 0), (SELECT last_value FROM seq_ma_lichhen)));
SELECT setval('seq_ma_phieudc',  GREATEST(COALESCE((SELECT MAX(substring(MaPhieuDieuChuyen FROM '^DC([0-9]+)$')::BIGINT) FROM PhieuDieuChuyen), 0), (SELECT last_value FROM seq_ma_phieudc)));

-- =============================================================================
-- 1. CỘT SUY DIỄN HoiVien.LanCheckInCuoi + TRIGGER ĐỒNG BỘ
-- =============================================================================
ALTER TABLE HoiVien ADD COLUMN IF NOT EXISTS LanCheckInCuoi TIMESTAMP NULL;

-- Nạp lần đầu = MAX(ThoiGianVao) (chỉ cập nhật dòng lệch -> chạy lại không ghi thừa)
UPDATE HoiVien hv
SET LanCheckInCuoi = x.MaxVao
FROM (SELECT MaHV, MAX(ThoiGianVao) AS MaxVao FROM CheckIn GROUP BY MaHV) x
WHERE x.MaHV = hv.MaHV
  AND hv.LanCheckInCuoi IS DISTINCT FROM x.MaxVao;

-- Tính lại mốc cho 1 hội viên (UPDATE tự khóa dòng HoiVien; MAX dùng index KB2)
CREATE OR REPLACE FUNCTION fn_tinh_lai_lan_checkin_cuoi(p_mahv VARCHAR)
RETURNS VOID
LANGUAGE sql
AS $$
    UPDATE HoiVien
    SET LanCheckInCuoi = (SELECT MAX(ThoiGianVao) FROM CheckIn WHERE MaHV = p_mahv)
    WHERE MaHV = p_mahv;
$$;

CREATE OR REPLACE FUNCTION trg_fn_checkin_lan_cuoi()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_moc TIMESTAMP;
BEGIN
    IF TG_OP IN ('DELETE', 'UPDATE') THEN
        -- Xóa / đổi hội viên / đổi giờ của lượt đang là cực đại -> khóa HV và tính lại
        IF TG_OP = 'DELETE'
           OR NEW.MaHV IS DISTINCT FROM OLD.MaHV
           OR NEW.ThoiGianVao IS DISTINCT FROM OLD.ThoiGianVao THEN
            SELECT LanCheckInCuoi INTO v_moc FROM HoiVien WHERE MaHV = OLD.MaHV FOR UPDATE;
            IF v_moc IS NULL OR OLD.ThoiGianVao >= v_moc THEN
                PERFORM fn_tinh_lai_lan_checkin_cuoi(OLD.MaHV);
            END IF;
        END IF;
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        -- Chỉ cập nhật khi mốc tăng (WHERE được đánh giá lại sau khi chờ khóa -> an toàn đồng thời)
        UPDATE HoiVien
        SET LanCheckInCuoi = NEW.ThoiGianVao
        WHERE MaHV = NEW.MaHV
          AND (LanCheckInCuoi IS NULL OR LanCheckInCuoi < NEW.ThoiGianVao);
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_checkin_lan_cuoi ON CheckIn;
CREATE TRIGGER trg_checkin_lan_cuoi
    AFTER INSERT OR UPDATE OF MaHV, ThoiGianVao OR DELETE ON CheckIn
    FOR EACH ROW EXECUTE FUNCTION trg_fn_checkin_lan_cuoi();

-- Giữ ThoiGianVao / MaCheckIn bất biến (khóa phân vùng + khóa định danh toàn chuỗi)
CREATE OR REPLACE FUNCTION trg_fn_checkin_bat_bien()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.MaCheckIn <> OLD.MaCheckIn OR NEW.ThoiGianVao <> OLD.ThoiGianVao THEN
        RAISE EXCEPTION 'Không được sửa MaCheckIn/ThoiGianVao của lượt check-in % (khóa phân vùng)', OLD.MaCheckIn
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_checkin_bat_bien ON CheckIn;
CREATE TRIGGER trg_checkin_bat_bien
    BEFORE UPDATE OF MaCheckIn, ThoiGianVao ON CheckIn
    FOR EACH ROW EXECUTE FUNCTION trg_fn_checkin_bat_bien();

-- Xóa lượt check-in thì xóa luôn định danh trong CheckInKey
CREATE OR REPLACE FUNCTION trg_fn_checkin_xoa_khoa()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM CheckInKey WHERE MaCheckIn = OLD.MaCheckIn AND ThoiGianVao = OLD.ThoiGianVao;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_checkin_xoa_khoa ON CheckIn;
CREATE TRIGGER trg_checkin_xoa_khoa
    AFTER DELETE ON CheckIn
    FOR EACH ROW EXECUTE FUNCTION trg_fn_checkin_xoa_khoa();

-- =============================================================================
-- 2. CHECK-IN / CHECK-OUT (QT06, R4)
-- Khóa theo thứ tự cố định: HoiVien -> GoiDaMua. Ghi nguyên tử CheckInKey, CheckIn,
-- CTSD và trừ SoBuoiConLai (về 0 -> 'Đã dùng hết') trong 1 giao tác.
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_checkin(
    p_mahv_hoac_sdt VARCHAR,
    p_macn          VARCHAR,
    p_magoidamua    VARCHAR,
    p_maletan       VARCHAR   DEFAULT NULL,
    p_cuakiemsoat   VARCHAR   DEFAULT NULL,
    p_malichhenpt   VARCHAR   DEFAULT NULL,
    p_mabuoihoc     VARCHAR   DEFAULT NULL,
    p_thoigian      TIMESTAMP DEFAULT LOCALTIMESTAMP
)
RETURNS TABLE (o_macheckin VARCHAR, o_masudung VARCHAR, o_sobuoiconlai INTEGER, o_trangthaigoi VARCHAR)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_ngay     DATE := p_thoigian::DATE;
    v_mahv     VARCHAR;
    v_gdm      GoiDaMua%ROWTYPE;
    v_hinhthuc VARCHAR;
    v_lh       LichHen%ROWTYPE;
    v_ma_ci    VARCHAR;
    v_ma_sd    VARCHAR;
    v_truoc    RECORD;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], p_macn);

    IF p_maletan IS NULL AND p_cuakiemsoat IS NULL THEN
        RAISE EXCEPTION 'Phải có Lễ tân hoặc Cửa kiểm soát' USING ERRCODE = 'check_violation';
    END IF;
    IF p_malichhenpt IS NOT NULL AND p_mabuoihoc IS NOT NULL THEN
        RAISE EXCEPTION 'Một lượt check-in chỉ gắn với lịch PT HOẶC buổi học' USING ERRCODE = 'check_violation';
    END IF;

    -- (1) Khóa hội viên
    SELECT MaHV INTO v_mahv FROM HoiVien
    WHERE MaHV = p_mahv_hoac_sdt OR SoDienThoai = p_mahv_hoac_sdt
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy hội viên %', p_mahv_hoac_sdt USING ERRCODE = 'no_data_found';
    END IF;

    -- Gửi lại lượt PT đã ghi: trả mã cũ kể cả khi lượt cuối đã làm gói hết buổi.
    -- Cùng hội viên được tuần tự hóa bằng khóa ở trên. UNIQUE trong bước 10 bảo vệ cả ghi trực tiếp.
    IF p_malichhenpt IS NOT NULL THEN
        SELECT ci.MaCheckIn, sd.MaSuDung, ci.MaHV, ci.MaCN, sd.MaGoiDaMua,
               g.SoBuoiConLai, g.TrangThai
        INTO v_truoc
        FROM ChiTietSuDungDichVu sd
        JOIN CheckIn ci ON (ci.MaCheckIn, ci.ThoiGianVao) = (sd.MaCheckIn, sd.ThoiGianVao)
        JOIN GoiDaMua g ON g.MaGoiDaMua = sd.MaGoiDaMua
        WHERE sd.MaLichHenPT = p_malichhenpt;

        IF FOUND THEN
            IF (v_truoc.MaHV, v_truoc.MaCN, v_truoc.MaGoiDaMua)
                IS DISTINCT FROM (v_mahv, p_macn, p_magoidamua) THEN
                RAISE EXCEPTION 'Lịch PT đã được ghi nhận với thông tin khác'
                    USING ERRCODE = 'check_violation';
            END IF;
            RETURN QUERY SELECT v_truoc.MaCheckIn, v_truoc.MaSuDung,
                v_truoc.SoBuoiConLai, v_truoc.TrangThai;
            RETURN;
        END IF;
    END IF;

    -- (2) Khóa gói
    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy gói %', p_magoidamua USING ERRCODE = 'no_data_found';
    END IF;
    IF v_gdm.MaHV <> v_mahv THEN
        RAISE EXCEPTION 'R4: Gói % không thuộc hội viên %', p_magoidamua, v_mahv USING ERRCODE = 'check_violation';
    END IF;
    IF v_gdm.TrangThai <> 'Đang dùng' THEN
        RAISE EXCEPTION 'R4: Gói % đang ở trạng thái "%"', p_magoidamua, v_gdm.TrangThai USING ERRCODE = 'check_violation';
    END IF;
    IF v_gdm.NgayKichHoat > v_ngay OR (v_gdm.NgayHetHan IS NOT NULL AND v_gdm.NgayHetHan < v_ngay) THEN
        RAISE EXCEPTION 'R4: Gói % ngoài thời hạn [% , %] tại ngày %', p_magoidamua,
            v_gdm.NgayKichHoat, v_gdm.NgayHetHan, v_ngay USING ERRCODE = 'check_violation';
    END IF;
    IF v_gdm.SoBuoiConLai IS NOT NULL AND v_gdm.SoBuoiConLai <= 0 THEN
        RAISE EXCEPTION 'R4: Gói % đã hết buổi', p_magoidamua USING ERRCODE = 'check_violation';
    END IF;

    -- (3) Kiểm tra sự kiện gắn với lượt vào theo loại gói
    SELECT HinhThucSuDung INTO v_hinhthuc FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV;

    IF v_hinhthuc = 'Kèm PT 1:1' THEN
        IF p_malichhenpt IS NULL THEN
            RAISE EXCEPTION 'R4: Gói PT phải check-in theo lịch hẹn PT' USING ERRCODE = 'check_violation';
        END IF;
        SELECT * INTO v_lh FROM LichHen WHERE MaLichHen = p_malichhenpt;
        IF NOT FOUND OR v_lh.MaHV <> v_mahv OR v_lh.MaGoiDaMua <> p_magoidamua
           OR v_lh.MaCN <> p_macn OR v_lh.NgayTap <> v_ngay OR v_lh.TrangThai <> 'Đã đặt' THEN
            RAISE EXCEPTION 'R4: Lịch hẹn % không hợp lệ cho hội viên %, gói %, chi nhánh %, ngày %',
                p_malichhenpt, v_mahv, p_magoidamua, p_macn, v_ngay USING ERRCODE = 'check_violation';
        END IF;
    ELSIF v_hinhthuc = 'Lớp cố định' THEN
        IF p_mabuoihoc IS NULL THEN
            RAISE EXCEPTION 'R4: Gói lớp phải check-in theo buổi học' USING ERRCODE = 'check_violation';
        END IF;
        IF NOT EXISTS (
            SELECT 1
            FROM XepLichBuoiHoc bh
            JOIN PhongTap pt       ON pt.MaPhong = bh.MaPhong
            JOIN ChiTietLopHoc ct  ON ct.MaLopHoc = bh.MaLopHoc
            WHERE bh.MaBuoiHoc = p_mabuoihoc
              AND pt.MaCN = p_macn
              AND bh.NgayHoc = v_ngay
              AND bh.TrangThai IN ('Chưa diễn ra', 'Đã dạy')
              AND ct.MaHV = v_mahv
              AND ct.MaGoiDaMua = p_magoidamua
              AND ct.TrangThai = 'Đang học') THEN
            RAISE EXCEPTION 'R4: Buổi học % không hợp lệ hoặc hội viên % chưa đăng ký lớp', p_mabuoihoc, v_mahv
                USING ERRCODE = 'check_violation';
        END IF;
    ELSE  -- 'Gym tự tập': lượt tự do, không gắn sự kiện
        IF p_malichhenpt IS NOT NULL OR p_mabuoihoc IS NOT NULL THEN
            RAISE EXCEPTION 'R4: Gói Gym tự tập không gắn lịch PT / buổi học' USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    -- (4) Đảm bảo có partition cho tháng của lượt vào
    IF to_regclass('public.checkin_' || to_char(p_thoigian, 'YYYY_MM')) IS NULL THEN
        PERFORM fn_tao_partition_checkin(v_ngay);
    END IF;

    -- (5) Ghi nguyên tử
    v_ma_ci := 'CI' || lpad(nextval('seq_ma_checkin')::TEXT, 7, '0');
    v_ma_sd := 'SD_T3_' || lpad(nextval('seq_ma_sudung')::TEXT, 7, '0');

    INSERT INTO CheckInKey (MaCheckIn, ThoiGianVao) VALUES (v_ma_ci, p_thoigian);
    INSERT INTO CheckIn (MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, ThoiGianRa, CuaKiemSoat)
    VALUES (v_ma_ci, v_mahv, p_macn, p_maletan, p_thoigian, NULL, p_cuakiemsoat);
    INSERT INTO ChiTietSuDungDichVu (MaSuDung, MaCheckIn, MaGoiDaMua, MaLichHenPT, MaBuoiHoc, ThoiGianVao)
    VALUES (v_ma_sd, v_ma_ci, p_magoidamua, p_malichhenpt, p_mabuoihoc, p_thoigian);

    IF v_gdm.SoBuoiConLai IS NOT NULL THEN
        UPDATE GoiDaMua
        SET SoBuoiConLai = SoBuoiConLai - 1,
            TrangThai    = CASE WHEN SoBuoiConLai - 1 = 0 THEN 'Đã dùng hết' ELSE TrangThai END
        WHERE MaGoiDaMua = p_magoidamua
        RETURNING SoBuoiConLai, TrangThai INTO v_gdm.SoBuoiConLai, v_gdm.TrangThai;
    END IF;

    RETURN QUERY SELECT v_ma_ci, v_ma_sd, v_gdm.SoBuoiConLai, v_gdm.TrangThai;
END $$;

CREATE OR REPLACE FUNCTION fn_checkout(p_macheckin VARCHAR, p_thoigianra TIMESTAMP DEFAULT LOCALTIMESTAMP)
RETURNS TIMESTAMP
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_vao  TIMESTAMP;
    v_macn VARCHAR;
    v_ra   TIMESTAMP;
BEGIN
    -- Tra khóa phân vùng từ bảng định danh -> UPDATE chỉ chạm đúng 1 partition
    SELECT ThoiGianVao INTO v_vao FROM CheckInKey WHERE MaCheckIn = p_macheckin;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy lượt check-in %', p_macheckin USING ERRCODE = 'no_data_found';
    END IF;

    SELECT MaCN, ThoiGianRa INTO v_macn, v_ra
    FROM CheckIn WHERE MaCheckIn = p_macheckin AND ThoiGianVao = v_vao
    FOR UPDATE;

    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], v_macn);

    IF v_ra IS NOT NULL THEN
        RAISE EXCEPTION 'Lượt % đã check-out lúc %', p_macheckin, v_ra USING ERRCODE = 'check_violation';
    END IF;
    IF p_thoigianra < v_vao THEN
        RAISE EXCEPTION 'Giờ ra % sớm hơn giờ vào %', p_thoigianra, v_vao USING ERRCODE = 'check_violation';
    END IF;

    UPDATE CheckIn SET ThoiGianRa = p_thoigianra
    WHERE MaCheckIn = p_macheckin AND ThoiGianVao = v_vao;
    RETURN p_thoigianra;
END $$;

-- =============================================================================
-- 3. THANH TOÁN - TÍCH ĐIỂM - NÂNG HẠNG (QT02, QT08, R3) + TRỪ KHO THEO LÔ (R5)
-- =============================================================================
-- Giữ LoDangBan(MaCN, MaSP) luôn trỏ lô còn tồn & còn hạn (FEFO: hết hạn sớm bán trước).
CREATE OR REPLACE FUNCTION fn_cap_nhat_lo_dang_ban(p_macn VARCHAR, p_masp VARCHAR, p_ngay DATE)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_lo_hien VARCHAR;
    v_hop_le  BOOLEAN;
    v_lo_moi  VARCHAR;
BEGIN
    SELECT b.MaLo, (tk.SoLuongTon > 0 AND (lo.HanSuDung IS NULL OR lo.HanSuDung >= p_ngay))
    INTO v_lo_hien, v_hop_le
    FROM LoDangBan b
    JOIN TonKhoTheoLo tk ON tk.MaCN = b.MaCN AND tk.MaLo = b.MaLo
    JOIN LoHang lo       ON lo.MaLo = b.MaLo
    WHERE b.MaCN = p_macn AND b.MaSP = p_masp
    FOR UPDATE OF b;

    IF FOUND AND v_hop_le THEN
        RETURN;                                       -- lô đang bán vẫn hợp lệ
    END IF;

    SELECT tk.MaLo INTO v_lo_moi
    FROM TonKhoTheoLo tk JOIN LoHang lo ON lo.MaLo = tk.MaLo
    WHERE tk.MaCN = p_macn AND lo.MaSP = p_masp AND tk.SoLuongTon > 0
      AND (lo.HanSuDung IS NULL OR lo.HanSuDung >= p_ngay)
    ORDER BY lo.HanSuDung NULLS LAST, lo.MaLo
    LIMIT 1;

    IF v_lo_moi IS NULL THEN
        DELETE FROM LoDangBan WHERE MaCN = p_macn AND MaSP = p_masp;
    ELSE
        INSERT INTO LoDangBan (MaCN, MaSP, MaLo) VALUES (p_macn, p_masp, v_lo_moi)
        ON CONFLICT (MaCN, MaSP) DO UPDATE SET MaLo = EXCLUDED.MaLo;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION fn_thanh_toan(
    p_mahd       VARCHAR,
    p_sotien     NUMERIC,
    p_phuongthuc VARCHAR,
    p_magiaodich VARCHAR   DEFAULT NULL,
    p_thoigian   TIMESTAMP DEFAULT LOCALTIMESTAMP
)
RETURNS TABLE (o_ketqua TEXT, o_mathanhtoan VARCHAR, o_diemcong INTEGER, o_tongdiem INTEGER, o_mahang VARCHAR)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_hd        HoaDon%ROWTYPE;
    v_hv        HoiVien%ROWTYPE;
    v_tt        ThanhToan%ROWTYPE;
    v_km        KhuyenMai%ROWTYPE;
    v_ngay      DATE := p_thoigian::DATE;
    v_matt      VARCHAR;
    v_diem      INTEGER;
    v_tong      INTEGER;
    v_hang_moi  VARCHAR;
    v_nguong_moi INTEGER;
    v_nguong_cu INTEGER;
    v_tong_goc NUMERIC(14, 2);
    v_phai_tra NUMERIC(14, 2);
    r           RECORD;
    v_ton       INTEGER;
BEGIN
    -- (1) Khóa theo thứ tự nhất quán: HoaDon -> HoiVien
    SELECT * INTO v_hd FROM HoaDon WHERE MaHD = p_mahd FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy hóa đơn %', p_mahd USING ERRCODE = 'no_data_found';
    END IF;
    PERFORM fn_kiem_tra_quyen(ARRAY['NVBH', 'QLCN'], v_hd.MaCN);
    SELECT * INTO v_hv FROM HoiVien WHERE MaHV = v_hd.MaHV FOR UPDATE;

    -- (2) Idempotent: tín hiệu thanh toán gửi lại -> trả kết quả đã chốt, KHÔNG cộng trùng
    SELECT * INTO v_tt FROM ThanhToan WHERE MaHD = p_mahd FOR UPDATE;
    IF FOUND AND v_tt.TrangThai = 'Thành Công' THEN
        IF (v_tt.SoTien, v_tt.PhuongThuc, v_tt.MaGiaoDich)
            IS DISTINCT FROM (p_sotien, p_phuongthuc, p_magiaodich) THEN
            RAISE EXCEPTION 'R3: Yêu cầu gửi lại khác giao dịch đã chốt'
                USING ERRCODE = 'check_violation';
        END IF;
        RETURN QUERY SELECT 'DA_THANH_TOAN_TRUOC'::TEXT, v_tt.MaThanhToan, 0, v_hv.TongDiem, v_hv.MaHangHienTai;
        RETURN;
    END IF;

    IF v_hd.TrangThai <> 'Chờ thanh toán' THEN
        RAISE EXCEPTION 'R3: Hóa đơn % ở trạng thái "%" không thể thanh toán', p_mahd, v_hd.TrangThai
            USING ERRCODE = 'check_violation';
    END IF;
    IF p_thoigian IS NULL OR p_thoigian < v_hd.NgayLap THEN
        RAISE EXCEPTION 'R3: Thời điểm thanh toán phải từ lúc lập hóa đơn'
            USING ERRCODE = 'check_violation';
    END IF;

    -- Tính lại giá theo dòng hàng dưới khóa hóa đơn. Mỗi sản phẩm bán lẻ phải có lô.
    PERFORM 1 FROM ChiTietHoaDon WHERE MaHD = p_mahd ORDER BY MaSPDV FOR UPDATE;
    SELECT SUM(SoLuong * DonGia) INTO v_tong_goc FROM ChiTietHoaDon WHERE MaHD = p_mahd;
    IF v_tong_goc IS NULL THEN
        RAISE EXCEPTION 'R3: Hóa đơn chưa có dòng hàng' USING ERRCODE = 'check_violation';
    END IF;
    IF EXISTS (
        SELECT FROM ChiTietHoaDon ct JOIN SanPhamDichVu sp USING (MaSPDV)
        WHERE ct.MaHD = p_mahd AND (
            (sp.Loai = 'SanPham' AND ct.MaLo IS NULL)
            OR (sp.Loai = 'DichVu' AND ct.MaLo IS NOT NULL)
        )
    ) THEN
        RAISE EXCEPTION 'R5: Sản phẩm phải có lô, dịch vụ không dùng lô'
            USING ERRCODE = 'check_violation';
    END IF;

    v_phai_tra := v_tong_goc;
    IF v_hd.MaKM IS NOT NULL THEN
        SELECT * INTO STRICT v_km FROM KhuyenMai WHERE MaKM = v_hd.MaKM FOR UPDATE;
        IF v_km.TrangThai <> 'DangChay'
            OR v_hd.NgayLap::DATE NOT BETWEEN v_km.NgayBatDau AND v_km.NgayKetThuc
            OR v_ngay NOT BETWEEN v_km.NgayBatDau AND v_km.NgayKetThuc
            OR v_tong_goc < COALESCE(v_km.GiaToiThieuApDung, 0)
            OR (v_km.MaHangToiThieu IS NOT NULL
                AND (SELECT DiemToiThieu FROM HangHoiVien WHERE MaHang = v_hv.MaHangHienTai)
                    < (SELECT DiemToiThieu FROM HangHoiVien WHERE MaHang = v_km.MaHangToiThieu))
            OR (EXISTS (SELECT FROM KhuyenMaiChiNhanh WHERE MaKM = v_hd.MaKM)
                AND NOT EXISTS (SELECT FROM KhuyenMaiChiNhanh WHERE MaKM = v_hd.MaKM AND MaCN = v_hd.MaCN))
            OR (EXISTS (SELECT FROM KhuyenMaiHoiVien WHERE MaKM = v_hd.MaKM)
                AND NOT EXISTS (SELECT FROM KhuyenMaiHoiVien
                                WHERE MaKM = v_hd.MaKM AND MaHV = v_hd.MaHV
                                  AND TrangThai = 'ChuaSuDung' AND NgayNhan <= v_ngay))
        THEN
            RAISE EXCEPTION 'R3: Khuyến mãi không áp dụng cho hóa đơn này'
                USING ERRCODE = 'check_violation';
        END IF;
        IF v_km.SoLuong IS NOT NULL AND v_km.SoLuongDaDung >= v_km.SoLuong THEN
            RAISE EXCEPTION 'R3: Khuyến mãi % đã hết lượt', v_hd.MaKM USING ERRCODE = 'check_violation';
        END IF;
        v_phai_tra := GREATEST(0, v_tong_goc - LEAST(ROUND(v_tong_goc * v_km.PhanTramGiam, 0),
                                         COALESCE(v_km.GiamToiDa, v_tong_goc)));
        UPDATE KhuyenMai SET SoLuongDaDung = SoLuongDaDung + 1 WHERE MaKM = v_hd.MaKM;
        UPDATE KhuyenMaiHoiVien SET TrangThai = 'DaSuDung'
        WHERE MaKM = v_hd.MaKM AND MaHV = v_hd.MaHV AND TrangThai = 'ChuaSuDung';
    END IF;
    IF p_sotien IS DISTINCT FROM v_phai_tra THEN
        RAISE EXCEPTION 'R3: Số tiền thực thu % khác tổng tính lại %', p_sotien, v_phai_tra
            USING ERRCODE = 'check_violation';
    END IF;

    -- (4) R5: Trừ tồn theo thứ tự khóa (MaCN, MaLo).
    FOR r IN
        SELECT ct.MaLo, ct.MaSPDV, ct.SoLuong
        FROM ChiTietHoaDon ct
        WHERE ct.MaHD = p_mahd AND ct.MaLo IS NOT NULL
        ORDER BY ct.MaLo
    LOOP
        SELECT tk.SoLuongTon INTO v_ton
        FROM TonKhoTheoLo tk
        JOIN LoHang lo ON lo.MaLo = tk.MaLo
        WHERE tk.MaCN = v_hd.MaCN AND tk.MaLo = r.MaLo
          AND lo.MaSP = r.MaSPDV
          AND EXISTS (SELECT FROM PhieuNhap pn WHERE pn.MaPhieu = lo.MaPhieu
                        AND pn.NgayNhap <= v_hd.NgayLap::DATE)
          AND (lo.HanSuDung IS NULL OR lo.HanSuDung >= v_ngay)
        FOR UPDATE OF tk;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'R5: Lô % không thuộc sản phẩm %, không có ở chi nhánh % hoặc đã hết hạn',
                r.MaLo, r.MaSPDV, v_hd.MaCN USING ERRCODE = 'check_violation';
        END IF;
        IF v_ton < r.SoLuong THEN
            RAISE EXCEPTION 'R5: Lô % tại % chỉ còn % < %', r.MaLo, v_hd.MaCN, v_ton, r.SoLuong
                USING ERRCODE = 'check_violation';
        END IF;
        UPDATE TonKhoTheoLo SET SoLuongTon = SoLuongTon - r.SoLuong
        WHERE MaCN = v_hd.MaCN AND MaLo = r.MaLo;
        PERFORM fn_cap_nhat_lo_dang_ban(v_hd.MaCN, r.MaSPDV, v_ngay);
    END LOOP;

    -- (5) Chốt MỘT ThanhToan / MaHD (UNIQUE MaHD). Lần thử trước thất bại -> cập nhật lại.
    v_matt := 'TT' || substring(p_mahd FROM 3);
    IF v_tt.MaThanhToan IS NOT NULL THEN
        UPDATE ThanhToan
        SET SoTien = p_sotien, PhuongThuc = p_phuongthuc, MaGiaoDich = p_magiaodich,
            ThoiGian = p_thoigian, TrangThai = 'Thành Công'
        WHERE MaThanhToan = v_tt.MaThanhToan;
        v_matt := v_tt.MaThanhToan;
    ELSE
        INSERT INTO ThanhToan (MaThanhToan, MaHD, SoTien, PhuongThuc, MaGiaoDich, ThoiGian, TrangThai)
        VALUES (v_matt, p_mahd, p_sotien, p_phuongthuc, p_magiaodich, p_thoigian, 'Thành Công');
    END IF;
    UPDATE HoaDon
    SET TrangThai = 'Đã thanh toán', TongHoaDonGoc = v_tong_goc, TongHoaDonKhuyenMai = v_phai_tra
    WHERE MaHD = p_mahd;

    -- (6) QT02/F-010: cấp quyền gói dịch vụ (mỗi đơn vị số lượng = 1 gói 'Chưa kích hoạt')
    FOR r IN
        SELECT ct.MaSPDV, ct.SoLuong, dv.SoBuoi
        FROM ChiTietHoaDon ct JOIN ThoiHanDichVu dv ON dv.MaDV = ct.MaSPDV
        WHERE ct.MaHD = p_mahd
    LOOP
        INSERT INTO GoiDaMua (MaGoiDaMua, MaHD, MaDV, MaHV, NgayKichHoat, NgayHetHan, SoBuoiConLai, TrangThai)
        SELECT 'GDM' || lpad(nextval('seq_ma_goidamua')::TEXT, 6, '0'), p_mahd, r.MaSPDV, v_hd.MaHV,
               NULL, NULL, r.SoBuoi, 'Chưa kích hoạt'
        FROM generate_series(1, r.SoLuong);
    END LOOP;

    -- (7) QT08: cộng điểm theo TỪNG khoản = FLOOR(SoTien / 100.000); CHỈ nâng hạng
    v_diem := FLOOR(p_sotien / 100000)::INTEGER;
    v_tong := v_hv.TongDiem + v_diem;

    SELECT DiemToiThieu INTO v_nguong_cu FROM HangHoiVien WHERE MaHang = v_hv.MaHangHienTai;
    SELECT MaHang, DiemToiThieu INTO v_hang_moi, v_nguong_moi
    FROM HangHoiVien WHERE DiemToiThieu <= v_tong
    ORDER BY DiemToiThieu DESC LIMIT 1;

    IF v_nguong_moi > v_nguong_cu THEN
        INSERT INTO LichSuHang (MaHV, MaHang, NgayDatHang)
        VALUES (v_hv.MaHV, v_hang_moi, v_ngay)
        ON CONFLICT (MaHV, MaHang) DO NOTHING;
    ELSE
        v_hang_moi := v_hv.MaHangHienTai;
    END IF;

    UPDATE HoiVien SET TongDiem = v_tong, MaHangHienTai = v_hang_moi WHERE MaHV = v_hv.MaHV;

    RETURN QUERY SELECT 'THANH_CONG'::TEXT, v_matt, v_diem, v_tong, v_hang_moi;
END $$;

-- =============================================================================
-- 4. ĐĂNG KÝ / HỦY / CHUYỂN LỚP (QT05, R4). Thứ tự khóa: LopHoc -> GoiDaMua.
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_dang_ky_lop(p_malophoc VARCHAR, p_magoidamua VARCHAR, p_ngay DATE DEFAULT CURRENT_DATE)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_lop     LopHoc%ROWTYPE;
    v_succhua INTEGER;
    v_macn    VARCHAR;
    v_gdm     GoiDaMua%ROWTYPE;
    v_ngaydk  DATE;
    v_ma      VARCHAR;
BEGIN
    SELECT lh.* INTO v_lop FROM LopHoc lh WHERE lh.MaLopHoc = p_malophoc FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy lớp %', p_malophoc USING ERRCODE = 'no_data_found';
    END IF;
    SELECT SucChua, MaCN INTO v_succhua, v_macn FROM PhongTap WHERE MaPhong = v_lop.MaPhong;
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], v_macn);

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy gói %', p_magoidamua USING ERRCODE = 'no_data_found';
    END IF;
    IF v_gdm.MaDV <> v_lop.MaDV THEN
        RAISE EXCEPTION 'R4: Gói % (%) không dùng cho lớp % (%)', p_magoidamua, v_gdm.MaDV, p_malophoc, v_lop.MaDV
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_gdm.TrangThai <> 'Đang dùng' OR v_gdm.NgayKichHoat > p_ngay
       OR (v_gdm.NgayHetHan IS NOT NULL AND v_gdm.NgayHetHan < p_ngay) THEN
        RAISE EXCEPTION 'R4: Gói % không hiệu lực tại ngày % (trạng thái %, hạn %)', p_magoidamua, p_ngay,
            v_gdm.TrangThai, v_gdm.NgayHetHan USING ERRCODE = 'check_violation';
    END IF;
    SELECT NgayDangKy INTO v_ngaydk FROM HoiVien WHERE MaHV = v_gdm.MaHV;
    IF p_ngay < v_ngaydk OR v_lop.NgayKetThuc < p_ngay THEN
        RAISE EXCEPTION 'R4: Ngày đăng ký % không hợp lệ (lớp kết thúc %)', p_ngay, v_lop.NgayKetThuc
            USING ERRCODE = 'check_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM ChiTietLopHoc
               WHERE MaLopHoc = p_malophoc AND MaHV = v_gdm.MaHV AND TrangThai = 'Đang học') THEN
        RAISE EXCEPTION 'R4: Hội viên % đã có chỗ trong lớp %', v_gdm.MaHV, p_malophoc USING ERRCODE = 'unique_violation';
    END IF;
    IF v_lop.SoLuongDaDangKy >= LEAST(v_lop.SoLuongToiDa, v_succhua) THEN
        RAISE EXCEPTION 'R4: Lớp % đã đủ chỗ (%/%)', p_malophoc, v_lop.SoLuongDaDangKy,
            LEAST(v_lop.SoLuongToiDa, v_succhua) USING ERRCODE = 'check_violation';
    END IF;

    v_ma := 'DK' || lpad(nextval('seq_ma_dangky')::TEXT, 6, '0');
    INSERT INTO ChiTietLopHoc (MaDangKy, MaLopHoc, MaGoiDaMua, MaHV, NgayDangKy, TrangThai)
    VALUES (v_ma, p_malophoc, p_magoidamua, v_gdm.MaHV, p_ngay, 'Đang học');
    UPDATE LopHoc SET SoLuongDaDangKy = SoLuongDaDangKy + 1 WHERE MaLopHoc = p_malophoc;
    RETURN v_ma;
END $$;

CREATE OR REPLACE FUNCTION fn_huy_dang_ky_lop(p_madangky VARCHAR)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_malop  VARCHAR;
    v_macn   VARCHAR;
    v_tthai  VARCHAR;
BEGIN
    SELECT MaLopHoc INTO v_malop FROM ChiTietLopHoc WHERE MaDangKy = p_madangky;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy đăng ký %', p_madangky USING ERRCODE = 'no_data_found';
    END IF;
    PERFORM 1 FROM LopHoc WHERE MaLopHoc = v_malop FOR UPDATE;          -- khóa lớp trước
    SELECT pt.MaCN INTO v_macn FROM LopHoc lh JOIN PhongTap pt ON pt.MaPhong = lh.MaPhong WHERE lh.MaLopHoc = v_malop;
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], v_macn);

    SELECT TrangThai INTO v_tthai FROM ChiTietLopHoc WHERE MaDangKy = p_madangky FOR UPDATE;
    IF v_tthai <> 'Đang học' THEN
        RAISE EXCEPTION 'Đăng ký % đang ở trạng thái "%" không thể hủy', p_madangky, v_tthai USING ERRCODE = 'check_violation';
    END IF;
    UPDATE ChiTietLopHoc SET TrangThai = 'Đã hủy chỗ' WHERE MaDangKy = p_madangky;
    UPDATE LopHoc SET SoLuongDaDangKy = SoLuongDaDangKy - 1 WHERE MaLopHoc = v_malop;
END $$;

CREATE OR REPLACE FUNCTION fn_chuyen_lop(p_madangky VARCHAR, p_malophoc_moi VARCHAR, p_ngay DATE DEFAULT CURRENT_DATE)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_ct ChiTietLopHoc%ROWTYPE;
BEGIN
    SELECT * INTO v_ct FROM ChiTietLopHoc WHERE MaDangKy = p_madangky;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy đăng ký %', p_madangky USING ERRCODE = 'no_data_found';
    END IF;
    -- Khóa CẢ HAI lớp theo thứ tự MaLopHoc tăng dần -> 2 lệnh chuyển ngược chiều không deadlock
    PERFORM 1 FROM LopHoc WHERE MaLopHoc IN (v_ct.MaLopHoc, p_malophoc_moi) ORDER BY MaLopHoc FOR UPDATE;
    PERFORM fn_huy_dang_ky_lop(p_madangky);
    RETURN fn_dang_ky_lop(p_malophoc_moi, v_ct.MaGoiDaMua, p_ngay);
END $$;

-- =============================================================================
-- 5. ĐIỀU CHUYỂN KHO THEO LÔ (QT07, R5)
-- p_ds: '[{"MaLo":"LO_01_02_1","SoLuong":5}, ...]'. Lỗi ở bất kỳ dòng nào -> rollback cả phiếu.
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_dieu_chuyen_kho(
    p_macn_xuat VARCHAR, p_macn_nhan VARCHAR, p_manv VARCHAR, p_ngay DATE, p_ds JSONB)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_ma  VARCHAR;
    r     RECORD;
    v_sp  VARCHAR;
    v_hsd DATE;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['QLCN', 'NVBH'], p_macn_xuat);
    IF p_macn_xuat = p_macn_nhan THEN
        RAISE EXCEPTION 'Chi nhánh xuất và nhận phải khác nhau' USING ERRCODE = 'check_violation';
    END IF;
    IF p_ds IS NULL OR jsonb_array_length(p_ds) = 0 THEN
        RAISE EXCEPTION 'Phiếu điều chuyển rỗng' USING ERRCODE = 'check_violation';
    END IF;

    v_ma := 'DC' || lpad(nextval('seq_ma_phieudc')::TEXT, 5, '0');
    INSERT INTO PhieuDieuChuyen (MaPhieuDieuChuyen, MaCNXuat, MaCNNhan, MaNV, NgayDieuChuyen)
    VALUES (v_ma, p_macn_xuat, p_macn_nhan, p_manv, p_ngay);

    -- Khóa trước mọi dòng tồn liên quan theo thứ tự (MaCN, MaLo)
    PERFORM 1 FROM TonKhoTheoLo
    WHERE MaCN IN (p_macn_xuat, p_macn_nhan)
      AND MaLo IN (SELECT e->>'MaLo' FROM jsonb_array_elements(p_ds) e)
    ORDER BY MaCN, MaLo
    FOR UPDATE;

    FOR r IN
        SELECT (e->>'MaLo')::VARCHAR AS MaLo, (e->>'SoLuong')::INTEGER AS SoLuong
        FROM jsonb_array_elements(p_ds) e
        ORDER BY 1
    LOOP
        IF r.SoLuong IS NULL OR r.SoLuong <= 0 THEN
            RAISE EXCEPTION 'R5: Số lượng điều chuyển lô % phải > 0', r.MaLo USING ERRCODE = 'check_violation';
        END IF;
        SELECT MaSP, HanSuDung INTO v_sp, v_hsd FROM LoHang WHERE MaLo = r.MaLo;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'R5: Không có lô %', r.MaLo USING ERRCODE = 'no_data_found';
        END IF;
        IF v_hsd IS NOT NULL AND v_hsd < p_ngay THEN
            RAISE EXCEPTION 'R5: Lô % đã hết hạn (%)', r.MaLo, v_hsd USING ERRCODE = 'check_violation';
        END IF;

        -- Chỉ trừ khi tồn đủ
        UPDATE TonKhoTheoLo SET SoLuongTon = SoLuongTon - r.SoLuong
        WHERE MaCN = p_macn_xuat AND MaLo = r.MaLo AND SoLuongTon >= r.SoLuong;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'R5: Tồn lô % tại % không đủ % -> hủy toàn bộ phiếu', r.MaLo, p_macn_xuat, r.SoLuong
                USING ERRCODE = 'check_violation';
        END IF;

        INSERT INTO TonKhoTheoLo (MaCN, MaLo, SoLuongTon) VALUES (p_macn_nhan, r.MaLo, r.SoLuong)
        ON CONFLICT (MaCN, MaLo) DO UPDATE SET SoLuongTon = TonKhoTheoLo.SoLuongTon + EXCLUDED.SoLuongTon;

        INSERT INTO ChiTietDieuChuyen (MaPhieuDieuChuyen, MaLo, SoLuong) VALUES (v_ma, r.MaLo, r.SoLuong);

        PERFORM fn_cap_nhat_lo_dang_ban(p_macn_xuat, v_sp, p_ngay);
        PERFORM fn_cap_nhat_lo_dang_ban(p_macn_nhan, v_sp, p_ngay);
    END LOOP;
    RETURN v_ma;
END $$;

-- =============================================================================
-- 6. LỊCH PT 1:1 (QT04, R1). EXCLUDE GiST ở file 10 là chốt chặn cuối cùng.
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_dat_lich_pt(
    p_mahv VARCHAR, p_magoidamua VARCHAR, p_mapt VARCHAR, p_macn VARCHAR,
    p_ngay DATE, p_batdau TIME, p_ketthuc TIME)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_gdm GoiDaMua%ROWTYPE;
    v_ma  VARCHAR;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], p_macn);

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND OR v_gdm.MaHV <> p_mahv THEN
        RAISE EXCEPTION 'R4: Gói % không thuộc hội viên %', p_magoidamua, p_mahv USING ERRCODE = 'check_violation';
    END IF;
    IF (SELECT HinhThucSuDung FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV) <> 'Kèm PT 1:1' THEN
        RAISE EXCEPTION 'R4: Gói % không phải gói PT 1:1', p_magoidamua USING ERRCODE = 'check_violation';
    END IF;
    IF v_gdm.TrangThai <> 'Đang dùng' OR p_ngay < v_gdm.NgayKichHoat OR p_ngay > v_gdm.NgayHetHan
       OR COALESCE(v_gdm.SoBuoiConLai, 1) <= 0 THEN
        RAISE EXCEPTION 'R4: Gói % không còn hiệu lực/buổi tại ngày %', p_magoidamua, p_ngay USING ERRCODE = 'check_violation';
    END IF;
    -- Cùng khóa dòng nhân viên với hàm điều chuyển, trước khi đọc PhanCong.
    PERFORM 1 FROM NhanVien WHERE MaNV = p_mapt AND MaVaiTro = 'GYM' AND TrangThai = 'Đang làm'
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION '% không phải PT đang làm việc', p_mapt USING ERRCODE = 'check_violation';
    END IF;
    -- R2/VĐ5: PT phải được phân công tại đúng chi nhánh vào ngày tập
    IF NOT EXISTS (SELECT 1 FROM PhanCong
                   WHERE MaNV = p_mapt AND MaCN = p_macn
                     AND daterange(NgayBatDau, NgayKetThuc, '[]') @> p_ngay) THEN
        RAISE EXCEPTION 'R2: PT % không được phân công tại % vào ngày %', p_mapt, p_macn, p_ngay
            USING ERRCODE = 'check_violation';
    END IF;

    v_ma := 'PT' || lpad(nextval('seq_ma_lichhen')::TEXT, 6, '0');
    BEGIN
        INSERT INTO LichHen (MaLichHen, MaPT, MaGoiDaMua, MaHV, MaCN, NgayTap, BatDau, KetThuc, TrangThai)
        VALUES (v_ma, p_mapt, p_magoidamua, p_mahv, p_macn, p_ngay, p_batdau, p_ketthuc, 'Đã đặt');
    EXCEPTION WHEN exclusion_violation THEN
        RAISE EXCEPTION 'R1 Overbooking: PT % hoặc hội viên % đã có lịch giao với [% - %) ngày %',
            p_mapt, p_mahv, p_batdau, p_ketthuc, p_ngay USING ERRCODE = 'exclusion_violation';
    END;
    RETURN v_ma;
END $$;

CREATE OR REPLACE FUNCTION fn_huy_lich_pt(p_malichhen VARCHAR)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_lh LichHen%ROWTYPE;
BEGIN
    SELECT * INTO v_lh FROM LichHen WHERE MaLichHen = p_malichhen FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy lịch %', p_malichhen USING ERRCODE = 'no_data_found';
    END IF;
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], v_lh.MaCN);
    IF v_lh.TrangThai <> 'Đã đặt' THEN
        RAISE EXCEPTION 'Lịch % đang "%" không thể hủy', p_malichhen, v_lh.TrangThai USING ERRCODE = 'check_violation';
    END IF;
    UPDATE LichHen SET TrangThai = 'Đã hủy' WHERE MaLichHen = p_malichhen;
END $$;

CREATE OR REPLACE FUNCTION fn_xac_nhan_hoan_thanh_pt(p_malichhen VARCHAR)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_lh   LichHen%ROWTYPE;
    v_manv VARCHAR;
    v_vt   VARCHAR;
    v_cn   VARCHAR;
BEGIN
    SELECT * INTO v_lh FROM LichHen WHERE MaLichHen = p_malichhen FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy lịch %', p_malichhen USING ERRCODE = 'no_data_found';
    END IF;
    v_manv := fn_kiem_tra_quyen(ARRAY['GYM', 'QLCN'], NULL);
    SELECT MaVaiTro, MaCN INTO v_vt, v_cn FROM NhanVien WHERE MaNV = v_manv;
    IF v_vt = 'GYM' AND v_lh.MaPT <> v_manv THEN
        RAISE EXCEPTION 'HLV % chỉ được xác nhận buổi của chính mình (lịch % thuộc %)', v_manv, p_malichhen, v_lh.MaPT
            USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF v_vt = 'QLCN' AND v_lh.MaCN <> v_cn THEN
        RAISE EXCEPTION 'Quản lý chi nhánh % không được xác nhận lịch của %', v_cn, v_lh.MaCN
            USING ERRCODE = 'insufficient_privilege';
    END IF;
    IF v_lh.TrangThai <> 'Đã đặt' THEN
        RAISE EXCEPTION 'Lịch % đang "%" không thể xác nhận hoàn thành', p_malichhen, v_lh.TrangThai
            USING ERRCODE = 'check_violation';
    END IF;
    UPDATE LichHen SET TrangThai = 'Đã hoàn thành' WHERE MaLichHen = p_malichhen;
END $$;

-- =============================================================================
-- 7. ĐIỀU CHUYỂN NHÂN SỰ & CHỐT HOA HỒNG (QT09, R2, Vấn đề 5)
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_dieu_chuyen_nhan_su(p_manv VARCHAR, p_macn_moi VARCHAR, p_ngay_hieu_luc DATE)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_nv    NhanVien%ROWTYPE;
    v_pc    PhanCong%ROWTYPE;
    v_so    INTEGER;
    v_ma    VARCHAR;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['QLT'], NULL);

    SELECT * INTO v_nv FROM NhanVien WHERE MaNV = p_manv FOR NO KEY UPDATE;
    IF NOT FOUND OR v_nv.TrangThai <> 'Đang làm' THEN
        RAISE EXCEPTION 'Nhân viên % không tồn tại hoặc đã nghỉ', p_manv USING ERRCODE = 'check_violation';
    END IF;

    SELECT * INTO v_pc FROM PhanCong
    WHERE MaNV = p_manv AND daterange(NgayBatDau, NgayKetThuc, '[]') @> p_ngay_hieu_luc
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'R2: % không có đợt phân công hiệu lực tại %', p_manv, p_ngay_hieu_luc
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_pc.MaCN = p_macn_moi THEN
        RAISE EXCEPTION '% đang thuộc % rồi', p_manv, p_macn_moi USING ERRCODE = 'check_violation';
    END IF;
    IF v_pc.NgayBatDau >= p_ngay_hieu_luc THEN
        RAISE EXCEPTION 'R2: Ngày hiệu lực % phải sau ngày bắt đầu đợt hiện tại %', p_ngay_hieu_luc, v_pc.NgayBatDau
            USING ERRCODE = 'check_violation';
    END IF;

    -- Mốc hiệu lực có thể ở quá khứ. Bảo toàn cả các buổi đã ghi nhận.
    SELECT COUNT(*) INTO v_so FROM LichHen
    WHERE MaPT = p_manv AND NgayTap >= p_ngay_hieu_luc
      AND TrangThai IN ('Đã đặt', 'Đã hoàn thành') AND MaCN <> p_macn_moi;
    IF v_so > 0 THEN
        RAISE EXCEPTION 'R2: Còn % lịch PT đã đặt hoặc đã hoàn thành ngoài % từ %; cần xử lý trước khi điều chuyển',
            v_so, p_macn_moi, p_ngay_hieu_luc USING ERRCODE = 'check_violation';
    END IF;
    SELECT COUNT(*) INTO v_so FROM XepLichBuoiHoc bh JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
    WHERE bh.MaHLV = p_manv AND bh.NgayHoc >= p_ngay_hieu_luc
      AND bh.TrangThai IN ('Chưa diễn ra', 'Đã dạy') AND pt.MaCN <> p_macn_moi;
    IF v_so > 0 THEN
        RAISE EXCEPTION 'R2: Còn % buổi lớp đã lên lịch hoặc đã dạy ngoài % từ %', v_so, p_macn_moi, p_ngay_hieu_luc
            USING ERRCODE = 'check_violation';
    END IF;

    -- Đóng đợt cũ (ngày trước ngày hiệu lực) -> mở đợt mới -> cập nhật NhanVien.MaCN
    UPDATE PhanCong SET NgayKetThuc = p_ngay_hieu_luc - 1 WHERE MaPhanCong = v_pc.MaPhanCong;

    SELECT 'PC_' || p_manv || '_' ||
           lpad((COALESCE(MAX(substring(MaPhanCong FROM '_([0-9]+)$')::INTEGER), 0) + 1)::TEXT, 2, '0')
    INTO v_ma FROM PhanCong WHERE MaNV = p_manv;

    INSERT INTO PhanCong (MaPhanCong, MaNV, MaCN, NgayBatDau, NgayKetThuc, ThoiDiemGhiNhan)
    VALUES (v_ma, p_manv, p_macn_moi, p_ngay_hieu_luc, NULL, LOCALTIMESTAMP);  -- EXCLUDE R2 chặn chồng ngày

    UPDATE NhanVien SET MaCN = p_macn_moi WHERE MaNV = p_manv;
    RETURN v_ma;
END $$;

CREATE OR REPLACE FUNCTION fn_chot_hoa_hong(p_thang INTEGER, p_nam INTEGER)
RETURNS TABLE (o_mahlv VARCHAR, o_macn VARCHAR, o_sobuoi INTEGER, o_tonghoahong NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_dau  DATE := make_date(p_nam, p_thang, 1);
    v_cuoi DATE := (make_date(p_nam, p_thang, 1) + INTERVAL '1 month - 1 day')::DATE;
    v_thieu INTEGER;
    v_trung INTEGER;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['QLT'], NULL);
    -- Khóa kỳ chốt: 2 lệnh chốt cùng kỳ chạy tuần tự
    PERFORM pg_advisory_xact_lock(hashtext('chot_hoa_hong'), p_nam * 100 + p_thang);

    -- Kỳ đã chốt là snapshot. Mức hoa hồng hiện tại chỉ áp dụng cho kỳ chốt mới.
    IF EXISTS (SELECT FROM BangHoaHong b WHERE b.Thang = p_thang AND b.Nam = p_nam) THEN
        RETURN QUERY
        SELECT b.MaHLV, b.MaCN, b.SoBuoiHoanThanh, b.TongHoaHong
        FROM BangHoaHong b WHERE b.Thang = p_thang AND b.Nam = p_nam
        ORDER BY b.MaHLV, b.MaCN;
        RETURN;
    END IF;
    IF v_cuoi IS NULL OR v_cuoi >= CURRENT_DATE THEN
        RAISE EXCEPTION 'Chỉ chốt kỳ hoa hồng đã kết thúc' USING ERRCODE = 'check_violation';
    END IF;

    -- Lịch hoàn thành THIẾU phân công khớp chi nhánh tại ngày tập
    SELECT COUNT(*) INTO v_thieu FROM LichHen lh
    WHERE lh.TrangThai = 'Đã hoàn thành' AND lh.NgayTap BETWEEN v_dau AND v_cuoi
      AND NOT EXISTS (SELECT 1 FROM PhanCong pc
                      WHERE pc.MaNV = lh.MaPT AND pc.MaCN = lh.MaCN
                        AND daterange(pc.NgayBatDau, pc.NgayKetThuc, '[]') @> lh.NgayTap);
    v_thieu := v_thieu + (
        SELECT COUNT(*) FROM XepLichBuoiHoc bh JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
        WHERE bh.TrangThai = 'Đã dạy' AND bh.NgayHoc BETWEEN v_dau AND v_cuoi
          AND NOT EXISTS (SELECT FROM PhanCong pc
                          WHERE pc.MaNV = bh.MaHLV AND pc.MaCN = pt.MaCN
                            AND daterange(pc.NgayBatDau, pc.NgayKetThuc, '[]') @> bh.NgayHoc)
    );
    -- Lịch khớp NHIỀU hơn 1 đợt phân công (R2 đã chặn, kiểm tra lại cho chắc)
    SELECT COUNT(*) INTO v_trung FROM (
        SELECT lh.MaLichHen FROM LichHen lh JOIN PhanCong pc
          ON pc.MaNV = lh.MaPT AND daterange(pc.NgayBatDau, pc.NgayKetThuc, '[]') @> lh.NgayTap
        WHERE lh.TrangThai = 'Đã hoàn thành' AND lh.NgayTap BETWEEN v_dau AND v_cuoi
        GROUP BY lh.MaLichHen HAVING COUNT(*) > 1) x;
    IF v_thieu > 0 OR v_trung > 0 THEN
        RAISE EXCEPTION 'Không thể chốt %/%: % lịch thiếu phân công, % lịch trùng phân công',
            p_thang, p_nam, v_thieu, v_trung USING ERRCODE = 'check_violation';
    END IF;

    RETURN QUERY
    WITH src AS (
        SELECT lh.MaPT AS MaHLV, lh.MaCN
        FROM LichHen lh
        WHERE lh.TrangThai = 'Đã hoàn thành' AND lh.NgayTap BETWEEN v_dau AND v_cuoi
        UNION ALL
        SELECT bh.MaHLV, pt.MaCN
        FROM XepLichBuoiHoc bh JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
        WHERE bh.TrangThai = 'Đã dạy' AND bh.NgayHoc BETWEEN v_dau AND v_cuoi
    ),
    agg AS (
        SELECT s.MaHLV, s.MaCN, COUNT(*)::INTEGER AS SoBuoi,
               COUNT(*) * COALESCE(nv.MucHoaHongBuoi, 150000) AS TongHH   -- mức áp dụng TẠI KỲ CHỐT
        FROM src s JOIN NhanVien nv ON nv.MaNV = s.MaHLV
        GROUP BY s.MaHLV, s.MaCN, nv.MucHoaHongBuoi
    ),
    ghi AS (
        INSERT INTO BangHoaHong AS b (MaBangHH, MaHLV, MaCN, Thang, Nam, SoBuoiHoanThanh, TongHoaHong, NgayChot)
        SELECT 'HH_' || a.MaHLV || '_' || a.MaCN || '_' || to_char(v_dau, 'YYYYMM'),
                a.MaHLV, a.MaCN, p_thang, p_nam, a.SoBuoi, a.TongHH, CURRENT_DATE
        FROM agg a
        ON CONFLICT (MaHLV, MaCN, Thang, Nam) DO NOTHING
        RETURNING b.MaHLV, b.MaCN, b.SoBuoiHoanThanh, b.TongHoaHong
    )
    SELECT * FROM ghi ORDER BY 1, 2;
END $$;

-- =============================================================================
-- Thu hồi quyền EXECUTE mặc định của PUBLIC trên các thủ tục (cấp lại theo role ở file 14)
-- =============================================================================
REVOKE EXECUTE ON FUNCTION
    fn_checkin(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, TIMESTAMP),
    fn_checkout(VARCHAR, TIMESTAMP),
    fn_thanh_toan(VARCHAR, NUMERIC, VARCHAR, VARCHAR, TIMESTAMP),
    fn_dang_ky_lop(VARCHAR, VARCHAR, DATE),
    fn_huy_dang_ky_lop(VARCHAR),
    fn_chuyen_lop(VARCHAR, VARCHAR, DATE),
    fn_dieu_chuyen_kho(VARCHAR, VARCHAR, VARCHAR, DATE, JSONB),
    fn_dat_lich_pt(VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE, TIME, TIME),
    fn_huy_lich_pt(VARCHAR),
    fn_xac_nhan_hoan_thanh_pt(VARCHAR),
    fn_dieu_chuyen_nhan_su(VARCHAR, VARCHAR, DATE),
    fn_chot_hoa_hong(INTEGER, INTEGER),
    fn_kiem_tra_quyen(TEXT[], VARCHAR),
    fn_tao_partition_checkin(DATE),
    fn_cap_nhat_lo_dang_ban(VARCHAR, VARCHAR, DATE),
    fn_tinh_lai_lan_checkin_cuoi(VARCHAR)
FROM PUBLIC;

-- Thu gọn HoiVien sau khi nạp cột suy diễn (tránh dead tuple ảnh hưởng phép đo T4)
VACUUM (FULL, ANALYZE) HoiVien;

-- Kiểm tra nhanh: LanCheckInCuoi khớp 100% MAX(ThoiGianVao) (kỳ vọng so_lech = 0)
SELECT COUNT(*) AS so_hoivien,
       COUNT(*) FILTER (WHERE hv.LanCheckInCuoi IS DISTINCT FROM x.MaxVao) AS so_lech
FROM HoiVien hv
LEFT JOIN (SELECT MaHV, MAX(ThoiGianVao) AS MaxVao FROM CheckIn GROUP BY MaHV) x ON x.MaHV = hv.MaHV;

-- Danh sách thủ tục/trigger T3 đã tạo
SELECT p.proname AS ten_ham, pg_get_function_identity_arguments(p.oid) AS tham_so,
       CASE WHEN p.prosecdef THEN 'SECURITY DEFINER' ELSE 'INVOKER' END AS che_do
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND (p.proname LIKE 'fn\_%' OR p.proname LIKE 'trg\_fn\_%')
ORDER BY p.proname;
