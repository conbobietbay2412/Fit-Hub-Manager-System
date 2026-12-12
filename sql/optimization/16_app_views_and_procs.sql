-- =============================================================================
-- FITLIFE HUB - APPLICATION LAYER ADDITIVE SCRIPT
-- File: 16_app_views_and_procs.sql
-- Mô tả: Bổ sung các View (security_barrier) và Stored Function (SECURITY DEFINER)
--        còn thiếu để tầng Web Application (Backend) vận hành đầy đủ QT01..QT10
--        mà vẫn tuân thủ 100% cơ chế REVOKE ALL bảng gốc của T3 (file 14).
-- Điều kiện: Chạy SAU sql/optimization/run_t3_all.sql (09 -> 15).
-- Idempotent: CREATE OR REPLACE / IF NOT EXISTS. KHÔNG sửa dữ liệu hay object T3.
-- =============================================================================

-- =============================================================================
-- 0. SEQUENCES BỔ SUNG (nối tiếp mã hiện có, an toàn đồng thời)
-- =============================================================================
CREATE SEQUENCE IF NOT EXISTS seq_ma_hoivien;
CREATE SEQUENCE IF NOT EXISTS seq_ma_hoadon;
CREATE SEQUENCE IF NOT EXISTS seq_ma_phieunhap;
CREATE SEQUENCE IF NOT EXISTS seq_ma_lohang;
CREATE SEQUENCE IF NOT EXISTS seq_ma_lophoc;
CREATE SEQUENCE IF NOT EXISTS seq_ma_danhgia;

SELECT setval('seq_ma_hoivien',   GREATEST(COALESCE((SELECT MAX(substring(MaHV FROM '^HV([0-9]+)$')::BIGINT) FROM HoiVien), 0), (SELECT last_value FROM seq_ma_hoivien)));
SELECT setval('seq_ma_hoadon',    GREATEST(COALESCE((SELECT MAX(substring(MaHD FROM '^HD([0-9]+)$')::BIGINT) FROM HoaDon), 0), (SELECT last_value FROM seq_ma_hoadon)));
SELECT setval('seq_ma_phieunhap', GREATEST(COALESCE((SELECT MAX(substring(MaPhieu FROM '^PN([0-9]+)$')::BIGINT) FROM PhieuNhap), 0), (SELECT last_value FROM seq_ma_phieunhap)));
SELECT setval('seq_ma_lohang',    GREATEST(COALESCE((SELECT MAX(substring(MaLo FROM '^LO_APP_([0-9]+)$')::BIGINT) FROM LoHang), 0), 1));
SELECT setval('seq_ma_lophoc',    GREATEST(COALESCE((SELECT MAX(substring(MaLopHoc FROM '^LH([0-9]+)$')::BIGINT) FROM LopHoc), 0), (SELECT last_value FROM seq_ma_lophoc)));
SELECT setval('seq_ma_danhgia',   GREATEST(COALESCE((SELECT MAX(substring(MaDanhGia FROM '^DG([0-9]+)$')::BIGINT) FROM DanhGiaHLV), 0), (SELECT last_value FROM seq_ma_danhgia)));

-- =============================================================================
-- 1. SECURITY-BARRIER VIEWS BỔ SUNG
-- =============================================================================

-- 1.1 Chi nhánh & Phòng tập
CREATE OR REPLACE VIEW v_chinhanh_phongtap WITH (security_barrier = true) AS
SELECT cn.MaCN, cn.TenCN, cn.DiaChi, cn.SoDienThoai, cn.GioMoCua, cn.GioDongCua,
       pt.MaPhong, pt.TenPhong, pt.LoaiPhong, pt.SucChua
FROM ChiNhanh cn
LEFT JOIN PhongTap pt ON pt.MaCN = cn.MaCN
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = cn.MaCN);

-- 1.2 Khuyến mãi đang chạy / hợp lệ theo chi nhánh
CREATE OR REPLACE VIEW v_khuyenmai_hop_le WITH (security_barrier = true) AS
SELECT km.MaKM, km.TenKM, km.MaCode, km.PhanTramGiam, km.GiamToiDa,
       km.GiaToiThieuApDung, km.MaHangToiThieu, km.NgayBatDau, km.NgayKetThuc,
       km.SoLuong, km.SoLuongDaDung, km.TrangThai,
       COALESCE(
           (SELECT ARRAY_AGG(kmcn.MaCN ORDER BY kmcn.MaCN)
            FROM KhuyenMaiChiNhanh kmcn WHERE kmcn.MaKM = km.MaKM),
           ARRAY[]::VARCHAR[]
       ) AS DanhSachChiNhanh
FROM KhuyenMai km
WHERE km.TrangThai = 'DangChay'
  AND CURRENT_DATE BETWEEN km.NgayBatDau AND km.NgayKetThuc
  AND (km.SoLuong IS NULL OR km.SoLuongDaDung < km.SoLuong)
  AND EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 1.3 Gói đã mua (mọi trạng thái, phục vụ quản lý hội viên, kích hoạt gói & POS)
CREATE OR REPLACE VIEW v_goi_da_mua_chi_nhanh WITH (security_barrier = true) AS
SELECT gdm.MaGoiDaMua, gdm.MaHD, gdm.MaDV, sp.TenSPDV, dv.ThoiHan, dv.SoBuoi, dv.HinhThucSuDung,
       gdm.MaHV, hv.TenHV, hv.SoDienThoai,
       hd.MaCN AS MaCNMua, gdm.NgayKichHoat, gdm.NgayHetHan, gdm.SoBuoiConLai, gdm.TrangThai
FROM GoiDaMua gdm
JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
JOIN SanPhamDichVu sp ON sp.MaSPDV = dv.MaDV
JOIN HoiVien hv       ON hv.MaHV = gdm.MaHV
JOIN HoaDon hd        ON hd.MaHD = gdm.MaHD
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 1.4 Lịch buổi học tại chi nhánh (cho Lễ tân / QLCN / QLT)
CREATE OR REPLACE VIEW v_buoihoc_chi_nhanh WITH (security_barrier = true) AS
SELECT bh.MaBuoiHoc, bh.MaLopHoc, lh.TenLop, bh.MaPhong, pt.TenPhong, pt.MaCN,
       bh.MaCTDV, bh.MaHLV, nv.TenNV AS TenHLV,
       bh.NgayHoc, bh.GioBatDau, bh.GioKetThuc, bh.TrangThai
FROM XepLichBuoiHoc bh
JOIN LopHoc lh   ON lh.MaLopHoc = bh.MaLopHoc
JOIN PhongTap pt ON pt.MaPhong = bh.MaPhong
JOIN NhanVien nv ON nv.MaNV = bh.MaHLV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = pt.MaCN);

-- 1.5 Lịch sử nâng hạng hội viên
CREATE OR REPLACE VIEW v_lichsu_hang WITH (security_barrier = true) AS
SELECT lsh.MaHV, lsh.MaHang, hhv.TenHang, hhv.DiemToiThieu, lsh.NgayDatHang
FROM LichSuHang lsh
JOIN HangHoiVien hhv ON hhv.MaHang = lsh.MaHang
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 1.6 Cảnh báo rời bỏ / sắp hết hạn gói (KB9)
CREATE OR REPLACE VIEW v_churn_canh_bao WITH (security_barrier = true) AS
SELECT hv.MaHV, hv.TenHV, hv.SoDienThoai, hhv.TenHang, hv.LanCheckInCuoi,
       gdm.MaGoiDaMua, sp.TenSPDV, gdm.NgayHetHan, gdm.SoBuoiConLai,
       (gdm.NgayHetHan - CURRENT_DATE) AS SoNgayConLai,
       (CURRENT_DATE - hv.LanCheckInCuoi::DATE) AS SoNgayChuaTap
FROM HoiVien hv
JOIN HangHoiVien hhv  ON hhv.MaHang = hv.MaHangHienTai
JOIN GoiDaMua gdm     ON gdm.MaHV = hv.MaHV AND gdm.TrangThai = 'Đang dùng'
JOIN SanPhamDichVu sp ON sp.MaSPDV = gdm.MaDV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien)
  AND (
      (gdm.NgayHetHan IS NOT NULL AND gdm.NgayHetHan <= CURRENT_DATE + INTERVAL '14 days')
      OR (hv.LanCheckInCuoi IS NOT NULL AND hv.LanCheckInCuoi < CURRENT_TIMESTAMP - INTERVAL '30 days')
  );

-- =============================================================================
-- 2. STORED FUNCTIONS (SECURITY DEFINER) BỔ SUNG
-- =============================================================================

-- 2.1 Đăng ký hội viên mới (QT01)
CREATE OR REPLACE FUNCTION fn_dang_ky_hoi_vien(
    p_tenhv     VARCHAR,
    p_sdt       VARCHAR,
    p_cccd      VARCHAR,
    p_gioitinh  VARCHAR,
    p_email     VARCHAR DEFAULT NULL,
    p_ngaysinh  DATE    DEFAULT NULL
)
RETURNS TABLE (o_mahv VARCHAR, o_tenhv VARCHAR, o_mahang VARCHAR, o_ngaydangky DATE)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_mahv VARCHAR;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN', 'NVBH'], NULL);

    IF EXISTS (SELECT 1 FROM HoiVien WHERE SoDienThoai = p_sdt) THEN
        RAISE EXCEPTION 'Số điện thoại % đã được đăng ký', p_sdt USING ERRCODE = 'unique_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM HoiVien WHERE CCCD = p_cccd) THEN
        RAISE EXCEPTION 'CCCD % đã tồn tại trong hệ thống', p_cccd USING ERRCODE = 'unique_violation';
    END IF;

    v_mahv := 'HV' || lpad(nextval('seq_ma_hoivien')::TEXT, 5, '0');

    INSERT INTO HoiVien (MaHV, TenHV, TongDiem, MaHangHienTai, Email, SoDienThoai, CCCD, GioiTinh, NgaySinh, NgayDangKy)
    VALUES (v_mahv, p_tenhv, 0, 'H01', p_email, p_sdt, p_cccd, p_gioitinh, p_ngaysinh, CURRENT_DATE);

    INSERT INTO LichSuHang (MaHV, MaHang, NgayDatHang)
    VALUES (v_mahv, 'H01', CURRENT_DATE);

    RETURN QUERY SELECT v_mahv, p_tenhv, 'H01'::VARCHAR, CURRENT_DATE;
END $$;

-- 2.2 Kích hoạt gói dịch vụ từ 'Chưa kích hoạt' -> 'Đang dùng' (QT02/QT04)
CREATE OR REPLACE FUNCTION fn_kich_hoat_goi(
    p_magoidamua    VARCHAR,
    p_ngay_kichhoat DATE DEFAULT CURRENT_DATE
)
RETURNS TABLE (o_magoidamua VARCHAR, o_ngaykichhoat DATE, o_ngayhethan DATE, o_trangthai VARCHAR)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_gdm     GoiDaMua%ROWTYPE;
    v_thoihan VARCHAR;
    v_sothang INTEGER;
    v_hethan  DATE;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN', 'NVBH'], NULL);

    SELECT * INTO v_gdm FROM GoiDaMua WHERE MaGoiDaMua = p_magoidamua FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy gói %', p_magoidamua USING ERRCODE = 'no_data_found';
    END IF;
    IF v_gdm.TrangThai <> 'Chưa kích hoạt' THEN
        RAISE EXCEPTION 'Gói % đang ở trạng thái "%", không thể kích hoạt lại', p_magoidamua, v_gdm.TrangThai
            USING ERRCODE = 'check_violation';
    END IF;

    SELECT ThoiHan INTO v_thoihan FROM ThoiHanDichVu WHERE MaDV = v_gdm.MaDV;
    v_sothang := COALESCE(substring(v_thoihan FROM '([0-9]+)')::INTEGER, 1);
    v_hethan  := (p_ngay_kichhoat + (v_sothang || ' months')::INTERVAL)::DATE;

    UPDATE GoiDaMua
    SET NgayKichHoat = p_ngay_kichhoat,
        NgayHetHan   = v_hethan,
        TrangThai    = 'Đang dùng'
    WHERE MaGoiDaMua = p_magoidamua;

    RETURN QUERY SELECT p_magoidamua, p_ngay_kichhoat, v_hethan, 'Đang dùng'::VARCHAR;
END $$;

-- 2.3 Tạo hóa đơn nháp + gắn lô FEFO từ LoDangBan (QT03)
-- p_items: '[{"MaSPDV": "SP01", "SoLuong": 2}, ...]'
CREATE OR REPLACE FUNCTION fn_tao_hoa_don_nhap(
    p_macn  VARCHAR,
    p_mahv  VARCHAR,
    p_items JSONB,
    p_makm  VARCHAR DEFAULT NULL
)
RETURNS TABLE (o_mahd VARCHAR, o_tong_goc NUMERIC, o_tong_khuyen_mai NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_manv      VARCHAR;
    v_mahd      VARCHAR;
    v_hv        HoiVien%ROWTYPE;
    v_km        KhuyenMai%ROWTYPE;
    v_sp        SanPhamDichVu%ROWTYPE;
    r           RECORD;
    v_malo      VARCHAR;
    v_ton       INTEGER;
    v_tong_goc  NUMERIC(14, 2) := 0;
    v_tong_km   NUMERIC(14, 2) := 0;
BEGIN
    v_manv := fn_kiem_tra_quyen(ARRAY['NVBH', 'QLCN'], p_macn);

    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Hóa đơn phải có ít nhất 1 sản phẩm hoặc dịch vụ' USING ERRCODE = 'check_violation';
    END IF;

    SELECT * INTO v_hv FROM HoiVien WHERE MaHV = p_mahv;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy hội viên %', p_mahv USING ERRCODE = 'no_data_found';
    END IF;

    v_mahd := 'HD' || lpad(nextval('seq_ma_hoadon')::TEXT, 6, '0');
    INSERT INTO HoaDon (MaHD, MaHV, MaCN, MaNV, NgayLap, MaKM, TongHoaDonGoc, TongHoaDonKhuyenMai, TrangThai)
    VALUES (v_mahd, p_mahv, p_macn, v_manv, LOCALTIMESTAMP, p_makm, 0, 0, 'Chờ thanh toán');

    FOR r IN
        SELECT (e->>'MaSPDV')::VARCHAR AS MaSPDV, (e->>'SoLuong')::INTEGER AS SoLuong
        FROM jsonb_array_elements(p_items) e
        ORDER BY 1
    LOOP
        IF r.SoLuong IS NULL OR r.SoLuong <= 0 THEN
            RAISE EXCEPTION 'Số lượng của % phải > 0', r.MaSPDV USING ERRCODE = 'check_violation';
        END IF;

        SELECT * INTO v_sp FROM SanPhamDichVu WHERE MaSPDV = r.MaSPDV;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Không tìm thấy sản phẩm/dịch vụ %', r.MaSPDV USING ERRCODE = 'no_data_found';
        END IF;

        v_malo := NULL;
        IF v_sp.Loai = 'SanPham' THEN
            PERFORM fn_cap_nhat_lo_dang_ban(p_macn, r.MaSPDV, CURRENT_DATE);
            SELECT b.MaLo, tk.SoLuongTon INTO v_malo, v_ton
            FROM LoDangBan b
            JOIN TonKhoTheoLo tk ON tk.MaCN = b.MaCN AND tk.MaLo = b.MaLo
            WHERE b.MaCN = p_macn AND b.MaSP = r.MaSPDV;

            IF v_malo IS NULL OR v_ton < r.SoLuong THEN
                RAISE EXCEPTION 'R5: Sản phẩm % tại % không đủ tồn kho FEFO (còn % < %)',
                    r.MaSPDV, p_macn, COALESCE(v_ton, 0), r.SoLuong USING ERRCODE = 'check_violation';
            END IF;
        END IF;

        INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia, MaLo)
        VALUES (v_mahd, r.MaSPDV, r.SoLuong, v_sp.GiaNiemYet, v_malo);

        v_tong_goc := v_tong_goc + (r.SoLuong * v_sp.GiaNiemYet);
    END LOOP;

    v_tong_km := v_tong_goc;
    IF p_makm IS NOT NULL THEN
        SELECT * INTO v_km FROM KhuyenMai WHERE MaKM = p_makm;
        IF NOT FOUND OR v_km.TrangThai <> 'DangChay'
           OR CURRENT_DATE NOT BETWEEN v_km.NgayBatDau AND v_km.NgayKetThuc
           OR v_tong_goc < COALESCE(v_km.GiaToiThieuApDung, 0)
           OR (v_km.SoLuong IS NOT NULL AND v_km.SoLuongDaDung >= v_km.SoLuong)
           OR (v_km.MaHangToiThieu IS NOT NULL
               AND (SELECT DiemToiThieu FROM HangHoiVien WHERE MaHang = v_hv.MaHangHienTai)
                   < (SELECT DiemToiThieu FROM HangHoiVien WHERE MaHang = v_km.MaHangToiThieu))
           OR (EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh WHERE MaKM = p_makm)
               AND NOT EXISTS (SELECT 1 FROM KhuyenMaiChiNhanh WHERE MaKM = p_makm AND MaCN = p_macn))
        THEN
            RAISE EXCEPTION 'R3: Mã khuyến mãi % không đủ điều kiện áp dụng', p_makm USING ERRCODE = 'check_violation';
        END IF;
        v_tong_km := GREATEST(0, v_tong_goc - LEAST(ROUND(v_tong_goc * v_km.PhanTramGiam, 0),
                                                    COALESCE(v_km.GiamToiDa, v_tong_goc)));
    END IF;

    UPDATE HoaDon
    SET TongHoaDonGoc = v_tong_goc, TongHoaDonKhuyenMai = v_tong_km
    WHERE MaHD = v_mahd;

    RETURN QUERY SELECT v_mahd, v_tong_goc, v_tong_km;
END $$;

-- 2.4 Nhập kho theo lô & tự động cập nhật LoDangBan FEFO (QT07)
-- p_items: '[{"MaSP":"SP01","SoLuongNhap":50,"NgaySanXuat":"2026-10-01","HanSuDung":"2027-10-01"}]'
CREATE OR REPLACE FUNCTION fn_nhap_kho(
    p_macn_nhap VARCHAR,
    p_ngay_nhap DATE,
    p_items     JSONB
)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_manv     VARCHAR;
    v_maphieu  VARCHAR;
    v_malo     VARCHAR;
    r          RECORD;
BEGIN
    v_manv := fn_kiem_tra_quyen(ARRAY['QLCN', 'NVBH'], p_macn_nhap);

    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Phiếu nhập kho phải có ít nhất 1 lô hàng' USING ERRCODE = 'check_violation';
    END IF;

    v_maphieu := 'PN' || lpad(nextval('seq_ma_phieunhap')::TEXT, 5, '0');
    INSERT INTO PhieuNhap (MaPhieu, MaCNNhap, MaNV, NgayNhap)
    VALUES (v_maphieu, p_macn_nhap, COALESCE(v_manv, 'NV001'), p_ngay_nhap);

    FOR r IN
        SELECT (e->>'MaSP')::VARCHAR AS MaSP,
               (e->>'SoLuongNhap')::INTEGER AS SoLuongNhap,
               (e->>'NgaySanXuat')::DATE AS NgaySanXuat,
               NULLIF(e->>'HanSuDung', '')::DATE AS HanSuDung
        FROM jsonb_array_elements(p_items) e
    LOOP
        IF r.SoLuongNhap IS NULL OR r.SoLuongNhap <= 0 THEN
            RAISE EXCEPTION 'Số lượng nhập của % phải > 0', r.MaSP USING ERRCODE = 'check_violation';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM SanPham WHERE MaSP = r.MaSP) THEN
            RAISE EXCEPTION 'Không tìm thấy sản phẩm %', r.MaSP USING ERRCODE = 'no_data_found';
        END IF;

        v_malo := 'LO_APP_' || lpad(nextval('seq_ma_lohang')::TEXT, 6, '0');
        INSERT INTO LoHang (MaLo, MaSP, MaPhieu, SoLuongNhap, NgaySanXuat, HanSuDung)
        VALUES (v_malo, r.MaSP, v_maphieu, r.SoLuongNhap, r.NgaySanXuat, r.HanSuDung);

        INSERT INTO TonKhoTheoLo (MaCN, MaLo, SoLuongTon)
        VALUES (p_macn_nhap, v_malo, r.SoLuongNhap)
        ON CONFLICT (MaCN, MaLo) DO UPDATE SET SoLuongTon = TonKhoTheoLo.SoLuongTon + EXCLUDED.SoLuongTon;

        -- Cập nhật lại LoDangBan theo FEFO (ưu tiên lô HSD gần nhất)
        DELETE FROM LoDangBan WHERE MaCN = p_macn_nhap AND MaSP = r.MaSP;
        PERFORM fn_cap_nhat_lo_dang_ban(p_macn_nhap, r.MaSP, p_ngay_nhap);
    END LOOP;

    RETURN v_maphieu;
END $$;

-- 2.5 Mở lớp học mới (QT06)
CREATE OR REPLACE FUNCTION fn_mo_lop_hoc(
    p_tenlop       VARCHAR,
    p_maphong      VARCHAR,
    p_madv         VARCHAR,
    p_soluong_td   INTEGER,
    p_ngay_batdau  DATE,
    p_ngay_ketthuc DATE
)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_macn    VARCHAR;
    v_succhua INTEGER;
    v_malop   VARCHAR;
BEGIN
    SELECT MaCN, SucChua INTO v_macn, v_succhua FROM PhongTap WHERE MaPhong = p_maphong;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Không tìm thấy phòng tập %', p_maphong USING ERRCODE = 'no_data_found';
    END IF;
    PERFORM fn_kiem_tra_quyen(ARRAY['QLCN'], v_macn);

    IF p_soluong_td > v_succhua THEN
        RAISE EXCEPTION 'Sĩ số tối đa (%) vượt sức chứa phòng % (%)', p_soluong_td, p_maphong, v_succhua
            USING ERRCODE = 'check_violation';
    END IF;
    IF (SELECT HinhThucSuDung FROM ThoiHanDichVu WHERE MaDV = p_madv) <> 'Lớp cố định' THEN
        RAISE EXCEPTION 'Dịch vụ % không phải loại Lớp cố định', p_madv USING ERRCODE = 'check_violation';
    END IF;

    v_malop := 'LH' || lpad(nextval('seq_ma_lophoc')::TEXT, 5, '0');
    INSERT INTO LopHoc (MaLopHoc, TenLop, MaPhong, MaDV, SoLuongToiDa, SoLuongDaDangKy, NgayBatDau, NgayKetThuc)
    VALUES (v_malop, p_tenlop, p_maphong, p_madv, p_soluong_td, 0, p_ngay_batdau, p_ngay_ketthuc);

    RETURN v_malop;
END $$;

-- 2.6 Gửi đánh giá HLV (QT09, R6)
CREATE OR REPLACE FUNCTION fn_danh_gia_hlv(
    p_mahv      VARCHAR,
    p_mahlv     VARCHAR,
    p_diem      INTEGER,
    p_nhanxet   TEXT    DEFAULT NULL,
    p_malichhen VARCHAR DEFAULT NULL,
    p_mabuoihoc VARCHAR DEFAULT NULL
)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_madg VARCHAR;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['LETAN', 'QLCN'], NULL);

    v_madg := 'DG' || lpad(nextval('seq_ma_danhgia')::TEXT, 6, '0');
    INSERT INTO DanhGiaHLV (MaDanhGia, MaHV, MaHLV, MaLichHen, MaBuoiHoc, DiemDanhGia, NhanXet, ThoiGianDanhGia)
    VALUES (v_madg, p_mahv, p_mahlv, p_malichhen, p_mabuoihoc, p_diem, p_nhanxet, LOCALTIMESTAMP);

    RETURN v_madg;
END $$;

-- =============================================================================
-- 3. PHÂN QUYỀN VIEW & EXECUTE CHO 5 ROLE
-- =============================================================================
REVOKE EXECUTE ON FUNCTION
    fn_dang_ky_hoi_vien(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE),
    fn_kich_hoat_goi(VARCHAR, DATE),
    fn_tao_hoa_don_nhap(VARCHAR, VARCHAR, JSONB, VARCHAR),
    fn_nhap_kho(VARCHAR, DATE, JSONB),
    fn_mo_lop_hoc(VARCHAR, VARCHAR, VARCHAR, INTEGER, DATE, DATE),
    fn_danh_gia_hlv(VARCHAR, VARCHAR, INTEGER, TEXT, VARCHAR, VARCHAR)
FROM PUBLIC;

-- GRANT SELECT Views
GRANT SELECT ON v_chinhanh_phongtap, v_khuyenmai_hop_le, v_goi_da_mua_chi_nhanh,
                v_buoihoc_chi_nhanh, v_lichsu_hang, v_churn_canh_bao
TO qlt, qlcn;

GRANT SELECT ON v_chinhanh_phongtap, v_goi_da_mua_chi_nhanh, v_buoihoc_chi_nhanh,
                v_lichsu_hang, v_churn_canh_bao
TO letan;

GRANT SELECT ON v_chinhanh_phongtap, v_khuyenmai_hop_le, v_goi_da_mua_chi_nhanh
TO nvbh;

GRANT SELECT ON v_chinhanh_phongtap TO hlv;

-- GRANT EXECUTE Functions
GRANT EXECUTE ON FUNCTION
    fn_dang_ky_hoi_vien(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE),
    fn_kich_hoat_goi(VARCHAR, DATE),
    fn_tao_hoa_don_nhap(VARCHAR, VARCHAR, JSONB, VARCHAR),
    fn_nhap_kho(VARCHAR, DATE, JSONB),
    fn_mo_lop_hoc(VARCHAR, VARCHAR, VARCHAR, INTEGER, DATE, DATE),
    fn_danh_gia_hlv(VARCHAR, VARCHAR, INTEGER, TEXT, VARCHAR, VARCHAR)
TO qlt, qlcn;

GRANT EXECUTE ON FUNCTION
    fn_dang_ky_hoi_vien(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE),
    fn_kich_hoat_goi(VARCHAR, DATE),
    fn_danh_gia_hlv(VARCHAR, VARCHAR, INTEGER, TEXT, VARCHAR, VARCHAR)
TO letan;

GRANT EXECUTE ON FUNCTION
    fn_dang_ky_hoi_vien(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE),
    fn_kich_hoat_goi(VARCHAR, DATE),
    fn_tao_hoa_don_nhap(VARCHAR, VARCHAR, JSONB, VARCHAR),
    fn_nhap_kho(VARCHAR, DATE, JSONB)
TO nvbh;
