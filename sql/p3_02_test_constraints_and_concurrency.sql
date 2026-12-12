-- =============================================================================
-- FITLIFE HUB - BỘ KIỂM THỬ RÀNG BUỘC & GIAO DỊCH TỰ ĐỘNG
-- File: p3_02_test_constraints_and_concurrency.sql
-- =============================================================================
DROP TABLE IF EXISTS tmp_test_results;
CREATE TEMP TABLE tmp_test_results (
    stt         SERIAL PRIMARY KEY,
    phan_he     VARCHAR(30),
    ten_test    VARCHAR(120),
    ket_qua     VARCHAR(10),
    chi_tiet    TEXT
);

DO $$
DECLARE
    v_diem      INTEGER;
    v_hang      VARCHAR(10);
    v_siso_1    INTEGER;
    v_siso_2    INTEGER;
    v_cn_pt     VARCHAR(10);
BEGIN
    -- =========================================================================
    -- TEST 1 (Lộc - QT01): Đăng ký hội viên mới & Rollback khi trùng SĐT/CCCD
    -- =========================================================================
    CALL sp_dang_ky_hoi_vien('HV_TEST_01', 'Nguyễn Văn Test', 'test01@fitlife.vn', '0999888777', '079206009999', 'Nam', DATE '2000-05-10');

    IF EXISTS (SELECT 1 FROM HoiVien WHERE MaHV = 'HV_TEST_01' AND TongDiem = 0 AND MaHangHienTai = 'H01')
       AND EXISTS (SELECT 1 FROM LichSuHang WHERE MaHV = 'HV_TEST_01' AND MaHang = 'H01') THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT01 - Lộc', 'Đăng ký HV mới + khởi tạo LichSuHang H01', 'PASS', 'Tạo đủ bản ghi HoiVien và LichSuHang.');
    ELSE
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT01 - Lộc', 'Đăng ký HV mới + khởi tạo LichSuHang H01', 'FAIL', 'Thiếu dữ liệu khởi tạo.');
    END IF;

    BEGIN
        CALL sp_dang_ky_hoi_vien('HV_TEST_ERR', 'Trùng SĐT', 'err@fitlife.vn', '0999888777', '079206008888', 'Nữ');
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT01 - Lộc', 'Chặn trùng SĐT/CCCD & không sinh dòng mồ côi', 'FAIL', 'Không báo lỗi khi trùng SĐT.');
    EXCEPTION WHEN OTHERS THEN
        IF NOT EXISTS (SELECT 1 FROM LichSuHang WHERE MaHV = 'HV_TEST_ERR') THEN
            INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
            VALUES ('QT01 - Lộc', 'Chặn trùng SĐT/CCCD & không sinh dòng mồ côi', 'PASS', SQLERRM);
        ELSE
            INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
            VALUES ('QT01 - Lộc', 'Chặn trùng SĐT/CCCD & không sinh dòng mồ côi', 'FAIL', 'Vẫn còn dòng mồ côi ở LichSuHang.');
        END IF;
    END;

    -- =========================================================================
    -- TEST 2 & 3 (Hải + Lộc - QT02/QT08): Thanh toán, chống lặp & nâng hạng
    -- =========================================================================
    INSERT INTO HoaDon (MaHD, MaHV, MaCN, MaNV, NgayLap, TongHoaDonGoc, TongHoaDonKhuyenMai, TrangThai)
    VALUES ('HD_TEST_01', 'HV_TEST_01', 'CN01', 'NV244', CURRENT_TIMESTAMP, 2500000, 2500000, 'Chờ thanh toán');

    INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia, MaLo)
    VALUES ('HD_TEST_01', 'DV01', 1, 600000, NULL),
           ('HD_TEST_01', 'DV12', 1, 1900000, NULL);

    -- Gọi thanh toán 2 lần cùng MaHD để kiểm tra Idempotency
    CALL sp_xac_nhan_thanh_toan('TT_TEST_01', 'HD_TEST_01', 2500000, 'VNPAY', 'GD_TEST_01');
    CALL sp_xac_nhan_thanh_toan('TT_TEST_01', 'HD_TEST_01', 2500000, 'VNPAY', 'GD_TEST_01');

    SELECT TongDiem, MaHangHienTai INTO v_diem, v_hang FROM HoiVien WHERE MaHV = 'HV_TEST_01';

    IF v_diem = 25 AND v_hang = 'H02' THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT08 - Lộc', 'Cộng điểm (25đ -> Bạc H02) & Chống gửi lặp thanh toán', 'PASS', 'TongDiem = 25, MaHangHienTai = H02 (không bị nhân đôi).');
    ELSE
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT08 - Lộc', 'Cộng điểm (25đ -> Bạc H02) & Chống gửi lặp thanh toán', 'FAIL', format('TongDiem=%s, Hang=%s', v_diem, v_hang));
    END IF;

    -- =========================================================================
    -- TEST 4 (Vinh - QT03/QT06): Kích hoạt gói & Check-in sử dụng
    -- =========================================================================
    CALL sp_kich_hoat_goi('GDM_HD_TEST_01_DV01_1', 'HV_TEST_01', CURRENT_DATE);
    CALL sp_kich_hoat_goi('GDM_HD_TEST_01_DV12_1', 'HV_TEST_01', CURRENT_DATE);
    CALL sp_checkin_su_dung('CI_TEST_01', 'HV_TEST_01', 'CN01', 'NV208', 'QUAY_LETAN_CN01', 'GDM_HD_TEST_01_DV01_1', NULL, NULL);

    IF EXISTS (SELECT 1 FROM CheckIn WHERE MaCheckIn = 'CI_TEST_01') THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT06 - Vinh', 'Kích hoạt gói & Check-in ghi nhận sử dụng', 'PASS', 'Ghi nhận CI_TEST_01 thành công.');
    ELSE
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT06 - Vinh', 'Kích hoạt gói & Check-in ghi nhận sử dụng', 'FAIL', 'Không tìm thấy CI_TEST_01.');
    END IF;

    -- =========================================================================
    -- TEST 5 (Học - QT05): Đăng ký lớp chạm trần sĩ số & Hủy hoàn chỗ
    -- =========================================================================
    INSERT INTO LopHoc (MaLopHoc, TenLop, MaPhong, MaDV, SoLuongToiDa, SoLuongDaDangKy, NgayBatDau, NgayKetThuc)
    VALUES ('LH_TEST_01', 'Yoga Test 1 Chỗ', 'P_CN01_YG1', 'DV17', 1, 0, CURRENT_DATE, CURRENT_DATE + 90);

    INSERT INTO HoaDon (MaHD, MaHV, MaCN, MaNV, NgayLap, TongHoaDonGoc, TongHoaDonKhuyenMai, TrangThai)
    VALUES ('HD_TEST_LOP', 'HV_TEST_01', 'CN01', 'NV244', CURRENT_TIMESTAMP, 2400000, 2400000, 'Chờ thanh toán');
    INSERT INTO ChiTietHoaDon VALUES ('HD_TEST_LOP', 'DV17', 1, 2400000, NULL);
    CALL sp_xac_nhan_thanh_toan('TT_TEST_LOP', 'HD_TEST_LOP', 2400000, 'Tiền mặt', NULL);
    CALL sp_kich_hoat_goi('GDM_HD_TEST_LOP_DV17_1', 'HV_TEST_01', CURRENT_DATE);

    CALL sp_dang_ky_lop('DK_TEST_01', 'LH_TEST_01', 'GDM_HD_TEST_LOP_DV17_1', 'HV_TEST_01');
    SELECT SoLuongDaDangKy INTO v_siso_1 FROM LopHoc WHERE MaLopHoc = 'LH_TEST_01';

    CALL sp_huy_dang_ky_lop('DK_TEST_01');
    SELECT SoLuongDaDangKy INTO v_siso_2 FROM LopHoc WHERE MaLopHoc = 'LH_TEST_01';

    IF v_siso_1 = 1 AND v_siso_2 = 0 THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT05 - Học', 'Tăng/giảm sĩ số lớp đồng bộ khi đăng ký và hủy', 'PASS', 'Sĩ số: 0 -> 1 -> 0.');
    ELSE
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT05 - Học', 'Tăng/giảm sĩ số lớp đồng bộ khi đăng ký và hủy', 'FAIL', format('Sĩ số=%s/%s', v_siso_1, v_siso_2));
    END IF;

    -- =========================================================================
    -- TEST 6 (Phong - QT04 & QT09): Đặt lịch PT, chống Overbooking & Điều chuyển CN
    -- =========================================================================
    CALL sp_dat_lich_pt('PT_TEST_01', 'NV016', 'GDM_HD_TEST_01_DV12_1', 'HV_TEST_01', CURRENT_DATE + 1, TIME '09:00', TIME '10:00');

    -- Thử đặt trùng giờ cùng PT -> phải bị chặn
    BEGIN
        CALL sp_dat_lich_pt('PT_TEST_ERR', 'NV016', 'GDM_HD_TEST_01_DV12_1', 'HV_TEST_01', CURRENT_DATE + 1, TIME '09:30', TIME '10:30');
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT04 - Phong', 'Chống đặt trùng khung giờ PT (Overbooking)', 'FAIL', 'Không chặn lịch trùng giờ.');
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT04 - Phong', 'Chống đặt trùng khung giờ PT (Overbooking)', 'PASS', SQLERRM);
    END;

    -- Điều chuyển NV016 sang CN02 từ ngày +5 và đặt lịch ngày +6 -> phải tự nhận CN02
    CALL sp_dieu_chuyen_nhan_su('PC_TEST_01', 'NV016', 'CN02', CURRENT_DATE + 5);
    CALL sp_dat_lich_pt('PT_TEST_02', 'NV016', 'GDM_HD_TEST_01_DV12_1', 'HV_TEST_01', CURRENT_DATE + 6, TIME '10:00', TIME '11:00');
    SELECT MaCN INTO v_cn_pt FROM LichHen WHERE MaLichHen = 'PT_TEST_02';

    IF v_cn_pt = 'CN02' THEN
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT09 - Phong', 'Điều chuyển nhân sự & tự gán đúng chi nhánh mới khi đặt PT', 'PASS', 'MaCN tự động nhận CN02.');
    ELSE
        INSERT INTO tmp_test_results (phan_he, ten_test, ket_qua, chi_tiet)
        VALUES ('QT09 - Phong', 'Điều chuyển nhân sự & tự gán đúng chi nhánh mới khi đặt PT', 'FAIL', 'MaCN=' || COALESCE(v_cn_pt, 'NULL'));
    END IF;
END;
$$;

-- Hiển thị bảng tổng hợp kết quả PASS / FAIL
SELECT stt, phan_he, ten_test, ket_qua, chi_tiet
FROM tmp_test_results
ORDER BY stt;