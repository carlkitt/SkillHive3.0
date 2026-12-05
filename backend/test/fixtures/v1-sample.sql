-- phpMyAdmin SQL Dump (synthetic SkillHive 1 sample for the importer tests; every person here is made up)
--
<<<<<<<< HEAD:backend/database/old.sql
-- Generation Time: Sep 03, 2025 at 05:11 PM
========
-- Generation Time: Sep 06, 2025 at 01:44 PM
>>>>>>>> abc1234 (newer dump):database file/latest.sql

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";
/*!40101 SET NAMES utf8mb4 */;

CREATE TABLE `users` (
  `user_id` int(11) NOT NULL,
  `student_id_no` varchar(50) DEFAULT NULL,
  `username` varchar(20) NOT NULL,
  `email` varchar(100) DEFAULT NULL,
  `PASSWORD` varchar(500) DEFAULT NULL,
  `full_name` varchar(100) DEFAULT NULL,
  `role` enum('student','tutor','admin') DEFAULT NULL,
  `STATUS` enum('active','inactive') DEFAULT NULL,
  `apply_as_tutor` enum('n','p','y','r') NOT NULL DEFAULT 'n',
  `course` varchar(100) DEFAULT NULL,
  `year_level` int(11) DEFAULT NULL,
  `profile_pic_url` text DEFAULT NULL,
  `created_at` datetime DEFAULT NULL,
  `current_border` int(11) DEFAULT NULL,
  `current_badge` int(11) DEFAULT NULL,
  `college` varchar(100) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `users` (`user_id`, `student_id_no`, `username`, `email`, `PASSWORD`, `full_name`, `role`, `STATUS`, `apply_as_tutor`, `course`, `year_level`, `profile_pic_url`, `created_at`, `current_border`, `current_badge`, `college`) VALUES
(1, '99990001', '', 'staff@example.com', 'plainAdmin1', 'Staff Person', 'admin', 'active', 'n', NULL, NULL, NULL, NULL, NULL, NULL, 'CCS'),
(2, '2024-00002', 'Ana', 'ana@example.com', '$2b$04$jYdnoNgflfc90DiyMAAWTexa/jDyM6FdN9nqRCWNnCeJ0OZX6bebG', 'Ana  Reyes', 'student', 'active', 'n', 'BSIT', 3, 'assets/images/profile_icons/2.png', '2025-07-01 10:00:00', 1, 2, 'CCS'),
(3, '202400003', 'ben', NULL, 'oldpass123', 'Ben Cruz', 'tutor', 'active', 'n', 'BSCS', 4, 'assets\\images\\profile_icons\\missing.jpg', '2025-07-02 11:30:00', NULL, NULL, 'CCS'),
(4, '202400004', 'cara', 'cara@example.com', 'cara12345', 'Cara Lim', 'tutor', 'inactive', 'n', 'BSIS', 2, NULL, NULL, NULL, NULL, 'CCS'),
(5, '202400005', 'dan', 'not-an-email', '$2b$04$jYdnoNgflfc90DiyMAAWTexa/jDyM6FdN9nqRCWNnCeJ0OZX6bebG', 'Dan O''Brien', 'student', '', 'p', 'BSIT', 0, NULL, '2025-08-20 14:49:13', NULL, NULL, 'CCS');

CREATE TABLE `tutors` (
  `id` int(10) UNSIGNED NOT NULL,
  `user_id` int(10) UNSIGNED DEFAULT NULL,
  `full_name` varchar(255) NOT NULL,
  `email` varchar(255) DEFAULT NULL,
  `rating` decimal(3,2) NOT NULL DEFAULT 0.00,
  `rating_count` int(11) NOT NULL DEFAULT 0,
  `successful_sessions` int(11) NOT NULL DEFAULT 0,
  `profile_pic_asset` varchar(255) DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `tutors` (`id`, `user_id`, `full_name`, `email`, `rating`, `rating_count`, `successful_sessions`, `profile_pic_asset`, `created_at`) VALUES
(10, 3, 'Ben Cruz', 'ben@example.com', 4.60, 8, 7, NULL, '2025-06-11 02:22:00'),
(11, 4, 'Cara Lim', 'cara@example.com', 4.20, 10, 5, NULL, '2025-07-04 00:45:00');

CREATE TABLE `tutor_profiles` (
  `id` int(11) NOT NULL,
  `tutor_id` int(10) UNSIGNED NOT NULL,
  `bio` text DEFAULT NULL,
  `skills` text DEFAULT NULL,
  `availability` text DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `tutor_profiles` (`id`, `tutor_id`, `bio`, `skills`, `availability`) VALUES
(1, 3, 'Java tutor who loves loops. I also teach SQL; ask me anything.', 'Java, SQL,java, X', 'Mon 09:00-12:00');

CREATE TABLE `gamification` (
  `user_id` int(11) NOT NULL,
  `xp` int(11) DEFAULT NULL,
  `points` int(11) DEFAULT NULL,
  `level` int(11) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `gamification` (`user_id`, `xp`, `points`, `level`) VALUES
(2, 10, 50, 2),
(3, 50, 300, 5);

CREATE TABLE `enrolled_students` (
  `id` int(11) NOT NULL,
  `student_id` varchar(64) NOT NULL,
  `full_name` varchar(255) NOT NULL,
  `course` varchar(128) DEFAULT NULL,
  `college` varchar(64) NOT NULL DEFAULT 'CCS',
  `year_level` int(11) DEFAULT NULL,
  `section` varchar(64) DEFAULT NULL,
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `added_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `enrolled_students` (`id`, `student_id`, `full_name`, `course`, `college`, `year_level`, `section`, `is_active`, `added_at`) VALUES
(1, '202400002', 'Ana Reyes', 'BSIT', 'CCS', 3, 'A', 1, '2025-01-10 01:15:00'),
(2, '202400077', 'Gina Santos', 'BSCS', 'CCS', 2, 'B', 1, '2025-01-11 02:30:00'),
(3, '2024-00002', 'Ana Again', 'BSIT', 'CCS', 3, 'A', 1, '2025-01-12 03:05:00');

CREATE TABLE `official_students` (
  `id` int(11) NOT NULL,
  `student_id_no` varchar(50) NOT NULL,
  `full_name` varchar(100) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `official_students` (`id`, `student_id_no`, `full_name`) VALUES
(9, '202300001', NULL);

CREATE TABLE `pending_registrations` (
  `id` int(11) NOT NULL,
  `student_id` varchar(64) NOT NULL,
  `full_name` varchar(255) NOT NULL,
  `role` enum('student','tutor') NOT NULL,
  `username` varchar(100) NOT NULL,
  `password_hash` varchar(255) NOT NULL,
  `extra` longtext DEFAULT NULL,
  `document_path` varchar(1024) DEFAULT NULL,
  `status` enum('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  `submitted_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `pending_registrations` (`id`, `student_id`, `full_name`, `role`, `username`, `password_hash`, `extra`, `document_path`, `status`, `submitted_at`) VALUES
(1, '202400077', 'Gina Santos', 'tutor', 'gina', '$2b$04$dpeUz8PeiC98kSQtKoLtN.DH3xZYCXuGWNTfwauICUFpGLaKpzHVq', '{"course":"BSCS","year_level":2,"college":"CCS"}', NULL, 'pending', '2025-08-17 14:55:58'),
(2, '202400088', 'Old Approved', 'student', 'oldie', 'x', NULL, NULL, 'approved', '2025-08-17 15:09:28'),
(3, '202400099', 'Copy Cat', 'student', 'ana', 'x', NULL, NULL, 'pending', '2025-08-18 11:26:30');

CREATE TABLE `categories` (
  `id` int(10) UNSIGNED NOT NULL,
  `slug` varchar(128) NOT NULL,
  `name` varchar(255) NOT NULL,
  `description` text DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `categories` (`id`, `slug`, `name`, `description`, `created_at`) VALUES
(1, 'programming', 'Programming & Development', 'Learn languages and algorithms.', '2025-08-16 04:00:00'),
(2, 'Creative & Design', 'Creative & Design', 'Creative & Design', '2025-08-16 04:00:00');

CREATE TABLE `sessions` (
  `session_id` int(11) NOT NULL,
  `tutor_id` int(11) DEFAULT NULL,
  `category_id` int(10) UNSIGNED DEFAULT NULL,
  `skill_tag` varchar(100) DEFAULT NULL,
  `session_date` date DEFAULT NULL,
  `price` varchar(20) DEFAULT NULL,
  `title` varchar(255) DEFAULT NULL,
  `successful_sessions` int(11) DEFAULT 0,
  `rating` double DEFAULT 0,
  `rating_count` int(11) DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `sessions` (`session_id`, `tutor_id`, `category_id`, `skill_tag`, `session_date`, `price`, `title`, `successful_sessions`, `rating`, `rating_count`) VALUES
(20, 3, 1, 'Java', '2025-08-16', '150', 'Java Fundamentals', 8, 4.5, 18),
(21, 4, 2, 'Figma', '2025-08-17', '80', 'Figma Basics', 0, 0, 0),
(22, 2, 1, 'PHP', NULL, '100', 'Not A Tutor Session', 0, 0, 0);

CREATE TABLE `available_times` (
  `id` int(11) NOT NULL,
  `user_id` int(11) NOT NULL,
  `session_id` int(11) DEFAULT NULL,
  `day` varchar(20) NOT NULL,
  `time` varchar(20) NOT NULL,
  `booked` int(11) DEFAULT 0,
  `capacity` int(11) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

<<<<<<<< HEAD:backend/database/old.sql
INSERT INTO `available_times` (`id`, `user_id`, `session_id`, `day`, `time`, `booked`, `capacity`) VALUES
(1, 3, 20, 'Monday', '09:00-10:00', 1, 3);
========
INSERT INTO `available_times` (`id`, `user_id`, `session_id`, `day`, `time`, `topic_title`, `booked`, `capacity`) VALUES
(1, 3, 20, 'Monday', '09:00-10:00', 'Loops; and \'arrays\'', 7, 3),
(2, 3, 20, 'monday', '09:30-10:30', '', 0, 2),
(3, 3, 99, 'Tuesday', '10:00-11:00', '', 0, 2),
(4, 4, 21, 'Thursday', '16:00-17:00', '', 0, 2),
(5, 3, 20, 'Funday', '10:00-11:00', '', 0, 2),
(6, 3, 20, 'Wednesday', '13:00-13:05', '', 0, 2),
(7, 2, 20, 'Fri', '08:00-09:30', '', 0, 30);
>>>>>>>> abc1234 (newer dump):database file/latest.sql

CREATE TABLE `bookings` (
  `id` int(11) NOT NULL,
  `available_time_id` int(11) NOT NULL,
  `user_id` varchar(20) NOT NULL,
  `status` enum('booked','cancelled') DEFAULT 'booked'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `bookings` (`id`, `available_time_id`, `user_id`, `status`) VALUES
(1, 1, '202400002', 'booked');

CREATE TABLE `featured_tutors` (
  `id` int(10) UNSIGNED NOT NULL,
  `category_id` int(10) UNSIGNED NOT NULL,
  `tutor_id` int(10) UNSIGNED NOT NULL,
  `position` int(11) NOT NULL DEFAULT 0,
  `active` tinyint(1) NOT NULL DEFAULT 1,
  `starts_at` datetime DEFAULT NULL,
  `ends_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `featured_tutors` (`id`, `category_id`, `tutor_id`, `position`, `active`, `starts_at`, `ends_at`) VALUES
(1, 1, 10, 0, 1, NULL, NULL),
(2, 2, 11, 1, 1, NULL, NULL),
(3, 1, 3, 2, 1, NULL, NULL);

CREATE TABLE `shop_items` (
  `item_id` int(11) NOT NULL,
  `name` varchar(100) DEFAULT NULL,
  `type` enum('voucher','border','badge','other') DEFAULT NULL,
  `description` text DEFAULT NULL,
  `image_url` varchar(255) DEFAULT NULL,
  `cost` int(11) DEFAULT NULL,
  `level_required` int(11) DEFAULT 0,
  `voucher_code` varchar(64) DEFAULT NULL,
  `discount_type` enum('percent','fixed') DEFAULT NULL,
  `discount_value` decimal(10,2) DEFAULT NULL,
  `expires_at` datetime DEFAULT NULL,
  `active` tinyint(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `shop_items` (`item_id`, `name`, `type`, `description`, `image_url`, `cost`, `level_required`, `voucher_code`, `discount_type`, `discount_value`, `expires_at`, `active`) VALUES
(1, 'Blue Border', 'border', 'Stylish blue border.', 'assets/images/shop_items/border.png', 100, 0, NULL, NULL, NULL, NULL, 1),
(2, 'Golden Badge', 'badge', '', 'assets/images/shop_items/badge.png', 200, 2, NULL, NULL, NULL, NULL, 1),
(3, 'Voucher: 10% Off', 'voucher', 'Ten percent off.', NULL, 150, 1, 'save10', 'percent', 10.00, '2099-12-31 23:59:59', 1),
(4, 'Voucher: Old Deal', 'voucher', 'Ended.', NULL, 90, 1, 'OLD5', 'fixed', 5.00, '2020-12-31 23:59:59', 1),
(5, 'Extra Spin', 'other', 'Not in 2.0.', NULL, 50, 1, NULL, NULL, NULL, NULL, 1);

CREATE TABLE `user_inventory` (
  `inventory_id` int(11) NOT NULL,
  `user_id` int(11) DEFAULT NULL,
  `item_id` int(11) DEFAULT NULL,
  `owned_at` datetime DEFAULT NULL,
  `on_use` enum('0','1') NOT NULL DEFAULT '0',
  `category` enum('border','badge','voucher') NOT NULL,
  `used_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `user_inventory` (`inventory_id`, `user_id`, `item_id`, `owned_at`, `on_use`, `category`, `used_at`) VALUES
(1, 2, 1, '2025-08-13 19:26:57', '0', 'border', NULL),
(2, 2, 2, '2025-08-13 19:27:19', '1', 'badge', NULL),
(3, 2, 2, '2025-08-13 19:27:20', '0', 'badge', NULL),
(4, 2, 3, '2025-08-13 19:49:45', '0', 'voucher', NULL),
(5, 2, 3, '2025-08-13 19:49:46', '1', 'voucher', '2025-09-03 21:52:06'),
(6, 2, 4, '2025-08-13 20:34:15', '0', 'voucher', NULL),
(7, 1, 1, '2025-08-13 20:34:17', '0', 'border', NULL);

CREATE TABLE `conversations` (
  `conversation_id` int(11) NOT NULL,
  `type` enum('direct','group') NOT NULL DEFAULT 'direct',
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `conversations` (`conversation_id`, `type`, `created_at`) VALUES
(1, 'direct', '2025-08-19 14:00:00'),
(2, 'direct', '2025-08-19 15:00:00'),
(3, 'group', '2025-08-19 16:00:00'),
(4, 'direct', '2025-08-20 09:00:00');

CREATE TABLE `conversation_participants` (
  `id` int(11) NOT NULL,
  `conversation_id` int(11) NOT NULL,
  `user_id` int(11) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `conversation_participants` (`id`, `conversation_id`, `user_id`) VALUES
(1, 1, 2), (2, 1, 3), (3, 2, 2), (4, 2, 1), (5, 3, 2), (6, 3, 3), (7, 3, 5), (8, 4, 3), (9, 4, 2);

CREATE TABLE `messages` (
  `id` bigint(20) NOT NULL,
  `conversation_id` int(11) DEFAULT NULL,
  `from_user_id` int(11) NOT NULL,
  `to_user_id` int(11) DEFAULT NULL,
  `content` text NOT NULL,
  `content_type` varchar(32) NOT NULL DEFAULT 'text',
  `created_at` datetime DEFAULT current_timestamp(),
  `is_deleted` tinyint(1) NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `messages` (`id`, `conversation_id`, `from_user_id`, `to_user_id`, `content`, `content_type`, `created_at`, `is_deleted`) VALUES
(1, 1, 2, 3, 'Hi Ben; can you help with loops?', 'text', '2025-08-19 14:06:13', 0),
(2, 1, 2, 3, 'Hi Ben; can you help with loops?', 'text', '2025-08-19 14:06:13', 0),
(3, 1, 3, 2, 'Sure!\nTomorrow at 9?', 'text', '2025-08-19 14:06:13', 0),
(4, 1, 2, 3, 'oops', 'text', '2025-08-19 14:07:00', 1),
(5, 4, 2, 3, 'Thanks again', 'text', '2025-08-20 09:00:05', 0),
(6, 2, 2, 1, 'Hello staff', 'text', '2025-08-19 15:00:05', 0),
(7, 1, 5, 3, 'Not in this chat', 'text', '2025-08-19 15:10:00', 0);

CREATE TABLE `notifications` (
  `id` int(11) NOT NULL,
  `user_id` int(11) DEFAULT NULL,
  `message` text NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `notifications` (`id`, `user_id`, `message`) VALUES
(1, 3, 'Ana paid');

CREATE TABLE `feedback` (
  `id` int(11) NOT NULL,
  `user_id` int(11) DEFAULT NULL,
  `rating` int(11) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `feedback` (`id`, `user_id`, `rating`) VALUES
(1, 2, 5);

CREATE TABLE `rewards` (
  `reward_id` int(11) NOT NULL,
  `name` varchar(100) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE `legacy_stuff` (
  `id` int(11) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT INTO `legacy_stuff` VALUES (1), (2);

ALTER TABLE `users`
  ADD PRIMARY KEY (`user_id`);
COMMIT;
