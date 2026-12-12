
-- Các lỗi bắt được sau nghiệm thu đầu tiên. Mỗi khối hoàn tác dữ liệu thử.
DO $$
DECLARE
    g CONSTANT text := 'F. Hồi quy thanh toán';
    v jsonb := '[]';
    member_id varchar;
    item record;
    lot record;
    r text;
    old_balance integer;
    new_balance integer;
    t CONSTANT timestamp := TIMESTAMP '2026-06-30 12:00';
BEGIN
    BEGIN
        SELECT hv.MaHV INTO STRICT member_id
        FROM HoiVien hv WHERE hv.NgayDangKy <= t::date ORDER BY hv.MaHV LIMIT 1;
        SELECT l.MaSP, l.MaLo, k.MaCN, k.SoLuongTon INTO STRICT lot
        FROM TonKhoTheoLo k JOIN LoHang l USING (MaLo) JOIN PhieuNhap p USING (MaPhieu)
        WHERE k.SoLuongTon >= 2 AND p.NgayNhap <= t::date
          AND (l.HanSuDung IS NULL OR l.HanSuDung >= t::date)
        ORDER BY k.MaCN, l.MaLo LIMIT 1;
        SELECT MaDV INTO STRICT item FROM ThoiHanDichVu ORDER BY MaDV LIMIT 1;

        INSERT INTO HoaDon (MaHD, MaHV, MaCN, NgayLap, TongHoaDonGoc, TongHoaDonKhuyenMai)
        VALUES ('T315-LOT', member_id, lot.MaCN, t, 400000, 400000),
               ('T315-TOTAL', member_id, lot.MaCN, t, 100000, 100000);
        INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia, MaLo)
        VALUES ('T315-LOT', lot.MaSP, 2, 200000, NULL),
               ('T315-TOTAL', lot.MaSP, 2, 200000, lot.MaLo);
        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-LOT',400000,'Tiền mặt',NULL,%L)$q$, t));
        v := v || pg_temp.kq(g,'Sản phẩm thiếu lô','23514 (R5), chưa có thanh toán',r,
                             r LIKE 'LỖI 23514%R5%' AND NOT EXISTS (SELECT FROM ThanhToan WHERE MaHD='T315-LOT'));

        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-TOTAL',100000,'Tiền mặt',NULL,%L)$q$, t));
        v := v || pg_temp.kq(g,'Tổng lưu cũ nhỏ hơn tổng dòng hàng','23514 (R3), chưa có thanh toán',r,
                             r LIKE 'LỖI 23514%R3%' AND NOT EXISTS (SELECT FROM ThanhToan WHERE MaHD='T315-TOTAL'));

        SELECT TongDiem INTO old_balance FROM HoiVien WHERE MaHV = member_id;
        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-TOTAL',400000,'Tiền mặt',NULL,%L)$q$, t));
        SELECT TongDiem INTO new_balance FROM HoiVien WHERE MaHV = member_id;
        v := v || pg_temp.kq(g,'Thu đúng theo tổng tính lại','400.000 đồng, trừ 2 tồn, cộng 4 điểm',r,
            r = 'THANH_CONG' AND new_balance = old_balance + 4
            AND (SELECT TongHoaDonGoc=400000 AND TongHoaDonKhuyenMai=400000 FROM HoaDon WHERE MaHD='T315-TOTAL')
            AND (SELECT SoLuongTon FROM TonKhoTheoLo WHERE MaCN=lot.MaCN AND MaLo=lot.MaLo) = lot.SoLuongTon - 2);

        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-TOTAL',500000,'Thẻ','REF-KHAC',%L)$q$, t));
        v := v || pg_temp.kq(g,'Gửi lại với giao dịch khác','23514 (R3), số điểm và tồn giữ nguyên',r,
            r LIKE 'LỖI 23514%gửi lại%'
            AND (SELECT TongDiem FROM HoiVien WHERE MaHV=member_id) = new_balance
            AND (SELECT SoLuongTon FROM TonKhoTheoLo WHERE MaCN=lot.MaCN AND MaLo=lot.MaLo) = lot.SoLuongTon - 2);

        INSERT INTO KhuyenMai (MaKM, TenKM, PhanTramGiam, NgayBatDau, NgayKetThuc, TrangThai)
        VALUES ('KM-T315-HET', 'Kiểm thử hết hạn', 0.10, t::date - 2, t::date - 1, 'DangChay');
        INSERT INTO HoaDon (MaHD, MaHV, MaCN, NgayLap, TongHoaDonGoc, TongHoaDonKhuyenMai, MaKM)
        VALUES ('T315-PROMO', member_id, lot.MaCN, t, 100000, 90000, 'KM-T315-HET');
        INSERT INTO ChiTietHoaDon (MaHD, MaSPDV, SoLuong, DonGia)
        VALUES ('T315-PROMO', item.MaDV, 1, 100000);
        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-PROMO',90000,'Tiền mặt',NULL,%L)$q$, t));
        v := v || pg_temp.kq(g,'Khuyến mãi quá hạn còn trạng thái đang chạy','23514, lượt dùng giữ 0',r,
            r LIKE 'LỖI 23514%Khuyến mãi%'
            AND (SELECT SoLuongDaDung FROM KhuyenMai WHERE MaKM='KM-T315-HET') = 0
            AND NOT EXISTS (SELECT FROM ThanhToan WHERE MaHD='T315-PROMO'));

        UPDATE KhuyenMai SET NgayKetThuc=t::date, GiamToiDa=5000 WHERE MaKM='KM-T315-HET';
        r := pg_temp.chay(format(
            $q$SELECT o_ketqua FROM fn_thanh_toan('T315-PROMO',95000,'Tiền mặt',NULL,%L)$q$, t));
        v := v || pg_temp.kq(g,'Khuyến mãi hợp lệ, có trần giảm','Thu 95.000 đồng, dùng 1 lượt',r,
            r='THANH_CONG'
            AND (SELECT SoLuongDaDung FROM KhuyenMai WHERE MaKM='KM-T315-HET') = 1
            AND (SELECT TongHoaDonKhuyenMai FROM HoaDon WHERE MaHD='T315-PROMO') = 95000);

        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g, 'Lỗi ngoài dự kiến', '-', SQLERRM, FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

DO $$
DECLARE
    g CONSTANT text := 'F. Hồi quy check-in PT';
    v jsonb := '[]';
    a record;
    first_use record;
    replay record;
    r text;
BEGIN
    BEGIN
        SELECT lh.MaHV, lh.MaGoiDaMua, lh.MaLichHen, lh.MaCN, lh.NgayTap, lh.BatDau INTO STRICT a
        FROM LichHen lh JOIN GoiDaMua gdm USING (MaGoiDaMua)
        WHERE lh.TrangThai='Đã đặt' AND gdm.TrangThai='Đang dùng'
          AND gdm.SoBuoiConLai > 0
          AND NOT EXISTS (SELECT FROM ChiTietSuDungDichVu sd WHERE sd.MaLichHenPT=lh.MaLichHen)
        ORDER BY lh.MaLichHen LIMIT 1;
        UPDATE GoiDaMua SET SoBuoiConLai=1 WHERE MaGoiDaMua=a.MaGoiDaMua;
        SELECT * INTO STRICT first_use FROM fn_checkin(
            a.MaHV,a.MaCN,a.MaGoiDaMua,NULL,'T315 QR',a.MaLichHen,NULL,a.NgayTap+a.BatDau);
        SELECT * INTO STRICT replay FROM fn_checkin(
            a.MaHV,a.MaCN,a.MaGoiDaMua,NULL,'T315 QR',a.MaLichHen,NULL,a.NgayTap+a.BatDau+interval '1 second');
        v := v || pg_temp.kq(g,'Quét lại lượt cuối của cùng lịch PT','Cùng mã sử dụng, chỉ 1 dòng và còn 0 buổi',
            concat(first_use.o_masudung,' / ',replay.o_masudung),
            first_use.o_macheckin = replay.o_macheckin AND first_use.o_masudung = replay.o_masudung
            AND replay.o_sobuoiconlai = 0 AND replay.o_trangthaigoi = 'Đã dùng hết'
            AND (SELECT count(*) FROM ChiTietSuDungDichVu WHERE MaLichHenPT=a.MaLichHen)=1);
        r := pg_temp.chay(format($q$INSERT INTO ChiTietSuDungDichVu
            (MaSuDung,MaCheckIn,MaGoiDaMua,MaLichHenPT,ThoiGianVao)
            VALUES ('T315-USE',%L,%L,%L,%L)$q$,
            first_use.o_macheckin,a.MaGoiDaMua,a.MaLichHen,a.NgayTap+a.BatDau));
        v := v || pg_temp.kq(g,'Ghi trực tiếp lượt PT lần hai','23505 từ chỉ mục unique',r,
            r LIKE 'LỖI 23505%uq_ctsd_malichhenpt_nn%');
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g,'Lỗi ngoài dự kiến','-',SQLERRM,FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

DO $$
DECLARE
    g CONSTANT text := 'F. Hồi quy phân công và hoa hồng';
    v jsonb := '[]';
    a record;
    new_branch varchar;
    before_total numeric;
    after_total numeric;
    r text;
    d CONSTANT date := DATE '2026-06-10';
BEGIN
    BEGIN
        SELECT p.MaNV,p.MaCN,p.MaPhanCong INTO STRICT a
        FROM PhanCong p JOIN NhanVien nv USING (MaNV)
        WHERE nv.MaVaiTro='GYM' AND nv.TrangThai='Đang làm' AND p.NgayKetThuc IS NULL AND p.NgayBatDau<d
          AND EXISTS (SELECT FROM LichHen l WHERE l.MaPT=p.MaNV AND l.NgayTap>=d
                      AND l.TrangThai='Đã hoàn thành' AND l.MaCN=p.MaCN)
        ORDER BY p.MaNV LIMIT 1;
        UPDATE LichHen SET TrangThai='Đã hủy' WHERE MaPT=a.MaNV AND NgayTap>=d AND TrangThai='Đã đặt';
        SELECT MaCN INTO STRICT new_branch FROM ChiNhanh WHERE MaCN<>a.MaCN ORDER BY MaCN LIMIT 1;
        r := pg_temp.chay(format('SELECT fn_dieu_chuyen_nhan_su(%L,%L,%L)',a.MaNV,new_branch,d));
        v := v || pg_temp.kq(g,'Điều chuyển hồi tố sau khi đã hoàn thành buổi PT',
            '23514 và giữ phân công cũ',r,
            r LIKE 'LỖI 23514%đã hoàn thành%'
            AND (SELECT NgayKetThuc IS NULL FROM PhanCong WHERE MaPhanCong=a.MaPhanCong)
            AND (SELECT MaCN FROM NhanVien WHERE MaNV=a.MaNV)=a.MaCN);
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g,'Lỗi ngoài dự kiến (phân công)','-',SQLERRM,FALSE);
    END;
    BEGIN
        SELECT b.MaHLV,b.MaCN,b.TongHoaHong INTO STRICT a
        FROM BangHoaHong b JOIN NhanVien nv ON nv.MaNV=b.MaHLV
        WHERE b.Thang=6 AND b.Nam=2026 AND b.SoBuoiHoanThanh>0 AND nv.MucHoaHongBuoi IS NOT NULL
        ORDER BY b.MaHLV,b.MaCN LIMIT 1;
        before_total:=a.TongHoaHong;
        UPDATE NhanVien SET MucHoaHongBuoi=MucHoaHongBuoi+1000 WHERE MaNV=a.MaHLV;
        SELECT o_tonghoahong INTO STRICT after_total FROM fn_chot_hoa_hong(6,2026)
        WHERE o_mahlv=a.MaHLV AND o_macn=a.MaCN;
        v := v || pg_temp.kq(g,'Đổi mức hiện tại sau khi đã chốt kỳ 06/2026',
            'Giữ cả số trả về và số đã chốt',concat(before_total,' / ',after_total),
            before_total=after_total AND (SELECT TongHoaHong FROM BangHoaHong
                WHERE MaHLV=a.MaHLV AND MaCN=a.MaCN AND Thang=6 AND Nam=2026)=before_total);
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g,'Lỗi ngoài dự kiến (hoa hồng)','-',SQLERRM,FALSE);
    END;
    BEGIN
        SELECT lh.MaPT, lh.MaHV, lh.MaGoiDaMua, pc.MaCN, nv.MucHoaHongBuoi INTO STRICT a
        FROM LichHen lh
        JOIN NhanVien nv ON nv.MaNV=lh.MaPT
        JOIN PhanCong pc ON pc.MaNV=lh.MaPT
          AND daterange(pc.NgayBatDau,pc.NgayKetThuc,'[]') @> DATE '2026-07-10'
        WHERE nv.MucHoaHongBuoi IS NOT NULL ORDER BY lh.MaLichHen LIMIT 1;
        INSERT INTO LichHen (MaLichHen, MaPT, MaGoiDaMua, MaHV, MaCN, NgayTap, BatDau, KetThuc, TrangThai)
        VALUES ('T315-HH',a.MaPT,a.MaGoiDaMua,a.MaHV,a.MaCN,DATE '2026-07-10',
                TIME '08:00',TIME '09:00','Đã hoàn thành');
        SELECT o_tonghoahong INTO STRICT after_total FROM fn_chot_hoa_hong(7,2026)
        WHERE o_mahlv=a.MaPT AND o_macn=a.MaCN;
        v := v || pg_temp.kq(g,'Chốt lần đầu một kỳ mới','Lưu một buổi theo mức hiện tại',
            after_total::text, after_total=a.MucHoaHongBuoi
            AND (SELECT SoBuoiHoanThanh=1 AND TongHoaHong=after_total FROM BangHoaHong
                WHERE MaHLV=a.MaPT AND MaCN=a.MaCN AND Thang=7 AND Nam=2026));
        RAISE EXCEPTION USING ERRCODE = 'T3RBK';
    EXCEPTION
        WHEN SQLSTATE 'T3RBK' THEN NULL;
        WHEN OTHERS THEN v := v || pg_temp.kq(g,'Lỗi ngoài dự kiến (kỳ mới)','-',SQLERRM,FALSE);
    END;
    PERFORM pg_temp.luu(v);
END $$;

