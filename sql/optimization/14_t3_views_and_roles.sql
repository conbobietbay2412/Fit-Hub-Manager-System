-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.2)
-- File: 14_t3_views_and_roles.sql
-- Mô tả: Bảo mật & phân quyền theo 5 vai trò QLT, QLCN, LETAN, HLV, NVBH
--   * Role vận hành KHÔNG được đọc/ghi trực tiếp bảng gốc (REVOKE ALL).
--   * ĐỌC qua VIEW: che CCCD, LuongCoBan và lọc phạm vi theo danh tính đăng nhập
--     (current_user -> TaiKhoanNhanVien -> NhanVien.MaCN / MaNV).
--   * GHI qua thủ tục SECURITY DEFINER ở file 12 (tự kiểm tra vai trò + chi nhánh).
-- Tạo kèm 6 tài khoản DEMO (mật khẩu 123456, CHỈ dùng để kiểm thử/minh họa).
-- Idempotent: tạo role nếu chưa có; CREATE OR REPLACE VIEW; GRANT/REVOKE chạy lại được.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. ROLE NHÓM (NOLOGIN) + TÀI KHOẢN DEMO (LOGIN)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    v_role TEXT;
BEGIN
    FOREACH v_role IN ARRAY ARRAY['qlt', 'qlcn', 'letan', 'hlv', 'nvbh'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', v_role);
        END IF;
    END LOOP;
END $$;

-- Tài khoản demo: (tên đăng nhập, mã NV, role nhóm)
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT * FROM (VALUES
        ('tk_qlt_nv001',  'NV001', 'qlt'),     -- Quản lý tổng
        ('tk_qlcn_cn01',  'NV004', 'qlcn'),    -- Quản lý CN01
        ('tk_qlcn_cn02',  'NV005', 'qlcn'),    -- Quản lý CN02 (thử truy cập chéo)
        ('tk_letan_cn01', 'NV208', 'letan'),   -- Lễ tân CN01
        ('tk_hlv_nv016',  'NV016', 'hlv'),     -- HLV PT NV016
        ('tk_nvbh_cn01',  'NV244', 'nvbh')     -- Nhân viên bán hàng CN01
    ) AS t(tk, manv, nhom)
    LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r.tk) THEN
            EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L', r.tk, '123456');
        END IF;
        EXECUTE format('GRANT %I TO %I', r.nhom, r.tk);
        INSERT INTO TaiKhoanNhanVien (TenDangNhap, MaNV) VALUES (r.tk, r.manv)
        ON CONFLICT (TenDangNhap) DO UPDATE SET MaNV = EXCLUDED.MaNV;
    END LOOP;
END $$;

-- -----------------------------------------------------------------------------
-- 2. VIEW PHIÊN: nhân viên ứng với tài khoản đang đăng nhập
--    (current_user trong view = người truy vấn; view chạy bằng quyền chủ sở hữu)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_phien_nhan_vien WITH (security_barrier = true) AS
SELECT nv.MaNV, nv.TenNV, nv.MaVaiTro, nv.MaCN
FROM TaiKhoanNhanVien tk
JOIN NhanVien nv ON nv.MaNV = tk.MaNV
WHERE tk.TenDangNhap = current_user
  AND nv.TrangThai = 'Đang làm';

-- -----------------------------------------------------------------------------
-- 3. VIEW NGHIỆP VỤ (che cột nhạy cảm + lọc phạm vi)
--    Quy ước lọc chi nhánh: QLT thấy toàn chuỗi; vai trò khác chỉ thấy MaCN của mình.
-- -----------------------------------------------------------------------------
-- 3.1 Hội viên tối thiểu (KHÔNG có CCCD, Email) - mọi nhân viên đã ánh xạ
CREATE OR REPLACE VIEW v_hoivien_co_ban WITH (security_barrier = true) AS
SELECT hv.MaHV, hv.TenHV, hv.SoDienThoai, hv.GioiTinh, hv.MaHangHienTai, hhv.TenHang,
       hv.TongDiem, hv.NgayDangKy, hv.LanCheckInCuoi
FROM HoiVien hv
JOIN HangHoiVien hhv ON hhv.MaHang = hv.MaHangHienTai
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 3.2 Xác thực gói tại cổng (KB1) - hội viên được tập ở mọi chi nhánh nên không lọc MaCN
CREATE OR REPLACE VIEW v_letan_xac_thuc_goi WITH (security_barrier = true) AS
SELECT hv.MaHV, hv.TenHV, hv.SoDienThoai, hhv.TenHang,
       gdm.MaGoiDaMua, sp.TenSPDV, dv.HinhThucSuDung,
       gdm.NgayKichHoat, gdm.NgayHetHan, gdm.SoBuoiConLai, gdm.TrangThai
FROM HoiVien hv
JOIN HangHoiVien hhv  ON hhv.MaHang = hv.MaHangHienTai
JOIN GoiDaMua gdm     ON gdm.MaHV = hv.MaHV AND gdm.TrangThai = 'Đang dùng'
JOIN ThoiHanDichVu dv ON dv.MaDV = gdm.MaDV
JOIN SanPhamDichVu sp ON sp.MaSPDV = dv.MaDV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 3.3 Lịch sử check-in & dịch vụ tại chi nhánh (KB2)
CREATE OR REPLACE VIEW v_checkin_chi_nhanh WITH (security_barrier = true) AS
SELECT ci.MaCheckIn, ci.MaHV, ci.MaCN, ci.ThoiGianVao, ci.ThoiGianRa, ci.CuaKiemSoat, ci.MaLeTan,
       sd.MaSuDung, sd.MaGoiDaMua, sd.MaLichHenPT, sd.MaBuoiHoc
FROM CheckIn ci
LEFT JOIN ChiTietSuDungDichVu sd ON sd.MaCheckIn = ci.MaCheckIn AND sd.ThoiGianVao = ci.ThoiGianVao
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = ci.MaCN);

-- 3.4 Lịch PT tại chi nhánh
CREATE OR REPLACE VIEW v_lichhen_chi_nhanh WITH (security_barrier = true) AS
SELECT lh.MaLichHen, lh.MaPT, lh.MaHV, hv.TenHV, lh.MaGoiDaMua, lh.MaCN,
       lh.NgayTap, lh.BatDau, lh.KetThuc, lh.TrangThai
FROM LichHen lh
JOIN HoiVien hv ON hv.MaHV = lh.MaHV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = lh.MaCN);

-- 3.5 Lớp học tại chi nhánh
CREATE OR REPLACE VIEW v_lop_hoc_chi_nhanh WITH (security_barrier = true) AS
SELECT lh.MaLopHoc, lh.TenLop, lh.MaPhong, pt.MaCN, lh.MaDV, lh.SoLuongToiDa, lh.SoLuongDaDangKy,
       pt.SucChua, lh.NgayBatDau, lh.NgayKetThuc
FROM LopHoc lh
JOIN PhongTap pt ON pt.MaPhong = lh.MaPhong
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = pt.MaCN);

-- 3.6 Nhân viên chi nhánh (KHÔNG có LuongCoBan)
CREATE OR REPLACE VIEW v_nhanvien_chi_nhanh WITH (security_barrier = true) AS
SELECT nv.MaNV, nv.TenNV, nv.MaVaiTro, nv.MaCN, nv.SoDienThoai, nv.TrangThai, nv.MucHoaHongBuoi
FROM NhanVien nv
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = nv.MaCN);

-- 3.7 Nhân sự & lương toàn chuỗi - CHỈ QLT
CREATE OR REPLACE VIEW v_nhanvien_luong_toan_chuoi WITH (security_barrier = true) AS
SELECT nv.*
FROM NhanVien nv
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT');

-- 3.8 Lịch sử phân công (điều chuyển) theo chi nhánh
CREATE OR REPLACE VIEW v_phancong_chi_nhanh WITH (security_barrier = true) AS
SELECT pc.MaPhanCong, pc.MaNV, nv.TenNV, pc.MaCN, pc.NgayBatDau, pc.NgayKetThuc, pc.ThoiDiemGhiNhan
FROM PhanCong pc
JOIN NhanVien nv ON nv.MaNV = pc.MaNV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = pc.MaCN);

-- 3.9 Bảng hoa hồng đã chốt theo chi nhánh
CREATE OR REPLACE VIEW v_hoahong_chi_nhanh WITH (security_barrier = true) AS
SELECT b.MaBangHH, b.MaHLV, nv.TenNV AS TenHLV, b.MaCN, b.Thang, b.Nam,
       b.SoBuoiHoanThanh, b.TongHoaHong, b.NgayChot
FROM BangHoaHong b
JOIN NhanVien nv ON nv.MaNV = b.MaHLV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = b.MaCN);

-- 3.10 Hóa đơn & thanh toán theo chi nhánh
CREATE OR REPLACE VIEW v_hoadon_chi_nhanh WITH (security_barrier = true) AS
SELECT hd.MaHD, hd.MaHV, hd.MaCN, hd.MaNV, hd.NgayLap, hd.MaKM,
       hd.TongHoaDonGoc, hd.TongHoaDonKhuyenMai, hd.TrangThai,
       tt.MaThanhToan, tt.SoTien, tt.PhuongThuc, tt.ThoiGian AS ThoiGianThanhToan,
       tt.TrangThai AS TrangThaiThanhToan
FROM HoaDon hd
LEFT JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = hd.MaCN);

-- 3.11 Tồn kho theo lô tại chi nhánh
CREATE OR REPLACE VIEW v_tonkho_chi_nhanh WITH (security_barrier = true) AS
SELECT tk.MaCN, tk.MaLo, lo.MaSP, sp.TenSPDV, lo.HanSuDung, tk.SoLuongTon,
       (b.MaLo IS NOT NULL) AS LaLoDangBan
FROM TonKhoTheoLo tk
JOIN LoHang lo        ON lo.MaLo = tk.MaLo
JOIN SanPhamDichVu sp ON sp.MaSPDV = lo.MaSP
LEFT JOIN LoDangBan b ON b.MaCN = tk.MaCN AND b.MaSP = lo.MaSP AND b.MaLo = tk.MaLo
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = tk.MaCN);

-- 3.12 Danh mục sản phẩm / dịch vụ (công khai cho nhân viên)
CREATE OR REPLACE VIEW v_sanpham_dichvu WITH (security_barrier = true) AS
SELECT sp.MaSPDV, sp.TenSPDV, dm.TenDanhMuc, sp.Loai, sp.GiaNiemYet,
       dv.ThoiHan, dv.SoBuoi, dv.HinhThucSuDung
FROM SanPhamDichVu sp
JOIN DanhMuc dm ON dm.MaDanhMuc = sp.MaDanhMuc
LEFT JOIN ThoiHanDichVu dv ON dv.MaDV = sp.MaSPDV
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien);

-- 3.13 HLV: lịch PT của CHÍNH MÌNH (chỉ tên hội viên, không SĐT/CCCD)
CREATE OR REPLACE VIEW v_hlv_lich_cua_toi WITH (security_barrier = true) AS
SELECT lh.MaLichHen, lh.MaPT, lh.MaHV, hv.TenHV, lh.MaCN, lh.NgayTap, lh.BatDau, lh.KetThuc, lh.TrangThai
FROM LichHen lh
JOIN HoiVien hv ON hv.MaHV = lh.MaHV
WHERE lh.MaPT = (SELECT me.MaNV FROM v_phien_nhan_vien me);

-- 3.14 HLV: buổi dạy lớp của chính mình
CREATE OR REPLACE VIEW v_hlv_buoi_day_cua_toi WITH (security_barrier = true) AS
SELECT bh.MaBuoiHoc, bh.MaLopHoc, lh.TenLop, bh.MaPhong, bh.NgayHoc, bh.GioBatDau, bh.GioKetThuc, bh.TrangThai
FROM XepLichBuoiHoc bh
JOIN LopHoc lh ON lh.MaLopHoc = bh.MaLopHoc
WHERE bh.MaHLV = (SELECT me.MaNV FROM v_phien_nhan_vien me);

-- 3.15 HLV: điểm đánh giá của chính mình (ẩn danh hội viên)
CREATE OR REPLACE VIEW v_hlv_danh_gia_cua_toi WITH (security_barrier = true) AS
SELECT dg.MaDanhGia, dg.MaLichHen, dg.MaBuoiHoc, dg.DiemDanhGia, dg.NhanXet, dg.ThoiGianDanhGia
FROM DanhGiaHLV dg
WHERE dg.MaHLV = (SELECT me.MaNV FROM v_phien_nhan_vien me);

-- 3.16 - 3.19 Báo cáo đọc từ Materialized View, lọc theo chi nhánh
CREATE OR REPLACE VIEW v_bc_kb5_checkin_gio_cn WITH (security_barrier = true) AS
SELECT m.* FROM mv_kb5_checkin_gio_cn m
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = m.MaCN);

CREATE OR REPLACE VIEW v_bc_kb6_doanhthu_ngay_cn WITH (security_barrier = true) AS
SELECT m.* FROM mv_kb6_doanhthu_ngay_cn m
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = m.MaCN);

CREATE OR REPLACE VIEW v_bc_kb7_banhang_ngay_cn_spdv WITH (security_barrier = true) AS
SELECT m.* FROM mv_kb7_banhang_ngay_cn_spdv m
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = m.MaCN);

CREATE OR REPLACE VIEW v_bc_kb8_hoahong_thang_cn_pt WITH (security_barrier = true) AS
SELECT m.* FROM mv_kb8_hoahong_thang_cn_pt m
WHERE EXISTS (SELECT 1 FROM v_phien_nhan_vien me WHERE me.MaVaiTro = 'QLT' OR me.MaCN = m.MaCN);

-- -----------------------------------------------------------------------------
-- 4. THU HỒI TOÀN BỘ quyền trên bảng gốc / MV / sequence của các role vận hành
-- -----------------------------------------------------------------------------
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM qlt, qlcn, letan, hlv, nvbh;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM qlt, qlcn, letan, hlv, nvbh;

-- -----------------------------------------------------------------------------
-- 5. CẤP QUYỀN ĐỌC qua VIEW
-- -----------------------------------------------------------------------------
GRANT SELECT ON v_phien_nhan_vien TO qlt, qlcn, letan, hlv, nvbh;

-- QLT: toàn chuỗi (view tổng hợp, nhân sự/lương/hoa hồng, 4 MV báo cáo)
GRANT SELECT ON v_hoivien_co_ban, v_checkin_chi_nhanh, v_lichhen_chi_nhanh, v_lop_hoc_chi_nhanh,
                v_nhanvien_chi_nhanh, v_nhanvien_luong_toan_chuoi, v_phancong_chi_nhanh,
                v_hoahong_chi_nhanh, v_hoadon_chi_nhanh, v_tonkho_chi_nhanh, v_sanpham_dichvu,
                v_bc_kb5_checkin_gio_cn, v_bc_kb6_doanhthu_ngay_cn,
                v_bc_kb7_banhang_ngay_cn_spdv, v_bc_kb8_hoahong_thang_cn_pt,
                mv_kb5_checkin_gio_cn, mv_kb6_doanhthu_ngay_cn,
                mv_kb7_banhang_ngay_cn_spdv, mv_kb8_hoahong_thang_cn_pt
TO qlt;

-- QLCN: báo cáo, vận hành, hoa hồng của chi nhánh mình (view đã lọc MaCN)
GRANT SELECT ON v_hoivien_co_ban, v_checkin_chi_nhanh, v_lichhen_chi_nhanh, v_lop_hoc_chi_nhanh,
                v_nhanvien_chi_nhanh, v_phancong_chi_nhanh, v_hoahong_chi_nhanh,
                v_hoadon_chi_nhanh, v_tonkho_chi_nhanh, v_sanpham_dichvu,
                v_bc_kb5_checkin_gio_cn, v_bc_kb6_doanhthu_ngay_cn,
                v_bc_kb7_banhang_ngay_cn_spdv, v_bc_kb8_hoahong_thang_cn_pt
TO qlcn;

-- LETAN: xác thực gói (KB1), lịch sử check-in (KB2), lịch PT / lớp trong chi nhánh
GRANT SELECT ON v_letan_xac_thuc_goi, v_hoivien_co_ban, v_checkin_chi_nhanh,
                v_lichhen_chi_nhanh, v_lop_hoc_chi_nhanh
TO letan;

-- HLV: chỉ dữ liệu của chính mình
GRANT SELECT ON v_hlv_lich_cua_toi, v_hlv_buoi_day_cua_toi, v_hlv_danh_gia_cua_toi TO hlv;

-- NVBH: danh mục, tồn kho theo lô, hóa đơn chi nhánh, hội viên tối thiểu
GRANT SELECT ON v_sanpham_dichvu, v_tonkho_chi_nhanh, v_hoadon_chi_nhanh, v_hoivien_co_ban TO nvbh;

-- -----------------------------------------------------------------------------
-- 6. CẤP QUYỀN GHI qua THỦ TỤC (EXECUTE)
-- -----------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION fn_dieu_chuyen_nhan_su(VARCHAR, VARCHAR, DATE),
                          fn_chot_hoa_hong(INTEGER, INTEGER),
                          fn_refresh_mv_bao_cao(TEXT)
TO qlt;

GRANT EXECUTE ON FUNCTION fn_checkin(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, TIMESTAMP),
                          fn_checkout(VARCHAR, TIMESTAMP),
                          fn_dat_lich_pt(VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE, TIME, TIME),
                          fn_huy_lich_pt(VARCHAR),
                          fn_dang_ky_lop(VARCHAR, VARCHAR, DATE),
                          fn_huy_dang_ky_lop(VARCHAR),
                          fn_chuyen_lop(VARCHAR, VARCHAR, DATE)
TO letan, qlcn;

GRANT EXECUTE ON FUNCTION fn_xac_nhan_hoan_thanh_pt(VARCHAR) TO hlv, qlcn;

GRANT EXECUTE ON FUNCTION fn_thanh_toan(VARCHAR, NUMERIC, VARCHAR, VARCHAR, TIMESTAMP),
                          fn_dieu_chuyen_kho(VARCHAR, VARCHAR, VARCHAR, DATE, JSONB)
TO nvbh, qlcn;

GRANT EXECUTE ON FUNCTION fn_refresh_mv_bao_cao(TEXT) TO qlcn;

-- QLT là cấp trên: kế thừa toàn bộ quyền thủ tục vận hành
GRANT EXECUTE ON FUNCTION fn_checkin(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, TIMESTAMP),
                          fn_checkout(VARCHAR, TIMESTAMP),
                          fn_dat_lich_pt(VARCHAR, VARCHAR, VARCHAR, VARCHAR, DATE, TIME, TIME),
                          fn_huy_lich_pt(VARCHAR),
                          fn_dang_ky_lop(VARCHAR, VARCHAR, DATE),
                          fn_huy_dang_ky_lop(VARCHAR),
                          fn_chuyen_lop(VARCHAR, VARCHAR, DATE),
                          fn_xac_nhan_hoan_thanh_pt(VARCHAR),
                          fn_thanh_toan(VARCHAR, NUMERIC, VARCHAR, VARCHAR, TIMESTAMP),
                          fn_dieu_chuyen_kho(VARCHAR, VARCHAR, VARCHAR, DATE, JSONB)
TO qlt;

-- -----------------------------------------------------------------------------
-- 7. BẢNG TỔNG HỢP QUYỀN (chụp ảnh minh chứng)
-- -----------------------------------------------------------------------------
SELECT grantee AS role, table_name AS doi_tuong, string_agg(privilege_type, ', ') AS quyen
FROM information_schema.role_table_grants
WHERE grantee IN ('qlt', 'qlcn', 'letan', 'hlv', 'nvbh')
GROUP BY grantee, table_name
ORDER BY grantee, table_name;

SELECT grantee AS role, routine_name AS thu_tuc
FROM information_schema.role_routine_grants
WHERE grantee IN ('qlt', 'qlcn', 'letan', 'hlv', 'nvbh')
ORDER BY grantee, routine_name;

SELECT tk.TenDangNhap, tk.MaNV, nv.TenNV, nv.MaVaiTro, nv.MaCN
FROM TaiKhoanNhanVien tk JOIN NhanVien nv ON nv.MaNV = tk.MaNV
ORDER BY tk.TenDangNhap;
