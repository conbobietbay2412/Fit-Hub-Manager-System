-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.1)
-- File: 10_t3_constraints_audit_and_gist.sql
-- Mô tả: Bật btree_gist -> Audit dữ liệu hiện có -> Bật ràng buộc đa dòng/đa bảng:
--   R1: 2 EXCLUDE USING GIST trên LichHen (chống Overbooking theo PT và theo HV)
--   R2: EXCLUDE USING GIST trên PhanCong (mỗi NV chỉ 1 đợt phân công hiệu lực/ngày)
--   R6: UNIQUE partial DanhGiaHLV(MaLichHen) + Trigger kiểm tra đánh giá PT hợp lệ
--   Lượt PT: UNIQUE partial ChiTietSuDungDichVu(MaLichHenPT) chống ghi trùng.
-- Chạy lại nhiều lần được (idempotent). KHÔNG sửa/xóa dữ liệu T1.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- BƯỚC 1. Extension btree_gist: cho phép dùng toán tử '=' của VARCHAR cùng toán
-- tử giao khoảng '&&' của tsrange/daterange trong CÙNG một chỉ mục GiST.
-- -----------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- -----------------------------------------------------------------------------
-- BƯỚC 2. AUDIT dữ liệu hiện có (phải = 0 trước khi bật ràng buộc).
-- Kiểm tra 13 trong sql/07 chỉ so trùng GIỜ BẮT ĐẦU; ở đây kiểm tra GIAO NHAU THẬT.
-- -----------------------------------------------------------------------------
SELECT audit, so_dong_vi_pham
FROM (VALUES
  ('A1. LichHen cùng MaPT giao nhau thực sự (Đã đặt/Đã hoàn thành)',
   (SELECT COUNT(*) FROM LichHen a JOIN LichHen b
      ON a.MaPT = b.MaPT AND a.MaLichHen < b.MaLichHen AND a.NgayTap = b.NgayTap
     WHERE a.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
       AND b.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
       AND a.BatDau < b.KetThuc AND b.BatDau < a.KetThuc)),
  ('A2. LichHen cùng MaHV giao nhau thực sự (Đã đặt/Đã hoàn thành)',
   (SELECT COUNT(*) FROM LichHen a JOIN LichHen b
      ON a.MaHV = b.MaHV AND a.MaLichHen < b.MaLichHen AND a.NgayTap = b.NgayTap
     WHERE a.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
       AND b.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
       AND a.BatDau < b.KetThuc AND b.BatDau < a.KetThuc)),
  ('A3. PhanCong cùng MaNV chồng ngày (daterange [] , NULL = vô cực)',
   (SELECT COUNT(*) FROM PhanCong a JOIN PhanCong b
      ON a.MaNV = b.MaNV AND a.MaPhanCong < b.MaPhanCong
     WHERE daterange(a.NgayBatDau, a.NgayKetThuc, '[]')
        && daterange(b.NgayBatDau, b.NgayKetThuc, '[]'))),
  ('A4. DanhGiaHLV trùng MaLichHen',
   (SELECT COUNT(*) FROM (SELECT MaLichHen FROM DanhGiaHLV
                          WHERE MaLichHen IS NOT NULL
                          GROUP BY MaLichHen HAVING COUNT(*) > 1) x)),
  ('A5. DanhGiaHLV lệch MaHV/MaHLV hoặc lịch chưa hoàn thành',
   (SELECT COUNT(*) FROM DanhGiaHLV d JOIN LichHen l ON l.MaLichHen = d.MaLichHen
     WHERE d.MaHV <> l.MaHV OR d.MaHLV <> l.MaPT OR l.TrangThai <> 'Đã hoàn thành'))
) AS t(audit, so_dong_vi_pham);

-- Chốt chặn: nếu còn vi phạm thì DỪNG, không bật ràng buộc.
DO $$
DECLARE v_loi BIGINT;
BEGIN
    SELECT
      (SELECT COUNT(*) FROM LichHen a JOIN LichHen b
         ON a.MaPT = b.MaPT AND a.MaLichHen < b.MaLichHen AND a.NgayTap = b.NgayTap
        WHERE a.TrangThai IN ('Đã đặt', 'Đã hoàn thành') AND b.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
          AND a.BatDau < b.KetThuc AND b.BatDau < a.KetThuc)
    + (SELECT COUNT(*) FROM LichHen a JOIN LichHen b
         ON a.MaHV = b.MaHV AND a.MaLichHen < b.MaLichHen AND a.NgayTap = b.NgayTap
        WHERE a.TrangThai IN ('Đã đặt', 'Đã hoàn thành') AND b.TrangThai IN ('Đã đặt', 'Đã hoàn thành')
          AND a.BatDau < b.KetThuc AND b.BatDau < a.KetThuc)
    + (SELECT COUNT(*) FROM PhanCong a JOIN PhanCong b
         ON a.MaNV = b.MaNV AND a.MaPhanCong < b.MaPhanCong
        WHERE daterange(a.NgayBatDau, a.NgayKetThuc, '[]') && daterange(b.NgayBatDau, b.NgayKetThuc, '[]'))
    + (SELECT COUNT(*) FROM (SELECT MaLichHen FROM DanhGiaHLV WHERE MaLichHen IS NOT NULL
                             GROUP BY MaLichHen HAVING COUNT(*) > 1) x)
    + (SELECT COUNT(*) FROM DanhGiaHLV d JOIN LichHen l ON l.MaLichHen = d.MaLichHen
        WHERE d.MaHV <> l.MaHV OR d.MaHLV <> l.MaPT OR l.TrangThai <> 'Đã hoàn thành')
    INTO v_loi;

    IF v_loi > 0 THEN
        RAISE EXCEPTION 'AUDIT THẤT BẠI: còn % dòng vi phạm. Xử lý dữ liệu trước khi bật ràng buộc.', v_loi;
    END IF;
    RAISE NOTICE 'AUDIT OK: 0 dòng vi phạm -> tiếp tục bật ràng buộc.';
END $$;

-- -----------------------------------------------------------------------------
-- BƯỚC 3. R1 - Chống trùng lịch PT (Vấn đề 2 - Overbooking).
-- Khoảng nửa mở [) : ca [18:00,19:00) và [19:00,20:00) KHÔNG bị coi là trùng.
-- Chỉ áp cho lịch còn hiệu lực ('Đã đặt', 'Đã hoàn thành'); lịch hủy không chiếm chỗ.
-- Ràng buộc được kiểm tra ngay khi INSERT/UPDATE nên 2 giao tác đồng thời cùng đặt
-- 1 PT cùng giờ: giao tác thứ 2 sẽ CHỜ giao tác 1, rồi bị từ chối (exclusion_violation).
-- -----------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ex_lichhen_pt_khonggiao') THEN
        ALTER TABLE LichHen
            ADD CONSTRAINT ex_lichhen_pt_khonggiao
            EXCLUDE USING GIST (
                MaPT WITH =,
                tsrange(NgayTap + BatDau, NgayTap + KetThuc, '[)') WITH &&
            ) WHERE (TrangThai IN ('Đã đặt', 'Đã hoàn thành'));
        RAISE NOTICE 'Đã tạo ex_lichhen_pt_khonggiao';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ex_lichhen_hv_khonggiao') THEN
        ALTER TABLE LichHen
            ADD CONSTRAINT ex_lichhen_hv_khonggiao
            EXCLUDE USING GIST (
                MaHV WITH =,
                tsrange(NgayTap + BatDau, NgayTap + KetThuc, '[)') WITH &&
            ) WHERE (TrangThai IN ('Đã đặt', 'Đã hoàn thành'));
        RAISE NOTICE 'Đã tạo ex_lichhen_hv_khonggiao';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- BƯỚC 4. R2 - Mỗi nhân viên chỉ có 1 đợt phân công hiệu lực tại mọi ngày (Vấn đề 5).
-- daterange(..., '[]') tính cả ngày kết thúc; NgayKetThuc NULL = mở đến vô cực.
-- -----------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ex_phancong_khongchong') THEN
        ALTER TABLE PhanCong
            ADD CONSTRAINT ex_phancong_khongchong
            EXCLUDE USING GIST (
                MaNV WITH =,
                daterange(NgayBatDau, NgayKetThuc, '[]') WITH &&
            );
        RAISE NOTICE 'Đã tạo ex_phancong_khongchong';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- BƯỚC 5. R6 - Đánh giá PT hợp lệ.
-- (a) Mỗi lịch hẹn PT có tối đa 1 đánh giá (đồng thời là index dò đánh giá cho KB8).
-- -----------------------------------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS uq_danhgia_malichhen_nn
    ON DanhGiaHLV (MaLichHen)
    WHERE MaLichHen IS NOT NULL;

-- (b) Trigger: đánh giá PT phải đúng hội viên của lịch, đúng HLV và lịch đã hoàn thành.
CREATE OR REPLACE FUNCTION trg_fn_danhgia_pt_hople()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_lh LichHen%ROWTYPE;
BEGIN
    IF NEW.MaLichHen IS NULL THEN
        RETURN NEW;                       -- đánh giá lớp: giữ khóa hiện hành
    END IF;

    SELECT * INTO v_lh FROM LichHen WHERE MaLichHen = NEW.MaLichHen;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'R6: Lịch hẹn % không tồn tại', NEW.MaLichHen
            USING ERRCODE = 'foreign_key_violation';
    END IF;
    IF NEW.MaHV <> v_lh.MaHV THEN
        RAISE EXCEPTION 'R6: Hội viên % không phải chủ lịch hẹn % (chủ lịch: %)',
            NEW.MaHV, NEW.MaLichHen, v_lh.MaHV USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.MaHLV <> v_lh.MaPT THEN
        RAISE EXCEPTION 'R6: HLV % không phụ trách lịch hẹn % (PT: %)',
            NEW.MaHLV, NEW.MaLichHen, v_lh.MaPT USING ERRCODE = 'check_violation';
    END IF;
    IF v_lh.TrangThai <> 'Đã hoàn thành' THEN
        RAISE EXCEPTION 'R6: Lịch hẹn % chưa hoàn thành (trạng thái: %), chưa được đánh giá',
            NEW.MaLichHen, v_lh.TrangThai USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_danhgia_pt_hople ON DanhGiaHLV;
CREATE TRIGGER trg_danhgia_pt_hople
    BEFORE INSERT OR UPDATE OF MaHV, MaHLV, MaLichHen ON DanhGiaHLV
    FOR EACH ROW EXECUTE FUNCTION trg_fn_danhgia_pt_hople();

-- Một lịch PT chỉ có một lượt sử dụng. Bản ghi Gym/lớp có mã PT NULL giữ nguyên.
CREATE UNIQUE INDEX IF NOT EXISTS uq_ctsd_malichhenpt_nn
    ON ChiTietSuDungDichVu (MaLichHenPT)
    WHERE MaLichHenPT IS NOT NULL;

ANALYZE LichHen;
ANALYZE PhanCong;
ANALYZE DanhGiaHLV;

-- Báo cáo kiểm tra: các ràng buộc, chỉ mục và trigger đã bật.
SELECT conrelid::regclass AS bang, conname AS rang_buoc, pg_get_constraintdef(oid) AS dinh_nghia
FROM pg_constraint
WHERE conname IN ('ex_lichhen_pt_khonggiao', 'ex_lichhen_hv_khonggiao', 'ex_phancong_khongchong')
UNION ALL
SELECT format('%I.%I', schemaname, tablename)::regclass, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname IN ('uq_danhgia_malichhen_nn', 'uq_ctsd_malichhenpt_nn')
UNION ALL
SELECT tgrelid::regclass, tgname, 'TRIGGER ' || pg_get_triggerdef(oid)
FROM pg_trigger
WHERE tgname = 'trg_danhgia_pt_hople'
ORDER BY bang, rang_buoc;
