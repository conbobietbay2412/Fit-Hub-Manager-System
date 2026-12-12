-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.2)
-- File: 13_t3_materialized_views.sql
-- Mô tả: 4 Materialized View (bảng tổng hợp) cho báo cáo OLAP nặng KB5..KB8
--        (Vấn đề 3: báo cáo lấp đầy/doanh thu chậm; Vấn đề 5: hoa hồng PT).
--   Mỗi MV lưu ở mức HẠT MỊN (ngày / ngày-CN / ngày-CN-SPDV / tháng-CN-PT) để
--   cộng dồn ra mọi kỳ báo cáo (tháng/quý/năm) mà vẫn khớp kết quả SQL gốc T1.
--   Mỗi MV có UNIQUE INDEX trên toàn bộ khóa nhóm -> REFRESH ... CONCURRENTLY
--   (làm mới không khóa người đang đọc báo cáo).
-- Idempotent: CREATE ... IF NOT EXISTS. Chạy SAU 11 (CheckIn phân vùng) và 10 (R6).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- MV1 (KB5): Lượt check-in theo NGÀY - GIỜ - CHI NHÁNH. Làm mới: 15 phút / sau batch.
-- -----------------------------------------------------------------------------
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_kb5_checkin_gio_cn AS
SELECT ci.ThoiGianVao::DATE                     AS Ngay,
       EXTRACT(HOUR FROM ci.ThoiGianVao)::INT   AS KhungGio,
       ci.MaCN,
       COUNT(*)::BIGINT                         AS SoLuot
FROM CheckIn ci
GROUP BY ci.ThoiGianVao::DATE, EXTRACT(HOUR FROM ci.ThoiGianVao)::INT, ci.MaCN
WITH DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_kb5 ON mv_kb5_checkin_gio_cn (Ngay, KhungGio, MaCN);

-- -----------------------------------------------------------------------------
-- MV2 (KB6): Doanh thu theo NGÀY THANH TOÁN - CHI NHÁNH. Làm mới: mỗi giờ / sau chốt kỳ.
-- ThanhToan.MaHD UNIQUE -> mỗi hóa đơn có 0..1 thanh toán -> cộng qua ngày không trùng.
-- -----------------------------------------------------------------------------
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_kb6_doanhthu_ngay_cn AS
SELECT tt.ThoiGian::DATE                                  AS Ngay,
       hd.MaCN,
       COUNT(hd.MaHD)::BIGINT                             AS SoHoaDon,
       SUM(hd.TongHoaDonGoc)                              AS TongGoc,
       SUM(hd.TongHoaDonGoc - hd.TongHoaDonKhuyenMai)     AS TongGiamGia,
       SUM(tt.SoTien)                                     AS DoanhThuThucThu
FROM HoaDon hd
JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
WHERE tt.TrangThai = 'Thành Công'
GROUP BY tt.ThoiGian::DATE, hd.MaCN
WITH DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_kb6 ON mv_kb6_doanhthu_ngay_cn (Ngay, MaCN);

-- -----------------------------------------------------------------------------
-- MV3 (KB7): Bán hàng theo NGÀY - CHI NHÁNH - SPDV. Làm mới: mỗi giờ / sau chốt kỳ.
-- CTHD PK(MaHD, MaSPDV) + mỗi MaHD có 1 ngày, 1 CN -> SUM(SoHoaDon) qua ngày/CN
-- = COUNT(DISTINCT MaHD) của SQL gốc.
-- -----------------------------------------------------------------------------
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_kb7_banhang_ngay_cn_spdv AS
SELECT tt.ThoiGian::DATE                AS Ngay,
       hd.MaCN,
       ct.MaSPDV,
       SUM(ct.SoLuong)::BIGINT          AS TongSoLuong,
       SUM(ct.SoLuong * ct.DonGia)      AS TongDoanhThuGoc,
       COUNT(DISTINCT hd.MaHD)::BIGINT  AS SoHoaDon
FROM ChiTietHoaDon ct
JOIN HoaDon hd    ON hd.MaHD = ct.MaHD
JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
WHERE tt.TrangThai = 'Thành Công'
GROUP BY tt.ThoiGian::DATE, hd.MaCN, ct.MaSPDV
WITH DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_kb7 ON mv_kb7_banhang_ngay_cn_spdv (Ngay, MaCN, MaSPDV);

-- -----------------------------------------------------------------------------
-- MV4 (KB8): Buổi PT hoàn thành + đánh giá theo THÁNG - CHI NHÁNH (theo PhanCong tại
-- ngày tập) - PT. Làm mới: hằng đêm và trước kỳ đối soát.
-- R2 (1 đợt phân công/ngày) + R6 (<=1 đánh giá/lịch) đảm bảo không nhân bản dòng.
-- -----------------------------------------------------------------------------
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_kb8_hoahong_thang_cn_pt AS
SELECT DATE_TRUNC('month', lh.NgayTap)::DATE     AS Thang,
       pc.MaCN,
       lh.MaPT,
       COUNT(lh.MaLichHen)::BIGINT                AS SoBuoiHoanThanh,
       COALESCE(SUM(dg.DiemDanhGia), 0)::BIGINT   AS TongDiemDanhGia,
       COUNT(dg.MaDanhGia)::BIGINT                AS SoLuotDanhGia
FROM LichHen lh
JOIN PhanCong pc ON pc.MaNV = lh.MaPT
                AND pc.MaCN = lh.MaCN
                AND lh.NgayTap >= pc.NgayBatDau
                AND (pc.NgayKetThuc IS NULL OR lh.NgayTap <= pc.NgayKetThuc)
LEFT JOIN DanhGiaHLV dg ON dg.MaLichHen = lh.MaLichHen
WHERE lh.TrangThai = 'Đã hoàn thành'
GROUP BY DATE_TRUNC('month', lh.NgayTap)::DATE, pc.MaCN, lh.MaPT
WITH DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_kb8 ON mv_kb8_hoahong_thang_cn_pt (Thang, MaCN, MaPT);

ANALYZE mv_kb5_checkin_gio_cn;
ANALYZE mv_kb6_doanhthu_ngay_cn;
ANALYZE mv_kb7_banhang_ngay_cn_spdv;
ANALYZE mv_kb8_hoahong_thang_cn_pt;

-- -----------------------------------------------------------------------------
-- Thủ tục làm mới (CONCURRENTLY: người đọc báo cáo không bị chặn trong lúc làm mới).
-- Gọi: SELECT fn_refresh_mv_bao_cao();          -- cả 4 MV
--      SELECT fn_refresh_mv_bao_cao('kb5');     -- riêng 1 MV (kb5|kb6|kb7|kb8)
-- Lịch đề xuất (T2): KB5 mỗi 15 phút; KB6, KB7 mỗi giờ; KB8 hằng đêm. Image postgres:16
-- không có pg_cron -> đặt lịch bằng Task Scheduler/cron của máy chủ gọi:
--   docker exec fitlife-pg psql -U postgres -d fitlife_hub -c "SELECT fn_refresh_mv_bao_cao('kb5')"
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_refresh_mv_bao_cao(p_mv TEXT DEFAULT NULL)
RETURNS TABLE (o_mv TEXT, o_so_dong BIGINT, o_thoi_gian_ms NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
    v_ten TEXT;
    v_bd  TIMESTAMPTZ;
BEGIN
    PERFORM fn_kiem_tra_quyen(ARRAY['QLCN'], NULL);
    FOR v_ten IN
        SELECT unnest(ARRAY['mv_kb5_checkin_gio_cn', 'mv_kb6_doanhthu_ngay_cn',
                            'mv_kb7_banhang_ngay_cn_spdv', 'mv_kb8_hoahong_thang_cn_pt'])
    LOOP
        CONTINUE WHEN p_mv IS NOT NULL AND v_ten NOT LIKE 'mv_' || lower(p_mv) || '\_%';
        v_bd := clock_timestamp();
        EXECUTE format('REFRESH MATERIALIZED VIEW CONCURRENTLY %I', v_ten);
        o_mv := v_ten;
        EXECUTE format('SELECT COUNT(*) FROM %I', v_ten) INTO o_so_dong;
        o_thoi_gian_ms := ROUND(EXTRACT(EPOCH FROM clock_timestamp() - v_bd) * 1000, 1);
        RETURN NEXT;
    END LOOP;
END $$;

REVOKE EXECUTE ON FUNCTION fn_refresh_mv_bao_cao(TEXT) FROM PUBLIC;

-- Kiểm tra: số dòng & kích thước 4 MV (chụp ảnh)
SELECT c.relname AS materialized_view,
       c.reltuples::BIGINT AS so_dong_uoc_tinh,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS kich_thuoc
FROM pg_class c
WHERE c.relkind = 'm' AND c.relname LIKE 'mv\_kb%'
ORDER BY c.relname;

-- Workload T4 chạy được từ queries_t4.sql trong cùng thư mục.
