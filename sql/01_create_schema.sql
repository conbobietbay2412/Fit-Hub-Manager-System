-- =============================================================================
-- FITLIFE HUB - GYM MANAGEMENT SYSTEM (PostgreSQL 14+)
-- File: 01_create_schema.sql
-- Mô tả: Tạo lược đồ 35 bảng chuẩn hóa (v2) theo thứ tự topo (Level 0 -> 7),
--        đảm bảo KHÔNG có khóa ngoại chéo / vòng lặp tham chiếu.
-- Lưu ý: Chưa tạo Secondary Index/Partition ở file này để phục vụ đo hiệu năng
--        trước và sau tối ưu ở Giai đoạn 2.
-- =============================================================================

-- Xóa bảng cũ nếu tồn tại (theo thứ tự ngược lại với phụ thuộc khóa ngoại)
DROP TABLE IF EXISTS DanhGiaHLV CASCADE;
DROP TABLE IF EXISTS ChiTietSuDungDichVu CASCADE;
DROP TABLE IF EXISTS ChiTietLopHoc CASCADE;
DROP TABLE IF EXISTS LichHen CASCADE;
DROP TABLE IF EXISTS GoiDaMua CASCADE;
DROP TABLE IF EXISTS LoDangBan CASCADE;
DROP TABLE IF EXISTS XepLichBuoiHoc CASCADE;
DROP TABLE IF EXISTS LichLop CASCADE;
DROP TABLE IF EXISTS ThanhToan CASCADE;
DROP TABLE IF EXISTS ChiTietHoaDon CASCADE;
DROP TABLE IF EXISTS ChiTietDieuChuyen CASCADE;
DROP TABLE IF EXISTS TonKhoTheoLo CASCADE;
DROP TABLE IF EXISTS CheckIn CASCADE;
DROP TABLE IF EXISTS LopHoc CASCADE;
DROP TABLE IF EXISTS HoaDon CASCADE;
DROP TABLE IF EXISTS LoHang CASCADE;
DROP TABLE IF EXISTS ChiTietDichVu CASCADE;
DROP TABLE IF EXISTS PhieuDieuChuyen CASCADE;
DROP TABLE IF EXISTS PhieuNhap CASCADE;
DROP TABLE IF EXISTS KhuyenMaiChiNhanh CASCADE;
DROP TABLE IF EXISTS KhuyenMaiHoiVien CASCADE;
DROP TABLE IF EXISTS ThoiHanDichVu CASCADE;
DROP TABLE IF EXISTS SanPham CASCADE;
DROP TABLE IF EXISTS BangHoaHong CASCADE;
DROP TABLE IF EXISTS PhanCong CASCADE;
DROP TABLE IF EXISTS LichSuHang CASCADE;
DROP TABLE IF EXISTS KhuyenMai CASCADE;
DROP TABLE IF EXISTS SanPhamDichVu CASCADE;
DROP TABLE IF EXISTS NhanVien CASCADE;
DROP TABLE IF EXISTS PhongTap CASCADE;
DROP TABLE IF EXISTS HoiVien CASCADE;
DROP TABLE IF EXISTS DanhMuc CASCADE;
DROP TABLE IF EXISTS VaiTro CASCADE;
DROP TABLE IF EXISTS ChiNhanh CASCADE;
DROP TABLE IF EXISTS HangHoiVien CASCADE;

-- =============================================================================
-- LEVEL 0: CÁC BẢNG DANH MỤC GỐC (KHÔNG CÓ KHÓA NGOẠI)
-- =============================================================================

CREATE TABLE HangHoiVien (
    MaHang          VARCHAR(10)     PRIMARY KEY,
    TenHang         VARCHAR(50)     NOT NULL,
    DiemToiThieu    INTEGER         NOT NULL CHECK (DiemToiThieu >= 0),
    QuyenLoi        TEXT
);

CREATE TABLE ChiNhanh (
    MaCN            VARCHAR(10)     PRIMARY KEY,
    TenCN           VARCHAR(100)    NOT NULL,
    DiaChi          VARCHAR(255)    NOT NULL,
    SoDienThoai     VARCHAR(20)     NOT NULL,
    GioMoCua        TIME            NOT NULL,
    GioDongCua      TIME            NOT NULL,
    CONSTRAINT chk_chinhanh_gio CHECK (GioDongCua > GioMoCua)
);

CREATE TABLE VaiTro (
    MaVaiTro        VARCHAR(15)     PRIMARY KEY,
    TenVaiTro       VARCHAR(100)    NOT NULL
);

CREATE TABLE DanhMuc (
    MaDanhMuc       VARCHAR(20)     PRIMARY KEY,
    TenDanhMuc      VARCHAR(100)    NOT NULL
);

-- =============================================================================
-- LEVEL 1: PHỤ THUỘC LEVEL 0
-- =============================================================================

CREATE TABLE HoiVien (
    MaHV            VARCHAR(20)     PRIMARY KEY,
    TenHV           VARCHAR(100)    NOT NULL,
    TongDiem        INTEGER         NOT NULL DEFAULT 0 CHECK (TongDiem >= 0),
    MaHangHienTai   VARCHAR(10)     NOT NULL DEFAULT 'H01'
                    REFERENCES HangHoiVien(MaHang),
    Email           VARCHAR(120),
    SoDienThoai     VARCHAR(20)     NOT NULL UNIQUE,
    CCCD            VARCHAR(20)     NOT NULL UNIQUE,
    GioiTinh        VARCHAR(10)     NOT NULL CHECK (GioiTinh IN ('Nam', 'Nữ')),
    NgaySinh        DATE,
    NgayDangKy      DATE            NOT NULL DEFAULT CURRENT_DATE
);

CREATE TABLE PhongTap (
    MaPhong         VARCHAR(15)     PRIMARY KEY,
    TenPhong        VARCHAR(100)    NOT NULL,
    LoaiPhong       VARCHAR(20)     NOT NULL CHECK (LoaiPhong IN ('Yoga', 'GroupX', 'Gym', 'PT')),
    SucChua         INTEGER         NOT NULL CHECK (SucChua > 0),
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN)
);

CREATE TABLE NhanVien (
    MaNV            VARCHAR(15)     PRIMARY KEY,
    TenNV           VARCHAR(100)    NOT NULL,
    MaVaiTro        VARCHAR(15)     NOT NULL REFERENCES VaiTro(MaVaiTro),
    MaCN            VARCHAR(10)     REFERENCES ChiNhanh(MaCN), -- NULL nếu là Quản lý tổng (QLT)
    SoDienThoai     VARCHAR(20)     NOT NULL UNIQUE,
    TrangThai       VARCHAR(20)     NOT NULL DEFAULT 'Đang làm'
                    CHECK (TrangThai IN ('Đang làm', 'Nghỉ việc')),
    LuongCoBan      NUMERIC(12, 2)  NOT NULL CHECK (LuongCoBan >= 0),
    MucHoaHongBuoi  NUMERIC(12, 2)  CHECK (MucHoaHongBuoi IS NULL OR MucHoaHongBuoi >= 0)
);

CREATE TABLE SanPhamDichVu (
    MaSPDV          VARCHAR(20)     PRIMARY KEY,
    TenSPDV         VARCHAR(150)    NOT NULL,
    MaDanhMuc       VARCHAR(20)     NOT NULL REFERENCES DanhMuc(MaDanhMuc),
    Loai            VARCHAR(15)     NOT NULL CHECK (Loai IN ('SanPham', 'DichVu')),
    GiaNiemYet      NUMERIC(12, 2)  NOT NULL CHECK (GiaNiemYet >= 0)
);

CREATE TABLE KhuyenMai (
    MaKM                VARCHAR(20)     PRIMARY KEY,
    TenKM               VARCHAR(150)    NOT NULL,
    MaCode              VARCHAR(30)     UNIQUE,
    PhanTramGiam        NUMERIC(5, 4)   NOT NULL CHECK (PhanTramGiam > 0 AND PhanTramGiam <= 1),
    GiamToiDa           NUMERIC(12, 2)  CHECK (GiamToiDa IS NULL OR GiamToiDa >= 0),
    GiaToiThieuApDung   NUMERIC(12, 2)  CHECK (GiaToiThieuApDung IS NULL OR GiaToiThieuApDung >= 0),
    MaHangToiThieu      VARCHAR(10)     REFERENCES HangHoiVien(MaHang),
    NgayBatDau          DATE            NOT NULL,
    NgayKetThuc         DATE            NOT NULL,
    SoLuong             INTEGER         CHECK (SoLuong IS NULL OR SoLuong > 0),
    SoLuongDaDung       INTEGER         NOT NULL DEFAULT 0 CHECK (SoLuongDaDung >= 0),
    TrangThai           VARCHAR(20)     NOT NULL DEFAULT 'DangChay'
                        CHECK (TrangThai IN ('Nhap', 'DangChay', 'TamDung', 'KetThuc')),
    CONSTRAINT chk_km_ngay CHECK (NgayKetThuc >= NgayBatDau),
    CONSTRAINT chk_km_soluong CHECK (SoLuong IS NULL OR SoLuongDaDung <= SoLuong)
);

-- =============================================================================
-- LEVEL 2: PHỤ THUỘC LEVEL 0 - 1
-- =============================================================================

CREATE TABLE LichSuHang (
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    MaHang          VARCHAR(10)     NOT NULL REFERENCES HangHoiVien(MaHang),
    NgayDatHang     DATE            NOT NULL,
    PRIMARY KEY (MaHV, MaHang)
);

CREATE TABLE PhanCong (
    MaPhanCong      VARCHAR(20)     PRIMARY KEY,
    MaNV            VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    NgayBatDau      DATE            NOT NULL,
    NgayKetThuc     DATE,
    ThoiDiemGhiNhan TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_phancong_ngay CHECK (NgayKetThuc IS NULL OR NgayKetThuc >= NgayBatDau)
);

CREATE TABLE BangHoaHong (
    MaBangHH        VARCHAR(25)     PRIMARY KEY,
    MaHLV           VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    Thang           SMALLINT        NOT NULL CHECK (Thang BETWEEN 1 AND 12),
    Nam             SMALLINT        NOT NULL CHECK (Nam >= 2020),
    SoBuoiHoanThanh INTEGER         NOT NULL DEFAULT 0 CHECK (SoBuoiHoanThanh >= 0),
    TongHoaHong     NUMERIC(14, 2)  NOT NULL DEFAULT 0 CHECK (TongHoaHong >= 0),
    NgayChot        DATE            NOT NULL,
    CONSTRAINT uq_banghoahong UNIQUE (MaHLV, MaCN, Thang, Nam)
);

CREATE TABLE SanPham (
    MaSP            VARCHAR(20)     PRIMARY KEY REFERENCES SanPhamDichVu(MaSPDV),
    DonViTinh       VARCHAR(30)
);

CREATE TABLE ThoiHanDichVu (
    MaDV            VARCHAR(20)     PRIMARY KEY REFERENCES SanPhamDichVu(MaSPDV),
    ThoiHan         VARCHAR(30),
    SoBuoi          INTEGER         CHECK (SoBuoi IS NULL OR SoBuoi > 0),
    HinhThucSuDung  VARCHAR(30)     NOT NULL
                    CHECK (HinhThucSuDung IN ('Gym tự tập', 'Lớp cố định', 'Kèm PT 1:1'))
);

CREATE TABLE KhuyenMaiHoiVien (
    MaKM            VARCHAR(20)     NOT NULL REFERENCES KhuyenMai(MaKM),
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    NgayNhan        DATE            NOT NULL,
    TrangThai       VARCHAR(20)     NOT NULL DEFAULT 'ChuaSuDung'
                    CHECK (TrangThai IN ('ChuaSuDung', 'DaSuDung', 'QuaHan')),
    PRIMARY KEY (MaKM, MaHV)
);

CREATE TABLE KhuyenMaiChiNhanh (
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    MaKM            VARCHAR(20)     NOT NULL REFERENCES KhuyenMai(MaKM),
    PRIMARY KEY (MaCN, MaKM)
);

CREATE TABLE PhieuNhap (
    MaPhieu         VARCHAR(20)     PRIMARY KEY,
    MaCNNhap        VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    MaNV            VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    NgayNhap        DATE            NOT NULL
);

CREATE TABLE PhieuDieuChuyen (
    MaPhieuDieuChuyen   VARCHAR(20) PRIMARY KEY,
    MaCNXuat            VARCHAR(10) NOT NULL REFERENCES ChiNhanh(MaCN),
    MaCNNhan            VARCHAR(10) NOT NULL REFERENCES ChiNhanh(MaCN),
    MaNV                VARCHAR(15) NOT NULL REFERENCES NhanVien(MaNV),
    NgayDieuChuyen      DATE        NOT NULL,
    CONSTRAINT chk_dieuchuyen_cn CHECK (MaCNXuat <> MaCNNhan)
);

-- =============================================================================
-- LEVEL 3: PHỤ THUỘC LEVEL 0 - 2
-- =============================================================================

CREATE TABLE ChiTietDichVu (
    MaCTDV          VARCHAR(25)     PRIMARY KEY,
    MaDV            VARCHAR(20)     NOT NULL REFERENCES ThoiHanDichVu(MaDV),
    ThuTuBuoi       INTEGER         NOT NULL CHECK (ThuTuBuoi > 0),
    TenBuoi         VARCHAR(150)    NOT NULL,
    CONSTRAINT uq_ctdv_thutu UNIQUE (MaDV, ThuTuBuoi)
);

CREATE TABLE LoHang (
    MaLo            VARCHAR(25)     PRIMARY KEY,
    MaSP            VARCHAR(20)     NOT NULL REFERENCES SanPham(MaSP),
    MaPhieu         VARCHAR(20)     NOT NULL REFERENCES PhieuNhap(MaPhieu),
    SoLuongNhap     INTEGER         NOT NULL CHECK (SoLuongNhap > 0),
    NgaySanXuat     DATE            NOT NULL,
    HanSuDung       DATE,
    CONSTRAINT chk_lohang_hsd CHECK (HanSuDung IS NULL OR HanSuDung >= NgaySanXuat)
);

CREATE TABLE HoaDon (
    MaHD                VARCHAR(25)     PRIMARY KEY,
    MaHV                VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    MaCN                VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    MaNV                VARCHAR(15)     REFERENCES NhanVien(MaNV), -- NULL nếu mua online
    NgayLap             TIMESTAMP       NOT NULL,
    MaKM                VARCHAR(20)     REFERENCES KhuyenMai(MaKM),
    TongHoaDonGoc       NUMERIC(14, 2)  NOT NULL DEFAULT 0 CHECK (TongHoaDonGoc >= 0),
    TongHoaDonKhuyenMai NUMERIC(14, 2)  NOT NULL DEFAULT 0 CHECK (TongHoaDonKhuyenMai >= 0),
    TrangThai           VARCHAR(25)     NOT NULL DEFAULT 'Chờ thanh toán'
                        CHECK (TrangThai IN ('Chờ thanh toán', 'Đã thanh toán', 'Đã hủy')),
    CONSTRAINT chk_hd_tong CHECK (TongHoaDonKhuyenMai <= TongHoaDonGoc)
);

CREATE TABLE LopHoc (
    MaLopHoc        VARCHAR(20)     PRIMARY KEY,
    TenLop          VARCHAR(150)    NOT NULL,
    MaPhong         VARCHAR(15)     NOT NULL REFERENCES PhongTap(MaPhong),
    MaDV            VARCHAR(20)     NOT NULL REFERENCES ThoiHanDichVu(MaDV),
    SoLuongToiDa    INTEGER         NOT NULL CHECK (SoLuongToiDa > 0),
    SoLuongDaDangKy INTEGER         NOT NULL DEFAULT 0 CHECK (SoLuongDaDangKy >= 0),
    NgayBatDau      DATE            NOT NULL,
    NgayKetThuc     DATE            NOT NULL,
    CONSTRAINT chk_lophoc_siso CHECK (SoLuongDaDangKy <= SoLuongToiDa),
    CONSTRAINT chk_lophoc_ngay CHECK (NgayKetThuc >= NgayBatDau)
);

CREATE TABLE CheckIn (
    MaCheckIn       VARCHAR(25)     PRIMARY KEY,
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    MaLeTan         VARCHAR(15)     REFERENCES NhanVien(MaNV), -- NULL nếu quét QR tự động
    ThoiGianVao     TIMESTAMP       NOT NULL,
    ThoiGianRa      TIMESTAMP,
    CuaKiemSoat     VARCHAR(50),
    CONSTRAINT chk_checkin_nguon CHECK (MaLeTan IS NOT NULL OR CuaKiemSoat IS NOT NULL),
    CONSTRAINT chk_checkin_tg CHECK (ThoiGianRa IS NULL OR ThoiGianRa >= ThoiGianVao)
);

-- =============================================================================
-- LEVEL 4: PHỤ THUỘC LEVEL 0 - 3
-- =============================================================================

CREATE TABLE TonKhoTheoLo (
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    MaLo            VARCHAR(25)     NOT NULL REFERENCES LoHang(MaLo),
    SoLuongTon      INTEGER         NOT NULL DEFAULT 0 CHECK (SoLuongTon >= 0),
    PRIMARY KEY (MaCN, MaLo)
);

CREATE TABLE ChiTietDieuChuyen (
    MaPhieuDieuChuyen   VARCHAR(20) NOT NULL REFERENCES PhieuDieuChuyen(MaPhieuDieuChuyen),
    MaLo                VARCHAR(25) NOT NULL REFERENCES LoHang(MaLo),
    SoLuong             INTEGER     NOT NULL CHECK (SoLuong > 0),
    PRIMARY KEY (MaPhieuDieuChuyen, MaLo)
);

CREATE TABLE ChiTietHoaDon (
    MaHD            VARCHAR(25)     NOT NULL REFERENCES HoaDon(MaHD),
    MaSPDV          VARCHAR(20)     NOT NULL REFERENCES SanPhamDichVu(MaSPDV),
    SoLuong         INTEGER         NOT NULL CHECK (SoLuong > 0),
    DonGia          NUMERIC(12, 2)  NOT NULL CHECK (DonGia >= 0),
    MaLo            VARCHAR(25)     REFERENCES LoHang(MaLo), -- NULL nếu là dịch vụ
    PRIMARY KEY (MaHD, MaSPDV)
);

CREATE TABLE ThanhToan (
    MaThanhToan     VARCHAR(25)     PRIMARY KEY,
    MaHD            VARCHAR(25)     NOT NULL UNIQUE REFERENCES HoaDon(MaHD),
    SoTien          NUMERIC(14, 2)  NOT NULL CHECK (SoTien >= 0),
    PhuongThuc      VARCHAR(30)     NOT NULL
                    CHECK (PhuongThuc IN ('Tiền mặt', 'VNPAY', 'Thẻ', 'Chuyển khoản')),
    MaGiaoDich      VARCHAR(60),
    ThoiGian        TIMESTAMP       NOT NULL,
    TrangThai       VARCHAR(20)     NOT NULL CHECK (TrangThai IN ('Thành Công', 'Thất Bại'))
);

CREATE TABLE LichLop (
    MaLichLop       VARCHAR(20)     PRIMARY KEY,
    MaLopHoc        VARCHAR(20)     NOT NULL REFERENCES LopHoc(MaLopHoc),
    ThuTrongTuan    SMALLINT        NOT NULL CHECK (ThuTrongTuan BETWEEN 2 AND 8),
    GioBatDau       TIME            NOT NULL,
    GioKetThuc      TIME            NOT NULL,
    CONSTRAINT chk_lichlop_gio CHECK (GioKetThuc > GioBatDau)
);

CREATE TABLE XepLichBuoiHoc (
    MaBuoiHoc       VARCHAR(25)     PRIMARY KEY,
    MaLopHoc        VARCHAR(20)     NOT NULL REFERENCES LopHoc(MaLopHoc),
    MaPhong         VARCHAR(15)     NOT NULL REFERENCES PhongTap(MaPhong),
    MaCTDV          VARCHAR(25)     REFERENCES ChiTietDichVu(MaCTDV),
    MaHLV           VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    NgayHoc         DATE            NOT NULL,
    GioBatDau       TIME            NOT NULL,
    GioKetThuc      TIME            NOT NULL,
    TrangThai       VARCHAR(20)     NOT NULL DEFAULT 'Chưa diễn ra'
                    CHECK (TrangThai IN ('Chưa diễn ra', 'Đã dạy', 'Hoãn', 'Hủy')),
    CONSTRAINT chk_buoihoc_gio CHECK (GioKetThuc > GioBatDau)
);

-- =============================================================================
-- LEVEL 5: PHỤ THUỘC LEVEL 0 - 4 (CÓ KHÓA NGOẠI GHÉP)
-- =============================================================================

CREATE TABLE LoDangBan (
    MaCN            VARCHAR(10)     NOT NULL,
    MaSP            VARCHAR(20)     NOT NULL REFERENCES SanPham(MaSP),
    MaLo            VARCHAR(25)     NOT NULL,
    PRIMARY KEY (MaCN, MaSP),
    CONSTRAINT fk_lodangban_tonkho
        FOREIGN KEY (MaCN, MaLo) REFERENCES TonKhoTheoLo(MaCN, MaLo)
);

CREATE TABLE GoiDaMua (
    MaGoiDaMua      VARCHAR(25)     PRIMARY KEY,
    MaHD            VARCHAR(25)     NOT NULL,
    MaDV            VARCHAR(20)     NOT NULL REFERENCES ThoiHanDichVu(MaDV),
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    NgayKichHoat    DATE,
    NgayHetHan      DATE,
    SoBuoiConLai    INTEGER         CHECK (SoBuoiConLai IS NULL OR SoBuoiConLai >= 0),
    TrangThai       VARCHAR(25)     NOT NULL DEFAULT 'Chưa kích hoạt'
                    CHECK (TrangThai IN ('Chưa kích hoạt', 'Đang dùng', 'Hết hạn', 'Đã dùng hết')),
    CONSTRAINT fk_goidamua_cthd
        FOREIGN KEY (MaHD, MaDV) REFERENCES ChiTietHoaDon(MaHD, MaSPDV),
    CONSTRAINT chk_gdm_ngay
        CHECK (NgayKichHoat IS NULL OR NgayHetHan IS NULL OR NgayHetHan >= NgayKichHoat)
);

-- =============================================================================
-- LEVEL 6: PHỤ THUỘC LEVEL 0 - 5
-- =============================================================================

CREATE TABLE LichHen (
    MaLichHen       VARCHAR(25)     PRIMARY KEY,
    MaPT            VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    MaGoiDaMua      VARCHAR(25)     NOT NULL REFERENCES GoiDaMua(MaGoiDaMua),
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    MaCN            VARCHAR(10)     NOT NULL REFERENCES ChiNhanh(MaCN),
    NgayTap         DATE            NOT NULL,
    BatDau          TIME            NOT NULL,
    KetThuc         TIME            NOT NULL,
    TrangThai       VARCHAR(25)     NOT NULL DEFAULT 'Đã đặt'
                    CHECK (TrangThai IN ('Đã đặt', 'Đã hoàn thành', 'Đã hủy', 'Không đến lớp')),
    CONSTRAINT chk_lichhen_gio CHECK (KetThuc > BatDau)
);

CREATE TABLE ChiTietLopHoc (
    MaDangKy        VARCHAR(25)     PRIMARY KEY,
    MaLopHoc        VARCHAR(20)     NOT NULL REFERENCES LopHoc(MaLopHoc),
    MaGoiDaMua      VARCHAR(25)     NOT NULL REFERENCES GoiDaMua(MaGoiDaMua),
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    NgayDangKy      DATE            NOT NULL,
    TrangThai       VARCHAR(20)     NOT NULL DEFAULT 'Đang học'
                    CHECK (TrangThai IN ('Đang học', 'Đã hủy chỗ', 'Hoàn thành'))
);

-- =============================================================================
-- LEVEL 7: PHỤ THUỘC LEVEL 0 - 6 (BẢNG LÁ)
-- =============================================================================

CREATE TABLE ChiTietSuDungDichVu (
    MaSuDung        VARCHAR(25)     PRIMARY KEY,
    MaCheckIn       VARCHAR(25)     NOT NULL REFERENCES CheckIn(MaCheckIn),
    MaGoiDaMua      VARCHAR(25)     NOT NULL REFERENCES GoiDaMua(MaGoiDaMua),
    MaLichHenPT     VARCHAR(25)     REFERENCES LichHen(MaLichHen),
    MaBuoiHoc       VARCHAR(25)     REFERENCES XepLichBuoiHoc(MaBuoiHoc),
    CONSTRAINT chk_ctsd_xor
        CHECK (NOT (MaLichHenPT IS NOT NULL AND MaBuoiHoc IS NOT NULL))
);

CREATE TABLE DanhGiaHLV (
    MaDanhGia       VARCHAR(25)     PRIMARY KEY,
    MaHV            VARCHAR(20)     NOT NULL REFERENCES HoiVien(MaHV),
    MaHLV           VARCHAR(15)     NOT NULL REFERENCES NhanVien(MaNV),
    MaLichHen       VARCHAR(25)     REFERENCES LichHen(MaLichHen),
    MaBuoiHoc       VARCHAR(25)     REFERENCES XepLichBuoiHoc(MaBuoiHoc),
    DiemDanhGia     SMALLINT        NOT NULL CHECK (DiemDanhGia BETWEEN 1 AND 5),
    NhanXet         TEXT,
    ThoiGianDanhGia TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_danhgia_xor CHECK (
        (MaLichHen IS NOT NULL AND MaBuoiHoc IS NULL) OR
        (MaLichHen IS NULL AND MaBuoiHoc IS NOT NULL)
    ),
    CONSTRAINT uq_danhgia_pt UNIQUE (MaHV, MaLichHen),
    CONSTRAINT uq_danhgia_lop UNIQUE (MaHV, MaBuoiHoc, MaHLV)
);
