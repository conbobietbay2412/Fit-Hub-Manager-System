# FitLife Hub — Hướng dẫn dựng Database PostgreSQL bằng Docker & kết nối DBeaver

Tài liệu này hướng dẫn từng bước từ lúc **giải nén** đến khi **chạy thành công PostgreSQL 16 (35 bảng + ~1,5 triệu dòng dữ liệu mẫu chuẩn hóa)** và **kết nối trên DBeaver**.

---

## Bước 1: Giải nén thư mục dự án

1. Giải nén file `.zip` vừa nhận được vào một thư mục trên máy (ví dụ: `D:\FitLife_Hub`).
2. Mở thư mục vừa giải nén và kiểm tra có đủ các thành phần sau:
   ```text
   FitLife_Hub/
   ├── README.md
   ├── docker/
   │   ├── docker-compose.yml
   │   └── Dockerfile.postgres
   ├── sql/
   │   ├── 01_create_schema.sql .. 08_baseline_benchmark_queries.sql
   │   ├── run_all.sql
   │   └── optimization/          # Bộ script T3 (09..15, queries_t4.sql, run_t3_all.sql)
   ├── docs/
   │   ├── T1/                    # Báo cáo Baseline T1
   │   ├── T2/                    # Báo cáo Thiết kế Vật lý T2
   │   ├── T3/                    # Kế hoạch, Báo cáo, Log & Screenshot T3
   │   ├── T4/                    # Báo cáo đối chiếu T4
   │   ├── erd/                   # Sơ đồ ERD
   │   ├── on-tap/                # Tài liệu ôn tập vấn đáp
   │   ├── references/            # Đề bài, slide, báo cáo GĐ1
   │   └── archive/               # Bản phân công cũ
   └── qr-payment-demo/
   ```

---

## Bước 2: Cài đặt & khởi động Docker Desktop

1. Nếu máy chưa có Docker, tải và cài đặt **Docker Desktop**: https://www.docker.com/products/docker-desktop/
2. Mở ứng dụng **Docker Desktop** từ Start Menu.
3. Chờ khoảng 15–30 giây cho đến khi biểu tượng góc dưới bên trái hiện màu xanh lá (**Engine running**).
   > **Lưu ý:** Nếu bỏ qua bước mở Docker Desktop, lệnh chạy ở Bước 3 sẽ báo lỗi `failed to connect to the docker API`.

---

## Bước 3: Chạy Docker để tự động tạo bảng & sinh dữ liệu

1. Mở thư mục gốc dự án (hoặc vào thư mục `docker/`).
2. Nhấp chuột vào **thanh địa chỉ** của File Explorer → gõ **`powershell`** → nhấn **Enter** (để mở PowerShell ngay tại đúng thư mục này).
3. Chạy lệnh sau:
   ```powershell
   docker compose -f docker/docker-compose.yml up -d --build
   ```
   *Lần chạy đầu tiên, Docker sẽ tự động tải image `postgres:16`, fix sẵn lỗi múi giờ `Asia/Saigon` cho DBeaver, tạo toàn bộ **35 bảng** và sinh **~1,5 triệu dòng dữ liệu** (đồng nhất 100% giữa các thành viên nhờ `setseed`).*

4. Theo dõi quá trình nạp dữ liệu (mất khoảng **30–60 giây**):
   ```powershell
   docker logs -f fitlife-pg
   ```
   Khi thấy bảng thống kê 35 bảng, 10 dòng kiểm tra toàn vẹn đều bằng `0`, và dòng cuối cùng:
   ```text
   PostgreSQL init process complete; ready for start up.
   ...
   database system is ready to accept connections
   ```
   là **đã hoàn tất**! Nhấn **`Ctrl + C`** để thoát chế độ xem log (container vẫn chạy ngầm bình thường).

---

## Bước 4: Cài đặt & kết nối vào DBeaver

1. Nếu máy chưa có DBeaver, tải bản miễn phí **DBeaver Community**: https://dbeaver.io/download/
2. Mở **DBeaver**, bấm nút **New Database Connection** (biểu tượng phích cắm có dấu `+` ở góc trên bên trái).
3. Chọn **PostgreSQL** → bấm **Next**.
4. Ở tab **Main**, điền chính xác các thông số sau:
   | Mục | Giá trị |
   | :--- | :--- |
   | **Host** | `localhost` |
   | **Port** | `5432` |
   | **Database** | `fitlife_hub` |
   | **Show all databases** | Tick chọn ✅ |
   | **Authentication** | `Username/password` |
   | **Username** | `postgres` |
   | **Password** | `123456` |
   | **Save password** | Tick chọn ✅ |
5. Bấm **Test Connection...**
   * Nếu DBeaver hỏi tải **PostgreSQL JDBC Driver**, bấm **Download** để DBeaver tự tải.
   * Thấy thông báo **`Connected`** → bấm **OK** → bấm **Finish**.

---

## Bước 5: Xem bảng, sơ đồ ER và chạy thử truy vấn

1. **Xem 35 bảng:** Ở cột trái (*Database Navigator*), mở rộng:
   `PostgreSQL@localhost → Databases → fitlife_hub → Schemas → public → Tables`
2. **Xem sơ đồ quan hệ (ER Diagram):**
   * Double-click vào **`public`** → chọn tab **`Diagram`** (kế bên tab `Properties`).
3. **Chạy thử 1 câu truy vấn:**
   * Chọn database `fitlife_hub`, nhấn phím **`F3`** để mở **SQL Editor**.
   * Dán câu lệnh sau và nhấn **`Ctrl + Enter`**:
     ```sql
     SELECT cn.MaCN, cn.TenCN, COUNT(hd.MaHD) AS SoHoaDon, SUM(tt.SoTien) AS TongDoanhThu
     FROM HoaDon hd
     JOIN ThanhToan tt ON tt.MaHD = hd.MaHD
     JOIN ChiNhanh cn  ON cn.MaCN = hd.MaCN
     WHERE tt.TrangThai = 'Thành Công'
     GROUP BY cn.MaCN, cn.TenCN
     ORDER BY TongDoanhThu DESC;
     ```

---

## Xử lý nhanh các lỗi thường gặp

| Tình huống / Lỗi | Cách xử lý |
| :--- | :--- |
| **`failed to connect to the docker API`** | Chưa mở **Docker Desktop**. Hãy mở Docker Desktop, đợi góc trái hiện màu xanh rồi chạy lại Bước 3. |
| **`port is already allocated` (trùng cổng 5432)** | Máy đã cài sẵn PostgreSQL chạy cổng `5432`. Mở `docker/docker-compose.yml`, đổi dòng `"5432:5432"` thành **`"5433:5432"`**, chạy lại `docker compose -f docker/docker-compose.yml up -d --build`, và đổi Port trong DBeaver thành **`5433`**. |
| **Tắt máy mở lại lần sau** | Chỉ cần mở **Docker Desktop** (container `fitlife-pg` tự chạy lại cùng toàn bộ dữ liệu đã lưu), rồi mở DBeaver dùng bình thường. |
| **Muốn xóa sạch & sinh lại dữ liệu từ đầu** | Chạy 2 lệnh: `docker compose -f docker/docker-compose.yml down -v` rồi `docker compose -f docker/docker-compose.yml up -d --build`. |
| **Dừng container khi không dùng** | Chạy: `docker compose -f docker/docker-compose.yml stop` (khi cần dùng lại: `docker compose -f docker/docker-compose.yml start`). |


## Tài liệu và phân công ôn tập

Xem [mục lục tài liệu](docs/README.md) và [phân công ôn vấn đáp theo tên thành viên](docs/on-tap/Phan_Cong_On_Tap_Van_Dap_T1_T2_Phan_Cong_Moi.docx).
