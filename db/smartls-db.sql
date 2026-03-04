-- phpMyAdmin SQL Dump
-- version 5.2.1
-- https://www.phpmyadmin.net/
--
-- Host: 127.0.0.1
-- Generation Time: Mar 04, 2026 at 06:21 PM
-- Server version: 10.4.32-MariaDB
-- PHP Version: 8.0.30

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `smart`
--

DELIMITER $$
--
-- Procedures
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `convert_all_tables_to_utf8mb4` ()   BEGIN
  DECLARE done INT DEFAULT 0;
  DECLARE tbl VARCHAR(255);

  DECLARE cur CURSOR FOR
    SELECT TABLE_NAME
    FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_TYPE = 'BASE TABLE';

  DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;

  OPEN cur;

  read_loop: LOOP
    FETCH cur INTO tbl;
    IF done THEN
      LEAVE read_loop;
    END IF;

    -- Build single ALTER statement for this table
    SET @sql = CONCAT('ALTER TABLE `', tbl, '` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci');

    -- Prepare and execute single statement
    PREPARE stmt FROM @sql;
    EXECUTE stmt;
    DEALLOCATE PREPARE stmt;

  END LOOP;

  CLOSE cur;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_init_cost_tracking` (IN `p_file_ref` VARCHAR(11), IN `p_user_id` INT)   BEGIN
    DECLARE v_exists INT DEFAULT 0;
    DECLARE v_ledger_id INT DEFAULT 0;
    
    -- Check if tracking already exists
    SELECT COUNT(*), COALESCE(MAX(ledger_id), 0) INTO v_exists, v_ledger_id
    FROM cost_tracking_ledger 
    WHERE operations_file_reference = p_file_ref;
    
    IF v_exists = 0 THEN
        -- Create new ledger entry
        INSERT INTO cost_tracking_ledger (
            operations_file_reference, 
            manual_status,
            created_by_user_id, 
            updated_by_user_id
        )
        VALUES (p_file_ref, 'AUTO', p_user_id, p_user_id);
        
        SET v_ledger_id = LAST_INSERT_ID();
        SELECT 'SUCCESS' AS status, v_ledger_id AS ledger_id;
    ELSE
        SELECT 'ALREADY_EXISTS' AS status, v_ledger_id AS ledger_id;
    END IF;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_update_cost_entry` (IN `p_ledger_id` INT, IN `p_item_name` VARCHAR(100), IN `p_actual_cost` DECIMAL(15,2), IN `p_advance_received` DECIMAL(15,2), IN `p_notes` TEXT)   BEGIN
    INSERT INTO cost_entries (ledger_id, item_name, actual_cost, advance_received, notes)
    VALUES (p_ledger_id, p_item_name, p_actual_cost, p_advance_received, p_notes)
    ON DUPLICATE KEY UPDATE 
        actual_cost = p_actual_cost,
        advance_received = p_advance_received,
        notes = COALESCE(p_notes, notes),
        updated_at = CURRENT_TIMESTAMP;
        
    SELECT 'SUCCESS' AS status;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `accounting_periods`
--

CREATE TABLE `accounting_periods` (
  `period_id` int(11) NOT NULL,
  `period_name` varchar(20) NOT NULL COMMENT 'e.g. OCT-2023',
  `start_date` date NOT NULL,
  `end_date` date NOT NULL,
  `status` enum('OPEN','SOFT_CLOSE','HARD_CLOSE') DEFAULT 'OPEN',
  `closed_by` int(11) DEFAULT NULL,
  `closed_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Table structure for table `active_sessions`
--

CREATE TABLE `active_sessions` (
  `session_id` varchar(128) NOT NULL,
  `user_id` int(11) NOT NULL,
  `ip_address` varchar(45) NOT NULL,
  `user_agent` varchar(255) DEFAULT NULL,
  `login_time` datetime DEFAULT current_timestamp(),
  `last_activity` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Table structure for table `actual_expenditures`
--

CREATE TABLE `actual_expenditures` (
  `aej_id` bigint(20) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `entry_date` date NOT NULL DEFAULT curdate(),
  `status` enum('DRAFT','POSTED_LOCKED','REVERSED') NOT NULL DEFAULT 'DRAFT',
  `posted_by_user_id` int(11) DEFAULT NULL,
  `posted_at` datetime DEFAULT NULL,
  `notes` text DEFAULT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `actual_expenditure_lines`
--

CREATE TABLE `actual_expenditure_lines` (
  `line_id` bigint(20) NOT NULL,
  `aej_id` bigint(20) NOT NULL,
  `supplier_id` varchar(20) DEFAULT NULL,
  `dict_code` varchar(40) NOT NULL,
  `description` varchar(255) NOT NULL,
  `doc_reference` varchar(100) DEFAULT NULL,
  `qty` decimal(12,2) NOT NULL DEFAULT 1.00,
  `unit_price_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `total_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `evidence_ids` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`evidence_ids`)),
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `admin_dashboard_kpis`
--

CREATE TABLE `admin_dashboard_kpis` (
  `kpi_id` bigint(20) UNSIGNED NOT NULL,
  `scope_role` varchar(30) NOT NULL DEFAULT 'ADMIN',
  `kpi_key` varchar(60) NOT NULL,
  `title` varchar(80) NOT NULL,
  `value_text` varchar(40) NOT NULL,
  `icon_class` varchar(120) NOT NULL,
  `theme_class` varchar(60) NOT NULL,
  `bg_class` varchar(60) NOT NULL,
  `display_order` int(11) NOT NULL DEFAULT 0,
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `admin_pending_tasks`
--

CREATE TABLE `admin_pending_tasks` (
  `task_id` bigint(20) UNSIGNED NOT NULL,
  `scope_role` varchar(30) NOT NULL DEFAULT 'ADMIN',
  `time_label` varchar(20) NOT NULL,
  `requestor_name` varchar(120) NOT NULL,
  `requestor_initials` varchar(8) NOT NULL,
  `requestor_badge_class` varchar(60) NOT NULL,
  `task_html` varchar(500) NOT NULL,
  `action_type` enum('LINK','BUTTON') NOT NULL DEFAULT 'BUTTON',
  `action_label` varchar(60) NOT NULL,
  `action_url` varchar(255) DEFAULT NULL,
  `action_btn_class` varchar(120) NOT NULL DEFAULT 'btn btn-sm btn-outline-dark py-0 px-3',
  `status` enum('PENDING','DONE','CANCELLED') NOT NULL DEFAULT 'PENDING',
  `display_order` int(11) NOT NULL DEFAULT 0,
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `admin_system_activity`
--

CREATE TABLE `admin_system_activity` (
  `activity_id` bigint(20) UNSIGNED NOT NULL,
  `scope_role` varchar(30) NOT NULL DEFAULT 'ADMIN',
  `time_label` varchar(20) NOT NULL,
  `title` varchar(120) NOT NULL,
  `message` varchar(500) NOT NULL,
  `icon_class` varchar(120) NOT NULL,
  `tone_class` varchar(60) NOT NULL,
  `tone_bg_class` varchar(80) NOT NULL,
  `display_order` int(11) NOT NULL DEFAULT 0,
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `admin_system_heartbeat`
--

CREATE TABLE `admin_system_heartbeat` (
  `heartbeat_id` bigint(20) UNSIGNED NOT NULL,
  `scope_role` varchar(30) NOT NULL DEFAULT 'ADMIN',
  `status` enum('ONLINE','OFFLINE','DEGRADED') NOT NULL DEFAULT 'ONLINE',
  `label` varchar(40) NOT NULL DEFAULT 'System Heartbeat',
  `icon_class` varchar(120) NOT NULL DEFAULT 'fa-solid fa-circle-check',
  `tone_class` varchar(60) NOT NULL DEFAULT 'text-success',
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `admin_tasks`
--

CREATE TABLE `admin_tasks` (
  `task_id` bigint(20) NOT NULL,
  `requestor_id` int(11) NOT NULL COMMENT 'User requesting the action',
  `task_type` enum('PASSWORD_RESET','ROLE_ELEVATION','USER_PROVISIONING','CONFIG_REVIEW') NOT NULL,
  `description` text NOT NULL,
  `status` enum('PENDING','APPROVED','REJECTED') DEFAULT 'PENDING',
  `created_at` datetime DEFAULT current_timestamp(),
  `resolved_at` datetime DEFAULT NULL,
  `resolved_by` int(11) DEFAULT NULL COMMENT 'Admin User ID'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `attendance_corrections`
--

CREATE TABLE `attendance_corrections` (
  `id` int(11) NOT NULL,
  `employee_id` varchar(20) NOT NULL,
  `date` date NOT NULL,
  `proposed_clock_in` time DEFAULT NULL,
  `proposed_clock_out` time DEFAULT NULL,
  `reason` text NOT NULL,
  `requested_by_user_id` int(11) NOT NULL,
  `status` enum('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
  `reviewed_by_user_id` int(11) DEFAULT NULL,
  `reviewed_at` datetime DEFAULT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `attendance_logs`
--

CREATE TABLE `attendance_logs` (
  `id` int(11) NOT NULL,
  `user_id` int(11) NOT NULL,
  `date` date NOT NULL,
  `clock_in` datetime NOT NULL,
  `clock_out` datetime DEFAULT NULL,
  `duration_minutes` int(11) DEFAULT 0,
  `location_in` varchar(100) DEFAULT NULL,
  `ip_in` varchar(45) DEFAULT NULL,
  `user_agent_in` varchar(255) DEFAULT NULL,
  `device_in` varchar(40) DEFAULT NULL,
  `location_out` varchar(100) DEFAULT NULL,
  `ip_out` varchar(45) DEFAULT NULL,
  `user_agent_out` varchar(255) DEFAULT NULL,
  `device_out` varchar(40) DEFAULT NULL,
  `status` enum('OPEN','CLOSED','AUTO_CLOSED') NOT NULL DEFAULT 'OPEN',
  `created_at` datetime DEFAULT current_timestamp(),
  `updated_at` datetime DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `attendance_logs`
--

INSERT INTO `attendance_logs` (`id`, `user_id`, `date`, `clock_in`, `clock_out`, `duration_minutes`, `location_in`, `ip_in`, `user_agent_in`, `device_in`, `location_out`, `ip_out`, `user_agent_out`, `device_out`, `status`, `created_at`, `updated_at`) VALUES
(4, 4, '2026-01-01', '2026-01-01 14:20:44', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-01 14:20:44', '2026-01-01 14:20:44'),
(5, 4, '2026-01-02', '2026-01-02 00:48:35', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-02 00:48:35', '2026-01-02 00:48:35'),
(6, 4, '2026-01-03', '2026-01-03 18:03:35', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-03 18:03:35', '2026-01-03 18:03:35'),
(7, 4, '2026-01-04', '2026-01-04 00:19:00', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-04 00:19:00', '2026-01-04 00:19:00'),
(8, 23, '2026-01-04', '2026-01-04 23:03:52', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-04 23:03:52', '2026-01-04 23:03:52'),
(9, 24, '2026-01-05', '2026-01-05 04:00:54', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-05 04:00:54', '2026-01-05 04:00:54'),
(10, 4, '2026-01-05', '2026-01-05 13:18:57', '2026-01-05 17:46:31', 267, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', 'CLOSED', '2026-01-05 13:18:57', '2026-01-05 17:46:31'),
(11, 25, '2026-01-05', '2026-01-05 13:44:06', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-05 13:44:06', '2026-01-05 13:44:06'),
(12, 4, '2026-01-06', '2026-01-06 02:24:09', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-06 02:24:09', '2026-01-06 02:24:09'),
(13, 4, '2026-01-07', '2026-01-07 06:06:15', '2026-01-07 06:06:31', 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', 'CLOSED', '2026-01-07 06:06:15', '2026-01-07 06:06:31'),
(14, 25, '2026-01-07', '2026-01-07 19:50:31', '2026-01-07 21:35:55', 105, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', 'CLOSED', '2026-01-07 19:50:31', '2026-01-07 21:35:55'),
(15, 24, '2026-01-07', '2026-01-07 21:16:23', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-07 21:16:23', '2026-01-07 21:16:23'),
(16, 4, '2026-01-08', '2026-01-08 17:12:57', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-08 17:12:57', '2026-01-08 17:12:57'),
(17, 4, '2026-01-09', '2026-01-09 11:20:32', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-09 11:20:32', '2026-01-09 11:20:32'),
(18, 39, '2026-01-10', '2026-01-10 08:28:36', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-10 08:28:36', '2026-01-10 08:28:36'),
(19, 4, '2026-01-10', '2026-01-10 12:49:51', '2026-01-10 14:59:19', 129, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', 'CLOSED', '2026-01-10 12:49:51', '2026-01-10 14:59:19'),
(20, 25, '2026-01-10', '2026-01-10 14:53:33', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-10 14:53:33', '2026-01-10 14:53:33'),
(21, 4, '2026-01-11', '2026-01-11 07:39:36', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-11 07:39:36', '2026-01-11 07:39:36'),
(22, 4, '2026-01-12', '2026-01-12 15:57:07', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-01-12 15:57:07', '2026-01-12 15:57:07'),
(23, 4, '2026-02-19', '2026-02-19 19:53:12', NULL, 0, NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36', 'DESKTOP', NULL, NULL, NULL, NULL, 'OPEN', '2026-02-19 19:53:12', '2026-02-19 19:53:12');

-- --------------------------------------------------------

--
-- Table structure for table `audit_log`
--

CREATE TABLE `audit_log` (
  `log_id` bigint(20) UNSIGNED NOT NULL,
  `action_type` varchar(50) NOT NULL,
  `user_id` int(11) DEFAULT NULL,
  `details` text DEFAULT NULL,
  `ip_address` varchar(45) DEFAULT NULL,
  `severity` enum('INFO','WARNING','CRITICAL','SUCCESS') DEFAULT 'INFO',
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `audit_logs`
--

CREATE TABLE `audit_logs` (
  `log_id` bigint(20) NOT NULL,
  `action_type` varchar(50) NOT NULL COMMENT 'USER_PROVISIONED, LOGIN_FAILED, BACKUP_COMPLETE, CONFIG_CHANGE',
  `user_id` int(11) DEFAULT NULL COMMENT 'NULL if System Action',
  `details` text NOT NULL,
  `ip_address` varchar(45) DEFAULT NULL,
  `severity` enum('INFO','WARNING','CRITICAL','SUCCESS') DEFAULT 'INFO',
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `auth_password_resets`
--

CREATE TABLE `auth_password_resets` (
  `id` int(11) NOT NULL,
  `user_id` int(11) NOT NULL,
  `token_hash` varchar(255) NOT NULL,
  `purpose` enum('RESET','SET_PASSWORD') NOT NULL DEFAULT 'RESET',
  `expires_at` datetime NOT NULL,
  `used_at` datetime DEFAULT NULL,
  `requested_ip` varchar(45) DEFAULT NULL,
  `requested_ua` varchar(255) DEFAULT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `auth_remember_tokens`
--

CREATE TABLE `auth_remember_tokens` (
  `id` int(11) NOT NULL,
  `user_id` int(11) NOT NULL,
  `selector` char(24) NOT NULL,
  `validator_hash` varchar(255) NOT NULL,
  `expires_at` datetime NOT NULL,
  `revoked_at` datetime DEFAULT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `cash_request_lines`
--

CREATE TABLE `cash_request_lines` (
  `line_id` bigint(20) UNSIGNED NOT NULL,
  `pr_id` varchar(30) NOT NULL,
  `line_code` varchar(20) DEFAULT NULL,
  `line_desc` varchar(255) NOT NULL,
  `qty` decimal(18,2) NOT NULL DEFAULT 1.00,
  `unit_price` decimal(18,2) NOT NULL DEFAULT 0.00,
  `vat_rate` decimal(8,2) NOT NULL DEFAULT 0.00,
  `line_total` decimal(18,2) NOT NULL DEFAULT 0.00,
  `justification_required` tinyint(1) DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `cash_request_lines`
--

INSERT INTO `cash_request_lines` (`line_id`, `pr_id`, `line_code`, `line_desc`, `qty`, `unit_price`, `vat_rate`, `line_total`, `justification_required`) VALUES
(2, 'SLAS-PR-20260104-0001', '12222', 'kjskauifhs', 1.00, 20.00, 11.93, 22.39, 0),
(3, 'SLAS-PR-20260104-0002', '1224', '12', 1.00, 20.00, 2.00, 20.40, 0),
(4, 'SLAS-PR-20260104-0003', '110', 'general', 21.00, 20.00, 20.00, 504.00, 0),
(5, 'SLAS-PR-20260104-0004', 'ghj', 'jvvhjvugu', 88771.00, 77788.00, 0.00, 6905318548.00, 1),
(6, 'SLAS-PR-20260104-0005', 'jklbjlnjk', 'jjknkj', 1.00, 20.00, 89.00, 37.80, 0),
(10, 'SLAS-PR-20260104-0006', 'hiuhiuh', 'bkj', 2.00, 80.00, 0.00, 160.00, 0),
(11, 'SLAS-PR-20260108-0001', '65', 'hello', 14.00, 12.00, 10.00, 184.80, 0);

-- --------------------------------------------------------

--
-- Table structure for table `cash_request_master`
--

CREATE TABLE `cash_request_master` (
  `pr_id` varchar(30) NOT NULL,
  `category` enum('OPS','OVH') NOT NULL DEFAULT 'OPS',
  `disburse_method` enum('CASH','BANK','CHEQUE','MOMO') NOT NULL DEFAULT 'CASH',
  `ops_file_ref` varchar(30) DEFAULT NULL,
  `client_id` varchar(20) DEFAULT NULL,
  `sea_bl` varchar(50) DEFAULT NULL,
  `beneficiary` varchar(200) NOT NULL,
  `remarks` text DEFAULT NULL,
  `amount_total` decimal(18,2) NOT NULL DEFAULT 0.00,
  `status` enum('DRAFT','SUBMITTED','VALIDATED','REJECTED','PARTIALLY_DISBURSED','DISBURSED') NOT NULL DEFAULT 'DRAFT',
  `created_by` varchar(20) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_by` varchar(20) DEFAULT NULL,
  `updated_at` datetime DEFAULT NULL,
  `validated_by` varchar(20) DEFAULT NULL,
  `validated_at` datetime DEFAULT NULL,
  `disbursed_time` varchar(255) NOT NULL,
  `approved_by` varchar(80) NOT NULL,
  `approved_at` varchar(20) NOT NULL,
  `rejected_by` varchar(20) DEFAULT NULL,
  `rejected_at` datetime DEFAULT NULL,
  `disbursed_total` decimal(18,2) NOT NULL DEFAULT 0.00,
  `cost_center` varchar(50) DEFAULT NULL,
  `overhead_justification` text DEFAULT NULL,
  `bank_name` varchar(100) DEFAULT NULL,
  `account_number` varchar(50) DEFAULT NULL,
  `account_name` varchar(100) DEFAULT NULL,
  `momo_number` varchar(30) DEFAULT NULL,
  `cheque_number` varchar(50) DEFAULT NULL,
  `momo_name` varchar(120) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `cash_request_master`
--

INSERT INTO `cash_request_master` (`pr_id`, `category`, `disburse_method`, `ops_file_ref`, `client_id`, `sea_bl`, `beneficiary`, `remarks`, `amount_total`, `status`, `created_by`, `created_at`, `updated_by`, `updated_at`, `validated_by`, `validated_at`, `disbursed_time`, `approved_by`, `approved_at`, `rejected_by`, `rejected_at`, `disbursed_total`, `cost_center`, `overhead_justification`, `bank_name`, `account_number`, `account_name`, `momo_number`, `cheque_number`, `momo_name`) VALUES
('SLAS-PR-20260104-0001', 'OPS', 'CASH', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'John Blinks', '', 22.39, 'SUBMITTED', 'SL-002', '2026-01-04 16:04:32', 'SL-002', '2026-01-04 16:04:34', NULL, NULL, '', '', '', NULL, NULL, 0.00, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('SLAS-PR-20260104-0002', 'OPS', 'BANK', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'John Blinks', '', 20.40, 'VALIDATED', 'SL-002', '2026-01-04 16:26:16', 'SL-002', '2026-01-04 18:12:45', 'SL-002', '2026-01-04 18:12:45', '', '', '', NULL, NULL, 0.00, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('SLAS-PR-20260104-0003', 'OVH', 'BANK', '', '', '', 'John Blinks', 'Hello', 504.00, 'DRAFT', 'SL-002', '2026-01-04 17:43:47', NULL, NULL, NULL, NULL, '', '', '', NULL, NULL, 0.00, 'GENERAL_SERVICES', 'Hello', 'Access', '97686498', 'Ken', '', '', NULL),
('SLAS-PR-20260104-0004', 'OPS', 'CHEQUE', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'yguky', '', 6905318548.00, 'DRAFT', 'SL-002', '2026-01-04 18:30:01', NULL, NULL, NULL, NULL, '', '', '', NULL, NULL, 0.00, '', '', '', '', '', '', 'y89y87', ''),
('SLAS-PR-20260104-0005', 'OPS', 'CASH', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'John Blinks', '', 37.80, 'REJECTED', 'SL-002', '2026-01-04 18:30:52', 'SL-002', '2026-01-04 18:31:00', NULL, NULL, '', '', '', 'SL-002', '2026-01-04 18:31:00', 0.00, '', '', '', '', '', '', '', ''),
('SLAS-PR-20260104-0006', 'OPS', 'CHEQUE', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'hj', '', 160.00, 'SUBMITTED', 'SL-002', '2026-01-04 18:35:33', 'SL-002', '2026-01-04 18:35:40', NULL, NULL, '', '', '', 'SL-002', '2026-01-04 18:35:38', 0.00, '', '', '', '', '', '', 'y89y87', ''),
('SLAS-PR-20260108-0001', 'OPS', 'BANK', 'SL4213483SM', 'SLAS-CL-000001', '292837', 'gtyuji', '', 184.80, 'SUBMITTED', 'SL-002', '2026-01-08 03:28:41', 'SL-002', '2026-01-08 03:28:41', NULL, NULL, '', '', '', NULL, NULL, 0.00, '', '', 'hrllo', '0989776', 'Abigail', '', '', '');

-- --------------------------------------------------------

--
-- Table structure for table `cash_request_payments`
--

CREATE TABLE `cash_request_payments` (
  `pay_id` bigint(20) UNSIGNED NOT NULL,
  `pr_id` varchar(30) NOT NULL,
  `paid_amount` decimal(18,2) NOT NULL,
  `paid_by` varchar(20) NOT NULL,
  `paid_at` datetime NOT NULL DEFAULT current_timestamp(),
  `note` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `client_documents`
--

CREATE TABLE `client_documents` (
  `id` int(11) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `document_type` varchar(50) NOT NULL,
  `storage_mode` enum('DIGITAL','PHYSICAL') NOT NULL,
  `file_path` varchar(255) DEFAULT NULL,
  `archive_ref` varchar(100) DEFAULT NULL,
  `uploaded_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `client_master`
--

CREATE TABLE `client_master` (
  `client_id` varchar(20) NOT NULL,
  `client_name` varchar(150) NOT NULL,
  `client_type` enum('SHIPPER','CONSIGNEE','BOTH','BUSINESS_PARTNER') NOT NULL DEFAULT 'BOTH',
  `contact_person` varchar(100) NOT NULL,
  `contact_email` varchar(100) NOT NULL,
  `contact_phone` varchar(50) NOT NULL,
  `niu` varchar(50) NOT NULL,
  `rccm` varchar(50) DEFAULT NULL,
  `address` text NOT NULL,
  `country` varchar(50) NOT NULL DEFAULT 'Cameroon',
  `payment_terms_days` int(11) DEFAULT 30,
  `credit_limit` decimal(15,2) DEFAULT NULL,
  `kyc_doc_name` varchar(100) DEFAULT NULL,
  `kyc_doc_mode` enum('DIGITAL','PHYSICAL') DEFAULT NULL,
  `kyc_file_path` varchar(255) DEFAULT NULL,
  `kyc_archive_ref` varchar(100) DEFAULT NULL,
  `cached_receivables` decimal(15,2) DEFAULT 0.00,
  `status` enum('ACTIVE','DEACTIVATED') NOT NULL DEFAULT 'ACTIVE',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `client_master`
--

INSERT INTO `client_master` (`client_id`, `client_name`, `client_type`, `contact_person`, `contact_email`, `contact_phone`, `niu`, `rccm`, `address`, `country`, `payment_terms_days`, `credit_limit`, `kyc_doc_name`, `kyc_doc_mode`, `kyc_file_path`, `kyc_archive_ref`, `cached_receivables`, `status`, `created_at`, `updated_at`) VALUES
('SLAS-CL-0001301', 'hkcjscja', 'SHIPPER', 'DHsydsuj', '43sgjs@dhs.dh', '7696898', '4343434', '434', 'dsbcjscj', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-12 18:20:22', '2026-01-12 18:20:22');

-- --------------------------------------------------------

--
-- Table structure for table `client_masters`
--

CREATE TABLE `client_masters` (
  `client_id` varchar(20) NOT NULL,
  `client_name` varchar(150) NOT NULL,
  `client_type` enum('SHIPPER','CONSIGNEE','BOTH','BUSINESS_PARTNER') NOT NULL DEFAULT 'BOTH',
  `contact_person` varchar(100) NOT NULL,
  `contact_email` varchar(100) NOT NULL,
  `contact_phone` varchar(50) NOT NULL,
  `niu` varchar(50) NOT NULL,
  `rccm` varchar(50) DEFAULT NULL,
  `address` text NOT NULL,
  `country` varchar(50) NOT NULL DEFAULT 'Cameroon',
  `payment_terms_days` int(11) DEFAULT 30,
  `credit_limit` decimal(15,2) DEFAULT NULL,
  `kyc_doc_name` varchar(100) DEFAULT NULL,
  `kyc_doc_mode` enum('DIGITAL','PHYSICAL') DEFAULT NULL,
  `kyc_file_path` varchar(255) DEFAULT NULL,
  `kyc_archive_ref` varchar(100) DEFAULT NULL,
  `cached_receivables` decimal(15,2) DEFAULT 0.00,
  `status` enum('ACTIVE','DEACTIVATED') NOT NULL DEFAULT 'ACTIVE',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `client_masters`
--

INSERT INTO `client_masters` (`client_id`, `client_name`, `client_type`, `contact_person`, `contact_email`, `contact_phone`, `niu`, `rccm`, `address`, `country`, `payment_terms_days`, `credit_limit`, `kyc_doc_name`, `kyc_doc_mode`, `kyc_file_path`, `kyc_archive_ref`, `cached_receivables`, `status`, `created_at`, `updated_at`) VALUES
('SLAS-CL-000001', 'hello', 'SHIPPER', 'hello', 'hello@gmail.com', '900999', '98888', 'jjk099', 'hello', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-01 22:16:59', '2026-01-01 22:16:59'),
('SLAS-CL-000002', 'hello', 'SHIPPER', 'hello', 'hello@gmail.com', '0900000', '567890', '67890', 'hello', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-01 22:27:51', '2026-01-01 22:27:51'),
('SLAS-CL-000003', 'Jane', 'SHIPPER', 'Jude', 'dnsj@gmail.com', '091111', '098', '8', 'hyusauc', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-01 22:31:01', '2026-01-01 22:31:01'),
('SLAS-CL-0001301', 'Anthonyp', 'SHIPPER', 'dfghj', 'werty@gmail.com', 'sdfgh', '3456789', '1212121212', 'wertyhj', 'Cameroon', 30, 9000.00, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 09:24:02', '2026-01-07 09:24:02'),
('SLAS-CL-0001302', 'Gredna Logistics', 'BOTH', 'John Kennedy', 'john.kenndy@grednalogistics.com', '002376777625368', '023928392-3209', 'RC/DLA/2935pip292', '1040, Ave Charles de Gaulle', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 09:07:15', '2026-01-07 09:25:26'),
('SLAS-CL-0001303', 'oasjsdjio', 'SHIPPER', ';laksda;slk', 'kk_lsakdladska@gmail.com', ';ksald;slka;askdl', ';adlkasd;asldk;as', 'oksl;das;dl', ';alkda;sdalskd;', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 10:21:57', '2026-01-07 10:21:57'),
('SLAS-CL-0001304', 'Anthonyp', 'SHIPPER', 'hello', 'tbi@gmail.com', '0900000', '67777', '888888', 'hrllo', 'Cameroon', 30, 20000.00, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 10:44:49', '2026-01-07 10:44:49'),
('SLAS-CL-0001305', 'Anthonyp', 'SHIPPER', 'Tboi', 'tbi@gmail.com', '09000000', 'hello', '1212121212', 'Hello', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 11:23:51', '2026-01-07 11:23:51'),
('SLAS-CL-0001306', 'xcdfghj', 'SHIPPER', 'Tboi', 'sdfghj@gmd.cjj', '09000000', 'hhhhh', '1212121212', 'jkjaja', 'Cameroon', 30, 6000.00, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 11:24:37', '2026-01-07 11:24:37'),
('SLAS-CL-0001307', 'sdk', 'SHIPPER', 'saa', 'csa@ds.g', '45678', '5678', '6789', 'aca', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 11:54:32', '2026-01-07 11:54:32'),
('SLAS-CL-0001308', 'hello', 'SHIPPER', 'poapds;dm;', 'aty@gmail.cm', 'ipjq;lasd;l', 'hellp', 'ewew', 'oadpadsp', 'Cameroon', 30, NULL, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-07 12:02:04', '2026-01-07 12:02:04'),
('SLAS-CL-0001309', 'HELLO', 'SHIPPER', 'aKHABUE', 'KWM@msk.sl', '0912235435', '7887', 'HHJ', 'JKSDJ', 'Cameroon', 30, 99.00, NULL, NULL, NULL, NULL, 0.00, 'ACTIVE', '2026-01-10 14:34:59', '2026-01-10 14:34:59');

-- --------------------------------------------------------

--
-- Table structure for table `collections_reminders`
--

CREATE TABLE `collections_reminders` (
  `reminder_id` bigint(20) NOT NULL,
  `invoice_id` bigint(20) NOT NULL,
  `reminder_stage` enum('FIRST','SECOND','FINAL','ESCALATION') NOT NULL,
  `scheduled_for` datetime NOT NULL,
  `sent_at` datetime DEFAULT NULL,
  `status` enum('PENDING','SENT','CANCELLED') NOT NULL DEFAULT 'PENDING',
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `contact_enquires`
--

CREATE TABLE `contact_enquires` (
  `enquiry_id` char(36) NOT NULL,
  `full_name` varchar(150) NOT NULL,
  `company_name` varchar(150) DEFAULT NULL,
  `email` varchar(150) NOT NULL,
  `phone` varchar(50) DEFAULT NULL,
  `enquiry_type` enum('GENERAL_ENQUIRY','PARTNERSHIP','CAREERS') NOT NULL DEFAULT 'GENERAL_ENQUIRY',
  `message` text NOT NULL,
  `status` enum('NEW','READ','RESPONDED','CLOSED') NOT NULL DEFAULT 'NEW',
  `internal_notes` text DEFAULT NULL,
  `submission_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `contact_enquires`
--

INSERT INTO `contact_enquires` (`enquiry_id`, `full_name`, `company_name`, `email`, `phone`, `enquiry_type`, `message`, `status`, `internal_notes`, `submission_datetime`, `updated_at`) VALUES
('20111112-eb2d-11f0-9a67-283a4d84ca62', 'John Peter', NULL, 'christianaanderson013@gmail.com', '0900000', 'GENERAL_ENQUIRY', 'j', 'NEW', NULL, '2026-01-06 19:25:44', NULL),
('bc77b6ec-eb29-11f0-9a67-283a4d84ca62', 'John Peter', NULL, 'christianaanderson013@gmail.com', '0900000', 'GENERAL_ENQUIRY', 'h', 'NEW', NULL, '2026-01-06 19:01:29', NULL),
('e756760c-eb2a-11f0-9a67-283a4d84ca62', 'John Doe', NULL, 'afolayanisrael69@gmail.com', '0900000', 'GENERAL_ENQUIRY', 'helko', 'NEW', NULL, '2026-01-06 19:09:50', NULL);

-- --------------------------------------------------------

--
-- Table structure for table `contact_enquiries`
--

CREATE TABLE `contact_enquiries` (
  `enquiry_id` char(36) NOT NULL,
  `full_name` varchar(150) NOT NULL,
  `company_name` varchar(150) DEFAULT NULL,
  `email` varchar(150) NOT NULL,
  `phone` varchar(50) DEFAULT NULL,
  `enquiry_type` enum('GENERAL_ENQUIRY','PARTNERSHIP','CAREERS','MEDIA','INVESTOR_RELATIONS','SERVICE_FEEDBACK') NOT NULL DEFAULT 'GENERAL_ENQUIRY',
  `message` text NOT NULL,
  `status` enum('NEW','READ','RESPONDED','CLOSED') NOT NULL DEFAULT 'NEW',
  `internal_notes` text DEFAULT NULL,
  `submission_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `contact_enquiries`
--

INSERT INTO `contact_enquiries` (`enquiry_id`, `full_name`, `company_name`, `email`, `phone`, `enquiry_type`, `message`, `status`, `internal_notes`, `submission_datetime`, `updated_at`) VALUES
('19935a8e-e871-11f0-ada1-283a4d84ca62', 'Jane Smith', 'ABC Ltd', 'jane.smith@example.com', '+237612345678', 'GENERAL_ENQUIRY', 'Need clarification on inland delivery rates to Yaoundé.', 'READ', '', '2026-01-03 07:54:43', '2026-01-05 05:31:02'),
('19942c03-e871-11f0-ada1-283a4d84ca62', 'Ahmed Diallo', 'Logistics Co', 'ahmed.diallo@example.com', '+237698765432', 'PARTNERSHIP', 'Interested in becoming a transport partner for the North region.', 'READ', NULL, '2026-01-03 07:54:43', '2026-01-03 07:54:43'),
('30039750-4e42-4d6c-ae06-c123aec652ce', 'John Peter', NULL, 'marybrown9998@gmail.com', '0900000', 'GENERAL_ENQUIRY', 'h', 'NEW', NULL, '2026-01-06 05:03:58', '2026-01-06 05:03:58');

-- --------------------------------------------------------

--
-- Table structure for table `costing_doc_sequences`
--

CREATE TABLE `costing_doc_sequences` (
  `seq_name` varchar(50) NOT NULL,
  `next_val` bigint(20) NOT NULL DEFAULT 1,
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `costing_doc_sequences`
--

INSERT INTO `costing_doc_sequences` (`seq_name`, `next_val`, `updated_at`) VALUES
('COSTING_REF', 1401, '2026-01-08 13:45:47');

-- --------------------------------------------------------

--
-- Table structure for table `costing_line`
--

CREATE TABLE `costing_line` (
  `costing_line_id` char(36) NOT NULL,
  `costing_id` char(36) NOT NULL,
  `line_no` int(11) NOT NULL,
  `item_code` varchar(50) DEFAULT NULL,
  `item_description` varchar(255) DEFAULT NULL,
  `qty` decimal(12,3) NOT NULL DEFAULT 1.000,
  `unit_cost` decimal(18,4) NOT NULL DEFAULT 0.0000,
  `vat_applicable` tinyint(1) NOT NULL DEFAULT 1,
  `vat_rate` decimal(6,4) NOT NULL DEFAULT 0.1925,
  `total_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_vat` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `costing_line`
--

INSERT INTO `costing_line` (`costing_line_id`, `costing_id`, `line_no`, `item_code`, `item_description`, `qty`, `unit_cost`, `vat_applicable`, `vat_rate`, `total_ht`, `total_vat`, `total_ttc`, `created_at`) VALUES
('11fcb15c-903e-4d47-af99-88430d6acc6b', 'a8a504a6-2546-4fb6-83db-993244048ba6', 1, '12334', 'Request for 10 more containers', 1.000, 5000.0000, 1, 0.1925, 100000.00, 2000.00, 1002000.00, '2026-01-09 10:28:37'),
('1b5f840b-fd76-498e-853e-f309d34672e0', '98adc938-ac9e-4f28-a723-a295d319dd77', 1, '', '', 1.000, 0.0000, 1, 0.1925, 0.00, 0.00, 0.00, '2026-01-08 17:06:25'),
('1e39c6d6-78e6-4f2f-af34-af92da3d20b9', '17e581d2-e757-472a-ae24-20bb92162b7d', 1, '', '', 1.000, 0.0000, 1, 0.1925, 0.00, 0.00, 0.00, '2026-01-08 16:32:21'),
('25b18dc7-fefc-4663-8b07-cab29c29c78e', 'cc54382d-b7b5-4ff2-ba6a-ebb37c4263c4', 1, '', '', 1.000, 0.0000, 1, 0.1925, 0.00, 0.00, 0.00, '2026-01-09 09:37:55'),
('2cddc135-c588-4482-9779-11391b89fe49', '4d49b433-c88b-4424-a79f-d64552b5f5d5', 1, '9090', 'kk', 1.000, 9.0000, 1, 0.1925, 9.00, 1.73, 10.73, '2026-01-09 08:34:02'),
('356d7a4d-08df-4929-9cb4-5860f7acaac1', '55b812d4-24b4-4aa4-aafa-b347fd73a0a0', 1, '', '', 1.000, 0.0000, 1, 0.1925, 0.00, 0.00, 0.00, '2026-01-08 16:31:57'),
('d8dea8e0-7fdc-4085-86ff-1fa9e34f09ec', 'd96b6928-0c89-4d7d-bb47-568a5e64ca70', 2, '7886', 'jkjkj', 10.000, 90.0000, 1, 0.1925, 900.00, 173.25, 1073.25, '2026-01-09 10:10:24'),
('f1a383fc-74ab-405f-a83e-a4d786bf1361', 'da878ebf-adc0-4183-ae26-82132848308e', 1, 'jhgj', 'kj', 71.000, 200.0000, 1, 0.1925, 14200.00, 2733.50, 16933.50, '2026-01-08 16:49:02'),
('fc27c8c9-1f27-4638-b5c2-15c2b65e1b4f', 'd96b6928-0c89-4d7d-bb47-568a5e64ca70', 1, '67654', 'heklo', 10.000, 60.0000, 1, 0.1925, 600.00, 115.50, 715.50, '2026-01-09 10:10:24');

-- --------------------------------------------------------

--
-- Table structure for table `costing_master`
--

CREATE TABLE `costing_master` (
  `costing_id` char(36) NOT NULL,
  `costing_ref` varchar(25) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `client_name_cached` varchar(150) NOT NULL,
  `client_bill_to` varchar(150) DEFAULT NULL,
  `service_type` varchar(60) NOT NULL,
  `service_territory` varchar(50) DEFAULT NULL,
  `costing_date` date NOT NULL,
  `remarks` text DEFAULT NULL,
  `currency` char(3) NOT NULL DEFAULT 'XAF',
  `exchange_rate_to_xaf` decimal(18,6) NOT NULL DEFAULT 1.000000,
  `total_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_vat` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `status` enum('DRAFT','SUBMITTED_FOR_VALIDATION','VALIDATED','SUBMITTED_FOR_APPROVAL','APPROVED_LOCKED','REJECTED') NOT NULL DEFAULT 'DRAFT',
  `locked_at` datetime DEFAULT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `validated_by_user_id` int(11) DEFAULT NULL,
  `validated_at` datetime DEFAULT NULL,
  `validator_employee_id` varchar(20) DEFAULT NULL,
  `validator_assigned_at` datetime DEFAULT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL,
  `approved_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `costing_master`
--

INSERT INTO `costing_master` (`costing_id`, `costing_ref`, `operations_file_reference`, `client_id`, `client_name_cached`, `client_bill_to`, `service_type`, `service_territory`, `costing_date`, `remarks`, `currency`, `exchange_rate_to_xaf`, `total_ht`, `total_vat`, `total_ttc`, `status`, `locked_at`, `created_by_user_id`, `created_at`, `updated_at`, `validated_by_user_id`, `validated_at`, `validator_employee_id`, `validator_assigned_at`, `approved_by_user_id`, `approved_at`) VALUES
('17e581d2-e757-472a-ae24-20bb92162b7d', 'SLAS-COST-0001403', 'SL3475926IT', 'SLAS-CL-0001301', 'Anthonyp', NULL, 'INLAND_TRANSPORTATION', 'INTERNATIONAL_IMPORT', '2026-01-08', '', 'XAF', 1.000000, 0.00, 0.00, 0.00, 'APPROVED_LOCKED', NULL, 4, '2026-01-08 16:32:21', '2026-01-08 18:37:12', NULL, NULL, NULL, NULL, NULL, NULL),
('4d49b433-c88b-4424-a79f-d64552b5f5d5', 'SLAS-COST-0001406', 'SL3475926IT', 'SLAS-CL-0001301', 'Anthonyp', NULL, 'INLAND_TRANSPORTATION', 'INTERNATIONAL_IMPORT', '2026-01-09', 'none', 'XAF', 1.000000, 9.00, 1.73, 10.73, 'SUBMITTED_FOR_VALIDATION', NULL, 4, '2026-01-09 08:34:02', '2026-01-09 08:34:04', NULL, NULL, NULL, NULL, NULL, NULL),
('55b812d4-24b4-4aa4-aafa-b347fd73a0a0', 'SLAS-COST-0001402', 'SL6532434WH', 'SLAS-CL-0001303', 'oasjsdjio', NULL, 'WAREHOUSING', 'TRANSIT_HINTERLAND', '2026-01-08', '', 'XAF', 1.000000, 0.00, 0.00, 0.00, 'SUBMITTED_FOR_VALIDATION', NULL, 4, '2026-01-08 16:31:57', '2026-01-08 16:49:47', NULL, NULL, NULL, NULL, NULL, NULL),
('607011c2-3a8e-4dc0-964c-ddde2de10b03', 'SLAS-COST-0000001', 'SL6985274IT', 'SLAS-CL-000001', 'hello', NULL, 'INLAND_TRANSPORTATION', 'DOMESTIC_INLAND', '2026-01-03', NULL, 'XAF', 1.000000, 20124.00, 3873.87, 23997.87, 'DRAFT', NULL, 4, '2026-01-03 23:15:13', '2026-01-03 23:15:13', NULL, NULL, NULL, NULL, NULL, NULL),
('98adc938-ac9e-4f28-a723-a295d319dd77', 'SLAS-COST-0001405', 'SL6532434WH', 'SLAS-CL-0001303', 'oasjsdjio', NULL, 'WAREHOUSING', 'TRANSIT_HINTERLAND', '2026-01-08', '', 'XAF', 1.000000, 0.00, 0.00, 0.00, 'SUBMITTED_FOR_VALIDATION', NULL, 4, '2026-01-08 17:06:25', '2026-01-08 17:06:30', NULL, NULL, NULL, NULL, NULL, NULL),
('a8a504a6-2546-4fb6-83db-993244048ba6', 'SLAS-COST-0001409', 'SL3144170AM', 'SLAS-CL-0001301', 'Anthonyp', NULL, 'AIR_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', '2026-01-09', '', 'XAF', 1.000000, 0.00, 0.00, 0.00, 'APPROVED_LOCKED', '2026-01-09 10:29:01', 4, '2026-01-09 10:24:50', '2026-01-09 10:29:01', 4, '2026-01-09 10:28:58', 'SL-2019138', '2026-01-09 10:24:58', 4, '2026-01-09 10:29:01'),
('cc54382d-b7b5-4ff2-ba6a-ebb37c4263c4', 'SLAS-COST-0001407', 'SL2617934EF', 'SLAS-CL-000002', 'hello', NULL, 'END_TO_END_SEA_FREIGHT', 'PORT_AIRPORT_ZONE', '2026-01-09', '', 'XAF', 1.000000, 0.00, 0.00, 0.00, 'DRAFT', NULL, 4, '2026-01-09 09:37:45', '2026-01-09 09:37:53', NULL, NULL, 'SL-2019138', '2026-01-09 09:37:53', NULL, NULL),
('d96b6928-0c89-4d7d-bb47-568a5e64ca70', 'SLAS-COST-0001408', 'SL1595994SM', 'SLAS-CL-0001304', 'Anthonyp', NULL, 'SEA_FREIGHT_IMPORT', 'DOMESTIC_INLAND', '2026-01-09', '', 'XAF', 1.000000, 1500.00, 288.75, 1788.75, 'APPROVED_LOCKED', NULL, 4, '2026-01-09 10:10:19', '2026-01-09 21:13:28', NULL, NULL, 'SL-2019138', '2026-01-09 10:10:18', NULL, NULL),
('da878ebf-adc0-4183-ae26-82132848308e', 'SLAS-COST-0001404', 'SL3475926IT', 'SLAS-CL-0001301', 'Anthonyp', NULL, 'INLAND_TRANSPORTATION', 'INTERNATIONAL_IMPORT', '2026-01-08', '', 'XAF', 1.000000, 14200.00, 2733.50, 16933.50, 'SUBMITTED_FOR_VALIDATION', NULL, 4, '2026-01-08 16:49:02', '2026-01-08 16:49:07', NULL, NULL, NULL, NULL, NULL, NULL),
('efbd3c27-433c-4253-a8c1-9ba4cbb121b2', 'SLAS-COST-0000002', 'SL9618779HT', 'SLAS-CL-0001302', 'Gredna Logistics', NULL, 'SEA_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', '2026-01-08', NULL, 'XAF', 1.000000, 8900.00, 1713.25, 10613.25, 'SUBMITTED_FOR_VALIDATION', NULL, 4, '2026-01-08 09:58:40', '2026-01-08 09:58:45', NULL, NULL, NULL, NULL, NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `cost_entries`
--

CREATE TABLE `cost_entries` (
  `entry_id` int(11) NOT NULL COMMENT 'Primary key for cost entry',
  `ledger_id` int(11) NOT NULL COMMENT 'Foreign key to cost_tracking_ledger',
  `item_name` varchar(100) NOT NULL COMMENT 'Cost item identifier (e.g., CLEARANCE, TRANSPORT)',
  `actual_cost` decimal(15,2) DEFAULT 0.00 COMMENT 'Total cost incurred (XAF)',
  `advance_received` decimal(15,2) DEFAULT 0.00 COMMENT 'Advance payment received (XAF)',
  `notes` text DEFAULT NULL COMMENT 'Optional notes about this cost item',
  `updated_at` datetime DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci COMMENT='Itemized costs and advances per operation';

--
-- Dumping data for table `cost_entries`
--

INSERT INTO `cost_entries` (`entry_id`, `ledger_id`, `item_name`, `actual_cost`, `advance_received`, `notes`, `updated_at`) VALUES
(1, 1, 'CLEARANCE', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(2, 1, 'TRANSPORT', 89.00, 0.00, NULL, '2026-01-09 17:13:58'),
(3, 1, 'ENDORSEMENT', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(4, 1, 'CAUTION', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(5, 1, 'DESTINATION FEES', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(6, 1, 'DETENTION', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(7, 1, 'DEMURRAGE', 9.00, 0.00, NULL, '2026-01-09 17:13:58'),
(8, 1, 'STORAGE', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(9, 1, 'YARD OCCUPANCANCY', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(10, 1, 'TRANSFER TO ICD', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(11, 1, 'MANIFEST RELEASE', 98998.00, 0.00, NULL, '2026-01-09 17:13:58'),
(12, 1, 'FREIGHT COST', 0.00, 0.00, NULL, '2026-01-09 17:13:58'),
(13, 2, 'CLEARANCE', 200000.00, 30000.00, NULL, '2026-01-10 18:43:26'),
(14, 2, 'TRANSPORT', 300000.00, 30000.00, NULL, '2026-01-10 18:43:26'),
(15, 2, 'ENDORSEMENT', 300000.00, 30000.00, NULL, '2026-01-10 18:43:26'),
(16, 2, 'CAUTION', 300000.00, 30000.00, NULL, '2026-01-10 18:43:26'),
(17, 2, 'DESTINATION FEES', 300000.00, 30000.00, NULL, '2026-01-10 18:43:26'),
(18, 2, 'DETENTION', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(19, 2, 'DEMURRAGE', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(20, 2, 'STORAGE', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(21, 2, 'YARD OCCUPANCANCY', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(22, 2, 'TRANSFER TO ICD', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(23, 2, 'MANIFEST RELEASE', 0.00, 0.00, NULL, '2026-01-10 18:43:26'),
(24, 2, 'FREIGHT COST', 0.00, 0.00, NULL, '2026-01-10 18:43:26');

--
-- Triggers `cost_entries`
--
DELIMITER $$
CREATE TRIGGER `trg_cost_update_ledger` AFTER UPDATE ON `cost_entries` FOR EACH ROW BEGIN
    UPDATE cost_tracking_ledger 
    SET updated_at = CURRENT_TIMESTAMP
    WHERE ledger_id = NEW.ledger_id;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `cost_tracking_ledger`
--

CREATE TABLE `cost_tracking_ledger` (
  `ledger_id` int(11) NOT NULL COMMENT 'Primary key for tracking ledger',
  `operations_file_reference` varchar(11) NOT NULL COMMENT 'Foreign key to operations_file_master.operations_file_reference',
  `manual_status` enum('AUTO','ON_HOLD') DEFAULT 'AUTO' COMMENT 'Manual override: AUTO = system-calculated, ON_HOLD = blocked',
  `created_at` datetime DEFAULT current_timestamp() COMMENT 'Record creation timestamp',
  `updated_at` datetime DEFAULT current_timestamp() ON UPDATE current_timestamp() COMMENT 'Last modification timestamp',
  `created_by_user_id` int(11) DEFAULT NULL COMMENT 'User who created this record (user_auth.user_id)',
  `updated_by_user_id` int(11) DEFAULT NULL COMMENT 'User who last updated this record'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci COMMENT='Master ledger for cost tracking per operation file';

--
-- Dumping data for table `cost_tracking_ledger`
--

INSERT INTO `cost_tracking_ledger` (`ledger_id`, `operations_file_reference`, `manual_status`, `created_at`, `updated_at`, `created_by_user_id`, `updated_by_user_id`) VALUES
(1, 'SL1595994SM', 'AUTO', '2026-01-09 17:13:58', '2026-01-09 17:13:58', 4, 4),
(2, 'SL4070001SF', 'AUTO', '2026-01-10 18:43:26', '2026-01-10 18:43:26', 4, 4);

-- --------------------------------------------------------

--
-- Table structure for table `debt_engagements`
--

CREATE TABLE `debt_engagements` (
  `engagement_id` varchar(20) NOT NULL,
  `operations_file_ref` varchar(20) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `financier_category` varchar(50) NOT NULL,
  `financier_name` varchar(100) NOT NULL,
  `principal_amount` decimal(15,2) NOT NULL DEFAULT 0.00,
  `interest_rate` decimal(5,2) DEFAULT 0.00,
  `interest_amount` decimal(15,2) DEFAULT 0.00,
  `balance_due` decimal(15,2) NOT NULL DEFAULT 0.00,
  `engagement_date` date NOT NULL,
  `due_date` date NOT NULL,
  `cleared_at` date DEFAULT NULL,
  `notes` text DEFAULT NULL,
  `status` enum('ACTIVE','CLEARED') DEFAULT 'ACTIVE',
  `created_by` int(11) NOT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `debt_repayments`
--

CREATE TABLE `debt_repayments` (
  `repayment_id` int(11) NOT NULL,
  `engagement_id` varchar(20) NOT NULL,
  `amount_paid` decimal(15,2) NOT NULL,
  `payment_date` date NOT NULL,
  `created_by` int(11) NOT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `document_line_link`
--

CREATE TABLE `document_line_link` (
  `link_id` bigint(20) UNSIGNED NOT NULL,
  `doc_id` bigint(20) UNSIGNED NOT NULL,
  `doc_uuid` varchar(255) NOT NULL,
  `pr_id` varchar(30) NOT NULL,
  `line_id` bigint(20) UNSIGNED NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `document_vault`
--

CREATE TABLE `document_vault` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `doc_uid` varchar(30) NOT NULL,
  `context` enum('OPS','OVH','SUPPLIER') NOT NULL DEFAULT 'OPS',
  `operations_file_reference` varchar(11) DEFAULT NULL,
  `supplier_id` varchar(50) DEFAULT NULL,
  `supplier_name` varchar(255) DEFAULT NULL,
  `overhead_folder` varchar(50) DEFAULT NULL,
  `doc_type` enum('INVOICE','RECEIPT','BL','POD','CUSTOMS','OTHER') NOT NULL DEFAULT 'OTHER',
  `doc_uuid` varchar(255) NOT NULL,
  `doc_ref` varchar(120) DEFAULT NULL,
  `linked_request_ref` varchar(30) DEFAULT NULL,
  `phys_location` varchar(200) DEFAULT NULL,
  `status` enum('PENDING','VERIFIED','ARCHIVED') NOT NULL DEFAULT 'PENDING',
  `version_no` int(10) UNSIGNED NOT NULL DEFAULT 1,
  `original_filename` varchar(255) NOT NULL,
  `stored_filename` varchar(255) NOT NULL,
  `stored_path` varchar(500) NOT NULL,
  `mime_type` varchar(100) NOT NULL,
  `file_size` bigint(20) UNSIGNED NOT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_by_employee_id` varchar(20) DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `verified_by_user_id` int(11) DEFAULT NULL,
  `verified_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `document_vault`
--

INSERT INTO `document_vault` (`id`, `doc_uid`, `context`, `operations_file_reference`, `supplier_id`, `supplier_name`, `overhead_folder`, `doc_type`, `doc_uuid`, `doc_ref`, `linked_request_ref`, `phys_location`, `status`, `version_no`, `original_filename`, `stored_filename`, `stored_path`, `mime_type`, `file_size`, `created_by_user_id`, `created_by_employee_id`, `created_at`, `verified_by_user_id`, `verified_at`) VALUES
(1, 'SLAS-DOC-39692', 'SUPPLIER', NULL, 'SLAS-SS-0001412', 'xcdfghj', NULL, '', '', NULL, NULL, NULL, 'PENDING', 1, 'code-of-conduct (1).pdf', 'SLAS-DOC-39692_v1_code-of-conduct__1_.pdf', '/uploads/document_vault/SUPPLIERS/SLAS-SS-0001412/SLAS-DOC-39692_v1_code-of-conduct__1_.pdf', 'application/pdf', 201580, 4, 'SL-002', '2026-01-07 18:21:45', NULL, NULL),
(2, 'SLAS-DOC-39598', 'OPS', 'SL2200216WH', NULL, NULL, NULL, 'OTHER', '', NULL, NULL, NULL, 'PENDING', 1, 'code-of-conduct (1).pdf', 'SLAS-DOC-39598_v1_code-of-conduct__1_.pdf', '/uploads/document_vault/SL2200216WH/SLAS-DOC-39598_v1_code-of-conduct__1_.pdf', 'application/pdf', 201580, 4, 'SL-002', '2026-01-07 23:48:30', NULL, NULL),
(3, 'SLAS-DOC-65672', 'OPS', 'SL2200216WH', NULL, NULL, NULL, 'OTHER', '', NULL, NULL, NULL, 'PENDING', 1, 'green-logistics-&-esg-commitment.pdf', 'SLAS-DOC-65672_v1_green-logistics-_-esg-commitment.pdf', '/uploads/document_vault/SL2200216WH/SLAS-DOC-65672_v1_green-logistics-_-esg-commitment.pdf', 'application/pdf', 402484, 4, 'SL-002', '2026-01-08 00:15:17', NULL, NULL),
(4, 'DVd0afd266753a1ab3a819d111', 'OPS', 'SL9618779HT', NULL, NULL, NULL, 'OTHER', '', NULL, NULL, NULL, 'PENDING', 1, 'helo.pdf', 'DVd0afd266753a1ab3a819d111_v1.pdf', 'uploads/document_vault/OPS/SL9618779HT/DVd0afd266753a1ab3a819d111_v1.pdf', 'application/pdf', 283692, 4, 'SL-002', '2026-01-08 03:01:08', NULL, NULL),
(5, 'DV2adf89b3738142573b18ad71', 'OPS', 'SL4463206IT', NULL, NULL, NULL, 'OTHER', '', NULL, NULL, NULL, 'PENDING', 1, 'download _36_.png', 'DV2adf89b3738142573b18ad71_v1.png', 'uploads/document_vault/OPS/SL4463206IT/DV2adf89b3738142573b18ad71_v1.png', 'image/png', 1109, 4, 'SL-002', '2026-01-08 03:23:18', NULL, NULL),
(6, 'DV2beb268ea62b802a6fcc372d', 'OPS', 'SL7636005SM', NULL, NULL, NULL, 'OTHER', '', NULL, NULL, NULL, 'PENDING', 1, 'helo.pdf', 'DV2beb268ea62b802a6fcc372d_v1.pdf', 'uploads/document_vault/OPS/SL7636005SM/DV2beb268ea62b802a6fcc372d_v1.pdf', 'application/pdf', 283692, 4, 'SL-002', '2026-01-10 09:56:15', NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `document_vault_master`
--

CREATE TABLE `document_vault_master` (
  `doc_id` bigint(20) UNSIGNED NOT NULL,
  `doc_uuid` varchar(255) NOT NULL,
  `file_context` enum('OPS','OVH') NOT NULL DEFAULT 'OPS',
  `folder_ref` varchar(50) NOT NULL,
  `pr_linked_id` varchar(30) DEFAULT NULL,
  `doc_type` varchar(50) DEFAULT NULL,
  `user_filename` varchar(255) NOT NULL,
  `description` varchar(255) DEFAULT NULL,
  `storage_path` varchar(255) NOT NULL,
  `file_mime` varchar(50) NOT NULL,
  `file_size` int(11) NOT NULL,
  `version_no` int(11) DEFAULT 1,
  `uploaded_by` varchar(20) NOT NULL,
  `uploaded_by_name` varchar(100) DEFAULT NULL,
  `uploaded_at` datetime DEFAULT current_timestamp(),
  `status` enum('PENDING','VERIFIED','REJECTED','ARCHIVED') DEFAULT 'PENDING',
  `rejection_note` text DEFAULT NULL,
  `audit_log` longtext DEFAULT NULL,
  `physical_location` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `document_vault_master`
--

INSERT INTO `document_vault_master` (`doc_id`, `doc_uuid`, `file_context`, `folder_ref`, `pr_linked_id`, `doc_type`, `user_filename`, `description`, `storage_path`, `file_mime`, `file_size`, `version_no`, `uploaded_by`, `uploaded_by_name`, `uploaded_at`, `status`, `rejection_note`, `audit_log`, `physical_location`) VALUES
(1, 'b67710fcd84dac2ea5e156fb50626ea4', 'OVH', 'Finance', NULL, 'INVOICE', 'Screenshot (3).png', 'Screenshot (3).png', 'Screenshot__3__426433.png', 'image/png', 436181, 1, 'SL-002', 'john.peter', '2026-01-11 00:53:17', 'REJECTED', 'Nor clear', '[{\"action\":\"REJECTED\",\"by\":\"john.peter\",\"role\":\"ADMIN\",\"note\":\"Nor clear\",\"time\":\"2026-01-11 16:17:59\"}]', ''),
(2, '9ab7140d37e9ce64640072d0367efefe', 'OVH', 'Finance', NULL, 'INVOICE', 'Screenshot (3).png', 'Screenshot (3).png', 'Screenshot__3__941569.png', 'image/png', 436181, 1, 'SL-002', 'john.peter', '2026-01-11 00:54:09', 'PENDING', NULL, NULL, ''),
(3, '0a79ed2ee9e12be5a83608737f409ced', 'OPS', '', NULL, 'INVOICE', 'Screenshot (3).png', 'Screenshot (3).png', 'Screenshot__3__945688.png', 'image/png', 436181, 1, 'SL-002', 'john.peter', '2026-01-11 00:58:43', 'PENDING', NULL, NULL, '18 folder 2 shelf A'),
(4, 'adc2ddce559dfaca0dec7e062e08f913', 'OPS', '', NULL, 'INVOICE', 'Screenshot (3).png', 'Screenshot (3).png', 'Screenshot__3__797083.png', 'image/png', 436181, 1, 'SL-002', 'john.peter', '2026-01-11 01:03:48', 'PENDING', NULL, NULL, '18 folder 2 shelf A');

-- --------------------------------------------------------

--
-- Table structure for table `document_vault_versions`
--

CREATE TABLE `document_vault_versions` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `doc_id` bigint(20) UNSIGNED NOT NULL,
  `version_no` int(10) UNSIGNED NOT NULL,
  `status` enum('ACTIVE','ARCHIVED') NOT NULL DEFAULT 'ACTIVE',
  `original_filename` varchar(255) NOT NULL,
  `stored_filename` varchar(255) NOT NULL,
  `stored_path` varchar(500) NOT NULL,
  `mime_type` varchar(100) NOT NULL,
  `file_size` bigint(20) UNSIGNED NOT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `doc_sequence`
--

CREATE TABLE `doc_sequence` (
  `seq_name` varchar(50) NOT NULL,
  `next_val` bigint(20) NOT NULL DEFAULT 1,
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `doc_sequence`
--

INSERT INTO `doc_sequence` (`seq_name`, `next_val`, `updated_at`) VALUES
('COSTING_REF', 1409, '2026-01-09 10:24:50');

-- --------------------------------------------------------

--
-- Table structure for table `doc_sequences`
--

CREATE TABLE `doc_sequences` (
  `module_key` varchar(50) NOT NULL,
  `year` int(11) NOT NULL,
  `seq` bigint(20) UNSIGNED NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `doc_sequences`
--

INSERT INTO `doc_sequences` (`module_key`, `year`, `seq`) VALUES
('SMART_QUOTE', 2026, 46);

-- --------------------------------------------------------

--
-- Table structure for table `employee_master`
--

CREATE TABLE `employee_master` (
  `employee_id` varchar(20) NOT NULL COMMENT 'Format: SL-XXX',
  `full_name` varchar(150) NOT NULL,
  `signatory_name` varchar(100) NOT NULL COMMENT 'Used for PDF signing',
  `email` varchar(100) NOT NULL COMMENT 'Links to user_auth',
  `department` enum('SALES','OPERATIONS','FINANCE','ADMIN','MANAGEMENT') NOT NULL,
  `job_title` varchar(100) NOT NULL,
  `employment_type` enum('PERMANENT','CONTRACT','PROBATION','CONSULTANT') NOT NULL,
  `join_date` date NOT NULL,
  `status` enum('ACTIVE','EXITED','SUSPENDED','PENDING') NOT NULL DEFAULT 'PENDING',
  `system_authority` set('ISSUER','VALIDATOR','APPROVER') DEFAULT NULL,
  `dob` date DEFAULT NULL,
  `marital_status` enum('SINGLE','MARRIED') DEFAULT 'SINGLE',
  `phone` varchar(30) DEFAULT NULL,
  `address` text DEFAULT NULL,
  `base_salary` decimal(15,2) DEFAULT 0.00,
  `payment_method` enum('BANK_TRANSFER','CASH','CHEQUE') DEFAULT 'BANK_TRANSFER',
  `bank_details` text DEFAULT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `employee_master`
--

INSERT INTO `employee_master` (`employee_id`, `full_name`, `signatory_name`, `email`, `department`, `job_title`, `employment_type`, `join_date`, `status`, `system_authority`, `dob`, `marital_status`, `phone`, `address`, `base_salary`, `payment_method`, `bank_details`, `created_at`) VALUES
('SL-001234', 'Anita', 'Adrian', 'an3@gmail.com', 'SALES', 'System Administrator', 'PERMANENT', '2025-12-31', 'ACTIVE', NULL, '2026-01-15', 'MARRIED', '0900000', 'Nig', 10000000.00, 'BANK_TRANSFER', 'Hello', '2026-01-04 22:46:55'),
('SL-00189', 'Preye Peter', 'Adrian', 'san3@gmail.com', 'FINANCE', 'System Administrator', 'PERMANENT', '2026-01-06', 'ACTIVE', NULL, '2025-12-28', 'MARRIED', '0900000', NULL, 900000.00, 'CASH', NULL, '2026-01-05 08:26:01'),
('SL-002', 'John Peter', 'Dukoopp', 'main@gmail.com', 'ADMIN', 'System Administrator', 'PERMANENT', '2026-01-30', 'ACTIVE', NULL, '2026-01-15', 'SINGLE', '0900000', NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-01 12:54:56'),
('SL-004', 'Andre', 'Duke', 'man@gmail.com', 'OPERATIONS', 'System Administrator', 'PERMANENT', '2026-01-01', 'ACTIVE', NULL, NULL, 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-01 13:05:14'),
('SL-00455', 'Kenny', 'Ken', 'kenny@gmail.com', 'MANAGEMENT', 'System Administrator', 'PERMANENT', '2026-01-05', 'ACTIVE', NULL, '2026-01-05', 'SINGLE', '09111111111', 'Boyt', 20000000.00, 'CHEQUE', NULL, '2026-01-05 03:49:18'),
('SL-00488', 'Perry', 'Adroipe', 'adas@gmail.com', 'OPERATIONS', 'System Administrator', 'PERMANENT', '2026-01-05', 'ACTIVE', NULL, NULL, 'SINGLE', '0900000', 'nnm', 0.07, 'BANK_TRANSFER', NULL, '2026-01-10 07:46:09'),
('SL-006', 'Ann Kate', 'Duke', 'marybrn9998@gmail.com', 'SALES', 'System Administrator', 'PERMANENT', '2026-01-09', 'ACTIVE', NULL, '2026-01-15', 'SINGLE', NULL, NULL, 90000.00, 'BANK_TRANSFER', NULL, '2026-01-04 22:33:22'),
('SL-1131687', 'Kenny', 'Greg', 'gred@gmail.com', 'OPERATIONS', 'Operation Manager', 'CONTRACT', '2026-01-07', 'ACTIVE', NULL, '2025-12-29', 'MARRIED', NULL, NULL, 670000.00, 'BANK_TRANSFER', '', '2026-01-03 23:20:23'),
('SL-1146956', 'Andrew', 'Andre', 'andre@gmail.com', 'SALES', 'Greg', 'PERMANENT', '2026-01-14', 'PENDING', 'ISSUER,VALIDATOR,APPROVER', NULL, 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-03 23:32:51'),
('SL-2019138', 'Festus', 'John', 'victoria@gmail.com', 'OPERATIONS', 'Chef', 'PERMANENT', '2025-12-30', 'ACTIVE', 'ISSUER,VALIDATOR,APPROVER', '2026-01-07', 'MARRIED', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-05 17:47:47'),
('SL-2447501', 'bhjbkjh', 'hkjbj', 'hero@gmail.jm', 'OPERATIONS', 'jhkh', 'PERMANENT', '2026-01-20', 'ACTIVE', 'ISSUER,VALIDATOR,APPROVER', '2026-01-15', 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-05 17:55:15'),
('SL-2636311', 'Kenny Arduino', 'Arduino', 'arduino@gmail.com', 'ADMIN', 'GM', 'PERMANENT', '2026-01-16', 'PENDING', 'ISSUER,VALIDATOR,APPROVER', '1994-08-10', 'MARRIED', NULL, NULL, 908000000.00, 'BANK_TRANSFER', 'Unity Bank', '2026-01-10 13:55:19'),
('SL-2867943', 'Neymen', 'Anthony', 'anthony@gmail.com', 'OPERATIONS', 'Operation', 'PERMANENT', '2026-01-14', 'ACTIVE', 'ISSUER,VALIDATOR', NULL, 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-07 06:04:02'),
('SL-3178841', 'shdbflhds', 'jnskdjvnd', 'sdjdka@gmail.com', 'OPERATIONS', 'siuddfjs', 'PERMANENT', '2026-01-20', 'PENDING', NULL, '2026-01-21', 'MARRIED', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-01 14:57:46'),
('SL-4785314', 'Hello', 'Goof', 'dsjkk@,ndfnd.vn', 'OPERATIONS', 'sjkdjsnk', 'PERMANENT', '2020-02-07', 'PENDING', 'ISSUER', '2026-01-08', 'MARRIED', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-12 09:48:48'),
('SL-6140868', 'Greg Andre', 'George', 'greggeorge@gmail.com', 'SALES', 'Sales REp', 'CONTRACT', '2025-07-22', 'ACTIVE', NULL, '2024-08-06', 'MARRIED', NULL, NULL, 125550.00, 'CASH', '0900990909', '2026-01-03 23:21:58'),
('SL-6582708', 'utytyjh', 'vnvjhj', 'hghv2@dscskjd.fjkdf', 'OPERATIONS', 'jkkgjhg', 'PERMANENT', '2026-01-12', 'PENDING', 'ISSUER', '2026-01-12', 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-12 13:00:44'),
('SL-6952177', 'John Smith', 'John Smith', 'johnsmith@gmail.com', 'FINANCE', 'Financial Secretary', 'PERMANENT', '2026-01-10', 'ACTIVE', 'ISSUER,VALIDATOR,APPROVER', '1977-01-10', 'MARRIED', NULL, NULL, 10000000.00, 'BANK_TRANSFER', 'John Smith / Access Bank / 0090909090', '2026-01-10 09:10:38'),
('SL-7226193', 'xcdfghj', 'xcfhj', 'sdfghj@gmd.cjj', 'OPERATIONS', 'dfghjk', 'PERMANENT', '2025-12-30', 'ACTIVE', 'ISSUER,VALIDATOR,APPROVER', NULL, 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-05 17:56:03'),
('SL-7683837', 'Albert Hook', 'Albert', 'alberthook@yahoo.com', 'FINANCE', 'Financial  Manager', 'PERMANENT', '2026-01-10', 'PENDING', 'ISSUER', '1982-07-24', 'SINGLE', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-10 11:20:19'),
('SL-8858748', 'Kenny Blinks', 'Ken', 'kenabdul.com', 'OPERATIONS', 'Operation Manager', 'PERMANENT', '2026-01-22', 'ACTIVE', 'ISSUER', '2026-01-15', 'MARRIED', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-10 11:07:48'),
('SL-9034294', 'john', 'ann', 'ann@mail.com', 'SALES', '1122', 'PERMANENT', '2026-01-22', 'ACTIVE', 'ISSUER', NULL, 'MARRIED', NULL, NULL, 0.00, 'BANK_TRANSFER', '', '2026-01-05 17:48:54'),
('SL-9135900', 'Greg Anthony', 'Greg Anthony', 'greganthony@gmail.com', 'MANAGEMENT', 'Head of Management', 'PERMANENT', '2026-01-16', 'ACTIVE', 'VALIDATOR,APPROVER', '1937-06-25', 'MARRIED', NULL, NULL, 20000000000.00, 'BANK_TRANSFER', 'Greg Anthony/ Opay / 878653757', '2026-01-10 09:19:43');

-- --------------------------------------------------------

--
-- Table structure for table `finance_kpi_cache`
--

CREATE TABLE `finance_kpi_cache` (
  `id` bigint(20) NOT NULL,
  `snapshot_at` datetime DEFAULT current_timestamp(),
  `total_receivables` decimal(15,2) DEFAULT 0.00,
  `total_overdue_60` decimal(15,2) DEFAULT 0.00,
  `cash_collected_mtd` decimal(15,2) DEFAULT 0.00,
  `invoices_to_pay_count` int(11) DEFAULT 0,
  `invoices_to_pay_amount` decimal(15,2) DEFAULT 0.00
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `financial_dictionary`
--

CREATE TABLE `financial_dictionary` (
  `id` int(11) NOT NULL,
  `code` varchar(10) NOT NULL COMMENT 'Format #-####',
  `name_en` varchar(150) NOT NULL,
  `name_fr` varchar(150) NOT NULL,
  `category` enum('CARRIER_CHARGES','PORT_TERMINAL_CHARGES','CUSTOMS_REGULATORY','THIRD_PARTY_SERVICE','LOGISTICS_HANDLING','INLAND_TRANSPORT','WAREHOUSING_STORAGE','FINANCIAL_STATUTORY','ADMIN_OVERHEADS','EXCEPTIONAL_MISC') NOT NULL,
  `subcategory` varchar(100) NOT NULL,
  `service_applicability` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL COMMENT 'Array of Service Types' CHECK (json_valid(`service_applicability`)),
  `territory` enum('DOMESTIC_INLAND','PORT_AIRPORT_ZONE','INTERNATIONAL_IMPORT','INTERNATIONAL_EXPORT','TRANSIT_HINTERLAND','END_TO_END_INTERNATIONAL') NOT NULL,
  `cost_nature` enum('CHARGEABLE_SERVICE','DISBURSEMENT','STATUTORY_PAYMENT','INTERNAL_COST') NOT NULL,
  `is_negotiable` tinyint(1) NOT NULL DEFAULT 1,
  `is_billable` tinyint(1) NOT NULL DEFAULT 1,
  `receipt_required` enum('ALWAYS_REQUIRED','CONDITIONALLY_REQUIRED','NOT_APPLICABLE') NOT NULL,
  `receipt_source` enum('GOVERNMENT_AUTHORITY','CARRIER_AIRLINE','PORT_TERMINAL','THIRD_PARTY_VENDOR','INTERNAL_SERVICE') DEFAULT NULL,
  `justification_required` tinyint(1) NOT NULL DEFAULT 0,
  `vat_treatment` enum('VAT_EXEMPT_STATUTORY','VAT_ZERO_RATED_EXPORT','VAT_APPLICABLE_STANDARD','VAT_OUT_OF_SCOPE_TRANSIT') NOT NULL,
  `status` enum('ACTIVE','DEPRECATED') NOT NULL DEFAULT 'ACTIVE',
  `created_by` int(11) NOT NULL,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `financial_dictionary`
--

INSERT INTO `financial_dictionary` (`id`, `code`, `name_en`, `name_fr`, `category`, `subcategory`, `service_applicability`, `territory`, `cost_nature`, `is_negotiable`, `is_billable`, `receipt_required`, `receipt_source`, `justification_required`, `vat_treatment`, `status`, `created_by`, `created_at`) VALUES
(1, '#-1000', 'aan', 'santos', 'CUSTOMS_REGULATORY', 'DECLARATION', '[\"SEA_IMPORT\",\"SEA_EXPORT\"]', 'INTERNATIONAL_IMPORT', 'DISBURSEMENT', 0, 1, 'CONDITIONALLY_REQUIRED', 'CARRIER_AIRLINE', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-02 09:57:49'),
(2, '#-1001', 'Customs Inspection', 'Inspection Douaniere', 'CUSTOMS_REGULATORY', 'INSPECTION', '[\"SEA_IMPORT\",\"SEA_EXPORT\",\"AIR_IMPORT\",\"AIR_EXPORT\",\"TRANSIT\"]', 'DOMESTIC_INLAND', 'DISBURSEMENT', 0, 1, 'ALWAYS_REQUIRED', 'GOVERNMENT_AUTHORITY', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-02 11:19:07'),
(3, '#-1002', 'Genz', 'Gens', 'PORT_TERMINAL_CHARGES', 'WEIGHING', '[\"SEA_IMPORT\",\"SEA_EXPORT\",\"AIR_IMPORT\",\"AIR_EXPORT\"]', 'INTERNATIONAL_IMPORT', 'DISBURSEMENT', 0, 1, 'ALWAYS_REQUIRED', 'PORT_TERMINAL', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-09 17:31:26'),
(4, '#-1003', 'Arias', 'Adios', 'CARRIER_CHARGES', 'OCEAN_FREIGHT', '[\"AIR_IMPORT\"]', 'DOMESTIC_INLAND', 'CHARGEABLE_SERVICE', 0, 1, 'ALWAYS_REQUIRED', 'CARRIER_AIRLINE', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-09 17:36:22'),
(5, '#-1004', 'Brand', 'New', 'CARRIER_CHARGES', 'OCEAN_FREIGHT', '[\"AIR_IMPORT\",\"AIR_EXPORT\"]', 'DOMESTIC_INLAND', 'CHARGEABLE_SERVICE', 0, 1, 'ALWAYS_REQUIRED', 'GOVERNMENT_AUTHORITY', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-09 17:45:46'),
(6, '#-1005', 'Goods', 'Gr;lk', 'PORT_TERMINAL_CHARGES', 'THC', '[\"AIR_IMPORT\",\"AIR_EXPORT\"]', 'INTERNATIONAL_IMPORT', 'DISBURSEMENT', 0, 1, 'ALWAYS_REQUIRED', 'CARRIER_AIRLINE', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-09 17:52:05'),
(7, '#-1006', 'Compliance', 'Compliancee', 'PORT_TERMINAL_CHARGES', 'WEIGHING', '[\"AIR_IMPORT\",\"AIR_EXPORT\"]', 'DOMESTIC_INLAND', 'STATUTORY_PAYMENT', 0, 1, 'ALWAYS_REQUIRED', 'GOVERNMENT_AUTHORITY', 1, 'VAT_EXEMPT_STATUTORY', 'ACTIVE', 4, '2026-01-09 18:01:19'),
(8, '#-1007', 'Hello', 'Hola', 'CUSTOMS_REGULATORY', 'INSPECTION', '[]', 'DOMESTIC_INLAND', 'CHARGEABLE_SERVICE', 0, 1, 'ALWAYS_REQUIRED', 'GOVERNMENT_AUTHORITY', 0, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-09 19:49:00'),
(9, '#-1008', 'Customs Inspection', 'Inspection Douaniere', 'PORT_TERMINAL_CHARGES', 'THC', '[\"SEA_IMPORT\",\"SEA_EXPORT\",\"TRANSIT\"]', 'PORT_AIRPORT_ZONE', 'DISBURSEMENT', 0, 1, 'ALWAYS_REQUIRED', 'GOVERNMENT_AUTHORITY', 1, 'VAT_APPLICABLE_STANDARD', 'ACTIVE', 4, '2026-01-11 08:09:57');

-- --------------------------------------------------------

--
-- Table structure for table `funds_requests`
--

CREATE TABLE `funds_requests` (
  `pr_id` bigint(20) NOT NULL,
  `pr_no` varchar(20) NOT NULL,
  `pr_date` date NOT NULL DEFAULT curdate(),
  `operations_file_reference` varchar(11) NOT NULL,
  `costing_ref` varchar(20) DEFAULT NULL,
  `bl_no` varchar(50) DEFAULT NULL,
  `requester_employee_id` varchar(20) NOT NULL,
  `department` enum('SALES','OPERATIONS','FINANCE','ADMIN','MANAGEMENT') NOT NULL,
  `request_amount_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `status` enum('DRAFT','SUBMITTED_FOR_VALIDATION','VALIDATED','REJECTED','SUBMITTED_FOR_APPROVAL','APPROVED_LOCKED','DISBURSED','CANCELLED') NOT NULL DEFAULT 'DRAFT',
  `disbursement_status` enum('NOT_DISBURSED','PARTIALLY_DISBURSED','DISBURSED','CANCELLED') NOT NULL DEFAULT 'NOT_DISBURSED',
  `disbursed_amount_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `disbursed_at` datetime DEFAULT NULL,
  `disbursed_by_user_id` int(11) DEFAULT NULL,
  `disbursement_method` enum('CASH','BANK_TRANSFER','CHEQUE','MOBILE_MONEY') DEFAULT NULL,
  `transaction_reference` varchar(100) DEFAULT NULL,
  `proof_attachment_ids` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`proof_attachment_ids`)),
  `email_date` datetime DEFAULT NULL,
  `excel_link` varchar(255) DEFAULT NULL,
  `pdf_link` varchar(255) DEFAULT NULL,
  `document_dna_hash` char(64) DEFAULT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `submitted_at` datetime DEFAULT NULL,
  `validated_by_user_id` int(11) DEFAULT NULL,
  `validated_at` datetime DEFAULT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL,
  `approved_at` datetime DEFAULT NULL,
  `rejected_reason` text DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `funds_request_lines`
--

CREATE TABLE `funds_request_lines` (
  `line_id` bigint(20) NOT NULL,
  `pr_id` bigint(20) NOT NULL,
  `dict_code` varchar(40) NOT NULL,
  `description` varchar(255) NOT NULL,
  `doc_reference` varchar(100) DEFAULT NULL,
  `qty` decimal(12,2) NOT NULL DEFAULT 1.00,
  `unit_price_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `total_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `vat_flag` enum('VAT','EX_VAT') NOT NULL DEFAULT 'EX_VAT',
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `general_enquiry`
--

CREATE TABLE `general_enquiry` (
  `enquiry_id` char(36) NOT NULL,
  `full_name` varchar(150) NOT NULL,
  `company_name` varchar(150) DEFAULT NULL,
  `email` varchar(120) NOT NULL,
  `phone` varchar(50) NOT NULL,
  `enquiry_type` varchar(80) NOT NULL,
  `message` text NOT NULL,
  `submission_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `status` enum('RECEIVED','IN_REVIEW','CLOSED') NOT NULL DEFAULT 'RECEIVED'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `invoice_lines`
--

CREATE TABLE `invoice_lines` (
  `line_id` bigint(20) NOT NULL,
  `invoice_id` bigint(20) NOT NULL,
  `dict_code` varchar(40) NOT NULL,
  `description` varchar(255) NOT NULL,
  `qty` decimal(12,2) NOT NULL DEFAULT 1.00,
  `unit_price_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `line_total_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `vat_amount_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `invoice_master`
--

CREATE TABLE `invoice_master` (
  `invoice_id` bigint(20) NOT NULL,
  `invoice_no` varchar(30) NOT NULL,
  `invoice_type` enum('INVOICE','PROFORMA') DEFAULT 'INVOICE' COMMENT 'Type of document',
  `operations_file_reference` varchar(11) NOT NULL,
  `linked_quote_ref` varchar(50) DEFAULT NULL COMMENT 'Reference to source quotation',
  `client_id` varchar(20) NOT NULL,
  `issue_date` datetime NOT NULL DEFAULT current_timestamp(),
  `due_date` date DEFAULT NULL,
  `currency` enum('XAF','USD','EUR','GBP','OTHER') NOT NULL DEFAULT 'XAF',
  `subtotal_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `vat_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `total_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `advance_percentage` int(11) DEFAULT 100 COMMENT 'Percentage of total to pay as advance',
  `payable_amount_xaf` decimal(15,2) DEFAULT NULL COMMENT 'Calculated advance amount',
  `total_amount_paid_xaf` decimal(15,2) DEFAULT 0.00,
  `balance_xaf` decimal(15,2) DEFAULT 0.00,
  `bank_details` text DEFAULT NULL COMMENT 'Bank account information for payment',
  `remarks` text DEFAULT NULL COMMENT 'Terms and conditions',
  `status` enum('DRAFT','ISSUED_LOCKED','PARTIALLY_PAID','PAID','CANCELLED') NOT NULL DEFAULT 'DRAFT',
  `approval_status` enum('PENDING','APPROVED','REJECTED') DEFAULT NULL COMMENT 'Approval workflow state',
  `pdf_vault_id` bigint(20) DEFAULT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL COMMENT 'User who approved',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `approved_at` datetime DEFAULT NULL COMMENT 'Approval timestamp'
) ;

-- --------------------------------------------------------

--
-- Table structure for table `invoice_payment_history`
--

CREATE TABLE `invoice_payment_history` (
  `payment_id` bigint(20) NOT NULL,
  `invoice_id` bigint(20) NOT NULL,
  `amount_paid_xaf` decimal(15,2) NOT NULL,
  `payment_date` date NOT NULL,
  `payment_method` enum('BANK','CASH','CHEQUE','MOBILE_MONEY','OTHER') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT 'BANK',
  `bank_name` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `transaction_reference` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `pop_reference` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'Proof of Payment - Document Vault Reference',
  `remarks` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `recorded_by_user_id` int(11) NOT NULL,
  `recorded_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `marginpricing_simulations`
--

CREATE TABLE `marginpricing_simulations` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `simulation_ref` varchar(25) NOT NULL,
  `operations_file_reference` varchar(11) DEFAULT NULL,
  `costing_id` char(36) DEFAULT NULL,
  `costing_ref` varchar(25) DEFAULT NULL,
  `client_id` varchar(20) DEFAULT NULL,
  `client_name_cached` varchar(150) DEFAULT NULL,
  `currency` char(3) NOT NULL DEFAULT 'XAF',
  `exchange_rate_to_xaf` decimal(18,6) NOT NULL DEFAULT 1.000000,
  `total_cost_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_sell_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_sell_vat` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_sell_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `margin_amount` decimal(18,2) NOT NULL DEFAULT 0.00,
  `margin_percent` decimal(9,4) NOT NULL DEFAULT 0.0000,
  `risk_flag` tinyint(1) NOT NULL DEFAULT 0,
  `risk_justification` text DEFAULT NULL,
  `status` enum('DRAFT','SUBMITTED','APPROVED','REJECTED','REVISION','QUOTED') NOT NULL DEFAULT 'DRAFT',
  `issued_by_user_id` int(11) NOT NULL,
  `submitted_at` datetime DEFAULT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL,
  `approved_at` datetime DEFAULT NULL,
  `created_by_user_id` varchar(255) NOT NULL,
  `rejected_by_user_id` int(11) DEFAULT NULL,
  `rejected_at` datetime DEFAULT NULL,
  `rejection_reason` varchar(255) DEFAULT NULL,
  `quote_ref` varchar(30) DEFAULT NULL,
  `quoted_by_user_id` int(11) DEFAULT NULL,
  `quoted_at` datetime DEFAULT NULL,
  `q_validity` varchar(30) DEFAULT NULL,
  `q_terms` varchar(120) DEFAULT NULL,
  `q_currency` char(3) DEFAULT NULL,
  `q_fx_rate` decimal(18,6) DEFAULT NULL,
  `q_bank_details` text DEFAULT NULL,
  `q_header_note` text DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `marginpricing_simulations`
--

INSERT INTO `marginpricing_simulations` (`id`, `simulation_ref`, `operations_file_reference`, `costing_id`, `costing_ref`, `client_id`, `client_name_cached`, `currency`, `exchange_rate_to_xaf`, `total_cost_ht`, `total_sell_ht`, `total_sell_vat`, `total_sell_ttc`, `margin_amount`, `margin_percent`, `risk_flag`, `risk_justification`, `status`, `issued_by_user_id`, `submitted_at`, `approved_by_user_id`, `approved_at`, `created_by_user_id`, `rejected_by_user_id`, `rejected_at`, `rejection_reason`, `quote_ref`, `quoted_by_user_id`, `quoted_at`, `q_validity`, `q_terms`, `q_currency`, `q_fx_rate`, `q_bank_details`, `q_header_note`, `created_at`, `updated_at`) VALUES
(4, 'SLAS-MA-000004', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'QUOTED', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:34:25', '2026-01-10 13:08:50'),
(5, 'SLAS-MA-000005', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:37:32', '2026-01-09 15:37:32'),
(6, 'SLAS-MA-000006', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:38:16', '2026-01-09 15:38:16'),
(7, 'SLAS-MA-000007', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:41:43', '2026-01-09 15:41:43'),
(8, 'SLAS-MA-000008', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:50:51', '2026-01-09 15:50:51'),
(9, 'SLAS-MA-000009', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:51:21', '2026-01-09 15:51:21'),
(10, 'SLAS-MA-000010', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:54:13', '2026-01-09 15:54:13'),
(11, 'SLAS-MA-000011', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 15:56:49', '2026-01-09 15:56:49'),
(12, 'SLAS-MA-000012', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:01:41', '2026-01-09 16:01:42'),
(13, 'SLAS-MA-000013', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:03:06', '2026-01-09 16:03:06'),
(14, 'SLAS-MA-000014', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:03:09', '2026-01-09 16:03:09'),
(15, 'SLAS-MA-000015', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:18:32', '2026-01-09 16:18:32'),
(16, 'SLAS-MA-000016', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:23:54', '2026-01-09 16:23:54'),
(17, 'SLAS-MA-000017', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:25:14', '2026-01-09 16:25:14'),
(18, 'SLAS-MA-000018', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:25:59', '2026-01-09 16:25:59'),
(19, 'SLAS-MA-000019', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:33:32', '2026-01-09 16:33:33'),
(20, 'SLAS-MA-000020', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:43:22', '2026-01-09 16:43:22'),
(21, 'SLAS-MA-000021', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 16:57:43', '2026-01-09 16:57:43'),
(22, 'SLAS-MA-000022', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 18:01:53', '2026-01-09 18:01:53'),
(23, 'SLAS-MA-000023', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 18:17:57', '2026-01-09 18:17:57'),
(24, 'SLAS-MA-000024', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 19:12:22', '2026-01-09 19:12:22'),
(25, 'SLAS-MA-000025', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:02:10', '2026-01-09 20:02:10'),
(26, 'SLAS-MA-000026', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:07:54', '2026-01-09 20:07:54'),
(27, 'SLAS-MA-000027', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:09:08', '2026-01-09 20:09:08'),
(28, 'SLAS-MA-000028', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:09:40', '2026-01-09 20:09:40'),
(29, 'SLAS-MA-000029', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:10:12', '2026-01-09 20:10:12'),
(30, 'SLAS-MA-000030', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:12:44', '2026-01-09 20:12:44'),
(31, 'SLAS-MA-000031', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:44:22', '2026-01-09 20:44:22'),
(32, 'SLAS-MA-000032', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 20:47:23', '2026-01-09 20:47:23'),
(33, 'SLAS-MA-000033', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:07:00', '2026-01-09 21:07:00'),
(34, 'SLAS-MA-000034', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:08:07', '2026-01-09 21:08:07'),
(35, 'SLAS-MA-000035', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:13:45', '2026-01-09 21:13:45'),
(36, 'SLAS-MA-000036', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:15:40', '2026-01-09 21:15:40'),
(37, 'SLAS-MA-000037', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:36:59', '2026-01-09 21:36:59'),
(38, 'SLAS-MA-000038', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '23', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:37:13', '2026-01-09 21:37:13'),
(39, 'SLAS-MA-000039', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 21:57:31', '2026-01-09 21:57:31'),
(40, 'SLAS-MA-000040', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 22:00:21', '2026-01-09 22:00:21'),
(41, 'SLAS-MA-000041', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 22:00:43', '2026-01-09 22:00:43'),
(42, 'SLAS-MA-000042', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '23', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 22:02:54', '2026-01-09 22:02:54'),
(43, 'SLAS-MA-000043', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 23:14:19', '2026-01-09 23:14:19'),
(44, 'SLAS-MA-000044', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 23:14:28', '2026-01-09 23:14:28'),
(45, 'SLAS-MA-000045', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 23:14:59', '2026-01-09 23:14:59'),
(46, 'SLAS-MA-000046', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 23:15:15', '2026-01-09 23:15:15'),
(47, 'SLAS-MA-000047', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-09 23:18:06', '2026-01-09 23:18:06'),
(48, 'SLAS-MA-000048', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-10 10:10:38', '2026-01-10 10:10:38'),
(49, 'SLAS-MA-000049', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-10 10:10:44', '2026-01-10 10:10:44'),
(50, 'SLAS-MA-000050', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-10 18:00:37', '2026-01-10 18:00:37'),
(51, 'SLAS-MA-000051', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-10 18:01:29', '2026-01-10 18:01:29'),
(52, 'SLAS-MA-000052', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-10 18:02:35', '2026-01-10 18:02:35'),
(53, 'SLAS-MA-000053', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-16 15:47:36', '2026-01-16 15:47:36'),
(54, 'SLAS-MA-000054', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-16 15:47:38', '2026-01-16 15:47:38'),
(55, 'SLAS-MA-000055', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-16 17:19:49', '2026-01-16 17:19:49'),
(56, 'SLAS-MA-000056', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-16 17:20:11', '2026-01-16 17:20:11'),
(57, 'SLAS-MA-000057', NULL, NULL, NULL, NULL, NULL, 'XAF', 1.000000, 0.00, 0.00, 0.00, 0.00, 0.00, 0.0000, 0, NULL, 'DRAFT', 0, NULL, NULL, NULL, '4', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-01-16 17:21:38', '2026-01-16 17:21:38');

-- --------------------------------------------------------

--
-- Table structure for table `marginpricing_simulation_events`
--

CREATE TABLE `marginpricing_simulation_events` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `marginpricing_simulation_id` bigint(20) UNSIGNED NOT NULL,
  `simulation_ref` varchar(25) NOT NULL,
  `event` enum('CREATED','UPDATED','LINKED_COSTING','RISK_JUSTIFICATION_ADDED','SUBMITTED','APPROVED','REJECTED','UNLOCKED','QUOTED') NOT NULL,
  `actor_user_id` int(11) NOT NULL,
  `actor_role` varchar(30) DEFAULT NULL,
  `from_status` varchar(20) DEFAULT NULL,
  `to_status` varchar(20) DEFAULT NULL,
  `message` varchar(255) DEFAULT NULL,
  `payload_json` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`payload_json`)),
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `marginpricing_simulation_events`
--

INSERT INTO `marginpricing_simulation_events` (`id`, `marginpricing_simulation_id`, `simulation_ref`, `event`, `actor_user_id`, `actor_role`, `from_status`, `to_status`, `message`, `payload_json`, `created_at`) VALUES
(1, 4, 'SLAS-MA-000004', 'CREATED', 4, 'ADMIN', NULL, 'DRAFT', 'Simulation created', NULL, '2026-01-09 15:34:25'),
(2, 5, 'SLAS-MA-000005', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:37:32'),
(3, 6, 'SLAS-MA-000006', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:38:16'),
(4, 7, 'SLAS-MA-000007', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:41:43'),
(5, 8, 'SLAS-MA-000008', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:50:51'),
(6, 9, 'SLAS-MA-000009', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:51:21'),
(7, 10, 'SLAS-MA-000010', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:54:13'),
(8, 11, 'SLAS-MA-000011', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 15:56:49'),
(9, 12, 'SLAS-MA-000012', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:01:42'),
(10, 13, 'SLAS-MA-000013', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:03:06'),
(11, 14, 'SLAS-MA-000014', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:03:09'),
(12, 15, 'SLAS-MA-000015', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:18:32'),
(13, 16, 'SLAS-MA-000016', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:23:54'),
(14, 17, 'SLAS-MA-000017', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:25:14'),
(15, 18, 'SLAS-MA-000018', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:25:59'),
(16, 19, 'SLAS-MA-000019', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:33:33'),
(17, 20, 'SLAS-MA-000020', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:43:22'),
(18, 21, 'SLAS-MA-000021', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 16:57:43'),
(19, 22, 'SLAS-MA-000022', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 18:01:53'),
(20, 23, 'SLAS-MA-000023', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 18:17:57'),
(21, 24, 'SLAS-MA-000024', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 19:12:22'),
(22, 25, 'SLAS-MA-000025', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:02:10'),
(23, 26, 'SLAS-MA-000026', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:07:54'),
(24, 27, 'SLAS-MA-000027', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:09:08'),
(25, 28, 'SLAS-MA-000028', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:09:40'),
(26, 29, 'SLAS-MA-000029', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:10:12'),
(27, 30, 'SLAS-MA-000030', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:12:44'),
(28, 31, 'SLAS-MA-000031', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:44:22'),
(29, 32, 'SLAS-MA-000032', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 20:47:23'),
(30, 33, 'SLAS-MA-000033', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:07:00'),
(31, 34, 'SLAS-MA-000034', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:08:07'),
(32, 35, 'SLAS-MA-000035', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:13:45'),
(33, 36, 'SLAS-MA-000036', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:15:40'),
(34, 37, 'SLAS-MA-000037', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:36:59'),
(35, 38, 'SLAS-MA-000038', 'CREATED', 23, 'SALES', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:37:13'),
(36, 39, 'SLAS-MA-000039', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 21:57:31'),
(37, 40, 'SLAS-MA-000040', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 22:00:21'),
(38, 41, 'SLAS-MA-000041', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 22:00:43'),
(39, 42, 'SLAS-MA-000042', 'CREATED', 23, 'SALES', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 22:02:54'),
(40, 43, 'SLAS-MA-000043', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 23:14:19'),
(41, 44, 'SLAS-MA-000044', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 23:14:28'),
(42, 45, 'SLAS-MA-000045', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 23:14:59'),
(43, 46, 'SLAS-MA-000046', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 23:15:15'),
(44, 47, 'SLAS-MA-000047', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-09 23:18:06'),
(45, 48, 'SLAS-MA-000048', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-10 10:10:38'),
(46, 49, 'SLAS-MA-000049', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-10 10:10:44'),
(47, 50, 'SLAS-MA-000050', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-10 18:00:37'),
(48, 51, 'SLAS-MA-000051', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-10 18:01:29'),
(49, 52, 'SLAS-MA-000052', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-10 18:02:35'),
(50, 53, 'SLAS-MA-000053', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-16 15:47:36'),
(51, 54, 'SLAS-MA-000054', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-16 15:47:38'),
(52, 55, 'SLAS-MA-000055', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-16 17:19:49'),
(53, 56, 'SLAS-MA-000056', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-16 17:20:11'),
(54, 57, 'SLAS-MA-000057', 'CREATED', 4, 'ADMIN', NULL, NULL, 'Created draft simulation', NULL, '2026-01-16 17:21:38');

-- --------------------------------------------------------

--
-- Table structure for table `marginpricing_simulation_lines`
--

CREATE TABLE `marginpricing_simulation_lines` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `marginpricing_simulation_id` bigint(20) UNSIGNED NOT NULL,
  `simulation_ref` varchar(25) NOT NULL,
  `line_no` int(11) NOT NULL,
  `item_code` varchar(50) DEFAULT NULL,
  `item_description` varchar(255) DEFAULT NULL,
  `qty` decimal(12,3) NOT NULL DEFAULT 1.000,
  `cost_unit` decimal(18,4) NOT NULL DEFAULT 0.0000,
  `cost_total_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `sell_unit` decimal(18,4) NOT NULL DEFAULT 0.0000,
  `sell_total_ht` decimal(18,2) NOT NULL DEFAULT 0.00,
  `vat_applicable` tinyint(1) NOT NULL DEFAULT 0,
  `vat_rate` decimal(6,4) NOT NULL DEFAULT 0.1925,
  `sell_total_vat` decimal(18,2) NOT NULL DEFAULT 0.00,
  `sell_total_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `margin_amount` decimal(18,2) NOT NULL DEFAULT 0.00,
  `margin_percent` decimal(9,4) NOT NULL DEFAULT 0.0000,
  `quote_remarks` varchar(255) DEFAULT NULL,
  `print_on_quote` tinyint(1) NOT NULL DEFAULT 1,
  `is_ad_hoc` tinyint(1) NOT NULL DEFAULT 0,
  `source_costing_line_id` char(36) DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `marketing_campaign`
--

CREATE TABLE `marketing_campaign` (
  `campaign_id` char(36) NOT NULL,
  `campaign_name` varchar(150) NOT NULL,
  `platform` enum('META','GOOGLE','LINKEDIN','EMAIL','OFFLINE','OTHER') NOT NULL,
  `start_date` date NOT NULL,
  `end_date` date DEFAULT NULL,
  `budget_amount` decimal(15,2) DEFAULT NULL,
  `currency` enum('XAF','USD','EUR','GBP','OTHER') NOT NULL DEFAULT 'XAF',
  `target_service` varchar(80) DEFAULT NULL,
  `leads_generated` int(11) NOT NULL DEFAULT 0,
  `opportunities_created` int(11) NOT NULL DEFAULT 0,
  `conversions_won` int(11) NOT NULL DEFAULT 0,
  `campaign_owner_user_id` int(11) NOT NULL,
  `status` enum('DRAFT','ACTIVE','PAUSED','COMPLETED','CANCELLED') NOT NULL DEFAULT 'DRAFT',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime DEFAULT NULL ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `marketing_campaigns`
--

CREATE TABLE `marketing_campaigns` (
  `id` char(36) NOT NULL,
  `name` varchar(200) NOT NULL,
  `platform` enum('META','GOOGLE','LINKEDIN','EMAIL','OFFLINE','OTHER') NOT NULL,
  `start_date` date NOT NULL,
  `end_date` date DEFAULT NULL,
  `budget_amount` decimal(14,2) NOT NULL DEFAULT 0.00,
  `currency` char(3) NOT NULL DEFAULT 'XAF',
  `target_service` varchar(50) NOT NULL DEFAULT 'ALL',
  `leads` int(11) NOT NULL DEFAULT 0,
  `opportunities` int(11) NOT NULL DEFAULT 0,
  `won` int(11) NOT NULL DEFAULT 0,
  `status` enum('PLANNED','ACTIVE','PAUSED','COMPLETED') NOT NULL DEFAULT 'PLANNED',
  `owner_name` varchar(120) NOT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime DEFAULT NULL ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `marketing_campaigns`
--

INSERT INTO `marketing_campaigns` (`id`, `name`, `platform`, `start_date`, `end_date`, `budget_amount`, `currency`, `target_service`, `leads`, `opportunities`, `won`, `status`, `owner_name`, `created_by_user_id`, `created_at`, `updated_at`) VALUES
('69fa1287-17ba-4501-87d3-3f81565fece0', 'Ezzron', 'LINKEDIN', '2026-01-14', NULL, 120000.00, 'XAF', 'ALL', 3033, 101, 30, 'PLANNED', 'Current User', 4, '2026-01-02 22:14:42', '2026-01-11 02:12:05');

-- --------------------------------------------------------

--
-- Table structure for table `notification_queue`
--

CREATE TABLE `notification_queue` (
  `notification_id` bigint(20) NOT NULL,
  `user_id` int(11) NOT NULL,
  `title` varchar(150) NOT NULL,
  `body` text DEFAULT NULL,
  `entity_type` varchar(60) DEFAULT NULL,
  `entity_id` varchar(64) DEFAULT NULL,
  `severity` enum('INFO','WARNING','ACTION_REQUIRED','CRITICAL') NOT NULL DEFAULT 'INFO',
  `status` enum('OPEN','ACKNOWLEDGED','DONE') NOT NULL DEFAULT 'OPEN',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `acknowledged_at` datetime DEFAULT NULL,
  `done_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `ocr_line`
--

CREATE TABLE `ocr_line` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `ocr_id` varchar(20) NOT NULL,
  `costing_line_id` char(36) NOT NULL,
  `line_no` int(11) NOT NULL,
  `item_code` varchar(50) DEFAULT NULL,
  `item_description` varchar(255) DEFAULT NULL,
  `budget_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `actual_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `doc_ref` varchar(255) DEFAULT NULL,
  `doc_required` tinyint(1) NOT NULL DEFAULT 0,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `ocr_master`
--

CREATE TABLE `ocr_master` (
  `ocr_id` varchar(20) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `costing_id` char(36) NOT NULL,
  `costing_ref` varchar(25) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `client_name_cached` varchar(150) NOT NULL,
  `service_type` varchar(60) NOT NULL,
  `service_territory` varchar(50) DEFAULT NULL,
  `status` enum('DRAFT','SUBMITTED','REJECTED','VALIDATED') NOT NULL DEFAULT 'DRAFT',
  `total_budget_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `total_actual_ttc` decimal(18,2) NOT NULL DEFAULT 0.00,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `submitted_by_user_id` int(11) DEFAULT NULL,
  `submitted_at` datetime DEFAULT NULL,
  `validated_by_user_id` int(11) DEFAULT NULL,
  `validated_at` datetime DEFAULT NULL,
  `rejected_by_user_id` int(11) DEFAULT NULL,
  `rejected_at` datetime DEFAULT NULL,
  `reject_reason` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `operations_file_master`
--

CREATE TABLE `operations_file_master` (
  `operations_file_reference` varchar(11) NOT NULL,
  `details_json` longtext NOT NULL,
  `legacy_reference` varchar(50) DEFAULT NULL,
  `opportunity_id` char(36) NOT NULL,
  `link_opportunity` tinyint(1) NOT NULL DEFAULT 1,
  `costing_id` varchar(255) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `costing_ref` varchar(255) NOT NULL,
  `total_ht` varchar(255) NOT NULL,
  `client_bill_to` varchar(150) DEFAULT NULL,
  `service_type` enum('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','AIR_FREIGHT_IMPORT','AIR_FREIGHT_EXPORT','HINTERLAND_TRANSIT','INLAND_TRANSPORTATION','WAREHOUSING','END_TO_END_AIR_FREIGHT','END_TO_END_SEA_FREIGHT','BUSINESS_REPRESENTATION') NOT NULL,
  `service_territory` enum('DOMESTIC_INLAND','PORT_AIRPORT_ZONE','INTERNATIONAL_IMPORT','INTERNATIONAL_EXPORT','TRANSIT_HINTERLAND','END_TO_END_INTERNATIONAL') NOT NULL,
  `voyage_no` varchar(80) DEFAULT NULL,
  `port_of_loading` varchar(120) DEFAULT NULL,
  `port_of_delivery` varchar(120) DEFAULT NULL,
  `commodity` varchar(150) DEFAULT NULL,
  `commodity_desc` varchar(255) DEFAULT NULL,
  `gross_weight` decimal(12,2) DEFAULT NULL,
  `weight_unit` enum('KG','TON','LB') DEFAULT 'KG',
  `incoterm` varchar(10) DEFAULT NULL,
  `marks_numbers` text DEFAULT NULL,
  `place_receipt` varchar(150) DEFAULT NULL,
  `place_delivery` varchar(150) DEFAULT NULL,
  `eta` datetime DEFAULT NULL,
  `ata` datetime DEFAULT NULL,
  `sea_bl` varchar(60) DEFAULT NULL,
  `sea_vessel` varchar(120) DEFAULT NULL,
  `sea_voyage` varchar(60) DEFAULT NULL,
  `sea_pol` varchar(80) DEFAULT NULL,
  `sea_pod` varchar(80) DEFAULT NULL,
  `air_mawb` varchar(60) DEFAULT NULL,
  `air_airline` varchar(80) DEFAULT NULL,
  `air_flightno` varchar(40) DEFAULT NULL,
  `air_origin` varchar(20) DEFAULT NULL,
  `air_dest` varchar(20) DEFAULT NULL,
  `inland_truck` varchar(60) DEFAULT NULL,
  `inland_decl` varchar(80) DEFAULT NULL,
  `inland_border` varchar(255) DEFAULT NULL,
  `warehouse_loc` varchar(150) DEFAULT NULL,
  `warehouse_bonded` enum('BONDED','NON_BONDED') DEFAULT NULL,
  `warehouse_stockin` date DEFAULT NULL,
  `rep_scope` text DEFAULT NULL,
  `rep_contact` varchar(150) DEFAULT NULL,
  `package_count` int(11) DEFAULT NULL,
  `operations_status` enum('NOT_AWARDED','OPEN','IN_PROGRESS','OPERATIONALLY_COMPLETED','FINANCIALLY_PENDING','CLOSED') NOT NULL DEFAULT 'OPEN',
  `margin` decimal(18,2) NOT NULL DEFAULT 0.00,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `expected_delivery_time` datetime DEFAULT NULL,
  `current_stage_index` tinyint(3) UNSIGNED NOT NULL DEFAULT 0,
  `current_stage_updated_at` datetime DEFAULT NULL,
  `current_stage_updated_by_user_id` int(11) DEFAULT NULL,
  `m0_completed_at` datetime DEFAULT NULL,
  `m0_location` varchar(150) DEFAULT NULL,
  `m0_reference` varchar(120) DEFAULT NULL,
  `m0_notes` text DEFAULT NULL,
  `m1_completed_at` datetime DEFAULT NULL,
  `m1_location` varchar(150) DEFAULT NULL,
  `m1_reference` varchar(120) DEFAULT NULL,
  `m1_notes` text DEFAULT NULL,
  `m2_completed_at` datetime DEFAULT NULL,
  `m2_location` varchar(150) DEFAULT NULL,
  `m2_reference` varchar(120) DEFAULT NULL,
  `m2_notes` text DEFAULT NULL,
  `m3_completed_at` datetime DEFAULT NULL,
  `m3_location` varchar(150) DEFAULT NULL,
  `m3_reference` varchar(120) DEFAULT NULL,
  `m3_notes` text DEFAULT NULL,
  `m4_completed_at` datetime DEFAULT NULL,
  `m4_location` varchar(150) DEFAULT NULL,
  `m4_reference` varchar(120) DEFAULT NULL,
  `m4_notes` text DEFAULT NULL,
  `m5_completed_at` datetime DEFAULT NULL,
  `m5_location` varchar(150) DEFAULT NULL,
  `m5_reference` varchar(120) DEFAULT NULL,
  `m5_notes` text DEFAULT NULL,
  `m6_completed_at` datetime DEFAULT NULL,
  `m6_location` varchar(150) DEFAULT NULL,
  `m6_reference` varchar(120) DEFAULT NULL,
  `m6_notes` text DEFAULT NULL,
  `m7_completed_at` datetime DEFAULT NULL,
  `m7_location` varchar(150) DEFAULT NULL,
  `m7_reference` varchar(120) DEFAULT NULL,
  `m7_notes` text DEFAULT NULL,
  `m8_completed_at` datetime DEFAULT NULL,
  `m8_location` varchar(150) DEFAULT NULL,
  `m8_reference` varchar(120) DEFAULT NULL,
  `m8_notes` text DEFAULT NULL,
  `m9_completed_at` datetime DEFAULT NULL,
  `m9_location` varchar(150) DEFAULT NULL,
  `m9_reference` varchar(120) DEFAULT NULL,
  `m9_notes` text DEFAULT NULL,
  `m10_completed_at` datetime DEFAULT NULL,
  `m10_location` varchar(150) DEFAULT NULL,
  `m10_reference` varchar(120) DEFAULT NULL,
  `m10_notes` text DEFAULT NULL,
  `m11_completed_at` datetime DEFAULT NULL,
  `m11_location` varchar(150) DEFAULT NULL,
  `m11_reference` varchar(120) DEFAULT NULL,
  `m11_notes` text DEFAULT NULL,
  `m12_completed_at` datetime DEFAULT NULL,
  `m12_location` varchar(150) DEFAULT NULL,
  `m12_reference` varchar(120) DEFAULT NULL,
  `m12_notes` text DEFAULT NULL,
  `m13_completed_at` datetime DEFAULT NULL,
  `m13_location` varchar(150) DEFAULT NULL,
  `m13_reference` varchar(120) DEFAULT NULL,
  `m13_notes` text DEFAULT NULL,
  `proforma_invoice_id` char(36) DEFAULT NULL,
  `proforma_invoice_amount` decimal(15,2) DEFAULT 0.00,
  `final_invoice_id` char(36) DEFAULT NULL,
  `final_invoice_amount` decimal(15,2) DEFAULT 0.00,
  `final_invoice_due_date` date DEFAULT NULL,
  `ocr_id` varchar(20) DEFAULT NULL,
  `ocr_amount` decimal(18,2) NOT NULL DEFAULT 0.00,
  `ocr_status` enum('DRAFT','SUBMITTED','REJECTED','VALIDATED') DEFAULT NULL,
  `ocr_linked_at` datetime DEFAULT NULL,
  `margin_simulator_id` char(36) DEFAULT NULL,
  `margin_simulator_amount` decimal(15,2) DEFAULT 0.00,
  `quote_id` char(36) DEFAULT NULL,
  `quote_amount` decimal(15,2) DEFAULT 0.00,
  `cash_request_id` char(36) DEFAULT NULL,
  `cash_request_amount` decimal(15,2) DEFAULT 0.00,
  `debt_management_ids` text DEFAULT NULL COMMENT 'Comma separated list of active engagement IDs',
  `total_debt_amount` decimal(15,2) DEFAULT 0.00 COMMENT 'Total active debt for this file'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `operations_file_master`
--

INSERT INTO `operations_file_master` (`operations_file_reference`, `details_json`, `legacy_reference`, `opportunity_id`, `link_opportunity`, `costing_id`, `client_id`, `costing_ref`, `total_ht`, `client_bill_to`, `service_type`, `service_territory`, `voyage_no`, `port_of_loading`, `port_of_delivery`, `commodity`, `commodity_desc`, `gross_weight`, `weight_unit`, `incoterm`, `marks_numbers`, `place_receipt`, `place_delivery`, `eta`, `ata`, `sea_bl`, `sea_vessel`, `sea_voyage`, `sea_pol`, `sea_pod`, `air_mawb`, `air_airline`, `air_flightno`, `air_origin`, `air_dest`, `inland_truck`, `inland_decl`, `inland_border`, `warehouse_loc`, `warehouse_bonded`, `warehouse_stockin`, `rep_scope`, `rep_contact`, `package_count`, `operations_status`, `margin`, `created_by_user_id`, `created_at`, `updated_at`, `expected_delivery_time`, `current_stage_index`, `current_stage_updated_at`, `current_stage_updated_by_user_id`, `m0_completed_at`, `m0_location`, `m0_reference`, `m0_notes`, `m1_completed_at`, `m1_location`, `m1_reference`, `m1_notes`, `m2_completed_at`, `m2_location`, `m2_reference`, `m2_notes`, `m3_completed_at`, `m3_location`, `m3_reference`, `m3_notes`, `m4_completed_at`, `m4_location`, `m4_reference`, `m4_notes`, `m5_completed_at`, `m5_location`, `m5_reference`, `m5_notes`, `m6_completed_at`, `m6_location`, `m6_reference`, `m6_notes`, `m7_completed_at`, `m7_location`, `m7_reference`, `m7_notes`, `m8_completed_at`, `m8_location`, `m8_reference`, `m8_notes`, `m9_completed_at`, `m9_location`, `m9_reference`, `m9_notes`, `m10_completed_at`, `m10_location`, `m10_reference`, `m10_notes`, `m11_completed_at`, `m11_location`, `m11_reference`, `m11_notes`, `m12_completed_at`, `m12_location`, `m12_reference`, `m12_notes`, `m13_completed_at`, `m13_location`, `m13_reference`, `m13_notes`, `proforma_invoice_id`, `proforma_invoice_amount`, `final_invoice_id`, `final_invoice_amount`, `final_invoice_due_date`, `ocr_id`, `ocr_amount`, `ocr_status`, `ocr_linked_at`, `margin_simulator_id`, `margin_simulator_amount`, `quote_id`, `quote_amount`, `cash_request_id`, `cash_request_amount`, `debt_management_ids`, `total_debt_amount`) VALUES
('SL1093552EF', '{\"linkOpportunity\":true,\"oppIdField\":\"Opps codd\",\"clientBillTo\":\"SLAS-CL-0001304\",\"serviceTerritory\":\"TRANSIT_HINTERLAND\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'Opps codd', 1, '', 'SLAS-CL-0001304', '0', '0', NULL, 'END_TO_END_SEA_FREIGHT', 'TRANSIT_HINTERLAND', NULL, NULL, NULL, 'Pharmaceuticals', NULL, NULL, 'KG', 'EXW', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'FINANCIALLY_PENDING', 0.00, 4, '2026-01-08 02:25:29', '2026-01-08 02:25:29', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL1595994SM', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-2026-916095\",\"clientBillTo\":\"SLAS-CL-0001304\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"899.00\",\"weightUnit\":\"KG\",\"pkgCount\":\"9\",\"incoterm\":\"EXW\",\"marksNumbers\":\"10*20\'*DC\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-01-16T20:34\",\"ataField\":\"2026-01-09T20:34\",\"expectedDeliveryTime\":\"2026-01-09T20:34\",\"sea_bl\":\"yuyyuyu\",\"sea_vessel\":\"uyyuyuy\",\"sea_voyage\":\"56\",\"sea_pol\":\"Douala, Cameroon\",\"sea_pod\":\"Yaounde Cameroon\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-2026-916095', 1, '', 'SLAS-CL-0001304', '0', '0', NULL, 'SEA_FREIGHT_IMPORT', 'DOMESTIC_INLAND', NULL, NULL, NULL, '15000', 'Organisation cost', 899.00, 'KG', 'EXW', '10*20\'*DC', 'yes', 'zaria', '2026-01-16 20:34:00', '2026-01-09 20:34:00', 'yuyyuyu', 'uyyuyuy', '56', 'Douala, Cameroon', 'Yaounde Cameroon', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 9, 'IN_PROGRESS', 0.00, 4, '2026-01-07 20:36:12', '2026-01-09 19:56:06', '2026-01-09 20:34:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL2104885WH', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-2026-1945916\",\"clientBillTo\":\"SLAS-CL-0001303\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"0.001\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"06*20\'*HC, 78*40\'*HC\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-2026-1945916', 1, '', 'SLAS-CL-0001303', '0', '0', NULL, 'WAREHOUSING', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'Pharmaceuticals', 'Organisation cost', 0.00, 'KG', 'EXW', '06*20\'*HC, 78*40\'*HC', 'yes', 'zaria', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'BONDED', NULL, NULL, NULL, 1, 'OPEN', 0.00, 4, '2026-01-08 02:46:47', '2026-01-08 02:46:47', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL2200216WH', '{\"linkOpportunity\":true,\"oppIdField\":\"9c8a2d57-ba5b-4b43-a776-0d2fe60cdc9f\",\"clientBillTo\":\"SLAS-CL-000003\",\"serviceTerritory\":\"INTERNATIONAL_IMPORT\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"-1*20\'*HC\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, '9c8a2d57-ba5b-4b43-a776-0d2fe60cdc9f', 1, '', 'SLAS-CL-000003', '0', '0', NULL, 'WAREHOUSING', 'INTERNATIONAL_IMPORT', NULL, NULL, NULL, '15000', 'Organisation cost', NULL, 'KG', 'EXW', '-1*20\'*HC', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'BONDED', NULL, NULL, NULL, NULL, 'IN_PROGRESS', 0.00, 4, '2026-01-07 21:50:51', '2026-01-07 22:54:17', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL2617934EF', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-324-137\",\"clientBillTo\":\"SLAS-CL-000002\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"0.001\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-324-137', 1, '', 'SLAS-CL-000002', '0', '0', NULL, 'END_TO_END_SEA_FREIGHT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'Pharmaceuticals', 'Organisation cost', 0.00, 'KG', 'EXW', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 1, 'NOT_AWARDED', 0.00, 4, '2026-01-08 02:29:36', '2026-01-08 02:29:36', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL2618339AM', '{\"linkOpportunity\":true,\"oppIdField\":\"b8e48d8e-b368-472a-918d-345a6b9a850a\",\"clientBillTo\":\"SLAS-CL-0001306\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"78\",\"weightUnit\":\"KG\",\"pkgCount\":\"10\",\"incoterm\":\"EXW\",\"marksNumbers\":\"12*45\'*OT\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-02-07T21:42\",\"ataField\":\"2026-01-04T21:42\",\"expectedDeliveryTime\":\"2025-12-29T21:42\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"ty\",\"air_airline\":\"uhi\",\"air_flightno\":\"456\",\"air_origin\":\"ygyu\",\"air_dest\":\"yguy\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'b8e48d8e-b368-472a-918d-345a6b9a850a', 1, '', 'SLAS-CL-0001306', '0', '0', NULL, 'AIR_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, '15000', 'Organisation cost', 78.00, 'KG', 'EXW', '12*45\'*OT', 'yes', 'zaria', '2026-02-07 21:42:00', '2026-01-04 21:42:00', NULL, NULL, NULL, NULL, NULL, 'ty', 'uhi', '456', 'ygyu', 'yguy', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 10, 'NOT_AWARDED', 0.00, 4, '2026-01-07 21:43:20', '2026-01-07 21:43:20', '2025-12-29 21:42:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL3144170AM', '{\"linkOpportunity\":true,\"oppIdField\":\"b8e4878\",\"clientBillTo\":\"SLAS-CL-0001301\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"0.002\",\"weightUnit\":\"KG\",\"pkgCount\":\"3\",\"incoterm\":\"EXW\",\"marksNumbers\":\"02*20\'*FR\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"\",\"etaField\":\"2026-01-24T02:52\",\"ataField\":\"2026-01-19T02:52\",\"expectedDeliveryTime\":\"2026-01-31T02:52\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'b8e4878', 1, 'a8a504a6-2546-4fb6-83db-993244048ba6', 'SLAS-CL-0001301', '0', '0', NULL, 'AIR_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'Pharmaceuticals', 'Organisation cost', 0.00, 'KG', 'EXW', '02*20\'*FR', 'yes', NULL, '2026-01-24 02:52:00', '2026-01-19 02:52:00', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 3, 'IN_PROGRESS', 0.00, 4, '2026-01-08 02:52:50', '2026-01-09 10:29:01', '2026-01-31 02:52:00', 1, '2026-01-08 03:26:21', 4, '0000-00-00 00:00:00', '', '', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL3475926IT', '{\"linkOpportunity\":true,\"oppIdField\":\"6f3807a4-940e-450c-a090-75332147ff12\",\"clientBillTo\":\"SLAS-CL-0001301\",\"serviceTerritory\":\"INTERNATIONAL_IMPORT\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Malacur and others\",\"grossWeight\":\"0.001\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"01*40\'*HC\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-01-02T01:37\",\"ataField\":\"2025-12-31T01:37\",\"expectedDeliveryTime\":\"2026-01-01T01:37\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"211221\",\"inland_decl\":\"1300595\",\"inland_border\":\"13\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, '6f3807a4-940e-450c-a090-75332147ff12', 1, '', 'SLAS-CL-0001301', '0', '0', NULL, 'INLAND_TRANSPORTATION', 'INTERNATIONAL_IMPORT', NULL, NULL, NULL, '15000', 'Malacur and others', 0.00, 'KG', 'EXW', '01*40\'*HC', 'yes', 'zaria', '2026-01-02 01:37:00', '2025-12-31 01:37:00', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '211221', '1300595', '13', NULL, NULL, NULL, NULL, NULL, 1, 'IN_PROGRESS', 0.00, 4, '2026-01-08 01:38:10', '2026-01-08 01:38:10', '2026-01-01 01:37:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL3879470WH', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-2026-6636978\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"hjjhh\",\"commodityDesc\":\"Malacur and others\",\"grossWeight\":\"0.002\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"01*40\'*HC\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"yul\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"2026-01-27\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-2026-6636978', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'WAREHOUSING', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'hjjhh', 'Malacur and others', 0.00, 'KG', 'EXW', '01*40\'*HC', 'yes', 'zaria', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'yul', 'BONDED', '2026-01-27', NULL, NULL, 1, 'FINANCIALLY_PENDING', 0.00, 4, '2026-01-08 02:55:29', '2026-01-08 02:55:29', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4070001SF', '{}', NULL, '00000000-0000-0000-0000-000000000001', 1, '', 'SLAS-CL-000001', '0', '0', 'Dangote Cement Plc', 'SEA_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', NULL, 'Shanghai Port', 'Douala Port', 'Cement Clinker', NULL, 1250.50, 'TON', 'CIF', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'CN-SHA', 'CM-DLA', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'IN_PROGRESS', 0.00, 1, '2026-01-06 03:55:04', '2026-01-11 13:36:53', '2026-01-24 03:55:04', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4070002IN', '{\"linkOpportunity\":false,\"oppIdField\":\"00000000-0000-0000-0000-000000000002\",\"clientBillTo\":\"SLAS-CL-000002\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"Telecom Equipment\",\"commodityDesc\":\"\",\"grossWeight\":\"18.20\",\"weightUnit\":\"\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"78*20\'*OT\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-01-01T16:00\",\"ataField\":\"2026-01-08T16:00\",\"expectedDeliveryTime\":\"2026-02-06T16:07\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"211221\",\"inland_decl\":\"1300595\",\"inland_border\":\"13\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, '00000000-0000-0000-0000-000000000002', 0, '', 'SLAS-CL-000002', '0', '0', NULL, 'INLAND_TRANSPORTATION', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'Telecom Equipment', NULL, 18.20, 'KG', 'EXW', '78*20\'*OT', 'yes', 'zaria', '2026-01-01 16:00:00', '2026-01-08 16:00:00', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '211221', '1300595', '13', NULL, NULL, NULL, NULL, NULL, NULL, 'NOT_AWARDED', 0.00, 1, '2026-01-06 03:55:27', '2026-01-11 13:36:58', '2026-02-06 16:07:00', 3, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 1.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4070007EF', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-098860\",\"clientBillTo\":\"SLAS-CL-000002\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"99988978\",\"incoterm\":\"EXW\",\"marksNumbers\":\"05*20\'DC\",\"placeReceipt\":\"19\",\"placeDelivery\":\"0099\",\"etaField\":\"2026-01-03T16:50\",\"ataField\":\"2026-01-30T16:45\",\"expectedDeliveryTime\":\"2026-01-05T16:45\",\"sea_bl\":\"292837\",\"sea_vessel\":\"Kenny\",\"sea_voyage\":\"99\",\"sea_pol\":\"china\",\"sea_pod\":\"india\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-098860', 1, '', 'SLAS-CL-000002', '0', '0', NULL, 'END_TO_END_SEA_FREIGHT', 'DOMESTIC_INLAND', '99', 'china', 'india', 'yuu', 'yuu', NULL, 'KG', 'EXW', '05*20\'DC', '19', '0099', '2026-01-03 16:50:00', '2026-01-30 16:45:00', '292837', 'Kenny', '99', 'china', 'india', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 99988978, 'OPEN', 0.00, 4, '2026-01-03 16:45:39', '2026-01-06 03:22:48', '2026-01-05 16:45:00', 1, '2026-01-06 03:22:48', 4, '0000-00-00 00:00:00', 'Duola', 'BL123456', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4213483SM', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-098866567\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"INTERNATIONAL_EXPORT\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"865.00\",\"weightUnit\":\"TONNE\",\"pkgCount\":\"9876\",\"incoterm\":\"FCA\",\"marksNumbers\":\"05*20\'RF\",\"placeReceipt\":\"19\",\"placeDelivery\":\"0099\",\"etaField\":\"2026-01-02T16:53\",\"ataField\":\"2026-01-01T16:53\",\"expectedDeliveryTime\":\"2026-03-07T20:57\",\"sea_bl\":\"292837\",\"sea_vessel\":\"Kenny\",\"sea_voyage\":\"99\",\"sea_pol\":\"ukrii\",\"sea_pod\":\"brazill\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-098866567', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'SEA_FREIGHT_IMPORT', 'INTERNATIONAL_EXPORT', '99', 'Ukraine', 'brazill', 'yuu', 'yuu', 865.00, '', 'FCA', '05*20\'RF', '19', '0099', '2026-01-02 16:53:00', '2026-01-01 16:53:00', '292837', 'Kenny', '99', 'ukrii', 'brazill', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 9876, 'NOT_AWARDED', 0.00, 4, '2026-01-03 16:58:34', '2026-01-06 04:00:23', '2026-03-07 20:57:00', 2, '2026-01-03 18:39:28', 4, '0000-00-00 00:00:00', '', '', '', '0000-00-00 00:00:00', '', '', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4463206IT', '{\"linkOpportunity\":true,\"oppIdField\":\"9cIOYTFGH\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"Telecom Equipment\",\"commodityDesc\":\"\",\"grossWeight\":\"0.002\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"2026-01-23T03:22\",\"ataField\":\"2026-01-21T03:22\",\"expectedDeliveryTime\":\"2026-01-02T03:23\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, '9cIOYTFGH', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'INLAND_TRANSPORTATION', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'Telecom Equipment', NULL, 0.00, 'KG', 'EXW', NULL, NULL, NULL, '2026-01-23 03:22:00', '2026-01-21 03:22:00', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 1, 'OPEN', 0.00, 4, '2026-01-08 03:23:17', '2026-01-08 03:23:17', '2026-01-02 03:23:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL4721083AM', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-0988\",\"clientBillTo\":\"CL-0001\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"9998.998\",\"weightUnit\":\"KG\",\"pkgCount\":\"0987\",\"incoterm\":\"EXW\",\"marksNumbers\":\"789798\",\"placeReceipt\":\"19\",\"placeDelivery\":\"87\",\"etaField\":\"2026-01-02T10:48\",\"ataField\":\"2026-01-31T10:48\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"9876\",\"air_airline\":\"de\",\"air_flightno\":\"9098\",\"air_origin\":\"889879\",\"air_dest\":\"8987878\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-0988', 1, '', 'CL-0001', '0', '0', NULL, 'AIR_FREIGHT_IMPORT', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'yuu', NULL, 9999.00, 'KG', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 987, 'OPEN', 0.00, 4, '2026-01-02 10:50:07', '2026-01-11 13:34:08', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 1.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL5341152WH', '{\"linkOpportunity\":true,\"oppIdField\":\"sduajcxcac\",\"clientBillTo\":\"SLAS-CL-0001301\",\"serviceTerritory\":\"INTERNATIONAL_IMPORT\",\"commodityShort\":\"Electronics\",\"commodityDesc\":\"Televisions, Fridges, Laptops, Hair dryer, A/cs, Fans\",\"grossWeight\":\"32\",\"weightUnit\":\"KG\",\"pkgCount\":\"32\",\"incoterm\":\"EXW\",\"marksNumbers\":\"13*40\'DC\",\"placeReceipt\":\"3\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"32dc\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"2026-01-12\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'sduajcxcac', 1, '', 'SLAS-CL-0001301', '', '', NULL, 'WAREHOUSING', 'INTERNATIONAL_IMPORT', NULL, NULL, NULL, 'Electronics', 'Televisions, Fridges, Laptops, Hair dryer, A/cs, Fans', 32.00, 'KG', 'EXW', '13*40\'DC', '3', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '32dc', 'BONDED', '2026-01-12', NULL, NULL, 32, 'NOT_AWARDED', 0.00, 4, '2026-01-12 19:22:03', '2026-01-12 19:22:03', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL5542734IT', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-324-13\",\"clientBillTo\":\"SLAS-CL-000002\",\"serviceTerritory\":\"INTERNATIONAL_EXPORT\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"05*23\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-01-06T03:26\",\"ataField\":\"2026-01-16T02:26\",\"expectedDeliveryTime\":\"2026-01-29T02:30\",\"sea_bl\":\"yuyyuyu\",\"sea_vessel\":\"uyyuyuy\",\"sea_voyage\":\"56\",\"sea_pol\":\"yuo\",\"sea_pod\":\"88\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-324-13', 1, '', 'SLAS-CL-000002', '0', '0', NULL, 'SEA_FREIGHT_EXPORT', 'INTERNATIONAL_EXPORT', '56', 'yuo', '88', '15000', 'Organisation cost', NULL, 'KG', 'EXW', '05*23', 'yes', 'zaria', '2026-01-06 03:26:00', '2026-01-16 02:26:00', 'yuyyuyu', 'uyyuyuy', '56', 'yuo', '88', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'IN_PROGRESS', 0.00, 4, '2026-01-06 02:26:50', '2026-01-11 13:37:01', '2026-01-29 02:30:00', 1, '2026-01-06 03:20:54', 4, '0000-00-00 00:00:00', 'Duola', 'BL123456', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 1.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL6532434WH', '{\"linkOpportunity\":true,\"oppIdField\":\"oppouytg\",\"clientBillTo\":\"SLAS-CL-0001303\",\"serviceTerritory\":\"TRANSIT_HINTERLAND\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'oppouytg', 1, '', 'SLAS-CL-0001303', '0', '0', NULL, 'WAREHOUSING', 'TRANSIT_HINTERLAND', NULL, NULL, NULL, 'Pharmaceuticals', NULL, NULL, 'KG', 'EXW', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'BONDED', NULL, NULL, NULL, NULL, 'IN_PROGRESS', 0.00, 4, '2026-01-08 02:57:48', '2026-01-08 02:57:48', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL6690065AX', '[]', NULL, 'opp-09886', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'AIR_FREIGHT_EXPORT', 'INTERNATIONAL_IMPORT', NULL, NULL, NULL, 'yuu', NULL, 90.00, 'KG', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 89, 'NOT_AWARDED', 0.00, 4, '2026-01-03 14:45:01', '2026-01-03 14:45:30', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL6849015WH', '{\"linkOpportunity\":true,\"oppIdField\":\"opp65688778\",\"clientBillTo\":\"SLAS-CL-0001303\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"15000\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"0.001\",\"weightUnit\":\"KG\",\"pkgCount\":\"1\",\"incoterm\":\"EXW\",\"marksNumbers\":\"01*40\'*RF\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"yul\",\"warehouse_bonded\":\"BONDED\",\"warehouse_stockin\":\"2026-01-02\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp65688778', 1, '', 'SLAS-CL-0001303', '0', '0', NULL, 'WAREHOUSING', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, '15000', 'Organisation cost', 0.00, 'KG', 'EXW', '01*40\'*RF', 'yes', 'zaria', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'yul', 'BONDED', '2026-01-02', NULL, NULL, 1, 'OPERATIONALLY_COMPLETED', 0.00, 4, '2026-01-08 01:48:42', '2026-01-11 13:37:04', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL6985274IT', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-098300\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"0.002\",\"weightUnit\":\"TONNE\",\"pkgCount\":\"2\",\"incoterm\":\"FAS\",\"marksNumbers\":\"\",\"placeReceipt\":\"19\",\"placeDelivery\":\"0099\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"\",\"sea_voyage\":\"\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-098300', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'INLAND_TRANSPORTATION', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'yuu', NULL, 0.00, '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 2, 'IN_PROGRESS', 0.00, 4, '2026-01-03 15:57:11', '2026-01-11 13:34:17', NULL, 1, '2026-01-03 18:40:47', 4, '0000-00-00 00:00:00', '', '', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 1.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL7419963SX', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-2026-663674\",\"clientBillTo\":\"SLAS-CL-0001301\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"Organisation cost\",\"grossWeight\":\"34.00\",\"weightUnit\":\"KG\",\"pkgCount\":\"889\",\"incoterm\":\"FAS\",\"marksNumbers\":\"12*20\'*HC\",\"placeReceipt\":\"yes\",\"placeDelivery\":\"zaria\",\"etaField\":\"2026-01-16T17:32\",\"ataField\":\"2026-01-22T17:32\",\"expectedDeliveryTime\":\"2025-12-29T17:32\",\"sea_bl\":\"yuyyuyu\",\"sea_vessel\":\"uyyuyuy\",\"sea_voyage\":\"56\",\"sea_pol\":\"yuo\",\"sea_pod\":\"88\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-2026-663674', 1, '', 'SLAS-CL-0001301', '0', '0', NULL, 'SEA_FREIGHT_EXPORT', 'DOMESTIC_INLAND', '56', 'yuo', '88', 'Pharmaceuticals', 'Organisation cost', 34.00, 'KG', 'FAS', '12*20\'*HC', 'yes', 'zaria', '2026-01-16 17:32:00', '2026-01-22 17:32:00', 'yuyyuyu', 'uyyuyuy', '56', 'yuo', '88', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 889, 'IN_PROGRESS', 0.00, 4, '2026-01-07 17:32:40', '2026-01-11 13:37:09', '2025-12-29 17:32:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL7636005SM', '{\"linkOpportunity\":true,\"oppIdField\":\"OPP-2026-823317\",\"clientBillTo\":\"SLAS-CL-0001302\",\"serviceTerritory\":\"DOMESTIC_INLAND\",\"commodityShort\":\"Electronics\",\"commodityDesc\":\"Televisions, Fridges, Laptops, Hair dryer, A/cs, Fans\",\"grossWeight\":\"90000.00\",\"weightUnit\":\"KG\",\"pkgCount\":\"300\",\"incoterm\":\"DAP\",\"marksNumbers\":\"03*20\'DC, 04*40\'RF\",\"placeReceipt\":\"Shangai, China\",\"placeDelivery\":\"Yaounde, Cameroon\",\"etaField\":\"2026-01-10T23:54\",\"ataField\":\"2026-01-10T09:59\",\"expectedDeliveryTime\":\"2026-01-31T09:00\",\"sea_bl\":\"2345292837 - Maersk\",\"sea_vessel\":\"Rosa Guard\",\"sea_voyage\":\"342 PKs\",\"sea_pol\":\"Shangain\",\"sea_pod\":\"Douala\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'OPP-2026-823317', 1, '', 'SLAS-CL-0001302', '', '', NULL, 'SEA_FREIGHT_IMPORT', 'DOMESTIC_INLAND', NULL, NULL, NULL, 'Electronics', 'Televisions, Fridges, Laptops, Hair dryer, A/cs, Fans', 90000.00, 'KG', 'DAP', '03*20\'DC, 04*40\'RF', 'Shangai, China', 'Yaounde, Cameroon', '2026-01-10 23:54:00', '2026-01-10 09:59:00', '2345292837 - Maersk', 'Rosa Guard', '342 PKs', 'Shangain', 'Douala', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 300, 'OPEN', 0.00, 4, '2026-01-10 09:56:15', '2026-01-11 13:37:17', '2026-01-31 09:00:00', 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL8323964SX', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-097000\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"45678.00\",\"weightUnit\":\"KG\",\"pkgCount\":\"9\",\"incoterm\":\"EXW\",\"marksNumbers\":\"jhjkj\",\"placeReceipt\":\"19\",\"placeDelivery\":\"0099\",\"etaField\":\"2026-01-03T20:19\",\"ataField\":\"2026-01-22T16:19\",\"expectedDeliveryTime\":\"2026-01-21T16:19\",\"sea_bl\":\"292837\",\"sea_vessel\":\"Kenny\",\"sea_voyage\":\"99\",\"sea_pol\":\"99\",\"sea_pod\":\"98\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-097000', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'SEA_FREIGHT_EXPORT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'yuu', NULL, 45678.00, 'KG', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 9, 'NOT_AWARDED', 0.00, 4, '2026-01-03 16:19:43', '2026-01-03 18:38:04', '2026-01-21 16:19:00', 2, '2026-01-03 18:38:04', 4, '0000-00-00 00:00:00', 'china', '900098089', '', '0000-00-00 00:00:00', '', '', '', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL9618779HT', '{\"linkOpportunity\":true,\"oppIdField\":\"ooppiiuui\",\"clientBillTo\":\"SLAS-CL-0001302\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"Pharmaceuticals\",\"commodityDesc\":\"\",\"grossWeight\":\"\",\"weightUnit\":\"KG\",\"pkgCount\":\"\",\"incoterm\":\"EXW\",\"marksNumbers\":\"\",\"placeReceipt\":\"\",\"placeDelivery\":\"\",\"etaField\":\"\",\"ataField\":\"\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"\",\"sea_vessel\":\"ttgutgt\",\"sea_voyage\":\"uu\",\"sea_pol\":\"\",\"sea_pod\":\"\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'ooppiiuui', 1, '', 'SLAS-CL-0001302', '0', '0', NULL, 'SEA_FREIGHT_IMPORT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'Pharmaceuticals', NULL, NULL, 'KG', 'EXW', NULL, NULL, NULL, NULL, NULL, NULL, 'ttgutgt', 'uu', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'IN_PROGRESS', 0.00, 4, '2026-01-08 03:01:08', '2026-01-11 13:37:13', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '1', 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00),
('SL9909339SX', '{\"linkOpportunity\":true,\"oppIdField\":\"opp-09830\",\"clientBillTo\":\"SLAS-CL-000001\",\"serviceTerritory\":\"PORT_AIRPORT_ZONE\",\"commodityShort\":\"yuu\",\"commodityDesc\":\"yuu\",\"grossWeight\":\"88.00\",\"weightUnit\":\"KG\",\"pkgCount\":\"67\",\"incoterm\":\"EXW\",\"marksNumbers\":\"hommie\",\"placeReceipt\":\"19\",\"placeDelivery\":\"0099\",\"etaField\":\"2026-01-23T16:03\",\"ataField\":\"2025-12-30T14:03\",\"expectedDeliveryTime\":\"\",\"sea_bl\":\"292837\",\"sea_vessel\":\"Kenny\",\"sea_voyage\":\"99\",\"sea_pol\":\"99\",\"sea_pod\":\"98\",\"air_mawb\":\"\",\"air_airline\":\"\",\"air_flightno\":\"\",\"air_origin\":\"\",\"air_dest\":\"\",\"inland_truck\":\"\",\"inland_decl\":\"\",\"inland_border\":\"\",\"warehouse_loc\":\"\",\"warehouse_bonded\":\"\",\"warehouse_stockin\":\"\",\"rep_scope\":\"\",\"rep_contact\":\"\"}', NULL, 'opp-09830', 1, '', 'SLAS-CL-000001', '0', '0', NULL, 'SEA_FREIGHT_EXPORT', 'PORT_AIRPORT_ZONE', NULL, NULL, NULL, 'yuu', NULL, 88.00, 'KG', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 67, 'NOT_AWARDED', 0.00, 4, '2026-01-02 12:04:11', '2026-01-03 15:57:28', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, NULL, 0.00, NULL, NULL, NULL, 0.00, NULL, 0.00, NULL, 0.00, NULL, 0.00);

-- --------------------------------------------------------

--
-- Table structure for table `ops_evidence_document`
--

CREATE TABLE `ops_evidence_document` (
  `evidence_id` bigint(20) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `document_type` enum('QUOTATION','COMMERCIAL_INSTRUCTIONS','CLIENT_PO_OR_CONFIRMATION','BILL_OF_LADING','AWB','CUSTOMS_DECLARATION','DUTIES_TAXES_RECEIPT','DELIVERY_NOTE_POD','WAREHOUSE_GATE_IN','WAREHOUSE_GATE_OUT','INVOICE','PAYMENT_PROOF','OTHER') NOT NULL,
  `storage_mode` enum('UPLOAD','HARD_COPY_REF') NOT NULL,
  `file_ref` varchar(255) DEFAULT NULL,
  `hard_copy_ref_no` varchar(100) DEFAULT NULL,
  `hard_copy_location` varchar(150) DEFAULT NULL,
  `checksum_sha256` char(64) DEFAULT NULL,
  `uploaded_by_user_id` int(11) NOT NULL,
  `uploaded_at` datetime NOT NULL DEFAULT current_timestamp(),
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `deactivated_reason` text DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `ops_holds`
--

CREATE TABLE `ops_holds` (
  `hold_id` bigint(20) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `hold_reason_code` varchar(80) NOT NULL,
  `hold_notes` text NOT NULL,
  `severity` enum('LOW','MEDIUM','HIGH','CRITICAL') NOT NULL DEFAULT 'MEDIUM',
  `owner_user_id` int(11) NOT NULL,
  `placed_by_user_id` int(11) NOT NULL,
  `placed_at` datetime NOT NULL DEFAULT current_timestamp(),
  `status` enum('ACTIVE','RELEASED') NOT NULL DEFAULT 'ACTIVE',
  `release_notes` text DEFAULT NULL,
  `released_by_user_id` int(11) DEFAULT NULL,
  `released_at` datetime DEFAULT NULL,
  `release_evidence_ids` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`release_evidence_ids`))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `ops_milestone_instance`
--

CREATE TABLE `ops_milestone_instance` (
  `id` bigint(20) NOT NULL,
  `operations_file_reference` varchar(11) NOT NULL,
  `template_version_no` int(11) NOT NULL,
  `stage_seq` int(11) NOT NULL,
  `stage_code` varchar(60) NOT NULL,
  `status` enum('PENDING','IN_PROGRESS','COMPLETED','BLOCKED') NOT NULL DEFAULT 'PENDING',
  `stage_date` date DEFAULT NULL,
  `notes` text DEFAULT NULL,
  `updated_by_user_id` int(11) DEFAULT NULL,
  `updated_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `ops_milestone_template`
--

CREATE TABLE `ops_milestone_template` (
  `template_id` int(11) NOT NULL,
  `version_no` int(11) NOT NULL,
  `service_type` enum('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','AIR_FREIGHT_IMPORT','AIR_FREIGHT_EXPORT','HINTERLAND_TRANSIT','INLAND_TRANSPORTATION','WAREHOUSING','END_TO_END_AIR_FREIGHT','END_TO_END_SEA_FREIGHT','BUSINESS_REPRESENTATION') NOT NULL,
  `stage_seq` int(11) NOT NULL,
  `stage_code` varchar(60) NOT NULL,
  `stage_label` varchar(150) NOT NULL,
  `is_locked_final` tinyint(1) NOT NULL DEFAULT 0,
  `is_active` tinyint(1) NOT NULL DEFAULT 1,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `partnership_requests`
--

CREATE TABLE `partnership_requests` (
  `partnership_request_id` char(36) NOT NULL,
  `company_name` varchar(150) NOT NULL,
  `country_of_origin` varchar(80) NOT NULL,
  `network_memberships` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`network_memberships`)),
  `contact_person` varchar(120) NOT NULL,
  `contact_title` varchar(120) NOT NULL,
  `contact_email` varchar(120) NOT NULL,
  `proposal_type` enum('AGENCY_PARTNERSHIP','VENDOR_REGISTRATION') NOT NULL,
  `corporate_profile_ref` varchar(255) DEFAULT NULL,
  `submission_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `status` enum('RECEIVED','IN_REVIEW','APPROVED','REJECTED','CLOSED') NOT NULL DEFAULT 'RECEIVED',
  `internal_notes` text DEFAULT NULL,
  `updated_at` datetime DEFAULT NULL ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `partnership_requests`
--

INSERT INTO `partnership_requests` (`partnership_request_id`, `company_name`, `country_of_origin`, `network_memberships`, `contact_person`, `contact_title`, `contact_email`, `proposal_type`, `corporate_profile_ref`, `submission_datetime`, `status`, `internal_notes`, `updated_at`) VALUES
('bdfc5a54-e82a-11f0-ada1-283a4d84ca62', 'Acme Solutions Ltd', 'Nigeria', '[\"Chamber of Commerce\",\"Industry Group\"]', 'Jane Doe', 'Head of Partnerships', 'jane.doe@acme.example', 'AGENCY_PARTNERSHIP', NULL, '2026-01-02 23:31:05', 'APPROVED', 'Initial submission received via web form.', '2026-01-05 08:07:53'),
('e3da45a7-eb24-11f0-9a67-283a4d84ca62', 'globad', 'nishhh', '[\"hdbajka\"]', 'hahahha', 'hahhah', 'aahah@gmak.vik', 'AGENCY_PARTNERSHIP', NULL, '2026-01-06 18:26:47', 'RECEIVED', NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `password_tokens`
--

CREATE TABLE `password_tokens` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `user_id` int(11) NOT NULL,
  `token_hash` varchar(128) NOT NULL,
  `purpose` enum('activation','reset') NOT NULL DEFAULT 'activation',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `expires_at` datetime NOT NULL,
  `used_at` datetime DEFAULT NULL,
  `ip_address` varchar(45) DEFAULT NULL,
  `user_agent` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `password_tokens`
--

INSERT INTO `password_tokens` (`id`, `user_id`, `token_hash`, `purpose`, `created_at`, `expires_at`, `used_at`, `ip_address`, `user_agent`) VALUES
(1, 26, '4d66badbebf618d48143087fbfdee0fe31be4ef75744d203e74fbb4080e8c13e', 'activation', '2026-01-05 17:47:47', '2026-01-06 17:47:47', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(2, 28, '9d3235e0cb5769b5d5ac1d49881ea99ebeac7dddffcd15dc3d73f5f9811c6c88', 'activation', '2026-01-05 17:48:54', '2026-01-06 17:48:54', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(3, 29, '4e9a4b502500940c69b139c81fcd0a536def5f64bb1483bf010731cc92a197f5', 'activation', '2026-01-05 17:55:15', '2026-01-06 17:55:15', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(4, 31, '24de1f82193d701099ec61843f82b51a59f1ef4df633051e1b1aba6cf50ed760', 'activation', '2026-01-05 17:56:03', '2026-01-06 17:56:03', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(5, 15, 'a8ba8f35d8d317a62c66722f227a4b16906c6c129acc0420ef49d19210855fc4', 'activation', '2026-01-07 05:43:04', '2026-01-08 05:43:04', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(6, 15, '0a17e85dcc8afbea74a0e75b0fdc1b2a7acf9bc94d7614f6955529ae61b87f85', 'activation', '2026-01-07 05:43:44', '2026-01-08 05:43:44', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(7, 15, '29d6da6a90c3a52caa7421da4be00611ce78302e31476a95c0cdffd67d28c285', 'activation', '2026-01-07 05:45:04', '2026-01-08 05:45:04', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(8, 15, 'a568d54f0023094f18395410a39d0ddf8ca7cc1c70d745faeb3840cfe4db0087', 'activation', '2026-01-07 05:48:44', '2026-01-08 05:48:44', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(9, 15, 'b09ede2ad64fa8dded5b433e1e62edc24cdce267fa90106e2a7494ea5ade4210', 'activation', '2026-01-07 05:49:04', '2026-01-08 05:49:04', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(10, 31, '8a77d79c4b57e5bd8d885c942f01597afd827eca6ee4b883568597310c18d7c9', 'activation', '2026-01-07 06:00:06', '2026-01-08 06:00:06', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(11, 31, '5b2e3a2ef934b77ba249b7aa328ef7c2994414bea02a836cdb24110ba4e2be1c', 'activation', '2026-01-07 06:00:50', '2026-01-08 06:00:50', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(12, 31, 'fe15a77071e5bc11868f944572a9d23fdd3421db36c75b1420ef1aceb9358315', 'activation', '2026-01-07 06:00:52', '2026-01-08 06:00:52', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(13, 35, '5412d34d0c1dc249f0dd1211dd7a9b01217b7b82310f58fd23a7b2dc3ac07241', 'activation', '2026-01-07 06:04:02', '2026-01-08 06:04:02', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(14, 35, '7216d0c6f7dd10b2128a3fe0dcb6d1af8dbc9104c9845935ee5b88b789d9338e', 'activation', '2026-01-07 06:05:09', '2026-01-08 06:05:09', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(15, 35, '2a0275cb3ba428df05f2d703a6d1f1f23f75593c088793fd6ce74fa3118457c5', 'activation', '2026-01-07 06:05:11', '2026-01-08 06:05:11', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(16, 40, '94aef552feb0c0c75b9dc5498938070f7f2b0a3e25322c577f5a2100183088a7', 'activation', '2026-01-10 09:10:38', '2026-01-11 09:10:38', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(17, 41, '8b5f98bfdcc08e1a9d20490fca073483bf4ba5d389c11108856021b8f191a0ea', 'activation', '2026-01-10 09:19:43', '2026-01-11 09:19:43', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(18, 42, '6a079b7473562d38040d64d22fcaf563d2f72aadb0bf017eb95e3723a87423fb', 'activation', '2026-01-10 11:07:48', '2026-01-11 11:07:48', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(19, 43, 'e9219bf111bef006ef148a20bbddde2a5983c12f91adc971fb5da34467557c37', 'activation', '2026-01-10 11:20:19', '2026-01-11 11:20:19', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(20, 21, '4435374808fa32377b15c4fc1ed7dea1182f61a0dfb2ca888c90b780b62e04a7', 'activation', '2026-01-10 12:00:42', '2026-01-11 12:00:42', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0'),
(21, 21, 'afda9fdeae74afb6eb8bf9d2563c6659be6cc96f6e7d2608d5f51eb0d65ac0f5', 'activation', '2026-01-10 12:00:44', '2026-01-11 12:00:44', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0'),
(22, 21, 'cacdbc156fcb626e4679cface97d214bf61d68d207ab72bef91abd216f262c2a', 'activation', '2026-01-10 12:45:04', '2026-01-11 12:45:04', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(23, 46, '042dc49b6c536168e6fb3aa5a490c4c3db3f4056f7543a92e5e4ca28bf52a13e', 'activation', '2026-01-10 13:55:19', '2026-01-11 13:55:19', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(24, 15, '2db972f0367ad880aa63970c59fb350fd8f2320dde9239a4522b2fca76020a28', 'activation', '2026-01-10 14:08:56', '2026-01-11 14:08:56', NULL, '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36');

-- --------------------------------------------------------

--
-- Table structure for table `payment_receipts`
--

CREATE TABLE `payment_receipts` (
  `receipt_id` bigint(20) NOT NULL,
  `receipt_no` varchar(30) NOT NULL,
  `client_id` varchar(20) NOT NULL,
  `operations_file_reference` varchar(11) DEFAULT NULL,
  `amount_received_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `payment_method` enum('CASH','BANK_TRANSFER','CHEQUE','MOBILE_MONEY') NOT NULL,
  `allocation_status` enum('UNALLOCATED','PARTIALLY_ALLOCATED','ALLOCATED') NOT NULL DEFAULT 'UNALLOCATED',
  `evidence_link` varchar(255) DEFAULT NULL,
  `posted_by_user_id` int(11) DEFAULT NULL,
  `posted_at` datetime DEFAULT NULL,
  `document_dna_hash` char(64) DEFAULT NULL,
  `status` enum('DRAFT','POSTED_LOCKED','CANCELLED') NOT NULL DEFAULT 'DRAFT',
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `payment_receipt_allocations`
--

CREATE TABLE `payment_receipt_allocations` (
  `allocation_id` bigint(20) NOT NULL,
  `receipt_id` bigint(20) NOT NULL,
  `doc_type` enum('INVOICE','FUNDS_REQUEST','OTHER') NOT NULL,
  `doc_id` varchar(64) NOT NULL,
  `amount_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `payroll_audit_log`
--

CREATE TABLE `payroll_audit_log` (
  `id` bigint(20) NOT NULL,
  `payroll_run_id` char(36) NOT NULL,
  `payroll_item_id` char(36) DEFAULT NULL,
  `actor_user_id` int(11) NOT NULL,
  `action` varchar(50) NOT NULL,
  `notes` text DEFAULT NULL,
  `before_json` longtext DEFAULT NULL,
  `after_json` longtext DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `payroll_audit_log`
--

INSERT INTO `payroll_audit_log` (`id`, `payroll_run_id`, `payroll_item_id`, `actor_user_id`, `action`, `notes`, `before_json`, `after_json`, `created_at`) VALUES
(1, '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', NULL, 4, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":13}', '2026-01-05 21:33:53'),
(2, '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', NULL, 25, 'COMPUTE', 'Computed payroll', NULL, '{\"status\":\"COMPUTED\",\"computed_at\":\"2026-01-05 21:46:51\"}', '2026-01-05 21:46:51'),
(3, '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', NULL, 25, 'SUBMITTED', 'Submitted to Management', '{\"status\":\"COMPUTED\"}', '{\"status\":\"SUBMITTED\"}', '2026-01-05 22:06:46'),
(4, '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', NULL, 4, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":14}', '2026-01-07 19:45:30'),
(5, '9de18b5c-e35d-46db-bcc8-cffc604fc046', NULL, 25, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":14}', '2026-01-07 19:48:21'),
(6, '9de18b5c-e35d-46db-bcc8-cffc604fc046', NULL, 25, 'CONFIG_UPDATE', 'Updated config snapshot', '{\"config_snapshot_json\":\"{\\\"stdDays\\\":22,\\\"currency\\\":\\\"XAF\\\",\\\"rates\\\":{\\\"irpp\\\":0.1,\\\"addTax\\\":0.1,\\\"houseEmp\\\":0.01,\\\"cnpsEmp\\\":0.042,\\\"cnpsCeil\\\":750000,\\\"fne\\\":0.01,\\\"houseComp\\\":0.01,\\\"family\\\":0.0125,\\\"workAcc\\\":0.0175,\\\"cnpsComp\\\":0.042},\\\"bases\\\":{\\\"base\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"seniority\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"perf\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"overtime\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"allowances\\\":{\\\"tax\\\":true,\\\"ins\\\":false,\\\"loan\\\":false},\\\"utilities\\\":{\\\"tax\\\":false,\\\"ins\\\":false,\\\"loan\\\":false}},\\\"seniority\\\":{\\\"years\\\":2,\\\"rate\\\":0.1},\\\"perfLogic\\\":[{\\\"min\\\":90,\\\"rate\\\":0.05},{\\\"min\\\":75,\\\"rate\\\":0.03},{\\\"min\\\":60,\\\"rate\\\":0.01},{\\\"min\\\":0,\\\"rate\\\":0}],\\\"utilities\\\":{\\\"X\\\":0.15,\\\"V\\\":0.1,\\\"I\\\":0.05,\\\"DEFAULT\\\":0}}\"}', '{\"config_snapshot_json\":\"{\\\"stdDays\\\":22,\\\"currency\\\":\\\"XAF\\\",\\\"rates\\\":{\\\"irpp\\\":0.1,\\\"addTax\\\":0.1,\\\"houseEmp\\\":0.01,\\\"cnpsEmp\\\":0.042,\\\"cnpsCeil\\\":750000,\\\"fne\\\":0.01,\\\"houseComp\\\":0.012345,\\\"family\\\":0.0125,\\\"workAcc\\\":0.0175,\\\"cnpsComp\\\":0.042},\\\"bases\\\":{\\\"base\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"seniority\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"perf\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"overtime\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"allowances\\\":{\\\"tax\\\":true,\\\"ins\\\":false,\\\"loan\\\":false},\\\"utilities\\\":{\\\"tax\\\":false,\\\"ins\\\":false,\\\"loan\\\":false}},\\\"seniority\\\":{\\\"years\\\":2,\\\"rate\\\":0.1},\\\"perfLogic\\\":[{\\\"min\\\":90,\\\"rate\\\":0.05},{\\\"min\\\":75,\\\"rate\\\":0.03},{\\\"min\\\":60,\\\"rate\\\":0.01},{\\\"min\\\":0,\\\"rate\\\":0}],\\\"utilities\\\":{\\\"X\\\":0.15,\\\"V\\\":0.1,\\\"I\\\":0.05,\\\"DEFAULT\\\":0}}\"}', '2026-01-07 19:49:08'),
(7, '9de18b5c-e35d-46db-bcc8-cffc604fc046', NULL, 25, 'CONFIG_UPDATE', 'Updated config snapshot', '{\"config_snapshot_json\":\"{\\\"stdDays\\\":22,\\\"currency\\\":\\\"XAF\\\",\\\"rates\\\":{\\\"irpp\\\":0.1,\\\"addTax\\\":0.1,\\\"houseEmp\\\":0.01,\\\"cnpsEmp\\\":0.042,\\\"cnpsCeil\\\":750000,\\\"fne\\\":0.01,\\\"houseComp\\\":0.012345,\\\"family\\\":0.0125,\\\"workAcc\\\":0.0175,\\\"cnpsComp\\\":0.042},\\\"bases\\\":{\\\"base\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"seniority\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"perf\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"overtime\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"allowances\\\":{\\\"tax\\\":true,\\\"ins\\\":false,\\\"loan\\\":false},\\\"utilities\\\":{\\\"tax\\\":false,\\\"ins\\\":false,\\\"loan\\\":false}},\\\"seniority\\\":{\\\"years\\\":2,\\\"rate\\\":0.1},\\\"perfLogic\\\":[{\\\"min\\\":90,\\\"rate\\\":0.05},{\\\"min\\\":75,\\\"rate\\\":0.03},{\\\"min\\\":60,\\\"rate\\\":0.01},{\\\"min\\\":0,\\\"rate\\\":0}],\\\"utilities\\\":{\\\"X\\\":0.15,\\\"V\\\":0.1,\\\"I\\\":0.05,\\\"DEFAULT\\\":0}}\"}', '{\"config_snapshot_json\":\"{\\\"stdDays\\\":22,\\\"currency\\\":\\\"XAF\\\",\\\"rates\\\":{\\\"irpp\\\":0.1,\\\"addTax\\\":0.1,\\\"houseEmp\\\":0.01,\\\"cnpsEmp\\\":0.042,\\\"cnpsCeil\\\":750000,\\\"fne\\\":0.01,\\\"houseComp\\\":0.01,\\\"family\\\":0.0125,\\\"workAcc\\\":0.0175,\\\"cnpsComp\\\":0.042},\\\"bases\\\":{\\\"base\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"seniority\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"perf\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"overtime\\\":{\\\"tax\\\":true,\\\"ins\\\":true,\\\"loan\\\":true},\\\"allowances\\\":{\\\"tax\\\":true,\\\"ins\\\":false,\\\"loan\\\":false},\\\"utilities\\\":{\\\"tax\\\":false,\\\"ins\\\":false,\\\"loan\\\":false}},\\\"seniority\\\":{\\\"years\\\":2,\\\"rate\\\":0.1},\\\"perfLogic\\\":[{\\\"min\\\":90,\\\"rate\\\":0.05},{\\\"min\\\":75,\\\"rate\\\":0.03},{\\\"min\\\":60,\\\"rate\\\":0.01},{\\\"min\\\":0,\\\"rate\\\":0}],\\\"utilities\\\":{\\\"X\\\":0.15,\\\"V\\\":0.1,\\\"I\\\":0.05,\\\"DEFAULT\\\":0}}\"}', '2026-01-07 19:49:41'),
(8, 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', NULL, 25, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":14}', '2026-01-07 19:52:31'),
(9, 'c0e178ac-a921-44b1-b9f3-e3294091be95', NULL, 25, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":14}', '2026-01-07 19:52:34'),
(10, 'a824865f-4728-4658-9f06-3b2f529e9bbb', NULL, 4, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":17}', '2026-01-10 15:22:36'),
(11, '636a2e40-db47-4746-b6a9-e6d9279c5cac', NULL, 4, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":17}', '2026-01-10 15:22:37'),
(12, '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', NULL, 24, 'APPROVED', 'Approved', '{\"status\":\"SUBMITTED\"}', '{\"status\":\"APPROVED\"}', '2026-01-10 15:24:32'),
(13, '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', NULL, 25, 'COMPUTE', 'Computed payroll', NULL, '{\"status\":\"COMPUTED\",\"computed_at\":\"2026-01-10 16:30:55\"}', '2026-01-10 16:30:55'),
(14, 'e7257045-575e-4b4d-8fa3-001d1893777f', NULL, 24, 'SEED', 'Seeded payroll items from employee_master + attendance', NULL, '{\"count\":17}', '2026-01-10 16:31:20');

-- --------------------------------------------------------

--
-- Table structure for table `payroll_runs`
--

CREATE TABLE `payroll_runs` (
  `payroll_run_id` char(36) NOT NULL,
  `period_ym` char(7) NOT NULL,
  `period_start` date NOT NULL,
  `period_end` date NOT NULL,
  `status` enum('OPEN','COMPUTED','SUBMITTED','APPROVED','REJECTED','VALIDATED','DISBURSED') NOT NULL DEFAULT 'OPEN',
  `config_snapshot_json` longtext NOT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `computed_by_user_id` int(11) DEFAULT NULL,
  `computed_at` datetime DEFAULT NULL,
  `submitted_by_user_id` int(11) DEFAULT NULL,
  `submitted_at` datetime DEFAULT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL,
  `approved_at` datetime DEFAULT NULL,
  `approval_comment` text DEFAULT NULL,
  `validated_by_user_id` int(11) DEFAULT NULL,
  `validated_at` datetime DEFAULT NULL,
  `disbursed_by_user_id` int(11) DEFAULT NULL,
  `disbursed_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `payroll_runs`
--

INSERT INTO `payroll_runs` (`payroll_run_id`, `period_ym`, `period_start`, `period_end`, `status`, `config_snapshot_json`, `created_by_user_id`, `created_at`, `computed_by_user_id`, `computed_at`, `submitted_by_user_id`, `submitted_at`, `approved_by_user_id`, `approved_at`, `approval_comment`, `validated_by_user_id`, `validated_at`, `disbursed_by_user_id`, `disbursed_at`) VALUES
('636a2e40-db47-4746-b6a9-e6d9279c5cac', '2026-04', '2026-04-01', '2026-04-30', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 4, '2026-01-10 15:22:37', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', '2025-12', '2025-12-01', '2025-12-31', 'COMPUTED', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 4, '2026-01-07 19:45:30', 25, '2026-01-10 16:30:55', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('9dcee2df-2d5d-4cff-a259-0c58eafa0ace', '2026-01', '2026-01-01', '2026-01-31', 'APPROVED', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 4, '2026-01-05 20:58:15', 25, '2026-01-05 21:46:51', 25, '2026-01-05 22:06:46', 24, '2026-01-10 15:24:32', 'Approved', NULL, NULL, NULL, NULL),
('9de18b5c-e35d-46db-bcc8-cffc604fc046', '2025-11', '2025-11-01', '2025-11-30', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 25, '2026-01-07 19:48:21', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('a824865f-4728-4658-9f06-3b2f529e9bbb', '2026-03', '2026-03-01', '2026-03-31', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 4, '2026-01-05 21:00:03', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('c0e178ac-a921-44b1-b9f3-e3294091be95', '2025-10', '2025-10-01', '2025-10-31', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 25, '2026-01-07 19:52:34', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('e7257045-575e-4b4d-8fa3-001d1893777f', '2025-09', '2025-09-01', '2025-09-30', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 24, '2026-01-10 16:31:20', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
('f97aaece-b4ed-4a13-9ceb-65d0e704fef0', '2026-02', '2026-02-01', '2026-02-28', 'OPEN', '{\"stdDays\":22,\"currency\":\"XAF\",\"rates\":{\"irpp\":0.1,\"addTax\":0.1,\"houseEmp\":0.01,\"cnpsEmp\":0.042,\"cnpsCeil\":750000,\"fne\":0.01,\"houseComp\":0.01,\"family\":0.0125,\"workAcc\":0.0175,\"cnpsComp\":0.042},\"bases\":{\"base\":{\"tax\":true,\"ins\":true,\"loan\":true},\"seniority\":{\"tax\":true,\"ins\":true,\"loan\":true},\"perf\":{\"tax\":true,\"ins\":true,\"loan\":true},\"overtime\":{\"tax\":true,\"ins\":true,\"loan\":true},\"allowances\":{\"tax\":true,\"ins\":false,\"loan\":false},\"utilities\":{\"tax\":false,\"ins\":false,\"loan\":false}},\"seniority\":{\"years\":2,\"rate\":0.1},\"perfLogic\":[{\"min\":90,\"rate\":0.05},{\"min\":75,\"rate\":0.03},{\"min\":60,\"rate\":0.01},{\"min\":0,\"rate\":0}],\"utilities\":{\"X\":0.15,\"V\":0.1,\"I\":0.05,\"DEFAULT\":0}}', 4, '2026-01-05 20:59:59', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `payroll_run_items`
--

CREATE TABLE `payroll_run_items` (
  `payroll_item_id` char(36) NOT NULL,
  `payroll_run_id` char(36) NOT NULL,
  `employee_id` varchar(20) NOT NULL,
  `user_id` int(11) DEFAULT NULL,
  `days_worked` int(11) NOT NULL DEFAULT 0,
  `perf_score` int(11) NOT NULL DEFAULT 0,
  `allowances` decimal(15,2) NOT NULL DEFAULT 0.00,
  `advance` decimal(15,2) NOT NULL DEFAULT 0.00,
  `base_salary_snapshot` decimal(15,2) NOT NULL DEFAULT 0.00,
  `join_date_snapshot` date DEFAULT NULL,
  `base_pay` decimal(15,2) NOT NULL DEFAULT 0.00,
  `overtime_pay` decimal(15,2) NOT NULL DEFAULT 0.00,
  `seniority_allowance` decimal(15,2) NOT NULL DEFAULT 0.00,
  `performance_bonus` decimal(15,2) NOT NULL DEFAULT 0.00,
  `tax_base` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ins_base` decimal(15,2) NOT NULL DEFAULT 0.00,
  `loan_base` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ded_irpp` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ded_add_tax` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ded_house_emp` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ded_cnps_emp` decimal(15,2) NOT NULL DEFAULT 0.00,
  `ded_total` decimal(15,2) NOT NULL DEFAULT 0.00,
  `gross_pay` decimal(15,2) NOT NULL DEFAULT 0.00,
  `net_pay` decimal(15,2) NOT NULL DEFAULT 0.00,
  `employer_total` decimal(15,2) NOT NULL DEFAULT 0.00,
  `is_locked` tinyint(1) NOT NULL DEFAULT 0,
  `updated_by_user_id` int(11) DEFAULT NULL,
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `payroll_run_items`
--

INSERT INTO `payroll_run_items` (`payroll_item_id`, `payroll_run_id`, `employee_id`, `user_id`, `days_worked`, `perf_score`, `allowances`, `advance`, `base_salary_snapshot`, `join_date_snapshot`, `base_pay`, `overtime_pay`, `seniority_allowance`, `performance_bonus`, `tax_base`, `ins_base`, `loan_base`, `ded_irpp`, `ded_add_tax`, `ded_house_emp`, `ded_cnps_emp`, `ded_total`, `gross_pay`, `net_pay`, `employer_total`, `is_locked`, `updated_by_user_id`, `updated_at`) VALUES
('00b8ee2e-aa9d-4fe8-999c-50a41f08e81d', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('01132a63-b879-404e-893a-79a6aedf392f', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('02c61b40-6729-465a-8e7a-7af7c2782806', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('0b95005b-c9cc-4201-9fc1-20161aad084f', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('0cd4ef8d-2e33-4f35-a058-81794c74b1fc', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('105c6f4b-c776-4e30-9981-bda5e1a41ebf', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('1a1f754e-2ce3-4912-a6b8-e0fc9ab7e42a', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-1146956', 21, 0, 0, 0.00, 0.00, 1222222.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('1c40a512-1d5c-4fb5-87c3-acbb55d21d11', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('1d351159-7d1f-4e31-822a-b23cba25c13f', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-8858748', 42, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('1dd73c74-ca6a-4625-8109-377fadf5171e', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('1e3461a2-c839-47ba-a80c-d195aa74dcfc', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('235f6f33-1365-436a-a3db-46bc213f0941', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('24b9c9b8-04e4-4ff8-8349-46a9740f9bf8', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('261a41da-bdd5-4336-b7c3-08eb66a42f96', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-6952177', 40, 0, 0, 0.00, 0.00, 10000000.00, '2026-01-10', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('28a95d00-7017-4042-bd9e-4b02fdaa32a7', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('2ab201d6-0e9b-469a-8a90-856c403e8c2d', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('2b4ea0f3-132c-4584-bc00-fbed45b6023c', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('2bb79f02-0a18-410c-a19b-050e3ecc3e5a', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('2bbbba1a-50d5-4b8a-8a3d-66087b1160d5', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('2d4f152b-06b3-43ad-acdd-68914aab774b', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('307f0024-7ca3-4085-9b38-a9f1f537c1bf', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-1146956', 21, 0, 0, 0.00, 0.00, 1222222.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('30a08056-8908-4449-aa27-7a444eb78f79', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-8858748', 42, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('31835a06-fe88-4d59-a3fe-697d0486253c', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('323777f7-3e6e-4382-9ae8-bca9658d00e0', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('3259a0cb-157a-43b5-a3ee-b2a700c9ffa6', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('33835062-4432-412a-9b9c-ef90845cf2fb', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('3413f1f0-8a86-410d-9fce-f0ddf493b72e', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('354449b9-fa49-4c3c-a263-db4015dc3f41', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('38a70a04-1f0b-4648-968a-f69a09cf62db', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-9135900', 41, 0, 0, 0.00, 0.00, 20000000000.00, '2026-01-16', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('3a39a22f-6cc4-49e9-bdc5-e7f17e6fd700', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('3d2fa9a9-cde4-4389-858e-ea06df36d31c', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('41970840-e2dc-408d-95d5-782624811dfa', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('4333165b-ffcd-45f2-ac24-756317f1c0ef', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('456b1d0f-cb17-407f-80c4-c411879430a0', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('4578b56f-4083-4357-a29c-9ef8f37cedbb', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('4676ca80-3252-4240-a6f1-06fd7c3ee7a1', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('47fbae7d-4e8a-4850-82f1-32aee6a23020', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('4d9bb8b3-60d9-4062-8c9e-c0d82d0d9580', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-9135900', 41, 0, 0, 0.00, 0.00, 20000000000.00, '2026-01-16', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('4e35d1c7-268a-4a07-81cb-8774d792552d', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('51e192ba-56df-4b5d-9a38-569d688d4c29', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('522a3bbd-d432-4d0a-9b9f-b8ccef057627', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('547e03ce-8b7d-4753-98d2-191b02607b7d', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('54d5f4a6-21a3-4fdf-961e-b27f46da1e8d', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-1146956', 21, 0, 0, 0.00, 0.00, 1222222.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('58c0869a-658a-4b6d-9dbb-c6bb26351220', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('594866b2-4ae0-4ad0-9edb-6a25b3b2b0ba', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('5bae143f-4064-42c5-8408-f120b73a6610', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('5ce2da43-0ddb-4329-943c-c7edae554a88', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('5db558ac-9db6-43d7-8a9b-096abcde0879', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('61554a4f-95d7-4da4-88b4-eb8824bc0aba', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('61fa598c-9e56-4a59-befb-f57e6184db07', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('6b23487c-7f1f-44c2-8c36-2e71f2552b40', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('6b929f96-af0b-4813-92df-f0a297e0bd62', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('6c1fa4b9-63a1-46fd-b9a6-cf6f432dd24c', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('72036626-dd11-4305-a4a2-e14fad521f67', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('72d0741a-0b61-4951-b16f-4bfdfaf2c245', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('757e29fb-04a2-4a9f-9306-7f2e46307a15', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('76287ce8-683b-4865-81a9-36fef6ddc88d', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('7eabfb86-6bad-4135-b3dc-fbd84a044518', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('81680398-f9d5-49ff-9125-56e25c831602', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('826338df-a957-4373-9541-90c15f7e6afe', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-00488', 39, 0, 0, 0.00, 0.00, 0.07, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('84e7303d-b5c2-47cc-a038-ff07be251968', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-9135900', 41, 0, 0, 0.00, 0.00, 20000000000.00, '2026-01-16', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('86278897-036c-49ec-aeb5-786ea7a4c202', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('86a4d87e-0ac8-4b7c-9a88-d8fddda8d67e', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-00488', 39, 0, 0, 0.00, 0.00, 0.07, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('8884d80f-d76f-4526-905e-04d3af41590b', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('8913451b-55ce-4b43-a770-9f88f20c4563', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('893f7206-0091-4a18-bba3-2114085acbff', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-002', 5, 0, 0, 0.00, 0.00, 0.00, '2026-01-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('8fa10a26-370c-416e-98bd-510f76833ed4', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('9547b081-2380-499a-84d2-6f8140d76d27', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('966d7b14-7b4a-488a-856e-a383c49d2b85', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('98d9d051-3bf0-4b07-ab3a-e60b8afb995e', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('98e026a2-076d-4791-958a-34797b991ddd', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('9afb3899-d02c-4633-b9cb-5df6acc25b13', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('9f2a19d7-c06b-44a1-8f11-22c87f32bd7d', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('9fa7d3dc-1a91-4f8c-a8a2-f5449fb90eb3', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('9ff7f74e-63e4-4bd4-9800-ba376c965858', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('a1dc5145-a9fd-4f63-bf3a-071ac80c2281', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('a21c6de1-8346-4498-b082-8f1a0381e157', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('a3e6ab80-ee84-4bd8-bcec-b06ea3cee8cc', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('a4bc77f1-050e-4dac-8f66-b06fe31837e1', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-00488', 39, 0, 0, 0.00, 0.00, 0.07, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('a6468b4b-a921-4caf-88b1-d540a49efec3', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('a668c043-0285-4f24-887f-a4e6d57ca737', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('a805d361-5cfa-4c24-84e7-a4859c932526', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('aa87b922-15cb-4888-9238-6f721c1cfeeb', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-6952177', 40, 0, 0, 0.00, 0.00, 10000000.00, '2026-01-10', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('ab3737e8-e8d9-4bbf-8c14-3f4c6d3e98ac', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('b183e95c-c58c-4afa-a004-da51e8d4f406', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('b36b5baf-6341-4bd4-8ee9-19927c23eb5e', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('b5a62cd1-51fa-4d13-bb20-869507a9f6f3', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-8858748', 42, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('b72b571a-e905-4ba4-8afb-77a1ef66204c', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-6952177', 40, 0, 0, 0.00, 0.00, 10000000.00, '2026-01-10', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('b9292dba-fb6f-422d-a0d3-a5851723577c', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('b9f3e5ee-cfa2-4a57-a3a0-8cb6b015bbab', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-1146956', 21, 0, 0, 0.00, 0.00, 1222222.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('bc0b8f44-d2ba-47cf-858d-7f3ff944f5ee', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('bdc55d36-3348-4f09-b59c-bdaf29bb1f57', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('be16a84c-18bc-4c6c-a0b6-66f570ee82fa', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-2019138', 26, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('be48c2da-18a8-442c-89e3-093d9f3b98aa', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('bfd9fbaa-b6ec-400e-9f1b-783ceffe603f', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('c63857f8-4d95-498c-9513-2e1f919fa039', '9dcee2df-2d5d-4cff-a259-0c58eafa0ace', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 1, 24, '2026-01-10 15:24:32'),
('ccb1f6af-84fd-4cbf-bbcc-185a834ff2b8', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('cd4a695c-df59-41c5-89f3-cf61dcf78117', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('d0f2b41b-0b5c-4968-bb47-f64eec13f6fb', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('d256a69a-fb9c-4a21-9505-f02385cff6dd', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('d30bc834-3553-4717-9223-1fe2433fa48b', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('d35438ee-e866-4f27-96a2-369901540f50', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('d7b4e77e-9062-44f2-93ef-a4a7519114df', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('db7d4d25-0bf1-457e-a9d9-f3ae9e40bbc4', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('e31b4246-c32f-43f1-bdfd-4efdd92ad776', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-00455', 24, 0, 0, 0.00, 0.00, 20000000.00, '2026-01-05', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('e3283b9b-4467-4cbd-9ce4-a0fc35b01a10', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-001234', 23, 0, 0, 0.00, 0.00, 10000000.00, '2025-12-31', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('e690f62c-454c-461e-9c13-e336c6a8d9f7', '636a2e40-db47-4746-b6a9-e6d9279c5cac', 'SL-1131687', 19, 0, 0, 0.00, 0.00, 670000.00, '2026-01-07', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:37'),
('ebf238b2-7fdc-4a2a-aa08-ee33b9674d57', '83f89ad1-1007-4c7b-80fe-ef8f82f2f8b2', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-10 16:30:55'),
('ecf55797-21a5-426f-bbea-e58a35074ee4', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('ed0f0098-fb90-4a3d-8542-27bde72c9808', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-2447501', 29, 0, 0, 0.00, 0.00, 0.00, '2026-01-20', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('eeadee81-70e8-4c5f-8588-d9a11095a083', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('eeb8a010-7152-4d2b-9648-867507c63839', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('ef309ee9-bd9a-41dd-8546-ff22503765bf', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-00189', 25, 0, 0, 0.00, 0.00, 900000.00, '2026-01-06', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('f1633f0c-3a54-4ace-b2bc-5c94a9cc9959', '9de18b5c-e35d-46db-bcc8-cffc604fc046', 'SL-006', 22, 0, 0, 0.00, 0.00, 90000.00, '2026-01-09', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:48:21'),
('f1ddb7f4-6c9d-4799-8105-0c73f344b5c9', 'f97aaece-b4ed-4a13-9ceb-65d0e704fef0', 'SL-2867943', 35, 0, 0, 0.00, 0.00, 0.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:31'),
('f3f0a590-a65c-4c9c-9ecb-489ac7f0ee30', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-004', 11, 0, 0, 0.00, 0.00, 0.00, '2026-01-01', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('f6c9431f-f5ae-4dbe-9422-00ea12b77518', 'e7257045-575e-4b4d-8fa3-001d1893777f', 'SL-9034294', 28, 0, 0, 0.00, 0.00, 0.00, '2026-01-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 24, '2026-01-10 16:31:20'),
('f7720532-46b5-4cc1-bf3f-628987171b2c', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-1146956', 21, 0, 0, 0.00, 0.00, 1222222.00, '2026-01-14', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34'),
('f8972037-172a-4de5-8297-cd35c13c4942', 'a824865f-4728-4658-9f06-3b2f529e9bbb', 'SL-6140868', 20, 0, 0, 0.00, 0.00, 125550.00, '2025-07-22', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 4, '2026-01-10 15:22:36'),
('ffeb438f-65bd-4549-9d39-dc33235a2fe2', 'c0e178ac-a921-44b1-b9f3-e3294091be95', 'SL-7226193', 31, 0, 0, 0.00, 0.00, 0.00, '2025-12-30', 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0, 25, '2026-01-07 19:52:34');

-- --------------------------------------------------------

--
-- Table structure for table `proforma_invoice`
--

CREATE TABLE `proforma_invoice` (
  `invoice_id` bigint(20) NOT NULL,
  `invoice_no` varchar(30) NOT NULL,
  `invoice_type` enum('INVOICE','PROFORMA') DEFAULT 'INVOICE' COMMENT 'Type of document',
  `operations_file_reference` varchar(11) NOT NULL,
  `linked_quote_ref` varchar(50) DEFAULT NULL COMMENT 'Reference to source quotation',
  `client_id` varchar(20) NOT NULL,
  `issue_date` datetime NOT NULL DEFAULT current_timestamp(),
  `due_date` date DEFAULT NULL,
  `currency` enum('XAF','USD','EUR','GBP','OTHER') NOT NULL DEFAULT 'XAF',
  `subtotal_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `vat_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `total_xaf` decimal(15,2) NOT NULL DEFAULT 0.00,
  `advance_percentage` int(11) DEFAULT 100 COMMENT 'Percentage of total to pay as advance',
  `total_percentage_paid` decimal(5,2) DEFAULT 0.00,
  `remaining_percentage` decimal(5,2) DEFAULT 100.00,
  `payable_amount_xaf` decimal(15,2) DEFAULT NULL COMMENT 'Calculated advance amount',
  `total_amount_paid_xaf` decimal(15,2) DEFAULT 0.00,
  `remaining_amount_xaf` decimal(15,2) DEFAULT 0.00,
  `payment_count` int(11) DEFAULT 0,
  `bank_details` text DEFAULT NULL COMMENT 'Bank account information for payment',
  `remarks` text DEFAULT NULL COMMENT 'Terms and conditions',
  `status` enum('DRAFT','ISSUED_LOCKED','PARTIALLY_PAID','PAID','CANCELLED') NOT NULL DEFAULT 'DRAFT',
  `approval_status` enum('PENDING','APPROVED','REJECTED') DEFAULT NULL COMMENT 'Approval workflow state',
  `pdf_vault_id` bigint(20) DEFAULT NULL,
  `created_by_user_id` int(11) NOT NULL,
  `approved_by_user_id` int(11) DEFAULT NULL COMMENT 'User who approved',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `approved_at` datetime DEFAULT NULL COMMENT 'Approval timestamp'
) ;

-- --------------------------------------------------------

--
-- Table structure for table `proforma_invoice_lines`
--

CREATE TABLE `proforma_invoice_lines` (
  `line_id` bigint(20) UNSIGNED NOT NULL,
  `invoice_id` bigint(20) NOT NULL COMMENT 'FK to proforma_invoice.invoice_id',
  `line_no` int(11) NOT NULL DEFAULT 0 COMMENT 'Display sequence number',
  `dict_code` varchar(50) DEFAULT NULL COMMENT 'Reference to financial_dictionary.code',
  `description` varchar(255) NOT NULL COMMENT 'Service/charge description',
  `qty` decimal(12,3) NOT NULL DEFAULT 1.000 COMMENT 'Quantity (usually 1 for services)',
  `unit_price_xaf` decimal(18,4) NOT NULL DEFAULT 0.0000 COMMENT 'Price per unit in XAF',
  `line_total_xaf` decimal(18,2) NOT NULL DEFAULT 0.00 COMMENT 'qty × unit_price_xaf',
  `vat_applicable` tinyint(1) NOT NULL DEFAULT 1 COMMENT '1 = VAT charged, 0 = VAT exempt',
  `vat_rate` decimal(6,4) NOT NULL DEFAULT 0.1925 COMMENT 'VAT rate (19.25% standard)',
  `vat_amount_xaf` decimal(18,2) NOT NULL DEFAULT 0.00 COMMENT 'Calculated VAT amount',
  `line_total_ttc_xaf` decimal(18,2) NOT NULL DEFAULT 0.00 COMMENT 'line_total_xaf + vat_amount_xaf',
  `remarks` varchar(255) DEFAULT NULL COMMENT 'Optional line-level notes',
  `is_ad_hoc` tinyint(1) NOT NULL DEFAULT 0 COMMENT '1 = manually added, 0 = from quote',
  `source_quote_line_id` bigint(20) DEFAULT NULL COMMENT 'FK to marginpricing_simulation_lines.id if imported',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime DEFAULT NULL ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Line items (charges/services) for proforma invoices';

--
-- Triggers `proforma_invoice_lines`
--
DELIMITER $$
CREATE TRIGGER `trg_proforma_line_calc_insert` BEFORE INSERT ON `proforma_invoice_lines` FOR EACH ROW BEGIN
  -- Calculate line total (HT)
  SET NEW.line_total_xaf = NEW.qty * NEW.unit_price_xaf;
  
  -- Calculate VAT if applicable
  IF NEW.vat_applicable = 1 THEN
    SET NEW.vat_amount_xaf = NEW.line_total_xaf * NEW.vat_rate;
  ELSE
    SET NEW.vat_amount_xaf = 0.00;
  END IF;
  
  -- Calculate line total with VAT (TTC)
  SET NEW.line_total_ttc_xaf = NEW.line_total_xaf + NEW.vat_amount_xaf;
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `trg_proforma_line_calc_update` BEFORE UPDATE ON `proforma_invoice_lines` FOR EACH ROW BEGIN
  -- Recalculate if qty or price changed
  IF NEW.qty != OLD.qty OR NEW.unit_price_xaf != OLD.unit_price_xaf THEN
    SET NEW.line_total_xaf = NEW.qty * NEW.unit_price_xaf;
    
    IF NEW.vat_applicable = 1 THEN
      SET NEW.vat_amount_xaf = NEW.line_total_xaf * NEW.vat_rate;
    ELSE
      SET NEW.vat_amount_xaf = 0.00;
    END IF;
    
    SET NEW.line_total_ttc_xaf = NEW.line_total_xaf + NEW.vat_amount_xaf;
  END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `proforma_payment_history`
--

CREATE TABLE `proforma_payment_history` (
  `payment_id` bigint(20) NOT NULL,
  `invoice_id` bigint(20) NOT NULL,
  `payment_number` int(11) NOT NULL,
  `advance_percentage_paid` decimal(5,2) NOT NULL,
  `amount_paid_xaf` decimal(15,2) NOT NULL,
  `payment_date` date NOT NULL,
  `payment_reference` varchar(100) DEFAULT NULL,
  `payment_method` varchar(50) DEFAULT 'BANK_TRANSFER',
  `recorded_by_user_id` int(11) NOT NULL,
  `recorded_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `remarks` text DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `purchase_order_items`
--

CREATE TABLE `purchase_order_items` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `po_id` varchar(255) NOT NULL,
  `line_no` int(11) NOT NULL,
  `description` varchar(255) NOT NULL,
  `qty` decimal(12,2) NOT NULL DEFAULT 0.00,
  `unit_price` decimal(15,2) NOT NULL DEFAULT 0.00,
  `vat_rate` decimal(6,2) NOT NULL DEFAULT 0.00,
  `line_ht` decimal(15,2) NOT NULL DEFAULT 0.00,
  `line_vat` decimal(15,2) NOT NULL DEFAULT 0.00,
  `line_ttc` decimal(15,2) NOT NULL DEFAULT 0.00
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `purchase_order_items`
--

INSERT INTO `purchase_order_items` (`id`, `po_id`, `line_no`, `description`, `qty`, `unit_price`, `vat_rate`, `line_ht`, `line_vat`, `line_ttc`) VALUES
(1, 'SLAS-PO-20260104144519-191bd7', 1, '', 1.00, 24.00, 19.25, 24.00, 4.62, 28.62),
(2, 'SLAS-PO-20260109230155-e92c74', 1, '', 1.00, 0.00, 19.25, 0.00, 0.00, 0.00),
(3, 'SLAS-PO-20260109230155-e92c74', 2, '', 1.00, 0.00, 19.25, 0.00, 0.00, 0.00),
(4, 'SLAS-PO-20260109230155-e92c74', 3, '', 1.00, 0.00, 19.25, 0.00, 0.00, 0.00),
(5, 'SLAS-PO-20260109230155-e92c74', 4, '', 1.00, 0.00, 19.25, 0.00, 0.00, 0.00),
(6, 'SLAS-PO-20260109230155-e92c74', 5, '', 1.00, 0.00, 19.25, 0.00, 0.00, 0.00);

-- --------------------------------------------------------

--
-- Table structure for table `purchase_order_master`
--

CREATE TABLE `purchase_order_master` (
  `po_id` varchar(255) NOT NULL,
  `supplier_id` varchar(20) NOT NULL,
  `supplier_name` varchar(150) NOT NULL,
  `expense_category` enum('OPERATIONS','OVERHEAD') NOT NULL DEFAULT 'OPERATIONS',
  `file_reference` varchar(30) DEFAULT NULL,
  `currency` varchar(10) NOT NULL DEFAULT 'XAF',
  `delivery_date` date DEFAULT NULL,
  `payment_means` enum('CASH','BANK_TRANSFER','CHEQUE','MOBILE_MONEY') NOT NULL DEFAULT 'CASH',
  `pay_days` int(11) NOT NULL DEFAULT 0,
  `bank_name` varchar(100) DEFAULT NULL,
  `account_number` varchar(50) DEFAULT NULL,
  `account_name` varchar(100) DEFAULT NULL,
  `momo_network` enum('MTN','ORANGE') DEFAULT NULL,
  `momo_number` varchar(20) DEFAULT NULL,
  `air_rate` decimal(6,2) NOT NULL DEFAULT 0.00,
  `adv_paid` decimal(15,2) NOT NULL DEFAULT 0.00,
  `total_ht` decimal(15,2) DEFAULT NULL,
  `total_vat` decimal(15,2) DEFAULT NULL,
  `total_ttc` decimal(15,2) DEFAULT NULL,
  `net_payable` decimal(15,2) DEFAULT NULL,
  `terms` text DEFAULT NULL,
  `due_date` date DEFAULT NULL,
  `status` enum('DRAFT','PENDING','APPROVED','PAID','OVERDUE') NOT NULL DEFAULT 'DRAFT',
  `created_at` datetime NOT NULL DEFAULT current_timestamp(),
  `created_by` int(11) NOT NULL,
  `updated_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `purchase_order_master`
--

INSERT INTO `purchase_order_master` (`po_id`, `supplier_id`, `supplier_name`, `expense_category`, `file_reference`, `currency`, `delivery_date`, `payment_means`, `pay_days`, `bank_name`, `account_number`, `account_name`, `momo_network`, `momo_number`, `air_rate`, `adv_paid`, `total_ht`, `total_vat`, `total_ttc`, `net_payable`, `terms`, `due_date`, `status`, `created_at`, `created_by`, `updated_at`) VALUES
('SLAS-PO-20260104144519-191bd7', 'SLAS-SS-0001401', 'ertyui', 'OPERATIONS', NULL, 'XAF', NULL, 'BANK_TRANSFER', 30, 'Hello', '09865', 'cvbnm', NULL, NULL, 0.00, 0.00, 24.00, 4.62, 28.62, 28.62, '', '2026-02-03', 'DRAFT', '2026-01-04 14:45:19', 4, NULL),
('SLAS-PO-20260109230155-e92c74', 'SLAS-SS-0001402', 'Jane Akpabio', 'OPERATIONS', NULL, 'XAF', NULL, 'BANK_TRANSFER', 30, 'Access', '09090909', 'ASsedd', NULL, NULL, 0.00, 0.00, NULL, NULL, NULL, NULL, '', '2026-02-08', 'PENDING', '2026-01-09 23:01:55', 4, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `py_masterope`
--

CREATE TABLE `py_masterope` (
  `his_Empno` varchar(50) NOT NULL,
  `his_type` varchar(50) NOT NULL,
  `his_htodate` date DEFAULT NULL,
  `his_hdone1` decimal(18,2) DEFAULT NULL,
  `his_sdone1` decimal(18,2) DEFAULT NULL,
  `his_rdone1` decimal(18,2) DEFAULT NULL,
  `his_hdone2` decimal(18,2) DEFAULT NULL,
  `his_sdone2` decimal(18,2) DEFAULT NULL,
  `his_rdone2` decimal(18,2) DEFAULT NULL,
  `createdby` varchar(100) DEFAULT NULL,
  `datecreated` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `quote_public_ref_counter`
--

CREATE TABLE `quote_public_ref_counter` (
  `ref_date` date NOT NULL,
  `last_seq` int(11) NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `quote_public_ref_counter`
--

INSERT INTO `quote_public_ref_counter` (`ref_date`, `last_seq`) VALUES
('2026-01-06', 2),
('2026-01-07', 7);

-- --------------------------------------------------------

--
-- Table structure for table `quote_requests`
--

CREATE TABLE `quote_requests` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `quote_request_id` char(36) NOT NULL,
  `public_quote_ref` varchar(32) NOT NULL,
  `intake_channel` varchar(32) NOT NULL DEFAULT 'SMART_QUOTE',
  `requester_name` varchar(150) NOT NULL,
  `requester_company` varchar(150) DEFAULT NULL,
  `requester_email` varchar(150) NOT NULL,
  `requester_phone` varchar(80) NOT NULL,
  `service_category` varchar(50) NOT NULL,
  `service_type` varchar(80) NOT NULL,
  `origin_location` varchar(150) DEFAULT NULL,
  `destination_location` varchar(150) DEFAULT NULL,
  `warehouse_location` varchar(150) DEFAULT NULL,
  `warehouse_duration` varchar(50) NOT NULL DEFAULT 'UNKNOWN',
  `estimated_weight` decimal(12,2) DEFAULT NULL,
  `estimated_value_xaf` decimal(14,2) DEFAULT NULL,
  `project_cargo_flag` tinyint(1) NOT NULL DEFAULT 0,
  `cargo_description` text DEFAULT NULL,
  `additional_notes` text DEFAULT NULL,
  `status` varchar(40) NOT NULL DEFAULT 'RECEIVED',
  `converted_opportunity_id` varchar(40) DEFAULT NULL,
  `submission_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `updated_at` datetime NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `created_by_employee_id` varchar(20) DEFAULT NULL,
  `updated_by_employee_id` varchar(20) DEFAULT NULL,
  `attachment_original_name` varchar(255) DEFAULT NULL,
  `attachment_stored_name` varchar(255) DEFAULT NULL,
  `attachment_stored_path` varchar(500) DEFAULT NULL,
  `attachment_mime_type` varchar(120) DEFAULT NULL,
  `attachment_file_size` bigint(20) DEFAULT NULL,
  `attachment_uploaded_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `quote_requests`
--

INSERT INTO `quote_requests` (`id`, `quote_request_id`, `public_quote_ref`, `intake_channel`, `requester_name`, `requester_company`, `requester_email`, `requester_phone`, `service_category`, `service_type`, `origin_location`, `destination_location`, `warehouse_location`, `warehouse_duration`, `estimated_weight`, `estimated_value_xaf`, `project_cargo_flag`, `cargo_description`, `additional_notes`, `status`, `converted_opportunity_id`, `submission_datetime`, `updated_at`, `created_by_employee_id`, `updated_by_employee_id`, `attachment_original_name`, `attachment_stored_name`, `attachment_stored_path`, `attachment_mime_type`, `attachment_file_size`, `attachment_uploaded_at`) VALUES
(23, '1b2f6d5b-3bae-4a0b-8bc3-34d91d3506e8', 'SQ-2026-000023', 'MANUAL_ENTRY', 'ref', 'pifjp[oaf', 'rq@gmsl.vfj', 'psgok[oksd', 'END_TO_END', 'NON_BONDED_STORAGE', 'kkk;af;jak', 'sdkjf;d', NULL, 'UNKNOWN', NULL, NULL, 0, NULL, NULL, 'CONVERTED_TO_OPPORTUNITY', 'OPP-2026-916095', '2026-01-02 19:44:52', '2026-01-07 08:47:32', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(24, '370924de-f534-407a-b3dd-0c16a3524efd', 'SQ-2026-000013', 'MANUAL_ENTRY', 'pifjp[oaf', 'pifjp[oaf', '', '', '', '', '', '', '', 'UNKNOWN', NULL, 900000000.00, 0, '', 'hj', 'NEW', 'OPP-2026-663674', '2026-01-03 10:02:05', '2026-01-05 05:08:01', 'SL-002', 'SL-00455', NULL, NULL, NULL, NULL, NULL, NULL),
(25, 'b8e48d8e-b368-472a-918d-345a6b9a850a', 'OPP-2026-D0A3E2', 'MANUAL_ENTRY', 'hello', 'helo', 'unknown@example.com', '0000000000', 'UNKNOWN', 'UNKNOWN', '', '', '', 'UNKNOWN', NULL, 89999.00, 0, '', 'Construction', 'NEW', 'b8e48d8e-b368-472a-918d-345a6b9a850a', '2026-01-03 13:09:58', '2026-01-03 13:09:58', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(26, 'a1afc155-cdef-4530-9903-c19c1424de98', 'SQ-2026-000016', 'MANUAL_ENTRY', 'John', 'Shell', 'john@gmail.com', '09000000', 'SEA', 'AIR_STANDARD', 'Nigeria', 'China', 'Lagos', '15–30 DAYS', 9000.00, NULL, 0, NULL, 'ukutkutktu', 'CONVERTED_TO_OPPORTUNITY', NULL, '2026-01-04 21:14:32', '2026-01-04 21:24:09', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(27, '9c8a2d57-ba5b-4b43-a776-0d2fe60cdc9f', 'OPP-2026-A27980', 'MANUAL_ENTRY', 'jgkkgjg', 'jgkkgjg', '', '', '', '', '', '', '', 'UNKNOWN', NULL, 6999999.00, 0, '', 'ggfffhn', 'CONVERTED_TO_OPPORTUNITY', '9c8a2d57-ba5b-4b43-a776-0d2fe60cdc9f', '2026-01-04 21:32:55', '2026-01-05 04:46:50', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(28, 'dcb1c0d0-89e8-408b-bd90-3e769a2d6657', 'SQ-2026-000019', 'MANUAL_ENTRY', 'ken', 'es', 'ken@gmail.com', '0911111111111', 'END_TO_END', 'END_TO_END_SEA', 'nig', 'b', NULL, 'UNKNOWN', 200.00, NULL, 0, NULL, NULL, 'RECEIVED', NULL, '2026-01-05 03:41:42', '2026-01-05 03:41:42', 'SL-001234', 'SL-001234', 'Screenshot_2025-10-07_185816.png', 'dcb1c0d0-89e8-408b-bd90-3e769a2d6657_20260105_034142_d0e61131.png', 'upload/quote_request/dcb1c0d0-89e8-408b-bd90-3e769a2d6657_20260105_034142_d0e61131.png', 'image/png', 315203, '2026-01-05 03:41:42'),
(29, '6f3807a4-940e-450c-a090-75332147ff12', 'OPP-2026-3200DD', 'MANUAL_ENTRY', 'Housing', 'Johnel', 'unknown@example.com', '0000000000', 'UNKNOWN', 'UNKNOWN', '', '', '', 'UNKNOWN', NULL, 70000.00, 0, '', 'Jane Service LTD', 'CONVERTED_TO_OPPORTUNITY', '6f3807a4-940e-450c-a090-75332147ff12', '2026-01-05 04:59:50', '2026-01-07 08:43:33', 'SL-001234', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(30, '9158a73d-e58a-4bc4-8abc-f212a902ab8a', 'SLAS-RFQ-20260106-000002', 'SMART_QUOTE', 'John Doe', 'Epponzi Ng Ltd', 'john@company.com', '+234900000000000000', 'FREIGHT', 'LAND', 'Fond du Lac, United States', 'Chile, Chile', NULL, 'SHORT_TERM', 17685.00, NULL, 0, NULL, 'No', 'CONVERTED_TO_OPPORTUNITY', 'OPP-2026-823317', '2026-01-06 23:36:35', '2026-01-07 08:40:07', NULL, 'SL-002', 'Screenshot (2).png', 'qr_262db1b4a93b6a3c3f84ea3e60691ec5.png', '/uploads/quote_requests/2026/01/qr_262db1b4a93b6a3c3f84ea3e60691ec5.png', 'image/png', 430327, '2026-01-06 23:36:35'),
(31, '95adea2a-b962-45e8-b739-64636f197d82', 'SLAS-RFQ-20260107-000001', 'MANUAL_ENTRY', 'Gredna logistics', 'Gredna logistics', '', '', '', '', '', '', '', 'UNKNOWN', NULL, 4500000.00, 0, '', 'Hot Containers', 'WON', 'OPP-2026-872250', '2026-01-07 07:46:28', '2026-01-07 09:35:53', NULL, 'SL-002', 'Screenshot (1).png', 'qr_4fa104e9d60df13723de36d788e839b6.png', '/uploads/quote_requests/2026/01/qr_4fa104e9d60df13723de36d788e839b6.png', 'image/png', 430132, '2026-01-07 07:46:28'),
(32, 'df733eef-e664-4258-82f1-d88a8a2bcda4', 'SQ-2026-000038', 'MANUAL_ENTRY', 'osdpksoa', 'dk;sasal', 'akdspaso@gmail.com', '2727728821', 'AIR_FREIGHT_EXPORT', 'CIF', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'ipidsaapdd', 'UNKNOWN', 39999.00, NULL, 0, NULL, NULL, 'CONVERTED_TO_OPPORTUNITY', 'OPP-2026-194591', '2026-01-07 14:09:15', '2026-01-07 14:09:18', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(33, 'd1f8f959-0153-4bc7-bf4d-b1c86e5eba5e', 'SLAS-RFQ-20260107-000002', 'SMART_QUOTE', 'hello', 'djksjds', 'keuei@njs.i', '7873474637', 'FREIGHT', 'LAND', 'Hjørring, Denmark', 'Li, Baoding, China', NULL, 'SHORT_TERM', 11084.00, NULL, 0, NULL, NULL, 'RECEIVED', NULL, '2026-01-07 15:16:09', '2026-01-07 15:16:09', NULL, NULL, 'green-logistics-&-esg-commitment.pdf', 'qr_b078975641143403c5830f0b6207a650.pdf', '/uploads/quote_requests/2026/01/qr_b078975641143403c5830f0b6207a650.pdf', 'application/pdf', 402484, '2026-01-07 15:16:09'),
(34, '0af5af20-7158-40cc-9c12-51d5d35087f1', 'SLAS-RFQ-20260107-000003', 'SMART_QUOTE', 'hdsk', 'dsds', 'dsd@djskjds.ci', '456789', 'FREIGHT', 'LAND', 'Long Hẹ Commune, Vietnam', 'douralin', NULL, 'SHORT_TERM', 12927.00, NULL, 0, NULL, '45678', 'RECEIVED', NULL, '2026-01-07 15:37:37', '2026-01-07 15:37:37', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(35, '05b495d5-b55b-47a1-badf-8f354dc08cac', 'SLAS-RFQ-20260107-000004', 'SMART_QUOTE', 'New quote', 'hauys', 'poe@goal.com', '23453973928', 'FREIGHT', 'SEA', 'Ko Shu, Thailand', 'Uíge Province, Angola', NULL, 'SHORT_TERM', 16468.00, NULL, 0, NULL, 'skjadbkj', 'RECEIVED', NULL, '2026-01-07 15:57:56', '2026-01-07 15:57:56', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(36, '9dcfcc77-973d-4ef5-abf1-50e42ffd76ba', 'SLAS-RFQ-20260107-000005', 'SMART_QUOTE', 'New quote', 'hauys', 'poe@goal.com', '23453973928', 'FREIGHT', 'SEA', 'Ko Shu, Thailand', 'Uíge Province, Angola', NULL, 'SHORT_TERM', 16468.00, NULL, 0, NULL, 'skjadbkj', 'RECEIVED', NULL, '2026-01-07 16:09:13', '2026-01-07 16:09:13', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(37, '75354428-4fea-4a7c-bdeb-e3d0ade01f65', 'SLAS-RFQ-20260107-000006', 'SMART_QUOTE', 'New quote', 'hauys', 'poe@goal.com', '23453973928', 'FREIGHT', 'SEA', 'Ko Shu, Thailand', 'Uíge Province, Angola', NULL, 'SHORT_TERM', 16468.00, NULL, 0, NULL, 'skjadbkj', 'RECEIVED', NULL, '2026-01-07 16:11:29', '2026-01-07 16:11:29', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(38, '4e0b6f95-193c-4892-bab7-445ff7b9f90f', 'SLAS-RFQ-20260107-000007', 'MANUAL_ENTRY', 'Jerry', 'hnknk', 'An@gmail.ck', '223456789', 'WAREHOUSING', 'DAP', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'Huế, Vietnam', '7–14 DAYS', 20081.00, NULL, 0, NULL, 'yuj', 'RECEIVED', NULL, '2026-01-07 16:27:02', '2026-01-07 16:43:46', NULL, 'SL-002', 'Freight_Forwarding_details.docx', '4e0b6f95-193c-4892-bab7-445ff7b9f90f_20260107_164346_128decf9.docx', 'upload/quote_request/4e0b6f95-193c-4892-bab7-445ff7b9f90f_20260107_164346_128decf9.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 17440, '2026-01-07 16:43:46'),
(39, 'bba23559-7b3c-437d-bc10-8b4d56fb5c25', 'SQ-2026-000039', 'MANUAL_ENTRY', 'John Kennedy', 'pifjp[oaf', 'john.kennedy@gredna.com', '2379309302920', 'AIR_FREIGHT_IMPORT', 'FOB', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', '7877', '7–14 DAYS', 777777.00, NULL, 0, NULL, 'dfghj', 'RECEIVED', NULL, '2026-01-07 16:54:15', '2026-01-07 16:54:15', 'SL-002', 'SL-002', 'Finance_Dashboard.docx', 'bba23559-7b3c-437d-bc10-8b4d56fb5c25_20260107_165415_6198b5d4.docx', 'uploads/quote_requests/bba23559-7b3c-437d-bc10-8b4d56fb5c25_20260107_165415_6198b5d4.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 12016, '2026-01-07 16:54:15'),
(40, '96a1a8d0-fd26-4c32-851f-a2751d7d4c7e', 'SQ-2026-000040', 'MANUAL_ENTRY', 'John Kennedy', 'pifjp[oaf', 'john.kenn@gredna.com', '2379309302920', 'SEA_FREIGHT_IMPORT', 'FCA', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'ert90000', '7–14 DAYS', 60000.00, NULL, 0, NULL, '5678', 'RECEIVED', NULL, '2026-01-07 16:57:01', '2026-01-07 16:57:01', 'SL-002', 'SL-002', 'Finance_Dashboard.docx', '96a1a8d0-fd26-4c32-851f-a2751d7d4c7e_20260107_165701_ffac4999.docx', 'upload/quote_request/96a1a8d0-fd26-4c32-851f-a2751d7d4c7e_20260107_165701_ffac4999.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 12016, '2026-01-07 16:57:01'),
(41, '2ad0da6e-034c-48fb-9057-1fab27859886', 'SQ-2026-000041', 'MANUAL_ENTRY', 'John Kennedy', 'Gredna logistics', 'john.kennedy@grena.com', '2379309302920', 'WAREHOUSING', 'CIP', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'uiui', '15–30 DAYS', 890000.00, NULL, 0, NULL, 'iuoi', 'UNDER_REVIEW', NULL, '2026-01-07 17:23:38', '2026-01-07 17:23:38', 'SL-002', 'SL-002', 'Finance_Dashboard.docx', '2ad0da6e-034c-48fb-9057-1fab27859886_20260107_172338_380d6e15.docx', 'uploads/2ad0da6e-034c-48fb-9057-1fab27859886_20260107_172338_380d6e15.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 12016, '2026-01-07 17:23:38'),
(47, '9f29daf8-2d9d-45ae-9458-4d018ef66fd2', 'SQ-2026-000042', 'MANUAL_ENTRY', 'pifjp[oaf', 'pifjp[oaf', 'john.kennedy@gra.com', '2379309302920', 'INLAND_TRANSPORTATION', 'CFR', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'ertyu', '7–14 DAYS', 76776.00, NULL, 0, NULL, 'yuty', 'UNDER_REVIEW', NULL, '2026-01-07 17:41:37', '2026-01-07 17:41:37', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(48, '3168a546-53a4-40d4-9907-d73f09c2191f', 'SQ-2026-000043', 'MANUAL_ENTRY', 'John Kennedy', 'Gredna logistics', 'john.kennedy@gra.com', '2379309302920', 'SEA_FREIGHT_EXPORT', 'EXW', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', 'ertyu', '15–30 DAYS', 67.00, NULL, 0, NULL, NULL, 'UNDER_REVIEW', NULL, '2026-01-07 18:14:24', '2026-01-07 18:14:24', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL),
(49, '261e8a70-124e-4a47-88ca-6d9896ed57d9', 'SQ-2026-000045', 'MANUAL_ENTRY', 'John Kennedy', 'Gredna logistics', 'john.kennedy@gredna.com', '2379309302920', 'SEA_FREIGHT_IMPORT', 'EXW', 'Antwerp, Belgium', 'Douala, Douala II, Cameroon', '678', '7–14 DAYS', 5678.00, NULL, 0, NULL, 'gh', 'RECEIVED', NULL, '2026-01-07 20:28:50', '2026-01-07 20:28:50', 'SL-002', 'SL-002', NULL, NULL, NULL, NULL, NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `quote_request_attachments`
--

CREATE TABLE `quote_request_attachments` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `quote_request_id` char(36) NOT NULL,
  `original_name` varchar(255) NOT NULL,
  `stored_name` varchar(255) NOT NULL,
  `stored_path` varchar(255) NOT NULL,
  `mime_type` varchar(120) DEFAULT NULL,
  `file_size` bigint(20) UNSIGNED DEFAULT NULL,
  `uploaded_by_employee_id` varchar(20) DEFAULT NULL,
  `uploaded_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `quote_request_documents`
--

CREATE TABLE `quote_request_documents` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `quote_request_id` char(36) NOT NULL,
  `document_type` varchar(60) NOT NULL DEFAULT 'QUOTE_ATTACHMENT',
  `original_name` varchar(255) NOT NULL,
  `stored_name` varchar(255) NOT NULL,
  `stored_path` varchar(500) NOT NULL,
  `mime_type` varchar(120) NOT NULL,
  `file_size_bytes` bigint(20) UNSIGNED NOT NULL,
  `uploaded_at` datetime NOT NULL,
  `uploaded_ip` varchar(45) DEFAULT NULL,
  `user_agent` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `quote_request_documents`
--

INSERT INTO `quote_request_documents` (`id`, `quote_request_id`, `document_type`, `original_name`, `stored_name`, `stored_path`, `mime_type`, `file_size_bytes`, `uploaded_at`, `uploaded_ip`, `user_agent`) VALUES
(1, '0af5af20-7158-40cc-9c12-51d5d35087f1', 'QUOTE_ATTACHMENT', 'code-of-conduct (1).pdf', 'qr_e31381f8ec5759f8c955dc36742ef332.pdf', '/uploads/quote_requests/2026/01/qr_e31381f8ec5759f8c955dc36742ef332.pdf', 'application/pdf', 201580, '2026-01-07 15:37:37', '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(3, '9dcfcc77-973d-4ef5-abf1-50e42ffd76ba', 'QUOTE_ATTACHMENT', 'WhatsApp Image 2025-12-27 at 12.50.27 AM.jpeg', 'qr_516d847e4b9e88e250b36fab7a63566f.jpg', '/uploads/quote_requests/2026/01/qr_516d847e4b9e88e250b36fab7a63566f.jpg', 'image/jpeg', 91406, '2026-01-07 16:09:14', '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(4, '75354428-4fea-4a7c-bdeb-e3d0ade01f65', 'QUOTE_ATTACHMENT', 'WhatsApp Image 2025-12-27 at 12.50.27 AM.jpeg', 'qr_262821dd27f3fab062e7a2bb85f6a54c.jpg', '/uploads/quote_requests/2026/01/qr_262821dd27f3fab062e7a2bb85f6a54c.jpg', 'image/jpeg', 91406, '2026-01-07 16:11:29', '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(5, '4e0b6f95-193c-4892-bab7-445ff7b9f90f', 'QUOTE_ATTACHMENT', 'code-of-conduct (1).pdf', 'qr_35728ed7e0e0e411ce32499d93a726cc.pdf', '/uploads/qr_35728ed7e0e0e411ce32499d93a726cc.pdf', 'application/pdf', 201580, '2026-01-07 16:27:02', '::1', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'),
(6, '9f29daf8-2d9d-45ae-9458-4d018ef66fd2', 'QUOTE_ATTACHMENT', 'download_2_.jpg', '9f29daf8-2d9d-45ae-9458-4d018ef66fd2_20260107_174137_de50e5fb.jpg', 'uploads/9f29daf8-2d9d-45ae-9458-4d018ef66fd2_20260107_174137_de50e5fb.jpg', 'image/jpeg', 599, '2026-01-07 17:41:37', NULL, NULL),
(7, '3168a546-53a4-40d4-9907-d73f09c2191f', 'QUOTE_ATTACHMENT', 'Finance_Dashboard.docx', '3168a546-53a4-40d4-9907-d73f09c2191f_20260107_181424_03316055.docx', 'uploads/3168a546-53a4-40d4-9907-d73f09c2191f_20260107_181424_03316055.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 12016, '2026-01-07 18:14:24', NULL, NULL),
(8, '261e8a70-124e-4a47-88ca-6d9896ed57d9', 'QUOTE_ATTACHMENT', '3168a546-53a4-40d4-9907-d73f09c2191f_20260107_181424_03316055_1_.docx', '261e8a70-124e-4a47-88ca-6d9896ed57d9_20260107_202850_f03ab88e.docx', 'uploads/261e8a70-124e-4a47-88ca-6d9896ed57d9_20260107_202850_f03ab88e.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 12016, '2026-01-07 20:28:50', NULL, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `quote_request_history`
--

CREATE TABLE `quote_request_history` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `quote_request_id` char(36) NOT NULL,
  `at_datetime` datetime NOT NULL DEFAULT current_timestamp(),
  `by_role` varchar(30) NOT NULL,
  `by_employee_id` varchar(20) DEFAULT NULL,
  `message` varchar(255) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `quote_request_history`
--

INSERT INTO `quote_request_history` (`id`, `quote_request_id`, `at_datetime`, `by_role`, `by_employee_id`, `message`) VALUES
(28, '1b2f6d5b-3bae-4a0b-8bc3-34d91d3506e8', '2026-01-02 19:44:52', 'ADMIN', 'SL-002', 'Created manually');

-- --------------------------------------------------------

--
-- Table structure for table `quote_request_upload_staging`
--

CREATE TABLE `quote_request_upload_staging` (
  `id` bigint(20) UNSIGNED NOT NULL,
  `upload_token` char(36) NOT NULL,
  `original_name` varchar(255) NOT NULL,
  `stored_name` varchar(255) NOT NULL,
  `storage_path` varchar(500) NOT NULL,
  `mime_type` varchar(120) DEFAULT NULL,
  `file_size` bigint(20) UNSIGNED DEFAULT NULL,
  `uploaded_by_employee_id` varchar(20) DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `sales_opportunity`
--

CREATE TABLE `sales_opportunity` (
  `opportunity_id` char(36) NOT NULL,
  `source_channel` enum('SMART_QUOTE','CONTACT_US','PARTNERSHIP_PORTAL','WALK_IN','WHATSAPP','EMAIL','PHONE','OTHER') NOT NULL,
  `source_reference_id` char(36) NOT NULL,
  `campaign_id` char(36) DEFAULT NULL,
  `assigned_sales_user_id` int(11) NOT NULL,
  `service_scope` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL CHECK (json_valid(`service_scope`)),
  `stage` enum('NEW','QUALIFIED','PRICING_IN_PROGRESS','QUOTATION_SENT','NEGOTIATION','WON','LOST') NOT NULL DEFAULT 'NEW',
  `estimated_value` decimal(15,2) DEFAULT NULL,
  `status_updated_at` datetime NOT NULL DEFAULT current_timestamp(),
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `supplier_documents`
--

CREATE TABLE `supplier_documents` (
  `id` int(11) NOT NULL,
  `supplier_id` varchar(20) NOT NULL,
  `document_type` enum('TAXPAYER_CARD','BUSINESS_LICENSE','BANK_RIB','INSURANCE','OTHER') NOT NULL,
  `storage_mode` enum('DIGITAL','PHYSICAL') NOT NULL,
  `file_path` varchar(255) DEFAULT NULL COMMENT 'For Digital: Path to PDF/IMG',
  `physical_ref` varchar(100) DEFAULT NULL COMMENT 'For Physical: Binder/Folder ID',
  `uploaded_by` int(11) NOT NULL,
  `uploaded_at` datetime DEFAULT current_timestamp(),
  `original_name` varchar(255) DEFAULT NULL,
  `stored_name` varchar(255) DEFAULT NULL,
  `mime_type` varchar(100) DEFAULT NULL,
  `file_size` int(11) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `supplier_master`
--

CREATE TABLE `supplier_master` (
  `supplier_id` varchar(20) NOT NULL COMMENT 'Format: SLAS-SS-XXXXXXX',
  `supplier_name` varchar(150) NOT NULL,
  `supplier_type` enum('TRANSPORTER','SHIPPING_LINE','CUSTOMS_BROKER','AIRLINE','WAREHOUSE_PROVIDER','SERVICE_PROVIDER','GOVERNMENT_AGENCY','INSPECTION_BODY') NOT NULL,
  `contact_person` varchar(100) NOT NULL,
  `contact_email` varchar(100) NOT NULL,
  `contact_phone` varchar(50) NOT NULL,
  `niu` varchar(50) DEFAULT NULL,
  `rccm` varchar(50) DEFAULT NULL,
  `address` text NOT NULL,
  `country` varchar(50) NOT NULL DEFAULT 'Cameroon',
  `payment_method` enum('CASH','BANK_TRANSFER','CHEQUE','MOBILE_MONEY') NOT NULL DEFAULT 'CASH',
  `payment_terms_days` int(11) NOT NULL DEFAULT 30,
  `bank_name` varchar(100) DEFAULT NULL,
  `account_number` varchar(50) DEFAULT NULL,
  `account_name` varchar(100) DEFAULT NULL,
  `momo_network` enum('MTN','ORANGE') DEFAULT NULL,
  `momo_number` varchar(20) DEFAULT NULL,
  `rating` tinyint(3) UNSIGNED DEFAULT 0 COMMENT '1-5 Stars',
  `evaluation_notes` text DEFAULT NULL,
  `cached_payables` decimal(15,2) DEFAULT 0.00,
  `status` enum('ACTIVE','DEACTIVATED') NOT NULL DEFAULT 'ACTIVE',
  `deactivation_reason` text DEFAULT NULL,
  `created_at` datetime DEFAULT current_timestamp(),
  `created_by` int(11) NOT NULL,
  `updated_at` datetime DEFAULT NULL ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `supplier_master`
--

INSERT INTO `supplier_master` (`supplier_id`, `supplier_name`, `supplier_type`, `contact_person`, `contact_email`, `contact_phone`, `niu`, `rccm`, `address`, `country`, `payment_method`, `payment_terms_days`, `bank_name`, `account_number`, `account_name`, `momo_network`, `momo_number`, `rating`, `evaluation_notes`, `cached_payables`, `status`, `deactivation_reason`, `created_at`, `created_by`, `updated_at`) VALUES
('SLAS-SS-0001401', 'ertyui', 'TRANSPORTER', 'rtyui', 'dfghjk@shd.m', '0900000', '456789', NULL, 'ertyrtyui', 'Cameroon', 'BANK_TRANSFER', 30, 'Hello', '09865', 'cvbnm', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-02 08:50:11', 4, '2026-01-02 08:50:11'),
('SLAS-SS-0001402', 'Jane Akpabio', 'TRANSPORTER', 'Hllary', 'ruth@gm.cn', '09000000', '09836535', '1213224', 'hygst', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '09090909', 'ASsedd', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-02 08:51:25', 4, '2026-01-02 08:51:25'),
('SLAS-SS-0001403', 'Anthonyp', 'CUSTOMS_BROKER', 'Tboi', 'tbi@gmail.com', '09000000', '129901280', '1212121212', 'Jenny Road', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-02 09:18:13', 4, '2026-01-07 06:39:59'),
('SLAS-SS-0001404', 'Grace', 'AIRLINE', 'Aang', 'aang@gmail.com', '090', '1234567', '17943', 'hopes Town', 'Cameroon', 'BANK_TRANSFER', 30, 'Aang Jay', '098565', 'Zenith Bank', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-02 09:23:35', 4, '2026-01-02 09:23:35'),
('SLAS-SS-0001405', 'Andre', 'SHIPPING_LINE', 'Kenny', 'tbi@gmail.com', '09000000', '12221', '1212121212', 'Kogi state', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, 'Hello', 0.00, 'ACTIVE', NULL, '2026-01-07 06:41:09', 4, '2026-01-07 16:41:43'),
('SLAS-SS-0001406', 'Anthonyp', 'CUSTOMS_BROKER', 'Tboi', 'sdfghjf@gmd.cjj', '09000000', 'dhiuc', '1212121212', 'ui', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 06:46:34', 4, '2026-01-07 06:46:34'),
('SLAS-SS-0001407', 'Anthonyp', 'TRANSPORTER', 'Tboi', 'sdfghj@gmd.cjj', '09000000', '23456ui', '1212121212', 'ertyui', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 06:55:29', 4, '2026-01-07 06:55:29'),
('SLAS-SS-0001408', 'Anthonyp', 'TRANSPORTER', 'Tboi', 'sdfghj@gmd.cjj', '09000000', '34567', '1212121212', 'dfghj', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 06:58:27', 4, '2026-01-07 06:58:27'),
('SLAS-SS-0001409', 'xcdfghj', 'TRANSPORTER', 'Tboi', 'sdfghj@gmd.cjj', '09000000', 'rtyui', NULL, 'yui', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 07:00:36', 4, '2026-01-07 07:00:36'),
('SLAS-SS-0001410', 'xcdfghj', 'TRANSPORTER', 'Tboi', 'sdfghj@gmd.cjj', '09000000', '45678', '1212121212', 'fghjk', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 07:30:15', 4, '2026-01-07 07:30:15'),
('SLAS-SS-0001411', 'Anthonyp', 'SHIPPING_LINE', 'Tboi', 'tbi@gmail.com', '09000000', 'hellp', '1212121212', 'kkkjjhjhjh', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 17:46:20', 4, '2026-01-07 17:46:20'),
('SLAS-SS-0001412', 'xcdfghj', 'TRANSPORTER', 'Tboi', 'tbi@gmail.com', 'ipjq;lasd;l', '56789', '1212121212', 'sdfghjk', 'Cameroon', 'BANK_TRANSFER', 30, 'Access', '1234', 'Tboi Anthony', NULL, NULL, 0, NULL, 0.00, 'ACTIVE', NULL, '2026-01-07 18:21:45', 4, '2026-01-07 18:21:45');

-- --------------------------------------------------------

--
-- Table structure for table `system_alerts`
--

CREATE TABLE `system_alerts` (
  `alert_id` int(11) NOT NULL,
  `target_role` varchar(50) NOT NULL,
  `message` text NOT NULL,
  `ref_link` varchar(100) DEFAULT NULL,
  `created_by_user_id` int(11) DEFAULT NULL,
  `is_read` tinyint(1) DEFAULT 0,
  `created_at` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `system_metrics`
--

CREATE TABLE `system_metrics` (
  `id` bigint(20) NOT NULL,
  `timestamp` datetime DEFAULT current_timestamp(),
  `active_sessions_count` int(11) DEFAULT 0,
  `failed_logins_24h` int(11) DEFAULT 0,
  `suspended_users_count` int(11) DEFAULT 0,
  `api_uptime_percentage` decimal(5,2) DEFAULT 100.00,
  `server_load_cpu` int(11) DEFAULT 0,
  `db_latency_ms` int(11) DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `system_sequences`
--

CREATE TABLE `system_sequences` (
  `sequence_name` varchar(50) NOT NULL,
  `current_value` int(10) UNSIGNED NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `system_sequences`
--

INSERT INTO `system_sequences` (`sequence_name`, `current_value`) VALUES
('costing_ref', 2300);

-- --------------------------------------------------------

--
-- Table structure for table `user_auth`
--

CREATE TABLE `user_auth` (
  `user_id` int(11) NOT NULL,
  `employee_id` varchar(20) NOT NULL,
  `username` varchar(50) NOT NULL,
  `password_hash` varchar(255) NOT NULL,
  `role` enum('SALES','OPERATIONS','FINANCE','ADMIN','MANAGEMENT') NOT NULL,
  `authority_capabilities` set('ISSUER','VALIDATOR','APPROVER') NOT NULL DEFAULT 'ISSUER',
  `last_login` datetime DEFAULT NULL,
  `is_active` tinyint(1) DEFAULT 1,
  `must_set_password` tinyint(1) NOT NULL DEFAULT 0,
  `password_set_at` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `user_auth`
--

INSERT INTO `user_auth` (`user_id`, `employee_id`, `username`, `password_hash`, `role`, `authority_capabilities`, `last_login`, `is_active`, `must_set_password`, `password_set_at`) VALUES
(4, 'SL-002', 'john.peter', '$2y$10$dpjYn7xU6Yc.GLbAhLq/YuHvEE1AXQ7ANOBJlf6Ei.cs5x678pIBC', 'ADMIN', 'ISSUER,VALIDATOR,APPROVER', '2026-02-19 19:51:43', 1, 0, NULL),
(5, 'SL-002', 'main', '', 'ADMIN', 'ISSUER,VALIDATOR,APPROVER', NULL, 1, 0, NULL),
(10, 'SL-004', 'ma.peter', '$2y$10$9vZOfc4PNL89wkQoJnUoUej8tc8vcLnZS9.cTXFMZPpw2fSaOp2Ky', 'OPERATIONS', 'ISSUER', NULL, 1, 1, NULL),
(11, 'SL-004', 'man', '$2y$10$MKaTgiKLTUss4FXygP8L0.g2viBGf0xurrrgk2miF5XgOFfWwcuPG', 'OPERATIONS', 'ISSUER', NULL, 1, 1, NULL),
(15, 'SL-3178841', 'sdjdka', '$2y$10$Wr..Gs3SKAD7hBqUu2T42uHXDzPQcG.FJXQbjSd.qPBfhiCe78JSC', 'ADMIN', 'ISSUER', NULL, 0, 1, NULL),
(19, 'SL-1131687', 'gred', '', 'OPERATIONS', 'ISSUER,VALIDATOR', NULL, 1, 0, NULL),
(20, 'SL-6140868', 'greggeorge', '', 'SALES', 'ISSUER,VALIDATOR', NULL, 1, 0, NULL),
(21, 'SL-1146956', 'andre', '', 'SALES', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(22, 'SL-006', 'jane.peter', '$2y$10$s7hr9RJL5natzI4FuDvh0u1IVkhwR0vABrZw6nmlLNaAjwpEKPaSy', 'SALES', 'ISSUER,VALIDATOR,APPROVER', NULL, 1, 0, NULL),
(23, 'SL-001234', 'hope.peter', '$2y$10$T01UjOQfTKTzD0dpMV2kO.plP5/F/HVsKNXe3tKE30HrElHUx.FPm', 'SALES', 'ISSUER,VALIDATOR,APPROVER', '2026-02-19 19:50:21', 1, 0, NULL),
(24, 'SL-00455', 'kenny', '$2y$10$HaQuw0AhHGg7vNnVsG3LzuMqE1NjCxVDR4NBs5nqJYJkFhTmBVpvK', 'MANAGEMENT', 'ISSUER', '2026-02-03 19:07:46', 1, 0, NULL),
(25, 'SL-00189', 'preye', '$2y$10$R.L2qEHJNfNWLk3.PxRWtu9.6JRIzajr/cUSboJghmTH23VKmP7rS', 'FINANCE', 'ISSUER', '2026-01-12 15:59:54', 1, 0, NULL),
(26, 'SL-2019138', 'victoria', '', 'OPERATIONS', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(28, 'SL-9034294', 'ann', '', 'SALES', 'ISSUER', NULL, 0, 1, NULL),
(29, 'SL-2447501', 'hero', '', 'OPERATIONS', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(31, 'SL-7226193', 'sdfghj', '', 'OPERATIONS', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(35, 'SL-2867943', 'anthony', '', 'OPERATIONS', 'ISSUER,VALIDATOR', NULL, 0, 1, NULL),
(39, 'SL-00488', 'jamiu', '$2y$10$Fr1/jHzohFVejlCkWoVWmuAKeGlZnTpgyKhmlo4M29WPISlTgMRYG', 'OPERATIONS', 'ISSUER,VALIDATOR,APPROVER', '2026-01-15 04:07:55', 1, 0, NULL),
(40, 'SL-6952177', 'johnsmith', '', 'FINANCE', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(41, 'SL-9135900', 'greganthony', '', 'MANAGEMENT', 'VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(42, 'SL-8858748', 'kenabdul.com', '', 'OPERATIONS', 'ISSUER', NULL, 0, 1, NULL),
(43, 'SL-7683837', 'alberthook', '', 'FINANCE', 'ISSUER', NULL, 0, 1, NULL),
(46, 'SL-2636311', 'arduino', '', 'ADMIN', 'ISSUER,VALIDATOR,APPROVER', NULL, 0, 1, NULL),
(48, 'SL-4785314', 'dsjkk', '', 'OPERATIONS', 'ISSUER', NULL, 0, 1, NULL),
(49, 'SL-6582708', 'hghv2', '', 'OPERATIONS', 'ISSUER', NULL, 0, 1, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `user_sessions`
--

CREATE TABLE `user_sessions` (
  `session_id` varchar(64) NOT NULL,
  `user_id` int(11) NOT NULL,
  `ip_address` varchar(45) NOT NULL,
  `user_agent` text NOT NULL,
  `login_time` timestamp NOT NULL DEFAULT current_timestamp(),
  `last_activity` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `status` enum('ACTIVE','LOGGED_OUT','TIMEOUT') DEFAULT 'ACTIVE'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Stand-in structure for view `view_cost_item_details`
-- (See below for the actual view)
--
CREATE TABLE `view_cost_item_details` (
`file_ref_no` varchar(11)
,`client_name` varchar(150)
,`item_name` varchar(100)
,`actual_cost` decimal(15,2)
,`advance_received` decimal(15,2)
,`balance` decimal(16,2)
,`notes` text
,`updated_at` datetime
,`item_coverage_pct` decimal(21,2)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `view_cost_tracking_kpis`
-- (See below for the actual view)
--
CREATE TABLE `view_cost_tracking_kpis` (
`total_files_tracked` bigint(21)
,`files_auto_status` bigint(21)
,`files_on_hold` bigint(21)
,`total_costs_incurred` decimal(37,2)
,`total_advances_received` decimal(37,2)
,`total_balance_outstanding` decimal(38,2)
,`avg_cost_per_item` decimal(16,2)
,`avg_advance_per_item` decimal(16,2)
,`overall_coverage_pct` decimal(43,2)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `view_cost_tracking_master`
-- (See below for the actual view)
--
CREATE TABLE `view_cost_tracking_master` (
`file_ref_no` varchar(11)
,`client_name` varchar(150)
,`bl_number` varchar(60)
,`arrival_date` datetime
,`destination` varchar(150)
,`service_type` enum('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','AIR_FREIGHT_IMPORT','AIR_FREIGHT_EXPORT','HINTERLAND_TRANSIT','INLAND_TRANSPORTATION','WAREHOUSING','END_TO_END_AIR_FREIGHT','END_TO_END_SEA_FREIGHT','BUSINESS_REPRESENTATION')
,`ledger_id` int(11)
,`manual_status` enum('AUTO','ON_HOLD')
,`tracking_started` datetime
,`last_updated` datetime
,`total_cost` decimal(37,2)
,`total_advance` decimal(37,2)
,`total_balance` decimal(38,2)
,`calculated_status` varchar(11)
,`coverage_percentage` decimal(43,2)
);

-- --------------------------------------------------------

--
-- Table structure for table `workflow_events`
--

CREATE TABLE `workflow_events` (
  `event_id` bigint(20) NOT NULL,
  `entity_type` varchar(60) NOT NULL,
  `entity_id` varchar(64) NOT NULL,
  `event_type` varchar(60) NOT NULL,
  `actor_user_id` int(11) NOT NULL,
  `payload` longtext CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL CHECK (json_valid(`payload`)),
  `created_at` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Structure for view `view_cost_item_details`
--
DROP TABLE IF EXISTS `view_cost_item_details`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `view_cost_item_details`  AS SELECT `l`.`operations_file_reference` AS `file_ref_no`, `op`.`client_bill_to` AS `client_name`, `e`.`item_name` AS `item_name`, `e`.`actual_cost` AS `actual_cost`, `e`.`advance_received` AS `advance_received`, `e`.`actual_cost`- `e`.`advance_received` AS `balance`, `e`.`notes` AS `notes`, `e`.`updated_at` AS `updated_at`, CASE WHEN `e`.`actual_cost` > 0 THEN round(`e`.`advance_received` / `e`.`actual_cost` * 100,2) ELSE 0 END AS `item_coverage_pct` FROM ((`cost_entries` `e` join `cost_tracking_ledger` `l` on(`e`.`ledger_id` = `l`.`ledger_id`)) join `operations_file_master` `op` on(`l`.`operations_file_reference` = `op`.`operations_file_reference`)) WHERE `op`.`service_type` in ('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','END_TO_END_SEA_FREIGHT','HINTERLAND_TRANSIT') ORDER BY `l`.`operations_file_reference` ASC, `e`.`item_name` ASC ;

-- --------------------------------------------------------

--
-- Structure for view `view_cost_tracking_kpis`
--
DROP TABLE IF EXISTS `view_cost_tracking_kpis`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `view_cost_tracking_kpis`  AS SELECT count(distinct `l`.`operations_file_reference`) AS `total_files_tracked`, count(distinct case when `l`.`manual_status` = 'AUTO' then `l`.`operations_file_reference` end) AS `files_auto_status`, count(distinct case when `l`.`manual_status` = 'ON_HOLD' then `l`.`operations_file_reference` end) AS `files_on_hold`, coalesce(sum(`e`.`actual_cost`),0) AS `total_costs_incurred`, coalesce(sum(`e`.`advance_received`),0) AS `total_advances_received`, coalesce(sum(`e`.`actual_cost` - `e`.`advance_received`),0) AS `total_balance_outstanding`, round(avg(`e`.`actual_cost`),2) AS `avg_cost_per_item`, round(avg(`e`.`advance_received`),2) AS `avg_advance_per_item`, CASE WHEN sum(`e`.`actual_cost`) > 0 THEN round(sum(`e`.`advance_received`) / sum(`e`.`actual_cost`) * 100,2) ELSE 0 END AS `overall_coverage_pct` FROM ((`cost_tracking_ledger` `l` join `cost_entries` `e` on(`l`.`ledger_id` = `e`.`ledger_id`)) join `operations_file_master` `op` on(`l`.`operations_file_reference` = `op`.`operations_file_reference`)) WHERE `op`.`service_type` in ('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','END_TO_END_SEA_FREIGHT','HINTERLAND_TRANSIT') ;

-- --------------------------------------------------------

--
-- Structure for view `view_cost_tracking_master`
--
DROP TABLE IF EXISTS `view_cost_tracking_master`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `view_cost_tracking_master`  AS SELECT `op`.`operations_file_reference` AS `file_ref_no`, `op`.`client_bill_to` AS `client_name`, `op`.`sea_bl` AS `bl_number`, coalesce(`op`.`ata`,`op`.`eta`) AS `arrival_date`, `op`.`place_delivery` AS `destination`, `op`.`service_type` AS `service_type`, `l`.`ledger_id` AS `ledger_id`, `l`.`manual_status` AS `manual_status`, `l`.`created_at` AS `tracking_started`, `l`.`updated_at` AS `last_updated`, coalesce(sum(`e`.`actual_cost`),0) AS `total_cost`, coalesce(sum(`e`.`advance_received`),0) AS `total_advance`, coalesce(sum(`e`.`actual_cost` - `e`.`advance_received`),0) AS `total_balance`, CASE WHEN `l`.`manual_status` = 'ON_HOLD' THEN 'ON HOLD' WHEN coalesce(sum(`e`.`actual_cost`),0) = 0 THEN 'NOT STARTED' WHEN coalesce(sum(`e`.`actual_cost` - `e`.`advance_received`),0) <= 0 THEN 'COMPLETED' ELSE 'IN PROGRESS' END AS `calculated_status`, CASE WHEN coalesce(sum(`e`.`actual_cost`),0) > 0 THEN round(coalesce(sum(`e`.`advance_received`),0) / sum(`e`.`actual_cost`) * 100,2) ELSE 0 END AS `coverage_percentage` FROM ((`operations_file_master` `op` left join `cost_tracking_ledger` `l` on(`op`.`operations_file_reference` = `l`.`operations_file_reference`)) left join `cost_entries` `e` on(`l`.`ledger_id` = `e`.`ledger_id`)) WHERE `op`.`service_type` in ('SEA_FREIGHT_IMPORT','SEA_FREIGHT_EXPORT','END_TO_END_SEA_FREIGHT','HINTERLAND_TRANSIT') GROUP BY `op`.`operations_file_reference`, `op`.`client_bill_to`, `op`.`sea_bl`, `op`.`ata`, `op`.`eta`, `op`.`place_delivery`, `op`.`service_type`, `l`.`ledger_id`, `l`.`manual_status`, `l`.`created_at`, `l`.`updated_at` ORDER BY coalesce(`op`.`ata`,`op`.`eta`) DESC, `op`.`operations_file_reference` ASC ;

--
-- Indexes for dumped tables
--

--
-- Indexes for table `accounting_periods`
--
ALTER TABLE `accounting_periods`
  ADD PRIMARY KEY (`period_id`);

--
-- Indexes for table `active_sessions`
--
ALTER TABLE `active_sessions`
  ADD PRIMARY KEY (`session_id`),
  ADD KEY `idx_user_last_activity` (`user_id`,`last_activity`);

--
-- Indexes for table `actual_expenditures`
--
ALTER TABLE `actual_expenditures`
  ADD PRIMARY KEY (`aej_id`),
  ADD KEY `idx_aej_file` (`operations_file_reference`,`status`);

--
-- Indexes for table `actual_expenditure_lines`
--
ALTER TABLE `actual_expenditure_lines`
  ADD PRIMARY KEY (`line_id`),
  ADD KEY `idx_aej_lines` (`aej_id`);

--
-- Indexes for table `admin_dashboard_kpis`
--
ALTER TABLE `admin_dashboard_kpis`
  ADD PRIMARY KEY (`kpi_id`),
  ADD UNIQUE KEY `uq_role_key` (`scope_role`,`kpi_key`),
  ADD KEY `ix_role_order` (`scope_role`,`display_order`);

--
-- Indexes for table `admin_pending_tasks`
--
ALTER TABLE `admin_pending_tasks`
  ADD PRIMARY KEY (`task_id`),
  ADD KEY `ix_role_status` (`scope_role`,`status`,`is_active`),
  ADD KEY `ix_role_order2` (`scope_role`,`display_order`);

--
-- Indexes for table `admin_system_activity`
--
ALTER TABLE `admin_system_activity`
  ADD PRIMARY KEY (`activity_id`),
  ADD KEY `ix_role_order3` (`scope_role`,`display_order`);

--
-- Indexes for table `admin_system_heartbeat`
--
ALTER TABLE `admin_system_heartbeat`
  ADD PRIMARY KEY (`heartbeat_id`),
  ADD UNIQUE KEY `uq_role` (`scope_role`);

--
-- Indexes for table `admin_tasks`
--
ALTER TABLE `admin_tasks`
  ADD PRIMARY KEY (`task_id`),
  ADD KEY `requestor_id` (`requestor_id`);

--
-- Indexes for table `attendance_corrections`
--
ALTER TABLE `attendance_corrections`
  ADD PRIMARY KEY (`id`),
  ADD KEY `requested_by_user_id` (`requested_by_user_id`);

--
-- Indexes for table `attendance_logs`
--
ALTER TABLE `attendance_logs`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uniq_user_date` (`user_id`,`date`),
  ADD UNIQUE KEY `uq_attendance_user_date` (`user_id`,`date`),
  ADD KEY `idx_user_date` (`user_id`,`date`);

--
-- Indexes for table `audit_log`
--
ALTER TABLE `audit_log`
  ADD PRIMARY KEY (`log_id`);

--
-- Indexes for table `audit_logs`
--
ALTER TABLE `audit_logs`
  ADD PRIMARY KEY (`log_id`);

--
-- Indexes for table `auth_password_resets`
--
ALTER TABLE `auth_password_resets`
  ADD PRIMARY KEY (`id`),
  ADD KEY `user_id` (`user_id`),
  ADD KEY `expires_at` (`expires_at`);

--
-- Indexes for table `auth_remember_tokens`
--
ALTER TABLE `auth_remember_tokens`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `selector` (`selector`),
  ADD KEY `user_id` (`user_id`),
  ADD KEY `expires_at` (`expires_at`);

--
-- Indexes for table `cash_request_lines`
--
ALTER TABLE `cash_request_lines`
  ADD PRIMARY KEY (`line_id`),
  ADD KEY `fk_cash_lines_pr` (`pr_id`);

--
-- Indexes for table `cash_request_master`
--
ALTER TABLE `cash_request_master`
  ADD PRIMARY KEY (`pr_id`);

--
-- Indexes for table `cash_request_payments`
--
ALTER TABLE `cash_request_payments`
  ADD PRIMARY KEY (`pay_id`),
  ADD KEY `fk_cash_pay_pr` (`pr_id`);

--
-- Indexes for table `client_documents`
--
ALTER TABLE `client_documents`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_client_id` (`client_id`);

--
-- Indexes for table `client_master`
--
ALTER TABLE `client_master`
  ADD PRIMARY KEY (`client_id`),
  ADD UNIQUE KEY `uq_client_niu` (`niu`),
  ADD KEY `idx_client_niu` (`niu`),
  ADD KEY `idx_client_type` (`client_type`);

--
-- Indexes for table `collections_reminders`
--
ALTER TABLE `collections_reminders`
  ADD PRIMARY KEY (`reminder_id`),
  ADD KEY `idx_reminder` (`invoice_id`,`status`,`scheduled_for`);

--
-- Indexes for table `contact_enquires`
--
ALTER TABLE `contact_enquires`
  ADD PRIMARY KEY (`enquiry_id`),
  ADD KEY `idx_email` (`email`),
  ADD KEY `idx_enquiry_type` (`enquiry_type`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_submission_datetime` (`submission_datetime`);

--
-- Indexes for table `contact_enquiries`
--
ALTER TABLE `contact_enquiries`
  ADD PRIMARY KEY (`enquiry_id`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_type` (`enquiry_type`),
  ADD KEY `idx_submission_datetime` (`submission_datetime`),
  ADD KEY `idx_email` (`email`);

--
-- Indexes for table `costing_doc_sequences`
--
ALTER TABLE `costing_doc_sequences`
  ADD PRIMARY KEY (`seq_name`);

--
-- Indexes for table `costing_line`
--
ALTER TABLE `costing_line`
  ADD PRIMARY KEY (`costing_line_id`),
  ADD KEY `idx_costing_id` (`costing_id`);

--
-- Indexes for table `costing_master`
--
ALTER TABLE `costing_master`
  ADD PRIMARY KEY (`costing_id`),
  ADD UNIQUE KEY `costing_ref` (`costing_ref`),
  ADD UNIQUE KEY `unique_costing_ref` (`costing_ref`),
  ADD KEY `idx_costing_opsref` (`operations_file_reference`),
  ADD KEY `idx_costing_client` (`client_id`),
  ADD KEY `idx_costing_status` (`status`),
  ADD KEY `idx_costing_date` (`costing_date`);

--
-- Indexes for table `cost_entries`
--
ALTER TABLE `cost_entries`
  ADD PRIMARY KEY (`entry_id`),
  ADD UNIQUE KEY `idx_ledger_item` (`ledger_id`,`item_name`) COMMENT 'One row per cost item per file',
  ADD KEY `idx_item_name` (`item_name`) COMMENT 'Index for aggregating by cost type',
  ADD KEY `idx_ledger_cost` (`ledger_id`,`actual_cost`),
  ADD KEY `idx_ledger_advance` (`ledger_id`,`advance_received`);

--
-- Indexes for table `cost_tracking_ledger`
--
ALTER TABLE `cost_tracking_ledger`
  ADD PRIMARY KEY (`ledger_id`),
  ADD UNIQUE KEY `idx_file_ref` (`operations_file_reference`) COMMENT 'One ledger per file',
  ADD KEY `idx_status` (`manual_status`) COMMENT 'Index for status filtering',
  ADD KEY `idx_updated` (`updated_at`) COMMENT 'Index for recent changes';

--
-- Indexes for table `debt_engagements`
--
ALTER TABLE `debt_engagements`
  ADD PRIMARY KEY (`engagement_id`),
  ADD KEY `ops_ref_idx` (`operations_file_ref`),
  ADD KEY `client_id_idx` (`client_id`);

--
-- Indexes for table `debt_repayments`
--
ALTER TABLE `debt_repayments`
  ADD PRIMARY KEY (`repayment_id`),
  ADD KEY `eng_id_idx` (`engagement_id`);

--
-- Indexes for table `document_line_link`
--
ALTER TABLE `document_line_link`
  ADD PRIMARY KEY (`link_id`),
  ADD KEY `doc_id` (`doc_id`);

--
-- Indexes for table `document_vault`
--
ALTER TABLE `document_vault`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `doc_uid` (`doc_uid`),
  ADD KEY `idx_ops_file` (`operations_file_reference`),
  ADD KEY `idx_ctx` (`context`,`overhead_folder`),
  ADD KEY `idx_linked_req` (`linked_request_ref`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_supplier` (`supplier_id`);

--
-- Indexes for table `document_vault_master`
--
ALTER TABLE `document_vault_master`
  ADD PRIMARY KEY (`doc_id`),
  ADD KEY `idx_doc_uuid` (`doc_uuid`),
  ADD KEY `idx_context_folder` (`file_context`,`folder_ref`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_uploaded_by` (`uploaded_by`);

--
-- Indexes for table `document_vault_versions`
--
ALTER TABLE `document_vault_versions`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_doc_ver` (`doc_id`,`version_no`);

--
-- Indexes for table `doc_sequence`
--
ALTER TABLE `doc_sequence`
  ADD PRIMARY KEY (`seq_name`);

--
-- Indexes for table `doc_sequences`
--
ALTER TABLE `doc_sequences`
  ADD PRIMARY KEY (`module_key`,`year`);

--
-- Indexes for table `employee_master`
--
ALTER TABLE `employee_master`
  ADD PRIMARY KEY (`employee_id`),
  ADD UNIQUE KEY `email` (`email`);

--
-- Indexes for table `finance_kpi_cache`
--
ALTER TABLE `finance_kpi_cache`
  ADD PRIMARY KEY (`id`);

--
-- Indexes for table `financial_dictionary`
--
ALTER TABLE `financial_dictionary`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `code` (`code`);

--
-- Indexes for table `funds_requests`
--
ALTER TABLE `funds_requests`
  ADD PRIMARY KEY (`pr_id`),
  ADD UNIQUE KEY `uq_pr_no` (`pr_no`),
  ADD KEY `idx_fr_file` (`operations_file_reference`,`status`);

--
-- Indexes for table `funds_request_lines`
--
ALTER TABLE `funds_request_lines`
  ADD PRIMARY KEY (`line_id`),
  ADD KEY `idx_fr_lines` (`pr_id`);

--
-- Indexes for table `general_enquiry`
--
ALTER TABLE `general_enquiry`
  ADD PRIMARY KEY (`enquiry_id`),
  ADD KEY `idx_ge_email` (`email`),
  ADD KEY `idx_ge_status` (`status`),
  ADD KEY `idx_ge_submitted` (`submission_datetime`);

--
-- Indexes for table `invoice_lines`
--
ALTER TABLE `invoice_lines`
  ADD PRIMARY KEY (`line_id`),
  ADD KEY `idx_inv_lines` (`invoice_id`);

--
-- Indexes for table `invoice_master`
--
ALTER TABLE `invoice_master`
  ADD PRIMARY KEY (`invoice_id`),
  ADD UNIQUE KEY `uq_invoice_no` (`invoice_no`),
  ADD KEY `idx_inv_file` (`operations_file_reference`,`status`),
  ADD KEY `fk_invoice_approver` (`approved_by_user_id`),
  ADD KEY `idx_invoice_type_status` (`invoice_type`,`status`),
  ADD KEY `idx_approval_status` (`approval_status`),
  ADD KEY `idx_client_invoices` (`client_id`,`issue_date`);

--
-- Indexes for table `invoice_payment_history`
--
ALTER TABLE `invoice_payment_history`
  ADD PRIMARY KEY (`payment_id`),
  ADD KEY `idx_invoice_id` (`invoice_id`),
  ADD KEY `idx_payment_date` (`payment_date`),
  ADD KEY `idx_pop_reference` (`pop_reference`);

--
-- Indexes for table `marginpricing_simulations`
--
ALTER TABLE `marginpricing_simulations`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_mps_ref` (`simulation_ref`),
  ADD KEY `idx_mps_status` (`status`),
  ADD KEY `idx_mps_costing` (`costing_id`),
  ADD KEY `idx_mps_opsref` (`operations_file_reference`),
  ADD KEY `idx_mps_client` (`client_id`),
  ADD KEY `idx_mps_created` (`created_at`);

--
-- Indexes for table `marginpricing_simulation_events`
--
ALTER TABLE `marginpricing_simulation_events`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_mpse_sim` (`marginpricing_simulation_id`),
  ADD KEY `idx_mpse_event` (`event`),
  ADD KEY `idx_mpse_actor` (`actor_user_id`),
  ADD KEY `idx_mpse_created` (`created_at`);

--
-- Indexes for table `marginpricing_simulation_lines`
--
ALTER TABLE `marginpricing_simulation_lines`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_mpsl_sim` (`marginpricing_simulation_id`),
  ADD KEY `idx_mpsl_ref` (`simulation_ref`),
  ADD KEY `idx_mpsl_code` (`item_code`);

--
-- Indexes for table `marketing_campaign`
--
ALTER TABLE `marketing_campaign`
  ADD PRIMARY KEY (`campaign_id`),
  ADD KEY `idx_mc_owner` (`campaign_owner_user_id`),
  ADD KEY `idx_mc_platform` (`platform`),
  ADD KEY `idx_mc_status` (`status`),
  ADD KEY `idx_mc_dates` (`start_date`,`end_date`);

--
-- Indexes for table `marketing_campaigns`
--
ALTER TABLE `marketing_campaigns`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_platform` (`platform`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_start_date` (`start_date`),
  ADD KEY `idx_owner` (`owner_name`),
  ADD KEY `idx_created_by` (`created_by_user_id`);

--
-- Indexes for table `notification_queue`
--
ALTER TABLE `notification_queue`
  ADD PRIMARY KEY (`notification_id`),
  ADD KEY `idx_nq_user` (`user_id`,`status`),
  ADD KEY `idx_nq_entity` (`entity_type`,`entity_id`);

--
-- Indexes for table `ocr_line`
--
ALTER TABLE `ocr_line`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_ocr_line` (`ocr_id`,`costing_line_id`),
  ADD KEY `idx_ocrline_ocr` (`ocr_id`);

--
-- Indexes for table `ocr_master`
--
ALTER TABLE `ocr_master`
  ADD PRIMARY KEY (`ocr_id`),
  ADD KEY `idx_ocr_opsref` (`operations_file_reference`),
  ADD KEY `idx_ocr_costing` (`costing_id`),
  ADD KEY `idx_ocr_status` (`status`),
  ADD KEY `idx_ocr_updated` (`updated_at`);

--
-- Indexes for table `operations_file_master`
--
ALTER TABLE `operations_file_master`
  ADD PRIMARY KEY (`operations_file_reference`),
  ADD UNIQUE KEY `uq_ops_opp` (`opportunity_id`),
  ADD KEY `idx_ops_client` (`client_id`),
  ADD KEY `idx_ops_status` (`operations_status`),
  ADD KEY `idx_ops_type` (`service_type`),
  ADD KEY `idx_ofm_ocr_id` (`ocr_id`);

--
-- Indexes for table `ops_evidence_document`
--
ALTER TABLE `ops_evidence_document`
  ADD PRIMARY KEY (`evidence_id`),
  ADD KEY `idx_ev_file` (`operations_file_reference`),
  ADD KEY `idx_ev_type` (`document_type`);

--
-- Indexes for table `ops_holds`
--
ALTER TABLE `ops_holds`
  ADD PRIMARY KEY (`hold_id`),
  ADD KEY `idx_hold_file` (`operations_file_reference`,`status`);

--
-- Indexes for table `ops_milestone_instance`
--
ALTER TABLE `ops_milestone_instance`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_mi` (`operations_file_reference`,`stage_seq`),
  ADD KEY `idx_mi_status` (`operations_file_reference`,`status`);

--
-- Indexes for table `ops_milestone_template`
--
ALTER TABLE `ops_milestone_template`
  ADD PRIMARY KEY (`template_id`),
  ADD UNIQUE KEY `uq_tpl` (`version_no`,`service_type`,`stage_seq`),
  ADD KEY `idx_tpl_active` (`service_type`,`is_active`);

--
-- Indexes for table `partnership_requests`
--
ALTER TABLE `partnership_requests`
  ADD PRIMARY KEY (`partnership_request_id`),
  ADD KEY `idx_pr_email` (`contact_email`),
  ADD KEY `idx_pr_status` (`status`),
  ADD KEY `idx_pr_submitted` (`submission_datetime`);

--
-- Indexes for table `password_tokens`
--
ALTER TABLE `password_tokens`
  ADD PRIMARY KEY (`id`),
  ADD KEY `user_id` (`user_id`),
  ADD KEY `token_hash` (`token_hash`);

--
-- Indexes for table `payment_receipts`
--
ALTER TABLE `payment_receipts`
  ADD PRIMARY KEY (`receipt_id`),
  ADD UNIQUE KEY `uq_receipt_no` (`receipt_no`),
  ADD KEY `idx_receipt_client` (`client_id`,`status`),
  ADD KEY `idx_receipt_file` (`operations_file_reference`);

--
-- Indexes for table `payment_receipt_allocations`
--
ALTER TABLE `payment_receipt_allocations`
  ADD PRIMARY KEY (`allocation_id`),
  ADD KEY `idx_alloc_receipt` (`receipt_id`);

--
-- Indexes for table `payroll_audit_log`
--
ALTER TABLE `payroll_audit_log`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_run` (`payroll_run_id`),
  ADD KEY `idx_item` (`payroll_item_id`),
  ADD KEY `idx_actor` (`actor_user_id`);

--
-- Indexes for table `payroll_runs`
--
ALTER TABLE `payroll_runs`
  ADD PRIMARY KEY (`payroll_run_id`),
  ADD UNIQUE KEY `uq_period` (`period_ym`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_created` (`created_at`);

--
-- Indexes for table `payroll_run_items`
--
ALTER TABLE `payroll_run_items`
  ADD PRIMARY KEY (`payroll_item_id`),
  ADD UNIQUE KEY `uq_run_emp` (`payroll_run_id`,`employee_id`),
  ADD KEY `idx_run` (`payroll_run_id`);

--
-- Indexes for table `proforma_invoice`
--
ALTER TABLE `proforma_invoice`
  ADD PRIMARY KEY (`invoice_id`),
  ADD UNIQUE KEY `uq_invoice_no` (`invoice_no`),
  ADD KEY `idx_inv_file` (`operations_file_reference`,`status`),
  ADD KEY `fk_invoice_approver` (`approved_by_user_id`),
  ADD KEY `idx_invoice_type_status` (`invoice_type`,`status`),
  ADD KEY `idx_approval_status` (`approval_status`),
  ADD KEY `idx_client_invoices` (`client_id`,`issue_date`);

--
-- Indexes for table `proforma_invoice_lines`
--
ALTER TABLE `proforma_invoice_lines`
  ADD PRIMARY KEY (`line_id`),
  ADD KEY `idx_invoice_id` (`invoice_id`),
  ADD KEY `idx_dict_code` (`dict_code`),
  ADD KEY `idx_source_quote` (`source_quote_line_id`);

--
-- Indexes for table `proforma_payment_history`
--
ALTER TABLE `proforma_payment_history`
  ADD PRIMARY KEY (`payment_id`),
  ADD UNIQUE KEY `unique_invoice_payment_number` (`invoice_id`,`payment_number`),
  ADD KEY `idx_invoice_payment` (`invoice_id`,`payment_number`),
  ADD KEY `idx_payment_date` (`payment_date`);

--
-- Indexes for table `purchase_order_items`
--
ALTER TABLE `purchase_order_items`
  ADD PRIMARY KEY (`id`),
  ADD KEY `fk_po_items_po` (`po_id`);

--
-- Indexes for table `purchase_order_master`
--
ALTER TABLE `purchase_order_master`
  ADD PRIMARY KEY (`po_id`);

--
-- Indexes for table `py_masterope`
--
ALTER TABLE `py_masterope`
  ADD PRIMARY KEY (`his_Empno`,`his_type`);

--
-- Indexes for table `quote_public_ref_counter`
--
ALTER TABLE `quote_public_ref_counter`
  ADD PRIMARY KEY (`ref_date`);

--
-- Indexes for table `quote_requests`
--
ALTER TABLE `quote_requests`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_quote_request_id` (`quote_request_id`),
  ADD UNIQUE KEY `uq_public_quote_ref` (`public_quote_ref`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_category` (`service_category`),
  ADD KEY `idx_submission_datetime` (`submission_datetime`),
  ADD KEY `idx_requester_email` (`requester_email`),
  ADD KEY `idx_estimated_value_xaf` (`estimated_value_xaf`);

--
-- Indexes for table `quote_request_attachments`
--
ALTER TABLE `quote_request_attachments`
  ADD PRIMARY KEY (`id`),
  ADD KEY `quote_request_id` (`quote_request_id`);

--
-- Indexes for table `quote_request_documents`
--
ALTER TABLE `quote_request_documents`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_quote_request_id` (`quote_request_id`);

--
-- Indexes for table `quote_request_history`
--
ALTER TABLE `quote_request_history`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_qrh` (`quote_request_id`);

--
-- Indexes for table `quote_request_upload_staging`
--
ALTER TABLE `quote_request_upload_staging`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `upload_token` (`upload_token`);

--
-- Indexes for table `sales_opportunity`
--
ALTER TABLE `sales_opportunity`
  ADD PRIMARY KEY (`opportunity_id`),
  ADD KEY `idx_so_stage` (`stage`),
  ADD KEY `idx_so_assigned` (`assigned_sales_user_id`),
  ADD KEY `idx_so_campaign` (`campaign_id`),
  ADD KEY `idx_so_source` (`source_channel`,`source_reference_id`);

--
-- Indexes for table `supplier_documents`
--
ALTER TABLE `supplier_documents`
  ADD PRIMARY KEY (`id`),
  ADD KEY `supplier_id` (`supplier_id`);

--
-- Indexes for table `supplier_master`
--
ALTER TABLE `supplier_master`
  ADD PRIMARY KEY (`supplier_id`),
  ADD KEY `idx_supplier_type` (`supplier_type`),
  ADD KEY `idx_supplier_rating` (`rating`);

--
-- Indexes for table `system_alerts`
--
ALTER TABLE `system_alerts`
  ADD PRIMARY KEY (`alert_id`);

--
-- Indexes for table `system_metrics`
--
ALTER TABLE `system_metrics`
  ADD PRIMARY KEY (`id`);

--
-- Indexes for table `system_sequences`
--
ALTER TABLE `system_sequences`
  ADD PRIMARY KEY (`sequence_name`);

--
-- Indexes for table `user_auth`
--
ALTER TABLE `user_auth`
  ADD PRIMARY KEY (`user_id`),
  ADD UNIQUE KEY `username` (`username`),
  ADD KEY `employee_id` (`employee_id`);

--
-- Indexes for table `user_sessions`
--
ALTER TABLE `user_sessions`
  ADD PRIMARY KEY (`session_id`);

--
-- Indexes for table `workflow_events`
--
ALTER TABLE `workflow_events`
  ADD PRIMARY KEY (`event_id`),
  ADD KEY `idx_we_entity` (`entity_type`,`entity_id`),
  ADD KEY `idx_we_actor` (`actor_user_id`),
  ADD KEY `idx_we_type` (`event_type`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `accounting_periods`
--
ALTER TABLE `accounting_periods`
  MODIFY `period_id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `actual_expenditures`
--
ALTER TABLE `actual_expenditures`
  MODIFY `aej_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `actual_expenditure_lines`
--
ALTER TABLE `actual_expenditure_lines`
  MODIFY `line_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `admin_dashboard_kpis`
--
ALTER TABLE `admin_dashboard_kpis`
  MODIFY `kpi_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `admin_pending_tasks`
--
ALTER TABLE `admin_pending_tasks`
  MODIFY `task_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `admin_system_activity`
--
ALTER TABLE `admin_system_activity`
  MODIFY `activity_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `admin_system_heartbeat`
--
ALTER TABLE `admin_system_heartbeat`
  MODIFY `heartbeat_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `admin_tasks`
--
ALTER TABLE `admin_tasks`
  MODIFY `task_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `attendance_corrections`
--
ALTER TABLE `attendance_corrections`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `attendance_logs`
--
ALTER TABLE `attendance_logs`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=24;

--
-- AUTO_INCREMENT for table `audit_log`
--
ALTER TABLE `audit_log`
  MODIFY `log_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `audit_logs`
--
ALTER TABLE `audit_logs`
  MODIFY `log_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `auth_password_resets`
--
ALTER TABLE `auth_password_resets`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `auth_remember_tokens`
--
ALTER TABLE `auth_remember_tokens`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `cash_request_lines`
--
ALTER TABLE `cash_request_lines`
  MODIFY `line_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=12;

--
-- AUTO_INCREMENT for table `cash_request_payments`
--
ALTER TABLE `cash_request_payments`
  MODIFY `pay_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `client_documents`
--
ALTER TABLE `client_documents`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `collections_reminders`
--
ALTER TABLE `collections_reminders`
  MODIFY `reminder_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `cost_entries`
--
ALTER TABLE `cost_entries`
  MODIFY `entry_id` int(11) NOT NULL AUTO_INCREMENT COMMENT 'Primary key for cost entry', AUTO_INCREMENT=25;

--
-- AUTO_INCREMENT for table `cost_tracking_ledger`
--
ALTER TABLE `cost_tracking_ledger`
  MODIFY `ledger_id` int(11) NOT NULL AUTO_INCREMENT COMMENT 'Primary key for tracking ledger', AUTO_INCREMENT=3;

--
-- AUTO_INCREMENT for table `debt_repayments`
--
ALTER TABLE `debt_repayments`
  MODIFY `repayment_id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `document_line_link`
--
ALTER TABLE `document_line_link`
  MODIFY `link_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `document_vault`
--
ALTER TABLE `document_vault`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `document_vault_master`
--
ALTER TABLE `document_vault_master`
  MODIFY `doc_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=5;

--
-- AUTO_INCREMENT for table `document_vault_versions`
--
ALTER TABLE `document_vault_versions`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `finance_kpi_cache`
--
ALTER TABLE `finance_kpi_cache`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `financial_dictionary`
--
ALTER TABLE `financial_dictionary`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=10;

--
-- AUTO_INCREMENT for table `funds_requests`
--
ALTER TABLE `funds_requests`
  MODIFY `pr_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `funds_request_lines`
--
ALTER TABLE `funds_request_lines`
  MODIFY `line_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `invoice_lines`
--
ALTER TABLE `invoice_lines`
  MODIFY `line_id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `invoice_master`
--
ALTER TABLE `invoice_master`
  MODIFY `invoice_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `invoice_payment_history`
--
ALTER TABLE `invoice_payment_history`
  MODIFY `payment_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `marginpricing_simulations`
--
ALTER TABLE `marginpricing_simulations`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=58;

--
-- AUTO_INCREMENT for table `marginpricing_simulation_events`
--
ALTER TABLE `marginpricing_simulation_events`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=55;

--
-- AUTO_INCREMENT for table `marginpricing_simulation_lines`
--
ALTER TABLE `marginpricing_simulation_lines`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `notification_queue`
--
ALTER TABLE `notification_queue`
  MODIFY `notification_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `ocr_line`
--
ALTER TABLE `ocr_line`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `ops_holds`
--
ALTER TABLE `ops_holds`
  MODIFY `hold_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `ops_milestone_instance`
--
ALTER TABLE `ops_milestone_instance`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `ops_milestone_template`
--
ALTER TABLE `ops_milestone_template`
  MODIFY `template_id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `password_tokens`
--
ALTER TABLE `password_tokens`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=25;

--
-- AUTO_INCREMENT for table `payment_receipts`
--
ALTER TABLE `payment_receipts`
  MODIFY `receipt_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `payment_receipt_allocations`
--
ALTER TABLE `payment_receipt_allocations`
  MODIFY `allocation_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `payroll_audit_log`
--
ALTER TABLE `payroll_audit_log`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=15;

--
-- AUTO_INCREMENT for table `proforma_invoice`
--
ALTER TABLE `proforma_invoice`
  MODIFY `invoice_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `proforma_invoice_lines`
--
ALTER TABLE `proforma_invoice_lines`
  MODIFY `line_id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `proforma_payment_history`
--
ALTER TABLE `proforma_payment_history`
  MODIFY `payment_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `purchase_order_items`
--
ALTER TABLE `purchase_order_items`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `quote_requests`
--
ALTER TABLE `quote_requests`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=50;

--
-- AUTO_INCREMENT for table `quote_request_attachments`
--
ALTER TABLE `quote_request_attachments`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `quote_request_documents`
--
ALTER TABLE `quote_request_documents`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=9;

--
-- AUTO_INCREMENT for table `quote_request_history`
--
ALTER TABLE `quote_request_history`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=29;

--
-- AUTO_INCREMENT for table `quote_request_upload_staging`
--
ALTER TABLE `quote_request_upload_staging`
  MODIFY `id` bigint(20) UNSIGNED NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `supplier_documents`
--
ALTER TABLE `supplier_documents`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `system_alerts`
--
ALTER TABLE `system_alerts`
  MODIFY `alert_id` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `system_metrics`
--
ALTER TABLE `system_metrics`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `user_auth`
--
ALTER TABLE `user_auth`
  MODIFY `user_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=50;

--
-- AUTO_INCREMENT for table `workflow_events`
--
ALTER TABLE `workflow_events`
  MODIFY `event_id` bigint(20) NOT NULL AUTO_INCREMENT;

--
-- Constraints for dumped tables
--

--
-- Constraints for table `actual_expenditures`
--
ALTER TABLE `actual_expenditures`
  ADD CONSTRAINT `fk_aej_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `actual_expenditure_lines`
--
ALTER TABLE `actual_expenditure_lines`
  ADD CONSTRAINT `fk_aej_line` FOREIGN KEY (`aej_id`) REFERENCES `actual_expenditures` (`aej_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `admin_tasks`
--
ALTER TABLE `admin_tasks`
  ADD CONSTRAINT `admin_tasks_ibfk_1` FOREIGN KEY (`requestor_id`) REFERENCES `user_auth` (`user_id`);

--
-- Constraints for table `attendance_corrections`
--
ALTER TABLE `attendance_corrections`
  ADD CONSTRAINT `attendance_corrections_ibfk_1` FOREIGN KEY (`requested_by_user_id`) REFERENCES `user_auth` (`user_id`) ON DELETE CASCADE;

--
-- Constraints for table `attendance_logs`
--
ALTER TABLE `attendance_logs`
  ADD CONSTRAINT `attendance_logs_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `user_auth` (`user_id`) ON DELETE CASCADE;

--
-- Constraints for table `auth_password_resets`
--
ALTER TABLE `auth_password_resets`
  ADD CONSTRAINT `auth_password_resets_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `user_auth` (`user_id`) ON DELETE CASCADE;

--
-- Constraints for table `auth_remember_tokens`
--
ALTER TABLE `auth_remember_tokens`
  ADD CONSTRAINT `auth_remember_tokens_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `user_auth` (`user_id`) ON DELETE CASCADE;

--
-- Constraints for table `cash_request_lines`
--
ALTER TABLE `cash_request_lines`
  ADD CONSTRAINT `fk_cash_lines_pr` FOREIGN KEY (`pr_id`) REFERENCES `cash_request_master` (`pr_id`) ON DELETE CASCADE;

--
-- Constraints for table `cash_request_payments`
--
ALTER TABLE `cash_request_payments`
  ADD CONSTRAINT `fk_cash_pay_pr` FOREIGN KEY (`pr_id`) REFERENCES `cash_request_master` (`pr_id`) ON DELETE CASCADE;

--
-- Constraints for table `collections_reminders`
--
ALTER TABLE `collections_reminders`
  ADD CONSTRAINT `fk_rem_invoice` FOREIGN KEY (`invoice_id`) REFERENCES `invoice_master` (`invoice_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `costing_line`
--
ALTER TABLE `costing_line`
  ADD CONSTRAINT `fk_costing_lines_costing` FOREIGN KEY (`costing_id`) REFERENCES `costing_master` (`costing_id`) ON DELETE CASCADE;

--
-- Constraints for table `costing_master`
--
ALTER TABLE `costing_master`
  ADD CONSTRAINT `fk_costing_client` FOREIGN KEY (`client_id`) REFERENCES `client_master` (`client_id`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_costing_opsref` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `cost_entries`
--
ALTER TABLE `cost_entries`
  ADD CONSTRAINT `fk_cost_ledger` FOREIGN KEY (`ledger_id`) REFERENCES `cost_tracking_ledger` (`ledger_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `cost_tracking_ledger`
--
ALTER TABLE `cost_tracking_ledger`
  ADD CONSTRAINT `fk_operations_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `document_line_link`
--
ALTER TABLE `document_line_link`
  ADD CONSTRAINT `document_line_link_ibfk_1` FOREIGN KEY (`doc_id`) REFERENCES `document_vault_master` (`doc_id`) ON DELETE CASCADE;

--
-- Constraints for table `document_vault_versions`
--
ALTER TABLE `document_vault_versions`
  ADD CONSTRAINT `fk_docver_doc` FOREIGN KEY (`doc_id`) REFERENCES `document_vault` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `funds_requests`
--
ALTER TABLE `funds_requests`
  ADD CONSTRAINT `fk_fr_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `funds_request_lines`
--
ALTER TABLE `funds_request_lines`
  ADD CONSTRAINT `fk_fr_line` FOREIGN KEY (`pr_id`) REFERENCES `funds_requests` (`pr_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `invoice_master`
--
ALTER TABLE `invoice_master`
  ADD CONSTRAINT `fk_invoice_approver` FOREIGN KEY (`approved_by_user_id`) REFERENCES `user_auth` (`user_id`);

--
-- Constraints for table `invoice_payment_history`
--
ALTER TABLE `invoice_payment_history`
  ADD CONSTRAINT `invoice_payment_history_ibfk_1` FOREIGN KEY (`invoice_id`) REFERENCES `invoice_master` (`invoice_id`) ON DELETE CASCADE;

--
-- Constraints for table `ops_evidence_document`
--
ALTER TABLE `ops_evidence_document`
  ADD CONSTRAINT `fk_ev_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `ops_holds`
--
ALTER TABLE `ops_holds`
  ADD CONSTRAINT `fk_hold_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `ops_milestone_instance`
--
ALTER TABLE `ops_milestone_instance`
  ADD CONSTRAINT `fk_mi_file` FOREIGN KEY (`operations_file_reference`) REFERENCES `operations_file_master` (`operations_file_reference`) ON UPDATE CASCADE;

--
-- Constraints for table `payment_receipt_allocations`
--
ALTER TABLE `payment_receipt_allocations`
  ADD CONSTRAINT `fk_alloc_receipt` FOREIGN KEY (`receipt_id`) REFERENCES `payment_receipts` (`receipt_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `payroll_run_items`
--
ALTER TABLE `payroll_run_items`
  ADD CONSTRAINT `fk_pri_run` FOREIGN KEY (`payroll_run_id`) REFERENCES `payroll_runs` (`payroll_run_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `proforma_invoice_lines`
--
ALTER TABLE `proforma_invoice_lines`
  ADD CONSTRAINT `fk_proforma_lines_invoice` FOREIGN KEY (`invoice_id`) REFERENCES `proforma_invoice` (`invoice_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `proforma_payment_history`
--
ALTER TABLE `proforma_payment_history`
  ADD CONSTRAINT `proforma_payment_history_ibfk_1` FOREIGN KEY (`invoice_id`) REFERENCES `proforma_invoice` (`invoice_id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `purchase_order_items`
--
ALTER TABLE `purchase_order_items`
  ADD CONSTRAINT `fk_po_items_po` FOREIGN KEY (`po_id`) REFERENCES `purchase_order_master` (`po_id`) ON DELETE CASCADE;

--
-- Constraints for table `quote_request_attachments`
--
ALTER TABLE `quote_request_attachments`
  ADD CONSTRAINT `fk_qra_qrid` FOREIGN KEY (`quote_request_id`) REFERENCES `quote_requests` (`quote_request_id`) ON DELETE CASCADE;

--
-- Constraints for table `quote_request_documents`
--
ALTER TABLE `quote_request_documents`
  ADD CONSTRAINT `fk_qrd_quote_requests` FOREIGN KEY (`quote_request_id`) REFERENCES `quote_requests` (`quote_request_id`) ON DELETE CASCADE;

--
-- Constraints for table `quote_request_history`
--
ALTER TABLE `quote_request_history`
  ADD CONSTRAINT `fk_qr_hist` FOREIGN KEY (`quote_request_id`) REFERENCES `quote_requests` (`quote_request_id`) ON DELETE CASCADE;

--
-- Constraints for table `supplier_documents`
--
ALTER TABLE `supplier_documents`
  ADD CONSTRAINT `supplier_documents_ibfk_1` FOREIGN KEY (`supplier_id`) REFERENCES `supplier_master` (`supplier_id`) ON DELETE CASCADE;

--
-- Constraints for table `user_auth`
--
ALTER TABLE `user_auth`
  ADD CONSTRAINT `user_auth_ibfk_1` FOREIGN KEY (`employee_id`) REFERENCES `employee_master` (`employee_id`) ON DELETE CASCADE;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
