-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 02_seed_master_data.sql
-- Mô tả: Sinh dữ liệu danh mục gốc & nhân sự (Level 0 - 2):
--        HangHoiVien, ChiNhanh (12), PhongTap (72), VaiTro (7), NhanVien (279),
--        PhanCong (có lịch sử điều chuyển cho Vấn đề 5), DanhMuc (8),
--        SanPhamDichVu (64), SanPham (40), ThoiHanDichVu (24), ChiTietDichVu (240),
--        KhuyenMai (30), KhuyenMaiChiNhanh.
-- =============================================================================

SELECT setseed(0.240317);

-- 1. HangHoiVien (4 hạng: chỉ nâng, không hạ)
INSERT INTO HangHoiVien (MaHang, TenHang, DiemToiThieu, QuyenLoi) VALUES
('H01', 'Đồng',      0,   'Quyền lợi cơ bản của hội viên FitLife Hub.'),
('H02', 'Bạc',       20,  'Giảm 5% khi gia hạn gói tập, tặng 1 buổi đo InBody miễn phí/tháng.'),
('H03', 'Vàng',      50,  'Giảm 10% gói tập & sản phẩm, ưu tiên đặt lịch PT khung giờ vàng.'),
('H04', 'Kim Cương', 150, 'Giảm 15% toàn hệ thống, miễn phí khăn tập & tủ đồ VIP.');

-- 2. ChiNhanh (12 chi nhánh toàn quốc)
INSERT INTO ChiNhanh (MaCN, TenCN, DiaChi, SoDienThoai, GioMoCua, GioDongCua) VALUES
('CN01', 'FitLife Quận 1',         '120 Nguyễn Huệ, Quận 1, TP.HCM',             '02838000001', '05:30', '22:00'),
('CN02', 'FitLife Quận 3',         '245 Võ Văn Tần, Quận 3, TP.HCM',             '02838000002', '05:30', '22:00'),
('CN03', 'FitLife Quận 5',         '227 Nguyễn Văn Cừ, Quận 5, TP.HCM',          '02838000003', '05:30', '22:00'),
('CN04', 'FitLife Quận 7',         '88 Nguyễn Đức Cảnh, Quận 7, TP.HCM',         '02838000004', '05:30', '22:00'),
('CN05', 'FitLife Bình Thạnh',     '150 Điện Biên Phủ, Bình Thạnh, TP.HCM',      '02838000005', '05:30', '22:00'),
('CN06', 'FitLife Thủ Đức',        '55 Võ Văn Ngân, TP. Thủ Đức, TP.HCM',        '02838000006', '05:30', '22:00'),
('CN07', 'FitLife Hoàn Kiếm',      '42 Lý Thường Kiệt, Hoàn Kiếm, Hà Nội',       '02438000007', '05:30', '22:00'),
('CN08', 'FitLife Cầu Giấy',       '108 Trần Duy Hưng, Cầu Giấy, Hà Nội',        '02438000008', '05:30', '22:00'),
('CN09', 'FitLife Đống Đa',        '90 Thái Hà, Đống Đa, Hà Nội',                '02438000009', '05:30', '22:00'),
('CN10', 'FitLife Hải Châu',       '75 Bạch Đằng, Hải Châu, Đà Nẵng',            '02363800010', '05:30', '22:00'),
('CN11', 'FitLife Sơn Trà',        '210 Võ Nguyên Giáp, Sơn Trà, Đà Nẵng',       '02363800011', '05:30', '22:00'),
('CN12', 'FitLife Ninh Kiều',      '35 Hòa Bình, Ninh Kiều, Cần Thơ',            '02923800012', '05:30', '22:00');

-- 3. PhongTap (12 chi nhánh x 6 phòng = 72 phòng)
INSERT INTO PhongTap (MaPhong, TenPhong, LoaiPhong, SucChua, MaCN)
SELECT
    'P_' || cn.MaCN || '_' || p.code,
    p.ten || ' - ' || cn.TenCN,
    p.loai,
    p.succhua,
    cn.MaCN
FROM ChiNhanh cn
CROSS JOIN (VALUES
    ('GYM', 'Khu Gym Tự Tập',    'Gym',    120),
    ('PT',  'Khu Huấn Luyện PT', 'PT',     30),
    ('YG1', 'Studio Yoga 1',     'Yoga',   25),
    ('YG2', 'Studio Yoga 2',     'Yoga',   20),
    ('GX1', 'Sàn GroupX 1',      'GroupX', 30),
    ('GX2', 'Sàn GroupX 2',      'GroupX', 25)
) AS p(code, ten, loai, succhua);

-- 4. VaiTro (7 vai trò)
INSERT INTO VaiTro (MaVaiTro, TenVaiTro) VALUES
('QLT',    'Quản lý tổng'),
('QLCN',   'Quản lý chi nhánh'),
('GYM',    'HLV Gym (PT 1:1)'),
('YOGA',   'HLV Yoga'),
('GROUPX', 'HLV GroupX'),
('LETAN',  'Lễ tân'),
('NVBH',   'Nhân viên bán hàng');

-- 5. NhanVien (279 nhân viên: 3 QLT + 12 QLCN + 120 PT + 36 Yoga + 36 GroupX + 36 Lễ tân + 36 NVBH)
-- 5a. 3 Quản lý tổng (MaCN = NULL)
INSERT INTO NhanVien (MaNV, TenNV, MaVaiTro, MaCN, SoDienThoai, TrangThai, LuongCoBan, MucHoaHongBuoi) VALUES
('NV001', 'Nguyễn Minh Quân', 'QLT', NULL, '0901000001', 'Đang làm', 35000000, NULL),
('NV002', 'Trần Thị Phương',  'QLT', NULL, '0901000002', 'Đang làm', 32000000, NULL),
('NV003', 'Lê Hoàng Nam',     'QLT', NULL, '0901000003', 'Đang làm', 32000000, NULL);

-- 5b. 12 Quản lý chi nhánh (NV004..NV015)
INSERT INTO NhanVien (MaNV, TenNV, MaVaiTro, MaCN, SoDienThoai, TrangThai, LuongCoBan, MucHoaHongBuoi)
SELECT
    'NV' || LPAD((3 + g)::TEXT, 3, '0'),
    (ARRAY['Nguyễn','Trần','Lê','Phạm','Hoàng','Võ'])[1 + (g % 6)] || ' ' ||
    (ARRAY['Văn','Thị','Minh','Quốc','Thanh','Gia'])[1 + ((g * 2) % 6)] || ' ' ||
    (ARRAY['Hùng','Lan','Tuấn','Trang','Khoa','Hương'])[1 + ((g * 3) % 6)],
    'QLCN',
    'CN' || LPAD(g::TEXT, 2, '0'),
    '0901000' || LPAD((3 + g)::TEXT, 3, '0'),
    'Đang làm',
    20000000 + (g % 3) * 2000000,
    NULL
FROM generate_series(1, 12) AS g;

-- 5c. 120 HLV PT 1:1 (GYM): NV016..NV135 (10 PT / chi nhánh ban đầu)
INSERT INTO NhanVien (MaNV, TenNV, MaVaiTro, MaCN, SoDienThoai, TrangThai, LuongCoBan, MucHoaHongBuoi)
SELECT
    'NV' || LPAD((15 + g)::TEXT, 3, '0'),
    (ARRAY['Nguyễn','Trần','Lê','Phạm','Hoàng','Phan','Vũ','Đặng','Bùi','Đỗ'])[1 + (g % 10)] || ' ' ||
    (ARRAY['Đức','Quang','Hữu','Gia','Minh','Anh','Tuấn','Thảo','Ngọc','Bảo'])[1 + ((g * 3) % 10)] || ' ' ||
    (ARRAY['Long','Dũng','Khánh','Vinh','Phong','Lộc','Hải','Học','Sơn','Kiệt'])[1 + ((g * 7) % 10)],
    'GYM',
    'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0'),
    '0902000' || LPAD(g::TEXT, 3, '0'),
    'Đang làm',
    9000000 + (g % 4) * 1000000,
    150000 + (g % 3) * 50000 -- 150k / 200k / 250k mỗi buổi PT hoàn thành
FROM generate_series(1, 120) AS g;

-- 5d. 36 HLV Yoga (NV136..NV171) & 36 HLV GroupX (NV172..NV207)
INSERT INTO NhanVien (MaNV, TenNV, MaVaiTro, MaCN, SoDienThoai, TrangThai, LuongCoBan, MucHoaHongBuoi)
SELECT
    'NV' || LPAD((135 + g)::TEXT, 3, '0'),
    (ARRAY['Nguyễn','Trần','Lê','Phạm','Hoàng','Võ'])[1 + (g % 6)] || ' Thị ' ||
    (ARRAY['Mai','Linh','Vy','Ngân','Thư','Nhi','Trâm','Yến','Châu'])[1 + ((g * 5) % 9)],
    CASE WHEN g <= 36 THEN 'YOGA' ELSE 'GROUPX' END,
    'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0'),
    '0903000' || LPAD(g::TEXT, 3, '0'),
    'Đang làm',
    10000000 + (g % 3) * 1000000,
    180000 + (g % 2) * 40000
FROM generate_series(1, 72) AS g;

-- 5e. 36 Lễ tân (NV208..NV243) & 36 NVBH (NV244..NV279)
INSERT INTO NhanVien (MaNV, TenNV, MaVaiTro, MaCN, SoDienThoai, TrangThai, LuongCoBan, MucHoaHongBuoi)
SELECT
    'NV' || LPAD((207 + g)::TEXT, 3, '0'),
    (ARRAY['Nguyễn','Trần','Lê','Phạm','Huỳnh','Đỗ'])[1 + (g % 6)] || ' ' ||
    (ARRAY['Thanh','Minh','Hoài','Ngọc','Bảo','Thùy'])[1 + ((g * 2) % 6)] || ' ' ||
    (ARRAY['An','Bình','Cường','Dương','Hạnh','Khang','My','Tâm'])[1 + ((g * 5) % 8)],
    CASE WHEN g <= 36 THEN 'LETAN' ELSE 'NVBH' END,
    'CN' || LPAD((1 + ((g - 1) % 12))::TEXT, 2, '0'),
    '0904000' || LPAD(g::TEXT, 3, '0'),
    'Đang làm',
    8000000 + (g % 3) * 500000,
    NULL
FROM generate_series(1, 72) AS g;

-- 6. PhanCong (Lịch sử phân công chi nhánh — có điều chuyển PT giữa các CN để test Vấn đề 5)
-- 6a. Nhân viên KHÔNG điều chuyển (60% PT và toàn bộ vai trò khác trừ QLT)
INSERT INTO PhanCong (MaPhanCong, MaNV, MaCN, NgayBatDau, NgayKetThuc, ThoiDiemGhiNhan)
SELECT
    'PC_' || nv.MaNV || '_01',
    nv.MaNV,
    nv.MaCN,
    DATE '2024-12-01',
    NULL,
    TIMESTAMP '2024-12-01 08:00:00'
FROM NhanVien nv
WHERE nv.MaCN IS NOT NULL
  AND NOT (nv.MaVaiTro = 'GYM' AND SUBSTRING(nv.MaNV FROM 3)::INT <= 65); -- 50 PT đầu (NV016..NV065) sẽ có lịch sử điều chuyển

-- 6b. 50 PT (NV016..NV065) có 2 đợt điều chuyển giữa các chi nhánh trong 2025–2026 (Vấn đề 5)
WITH pt_transfer AS (
    SELECT
        nv.MaNV,
        SUBSTRING(nv.MaNV FROM 3)::INT AS idx,
        nv.MaCN AS cn1,
        'CN' || LPAD((1 + (SUBSTRING(nv.MaNV FROM 3)::INT % 12))::TEXT, 2, '0') AS cn2,
        'CN' || LPAD((1 + ((SUBSTRING(nv.MaNV FROM 3)::INT + 4) % 12))::TEXT, 2, '0') AS cn3,
        DATE '2025-06-15' + ((SUBSTRING(nv.MaNV FROM 3)::INT % 45)) AS ngay_chuyen_1,
        DATE '2026-01-15' + ((SUBSTRING(nv.MaNV FROM 3)::INT % 45)) AS ngay_chuyen_2
    FROM NhanVien nv
    WHERE nv.MaVaiTro = 'GYM' AND SUBSTRING(nv.MaNV FROM 3)::INT <= 65
)
INSERT INTO PhanCong (MaPhanCong, MaNV, MaCN, NgayBatDau, NgayKetThuc, ThoiDiemGhiNhan)
SELECT 'PC_' || MaNV || '_01', MaNV, cn1, DATE '2024-12-01', ngay_chuyen_1 - 1, TIMESTAMP '2024-12-01 08:00:00' FROM pt_transfer
UNION ALL
SELECT 'PC_' || MaNV || '_02', MaNV, cn2, ngay_chuyen_1, ngay_chuyen_2 - 1, (ngay_chuyen_1 - 2)::TIMESTAMP + TIME '09:00' FROM pt_transfer
UNION ALL
SELECT 'PC_' || MaNV || '_03', MaNV, cn3, ngay_chuyen_2, NULL, (ngay_chuyen_2 - 2)::TIMESTAMP + TIME '09:00' FROM pt_transfer;

-- Đồng bộ lại NhanVien.MaCN theo bản ghi PhanCong đang hiệu lực (NgayKetThuc IS NULL)
UPDATE NhanVien nv
SET MaCN = pc.MaCN
FROM PhanCong pc
WHERE pc.MaNV = nv.MaNV AND pc.NgayKetThuc IS NULL;

-- 7. DanhMuc (8 danh mục)
INSERT INTO DanhMuc (MaDanhMuc, TenDanhMuc) VALUES
('TPCN',      'Thực phẩm chức năng'),
('DCTL',      'Dụng cụ tập luyện'),
('PHUKIEN',   'Phụ kiện thể thao'),
('GYMTT',     'Gói Gym tự tập'),
('GYM11',     'Gói Huấn luyện viên cá nhân PT 1:1'),
('YOGALOP',   'Lớp Yoga nhóm cố định'),
('GROUPXLOP', 'Lớp GroupX nhóm cố định'),
('COMBO',     'Gói Combo dài hạn');

-- 8. SanPhamDichVu (64 mặt hàng: 40 SanPham + 24 DichVu)
-- 8a. 40 Sản phẩm vật lý (SP01..SP40)
INSERT INTO SanPhamDichVu (MaSPDV, TenSPDV, MaDanhMuc, Loai, GiaNiemYet)
SELECT
    'SP' || LPAD(g::TEXT, 2, '0'),
    CASE
        WHEN g <= 15 THEN (ARRAY['Whey Protein Isolate','Whey Gold Standard','Mass Gainer','Creatine Monohydrate','BCAA Recovery','Pre-Workout C4','Casein Protein','Omega-3 Fish Oil','Multivitamin Sport','Collagen Fit','L-Carnitine','Glutamine Powder','Electrolyte Mix','Protein Bar Box','EAA Amino'])[g] || ' ' || (g * 100) || 'g'
        WHEN g <= 28 THEN (ARRAY['Thảm Yoga TPE 6mm','Thảm Yoga Cao Su 8mm','Bóng Tập Yoga 65cm','Dây Kháng Lực Mini Band','Dây Nhảy Tốc Độ','Con Lăn Tập Bụng','Gạch Tập Yoga EVA','Thanh Chống Đẩy','Tạ Tay Bọc Cao Su 5kg','Tạ Ấm Kettlebell 8kg','Ống Lăn Foam Roller','Dây Kháng Lực Power Band','Bánh Xe Tập Cơ Bụng'])[g - 15]
        ELSE              (ARRAY['Bình Lắc Shaker 700ml','Bình Nước Thể Thao 1L','Găng Tay Tập Gym','Đai Lưng Tập Tạ','Băng Quấn Cổ Tay','Băng Bảo Vệ Đầu Gối','Khăn Tập Microfiber','Túi Trống Thể Thao','Vớ Chống Trượt Yoga','Dây Kéo Lưng Lifting Straps','Bình Giữ Nhiệt Sport','Túi Đựng Giày Gym'])[g - 28]
    END,
    CASE WHEN g <= 15 THEN 'TPCN' WHEN g <= 28 THEN 'DCTL' ELSE 'PHUKIEN' END,
    'SanPham',
    CASE WHEN g <= 15 THEN 450000 + g * 120000 WHEN g <= 28 THEN 180000 + (g - 15) * 45000 ELSE 90000 + (g - 28) * 35000 END
FROM generate_series(1, 40) AS g;

INSERT INTO SanPham (MaSP, DonViTinh)
SELECT
    MaSPDV,
    CASE MaDanhMuc WHEN 'TPCN' THEN 'Hộp' WHEN 'DCTL' THEN 'Cái' ELSE 'Chiếc' END
FROM SanPhamDichVu
WHERE Loai = 'SanPham';

-- 8b. 24 Gói dịch vụ (DV01..DV24)
INSERT INTO SanPhamDichVu (MaSPDV, TenSPDV, MaDanhMuc, Loai, GiaNiemYet) VALUES
('DV01', 'Gym Tự Tập 1 Tháng',           'GYMTT',     'DichVu',  600000),
('DV02', 'Gym Tự Tập 3 Tháng',           'GYMTT',     'DichVu', 1650000),
('DV03', 'Gym Tự Tập 6 Tháng',           'GYMTT',     'DichVu', 3000000),
('DV04', 'Gym Tự Tập 12 Tháng',          'GYMTT',     'DichVu', 5400000),
('DV05', 'Gym Tự Tập 15 Lượt',           'GYMTT',     'DichVu',  900000),
('DV06', 'Gym Tự Tập 30 Lượt',           'GYMTT',     'DichVu', 1600000),
('DV07', 'Combo Gym VIP 12 Tháng',       'COMBO',     'DichVu', 7200000),
('DV08', 'Combo Gym VIP 24 Tháng',       'COMBO',     'DichVu',12800000),
('DV09', 'PT 1:1 Cơ Bản 10 Buổi',        'GYM11',     'DichVu', 4500000),
('DV10', 'PT 1:1 Tiêu Chuẩn 20 Buổi',    'GYM11',     'DichVu', 8500000),
('DV11', 'PT 1:1 Chuyên Sâu 36 Buổi',    'GYM11',     'DichVu',14400000),
('DV12', 'PT 1:1 Tăng Cơ 50 Buổi',       'GYM11',     'DichVu',19000000),
('DV13', 'PT 1:1 Giảm Mỡ 12 Buổi',       'GYM11',     'DichVu', 5200000),
('DV14', 'PT 1:1 Phục Hồi 16 Buổi',      'GYM11',     'DichVu', 7200000),
('DV15', 'PT 1:1 Thi Đấu 40 Buổi',       'GYM11',     'DichVu',17500000),
('DV16', 'PT 1:1 Trải Nghiệm 5 Buổi',    'GYM11',     'DichVu', 2400000),
('DV17', 'Lớp Yoga Cơ Bản 3 Tháng',      'YOGALOP',   'DichVu', 2400000),
('DV18', 'Lớp Yoga Flow 3 Tháng',        'YOGALOP',   'DichVu', 2700000),
('DV19', 'Lớp Yoga Trị Liệu 6 Tháng',    'YOGALOP',   'DichVu', 4800000),
('DV20', 'Lớp Yoga Nâng Cao 6 Tháng',    'YOGALOP',   'DichVu', 5000000),
('DV21', 'Lớp GroupX HIIT 3 Tháng',      'GROUPXLOP', 'DichVu', 2500000),
('DV22', 'Lớp GroupX Zumba 3 Tháng',     'GROUPXLOP', 'DichVu', 2300000),
('DV23', 'Lớp GroupX BodyPump 6 Tháng',  'GROUPXLOP', 'DichVu', 4600000),
('DV24', 'Lớp GroupX Cardio 6 Tháng',    'GROUPXLOP', 'DichVu', 4400000);

INSERT INTO ThoiHanDichVu (MaDV, ThoiHan, SoBuoi, HinhThucSuDung) VALUES
('DV01', '1 tháng',  NULL, 'Gym tự tập'),
('DV02', '3 tháng',  NULL, 'Gym tự tập'),
('DV03', '6 tháng',  NULL, 'Gym tự tập'),
('DV04', '12 tháng', NULL, 'Gym tự tập'),
('DV05', '3 tháng',  15,   'Gym tự tập'),
('DV06', '6 tháng',  30,   'Gym tự tập'),
('DV07', '12 tháng', NULL, 'Gym tự tập'),
('DV08', '24 tháng', NULL, 'Gym tự tập'),
('DV09', '2 tháng',  10,   'Kèm PT 1:1'),
('DV10', '4 tháng',  20,   'Kèm PT 1:1'),
('DV11', '6 tháng',  36,   'Kèm PT 1:1'),
('DV12', '9 tháng',  50,   'Kèm PT 1:1'),
('DV13', '3 tháng',  12,   'Kèm PT 1:1'),
('DV14', '4 tháng',  16,   'Kèm PT 1:1'),
('DV15', '8 tháng',  40,   'Kèm PT 1:1'),
('DV16', '1 tháng',  5,    'Kèm PT 1:1'),
('DV17', '3 tháng',  24,   'Lớp cố định'),
('DV18', '3 tháng',  24,   'Lớp cố định'),
('DV19', '6 tháng',  48,   'Lớp cố định'),
('DV20', '6 tháng',  48,   'Lớp cố định'),
('DV21', '3 tháng',  24,   'Lớp cố định'),
('DV22', '3 tháng',  24,   'Lớp cố định'),
('DV23', '6 tháng',  48,   'Lớp cố định'),
('DV24', '6 tháng',  48,   'Lớp cố định');

-- 9. ChiTietDichVu (10 bài giảng mẫu cho mỗi gói lớp & PT -> 16 gói x 10 = 160 dòng)
INSERT INTO ChiTietDichVu (MaCTDV, MaDV, ThuTuBuoi, TenBuoi)
SELECT
    dv.MaDV || '_B' || LPAD(b::TEXT, 2, '0'),
    dv.MaDV,
    b,
    CASE dv.HinhThucSuDung
        WHEN 'Lớp cố định' THEN 'Bài ' || b || ' - ' || sp.TenSPDV
        ELSE 'Giáo án buổi ' || b || ' - ' || sp.TenSPDV
    END
FROM ThoiHanDichVu dv
JOIN SanPhamDichVu sp ON sp.MaSPDV = dv.MaDV
CROSS JOIN generate_series(1, 10) AS b
WHERE dv.HinhThucSuDung IN ('Lớp cố định', 'Kèm PT 1:1');

-- 10. KhuyenMai (30 chương trình khuyến mãi trải dài 2025–2026)
INSERT INTO KhuyenMai (
    MaKM, TenKM, MaCode, PhanTramGiam, GiamToiDa, GiaToiThieuApDung,
    MaHangToiThieu, NgayBatDau, NgayKetThuc, SoLuong, SoLuongDaDung, TrangThai
)
SELECT
    'KM' || LPAD(g::TEXT, 2, '0'),
    'Ưu đãi FitLife đợt ' || g,
    CASE WHEN g % 3 = 0 THEN NULL ELSE 'FITLIFE2025_' || LPAD(g::TEXT, 2, '0') END,
    (ARRAY[0.05, 0.10, 0.15, 0.20, 0.25])[1 + (g % 5)],
    (ARRAY[200000, 500000, 1000000, NULL])[1 + (g % 4)],
    (ARRAY[500000, 1000000, 2000000, NULL])[1 + (g % 4)],
    (ARRAY[NULL, 'H01', 'H02', 'H03'])[1 + (g % 4)],
    DATE '2025-01-01' + ((g - 1) * 18),
    DATE '2025-01-01' + ((g - 1) * 18) + 45,
    CASE WHEN g % 4 = 0 THEN NULL ELSE 5000 END,
    0,
    CASE WHEN DATE '2025-01-01' + ((g - 1) * 18) + 45 < DATE '2026-06-30' THEN 'KetThuc' ELSE 'DangChay' END
FROM generate_series(1, 30) AS g;

-- 11. KhuyenMaiChiNhanh (20 chương trình giới hạn chi nhánh; 10 chương trình còn lại áp dụng toàn hệ thống)
INSERT INTO KhuyenMaiChiNhanh (MaCN, MaKM)
SELECT
    'CN' || LPAD(cn::TEXT, 2, '0'),
    'KM' || LPAD(km::TEXT, 2, '0')
FROM generate_series(1, 20) AS km
CROSS JOIN generate_series(1, 12) AS cn
WHERE (km + cn) % 2 = 0;
