-- FSD-021: Create the MySQL Database and Schema
-- Compatible with MySQL 8.0+
-- Run this script to create the initial Ayantrix portal database.

CREATE DATABASE IF NOT EXISTS ayantrix_portal
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE ayantrix_portal;

-- Roles available in the portal.
CREATE TABLE IF NOT EXISTS roles (
    role_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    role_name VARCHAR(50) NOT NULL,
    description VARCHAR(255) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (role_id),
    CONSTRAINT uq_roles_role_name UNIQUE (role_name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- User accounts.
CREATE TABLE IF NOT EXISTS users (
    user_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    full_name VARCHAR(150) NOT NULL,
    email VARCHAR(254) NOT NULL,
    phone VARCHAR(20) NULL,
    password_hash VARCHAR(255) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id),
    CONSTRAINT uq_users_email UNIQUE (email),
    CONSTRAINT uq_users_phone UNIQUE (phone),
    INDEX idx_users_full_name (full_name),
    INDEX idx_users_is_active (is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Many-to-many relationship: a user may have multiple roles.
CREATE TABLE IF NOT EXISTS user_roles (
    user_id BIGINT UNSIGNED NOT NULL,
    role_id BIGINT UNSIGNED NOT NULL,
    assigned_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, role_id),
    CONSTRAINT fk_user_roles_user
        FOREIGN KEY (user_id) REFERENCES users (user_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_user_roles_role
        FOREIGN KEY (role_id) REFERENCES roles (role_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_user_roles_role_id (role_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Services that can be booked.
CREATE TABLE IF NOT EXISTS services (
    service_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    service_name VARCHAR(150) NOT NULL,
    description TEXT NULL,
    price DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    duration_minutes SMALLINT UNSIGNED NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (service_id),
    CONSTRAINT uq_services_service_name UNIQUE (service_name),
    CONSTRAINT chk_services_price CHECK (price >= 0),
    CONSTRAINT chk_services_duration CHECK (
        duration_minutes IS NULL OR duration_minutes > 0
    ),
    INDEX idx_services_is_active (is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Current booking record and current status.
CREATE TABLE IF NOT EXISTS bookings (
    booking_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_reference VARCHAR(40) NOT NULL,
    user_id BIGINT UNSIGNED NOT NULL,
    service_id BIGINT UNSIGNED NOT NULL,
    status_id BIGINT UNSIGNED NOT NULL,
    scheduled_at DATETIME NOT NULL,
    total_amount DECIMAL(10,2) NOT NULL,
    customer_notes TEXT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (booking_id),
    CONSTRAINT uq_bookings_reference UNIQUE (booking_reference),
    CONSTRAINT chk_bookings_total_amount CHECK (total_amount >= 0),
    CONSTRAINT fk_bookings_user
        FOREIGN KEY (user_id) REFERENCES users (user_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bookings_service
        FOREIGN KEY (service_id) REFERENCES services (service_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_bookings_status_id (status_id),
    INDEX idx_bookings_user_scheduled (user_id, scheduled_at),
    INDEX idx_bookings_service_scheduled (service_id, scheduled_at),
    INDEX idx_bookings_scheduled_at (scheduled_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Lookup table for booking statuses.
CREATE TABLE IF NOT EXISTS booking_statuses (
    status_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    status_name VARCHAR(40) NOT NULL,
    description VARCHAR(255) NULL,
    PRIMARY KEY (status_id),
    CONSTRAINT uq_booking_statuses_name UNIQUE (status_name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Add the booking status foreign key after both tables exist.
-- This block makes the script safe to run again.
SET @fk_exists = (
    SELECT COUNT(*)
    FROM information_schema.TABLE_CONSTRAINTS
    WHERE CONSTRAINT_SCHEMA = DATABASE()
      AND TABLE_NAME = 'bookings'
      AND CONSTRAINT_NAME = 'fk_bookings_status'
      AND CONSTRAINT_TYPE = 'FOREIGN KEY'
);

SET @ddl = IF(
    @fk_exists = 0,
    'ALTER TABLE bookings ADD CONSTRAINT fk_bookings_status
       FOREIGN KEY (status_id) REFERENCES booking_statuses (status_id)
       ON UPDATE CASCADE ON DELETE RESTRICT',
    'SELECT 1'
);
PREPARE stmt FROM @ddl;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- Audit trail of booking status transitions.
CREATE TABLE IF NOT EXISTS booking_status_history (
    history_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_id BIGINT UNSIGNED NOT NULL,
    old_status_id BIGINT UNSIGNED NULL,
    new_status_id BIGINT UNSIGNED NOT NULL,
    changed_by BIGINT UNSIGNED NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    change_notes VARCHAR(500) NULL,
    PRIMARY KEY (history_id),
    CONSTRAINT fk_status_history_booking
        FOREIGN KEY (booking_id) REFERENCES bookings (booking_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_status_history_old_status
        FOREIGN KEY (old_status_id) REFERENCES booking_statuses (status_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_status_history_new_status
        FOREIGN KEY (new_status_id) REFERENCES booking_statuses (status_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_status_history_changed_by
        FOREIGN KEY (changed_by) REFERENCES users (user_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    INDEX idx_status_history_booking_changed (booking_id, changed_at),
    INDEX idx_status_history_new_status (new_status_id),
    INDEX idx_status_history_changed_by (changed_by)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Initial lookup data. INSERT IGNORE keeps repeated runs safe.
INSERT IGNORE INTO roles (role_name, description) VALUES
    ('Admin', 'Administrator with portal management permissions'),
    ('Student', 'Student account'),
    ('Staff', 'Staff account');

INSERT IGNORE INTO booking_statuses (status_name, description) VALUES
    ('Pending', 'Booking is awaiting confirmation'),
    ('Confirmed', 'Booking has been confirmed'),
    ('In Progress', 'Service is currently in progress'),
    ('Completed', 'Booking has been completed'),
    ('Cancelled', 'Booking has been cancelled'),
    ('Rejected', 'Booking request has been rejected');

-- Verification queries: run these after schema creation.
SHOW TABLES;

SELECT
    TABLE_NAME,
    ENGINE,
    TABLE_COLLATION
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE()
ORDER BY TABLE_NAME;

SELECT
    TABLE_NAME,
    CONSTRAINT_NAME,
    CONSTRAINT_TYPE
FROM information_schema.TABLE_CONSTRAINTS
WHERE CONSTRAINT_SCHEMA = DATABASE()
ORDER BY TABLE_NAME, CONSTRAINT_TYPE, CONSTRAINT_NAME;
