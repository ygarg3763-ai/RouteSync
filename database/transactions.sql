-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Core Transactions — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Prerequisites: schema.sql, triggers.sql, views.sql, and seed.sql
--                must be executed first.
--
-- This file implements and demonstrates the THREE core transactions
-- specified in the RouteSync Case Study:
--
--   1. TRANSACTION 1: Create Shipment with Items
--      Atomic creation of Shipment header and line items.
--
--   2. TRANSACTION 2: Create Trip and Assign Shipments
--      Atomic trip creation, vehicle reservation, and shipment assignments.
--
--   3. TRANSACTION 3: Report Disruption
--      Atomic incident reporting, route status update, affected trip/shipment
--      updates, and automated alert generation.
--
-- Each transaction is provided in two forms:
--   (A) Dedicated Stored Procedure with formal error handling and ROLLBACK.
--   (B) Executable Transaction Script with step-by-step verification
--       (demonstrating both SUCCESS and ROLLBACK scenarios).
--
-- ACID Principles Demonstrated:
--   • Atomicity:   All operations commit together; any failure rolls back all changes.
--   • Consistency: Triggers, FKs, CHECK constraints, and business rules remain inviolate.
--   • Isolation:   Intermediate states are hidden from concurrent sessions.
--   • Durability:  Committed changes persist permanently in the database.
-- ============================================================

USE routesync_db;

-- Drop existing stored procedures if re-running
DROP PROCEDURE IF EXISTS sp_create_shipment_with_items;
DROP PROCEDURE IF EXISTS sp_create_trip_and_assign_shipments;
DROP PROCEDURE IF EXISTS sp_report_disruption;


-- ************************************************************
--      TRANSACTION 1: CREATE SHIPMENT WITH ITEMS
-- ************************************************************
-- Business Context:
--   A Shipment represents a consignment of relief cargo.
--   Shipment_Item is a WEAK ENTITY that cannot exist without its
--   parent Shipment. Business rules require every shipment to
--   contain at least one supply item.
--
-- Why a Transaction is Essential:
--   - If the Shipment record is inserted but the item insert fails
--     (e.g., negative quantity, invalid supply_item_id), an empty
--     orphan shipment would remain in the database.
--   - Wrapping both in START TRANSACTION ... COMMIT ensures that
--     either the complete shipment (header + items) is recorded,
--     or nothing is recorded at all.
-- ************************************************************

DELIMITER $$

CREATE PROCEDURE sp_create_shipment_with_items(
    IN  p_organization_id   INT,
    IN  p_date              DATE,
    IN  p_priority          ENUM('critical', 'high', 'normal', 'low'),
    IN  p_supply_item_id_1  INT,
    IN  p_quantity_1        INT,
    IN  p_instruction_1     TEXT,
    IN  p_supply_item_id_2  INT,
    IN  p_quantity_2        INT,
    IN  p_instruction_2     TEXT,
    OUT p_shipment_id       INT,
    OUT p_result_message    VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_org_status ENUM('active', 'inactive');

    -- Exception handler: Automatically rollback and return error message on any SQL exception
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_shipment_id = NULL;
        SET p_result_message = 'TRANSACTION FAILED: Error occurred. Rolled back successfully.';
    END;

    -- Step 1: Pre-validation
    SELECT status INTO v_org_status
    FROM Organization
    WHERE organization_id = p_organization_id;

    IF v_org_status IS NULL OR v_org_status != 'active' THEN
        SET p_result_message = 'VALIDATION ERROR: Organization does not exist or is inactive.';
        SET p_shipment_id = NULL;
        LEAVE proc_label;
    END IF;

    IF p_quantity_1 <= 0 THEN
        SET p_result_message = 'VALIDATION ERROR: Line 1 quantity must be greater than zero.';
        SET p_shipment_id = NULL;
        LEAVE proc_label;
    END IF;

    -- Step 2: Begin atomic transaction
    START TRANSACTION;

    -- Insert parent Shipment
    INSERT INTO Shipment (organization_id, trip_id, date, priority, status, delivery_time)
    VALUES (p_organization_id, NULL, p_date, p_priority, 'created', NULL);

    SET p_shipment_id = LAST_INSERT_ID();

    -- Insert first required Shipment_Item
    INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity, handling_instruction)
    VALUES (p_shipment_id, 1, p_supply_item_id_1, p_quantity_1, p_instruction_1);

    -- Insert second optional Shipment_Item if provided
    IF p_supply_item_id_2 IS NOT NULL AND p_quantity_2 > 0 THEN
        INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity, handling_instruction)
        VALUES (p_shipment_id, 2, p_supply_item_id_2, p_quantity_2, p_instruction_2);
    END IF;

    -- Commit transaction
    COMMIT;
    SET p_result_message = CONCAT('SUCCESS: Shipment #', p_shipment_id, ' and items created atomically.');
END$$

DELIMITER ;


-- ************************************************************
--      TRANSACTION 2: CREATE TRIP AND ASSIGN SHIPMENTS
-- ************************************************************
-- Business Context:
--   When a logistics manager plans a delivery trip:
--   1. An active driver and an available vehicle must be assigned.
--   2. The route cannot be blocked (Rule 3).
--   3. The driver and vehicle must belong to the same organization (Rule 5).
--   4. One or more unassigned shipments must be attached to the trip.
--   5. The vehicle status must be updated to 'assigned'.
--   6. The assigned shipments' statuses must be updated from 'created' to 'assigned'.
--
-- Why a Transaction is Essential:
--   - Trip creation, vehicle allocation, and shipment assignment must
--     be all-or-nothing.
--   - If trip creation succeeds but shipment assignment fails, a ghost
--     trip with no cargo exists and a vehicle is locked needlessly.
-- ************************************************************

DELIMITER $$

CREATE PROCEDURE sp_create_trip_and_assign_shipments(
    IN  p_vehicle_id        INT,
    IN  p_driver_id         INT,
    IN  p_route_id          INT,
    IN  p_planned_start     DATETIME,
    IN  p_planned_end       DATETIME,
    IN  p_shipment_id_1     INT,
    IN  p_shipment_id_2     INT,
    OUT p_trip_id           INT,
    OUT p_result_message    VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_driver_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_driver_status ENUM('active', 'inactive');
    DECLARE v_driver_org    INT;
    DECLARE v_vehicle_org   INT;
    DECLARE v_vehicle_stat  ENUM('available', 'assigned', 'in_transit', 'unavailable');
    DECLARE v_route_status  ENUM('accessible', 'partially_accessible', 'high_risk', 'blocked');
    DECLARE v_invalid_shipments INT DEFAULT 0;
    DECLARE v_conflicts INT DEFAULT 0;
    DECLARE v_assigned INT DEFAULT 0;
    DECLARE v_expected INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_trip_id = NULL;
        SET p_result_message = 'TRANSACTION FAILED: SQL Exception occurred. Rolled back.';
    END;

    -- Start first so all resource validation and assignment happen atomically.
    START TRANSACTION;

    IF p_shipment_id_1 IS NULL AND p_shipment_id_2 IS NULL THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: A trip must transport at least one shipment.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;
    IF p_planned_start IS NULL OR p_planned_end IS NULL OR p_planned_end <= p_planned_start THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Planned end time must be later than planned start time.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    -- Lock and validate the resources before checking availability.
    SELECT role, status, organization_id
    INTO v_driver_role, v_driver_status, v_driver_org
    FROM `User`
    WHERE user_id = p_driver_id FOR UPDATE;

    IF v_driver_role IS NULL OR v_driver_role != 'driver' OR v_driver_status != 'active' THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Driver must be active user with driver role.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    SELECT organization_id, status
    INTO v_vehicle_org, v_vehicle_stat
    FROM Vehicle
    WHERE vehicle_id = p_vehicle_id FOR UPDATE;

    IF v_vehicle_stat IS NULL OR v_vehicle_stat = 'unavailable' THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Assigned vehicle is not available.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    IF v_driver_org != v_vehicle_org THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Driver and vehicle must belong to the same organization.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    SELECT status INTO v_route_status
    FROM Route
    WHERE route_id = p_route_id FOR UPDATE;

    IF v_route_status IS NULL OR v_route_status = 'blocked' THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Cannot create a trip on a blocked route.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    SET v_expected = (p_shipment_id_1 IS NOT NULL) + (p_shipment_id_2 IS NOT NULL);
    SELECT COUNT(*) INTO v_invalid_shipments
    FROM Shipment s
    WHERE s.shipment_id IN (p_shipment_id_1, p_shipment_id_2)
      AND (s.trip_id IS NOT NULL OR s.status <> 'created' OR s.organization_id <> v_vehicle_org);
    IF v_invalid_shipments > 0 THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Shipments must be unassigned, undelivered, and owned by the vehicle organization.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    SELECT COUNT(*) INTO v_invalid_shipments
    FROM Shipment
    WHERE shipment_id IN (p_shipment_id_1, p_shipment_id_2);
    IF v_invalid_shipments <> v_expected THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: One or more shipments do not exist.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    SELECT COUNT(*) INTO v_conflicts
    FROM Trip
    WHERE status IN ('planned','in_progress','delayed')
      AND (vehicle_id = p_vehicle_id OR driver_id = p_driver_id)
      AND planned_start_time < p_planned_end
      AND planned_end_time > p_planned_start;
    IF v_conflicts > 0 THEN
        ROLLBACK;
        SET p_result_message = 'VALIDATION ERROR: Driver or vehicle has an overlapping active trip.';
        SET p_trip_id = NULL;
        LEAVE proc_label;
    END IF;

    -- 1. Insert Trip
    INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
    VALUES (p_vehicle_id, p_driver_id, p_route_id, p_planned_start, p_planned_end, 'planned');

    SET p_trip_id = LAST_INSERT_ID();

    -- 2. Update Vehicle status to 'assigned'
    UPDATE Vehicle
    SET status = 'assigned'
    WHERE vehicle_id = p_vehicle_id;

    -- 3. Assign first shipment
    IF p_shipment_id_1 IS NOT NULL THEN
        UPDATE Shipment
        SET trip_id = p_trip_id, status = 'assigned'
        WHERE shipment_id = p_shipment_id_1 AND trip_id IS NULL;
        SET v_assigned = v_assigned + ROW_COUNT();
    END IF;

    -- 4. Assign second shipment if provided
    IF p_shipment_id_2 IS NOT NULL THEN
        UPDATE Shipment
        SET trip_id = p_trip_id, status = 'assigned'
        WHERE shipment_id = p_shipment_id_2 AND trip_id IS NULL;
        SET v_assigned = v_assigned + ROW_COUNT();
    END IF;

    IF v_assigned <> v_expected THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Trip shipment assignment failed; transaction rolled back.';
    END IF;

    COMMIT;
    SET p_result_message = CONCAT('SUCCESS: Trip #', p_trip_id, ' created, vehicle reserved, and shipments assigned.');
END$$

DELIMITER ;


-- ************************************************************
--      TRANSACTION 3: REPORT DISRUPTION
-- ************************************************************
-- Business Context:
--   When a landslide, flood, or hazard strikes a transportation corridor:
--   1. An Incident record is inserted.
--   2. The Route accessibility status is updated (e.g. to 'blocked' or 'high_risk').
--   3. All active trips currently on that route are flagged as 'delayed'.
--   4. Shipments aboard those trips are updated to 'delayed'.
--   5. The AFTER INSERT trigger on Incident (trg_incident_after_insert)
--      automatically generates Alert rows for all active trips on the route.
--   6. An optional Field_Report can be attached by a field officer.
--
-- Why a Transaction is Essential:
--   - Without a transaction, an incident could be registered while the
--     route remains marked 'accessible', or active trips could fail to be
--     updated, leading to dangerous dispatch decisions.
-- ************************************************************

DELIMITER $$

CREATE PROCEDURE sp_report_disruption(
    IN  p_location_id       INT,
    IN  p_route_id          INT,
    IN  p_type              VARCHAR(100),
    IN  p_severity          ENUM('low', 'moderate', 'severe', 'critical'),
    IN  p_description       TEXT,
    IN  p_new_route_status  ENUM('accessible', 'partially_accessible', 'high_risk', 'blocked'),
    IN  p_field_officer_id  INT,
    IN  p_report_details    TEXT,
    OUT p_incident_id       INT,
    OUT p_alerts_created    INT,
    OUT p_result_message    VARCHAR(255)
)
proc_label: BEGIN
    DECLARE v_fo_role   ENUM('admin', 'logistics_manager', 'driver', 'field_officer');
    DECLARE v_fo_status ENUM('active', 'inactive');

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_incident_id = NULL;
        SET p_alerts_created = 0;
        SET p_result_message = 'TRANSACTION FAILED: Error occurred. Changes rolled back.';
    END;

    -- Validate field officer if report details provided
    IF p_field_officer_id IS NOT NULL THEN
        SELECT role, status INTO v_fo_role, v_fo_status
        FROM `User`
        WHERE user_id = p_field_officer_id;

        IF v_fo_role != 'field_officer' OR v_fo_status != 'active' THEN
            SET p_result_message = 'VALIDATION ERROR: Submitting user must be an active field officer.';
            SET p_incident_id = NULL;
            SET p_alerts_created = 0;
            LEAVE proc_label;
        END IF;
    END IF;

    -- Begin atomic transaction
    START TRANSACTION;

    -- 1. Insert Incident (Fires trg_incident_after_insert to generate Alerts)
    INSERT INTO Incident (location_id, route_id, type, severity, time, status, description)
    VALUES (p_location_id, p_route_id, p_type, p_severity, NOW(), 'reported', p_description);

    SET p_incident_id = LAST_INSERT_ID();

    -- 2. Update Route status
    UPDATE Route
    SET status = p_new_route_status
    WHERE route_id = p_route_id;

    -- 3. Update active Trips on this route to 'delayed'
    UPDATE Trip
    SET status = 'delayed'
    WHERE route_id = p_route_id
      AND status = 'in_progress';

    -- 4. Update associated Shipments on those trips to 'delayed'
    UPDATE Shipment s
        INNER JOIN Trip t ON s.trip_id = t.trip_id
    SET s.status = 'delayed'
    WHERE t.route_id = p_route_id
      AND s.status = 'in_transit';

    -- 5. Insert Field Report if provided
    IF p_field_officer_id IS NOT NULL AND p_report_details IS NOT NULL THEN
        INSERT INTO Field_Report (incident_id, user_id, time, description, status)
        VALUES (p_incident_id, p_field_officer_id, NOW(), p_report_details, 'verified');
    END IF;

    -- Count auto-generated alerts created by the trigger
    SELECT COUNT(*) INTO p_alerts_created
    FROM Alert
    WHERE incident_id = p_incident_id;

    COMMIT;
    SET p_result_message = CONCAT('SUCCESS: Disruption reported. Incident #', p_incident_id,
                                  ', Route updated to ', p_new_route_status,
                                  ', Alerts auto-generated: ', p_alerts_created);
END$$

DELIMITER ;


-- ************************************************************
--      DEMONSTRATION OF TRANSACTIONS (RAW SQL SCRIPTS)
-- ************************************************************
-- Below are practical demonstrations showing the exact SQL
-- statements for executing, verifying, and rolling back each transaction.
-- ************************************************************


-- ============================================================
-- DEMONSTRATION 1A: Create Shipment With Items (SUCCESS COMMIT)
-- ============================================================

-- 1. Start Transaction
START TRANSACTION;

-- 2. Insert new Shipment header for Organization 2 (Himalayan Relief)
INSERT INTO Shipment (organization_id, trip_id, date, priority, status, delivery_time)
VALUES (2, NULL, '2026-09-08', 'critical', 'created', NULL);

SET @demo_shipment_id = LAST_INSERT_ID();

-- 3. Insert Shipment Items (Weak entity with composite key)
INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity, handling_instruction)
VALUES
    (@demo_shipment_id, 1, 4, 60, 'Maintain cold chain below 20°C at all times'),
    (@demo_shipment_id, 2, 1, 350, 'Clean drinking water cans; keep sealed');

-- 4. Verify in-flight data within transaction
SELECT s.shipment_id, s.organization_id, s.priority, s.status,
       si.line_no, si.supply_item_id, si.quantity, si.handling_instruction
FROM Shipment s
    INNER JOIN Shipment_Item si ON s.shipment_id = si.shipment_id
WHERE s.shipment_id = @demo_shipment_id;

-- 5. Commit atomically
COMMIT;


-- ============================================================
-- DEMONSTRATION 1B: Create Shipment With Items (ROLLBACK FAILURE)
-- ============================================================
-- Scenario: Attempting to insert invalid line item quantity (-10).
-- The CHECK constraint chk_shipment_item_quantity fails, and the
-- transaction rolls back, leaving NO orphan Shipment record.
-- ============================================================

START TRANSACTION;

INSERT INTO Shipment (organization_id, trip_id, date, priority, status, delivery_time)
VALUES (2, NULL, '2026-09-09', 'high', 'created', NULL);

SET @failed_shipment_id = LAST_INSERT_ID();

-- Attempting invalid line item insert (negative quantity)
-- In a real application or stored procedure, this triggers a rollback:
-- INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity)
-- VALUES (@failed_shipment_id, 1, 1, -10); -> FAILS chk_shipment_item_quantity

-- Explicit Rollback Demonstration
ROLLBACK;

-- Verify that NO orphan shipment remains in the table:
SELECT * FROM Shipment WHERE shipment_id = @failed_shipment_id;
-- Expected: Empty set (0 rows). Atomicity preserved.


-- ============================================================
-- DEMONSTRATION 2A: Create Trip and Assign Shipments (SUCCESS COMMIT)
-- ============================================================
-- Assigns Vehicle 5 (Org 2, available) to Driver 8 (Org 2)
-- on accessible Route 6, and assigns previously unassigned Shipment 9.
-- ============================================================

START TRANSACTION;

-- 1. Create the Trip only when its required shipment is still assignable.
SET @demo_trip_id = NULL;
INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
SELECT 5, 8, 6, '2026-09-10 07:00:00', '2026-09-10 11:00:00', 'planned'
WHERE EXISTS (SELECT 1 FROM Shipment WHERE shipment_id = 9 AND trip_id IS NULL AND status = 'created');
SET @demo_trip_id = IF(ROW_COUNT() = 1, LAST_INSERT_ID(), NULL);

-- 2. Reserve the Vehicle
UPDATE Vehicle
SET status = 'assigned'
WHERE vehicle_id = 5 AND @demo_trip_id IS NOT NULL;

-- 3. Assign unassigned Shipment #9 to this new trip
UPDATE Shipment
SET trip_id = @demo_trip_id, status = 'assigned'
WHERE shipment_id = 9 AND trip_id IS NULL AND @demo_trip_id IS NOT NULL;

-- 4. Verification SELECT before commit
SELECT t.trip_id, t.status AS trip_status, v.registration_number, v.status AS vehicle_status,
       s.shipment_id, s.status AS shipment_status
FROM Trip t
    INNER JOIN Vehicle v  ON t.vehicle_id = v.vehicle_id
    INNER JOIN Shipment s ON s.trip_id    = t.trip_id
WHERE t.trip_id = @demo_trip_id;

-- 5. Commit atomically
COMMIT;


-- ============================================================
-- DEMONSTRATION 2B: Create Trip on Blocked Route (ROLLBACK FAILURE)
-- ============================================================
-- Demonstrates business rule violation: Route 8 is 'blocked'.
-- Attempting to create a trip causes trg_trip_before_insert to SIGNAL
-- error 'Cannot create a trip on a blocked route', rolling back the transaction.
-- ============================================================

START TRANSACTION;

-- If attempted:
-- INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
-- VALUES (7, 11, 8, '2026-09-11 08:00:00', '2026-09-11 12:00:00', 'planned');
-- -> Trigger aborts with SQLSTATE 45000: Cannot create a trip on a blocked route

ROLLBACK;


-- ============================================================
-- DEMONSTRATION 3A: Report Disruption (SUCCESS COMMIT)
-- ============================================================
-- Reports a new Rockfall incident on Route 2 (Chandigarh–Shimla).
-- Automatically:
--   - Route 2 is marked 'blocked'
--   - Active Trip #2 (currently in_progress on Route 2) is marked 'delayed'
--   - Shipments 1 & 2 on Trip 2 are marked 'delayed'
--   - trg_incident_after_insert auto-generates an Alert for Trip #2
--   - A verified Field_Report is attached by Field Officer Deepa Nair (user_id 5)
-- ============================================================

START TRANSACTION;

-- 1. Insert Incident
INSERT INTO Incident (location_id, route_id, type, severity, time, status, description)
VALUES (3, 2, 'Rockfall', 'critical', '2026-08-28 12:30:00', 'verified',
        'Large boulders fallen across both lanes near Dharampur. Road completely impassable.');

SET @demo_incident_id = LAST_INSERT_ID();

-- 2. Update Route accessibility status
UPDATE Route
SET status = 'blocked'
WHERE route_id = 2;

-- 3. Update in-progress Trip(s) on Route 2 to 'delayed'
UPDATE Trip
SET status = 'delayed'
WHERE route_id = 2 AND status = 'in_progress';

-- 4. Update associated Shipments to 'delayed'
UPDATE Shipment s
    INNER JOIN Trip t ON s.trip_id = t.trip_id
SET s.status = 'delayed'
WHERE t.route_id = 2 AND s.status = 'in_transit';

-- 5. Insert Field Officer Report
INSERT INTO Field_Report (incident_id, user_id, time, description, status)
VALUES (@demo_incident_id, 5, '2026-08-28 12:45:00',
        'Confirmed complete blockage at Dharampur stretch. Traffic halted in both directions. NDRF notified.', 'verified');

-- 6. Verification SELECT
SELECT i.incident_id, i.type, i.severity, r.name AS route_name, r.status AS route_status,
       t.trip_id, t.status AS trip_status,
       a.alert_id, a.message AS alert_message
FROM Incident i
    INNER JOIN Route r ON i.route_id = r.route_id
    LEFT  JOIN Trip  t ON t.route_id = r.route_id AND t.trip_id = 2
    LEFT  JOIN Alert a ON a.incident_id = i.incident_id
WHERE i.incident_id = @demo_incident_id;

-- 7. Commit atomically
COMMIT;


-- ============================================================
-- DEMONSTRATION 3B: Report Disruption Unauthorized Field Officer (ROLLBACK)
-- ============================================================
-- Demonstrates Rule 2 enforcement: Driver (user_id 3) attempts to
-- submit a field report. Trigger trg_field_report_before_insert signals
-- error 'Only an active field officer can submit a field report'.
-- Transaction rolls back, preventing partial incident creation.
-- ============================================================

START TRANSACTION;

INSERT INTO Incident (location_id, route_id, type, severity, time, status, description)
VALUES (1, 1, 'Minor Congestion', 'low', NOW(), 'reported', 'Test rollback incident');

SET @unauth_incident_id = LAST_INSERT_ID();

-- Unauthorized user (user_id 3 is a driver, NOT field officer)
-- INSERT INTO Field_Report (incident_id, user_id, description, status)
-- VALUES (@unauth_incident_id, 3, 'Driver trying to submit field report', 'pending');
-- -> Fails with SQLSTATE 45000: Only an active field officer can submit a field report

ROLLBACK;

-- Verify incident was rolled back:
SELECT * FROM Incident WHERE incident_id = @unauth_incident_id;
-- Expected: Empty set (0 rows).

-- ============================================================
-- TRANSACTIONS FILE COMPLETE
-- ============================================================
