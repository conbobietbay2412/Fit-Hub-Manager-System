DROP TABLE IF EXISTS tmp_test_results;

-- 1. Xóa bảng log & bảng lá phụ thuộc
DELETE FROM LogTichDiem
WHERE MaThanhToan IN ('TT_TEST_01', 'TT_TEST_LOP')
   OR MaHV = 'HV_TEST_01';

DELETE FROM DanhGiaHLV
WHERE MaHV = 'HV_TEST_01'
   OR MaLichHen IN ('PT_TEST_01', 'PT_TEST_02');

DELETE FROM ChiTietSuDungDichVu
WHERE MaCheckIn = 'CI_TEST_01'
   OR MaGoiDaMua IN ('GDM_HD_TEST_01_DV01_1', 'GDM_HD_TEST_01_DV12_1', 'GDM_HD_TEST_LOP_DV17_1')
   OR MaLichHenPT IN ('PT_TEST_01', 'PT_TEST_02');

-- 2. Xóa lịch hẹn PT & đăng ký lớp
DELETE FROM LichHen
WHERE MaLichHen IN ('PT_TEST_01', 'PT_TEST_02')
   OR MaHV = 'HV_TEST_01';

DELETE FROM ChiTietLopHoc
WHERE MaDangKy = 'DK_TEST_01'
   OR MaLopHoc = 'LH_TEST_01'
   OR MaHV = 'HV_TEST_01';

-- 3. Xóa gói đã mua
DELETE FROM GoiDaMua
WHERE MaGoiDaMua IN ('GDM_HD_TEST_01_DV01_1', 'GDM_HD_TEST_01_DV12_1', 'GDM_HD_TEST_LOP_DV17_1')
   OR MaHV = 'HV_TEST_01';

-- 4. Xóa thanh toán & chi tiết hóa đơn
DELETE FROM ThanhToan
WHERE MaThanhToan IN ('TT_TEST_01', 'TT_TEST_LOP')
   OR MaHD IN ('HD_TEST_01', 'HD_TEST_LOP');

DELETE FROM ChiTietHoaDon
WHERE MaHD IN ('HD_TEST_01', 'HD_TEST_LOP');

-- 5. Xóa check-in, lớp học & hóa đơn
DELETE FROM CheckIn
WHERE MaCheckIn = 'CI_TEST_01'
   OR MaHV = 'HV_TEST_01';

DELETE FROM LopHoc
WHERE MaLopHoc = 'LH_TEST_01';

DELETE FROM HoaDon
WHERE MaHD IN ('HD_TEST_01', 'HD_TEST_LOP')
   OR MaHV = 'HV_TEST_01';

-- 6. Xóa lịch sử hạng & hội viên mẫu
DELETE FROM LichSuHang
WHERE MaHV = 'HV_TEST_01';

DELETE FROM HoiVien
WHERE MaHV = 'HV_TEST_01';

-- 7. Xóa phân công test & mở lại phân công gốc của NV016
DELETE FROM PhanCong
WHERE MaPhanCong = 'PC_TEST_01';

UPDATE PhanCong
SET NgayKetThuc = NULL
WHERE MaNV = 'NV016'
  AND MaPhanCong = (
      SELECT MaPhanCong
      FROM PhanCong
      WHERE MaNV = 'NV016'
      ORDER BY NgayBatDau DESC
      LIMIT 1
  );

UPDATE NhanVien
SET MaCN = (
    SELECT MaCN
    FROM PhanCong
    WHERE MaNV = 'NV016' AND NgayKetThuc IS NULL
    LIMIT 1
)
WHERE MaNV = 'NV016';