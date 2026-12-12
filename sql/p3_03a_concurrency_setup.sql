CALL sp_dang_ky_hoi_vien('HV_CONC_01', 'Hội viên Đồng Thời 1', 'c1@fitlife.vn', '0911000111', '079206001111', 'Nam');
CALL sp_dang_ky_hoi_vien('HV_CONC_02', 'Hội viên Đồng Thời 2', 'c2@fitlife.vn', '0911000222', '079206002222', 'Nữ');

INSERT INTO HoaDon (MaHD, MaHV, MaCN, MaNV, NgayLap, TongHoaDonGoc, TongHoaDonKhuyenMai, TrangThai)
VALUES ('HD_CONC_01', 'HV_CONC_01', 'CN01', 'NV244', CURRENT_TIMESTAMP, 1900000, 1900000, 'Chờ thanh toán'),
       ('HD_CONC_02', 'HV_CONC_02', 'CN01', 'NV244', CURRENT_TIMESTAMP, 1900000, 1900000, 'Chờ thanh toán');

INSERT INTO ChiTietHoaDon VALUES ('HD_CONC_01', 'DV12', 1, 1900000, NULL), ('HD_CONC_02', 'DV12', 1, 1900000, NULL);
CALL sp_xac_nhan_thanh_toan('TT_CONC_01', 'HD_CONC_01', 1900000, 'Tiền mặt', NULL);
CALL sp_xac_nhan_thanh_toan('TT_CONC_02', 'HD_CONC_02', 1900000, 'Tiền mặt', NULL);
CALL sp_kich_hoat_goi('GDM_HD_CONC_01_DV12_1', 'HV_CONC_01', CURRENT_DATE);
CALL sp_kich_hoat_goi('GDM_HD_CONC_02_DV12_1', 'HV_CONC_02', CURRENT_DATE);
COMMIT;