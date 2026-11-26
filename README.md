# Chat Online – Node.js + Socket.IO + MySQL

Ứng dụng chat thời gian thực: đăng ký/đăng nhập, tìm người và nhắn tin riêng, tạo nhóm chat,
trạng thái online, báo "đang nhập", đếm tin chưa đọc, lưu lịch sử vào MySQL.

## Yêu cầu
- Node.js 18+  - MySQL 8.0+ (đang chạy)

## Cài đặt và chạy
1. `npm install`
2. Sao chép `.env.example` thành `.env`, sửa `DB_USER` và `DB_PASSWORD` cho đúng MySQL của bạn.
3. `npm run setup`  → tạo CSDL ChatOnlineDB + dữ liệu mẫu (tài khoản `an`, `binh`, `cuong`, mật khẩu `123456`)
4. `npm start`  → mở http://localhost:3000

Mở 2 trình duyệt (hoặc 1 cửa sổ ẩn danh), đăng nhập `an` và `binh` để thử chat realtime.

## Cấu trúc
- `database/ChatOnlineDB.sql` – script tạo 12 bảng, khóa ngoại, view, dữ liệu mẫu
- `setup.js` – chạy script SQL và đặt mật khẩu mẫu
- `server.js` – REST API + Socket.IO (JWT, bcrypt)
- `public/index.html` – giao diện web

## Chụp sơ đồ quan hệ (nộp bài)
MySQL Workbench → Database → Reverse Engineer… → chọn `chatonlinedb` → chụp sơ đồ EER.
