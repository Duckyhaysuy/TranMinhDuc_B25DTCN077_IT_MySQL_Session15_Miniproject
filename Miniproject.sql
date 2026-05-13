CREATE DATABASE MiniSocialNetworkDB;
USE MiniSocialNetworkDB;

CREATE TABLE users (
    user_id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(50) NOT NULL UNIQUE,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE posts (
    post_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    like_count INT DEFAULT 0,
    comment_count INT DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    
    CONSTRAINT fk_posts_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE comments (
    comment_id INT AUTO_INCREMENT PRIMARY KEY,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_comments_post
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_comments_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE likes (
    like_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_user_post_like UNIQUE (user_id, post_id),

    CONSTRAINT fk_likes_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,

    CONSTRAINT fk_likes_post
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE friends (
    friendship_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_no_self_friend CHECK (user_id <> friend_id),
    CONSTRAINT chk_friend_status CHECK (status IN ('pending','accepted')),

    CONSTRAINT fk_friends_user
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,

    CONSTRAINT fk_friends_friend
        FOREIGN KEY (friend_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE UNIQUE INDEX uq_friendship_pair
ON friends ((LEAST(user_id, friend_id)), (GREATEST(user_id, friend_id)));

CREATE TABLE post_logs (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    post_id INT,
    deleted_by_user INT,
    content TEXT,
    deleted_at DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE FULLTEXT INDEX idx_post_content ON posts(content);

CREATE INDEX idx_posts_user ON posts(user_id);
CREATE INDEX idx_comments_post ON comments(post_id);
CREATE INDEX idx_comments_user ON comments(user_id);
CREATE INDEX idx_likes_post ON likes(post_id);
CREATE INDEX idx_likes_user ON likes(user_id);

DELIMITER //
CREATE TRIGGER trg_like_insert
AFTER INSERT ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = like_count + 1
    WHERE post_id = NEW.post_id;
END//

CREATE TRIGGER trg_like_delete
AFTER DELETE ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = like_count - 1
    WHERE post_id = OLD.post_id;
END//

CREATE TRIGGER trg_comment_insert
AFTER INSERT ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = comment_count + 1
    WHERE post_id = NEW.post_id;
END//

CREATE TRIGGER trg_comment_delete
AFTER DELETE ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = comment_count - 1
    WHERE post_id = OLD.post_id;
END//

CREATE TRIGGER trg_friend_request_check
BEFORE INSERT ON friends
FOR EACH ROW
BEGIN
    IF NEW.user_id = NEW.friend_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lỗi: Không thể tự kết bạn với chính mình';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM friends
        WHERE (user_id = NEW.user_id AND friend_id = NEW.friend_id)
           OR (user_id = NEW.friend_id AND friend_id = NEW.user_id)
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lỗi: Quan hệ bạn bè hoặc lời mời đã tồn tại';
    END IF;
END//

CREATE TRIGGER trg_post_delete_log
BEFORE DELETE ON posts
FOR EACH ROW
BEGIN
    INSERT INTO post_logs(post_id, deleted_by_user, content)
    VALUES (OLD.post_id, OLD.user_id, OLD.content);
END//

DELIMITER ;

DELIMITER //
CREATE PROCEDURE RegisterUser(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    INSERT INTO users(username, password, email)
    VALUES (
        p_username,
        SHA2(p_password,256),
        p_email
    );
END//

CREATE PROCEDURE CreatePost(
    IN p_user_id INT,
    IN p_content TEXT
)
BEGIN
    INSERT INTO posts(user_id, content)
    VALUES (p_user_id, p_content);
END//

CREATE PROCEDURE LikePost(
    IN p_user_id INT,
    IN p_post_id INT
)
BEGIN
    INSERT INTO likes(user_id, post_id)
    VALUES (p_user_id, p_post_id);
END//

CREATE PROCEDURE UnlikePost(
    IN p_user_id INT,
    IN p_post_id INT
)
BEGIN
    DELETE FROM likes
    WHERE user_id = p_user_id
      AND post_id = p_post_id;
END//

CREATE PROCEDURE SendFriendRequest(
    IN p_user_id INT,
    IN p_friend_id INT
)
BEGIN
    INSERT INTO friends(user_id, friend_id, status)
    VALUES (p_user_id, p_friend_id, 'pending');
END//

CREATE PROCEDURE RespondFriendRequest(
    IN p_friendship_id INT,
    IN p_action VARCHAR(20)
)
BEGIN
    IF p_action = 'accept' THEN
        UPDATE friends
        SET status = 'accepted'
        WHERE friendship_id = p_friendship_id;

    ELSEIF p_action = 'reject' THEN
        DELETE FROM friends
        WHERE friendship_id = p_friendship_id;
    END IF;
END//

CREATE PROCEDURE UserActivityReport(
    IN p_user_id INT
)
BEGIN
    SELECT 
        u.user_id,
        u.username,
        COUNT(DISTINCT p.post_id) AS tong_bai_viet,
        COALESCE(SUM(p.like_count),0) AS tong_luot_thich,
        COALESCE(SUM(p.comment_count),0) AS tong_binh_luan
    FROM users u
    LEFT JOIN posts p ON u.user_id = p.user_id
    WHERE u.user_id = p_user_id
    GROUP BY u.user_id, u.username;
END//

CREATE PROCEDURE SuggestFriends(
    IN p_user_id INT
)
BEGIN
    WITH my_friends AS (
        SELECT friend_id
        FROM friends
        WHERE user_id = p_user_id
          AND status = 'accepted'
    )
    SELECT DISTINCT f.friend_id AS goi_y_ket_ban
    FROM friends f
    JOIN my_friends mf ON f.user_id = mf.friend_id
    WHERE f.friend_id <> p_user_id
      AND f.friend_id NOT IN (
            SELECT friend_id
            FROM friends
            WHERE user_id = p_user_id
      );
END//

CREATE PROCEDURE DeletePostSafe(
    IN p_post_id INT,
    IN p_user_id INT
)
BEGIN
    DELETE FROM posts
    WHERE post_id = p_post_id
      AND user_id = p_user_id;
END//

CREATE PROCEDURE DeleteUserAccountSafe(
    IN p_user_id INT
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
    END;

    START TRANSACTION;

    DELETE FROM likes
    WHERE user_id = p_user_id;

    DELETE FROM comments
    WHERE user_id = p_user_id;

    DELETE FROM friends
    WHERE user_id = p_user_id OR friend_id = p_user_id;

    DELETE FROM posts
    WHERE user_id = p_user_id;

    DELETE FROM users
    WHERE user_id = p_user_id;

    COMMIT;
END//
DELIMITER ;

CREATE VIEW view_user_profile AS
SELECT u.user_id, u.username, u.email, u.created_at, COUNT(DISTINCT p.post_id) AS tong_bai_viet
FROM users u
LEFT JOIN posts p ON u.user_id = p.user_id
GROUP BY u.user_id, u.username, u.email, u.created_at;

CREATE VIEW view_user_activity AS
SELECT u.user_id, u.username,
    COUNT(DISTINCT p.post_id) AS tong_bai_viet,
    COALESCE(SUM(p.like_count),0) AS tong_luot_thich,
    COALESCE(SUM(p.comment_count),0) AS tong_binh_luan
FROM users u
LEFT JOIN posts p ON u.user_id = p.user_id
GROUP BY u.user_id, u.username;

CALL RegisterUser('nguyenvana','123456','vana@gmail.com');
CALL RegisterUser('tranthib','123456','thib@gmail.com');
CALL RegisterUser('levanhieu','123456','hieu@gmail.com');
CALL RegisterUser('phamthuy','123456','thuy@gmail.com');
CALL RegisterUser('hoangminh','123456','minh@gmail.com');

CALL CreatePost(1,'Xin chào mọi người! Đây là bài viết đầu tiên của tôi.');
CALL CreatePost(2,'Hôm nay trời đẹp quá, thích hợp đi cà phê.');
CALL CreatePost(3,'Đang học MySQL Trigger và Transaction, rất thú vị!');
CALL CreatePost(4,'Ai có thể gợi ý vài cuốn sách hay về lập trình không?');
CALL CreatePost(5,'Cuối tuần này đi biển thôi nào!');

CALL LikePost(2,1);
CALL LikePost(3,1);
CALL LikePost(4,1);
CALL LikePost(1,2);
CALL LikePost(3,2);
CALL LikePost(5,3);

INSERT INTO comments(post_id, user_id, content)
VALUES
(1,2,'Bài viết hay quá!'),
(1,3,'Chào bạn, rất vui được làm quen!'),
(2,1,'Đi cà phê ở đâu vậy?'),
(3,4,'Mình cũng đang học phần này!'),
(4,5,'Bạn nên đọc Clean Code nhé!'),
(5,2,'Cho mình đi cùng với!');

CALL SendFriendRequest(1,2);
CALL SendFriendRequest(1,3);
CALL SendFriendRequest(2,4);
CALL SendFriendRequest(3,5);

CALL RespondFriendRequest(1,'accept');
CALL RespondFriendRequest(2,'accept');

SELECT * FROM view_user_profile;

SELECT * FROM view_user_activity;

SELECT * FROM posts
WHERE MATCH(content) AGAINST('MySQL');

CALL UserActivityReport(1);

CALL SuggestFriends(1);

CALL UnlikePost(2,1);

CALL DeletePostSafe(5,5);

-- CALL DeleteUserAccountSafe(5);