-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Views — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Prerequisite: schema.sql must be executed first.
--
-- This file creates 5 database views:
--
--   1. vw_active_trips          — Dashboard-ready active trip overview
--   2. vw_affected_trips        — Trips affected by active incidents
--   3. vw_route_status_overview — Route accessibility with incident counts
--   4. vw_shipment_tracking     — Shipment movement and assignment tracking
--   5. vw_organization_summary  — Per-organization summary statistics
--
-- Tables referenced (read-only, no schema changes):
--   Organization, `User`, Vehicle, Location, Route,
--   Supply_Item, Trip, Shipment, Shipment_Item,
--   Incident, Field_Report, Alert
--
-- NOTE: `User` is backtick-quoted throughout because "User" is
--       a reserved word in MySQL.
-- ============================================================

USE routesync_db;

-- ============================================================
-- Drop existing views if they exist (safe re-run)
-- ============================================================
DROP VIEW IF EXISTS vw_active_trips;
DROP VIEW IF EXISTS vw_affected_trips;
DROP VIEW IF EXISTS vw_route_status_overview;
DROP VIEW IF EXISTS vw_shipment_tracking;
DROP VIEW IF EXISTS vw_organization_summary;

-- ============================================================
-- VIEW 1: vw_active_trips
-- ============================================================
-- Purpose: Dashboard-ready view of active trips.
--
-- Shows all trips with status: planned, in_progress, or delayed.
-- Excludes completed and cancelled trips.
--
-- Includes:
--   - Trip details (id, status, planned/actual times)
--   - Driver full name and email
--   - Vehicle registration number and type
--   - Route name, origin location, destination location, route status
--   - Count of shipments assigned to the trip (0 if none)
--
-- Notes:
--   - LEFT JOIN on Shipment ensures trips with zero shipments
--     still appear in the result set.
--   - GROUP BY is used to aggregate shipment counts per trip.
-- ============================================================
CREATE VIEW vw_active_trips AS
SELECT
    t.trip_id,
    t.status                                        AS trip_status,
    t.planned_start_time,
    t.planned_end_time,
    t.actual_start_time,
    t.actual_end_time,
    CONCAT(u.first_name, ' ', u.last_name)          AS driver_full_name,
    u.email                                          AS driver_email,
    v.registration_number                            AS vehicle_registration_number,
    v.type                                           AS vehicle_type,
    r.name                                           AS route_name,
    ol.name                                          AS origin_location_name,
    dl.name                                          AS destination_location_name,
    r.status                                         AS route_status,
    COUNT(s.shipment_id)                             AS shipment_count
FROM Trip t
    INNER JOIN `User` u   ON t.driver_id              = u.user_id
    INNER JOIN Vehicle v   ON t.vehicle_id             = v.vehicle_id
    INNER JOIN Route r     ON t.route_id               = r.route_id
    INNER JOIN Location ol ON r.origin_location_id     = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
    LEFT  JOIN Shipment s  ON s.trip_id                = t.trip_id
WHERE t.status IN ('planned', 'in_progress', 'delayed')
GROUP BY
    t.trip_id,
    t.status,
    t.planned_start_time,
    t.planned_end_time,
    t.actual_start_time,
    t.actual_end_time,
    u.first_name,
    u.last_name,
    u.email,
    v.registration_number,
    v.type,
    r.name,
    ol.name,
    dl.name,
    r.status;

-- ============================================================
-- VIEW 2: vw_affected_trips
-- ============================================================
-- Purpose: Show trips affected by active, unresolved incidents.
--
-- Joins Alert → Incident → Trip → Route → Vehicle → User
-- to display a complete picture of disruptions.
--
-- Filters:
--   - Alert.status  = 'active'
--   - Incident.status != 'resolved'
--
-- Includes:
--   - Alert details (id, type, severity, status, message)
--   - Incident details (id, type, severity, status, time)
--   - Trip details (id, status)
--   - Driver full name
--   - Vehicle registration number
--   - Route name and status
-- ============================================================
CREATE VIEW vw_affected_trips AS
SELECT
    a.alert_id,
    a.type                                           AS alert_type,
    a.severity                                       AS alert_severity,
    a.status                                         AS alert_status,
    i.incident_id,
    i.type                                           AS incident_type,
    i.severity                                       AS incident_severity,
    i.status                                         AS incident_status,
    i.time                                           AS incident_time,
    t.trip_id,
    t.status                                         AS trip_status,
    CONCAT(u.first_name, ' ', u.last_name)           AS driver_full_name,
    v.registration_number                            AS vehicle_registration_number,
    r.name                                           AS route_name,
    r.status                                         AS route_status,
    a.message                                        AS alert_message
FROM Alert a
    INNER JOIN Incident i  ON a.incident_id = i.incident_id
    INNER JOIN Trip t      ON a.trip_id     = t.trip_id
    INNER JOIN Route r     ON t.route_id    = r.route_id
    INNER JOIN Vehicle v   ON t.vehicle_id  = v.vehicle_id
    INNER JOIN `User` u    ON t.driver_id   = u.user_id
WHERE a.status  = 'active'
  AND i.status != 'resolved';

-- ============================================================
-- VIEW 3: vw_route_status_overview
-- ============================================================
-- Purpose: Complete route accessibility overview with incident
--          statistics.
--
-- Joins Route with origin/destination Location and LEFT JOINs
-- Incident to count unresolved incidents per route.
--
-- Includes:
--   - Route details (id, name, distance, duration, status)
--   - Origin and destination location names
--   - Count of active/unresolved incidents (status != 'resolved')
--   - Count of severe incidents (severity = 'severe')
--   - Count of critical incidents (severity = 'critical')
--
-- Notes:
--   - LEFT JOIN ensures routes with zero incidents still appear.
--   - Conditional aggregation (SUM with CASE) is used to count
--     severe and critical incidents without additional joins.
--   - Only unresolved incidents are counted in all metrics.
-- ============================================================
CREATE VIEW vw_route_status_overview AS
SELECT
    r.route_id,
    r.name                                           AS route_name,
    ol.name                                          AS origin_location_name,
    dl.name                                          AS destination_location_name,
    r.distance,
    r.duration,
    r.status                                         AS route_status,
    COUNT(
        CASE WHEN i.status != 'resolved' THEN i.incident_id END
    )                                                AS active_incident_count,
    SUM(
        CASE WHEN i.status != 'resolved' AND i.severity = 'severe'
             THEN 1 ELSE 0 END
    )                                                AS severe_incident_count,
    SUM(
        CASE WHEN i.status != 'resolved' AND i.severity = 'critical'
             THEN 1 ELSE 0 END
    )                                                AS critical_incident_count
FROM Route r
    INNER JOIN Location ol ON r.origin_location_id      = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
    LEFT  JOIN Incident i  ON i.route_id                = r.route_id
GROUP BY
    r.route_id,
    r.name,
    ol.name,
    dl.name,
    r.distance,
    r.duration,
    r.status;

-- ============================================================
-- VIEW 4: vw_shipment_tracking
-- ============================================================
-- Purpose: Track shipment movement and assignment status.
--
-- Joins Shipment with Organization (always exists), and
-- LEFT JOINs Trip, Route, Location, User, and Vehicle
-- so that unassigned shipments (trip_id IS NULL) still appear.
--
-- Includes:
--   - Shipment details (id, date, priority, status, delivery_time)
--   - Organization name
--   - Trip id and status (NULL if unassigned)
--   - Route name, origin and destination locations
--   - Driver full name
--   - Vehicle registration number
-- ============================================================
CREATE VIEW vw_shipment_tracking AS
SELECT
    s.shipment_id,
    s.date                                           AS shipment_date,
    s.priority                                       AS shipment_priority,
    s.status                                         AS shipment_status,
    s.delivery_time,
    o.name                                           AS organization_name,
    t.trip_id,
    t.status                                         AS trip_status,
    r.name                                           AS route_name,
    ol.name                                          AS origin_location_name,
    dl.name                                          AS destination_location_name,
    CASE
        WHEN u.user_id IS NOT NULL
        THEN CONCAT(u.first_name, ' ', u.last_name)
        ELSE NULL
    END                                              AS driver_full_name,
    v.registration_number                            AS vehicle_registration_number
FROM Shipment s
    INNER JOIN Organization o ON s.organization_id        = o.organization_id
    LEFT  JOIN Trip t         ON s.trip_id                = t.trip_id
    LEFT  JOIN Route r        ON t.route_id               = r.route_id
    LEFT  JOIN Location ol    ON r.origin_location_id     = ol.location_id
    LEFT  JOIN Location dl    ON r.destination_location_id = dl.location_id
    LEFT  JOIN `User` u       ON t.driver_id              = u.user_id
    LEFT  JOIN Vehicle v      ON t.vehicle_id             = v.vehicle_id;

-- ============================================================
-- VIEW 5: vw_organization_summary
-- ============================================================
-- Purpose: Summary statistics for every Organization.
--
-- Uses correlated subqueries to avoid incorrect counts caused
-- by joining multiple one-to-many relationships together.
-- When you JOIN Organization → User AND Organization → Vehicle
-- AND Organization → Shipment (each 1:N), the resulting
-- Cartesian product inflates all counts. Correlated subqueries
-- compute each metric independently, guaranteeing accuracy.
--
-- Includes:
--   - Organization details (id, name, type, status)
--   - Total users / active users
--   - Total vehicles / available vehicles
--   - Total shipments / active shipments (assigned, in_transit, delayed)
--   - Active trips (planned, in_progress, delayed)
--
-- Notes:
--   - Every organization appears even with zero records in any
--     related table (subqueries return 0 via COUNT).
--   - Active trips are counted via a subquery that joins
--     Trip → Shipment → Organization, since Trip does not
--     have a direct organization_id FK. A trip belongs to an
--     organization through its assigned shipments' organization,
--     OR through its vehicle/driver's organization.
-- ============================================================
CREATE VIEW vw_organization_summary AS
SELECT
    o.organization_id,
    o.name                                           AS organization_name,
    o.type                                           AS organization_type,
    o.status                                         AS organization_status,

    -- User counts (correlated subqueries)
    (SELECT COUNT(*)
     FROM `User` u
     WHERE u.organization_id = o.organization_id
    )                                                AS total_users,

    (SELECT COUNT(*)
     FROM `User` u
     WHERE u.organization_id = o.organization_id
       AND u.status = 'active'
    )                                                AS active_users,

    -- Vehicle counts (correlated subqueries)
    (SELECT COUNT(*)
     FROM Vehicle v
     WHERE v.organization_id = o.organization_id
    )                                                AS total_vehicles,

    (SELECT COUNT(*)
     FROM Vehicle v
     WHERE v.organization_id = o.organization_id
       AND v.status = 'available'
    )                                                AS available_vehicles,

    -- Shipment counts (correlated subqueries)
    (SELECT COUNT(*)
     FROM Shipment sh
     WHERE sh.organization_id = o.organization_id
    )                                                AS total_shipments,

    (SELECT COUNT(*)
     FROM Shipment sh
     WHERE sh.organization_id = o.organization_id
       AND sh.status IN ('assigned', 'in_transit', 'delayed')
    )                                                AS active_shipments,

    -- Active trips count (correlated subquery)
    -- Trips are linked to organizations through the driver's
    -- organization_id (User.organization_id).
    (SELECT COUNT(*)
     FROM Trip tr
         INNER JOIN `User` drv ON tr.driver_id = drv.user_id
     WHERE drv.organization_id = o.organization_id
       AND tr.status IN ('planned', 'in_progress', 'delayed')
    )                                                AS active_trips

FROM Organization o;

-- ============================================================
-- VIEW CREATION COMPLETE
-- ============================================================
-- 5 Views created:
--   1. vw_active_trips          — Active trips dashboard
--   2. vw_affected_trips        — Incident-affected trips
--   3. vw_route_status_overview — Route accessibility overview
--   4. vw_shipment_tracking     — Shipment tracking
--   5. vw_organization_summary  — Organization statistics
--
-- DBMS Concepts demonstrated by these views:
--   - JOINs (INNER JOIN, LEFT JOIN)
--   - Aggregation (COUNT, SUM)
--   - Conditional aggregation (CASE WHEN)
--   - Correlated subqueries (vw_organization_summary)
--   - GROUP BY
--   - Views as virtual tables
--   - Complex multi-table queries
--
-- Next: seed.sql, queries.sql
-- ============================================================


-- ============================================================
-- TESTING SECTION
-- ============================================================
-- Run these queries AFTER executing schema.sql, triggers.sql,
-- views.sql, and inserting seed data.
-- ============================================================

-- SELECT * FROM vw_active_trips;
-- SELECT * FROM vw_affected_trips;
-- SELECT * FROM vw_route_status_overview;
-- SELECT * FROM vw_shipment_tracking;
-- SELECT * FROM vw_organization_summary;
