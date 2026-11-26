// Tạo CSDL ChatOnlineDB + dữ liệu mẫu (tài khoản an/binh/cuong, mật khẩu 123456)
require('dotenv').config();
const fs = require('fs'), path = require('path');
const mysql = require('mysql2/promise'), bcrypt = require('bcryptjs');
(async () => {
  const c = await mysql.createConnection({
    host: process.env.DB_HOST || 'localhost', user: process.env.DB_USER || 'root',
    password: process.env.DB_PASSWORD || '', multipleStatements: true, charset: 'utf8mb4'
  });
  await c.query(fs.readFileSync(path.join(__dirname, 'database', 'ChatOnlineDB.sql'), 'utf8'));
  await c.query('UPDATE ChatOnlineDB.users SET password_hash=?', [await bcrypt.hash('123456', 10)]);
  console.log('Đã tạo CSDL ChatOnlineDB. Tài khoản mẫu: an / binh / cuong - mật khẩu: 123456');
  process.exit(0);
})().catch(e => { console.error('Lỗi setup:', e.message); process.exit(1); });
