-- =====================================================
-- CƠ SỞ DỮ LIỆU PHẦN MỀM CHAT ONLINE (MySQL 8.0+)
-- =====================================================
DROP DATABASE IF EXISTS ChatOnlineDB;
CREATE DATABASE ChatOnlineDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE ChatOnlineDB;

-- 1. NGƯỜI DÙNG
CREATE TABLE users (
    user_id        INT AUTO_INCREMENT PRIMARY KEY,
    username       VARCHAR(50)  NOT NULL UNIQUE,
    email          VARCHAR(100) NOT NULL UNIQUE,
    phone          VARCHAR(15)  UNIQUE,
    password_hash  VARCHAR(255) NOT NULL,
    full_name      VARCHAR(100) NOT NULL,
    avatar_url     VARCHAR(255),
    bio            VARCHAR(255),
    gender         ENUM('male','female','other') DEFAULT 'other',
    birth_date     DATE,
    status         ENUM('online','offline','away','busy') NOT NULL DEFAULT 'offline',
    last_seen      DATETIME,
    is_active      BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at     DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- 2. PHIÊN ĐĂNG NHẬP / THIẾT BỊ
CREATE TABLE user_sessions (
    session_id    INT AUTO_INCREMENT PRIMARY KEY,
    user_id       INT NOT NULL,
    device_name   VARCHAR(100),
    ip_address    VARCHAR(45),
    access_token  VARCHAR(255) NOT NULL UNIQUE,
    created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at    DATETIME NOT NULL,
    is_revoked    BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT fk_session_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 3. BẠN BÈ (lời mời kết bạn)
CREATE TABLE friendships (
    friendship_id INT AUTO_INCREMENT PRIMARY KEY,
    requester_id  INT NOT NULL,
    addressee_id  INT NOT NULL,
    status        ENUM('pending','accepted','declined') NOT NULL DEFAULT 'pending',
    created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    responded_at  DATETIME,
    CONSTRAINT fk_fr_requester FOREIGN KEY (requester_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT fk_fr_addressee FOREIGN KEY (addressee_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT uq_friend_pair UNIQUE (requester_id, addressee_id),
    CONSTRAINT chk_not_self CHECK (requester_id <> addressee_id)
) ENGINE=InnoDB;

-- 4. CHẶN NGƯỜI DÙNG
CREATE TABLE user_blocks (
    block_id    INT AUTO_INCREMENT PRIMARY KEY,
    blocker_id  INT NOT NULL,
    blocked_id  INT NOT NULL,
    created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_block_blocker FOREIGN KEY (blocker_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT fk_block_blocked FOREIGN KEY (blocked_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT uq_block_pair UNIQUE (blocker_id, blocked_id),
    CONSTRAINT chk_block_self CHECK (blocker_id <> blocked_id)
) ENGINE=InnoDB;

-- 5. CUỘC TRÒ CHUYỆN (chat riêng hoặc nhóm)
CREATE TABLE conversations (
    conversation_id  INT AUTO_INCREMENT PRIMARY KEY,
    conversation_type ENUM('private','group') NOT NULL DEFAULT 'private',
    title            VARCHAR(100),
    avatar_url       VARCHAR(255),
    created_by       INT NOT NULL,
    last_message_id  BIGINT NULL,
    created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_conv_creator FOREIGN KEY (created_by) REFERENCES users(user_id)
) ENGINE=InnoDB;

-- 6. THÀNH VIÊN CUỘC TRÒ CHUYỆN
CREATE TABLE conversation_members (
    conversation_id      INT NOT NULL,
    user_id              INT NOT NULL,
    member_role          ENUM('owner','admin','member') NOT NULL DEFAULT 'member',
    nickname             VARCHAR(50),
    joined_at            DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    left_at              DATETIME,
    is_muted             BOOLEAN NOT NULL DEFAULT FALSE,
    last_read_message_id BIGINT NULL,
    PRIMARY KEY (conversation_id, user_id),
    CONSTRAINT fk_cm_conv FOREIGN KEY (conversation_id) REFERENCES conversations(conversation_id) ON DELETE CASCADE,
    CONSTRAINT fk_cm_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 7. TIN NHẮN
CREATE TABLE messages (
    message_id         BIGINT AUTO_INCREMENT PRIMARY KEY,
    conversation_id    INT NOT NULL,
    sender_id          INT NOT NULL,
    reply_to_message_id BIGINT NULL,
    message_type       ENUM('text','image','video','audio','file','sticker','system') NOT NULL DEFAULT 'text',
    content            TEXT,
    is_edited          BOOLEAN NOT NULL DEFAULT FALSE,
    is_deleted         BOOLEAN NOT NULL DEFAULT FALSE,
    sent_at            DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    edited_at          DATETIME,
    CONSTRAINT fk_msg_conv   FOREIGN KEY (conversation_id) REFERENCES conversations(conversation_id) ON DELETE CASCADE,
    CONSTRAINT fk_msg_sender FOREIGN KEY (sender_id) REFERENCES users(user_id),
    CONSTRAINT fk_msg_reply  FOREIGN KEY (reply_to_message_id) REFERENCES messages(message_id) ON DELETE SET NULL,
    INDEX idx_msg_conv_time (conversation_id, sent_at)
) ENGINE=InnoDB;

-- Bổ sung khóa ngoại vòng (sau khi bảng messages đã tồn tại)
ALTER TABLE conversations
    ADD CONSTRAINT fk_conv_lastmsg FOREIGN KEY (last_message_id) REFERENCES messages(message_id) ON DELETE SET NULL;
ALTER TABLE conversation_members
    ADD CONSTRAINT fk_cm_lastread FOREIGN KEY (last_read_message_id) REFERENCES messages(message_id) ON DELETE SET NULL;

-- 8. TỆP ĐÍNH KÈM
CREATE TABLE attachments (
    attachment_id INT AUTO_INCREMENT PRIMARY KEY,
    message_id    BIGINT NOT NULL,
    file_name     VARCHAR(255) NOT NULL,
    file_url      VARCHAR(500) NOT NULL,
    mime_type     VARCHAR(100),
    file_size     BIGINT CHECK (file_size >= 0),
    uploaded_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_att_msg FOREIGN KEY (message_id) REFERENCES messages(message_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 9. TRẠNG THÁI TIN NHẮN (đã nhận / đã xem) cho từng người
CREATE TABLE message_status (
    message_id BIGINT NOT NULL,
    user_id    INT NOT NULL,
    status     ENUM('delivered','read') NOT NULL DEFAULT 'delivered',
    status_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (message_id, user_id),
    CONSTRAINT fk_ms_msg  FOREIGN KEY (message_id) REFERENCES messages(message_id) ON DELETE CASCADE,
    CONSTRAINT fk_ms_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 10. CẢM XÚC TRÊN TIN NHẮN
CREATE TABLE message_reactions (
    reaction_id   INT AUTO_INCREMENT PRIMARY KEY,
    message_id    BIGINT NOT NULL,
    user_id       INT NOT NULL,
    reaction_type ENUM('like','love','haha','wow','sad','angry') NOT NULL,
    created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_re_msg  FOREIGN KEY (message_id) REFERENCES messages(message_id) ON DELETE CASCADE,
    CONSTRAINT fk_re_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT uq_reaction UNIQUE (message_id, user_id)
) ENGINE=InnoDB;

-- 11. CUỘC GỌI (thoại / video)
CREATE TABLE calls (
    call_id         INT AUTO_INCREMENT PRIMARY KEY,
    conversation_id INT NOT NULL,
    caller_id       INT NOT NULL,
    call_type       ENUM('audio','video') NOT NULL,
    call_status     ENUM('ringing','answered','missed','rejected','ended') NOT NULL DEFAULT 'ringing',
    started_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ended_at        DATETIME,
    CONSTRAINT fk_call_conv   FOREIGN KEY (conversation_id) REFERENCES conversations(conversation_id) ON DELETE CASCADE,
    CONSTRAINT fk_call_caller FOREIGN KEY (caller_id) REFERENCES users(user_id)
) ENGINE=InnoDB;

-- 12. THÔNG BÁO
CREATE TABLE notifications (
    notification_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id         INT NOT NULL,
    notif_type      ENUM('new_message','friend_request','friend_accepted','group_invite','missed_call') NOT NULL,
    content         VARCHAR(255) NOT NULL,
    ref_message_id  BIGINT NULL,
    is_read         BOOLEAN NOT NULL DEFAULT FALSE,
    created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_nt_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT fk_nt_msg  FOREIGN KEY (ref_message_id) REFERENCES messages(message_id) ON DELETE SET NULL
) ENGINE=InnoDB;

-- =====================================================
-- DỮ LIỆU MẪU
-- =====================================================
INSERT INTO users (username, email, phone, password_hash, full_name, gender, status) VALUES
('an',   'an@mail.com',   '0901000001', 'hash1', 'Nguyễn Văn An', 'male',   'online'),
('binh', 'binh@mail.com', '0901000002', 'hash2', 'Trần Thị Bình', 'female', 'online'),
('cuong','cuong@mail.com','0901000003', 'hash3', 'Lê Văn Cường',  'male',   'offline');

INSERT INTO friendships (requester_id, addressee_id, status, responded_at) VALUES
(1, 2, 'accepted', NOW()),
(1, 3, 'pending', NULL);

INSERT INTO conversations (conversation_type, title, created_by) VALUES
('private', NULL, 1),
('group', 'Nhóm lớp CNTT', 1);

INSERT INTO conversation_members (conversation_id, user_id, member_role) VALUES
(1, 1, 'member'), (1, 2, 'member'),
(2, 1, 'owner'), (2, 2, 'member'), (2, 3, 'member');

INSERT INTO messages (conversation_id, sender_id, message_type, content) VALUES
(1, 1, 'text', 'Chào Bình!'),
(1, 2, 'text', 'Chào An, khỏe không?'),
(2, 1, 'text', 'Chào cả nhóm.');

UPDATE conversations SET last_message_id = 2 WHERE conversation_id = 1;
UPDATE conversations SET last_message_id = 3 WHERE conversation_id = 2;

INSERT INTO message_status (message_id, user_id, status) VALUES (1, 2, 'read'), (3, 2, 'delivered');
INSERT INTO message_reactions (message_id, user_id, reaction_type) VALUES (1, 2, 'like');
INSERT INTO calls (conversation_id, caller_id, call_type, call_status, ended_at) VALUES (1, 1, 'audio', 'ended', NOW());
INSERT INTO notifications (user_id, notif_type, content) VALUES (3, 'friend_request', 'An đã gửi lời mời kết bạn');

-- =====================================================
-- VIEW: tin nhắn kèm tên người gửi
-- =====================================================
CREATE VIEW v_messages_detail AS
SELECT m.message_id, m.conversation_id, c.title, u.full_name AS sender_name,
       m.message_type, m.content, m.sent_at
FROM messages m
JOIN users u ON u.user_id = m.sender_id
JOIN conversations c ON c.conversation_id = m.conversation_id
WHERE m.is_deleted = FALSE;

-- Ví dụ truy vấn
-- SELECT * FROM v_messages_detail WHERE conversation_id = 1 ORDER BY sent_at;
