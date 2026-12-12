# ĐẶC TẢ KỸ THUẬT HỆ THỐNG FITLIFE HUB (ANTIGRAVITY AI CODING SPECIFICATION)

> **Tài liệu hướng dẫn triển khai Full-stack Web Application** kết nối trực tiếp với hệ quản trị cơ sở dữ liệu **PostgreSQL 16** (đã hoàn thiện lược đồ 35 bảng và tối ưu vật lý T3).

---

## 1. TỔNG QUAN HỆ THỐNG & MỤC TIÊU TRIỂN KHAI

* **Tên hệ thống:** FitLife Hub — Hệ thống Quản lý Chuỗi Phòng tập Thể hình & Chăm sóc Sức khỏe (12 chi nhánh toàn quốc: `CN01`–`CN12`, 72 phòng tập, 279 nhân viên, 40.000+ hội viên).
* **Hệ quản trị CSDL (Đã có sẵn & nghiệm thu):** **PostgreSQL 16** (gồm 35 bảng chuẩn hóa từ Level 0 $\rightarrow$ 7, các Index tối ưu, Partition theo tháng cho `CheckIn`, GiST Exclusion Constraints chống trùng lịch, 4 Materialized Views báo cáo và 5 nhóm Role phân quyền).
* **Mục tiêu cho Antigravity:** Xây dựng ứng dụng Web hiện đại, tốc độ phản hồi nhanh (OLTP < 50ms), bảo toàn 100% logic toàn vẹn dữ liệu ở tầng Database (gọi Stored Procedures/Functions & bắt mã lỗi `SQLSTATE` / thông báo ngoại lệ từ PostgreSQL) và phân quyền giao diện chặt chẽ theo 5 nhóm vai trò.

### Đề xuất Tech Stack chuẩn (Khuyên dùng cho Antigravity)
* **Backend:** Node.js (TypeScript) + **Fastify** hoặc **Express** (hoặc **NestJS**), sử dụng thư viện `pg` (`node-postgres`) hoặc `Prisma` (chỉ dùng cho query builder/type, **không** chạy `prisma migrate` đè lên schema PostgreSQL hiện có). Quản lý Connection Pool riêng hoặc set `SET ROLE` theo phiên đăng nhập.
* **Frontend:** **React 18+ (Vite + TypeScript)** + **Tailwind CSS** + **Shadcn/UI** + **TanStack Query (React Query)** + **Recharts** (biểu đồ Dashboard OLAP).
* **Xác thực & Phân quyền:** JWT Token chứa `{ maNV, tenNV, maVaiTro, maCN }` kết hợp kiểm soát quyền tại cả API Middleware và PostgreSQL Role (`role_qlt`, `role_qlcn`, `role_letan`, `role_hlv`, `role_nvbh`).

---

## 2. KIẾN TRÚC CƠ SỞ DỮ LIỆU POSTGRESQL 16 (HIỆN TRẠNG T3)

### 2.1. Phân tầng 35 bảng (Theo thứ tự Topo Level 0 $\rightarrow$ 7)

| Level | Danh sách bảng | Ghi chú nghiệp vụ & khóa chính |
| :--- | :--- | :--- |
| **Level 0** | `HangHoiVien`, `ChiNhanh`, `VaiTro`, `DanhMuc` | Bảng danh mục gốc. `HangHoiVien`: `H01` (Đồng: 0đ), `H02` (Bạc: 20đ), `H03` (Vàng: 50đ), `H04` (Kim Cương: 150đ). |
| **Level 1** | `HoiVien`, `PhongTap`, `NhanVien`, `SanPhamDichVu`, `KhuyenMai` | `NhanVien.MaCN` là `NULL` nếu là `QLT`. `HoiVien` có thêm cột suy diễn `LanCheckInCuoi` (cập nhật tự động qua Trigger). |
| **Level 2** | `LichSuHang`, `PhanCong`, `BangHoaHong`, `SanPham`, `ThoiHanDichVu`, `KhuyenMaiHoiVien`, `KhuyenMaiChiNhanh`, `PhieuNhap`, `PhieuDieuChuyen` | `PhanCong` lưu lịch sử điều chuyển chi nhánh có khoảng thời gian `[NgayBatDau, NgayKetThuc]`. |
| **Level 3** | `ChiTietDichVu`, `LoHang`, `HoaDon`, `LopHoc`, `CheckIn` (Partitioned) + `CheckInKey` | `CheckIn` phân vùng `RANGE (ThoiGianVao)` theo tháng; `CheckInKey(MaCheckIn, ThoiGianVao)` đảm bảo tính duy nhất toàn cục. |
| **Level 4** | `TonKhoTheoLo`, `ChiTietDieuChuyen`, `ChiTietHoaDon`, `ThanhToan`, `LichLop`, `XepLichBuoiHoc` | `TonKhoTheoLo(MaCN, MaLo)` quản lý tồn thực tế; `ThanhToan` quan hệ `1-1` (`UNIQUE MaHD`) với `HoaDon`. |
| **Level 5** | `LoDangBan`, `GoiDaMua` | `LoDangBan(MaCN, MaSP)` trỏ tới lô ưu tiên xuất theo FEFO. `GoiDaMua` tách từng quyền gói độc lập nếu `SoLuong > 1`. |
| **Level 6** | `LichHen`, `ChiTietLopHoc` | `LichHen` (PT 1:1) có ràng buộc chống giao nhau thời gian của cả PT và Hội viên. |
| **Level 7** | `ChiTietSuDungDichVu`, `DanhGiaHLV` | `ChiTietSuDungDichVu` liên kết qua FK ghép `(MaCheckIn, ThoiGianVao)`. `DanhGiaHLV` dùng ràng buộc XOR (chỉ đánh giá PT hoặc Buổi học). |

### 2.2. Các cơ chế tối ưu & toàn vẹn đã cài đặt sẵn ở DB (Bắt buộc tôn trọng)
1. **Partitioning & Foreign Key trên `CheckIn`:**
   * Bảng `CheckIn` có khóa chính ghép `(MaCheckIn, ThoiGianVao)`.
   * Khi thêm bản ghi vào `ChiTietSuDungDichVu`, bắt buộc truyền **cả `MaCheckIn` và `ThoiGianVao`** khớp với lượt check-in tương ứng để PostgreSQL thực hiện Partition Pruning và thỏa khóa ngoại ghép.
2. **Chống Overbooking & Chồng lịch phân công bằng GiST Exclusion (`EXCLUDE USING gist`):**
   * `LichHen`: Chặn mọi thao tác `INSERT/UPDATE` nếu cùng `MaPT` hoặc cùng `MaHV` bị giao nhau khoảng thời gian `[NgayTap + BatDau, NgayTap + KetThuc)` ở trạng thái `('Đã đặt', 'Đã hoàn thành')`.
   * `PhanCong`: Chặn phân công 1 nhân viên vào 2 chi nhánh có khoảng ngày `[NgayBatDau, NgayKetThuc]` giao nhau.
   * **Yêu cầu Backend:** Bắt lỗi `SQLSTATE = '23P01'` (`exclusion_violation`) và trả về HTTP `409 Conflict` với thông báo tiếng Việt thân thiện (*"Huấn luyện viên hoặc hội viên đã có lịch trùng khung giờ này"*).
3. **Materialized Views phục vụ Báo cáo (OLAP - `KB5` đến `KB8`):**
   * Các màn hình thống kê doanh thu, tỷ lệ lấp đầy phòng tập, top sản phẩm/dịch vụ và đối soát hoa hồng HLV ưu tiên truy vấn từ các Materialized View đã tạo ở bước `13` (hỗ trợ `REFRESH MATERIALIZED VIEW CONCURRENTLY` khi quản lý bấm nút *"Làm mới số liệu"*).
4. **Quy tắc FEFO & Trừ tồn kho:**
   * Khi bán sản phẩm (`Loai = 'SanPham'`), luôn lấy `MaLo` từ bảng `LoDangBan(MaCN, MaSP)` (đã lọc lô còn tồn `> 0` và chưa hết hạn).

---

## 3. PHÂN QUYỀN 5 NHÓM VAI TRÒ (RBAC & DATA ISOLATION)

Ứng dụng phải ánh xạ 7 mã `MaVaiTro` trong bảng `VaiTro` thành **5 nhóm người dùng** với phạm vi dữ liệu nghiêm ngặt:

| Nhóm Role | Mã `MaVaiTro` trong DB | Phạm vi Chi nhánh (`MaCN`) | Quyền hạn & Giới hạn ẩn dữ liệu nhạy cảm |
| :--- | :--- | :--- | :--- |
| **1. Quản lý tổng (`QLT`)** | `QLT` | Toàn hệ thống (`MaCN IS NULL`) | Toàn quyền cấu hình danh mục, khuyến mãi toàn quốc, điều chuyển nhân sự, xem báo cáo hợp nhất 12 chi nhánh. |
| **2. Quản lý chi nhánh (`QLCN`)** | `QLCN` | Chỉ chi nhánh mình quản lý (`MaCN`) | Quản lý nhân sự, lớp học, lịch dạy, nhập kho, điều chuyển hàng và xem báo cáo tại chi nhánh mình. |
| **3. Lễ tân (`LETAN`)** | `LETAN` | Chỉ chi nhánh làm việc (`MaCN`) | Đăng ký/tra cứu hội viên (**ẩn `CCCD`** trên danh sách/view thường), thực hiện Check-in/Check-out, đặt/hủy lịch PT & đăng ký lớp. |
| **4. Huấn luyện viên (`HLV`)** | `GYM`, `YOGA`, `GROUPX` | Chỉ chi nhánh làm việc (`MaCN`) | Xem lịch dạy/lịch hẹn của chính mình (`MaNV`), điểm danh hoàn thành buổi tập, xem bảng hoa hồng & điểm đánh giá của bản thân (**ẩn `LuongCoBan` nhân viên khác**). |
| **5. Nhân viên bán hàng (`NVBH`)** | `NVBH` | Chỉ chi nhánh làm việc (`MaCN`) | Lập hóa đơn bán gói tập & sản phẩm, áp mã khuyến mãi, xác nhận thanh toán, kiểm tra tồn kho theo lô tại quầy. |

---

## 4. ĐẶC TẢ 10 QUY TRÌNH NGHIỆP VỤ TRỌNG TÂM (`QT01` – `QT10`)

Antigravity cần xây dựng đầy đủ API và màn hình thao tác cho 10 quy trình sau (kèm kiểm tra toàn vẹn đầu vào/đầu ra):

### Nhóm A: Vận hành Hội viên & Cổng Check-in
* **QT01 — Quản lý Hồ sơ Hội viên & Lịch sử Hạng:**
  * Đăng ký hội viên mới (kiểm tra trùng `SoDienThoai`, `CCCD`, mặc định hạng `H01 - Đồng`, `TongDiem = 0`).
  * Tra cứu hồ sơ, xem lịch sử nâng hạng (`LichSuHang` — quy tắc: **chỉ nâng hạng, không hạ hạng**), danh sách gói đang sở hữu (`GoiDaMua`) và thời điểm tập gần nhất (`LanCheckInCuoi`).
* **QT02 — Check-in / Check-out & Kiểm soát Sử dụng Dịch vụ:**
  * Quét mã QR hoặc nhập `SoDienThoai` / `MaHV` tại cổng (hỗ trợ cả luồng tự động `MaLeTan = NULL, CuaKiemSoat IS NOT NULL` và luồng tại quầy `MaLeTan IS NOT NULL`).
  * Kiểm tra điều kiện hợp lệ của `GoiDaMua`: `TrangThai = 'Đang dùng'`, còn hạn (`NgayHetHan >= CURRENT_DATE`) và còn buổi (`SoBuoiConLai IS NULL OR SoBuoiConLai > 0`).
  * Ghi nhận `CheckIn` + `ChiTietSuDungDichVu` (hỗ trợ tập kết hợp nhiều dịch vụ trong 1 lượt vào cổng), tự động trừ `SoBuoiConLai` đối với gói giới hạn lượt (`DV05`, `DV06`) và cập nhật `HoiVien.LanCheckInCuoi`.
  * Ghi nhận `ThoiGianRa` khi Check-out (`ThoiGianRa >= ThoiGianVao`).

### Nhóm B: Bán hàng, Khuyến mãi & Thanh toán
* **QT03 — Lập Hóa đơn Bán Gói dịch vụ & Sản phẩm (FEFO):**
  * Tạo `HoaDon` (`TrangThai = 'Chờ thanh toán'`), thêm nhiều dòng `ChiTietHoaDon`.
  * Nếu là `SanPham`: tự động gắn `MaLo` từ `LoDangBan(MaCN, MaSP)` theo nguyên tắc FEFO, kiểm tra `SoLuongTon >= SoLuong`.
  * Nếu là `DichVu`: `MaLo = NULL`.
  * Áp dụng `KhuyenMai`: kiểm tra hiệu lực ngày (`NgayBatDau..NgayKetThuc`), chi nhánh áp dụng (`KhuyenMaiChiNhanh`), hạng hội viên tối thiểu (`MaHangToiThieu`), giá trị hóa đơn tối thiểu (`GiaToiThieuApDung`) và giới hạn lượt dùng (`SoLuongDaDung < SoLuong`). Tính `TongHoaDonKhuyenMai` có chặn trần `GiamToiDa`.
* **QT04 — Xử lý Thanh toán, Kích hoạt Gói & Tích điểm Nâng hạng:**
  * Tạo giao dịch `ThanhToan` (`Tiền mặt`, `VNPAY`, `Thẻ`, `Chuyển khoản`).
  * Khi `ThanhToan.TrangThai = 'Thành Công'`:
    1. Chuyển `HoaDon.TrangThai = 'Đã thanh toán'`.
    2. Trừ tồn kho thực tế trên `TonKhoTheoLo` và tự động xoay vòng `LoDangBan` sang lô FEFO kế tiếp nếu lô hiện tại hết tồn.
    3. Sinh các bản ghi `GoiDaMua` độc lập tương ứng với từng đơn vị `SoLuong` đã mua (ví dụ mua `SoLuong = 2` sinh 2 mã `GDM` riêng biệt).
    4. Cộng điểm tích lũy (`FLOOR(SoTien / 100000)`) vào `HoiVien.TongDiem`; nếu đạt mốc mới (`20`, `50`, `150`), nâng `MaHangHienTai` và ghi nhận vào `LichSuHang`.

### Nhóm C: Lịch hẹn PT 1:1 & Lớp nhóm Yoga / GroupX
* **QT05 — Đặt lịch, Hoàn thành & Hủy Lịch hẹn PT 1:1:**
  * Kiểm tra gói PT (`HinhThucSuDung = 'Kèm PT 1:1'`) còn hiệu lực và `SoBuoiConLai > 0`.
  * Kiểm tra `MaPT` đang được phân công tại đúng `MaCN` vào `NgayTap` dựa trên bảng `PhanCong`.
  * Chặn trùng khung giờ của cả PT và Hội viên (qua ràng buộc GiST).
  * Khi cập nhật trạng thái sang `'Đã hoàn thành'`: trừ 1 buổi ở `GoiDaMua.SoBuoiConLai` (chuyển sang `'Đã dùng hết'` nếu về `0`). Khi `'Đã hủy'` trước giờ quy định: hoàn lại trạng thái slot.
* **QT06 — Quản lý Lớp học Cố định, Xếp lịch & Điểm danh Buổi học:**
  * Mở `LopHoc` gắn với `PhongTap` (`SoLuongToiDa <= PhongTap.SucChua`), thiết lập lịch lặp tuần `LichLop` (`ThuTrongTuan` từ 2 đến 8) và sinh danh sách buổi học cụ thể `XepLichBuoiHoc`.
  * Đăng ký hội viên vào lớp (`ChiTietLopHoc`): kiểm tra sĩ số `SoLuongDaDangKy < SoLuongToiDa`, không đăng ký trùng 1 hội viên 2 lần vào cùng lớp, tăng `SoLuongDaDangKy`.
  * Cập nhật trạng thái buổi học (`Đã dạy`, `Hoãn`, `Hủy`) và gắn kết lượt tham gia thực tế vào `ChiTietSuDungDichVu`.

### Nhóm D: Quản lý Kho hàng & Điều chuyển Nội bộ
* **QT07 — Nhập kho theo Lô & Cảnh báo Hạn sử dụng:**
  * Tạo `PhieuNhap` và danh sách `LoHang` (`HanSuDung >= NgaySanXuat` hoặc `NULL` cho dụng cụ/phụ kiện).
  * Cộng dồn vào `TonKhoTheoLo` của chi nhánh nhập và tự động cập nhật `LoDangBan` nếu sản phẩm chưa có lô đang bán hoặc lô mới có HSD gần hơn (FEFO).
  * Hiển thị cảnh báo các lô thực phẩm chức năng sắp hết hạn trong 15 ngày tới hoặc đã hết hạn.
* **QT08 — Điều chuyển Hàng hóa giữa các Chi nhánh:**
  * Tạo `PhieuDieuChuyen` (`MaCNXuat <> MaCNNhan`) và `ChiTietDieuChuyen`.
  * Chỉ cho phép chọn các lô còn tồn `>= SoLuong` tại `MaCNXuat` và chưa hết hạn tại ngày điều chuyển.
  * Giao dịch nguyên tử (ACID Transaction): trừ `TonKhoTheoLo` tại `MaCNXuat`, cộng `TonKhoTheoLo` tại `MaCNNhan`, đồng thời cập nhật lại `LoDangBan` của cả 2 chi nhánh.

### Nhóm E: Nhân sự, Hoa hồng, Đánh giá & Báo cáo Quản trị
* **QT09 — Quản lý Nhân sự, Điều chuyển Chi nhánh, Chốt Hoa hồng & Đánh giá HLV:**
  * Điều chuyển nhân sự giữa các chi nhánh qua bảng `PhanCong` (đóng `NgayKetThuc` bản ghi cũ, mở bản ghi mới không chồng ngày, đồng bộ `NhanVien.MaCN`).
  * Hội viên gửi `DanhGiaHLV` (1–5 sao + nhận xét) sau buổi PT `'Đã hoàn thành'` hoặc buổi lớp `'Đã dạy'` (đảm bảo duy nhất mỗi buổi).
  * Chốt `BangHoaHong` cuối tháng theo từng `(MaHLV, MaCN, Thang, Nam)`: đếm chính xác số buổi PT hoàn thành + buổi lớp đã dạy tại chi nhánh mà HLV công tác **tại thời điểm diễn ra buổi tập** (xử lý trọn vẹn trường hợp HLV chuyển chi nhánh giữa tháng).
* **QT10 — Hệ thống Báo cáo Phân tích & Cảnh báo Rời bỏ (OLAP Dashboard):**
  * **Báo cáo Doanh thu (`KB6`):** Doanh thu gốc, tổng giảm giá, doanh thu thực thu theo tháng và so sánh 12 chi nhánh.
  * **Báo cáo Tỷ lệ Lấp đầy Phòng tập (`KB5`):** Thống kê lượt check-in theo khung giờ (đặc biệt giờ cao điểm 17h–20h) và công suất từng chi nhánh.
  * **Top Sản phẩm & Gói Dịch vụ (`KB7`):** Xếp hạng doanh thu và số lượng bán theo danh mục.
  * **Hiệu suất Lớp học (`KB10`):** Tỷ lệ lấp đầy đăng ký so với tỷ lệ tham gia thực tế.
  * **Danh sách Chăm sóc Khách hàng / Churn (`KB9`):** Lọc nhanh hội viên sắp hết hạn gói trong 14 ngày tới hoặc lâu chưa quay lại tập (`> 30 ngày` dựa trên cột tối ưu `HoiVien.LanCheckInCuoi`).

---

## 5. CẤU TRÚC GIAO DIỆN & API ĐỀ XUẤT CHO ANTIGRAVITY

### 5.1. Sơ đồ phân trang Frontend (React Router)
1. `/login` — Đăng nhập (chọn tài khoản mẫu theo 5 vai trò để kiểm thử nhanh hoặc nhập `MaNV`/SĐT).
2. `/dashboard` — Tổng quan điều hành (KPI cards, biểu đồ doanh thu 12 chi nhánh, biểu đồ lưu lượng giờ cao điểm, cảnh báo lô sắp hết hạn & hội viên sắp hết hạn gói).
3. `/checkin` — **Quầy Check-in Nhanh** (Ô tìm kiếm SĐT/QR focus tự động, hiển thị thẻ hội viên + trạng thái gói tập + nút Check-in/Check-out 1 chạm, danh sách khách đang tập trong phòng `ThoiGianRa IS NULL`).
4. `/members` — Quản lý Hội viên, Lịch sử hạng & Gói đã mua (`QT01`).
5. `/pos` — **Quầy Bán hàng & Thu ngân (POS)** (Chọn hội viên, thêm gói dịch vụ/sản phẩm tự động gắn lô FEFO, chọn mã khuyến mãi hợp lệ, thanh toán & kích hoạt gói tức thì — `QT03`, `QT04`).
6. `/pt-schedule` — Lịch hẹn PT 1:1 (Dạng lịch tuần/ngày theo PT & Hội viên, form đặt lịch có kiểm tra xung đột trực quan — `QT05`).
7. `/classes` — Quản lý Lớp học Yoga/GroupX, Xếp lịch buổi học & Sĩ số đăng ký (`QT06`).
8. `/inventory` — Quản lý Kho theo Lô, Nhập kho, Điều chuyển nội bộ & Bảng `LoDangBan` FEFO (`QT07`, `QT08`).
9. `/staff-commission` — Quản lý Nhân sự, Lịch sử Phân công, Bảng Chốt Hoa hồng & Đánh giá HLV (`QT09`).
10. `/reports` — Trung tâm Báo cáo OLAP & Xuất dữ liệu (`QT10`).

### 5.2. Quy ước Thiết kế API & Xử lý Lỗi PostgreSQL
Mọi Endpoint REST API (`/api/v1/...`) phải tuân thủ định dạng phản hồi thống nhất:
```json
{
  "success": true,
  "data": { ... },
  "meta": { "executionTimeMs": 12.4 }
}
```
Khi PostgreSQL trả về lỗi toàn vẹn (từ `CHECK`, `UNIQUE`, `FOREIGN KEY`, `EXCLUDE USING gist`, hoặc `RAISE EXCEPTION` trong Stored Procedure/Trigger), Backend ánh xạ chuẩn mã HTTP:
* `23505` (`unique_violation`): HTTP `409` — Dữ liệu bị trùng lặp (SĐT, CCCD, hoặc đã đánh giá buổi này).
* `23P01` (`exclusion_violation`): HTTP `409` — Xung đột khung giờ lịch hẹn PT hoặc khoảng ngày phân công nhân sự.
* `23514` (`check_violation`): HTTP `400` — Vi phạm điều kiện nghiệp vụ (tồn kho không đủ / âm, sĩ số vượt sức chứa, thời gian ra nhỏ hơn thời gian vào).
* `P0001` (`raise_exception` từ hàm/trigger DB): HTTP `400` — Trả nguyên văn thông báo lỗi nghiệp vụ từ PostgreSQL (`err.message`).

---

## 6. LỘ TRÌNH SINH MÃ TỪNG BƯỚC CHO ANTIGRAVITY

Hãy triển khai dự án theo 4 pha tuần tự sau để đảm bảo chạy ổn định ngay từ đầu:
1. **Pha 1 (Khởi tạo & Kết nối DB):** Tạo cấu trúc thư mục `backend/` và `frontend/`, cấu hình kết nối PostgreSQL 16 (`.env`), kiểm tra truy vấn thử 35 bảng và viết Middleware phân quyền 5 vai trò + bộ ánh xạ lỗi PostgreSQL.
2. **Pha 2 (Luồng OLTP cốt lõi):** Hoàn thiện API + UI cho **Check-in (`QT02`)**, **Bán hàng POS & Thanh toán (`QT03`, `QT04`)**, và **Đặt lịch PT 1:1 (`QT05`)** — đảm bảo phản hồi dưới 50ms.
3. **Pha 3 (Vận hành Lớp học, Kho & Nhân sự):** Hoàn thiện **Hội viên (`QT01`)**, **Lớp học (`QT06`)**, **Kho FEFO & Điều chuyển (`QT07`, `QT08`)**, và **Phân công / Hoa hồng / Đánh giá (`QT09`)**.
4. **Pha 4 (Dashboard OLAP & Hoàn thiện UX):** Kết nối các **Materialized Views (`QT10`)**, hiển thị biểu đồ Recharts, hoàn thiện chế độ ẩn/hiện trường nhạy cảm theo từng Role và kiểm thử 8 kịch bản nghiệp vụ (`K1`–`K8`).
---

## 7. PHỤ LỤC ĐỐI CHIẾU HÀM, VIEW & ROLE THỰC TẾ TRÊN POSTGRESQL 16 (`10`–`14` & `16`)

Antigravity ưu tiên gọi đúng các đối tượng đã tạo trên database `fitlife_hub` qua `withRoleTransaction` thay vì truy vấn bảng thô hoặc tự đổi tên hàm:

* **Check-in / Check-out & Quyền gói (`QT02`, `QT03`, `QT06`):**
  * Functions: `fn_checkin(...)`, `fn_checkout(...)`, `fn_tinh_lai_lan_checkin_cuoi(p_mahv)`
  * Views: `v_letan_xac_thuc_goi`, `v_checkin_chi_nhanh`, `v_hoivien_co_ban`
* **Lịch PT & Nhân sự (`QT04`, `QT09`):**
  * Functions: `fn_dat_lich_pt(...)`, `fn_huy_lich_pt(...)`, `fn_xac_nhan_hoan_thanh_pt(...)`, `fn_dieu_chuyen_nhan_su(...)`, `fn_chot_hoa_hong(...)`
  * Views: `v_lichhen_chi_nhanh`, `v_hlv_lich_cua_toi`, `v_hlv_buoi_day_cua_toi`, `v_hlv_danh_gia_cua_toi`, `v_phancong_chi_nhanh`, `v_nhanvien_chi_nhanh`, `v_hoahong_chi_nhanh`, `v_nhanvien_luong_toan_chuoi`
* **Lớp học (`QT05`, `QT06`):**
  * Functions: `fn_dang_ky_lop(...)`, `fn_huy_dang_ky_lop(...)`, `fn_chuyen_lop(...)`
  * View: `v_lop_hoc_chi_nhanh`
* **Bán hàng, Thanh toán & Kho (`QT03`, `QT04`, `QT07`, `QT08`):**
  * Functions: `fn_thanh_toan(...)`, `fn_dieu_chuyen_kho(...)`, `fn_cap_nhat_lo_dang_ban(...)` (cùng các hàm/sequence bổ sung trong `16_app_views_and_procs.sql`)
  * Views: `v_hoadon_chi_nhanh`, `v_tonkho_chi_nhanh`, `v_sanpham_dichvu`
* **Báo cáo OLAP (`QT10`):**
  * Function làm mới: `fn_refresh_mv_bao_cao()`
  * Materialized Views & Views: `mv_kb5_checkin_gio_cn`, `mv_kb6_doanhthu_ngay_cn`, `mv_kb7_banhang_ngay_cn_spdv`, `mv_kb8_hoahong_thang_cn_pt`, `v_bc_kb5_checkin_gio_cn`, `v_bc_kb6_doanhthu_ngay_cn`, `v_bc_kb7_banhang_ngay_cn_spdv`, `v_bc_kb8_hoahong_thang_cn_pt`
* **5 Role thực thi (`14` & `16`):** `qlt`, `qlcn`, `letan`, `hlv`, `nvbh` (kèm 6 tài khoản mẫu: `tk_qlt_nv001`, `tk_qlcn_cn01`, `tk_qlcn_cn02`, `tk_letan_cn01`, `tk_nvbh_cn01`, `tk_hlv_nv016`).