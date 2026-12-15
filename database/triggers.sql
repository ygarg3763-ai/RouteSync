-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Triggers — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Prerequisite: schema.sql must be executed first.
--
-- This file creates 4 business-rule triggers across 3 tables:
--
-- TRIGGER 1, 3 & 5 (combined): Trip validation
--   - trg_trip_before_insert — validates driver role, route status, and organization consistency
--   - trg_trip_before_update — same checks on update
--
-- TRIGGER 2: Field Report validation
--   - trg_field_report_before_insert — validates field_officer role
--   - trg_field_report_before_update — same check on update
--
-- TRIGGER 4: Auto-generate alerts
--   - trg_incident_after_insert — creates alerts for affected trips
--
-- Tables referenced (read-only, no schema changes):
--   `User`        — role, status, organization_id columns
--   Vehicle       — organization_id column
--   Route         — status column
--   Trip          — vehicle_id, driver_id, route_id, status columns
--   Field_Report  — user_id column
--   Incident      — route_id, type, severity columns
--   Alert         — insert target
--
-- NOTE: `User` is backtick-quoted throughout because "User" is
--       a reserved word in MySQL.
-- ============================================================

USE routesync_db;

-- ============================================================
-- Drop existing triggers if they exist (safe re-run)
-- ============================================================
DROP TRIGGER IF EXISTS trg_trip_before_insert;
DROP TRIGGER IF EXISTS trg_trip_before_update;
DROP TRIGGER IF EXISTS trg_field_report_before_insert;
DROP TRIGGER IF EXISTS trg_field_report_before_update;
DROP TRIGGER IF EXISTS trg_incident_after_insert;

-- ============================================================
-- TRIGGER 1, 3 & 5 (COMBINED): BEFORE INSERT on Trip
-- ============================================================
-- Business Rules:
--   Rule 1: Only an active User with role = 'driver' can be
--           assigned as driver_id on a Trip.
--   Rule 3: A Trip cannot be created on a Route whose
--           status = 'blocked'.
--   Rule 5: Cross-organization assignment validation:
--           The assigned driver and vehicle must belong to the same
--           organization (organizations must use their own vehicles
--           and drivers).
--
-- These rules are combined into one BEFORE INSERT trigger
-- to keep the implementation clean and avoid any compatibility
-- issues with multiple triggers on the same table/event.
-- ============================================================
DELIMITER $$

CREATE TRIGGER trg_trip_before_insert
BEFORE INSERT ON Trip
FOR EACH ROW
BEGIN
    DECLARE v_driver_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_driver_status ENUM('active', 'inactive');
    DECLARE v_driver_org    INT;
    DECLARE v_vehicle_org   INT;
    DECLARE v_route_status  ENUM('accessible', 'partially_accessible', 'high_risk', 'blocked');

    -- -------------------------------------------------------
    -- Rule 1: Validate Driver Assignment
    -- The assigned driver_id must refer to a User who:
    --   (a) has role = 'driver'
    --   (b) has status = 'active'
    -- -------------------------------------------------------
    SELECT role, status, organization_id
    INTO v_driver_role, v_driver_status, v_driver_org
    FROM `User`
    WHERE user_id = NEW.driver_id;

    IF v_driver_role != 'driver' OR v_driver_status != 'active' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Assigned user must be an active user with driver role';
    END IF;

    -- -------------------------------------------------------
    -- Rule 3: Prevent Trip Creation on Blocked Route
    -- The assigned route_id must not refer to a Route whose
    -- status = 'blocked'.
    -- -------------------------------------------------------
    SELECT status
    INTO v_route_status
    FROM Route
    WHERE route_id = NEW.route_id;

    IF v_route_status = 'blocked' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cannot create a trip on a blocked route';
    END IF;

    -- -------------------------------------------------------
    -- Rule 5: Cross-Organization Assignment Validation
    -- Driver and Vehicle must belong to the same Organization.
    -- -------------------------------------------------------
    SELECT organization_id
    INTO v_vehicle_org
    FROM Vehicle
    WHERE vehicle_id = NEW.vehicle_id;

    IF v_driver_org != v_vehicle_org THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Assigned driver and vehicle must belong to the same organization';
    END IF;
END$$

DELIMITER ;

-- ============================================================
-- TRIGGER 1, 3 & 5 (COMBINED): BEFORE UPDATE on Trip
-- ============================================================
-- Same validations as the INSERT trigger, applied on UPDATE
-- so that driver_id, vehicle_id, and route_id cannot be changed
-- to invalid values after the Trip is created.
-- ============================================================
DELIMITER $$

CREATE TRIGGER trg_trip_before_update
BEFORE UPDATE ON Trip
FOR EACH ROW
BEGIN
    DECLARE v_driver_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_driver_status ENUM('active', 'inactive');
    DECLARE v_driver_org    INT;
    DECLARE v_vehicle_org   INT;
    DECLARE v_route_status  ENUM('accessible', 'partially_accessible', 'high_risk', 'blocked');

    -- -------------------------------------------------------
    -- Rule 1: Validate Driver Assignment (on update)
    -- Only re-validate if driver_id is being changed.
    -- -------------------------------------------------------
    IF NEW.driver_id != OLD.driver_id THEN
        SELECT role, status
        INTO v_driver_role, v_driver_status
        FROM `User`
        WHERE user_id = NEW.driver_id;

        IF v_driver_role != 'driver' OR v_driver_status != 'active' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Assigned user must be an active user with driver role';
        END IF;
    END IF;

    -- -------------------------------------------------------
    -- Rule 3: Prevent Blocked Route Assignment (on update)
    -- Only re-validate if route_id is being changed.
    -- -------------------------------------------------------
    IF NEW.route_id != OLD.route_id THEN
        SELECT status
        INTO v_route_status
        FROM Route
        WHERE route_id = NEW.route_id;

        IF v_route_status = 'blocked' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot create a trip on a blocked route';
        END IF;
    END IF;

    -- -------------------------------------------------------
    -- Rule 5: Cross-Organization Assignment Validation (on update)
    -- Re-validate if either driver_id or vehicle_id changes.
    -- -------------------------------------------------------
    IF NEW.driver_id != OLD.driver_id OR NEW.vehicle_id != OLD.vehicle_id THEN
        SELECT organization_id
        INTO v_driver_org
        FROM `User`
        WHERE user_id = NEW.driver_id;

        SELECT organization_id
        INTO v_vehicle_org
        FROM Vehicle
        WHERE vehicle_id = NEW.vehicle_id;

        IF v_driver_org != v_vehicle_org THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Assigned driver and vehicle must belong to the same organization';
        END IF;
    END IF;
END$$

DELIMITER ;

-- ============================================================
-- TRIGGER 2: BEFORE INSERT on Field_Report
-- ============================================================
-- Business Rule:
--   Only an active User with role = 'field_officer' can submit
--   a Field Report. Any other role or inactive status is rejected.
-- ============================================================
DELIMITER $$

CREATE TRIGGER trg_field_report_before_insert
BEFORE INSERT ON Field_Report
FOR EACH ROW
BEGIN
    DECLARE v_user_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_user_status ENUM('active', 'inactive');

    SELECT role, status
    INTO v_user_role, v_user_status
    FROM `User`
    WHERE user_id = NEW.user_id;

    IF v_user_role != 'field_officer' OR v_user_status != 'active' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Only an active field officer can submit a field report';
    END IF;
END$$

DELIMITER ;

-- ============================================================
-- TRIGGER 2: BEFORE UPDATE on Field_Report
-- ============================================================
-- Same validation on UPDATE so that user_id cannot be changed
-- to a non-field-officer after the report is created.
-- ============================================================
DELIMITER $$

CREATE TRIGGER trg_field_report_before_update
BEFORE UPDATE ON Field_Report
FOR EACH ROW
BEGIN
    DECLARE v_user_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_user_status ENUM('active', 'inactive');

    -- Only re-validate if user_id is being changed
    IF NEW.user_id != OLD.user_id THEN
        SELECT role, status
        INTO v_user_role, v_user_status
        FROM `User`
        WHERE user_id = NEW.user_id;

        IF v_user_role != 'field_officer' OR v_user_status != 'active' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only an active field officer can submit a field report';
        END IF;
    END IF;
END$$

DELIMITER ;

-- ============================================================
-- TRIGGER 4: AFTER INSERT on Incident
-- ============================================================
-- Business Rule:
--   When a new Incident is created, automatically generate
--   Alerts for every Trip that:
--     (a) uses the same route_id as the Incident
--     (b) has status = 'planned', 'in_progress', or 'delayed'
--
-- Alert details:
--   - type        = 'route_disruption'
--   - severity    = same as the Incident severity
--   - status      = 'active'
--   - message     = descriptive text including incident type
--
-- Notes:
--   - Completed and cancelled trips are NOT alerted.
--   - Planned trips are included because an upcoming dispatch may be
--     affected by the newly reported disruption.
--   - The UNIQUE(incident_id, trip_id) constraint on Alert
--     prevents duplicates. INSERT IGNORE is used as a safeguard.
--   - Route status is NOT modified here; route accessibility
--     is managed explicitly by the application layer as per
--     the submitted case study.
--   - Trip status is NOT modified here.
-- ============================================================
DROP TRIGGER IF EXISTS trg_incident_after_insert;

DELIMITER $$

CREATE TRIGGER trg_incident_after_insert
AFTER INSERT ON Incident
FOR EACH ROW
BEGIN
    INSERT IGNORE INTO Alert (incident_id, trip_id, type, severity, status, message)
    SELECT
        NEW.incident_id,
        t.trip_id,
        'route_disruption',
        NEW.severity,
        'active',
        CONCAT(
            'Alert: A ', NEW.type, ' incident has been reported on your route. ',
            'Trip #', t.trip_id, ' may be affected. ',
            'Severity: ', NEW.severity, '.'
        )
    FROM Trip t
    WHERE t.route_id = NEW.route_id
      AND t.status IN ('planned', 'in_progress', 'delayed');
END$$

DELIMITER ;

-- ============================================================
-- TRIGGER CREATION COMPLETE
-- ============================================================
-- Triggers created:
--   1. trg_trip_before_insert         (Trip — driver + route + organization validation)
--   2. trg_trip_before_update         (Trip — driver + route + organization validation)
--   3. trg_field_report_before_insert (Field_Report — field_officer validation)
--   4. trg_field_report_before_update (Field_Report — field_officer validation)
--   5. trg_incident_after_insert      (Incident — auto-generate alerts)
--
-- 5 Business Rules enforced:
--   Rule 1: Only active drivers can be assigned to trips
--   Rule 2: Only active field officers can submit reports
--   Rule 3: Blocked routes cannot be assigned to trips
--   Rule 4: Alerts auto-generated for affected planned and active trips on incident
--   Rule 5: Cross-organization validation — driver and vehicle must belong to the same organization
-- ============================================================


-- ============================================================
-- TESTING SECTION
-- ============================================================
-- Run these tests AFTER executing schema.sql, triggers.sql,
-- and inserting the required seed data.
--
-- Prerequisites for testing (insert manually or via seed.sql):
--   - At least 1 Organization
--   - Users with different roles (driver, field_officer, admin)
--   - At least 1 Vehicle
--   - At least 2 Locations
--   - Routes with different statuses (accessible, blocked)
--   - At least 1 Trip with status 'in_progress' on an accessible route
-- ============================================================

-- ----------------------------------------------------------
-- TEST 1: Valid Driver Assignment (should SUCCEED)
-- ----------------------------------------------------------
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (1, <driver_user_id>, <accessible_route_id>, '2026-09-01 08:00:00', '2026-09-01 18:00:00', 'planned');
-- Expected: Row inserted successfully.

-- ----------------------------------------------------------
-- TEST 2: Invalid Non-Driver Assignment (should FAIL)
-- ----------------------------------------------------------
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (1, <admin_user_id>, <accessible_route_id>, '2026-09-01 08:00:00', '2026-09-01 18:00:00', 'planned');
-- Expected: ERROR 1644 (45000): Assigned user must be an active user with driver role

-- ----------------------------------------------------------
-- TEST 3: Valid Field Officer Report (should SUCCEED)
-- ----------------------------------------------------------
-- INSERT INTO Field_Report (incident_id, user_id, description, status)
-- VALUES (<existing_incident_id>, <field_officer_user_id>, 'Road partially flooded near checkpoint.', 'pending');
-- Expected: Row inserted successfully.

-- ----------------------------------------------------------
-- TEST 4: Invalid Non-Field-Officer Report (should FAIL)
-- ----------------------------------------------------------
-- INSERT INTO Field_Report (incident_id, user_id, description, status)
-- VALUES (<existing_incident_id>, <driver_user_id>, 'Road blocked ahead.', 'pending');
-- Expected: ERROR 1644 (45000): Only an active field officer can submit a field report

-- ----------------------------------------------------------
-- TEST 5: Trip on Blocked Route (should FAIL)
-- ----------------------------------------------------------
-- UPDATE Route SET status = 'blocked' WHERE route_id = <some_route_id>;
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (1, <driver_user_id>, <blocked_route_id>, '2026-09-02 08:00:00', '2026-09-02 18:00:00', 'planned');
-- Expected: ERROR 1644 (45000): Cannot create a trip on a blocked route

-- ----------------------------------------------------------
-- TEST 6: Auto-Generate Alerts on Incident (should create alerts)
-- ----------------------------------------------------------
-- Prerequisite: A Trip with status = 'in_progress' exists on route_id = X.
--
-- INSERT INTO Incident (location_id, route_id, type, severity, description, status)
-- VALUES (<location_on_route_X>, <route_X>, 'landslide', 'severe', 'Major landslide blocking road.', 'reported');
--
-- Verify alerts were generated:
-- SELECT * FROM Alert WHERE incident_id = LAST_INSERT_ID();
-- Expected: One Alert row per planned, in_progress, or delayed Trip on that route.
-- Alert fields: type = 'route_disruption', severity = 'severe', status = 'active'

-- ----------------------------------------------------------
-- TEST 7: Completed and Cancelled Trips Do Not Receive Alerts
-- ----------------------------------------------------------
-- Prerequisite: Completed, cancelled, and planned trips exist on route_id = Y.
--
-- INSERT INTO Incident (location_id, route_id, type, severity, description, status)
-- VALUES (<location_on_route_Y>, <route_Y>, 'flood', 'critical', 'Flash flood on route.', 'reported');
--
-- Verify planned trips are alerted while completed and cancelled trips are not:
-- SELECT * FROM Alert WHERE incident_id = LAST_INSERT_ID();
-- Expected: Planned, in_progress, and delayed trips may receive alerts;
--           completed and cancelled trips do not.

-- ----------------------------------------------------------
-- TEST 8: Duplicate Alert Prevention (UNIQUE constraint)
-- ----------------------------------------------------------
-- If you manually try to insert a duplicate alert:
-- INSERT INTO Alert (incident_id, trip_id, type, severity, status, message)
-- VALUES (<existing_incident_id>, <existing_trip_id>, 'route_disruption', 'severe', 'active', 'Duplicate test');
-- Expected: ERROR 1062 — Duplicate entry for key 'incident_id'

-- ----------------------------------------------------------
-- TEST 9: Cross-Organization Assignment (should FAIL)
-- ----------------------------------------------------------
-- Attempting to assign Vehicle from Org 2 to Driver from Org 4:
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (4, 14, 1, '2026-09-10 08:00:00', '2026-09-10 18:00:00', 'planned');
-- Expected: ERROR 1644 (45000): Assigned driver and vehicle must belong to the same organization

-- ----------------------------------------------------------
-- TEST 10: Valid Same-Organization Assignment (should SUCCEED)
-- ----------------------------------------------------------
-- Assigning Vehicle from Org 2 to Driver from Org 2:
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (4, 8, 1, '2026-09-10 08:00:00', '2026-09-10 18:00:00', 'planned');
-- Expected: Row inserted successfully.
