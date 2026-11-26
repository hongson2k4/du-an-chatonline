require('dotenv').config();
const express = require('express'), http = require('http'), path = require('path');
const { Server } = require('socket.io');
const mysql = require('mysql2/promise'), bcrypt = require('bcryptjs'), jwt = require('jsonwebtoken');

const SECRET = process.env.JWT_SECRET || 'dev-secret-change-me';
const db = mysql.createPool({
  host: process.env.DB_HOST || 'localhost', user: process.env.DB_USER || 'root',
  password: process.env.DB_PASSWORD || '', database: process.env.DB_NAME || 'ChatOnlineDB',
  charset: 'utf8mb4', waitForConnections: true, connectionLimit: 10
});
const app = express();
app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));
const server = http.createServer(app);
const io = new Server(server);

const sign = u => jwt.sign({ id: u.user_id, username: u.username }, SECRET, { expiresIn: '7d' });
const wrap = fn => (req, res) => fn(req, res).catch(e => {
  console.error(e);
  res.status(e.code === 'ER_DUP_ENTRY' ? 409 : 500).json({ error: e.code === 'ER_DUP_ENTRY' ? 'Tên đăng nhập hoặc email đã tồn tại' : 'Lỗi máy chủ' });
});
function auth(req, res, next) {
  try { req.user = jwt.verify((req.headers.authorization || '').replace('Bearer ', ''), SECRET); next(); }
  catch { res.status(401).json({ error: 'Chưa đăng nhập' }); }
}
const memberIds = async cid =>
  (await db.query('SELECT user_id FROM conversation_members WHERE conversation_id=? AND left_at IS NULL', [cid]))[0].map(r => r.user_id);
const notifyUsers = (ids, ev, data) => ids.forEach(id => io.to('user:' + id).emit(ev, data));

// ---------- Đăng ký / đăng nhập ----------
app.post('/api/register', wrap(async (req, res) => {
  const { username, email, password, fullName } = req.body;
  if (!username || !email || !password || !fullName || password.length < 6)
    return res.status(400).json({ error: 'Nhập đủ thông tin, mật khẩu tối thiểu 6 ký tự' });
  const [r] = await db.query('INSERT INTO users (username,email,password_hash,full_name) VALUES (?,?,?,?)',
    [username.trim(), email.trim(), await bcrypt.hash(password, 10), fullName.trim()]);
  const user = { user_id: r.insertId, username: username.trim() };
  res.json({ token: sign(user), user: { id: r.insertId, username: user.username, fullName: fullName.trim() } });
}));
app.post('/api/login', wrap(async (req, res) => {
  const { username, password } = req.body;
  const [[u]] = await db.query('SELECT * FROM users WHERE (username=? OR email=?) AND is_active=1', [username, username]);
  if (!u || !(await bcrypt.compare(password || '', u.password_hash)))
    return res.status(401).json({ error: 'Sai tên đăng nhập hoặc mật khẩu' });
  res.json({ token: sign(u), user: { id: u.user_id, username: u.username, fullName: u.full_name } });
}));

// ---------- Người dùng & cuộc trò chuyện ----------
app.get('/api/users', auth, wrap(async (req, res) => {
  const q = '%' + (req.query.q || '') + '%';
  const [rows] = await db.query(
    'SELECT user_id id, username, full_name fullName, status FROM users WHERE (username LIKE ? OR full_name LIKE ?) AND user_id<>? AND is_active=1 LIMIT 20',
    [q, q, req.user.id]);
  res.json(rows);
}));

app.get('/api/conversations', auth, wrap(async (req, res) => {
  const uid = req.user.id;
  const [rows] = await db.query(`
    SELECT c.conversation_id id, c.conversation_type type,
      CASE WHEN c.conversation_type='group' THEN c.title ELSE
        (SELECT u.full_name FROM conversation_members m2 JOIN users u ON u.user_id=m2.user_id
         WHERE m2.conversation_id=c.conversation_id AND m2.user_id<>? LIMIT 1) END title,
      lm.content lastContent, lm.sent_at lastAt,
      (SELECT COUNT(*) FROM messages mm WHERE mm.conversation_id=c.conversation_id AND mm.sender_id<>?
         AND mm.message_id > COALESCE(cm.last_read_message_id,0)) unread
    FROM conversation_members cm
    JOIN conversations c ON c.conversation_id=cm.conversation_id
    LEFT JOIN messages lm ON lm.message_id=c.last_message_id
    WHERE cm.user_id=? AND cm.left_at IS NULL
    ORDER BY COALESCE(lm.sent_at, c.created_at) DESC`, [uid, uid, uid]);
  res.json(rows);
}));

app.post('/api/conversations/private', auth, wrap(async (req, res) => {
  const me = req.user.id, other = +req.body.userId;
  if (!other || other === me) return res.status(400).json({ error: 'Người dùng không hợp lệ' });
  const [[ex]] = await db.query(`SELECT c.conversation_id id FROM conversations c
    JOIN conversation_members a ON a.conversation_id=c.conversation_id AND a.user_id=?
    JOIN conversation_members b ON b.conversation_id=c.conversation_id AND b.user_id=?
    WHERE c.conversation_type='private' LIMIT 1`, [me, other]);
  if (ex) return res.json({ id: ex.id });
  const [r] = await db.query("INSERT INTO conversations (conversation_type, created_by) VALUES ('private',?)", [me]);
  await db.query('INSERT INTO conversation_members (conversation_id,user_id) VALUES (?,?),(?,?)', [r.insertId, me, r.insertId, other]);
  notifyUsers([me, other], 'conversation:new', {});
  res.json({ id: r.insertId });
}));

app.post('/api/conversations/group', auth, wrap(async (req, res) => {
  const { title, usernames } = req.body;
  if (!title || !Array.isArray(usernames) || !usernames.length) return res.status(400).json({ error: 'Cần tên nhóm và ít nhất 1 thành viên' });
  const [users] = await db.query('SELECT user_id FROM users WHERE username IN (?) AND user_id<>?', [usernames, req.user.id]);
  if (!users.length) return res.status(400).json({ error: 'Không tìm thấy thành viên nào' });
  const [r] = await db.query("INSERT INTO conversations (conversation_type,title,created_by) VALUES ('group',?,?)", [title, req.user.id]);
  await db.query("INSERT INTO conversation_members (conversation_id,user_id,member_role) VALUES (?,?,'owner')", [r.insertId, req.user.id]);
  for (const u of users) await db.query('INSERT INTO conversation_members (conversation_id,user_id) VALUES (?,?)', [r.insertId, u.user_id]);
  notifyUsers([req.user.id, ...users.map(u => u.user_id)], 'conversation:new', {});
  res.json({ id: r.insertId });
}));

const markRead = (cid, uid) => db.query(
  `UPDATE conversation_members SET last_read_message_id=(SELECT MAX(message_id) FROM messages WHERE conversation_id=?)
   WHERE conversation_id=? AND user_id=?`, [cid, cid, uid]);

app.get('/api/conversations/:id/messages', auth, wrap(async (req, res) => {
  const cid = +req.params.id;
  if (!(await memberIds(cid)).includes(req.user.id)) return res.status(403).json({ error: 'Không có quyền' });
  const [rows] = await db.query(`SELECT * FROM (
      SELECT m.message_id id, m.conversation_id conversationId, m.sender_id senderId, u.full_name senderName, m.content, m.sent_at sentAt
      FROM messages m JOIN users u ON u.user_id=m.sender_id
      WHERE m.conversation_id=? AND m.is_deleted=0 ORDER BY m.message_id DESC LIMIT 100) t ORDER BY id`, [cid]);
  await markRead(cid, req.user.id);
  res.json(rows);
}));

// ---------- Socket.IO (thời gian thực) ----------
io.use((s, next) => {
  try { s.user = jwt.verify(s.handshake.auth.token, SECRET); next(); } catch { next(new Error('unauthorized')); }
});
io.on('connection', async s => {
  const uid = s.user.id;
  s.join('user:' + uid);
  await db.query("UPDATE users SET status='online', last_seen=NOW() WHERE user_id=?", [uid]);
  io.emit('presence', { userId: uid, status: 'online' });

  s.on('message', async ({ conversationId, content }, ack) => {
    try {
      content = String(content || '').trim().slice(0, 2000);
      const ids = await memberIds(conversationId);
      if (!content || !ids.includes(uid)) return ack && ack({ error: 'Không gửi được' });
      const [r] = await db.query("INSERT INTO messages (conversation_id,sender_id,message_type,content) VALUES (?,?, 'text',?)", [conversationId, uid, content]);
      await db.query('UPDATE conversations SET last_message_id=? WHERE conversation_id=?', [r.insertId, conversationId]);
      await db.query('UPDATE conversation_members SET last_read_message_id=? WHERE conversation_id=? AND user_id=?', [r.insertId, conversationId, uid]);
      const [[m]] = await db.query(`SELECT m.message_id id, m.conversation_id conversationId, m.sender_id senderId, u.full_name senderName, m.content, m.sent_at sentAt
        FROM messages m JOIN users u ON u.user_id=m.sender_id WHERE m.message_id=?`, [r.insertId]);
      notifyUsers(ids, 'message', m);
      ack && ack({ ok: true });
    } catch (e) { console.error(e); ack && ack({ error: 'Lỗi máy chủ' }); }
  });
  s.on('read', ({ conversationId }) => markRead(conversationId, uid).catch(console.error));
  s.on('typing', async ({ conversationId }) => {
    const ids = await memberIds(conversationId);
    if (ids.includes(uid)) notifyUsers(ids.filter(i => i !== uid), 'typing', { conversationId, name: s.user.username });
  });
  s.on('disconnect', async () => {
    if ((await io.in('user:' + uid).fetchSockets()).length) return;
    await db.query("UPDATE users SET status='offline', last_seen=NOW() WHERE user_id=?", [uid]);
    io.emit('presence', { userId: uid, status: 'offline' });
  });
});

const PORT = process.env.PORT || 3000;
server.listen(PORT, () => console.log(`Chat Online chạy tại http://localhost:${PORT}`));
