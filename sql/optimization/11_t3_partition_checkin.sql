-- =============================================================================
-- FITLIFE HUB - TASK T3 (MỐC T3.2)
-- File: 11_t3_partition_checkin.sql
-- Mô tả: Phân vùng RANGE bảng CheckIn theo ThoiGianVao (theo tháng) để kích hoạt
--        Partition Pruning cho KB2, KB5 (Vấn đề 1 & 3: bùng nổ log check-in).
--   B1. Bảng định danh toàn chuỗi CheckInKey (giữ MaCheckIn duy nhất trên mọi partition)
--   B2. Bảng phân vùng CheckIn_part: PK (MaCheckIn, ThoiGianVao) + FK ghép -> CheckInKey
--   B3. 18 partition tháng 2025_01..2026_06 + 1 partition dự phòng 2026_07
--   B4. Chép 500.000 dòng; thêm CTSD.ThoiGianVao, backfill, NOT NULL, FK ghép mới
--   B5. Hoán đổi tên trong 1 giao tác có LOCK; tái tạo index; ANALYZE
-- Vì sao cần CheckInKey? PostgreSQL 16 bắt buộc PK/UNIQUE của bảng phân vùng phải
-- chứa khóa phân vùng (ThoiGianVao) -> PK chỉ còn đảm bảo duy nhất CẶP
-- (MaCheckIn, ThoiGianVao). CheckInKey(MaCheckIn PK) giữ lại tính duy nhất của MaCheckIn.
-- Idempotent: nếu CheckIn đã là bảng phân vùng thì bỏ qua phần chuyển đổi.
-- Toàn bộ chuyển đổi nằm trong 1 khối DO = 1 giao tác: lỗi ở bất kỳ bước nào ->
-- ROLLBACK toàn bộ, dữ liệu T1 giữ nguyên.
-- =============================================================================

-- Rà trước dữ liệu ngoài khoảng [2025-01-01, 2026-07-01) (kỳ vọng = 0)
SELECT COUNT(*) AS so_checkin_ngoai_khoang,
       MIN(ThoiGianVao) AS som_nhat,
       MAX(ThoiGianVao) AS muon_nhat
FROM CheckIn
WHERE ThoiGianVao < TIMESTAMP '2025-01-01' OR ThoiGianVao >= TIMESTAMP '2026-07-01';

DO $$
DECLARE
    v_thang     DATE;
    v_ten_fk    TEXT;
    v_so_null   BIGINT;
    v_cu        BIGINT;
    v_moi       BIGINT;
BEGIN
    IF (SELECT c.relkind FROM pg_class c
        WHERE c.oid = to_regclass('public.checkin')) = 'p' THEN
        RAISE NOTICE 'CheckIn đã được phân vùng từ trước -> bỏ qua chuyển đổi.';
        RETURN;
    END IF;

    IF EXISTS (SELECT 1 FROM CheckIn
               WHERE ThoiGianVao < TIMESTAMP '2025-01-01'
                  OR ThoiGianVao >= TIMESTAMP '2026-08-01') THEN
        RAISE EXCEPTION 'Có CheckIn nằm ngoài khoảng partition [2025-01-01, 2026-08-01). Dừng.';
    END IF;

    -- Khóa kiểm soát: chặn mọi ghi/đọc vào CheckIn và CTSD trong lúc chuyển đổi.
    LOCK TABLE CheckIn IN ACCESS EXCLUSIVE MODE;
    LOCK TABLE ChiTietSuDungDichVu IN ACCESS EXCLUSIVE MODE;

    -- ---- B5 (chuẩn bị): đổi tên bảng heap cũ để giải phóng tên CheckIn / checkin_pkey
    ALTER TABLE CheckIn RENAME TO CheckIn_old_backup;
    ALTER TABLE CheckIn_old_backup RENAME CONSTRAINT checkin_pkey TO checkin_old_backup_pkey;
    DROP INDEX IF EXISTS idx_checkin_mahv_tgvao;   -- index T3.1 trên heap, sẽ tái tạo trên bảng phân vùng

    -- ---- B1: Bảng định danh toàn chuỗi
    CREATE TABLE CheckInKey (
        MaCheckIn   VARCHAR(25) PRIMARY KEY,
        ThoiGianVao TIMESTAMP   NOT NULL,
        CONSTRAINT uq_checkinkey_pair UNIQUE (MaCheckIn, ThoiGianVao)
    );
    INSERT INTO CheckInKey (MaCheckIn, ThoiGianVao)
    SELECT MaCheckIn, ThoiGianVao FROM CheckIn_old_backup;

    -- ---- B2: Bảng phân vùng (cấu trúc cột giữ nguyên như CheckIn gốc)
    CREATE TABLE CheckIn_part (
        MaCheckIn       VARCHAR(25)     NOT NULL,
        MaHV            VARCHAR(20)     NOT NULL,
        MaCN            VARCHAR(10)     NOT NULL,
        MaLeTan         VARCHAR(15),
        ThoiGianVao     TIMESTAMP       NOT NULL,
        ThoiGianRa      TIMESTAMP,
        CuaKiemSoat     VARCHAR(50),
        CONSTRAINT checkin_pkey PRIMARY KEY (MaCheckIn, ThoiGianVao),
        CONSTRAINT chk_checkin_nguon CHECK (MaLeTan IS NOT NULL OR CuaKiemSoat IS NOT NULL),
        CONSTRAINT chk_checkin_tg CHECK (ThoiGianRa IS NULL OR ThoiGianRa >= ThoiGianVao)
    ) PARTITION BY RANGE (ThoiGianVao);

    -- ---- B3: 18 partition tháng (01/2025 -> 06/2026) + 1 partition dự phòng 07/2026
    v_thang := DATE '2025-01-01';
    WHILE v_thang <= DATE '2026-07-01' LOOP
        EXECUTE format(
            'CREATE TABLE %I PARTITION OF CheckIn_part FOR VALUES FROM (%L) TO (%L)',
            'checkin_' || to_char(v_thang, 'YYYY_MM'),
            v_thang::TIMESTAMP,
            (v_thang + INTERVAL '1 month')::TIMESTAMP);
        v_thang := (v_thang + INTERVAL '1 month')::DATE;
    END LOOP;

    -- ---- B4a: Chép dữ liệu (tự động phân phối vào đúng partition)
    INSERT INTO CheckIn_part (MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, ThoiGianRa, CuaKiemSoat)
    SELECT MaCheckIn, MaHV, MaCN, MaLeTan, ThoiGianVao, ThoiGianRa, CuaKiemSoat
    FROM CheckIn_old_backup;

    SELECT COUNT(*) INTO v_cu  FROM CheckIn_old_backup;
    SELECT COUNT(*) INTO v_moi FROM CheckIn_part;
    IF v_cu <> v_moi THEN
        RAISE EXCEPTION 'Số dòng lệch sau khi chép: cũ = %, mới = %', v_cu, v_moi;
    END IF;

    -- Khóa ngoại của bảng phân vùng (thêm sau khi nạp để kiểm tra 1 lần, nhanh hơn)
    ALTER TABLE CheckIn_part
        ADD CONSTRAINT fk_checkin_checkinkey
            FOREIGN KEY (MaCheckIn, ThoiGianVao) REFERENCES CheckInKey (MaCheckIn, ThoiGianVao),
        ADD CONSTRAINT fk_checkin_hoivien  FOREIGN KEY (MaHV)    REFERENCES HoiVien (MaHV),
        ADD CONSTRAINT fk_checkin_chinhanh FOREIGN KEY (MaCN)    REFERENCES ChiNhanh (MaCN),
        ADD CONSTRAINT fk_checkin_letan    FOREIGN KEY (MaLeTan) REFERENCES NhanVien (MaNV);

    -- ---- B4b: Mở rộng CTSD với cột ThoiGianVao để tham chiếu FK ghép
    ALTER TABLE ChiTietSuDungDichVu ADD COLUMN IF NOT EXISTS ThoiGianVao TIMESTAMP;

    UPDATE ChiTietSuDungDichVu sd
    SET ThoiGianVao = k.ThoiGianVao
    FROM CheckInKey k
    WHERE k.MaCheckIn = sd.MaCheckIn
      AND sd.ThoiGianVao IS DISTINCT FROM k.ThoiGianVao;

    SELECT COUNT(*) INTO v_so_null FROM ChiTietSuDungDichVu WHERE ThoiGianVao IS NULL;
    IF v_so_null > 0 THEN
        RAISE EXCEPTION 'Còn % dòng CTSD chưa backfill được ThoiGianVao', v_so_null;
    END IF;
    ALTER TABLE ChiTietSuDungDichVu ALTER COLUMN ThoiGianVao SET NOT NULL;

    -- Bỏ FK cũ CTSD.MaCheckIn -> CheckIn(MaCheckIn) (lúc này đang trỏ vào bảng backup)
    FOR v_ten_fk IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'chitietsudungdichvu'::regclass
          AND contype = 'f'
          AND confrelid = 'checkin_old_backup'::regclass
    LOOP
        EXECUTE format('ALTER TABLE ChiTietSuDungDichVu DROP CONSTRAINT %I', v_ten_fk);
    END LOOP;

    -- ---- B5: Hoán đổi tên: CheckIn_part -> CheckIn
    ALTER TABLE CheckIn_part RENAME TO CheckIn;

    -- FK ghép mới CTSD (MaCheckIn, ThoiGianVao) -> CheckIn (MaCheckIn, ThoiGianVao)
    ALTER TABLE ChiTietSuDungDichVu
        ADD CONSTRAINT fk_ctsd_checkin
        FOREIGN KEY (MaCheckIn, ThoiGianVao) REFERENCES CheckIn (MaCheckIn, ThoiGianVao);

    -- Tái tạo index KB2/KB9 trên bảng phân vùng (tự lan xuống 19 partition)
    CREATE INDEX idx_checkin_mahv_tgvao ON CheckIn (MaHV, ThoiGianVao DESC);

    -- Đổi index CTSD(MaCheckIn) thành (MaCheckIn, ThoiGianVao) khớp FK ghép
    DROP INDEX IF EXISTS idx_ctsd_macheckin;
    CREATE INDEX idx_ctsd_macheckin_tgvao ON ChiTietSuDungDichVu (MaCheckIn, ThoiGianVao);

    RAISE NOTICE 'Phân vùng CheckIn hoàn tất: % dòng, 19 partition.', v_moi;
END $$;

-- -----------------------------------------------------------------------------
-- Hàm tiện ích: tạo partition cho 1 tháng nếu chưa có (chạy định kỳ cuối mỗi tháng
-- để "tạo trước kỳ kế tiếp"; thủ tục check-in ở file 12 cũng tự gọi khi cần).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_tao_partition_checkin(p_ngay DATE)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_dau  DATE := date_trunc('month', p_ngay)::DATE;
    v_ten  TEXT := 'checkin_' || to_char(date_trunc('month', p_ngay), 'YYYY_MM');
BEGIN
    IF to_regclass('public.' || v_ten) IS NOT NULL THEN
        RETURN v_ten || ' (đã có)';
    END IF;
    EXECUTE format('CREATE TABLE %I PARTITION OF CheckIn FOR VALUES FROM (%L) TO (%L)',
                   v_ten, v_dau::TIMESTAMP, (v_dau + INTERVAL '1 month')::TIMESTAMP);
    RETURN v_ten || ' (vừa tạo)';
END $$;

-- Thu gọn CTSD sau UPDATE backfill 571.819 dòng (tránh bảng phình gấp đôi do dead tuple,
-- làm sai lệch phép đo T4) và cập nhật thống kê cho planner.
VACUUM (FULL, ANALYZE) ChiTietSuDungDichVu;
VACUUM (ANALYZE) CheckIn;
VACUUM (ANALYZE) CheckInKey;

-- ========================== KIỂM TRA SAU PHÂN VÙNG ==========================
-- 1) Đối chiếu số dòng (kỳ vọng: 500000 | 500000 | 571819 | 0 | 0)
SELECT (SELECT COUNT(*) FROM CheckIn)                                        AS checkin,
       (SELECT COUNT(*) FROM CheckInKey)                                     AS checkinkey,
       (SELECT COUNT(*) FROM ChiTietSuDungDichVu)                            AS ctsd,
       (SELECT COUNT(*) FROM ChiTietSuDungDichVu WHERE ThoiGianVao IS NULL)  AS ctsd_null_tgvao,
       (SELECT COUNT(*) FROM ChiTietSuDungDichVu sd
          LEFT JOIN CheckIn ci ON ci.MaCheckIn = sd.MaCheckIn AND ci.ThoiGianVao = sd.ThoiGianVao
         WHERE ci.MaCheckIn IS NULL)                                         AS ctsd_mo_coi;

-- 2) Số dòng từng partition (19 partition)
SELECT c.relname AS partition,
       pg_get_expr(c.relpartbound, c.oid) AS bien,
       (xpath('/row/n/text()',
              query_to_xml(format('SELECT COUNT(*) AS n FROM %I', c.relname), false, true, '')))[1]::TEXT::BIGINT AS so_dong
FROM pg_inherits i
JOIN pg_class c ON c.oid = i.inhrelid
WHERE i.inhparent = 'checkin'::regclass
ORDER BY c.relname;

-- 3) Minh chứng Partition Pruning (KB2: kỳ 3 tháng -> chỉ quét 3 partition 04,05,06/2026)
EXPLAIN (COSTS OFF)
SELECT * FROM CheckIn
WHERE MaHV = 'HV00157'
  AND ThoiGianVao >= TIMESTAMP '2026-04-01'
  AND ThoiGianVao <  TIMESTAMP '2026-07-01';

-- (Tùy chọn) Sau khi T4 đo xong và nhóm xác nhận, có thể xóa bảng backup để giải phóng đĩa:
-- DROP TABLE CheckIn_old_backup;
