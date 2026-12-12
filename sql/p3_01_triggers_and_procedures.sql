-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: p3_01_triggers_and_procedures.sql
-- Mô tả: Cài đặt giao dịch nghiệp vụ, Stored Procedure, Trigger & Khóa đồng thời
--        cho toàn bộ 5 phân hệ (QT01 -> QT09).
-- =============================================================================

-- Bảng chống cộng điểm lặp (Idempotency cho QT08 - Lộc)
CREATE TABLE IF NOT EXISTS LogTichDiem (
    MaThanhToan     VARCHAR(25) PRIMARY KEY REFERENCES ThanhToan(MaThanhToan),
    MaHV            VARCHAR(20) NOT NULL REFERENCES HoiVien(MaHV),
    DiemCong        INTEGER     NOT NULL CHECK (DiemCong >= 0),
    ThoiDiemXuLy    TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- =============================================================================
-- PHÂN HỆ 1 (QT01 & QT08 - LỘC): HỘI VIÊN, TÍCH ĐIỂM & XÉT HẠNG
-- =============================================================================

-- 1.1. Đăng ký hội viên mới + khởi tạo lịch sử hạng 'H01' nguyên tử
CREATE OR REPLACE PROCEDURE sp_dang_ky_hoi_vien(
    p_mahv      VARCHAR(20),
    p_tenhv     VARCHAR(100),
    p_email     VARCHAR(120),
    p_sdt       VARCHAR(20),
    p_cccd      VARCHAR(20),
    p_gioitinh  VARCHAR(10),
    p_ngaysinh  DATE DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM HoiVien WHERE SoDienThoai = p_sdt OR CCCD = p_cccd) THEN
        RAISE EXCEPTION 'Số điện thoại (%) hoặc CCCD (%) đã tồn tại trong hệ thống.', p_sdt, p_cccd;
    END IF;

    INSERT INTO HoiVien (MaHV, TenHV, TongDiem, MaHangHienTai, Email, SoDienThoai, CCCD, GioiTinh, NgaySinh, NgayDangKy)
    VALUES (p_mahv, p_tenhv, 0, 'H01', p_email, p_sdt, p_cccd, p_gioitinh, p_ngaysinh, CURRENT_DATE);

    INSERT INTO LichSuHang (MaHV, MaHang, NgayDatHang)
    VALUES (p_mahv, 'H01', CURRENT_DATE);
END;
$$;

-- 1.2. Trigger tự động cộng điểm & nâng hạng khi ThanhToan = 'Thành Công'
--      Bảo đảm: Idempotent (chống lặp) + Khóa dòng HoiVien (FOR UPDATE) + Chỉ nâng hạng
CREATE OR REPLACE FUNCTION fn_trg_thanh_toan_cong_diem()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_mahv          VARCHAR(20);
    v_diem_cong     INTEGER;
    v_diem_moi      INTEGER;
    v_hang_cu       VARCHAR(10);
    v_diem_hang_cu  INTEGER;
    v_hang_moi      VARCHAR(10);
    v_diem_hang_moi INTEGER;
BEGIN
    IF NEW.TrangThai <> 'Thành Công' THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.TrangThai = 'Thành Công' THEN
        RETURN NEW;
    END IF;

    SELECT MaHV INTO v_mahv FROM HoaDon WHERE MaHD = NEW.MaHD;
    IF v_mahv IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy hóa đơn % để cộng điểm.', NEW.MaHD;
    END IF;

    v_diem_cong := FLOOR(NEW.SoTien / 100000.0)::INTEGER;

    -- Chống gửi lặp cùng một giao dịch thanh toán
    INSERT INTO LogTichDiem (MaThanhToan, MaHV, DiemCong)
    VALUES (NEW.MaThanhToan, v_mahv, v_diem_cong)
    ON CONFLICT (MaThanhToan) DO NOTHING;

    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    -- Khóa dòng hội viên để chống mất điểm khi 2 thanh toán chạy đồng thời
    SELECT TongDiem, MaHangHienTai
    INTO v_diem_moi, v_hang_cu
    FROM HoiVien
    WHERE MaHV = v_mahv
    FOR UPDATE;

    v_diem_moi := v_diem_moi + v_diem_cong;

    SELECT DiemToiThieu INTO v_diem_hang_cu
    FROM HangHoiVien WHERE MaHang = v_hang_cu;

    SELECT MaHang, DiemToiThieu
    INTO v_hang_moi, v_diem_hang_moi
    FROM HangHoiVien
    WHERE DiemToiThieu <= v_diem_moi
    ORDER BY DiemToiThieu DESC
    LIMIT 1;

    -- Chỉ nâng hạng, không hạ hạng
    IF v_hang_moi IS NOT NULL AND v_diem_hang_moi > COALESCE(v_diem_hang_cu, -1) THEN
        UPDATE HoiVien
        SET TongDiem = v_diem_moi,
            MaHangHienTai = v_hang_moi
        WHERE MaHV = v_mahv;

        INSERT INTO LichSuHang (MaHV, MaHang, NgayDatHang)
        VALUES (v_mahv, v_hang_moi, CURRENT_DATE)
        ON CONFLICT (MaHV, MaHang) DO NOTHING;
    ELSE
        UPDATE HoiVien
        SET TongDiem = v_diem_moi
        WHERE MaHV = v_mahv;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_thanh_toan_cong_diem ON ThanhToan;
CREATE TRIGGER trg_thanh_toan_cong_diem
AFTER INSERT OR UPDATE OF TrangThai ON ThanhToan
FOR EACH ROW
EXECUTE FUNCTION fn_trg_thanh_toan_cong_diem();

-- =============================================================================
-- PHÂN HỆ 2 (QT02 & QT07 - HẢI): HÓA ĐƠN, THANH TOÁN & KHO/LÔ
-- =============================================================================

-- 2.1. Trigger kiểm tra khớp loại Sản phẩm/Dịch vụ với MaLo trên ChiTietHoaDon
CREATE OR REPLACE FUNCTION fn_trg_kiem_tra_cthd()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_loai      VARCHAR(15);
    v_masp_lo   VARCHAR(20);
BEGIN
    SELECT Loai INTO v_loai FROM SanPhamDichVu WHERE MaSPDV = NEW.MaSPDV;
    IF v_loai IS NULL THEN
        RAISE EXCEPTION 'Mã sản phẩm/dịch vụ % không tồn tại.', NEW.MaSPDV;
    END IF;

    IF v_loai = 'DichVu' AND NEW.MaLo IS NOT NULL THEN
        RAISE EXCEPTION 'Dịch vụ % không được gắn mã lô hàng (%).', NEW.MaSPDV, NEW.MaLo;
    END IF;

    IF v_loai = 'SanPham' THEN
        IF NEW.MaLo IS NULL THEN
            RAISE EXCEPTION 'Sản phẩm vật lý % bắt buộc phải chọn lô hàng xuất bán.', NEW.MaSPDV;
        END IF;
        SELECT MaSP INTO v_masp_lo FROM LoHang WHERE MaLo = NEW.MaLo;
        IF v_masp_lo IS DISTINCT FROM NEW.MaSPDV THEN
            RAISE EXCEPTION 'Lô % không thuộc sản phẩm %.', NEW.MaLo, NEW.MaSPDV;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_kiem_tra_cthd ON ChiTietHoaDon;
CREATE TRIGGER trg_kiem_tra_cthd
BEFORE INSERT OR UPDATE ON ChiTietHoaDon
FOR EACH ROW
EXECUTE FUNCTION fn_trg_kiem_tra_cthd();

-- 2.2. Xác nhận thanh toán: Trừ tồn kho FEFO + Sinh GoiDaMua + Kích hoạt cộng điểm
CREATE OR REPLACE PROCEDURE sp_xac_nhan_thanh_toan(
    p_mathanhtoan   VARCHAR(25),
    p_mahd          VARCHAR(25),
    p_sotien        NUMERIC(14,2),
    p_phuongthuc    VARCHAR(30),
    p_magiaodich    VARCHAR(60) DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_hd        RECORD;
    v_item      RECORD;
    v_ton       INTEGER;
    v_lo_ke     VARCHAR(25);
    v_i         INTEGER;
    v_gdm_id    VARCHAR(25);
BEGIN
    -- Chống lặp thanh toán
    IF EXISTS (SELECT 1 FROM ThanhToan WHERE MaHD = p_mahd AND TrangThai = 'Thành Công') THEN
        RETURN;
    END IF;

    SELECT * INTO v_hd FROM HoaDon WHERE MaHD = p_mahd FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Hóa đơn % không tồn tại.', p_mahd;
    END IF;
    IF v_hd.TrangThai = 'Đã hủy' THEN
        RAISE EXCEPTION 'Hóa đơn % đã bị hủy, không thể thanh toán.', p_mahd;
    END IF;
    IF p_sotien <> v_hd.TongHoaDonKhuyenMai THEN
        RAISE EXCEPTION 'Số tiền thanh toán (%) không khớp giá trị hóa đơn (%).', p_sotien, v_hd.TongHoaDonKhuyenMai;
    END IF;

    -- Khóa & trừ tồn kho theo thứ tự tăng dần MaLo tránh deadlock
    FOR v_item IN
        SELECT ct.MaSPDV, ct.SoLuong, ct.MaLo
        FROM ChiTietHoaDon ct
        WHERE ct.MaHD = p_mahd AND ct.MaLo IS NOT NULL
        ORDER BY ct.MaLo ASC
    LOOP
        SELECT SoLuongTon INTO v_ton
        FROM TonKhoTheoLo
        WHERE MaCN = v_hd.MaCN AND MaLo = v_item.MaLo
        FOR UPDATE;

        IF v_ton IS NULL OR v_ton < v_item.SoLuong THEN
            RAISE EXCEPTION 'Không đủ tồn kho cho lô % tại chi nhánh % (còn %, cần %).',
                v_item.MaLo, v_hd.MaCN, COALESCE(v_ton, 0), v_item.SoLuong;
        END IF;

        UPDATE TonKhoTheoLo
        SET SoLuongTon = SoLuongTon - v_item.SoLuong
        WHERE MaCN = v_hd.MaCN AND MaLo = v_item.MaLo;

        -- Nếu lô đang bán hết hàng, chuyển LoDangBan sang lô kế tiếp còn hạn theo FEFO
        IF (v_ton - v_item.SoLuong) = 0 THEN
            SELECT tk.MaLo INTO v_lo_ke
            FROM TonKhoTheoLo tk
            JOIN LoHang lh ON lh.MaLo = tk.MaLo
            WHERE tk.MaCN = v_hd.MaCN
              AND lh.MaSP = v_item.MaSPDV
              AND tk.SoLuongTon > 0
              AND (lh.HanSuDung IS NULL OR lh.HanSuDung >= CURRENT_DATE)
            ORDER BY lh.HanSuDung ASC NULLS LAST, lh.NgaySanXuat ASC, tk.MaLo ASC
            LIMIT 1;

            IF v_lo_ke IS NOT NULL THEN
                UPDATE LoDangBan SET MaLo = v_lo_ke WHERE MaCN = v_hd.MaCN AND MaSP = v_item.MaSPDV;
            ELSE
                DELETE FROM LoDangBan WHERE MaCN = v_hd.MaCN AND MaSP = v_item.MaSPDV;
            END IF;
        END IF;
    END LOOP;

    -- Sinh quyền gói độc lập theo số lượng dịch vụ đã mua
    FOR v_item IN
        SELECT ct.MaSPDV, ct.SoLuong, dv.SoBuoi
        FROM ChiTietHoaDon ct
        JOIN ThoiHanDichVu dv ON dv.MaDV = ct.MaSPDV
        WHERE ct.MaHD = p_mahd
    LOOP
        FOR v_i IN 1..v_item.SoLuong LOOP
            v_gdm_id := 'GDM_' || p_mahd || '_' || v_item.MaSPDV || '_' || v_i;
            INSERT INTO GoiDaMua (MaGoiDaMua, MaHD, MaDV, MaHV, SoBuoiConLai, TrangThai)
            VALUES (v_gdm_id, p_mahd, v_item.MaSPDV, v_hd.MaHV, v_item.SoBuoi, 'Chưa kích hoạt');
        END LOOP;
    END LOOP;

    UPDATE HoaDon SET TrangThai = 'Đã thanh toán' WHERE MaHD = p_mahd;

    -- Ghi nhận thanh toán (tự động kích hoạt trigger cộng điểm của Lộc)
    INSERT INTO ThanhToan (MaThanhToan, MaHD, SoTien, PhuongThuc, MaGiaoDich, ThoiGian, TrangThai)
    VALUES (p_mathanhtoan, p_mahd, p_sotien, p_phuongthuc, p_magiaodich, CURRENT_TIMESTAMP, 'Thành Công');
END;
$$;

-- 2.3. Điều chuyển kho nội bộ giữa 2 chi nhánh (khóa theo thứ tự tránh deadlock)
CREATE OR REPLACE PROCEDURE sp_dieu_chuyen_kho(
    p_maphieu   VARCHAR(20),
    p_cn_xuat   VARCHAR(10),
    p_cn_nhan   VARCHAR(10),
    p_manv      VARCHAR(15),
    p_malo      VARCHAR(25),
    p_soluong   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_hsd       DATE;
    v_ton_xuat  INTEGER;
BEGIN
    IF p_cn_xuat = p_cn_nhan THEN
        RAISE EXCEPTION 'Chi nhánh xuất và nhận không được trùng nhau (%).', p_cn_xuat;
    END IF;

    SELECT HanSuDung INTO v_hsd FROM LoHang WHERE MaLo = p_malo;
    IF v_hsd IS NOT NULL AND v_hsd < CURRENT_DATE THEN
        RAISE EXCEPTION 'Lô hàng % đã hết hạn (%), không thể điều chuyển.', p_malo, v_hsd;
    END IF;

    -- Khóa dòng tồn kho xuất
    SELECT SoLuongTon INTO v_ton_xuat
    FROM TonKhoTheoLo
    WHERE MaCN = p_cn_xuat AND MaLo = p_malo
    FOR UPDATE;

    IF v_ton_xuat IS NULL OR v_ton_xuat < p_soluong THEN
        RAISE EXCEPTION 'Tồn kho xuất không đủ tại % (còn %, cần %).', p_cn_xuat, COALESCE(v_ton_xuat, 0), p_soluong;
    END IF;

    INSERT INTO PhieuDieuChuyen (MaPhieuDieuChuyen, MaCNXuat, MaCNNhan, MaNV, NgayDieuChuyen)
    VALUES (p_maphieu, p_cn_xuat, p_cn_nhan, p_manv, CURRENT_DATE);

    INSERT INTO ChiTietDieuChuyen (MaPhieuDieuChuyen, MaLo, SoLuong)
    VALUES (p_maphieu, p_malo, p_soluong);

    UPDATE TonKhoTheoLo
    SET SoLuongTon = SoLuongTon - p_soluong
    WHERE MaCN = p_cn_xuat AND MaLo = p_malo;

    INSERT INTO TonKhoTheoLo (MaCN, MaLo, SoLuongTon)
    VALUES (p_cn_nhan, p_malo, p_soluong)
    ON CONFLICT (MaCN, MaLo) DO UPDATE
    SET SoLuongTon = TonKhoTheoLo.SoLuongTon + EXCLUDED.SoLuongTon;
END;
$$;

-- =============================================================================
-- PHÂN HỆ 3 (QT03 & QT06 - VINH): KÍCH HOẠT GÓI & CHECK-IN SỬ DỤNG DỊCH VỤ
-- =============================================================================

-- 3.1. Kích hoạt gói đã mua
CREATE OR REPLACE PROCEDURE sp_kich_hoat_goi(
    p_magoidamua    VARCHAR(25),
    p_mahv          VARCHAR(20),
    p_ngay_kh       DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_gdm       RECORD;
    v_thoihan   VARCHAR(30);
    v_so_ngay   INTEGER;
BEGIN
    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy gói %.', p_magoidamua;
    END IF;
    IF v_gdm.MaHV <> p_mahv THEN
        RAISE EXCEPTION 'Gói % không thuộc hội viên %.', p_magoidamua, p_mahv;
    END IF;
    IF v_gdm.TrangThai <> 'Chưa kích hoạt' THEN
        RAISE EXCEPTION 'Gói % đang ở trạng thái %, không thể kích hoạt lại.', p_magoidamua, v_gdm.TrangThai;
    END IF;

    SELECT ThoiHan INTO v_thoihan FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV;
    v_so_ngay := CASE
        WHEN v_thoihan LIKE '1 %'  THEN 30
        WHEN v_thoihan LIKE '2 %'  THEN 60
        WHEN v_thoihan LIKE '3 %'  THEN 90
        WHEN v_thoihan LIKE '4 %'  THEN 120
        WHEN v_thoihan LIKE '6 %'  THEN 180
        WHEN v_thoihan LIKE '8 %'  THEN 240
        WHEN v_thoihan LIKE '9 %'  THEN 270
        WHEN v_thoihan LIKE '12 %' THEN 365
        ELSE 730
    END;

    UPDATE GoiDaMua
    SET NgayKichHoat = p_ngay_kh,
        NgayHetHan = p_ngay_kh + v_so_ngay,
        TrangThai = 'Đang dùng'
    WHERE MaGoiDaMua = p_magoidamua;
END;
$$;

-- 3.2. Check-in & ghi nhận sử dụng dịch vụ (khóa gói chống 2 phiên trừ lượt cuối)
CREATE OR REPLACE PROCEDURE sp_checkin_su_dung(
    p_macheckin     VARCHAR(25),
    p_mahv          VARCHAR(20),
    p_macn          VARCHAR(10),
    p_maletan       VARCHAR(15),
    p_cuakiemsoat   VARCHAR(50),
    p_magoidamua    VARCHAR(25),
    p_malichhen_pt  VARCHAR(25) DEFAULT NULL,
    p_mabuoi_hoc    VARCHAR(25) DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_gdm       RECORD;
    v_hinhthuc  VARCHAR(30);
BEGIN
    -- Chống quét lặp cùng mã check-in
    IF EXISTS (SELECT 1 FROM CheckIn WHERE MaCheckIn = p_macheckin) THEN
        RETURN;
    END IF;

    IF p_malichhen_pt IS NOT NULL AND p_mabuoi_hoc IS NOT NULL THEN
        RAISE EXCEPTION 'Một dòng sử dụng dịch vụ không thể gắn đồng thời cả lịch PT và buổi học.';
    END IF;

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND OR v_gdm.MaHV <> p_mahv THEN
        RAISE EXCEPTION 'Gói % không hợp lệ hoặc không thuộc hội viên %.', p_magoidamua, p_mahv;
    END IF;
    IF v_gdm.TrangThai <> 'Đang dùng' OR CURRENT_DATE < v_gdm.NgayKichHoat OR CURRENT_DATE > v_gdm.NgayHetHan THEN
        RAISE EXCEPTION 'Gói % không trong thời hạn sử dụng.', p_magoidamua;
    END IF;

    SELECT HinhThucSuDung INTO v_hinhthuc FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV;

    -- Với gói tính lượt (Gym theo lượt / Lớp cố định), khóa & trừ buổi lúc check-in
    IF v_gdm.SoBuoiConLai IS NOT NULL AND v_hinhthuc <> 'Kèm PT 1:1' THEN
        IF v_gdm.SoBuoiConLai <= 0 THEN
            RAISE EXCEPTION 'Gói % đã hết số buổi còn lại.', p_magoidamua;
        END IF;

        UPDATE GoiDaMua
        SET SoBuoiConLai = SoBuoiConLai - 1,
            TrangThai = CASE WHEN SoBuoiConLai - 1 = 0 THEN 'Đã dùng hết' ELSE TrangThai END
        WHERE MaGoiDaMua = p_magoidamua;
    END IF;

    INSERT INTO CheckIn (MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, CuaKiemSoat)
    VALUES (p_macheckin, p_mahv, p_macn, p_maletan, CURRENT_TIMESTAMP, p_cuakiemsoat);

    INSERT INTO ChiTietSuDungDichVu (MaSuDung, MaCheckIn, MaGoiDaMua, MaLichHenPT, MaBuoiHoc)
    VALUES ('SD_' || p_macheckin, p_macheckin, p_magoidamua, p_malichhen_pt, p_mabuoi_hoc);
END;
$$;

-- =============================================================================
-- PHÂN HỆ 4 (QT05 - HỌC): LỚP HỌC YOGA / GROUPX
-- =============================================================================

-- 4.1. Đăng ký lớp cố định (khóa dòng LopHoc chống vượt sĩ số suất cuối)
CREATE OR REPLACE PROCEDURE sp_dang_ky_lop(
    p_madangky      VARCHAR(25),
    p_malophoc      VARCHAR(20),
    p_magoidamua    VARCHAR(25),
    p_mahv          VARCHAR(20)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_lop   RECORD;
    v_gdm   RECORD;
BEGIN
    SELECT * INTO v_lop FROM LopHoc WHERE MaLopHoc = p_malophoc FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lớp học % không tồn tại.', p_malophoc;
    END IF;
    IF v_lop.SoLuongDaDangKy >= v_lop.SoLuongToiDa THEN
        RAISE EXCEPTION 'Lớp % đã đủ sĩ số tối đa (%).', p_malophoc, v_lop.SoLuongToiDa;
    END IF;

    IF EXISTS (
        SELECT 1 FROM ChiTietLopHoc
        WHERE MaLopHoc = p_malophoc AND MaHV = p_mahv AND TrangThai = 'Đang học'
    ) THEN
        RAISE EXCEPTION 'Hội viên % đã đăng ký lớp % trước đó.', p_mahv, p_malophoc;
    END IF;

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua;
    IF NOT FOUND OR v_gdm.MaHV <> p_mahv OR v_gdm.TrangThai <> 'Đang dùng' THEN
        RAISE EXCEPTION 'Gói dịch vụ % không hợp lệ để đăng ký lớp.', p_magoidamua;
    END IF;

    INSERT INTO ChiTietLopHoc (MaDangKy, MaLopHoc, MaGoiDaMua, MaHV, NgayDangKy, TrangThai)
    VALUES (p_madangky, p_malophoc, p_magoidamua, p_mahv, CURRENT_DATE, 'Đang học');

    UPDATE LopHoc
    SET SoLuongDaDangKy = SoLuongDaDangKy + 1
    WHERE MaLopHoc = p_malophoc;
END;
$$;

-- 4.2. Hủy đăng ký lớp & hoàn trả 1 chỗ
CREATE OR REPLACE PROCEDURE sp_huy_dang_ky_lop(p_madangky VARCHAR(25))
LANGUAGE plpgsql
AS $$
DECLARE
    v_dk RECORD;
BEGIN
    SELECT * INTO v_dk FROM ChiTietLopHoc WHERE MaDangKy = p_madangky FOR UPDATE;
    IF NOT FOUND OR v_dk.TrangThai <> 'Đang học' THEN
        RAISE EXCEPTION 'Đăng ký % không tồn tại hoặc không ở trạng thái Đang học.', p_madangky;
    END IF;

    PERFORM 1 FROM LopHoc WHERE MaLopHoc = v_dk.MaLopHoc FOR UPDATE;

    UPDATE ChiTietLopHoc SET TrangThai = 'Đã hủy chỗ' WHERE MaDangKy = p_madangky;
    UPDATE LopHoc SET SoLuongDaDangKy = SoLuongDaDangKy - 1 WHERE MaLopHoc = v_dk.MaLopHoc;
END;
$$;

-- 4.3. Trigger chặn trùng phòng tập hoặc trùng HLV trên XepLichBuoiHoc
CREATE OR REPLACE FUNCTION fn_trg_kiem_tra_buoi_hoc()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.TrangThai = 'Hủy' THEN
        RETURN NEW;
    END IF;

    IF EXISTS (
        SELECT 1 FROM XepLichBuoiHoc
        WHERE MaBuoiHoc <> NEW.MaBuoiHoc
          AND NgayHoc = NEW.NgayHoc
          AND TrangThai <> 'Hủy'
          AND GioBatDau < NEW.GioKetThuc
          AND GioKetThuc > NEW.GioBatDau
          AND (MaPhong = NEW.MaPhong OR MaHLV = NEW.MaHLV)
    ) THEN
        RAISE EXCEPTION 'Xung đột lịch buổi học ngày % (% - %): trùng phòng % hoặc HLV %.',
            NEW.NgayHoc, NEW.GioBatDau, NEW.GioKetThuc, NEW.MaPhong, NEW.MaHLV;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_kiem_tra_buoi_hoc ON XepLichBuoiHoc;
CREATE TRIGGER trg_kiem_tra_buoi_hoc
BEFORE INSERT OR UPDATE ON XepLichBuoiHoc
FOR EACH ROW
EXECUTE FUNCTION fn_trg_kiem_tra_buoi_hoc();

-- =============================================================================
-- PHÂN HỆ 5 (QT04 & QT09 - PHONG): ĐẶT LỊCH PT 1:1 & ĐIỀU CHUYỂN NHÂN SỰ
-- =============================================================================

-- 5.1. Đặt lịch PT 1:1 (chống Overbooking cả PT & HV toàn chuỗi, tự lấy CN từ PhanCong)
CREATE OR REPLACE PROCEDURE sp_dat_lich_pt(
    p_malichhen     VARCHAR(25),
    p_mapt          VARCHAR(15),
    p_magoidamua    VARCHAR(25),
    p_mahv          VARCHAR(20),
    p_ngaytap       DATE,
    p_batdau        TIME,
    p_ketthuc       TIME
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_gdm       RECORD;
    v_hinhthuc  VARCHAR(30);
    v_macn      VARCHAR(10);
BEGIN
    -- Khóa mức phiên giao dịch theo (PT, Ngày) và (HV, Ngày) để chặn đặt trùng đồng thời
    PERFORM pg_advisory_xact_lock(hashtext('PT_' || p_mapt || '_' || p_ngaytap::TEXT));
    PERFORM pg_advisory_xact_lock(hashtext('HV_' || p_mahv || '_' || p_ngaytap::TEXT));

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND OR v_gdm.MaHV <> p_mahv THEN
        RAISE EXCEPTION 'Gói % không thuộc hội viên %.', p_magoidamua, p_mahv;
    END IF;

    SELECT HinhThucSuDung INTO v_hinhthuc FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV;
    IF v_hinhthuc <> 'Kèm PT 1:1' THEN
        RAISE EXCEPTION 'Gói % không phải gói Kèm PT 1:1.', p_magoidamua;
    END IF;
    IF v_gdm.TrangThai <> 'Đang dùng' OR p_ngaytap < v_gdm.NgayKichHoat OR p_ngaytap > v_gdm.NgayHetHan THEN
        RAISE EXCEPTION 'Gói PT % không hợp lệ tại ngày %.', p_magoidamua, p_ngaytap;
    END IF;
    IF COALESCE(v_gdm.SoBuoiConLai, 0) <= 0 THEN
        RAISE EXCEPTION 'Gói PT % đã hết số buổi.', p_magoidamua;
    END IF;

    -- Lấy đúng chi nhánh PT công tác tại ngày tập
    SELECT MaCN INTO v_macn
    FROM PhanCong
    WHERE MaNV = p_mapt
      AND p_ngaytap >= NgayBatDau
      AND (NgayKetThuc IS NULL OR p_ngaytap <= NgayKetThuc)
    ORDER BY NgayBatDau DESC
    LIMIT 1;

    IF v_macn IS NULL THEN
        RAISE EXCEPTION 'PT % không có lịch phân công chi nhánh tại ngày %.', p_mapt, p_ngaytap;
    END IF;

    -- Chặn trùng khung giờ với cả PT và Hội viên trên toàn hệ thống
    IF EXISTS (
        SELECT 1 FROM LichHen
        WHERE NgayTap = p_ngaytap
          AND TrangThai IN ('Đã đặt', 'Đã hoàn thành')
          AND BatDau < p_ketthuc
          AND KetThuc > p_batdau
          AND (MaPT = p_mapt OR MaHV = p_mahv)
    ) THEN
        RAISE EXCEPTION 'Xung đột lịch tập ngày % (% - %) của PT % hoặc Hội viên %.',
            p_ngaytap, p_batdau, p_ketthuc, p_mapt, p_mahv;
    END IF;

    INSERT INTO LichHen (MaLichHen, MaPT, MaGoiDaMua, MaHV, MaCN, NgayTap, BatDau, KetThuc, TrangThai)
    VALUES (p_malichhen, p_mapt, p_magoidamua, p_mahv, v_macn, p_ngaytap, p_batdau, p_ketthuc, 'Đã đặt');

    UPDATE GoiDaMua
    SET SoBuoiConLai = SoBuoiConLai - 1,
        TrangThai = CASE WHEN SoBuoiConLai - 1 = 0 THEN 'Đã dùng hết' ELSE TrangThai END
    WHERE MaGoiDaMua = p_magoidamua;
END;
$$;

-- 5.2. Điều chuyển nhân sự giữa các chi nhánh nguyên tử
CREATE OR REPLACE PROCEDURE sp_dieu_chuyen_nhan_su(
    p_maphancong_moi    VARCHAR(20),
    p_manv              VARCHAR(15),
    p_macn_moi          VARCHAR(10),
    p_ngay_chuyen       DATE
)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM 1 FROM NhanVien WHERE MaNV = p_manv FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Nhân viên % không tồn tại.', p_manv;
    END IF;

    UPDATE PhanCong
    SET NgayKetThuc = p_ngay_chuyen - 1
    WHERE MaNV = p_manv AND NgayKetThuc IS NULL;

    INSERT INTO PhanCong (MaPhanCong, MaNV, MaCN, NgayBatDau, NgayKetThuc, ThoiDiemGhiNhan)
    VALUES (p_maphancong_moi, p_manv, p_macn_moi, p_ngay_chuyen, NULL, CURRENT_TIMESTAMP);

    UPDATE NhanVien SET MaCN = p_macn_moi WHERE MaNV = p_manv;
END;
$$;