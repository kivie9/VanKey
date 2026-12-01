-- Khôi phục khi quên mật khẩu. Máy chủ chỉ giữ bản băm của các mã kiểm tra, không giữ khóa nào mở được kho.
-- rec_*: mã dẫn xuất từ recovery key (người dùng bật mới có). vk_*: mã dẫn xuất từ vault key, dùng để đặt lại mật khẩu
-- từ thiết bị còn mở được kho; vk_off = 1 khi người dùng tắt. reset_*: yêu cầu đặt lại đang chờ.
ALTER TABLE users ADD COLUMN rec_salt BLOB;
ALTER TABLE users ADD COLUMN rec_hash BLOB;
ALTER TABLE users ADD COLUMN rec_iter INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN vk_salt BLOB;
ALTER TABLE users ADD COLUMN vk_hash BLOB;
ALTER TABLE users ADD COLUMN vk_iter INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN vk_off INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN reset_device TEXT;
ALTER TABLE users ADD COLUMN reset_requested_at INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN reset_ready_at INTEGER NOT NULL DEFAULT 0;
