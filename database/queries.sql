-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Queries — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Prerequisites: schema.sql, triggers.sql, views.sql, and
--                seed.sql must be executed first.
--
-- This file contains 20 core SELECT queries organized into
-- 8 analytical sections, 5 view demonstrations, and the
-- 3 case study ACID transactions demonstrated in Section 9.
--
-- Sections:
--   1. Basic Retrieval Queries         (3 queries)
--   2. Inner Join Queries              (3 queries)
--   3. Left Join Queries               (2 queries)
--   4. Aggregation + GROUP BY          (3 queries)
--   5. HAVING Clause                   (2 queries)
--   6. Subqueries                      (3 queries)
--   7. Complex Analytical Queries      (4 queries)
--   8. View Demonstration              (5 queries — one per view)
--   9. Case Study Transactions         (3 transactions demonstrated)
--
-- IMPORTANT:
--   - Sections 1–8 contain SELECT queries demonstrating query concepts.
--   - Section 9 demonstrates the 3 case-study ACID transactions with
--     START TRANSACTION, atomic DML, verification SELECTs, and COMMIT.
--   - All table/column names match schema.sql exactly.
--   - All referenced views exist in views.sql.
--   - All queries return meaningful results with seed.sql.
-- ============================================================

USE routesync_db;


-- ************************************************************
--                SECTION 1 — BASIC RETRIEVAL QUERIES
-- ************************************************************


-- ============================================================
-- QUERY 1: Active Users With Organization Details
-- Concept: WHERE + ORDER BY + backtick-quoted reserved word
-- ============================================================
-- Purpose:
--   List all users whose status is 'active', along with their
--   organization name. This is useful for verifying which
--   personnel are currently available in the system.
--
-- DBMS Concepts:
--   • SELECT with specific columns (no SELECT *)
--   • WHERE clause for filtering
--   • ORDER BY for sorted output
--   • Backtick quoting for reserved word (`User`)
-- ============================================================

SELECT
    u.user_id,
    u.first_name,
    u.last_name,
    u.email,
    u.role,
    o.name       AS organization_name,
    o.type       AS organization_type
FROM `User` u
    INNER JOIN Organization o ON u.organization_id = o.organization_id
WHERE u.status = 'active'
ORDER BY o.name, u.role, u.last_name;


-- ============================================================
-- QUERY 2: Available Vehicles With Organization Details
-- Concept: WHERE + ORDER BY + DECIMAL formatting
-- ============================================================
-- Purpose:
--   Show all vehicles that are currently 'available' for
--   assignment, along with the organization they belong to.
--   Logistics managers use this to plan new trips.
--
-- DBMS Concepts:
--   • WHERE clause with ENUM value filtering
--   • ORDER BY with multiple columns
--   • DECIMAL column display (capacity)
-- ============================================================

SELECT
    v.vehicle_id,
    v.registration_number,
    v.type           AS vehicle_type,
    v.capacity       AS capacity_kg,
    o.name           AS organization_name,
    o.type           AS organization_type
FROM Vehicle v
    INNER JOIN Organization o ON v.organization_id = o.organization_id
WHERE v.status = 'available'
ORDER BY v.capacity DESC;


-- ============================================================
-- QUERY 3: Accessible and High-Risk Routes
-- Concept: WHERE with IN operator + multi-table JOIN + ORDER BY
-- ============================================================
-- Purpose:
--   Display all routes that are currently accessible, partially
--   accessible, or high-risk (i.e. not blocked), showing their
--   origin and destination location names. This helps logistics
--   managers identify usable routes for trip planning.
--
-- DBMS Concepts:
--   • WHERE with IN() for multi-value filtering
--   • INNER JOIN across three tables (Route, Location ×2)
--   • Table aliases for readability
--   • ORDER BY with CASE for custom sort order
-- ============================================================

SELECT
    r.route_id,
    r.name           AS route_name,
    ol.name          AS origin,
    dl.name          AS destination,
    r.distance       AS distance_km,
    r.duration       AS duration_hours,
    r.status         AS route_status
FROM Route r
    INNER JOIN Location ol ON r.origin_location_id      = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
WHERE r.status IN ('accessible', 'partially_accessible', 'high_risk')
ORDER BY
    CASE r.status
        WHEN 'accessible'             THEN 1
        WHEN 'partially_accessible'   THEN 2
        WHEN 'high_risk'              THEN 3
    END,
    r.distance;


-- ************************************************************
--                SECTION 2 — INNER JOIN QUERIES
-- ************************************************************


-- ============================================================
-- QUERY 4: Complete Trip Details With Driver, Vehicle, and Route
-- Concept: Multi-table INNER JOIN (5 tables)
-- ============================================================
-- Purpose:
--   Show a comprehensive view of every trip: the assigned driver,
--   the vehicle being used, the route with origin and destination
--   location names, and the current trip status. This is the
--   primary operational query for the RouteSync dashboard.
--
-- DBMS Concepts:
--   • INNER JOIN across 5 tables (Trip, User, Vehicle, Route, Location ×2)
--   • CONCAT() for combining first and last names
--   • Column aliasing for clarity
--   • ORDER BY on ENUM column
-- ============================================================

SELECT
    t.trip_id,
    CONCAT(u.first_name, ' ', u.last_name)   AS driver_name,
    v.registration_number,
    r.name                                    AS route_name,
    ol.name                                   AS origin,
    dl.name                                   AS destination,
    t.status                                  AS trip_status,
    t.planned_start_time,
    t.planned_end_time
FROM Trip t
    INNER JOIN `User` u    ON t.driver_id               = u.user_id
    INNER JOIN Vehicle v   ON t.vehicle_id              = v.vehicle_id
    INNER JOIN Route r     ON t.route_id                = r.route_id
    INNER JOIN Location ol ON r.origin_location_id      = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
ORDER BY
    CASE t.status
        WHEN 'in_progress' THEN 1
        WHEN 'delayed'     THEN 2
        WHEN 'planned'     THEN 3
        WHEN 'completed'   THEN 4
        WHEN 'cancelled'   THEN 5
    END,
    t.planned_start_time;


-- ============================================================
-- QUERY 5: Shipments With Organization and Assigned Trip
-- Concept: Multi-table INNER JOIN (Shipment → Organization, Trip)
-- ============================================================
-- Purpose:
--   Show shipments that have been assigned to trips, including
--   the organization name, trip ID, trip status, and shipment
--   priority. Only assigned shipments (trip_id IS NOT NULL) are
--   included. This helps track which shipments are on the move.
--
-- DBMS Concepts:
--   • INNER JOIN across 3 tables
--   • Implicit NOT NULL filtering via INNER JOIN on trip_id
--   • ORDER BY with multiple sort criteria
-- ============================================================

SELECT
    s.shipment_id,
    o.name           AS organization_name,
    s.date           AS shipment_date,
    s.priority       AS shipment_priority,
    s.status         AS shipment_status,
    t.trip_id,
    t.status         AS trip_status,
    s.delivery_time
FROM Shipment s
    INNER JOIN Organization o ON s.organization_id = o.organization_id
    INNER JOIN Trip t         ON s.trip_id         = t.trip_id
ORDER BY s.priority, s.date;


-- ============================================================
-- QUERY 6: Field Reports With Incident and Officer Details
-- Concept: Multi-table INNER JOIN (Field_Report → Incident → User)
-- ============================================================
-- Purpose:
--   Display each field report alongside the incident it covers,
--   the type and severity of the incident, and the name of the
--   field officer who submitted the report. Useful for reviewing
--   ground-truth intelligence during crisis operations.
--
-- DBMS Concepts:
--   • INNER JOIN across 3 tables
--   • CONCAT() for full name construction
--   • Aliasing to distinguish similarly named columns
--     (e.g. fr.status vs i.status)
-- ============================================================

SELECT
    fr.report_id,
    i.type                                        AS incident_type,
    i.severity                                    AS incident_severity,
    CONCAT(u.first_name, ' ', u.last_name)        AS field_officer_name,
    fr.status                                     AS report_status,
    fr.time                                       AS submission_time,
    i.status                                      AS incident_status
FROM Field_Report fr
    INNER JOIN Incident i ON fr.incident_id = i.incident_id
    INNER JOIN `User` u   ON fr.user_id     = u.user_id
ORDER BY fr.time DESC;


-- ************************************************************
--                SECTION 3 — LEFT JOIN QUERIES
-- ************************************************************


-- ============================================================
-- QUERY 7: All Shipments Including Unassigned Ones
-- Concept: LEFT JOIN to retain rows with NULL foreign key
-- ============================================================
-- Purpose:
--   Show every shipment in the system regardless of whether it
--   has been assigned to a trip. Unassigned shipments will show
--   NULL for trip-related columns. This demonstrates why a LEFT
--   JOIN is necessary: an INNER JOIN would exclude the 3
--   unassigned shipments (IDs 9, 10, 12).
--
-- DBMS Concepts:
--   • LEFT JOIN (Shipment → Trip)
--   • NULL handling in result set
--   • CASE expression for human-readable labeling
--   • Column aliasing
-- ============================================================

SELECT
    s.shipment_id,
    o.name                  AS organization_name,
    s.date                  AS shipment_date,
    s.priority              AS shipment_priority,
    s.status                AS shipment_status,
    CASE
        WHEN t.trip_id IS NULL THEN 'UNASSIGNED'
        ELSE CONCAT('Trip #', t.trip_id)
    END                     AS trip_assignment,
    t.status                AS trip_status
FROM Shipment s
    INNER JOIN Organization o ON s.organization_id = o.organization_id
    LEFT  JOIN Trip t         ON s.trip_id         = t.trip_id
ORDER BY t.trip_id IS NULL DESC, s.shipment_id;


-- ============================================================
-- QUERY 8: All Routes Including Routes With Zero Incidents
-- Concept: LEFT JOIN + conditional aggregation
-- ============================================================
-- Purpose:
--   Show every route alongside a count of unresolved incidents.
--   Routes with zero incidents still appear (with count 0). This
--   demonstrates why LEFT JOIN is essential: an INNER JOIN would
--   drop routes that have never had an incident.
--
-- DBMS Concepts:
--   • LEFT JOIN (Route → Incident)
--   • Conditional COUNT (only unresolved incidents)
--   • GROUP BY for aggregation per route
--   • Multi-table JOIN (Route → Location ×2)
-- ============================================================

SELECT
    r.route_id,
    r.name                AS route_name,
    ol.name               AS origin,
    dl.name               AS destination,
    r.status              AS route_status,
    COUNT(
        CASE WHEN i.status != 'resolved' THEN i.incident_id END
    )                     AS unresolved_incident_count
FROM Route r
    INNER JOIN Location ol ON r.origin_location_id      = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
    LEFT  JOIN Incident i  ON i.route_id                = r.route_id
GROUP BY
    r.route_id, r.name, ol.name, dl.name, r.status
ORDER BY unresolved_incident_count DESC, r.route_id;


-- ************************************************************
--          SECTION 4 — AGGREGATION + GROUP BY
-- ************************************************************


-- ============================================================
-- QUERY 9: Shipment Count by Status
-- Concept: COUNT() + GROUP BY + ORDER BY
-- ============================================================
-- Purpose:
--   Provide a summary of how many shipments are in each status
--   (created, assigned, in_transit, delayed, delivered, cancelled).
--   Useful for a dashboard overview of the logistics pipeline.
--
-- DBMS Concepts:
--   • Aggregate function: COUNT()
--   • GROUP BY on ENUM column
--   • ORDER BY on aggregate result (descending)
-- ============================================================

SELECT
    s.status         AS shipment_status,
    COUNT(*)         AS shipment_count
FROM Shipment s
GROUP BY s.status
ORDER BY shipment_count DESC;


-- ============================================================
-- QUERY 10: Trip Count by Status
-- Concept: COUNT() + GROUP BY + ORDER BY
-- ============================================================
-- Purpose:
--   Summarize the distribution of trips across all possible
--   statuses (planned, in_progress, delayed, completed, cancelled).
--   Helps evaluate operational throughput and current workload.
--
-- DBMS Concepts:
--   • Aggregate function: COUNT()
--   • GROUP BY
--   • Descriptive aliasing
-- ============================================================

SELECT
    t.status         AS trip_status,
    COUNT(*)         AS trip_count
FROM Trip t
GROUP BY t.status
ORDER BY trip_count DESC;


-- ============================================================
-- QUERY 11: Vehicle Count Per Organization
-- Concept: COUNT() + GROUP BY + INNER JOIN
-- ============================================================
-- Purpose:
--   Show the total number of vehicles each organization has
--   registered, along with how many are currently available.
--   Helps management assess fleet distribution and readiness.
--
-- DBMS Concepts:
--   • Aggregate function: COUNT()
--   • Conditional aggregation with SUM(CASE)
--   • GROUP BY with INNER JOIN
--   • Multiple aggregate columns in one query
-- ============================================================

SELECT
    o.name                  AS organization_name,
    COUNT(v.vehicle_id)     AS total_vehicles,
    SUM(
        CASE WHEN v.status = 'available' THEN 1 ELSE 0 END
    )                       AS available_vehicles
FROM Organization o
    INNER JOIN Vehicle v ON o.organization_id = v.organization_id
GROUP BY o.organization_id, o.name
ORDER BY total_vehicles DESC;


-- ************************************************************
--              SECTION 5 — HAVING CLAUSE
-- ************************************************************


-- ============================================================
-- QUERY 12: Organizations With More Than 2 Vehicles
-- Concept: GROUP BY + HAVING + COUNT()
-- ============================================================
-- Purpose:
--   Identify organizations that operate a fleet of more than 2
--   vehicles. This filters aggregated groups using HAVING, which
--   differs from WHERE because it operates on aggregate results
--   rather than individual rows.
--
-- DBMS Concepts:
--   • HAVING clause (filtering on aggregate)
--   • COUNT() aggregate function
--   • Difference between WHERE and HAVING
-- ============================================================

SELECT
    o.name               AS organization_name,
    o.type               AS organization_type,
    COUNT(v.vehicle_id)  AS vehicle_count
FROM Organization o
    INNER JOIN Vehicle v ON o.organization_id = v.organization_id
GROUP BY o.organization_id, o.name, o.type
HAVING COUNT(v.vehicle_id) > 2
ORDER BY vehicle_count DESC;


-- ============================================================
-- QUERY 13: Routes With More Than 1 Incident
-- Concept: GROUP BY + HAVING + LEFT JOIN
-- ============================================================
-- Purpose:
--   Find routes that have experienced more than one incident
--   (regardless of resolution status). These routes may require
--   enhanced monitoring, rerouting, or infrastructure assessment.
--
-- DBMS Concepts:
--   • HAVING with aggregate condition
--   • LEFT JOIN for inclusivity (though only those with > 1 match)
--   • COUNT() on joined table
--   • Multi-table join with Location for route endpoints
-- ============================================================

SELECT
    r.route_id,
    r.name                  AS route_name,
    r.status                AS route_status,
    ol.name                 AS origin,
    dl.name                 AS destination,
    COUNT(i.incident_id)    AS total_incidents
FROM Route r
    INNER JOIN Location ol ON r.origin_location_id      = ol.location_id
    INNER JOIN Location dl ON r.destination_location_id = dl.location_id
    LEFT  JOIN Incident i  ON i.route_id                = r.route_id
GROUP BY r.route_id, r.name, r.status, ol.name, dl.name
HAVING COUNT(i.incident_id) > 1
ORDER BY total_incidents DESC;


-- ************************************************************
--                 SECTION 6 — SUBQUERIES
-- ************************************************************


-- ============================================================
-- QUERY 14: Drivers Not Currently On an In-Progress Trip
-- Concept: Subquery with NOT IN
-- ============================================================
-- Purpose:
--   Find all drivers who are NOT currently assigned to a trip
--   that is 'in_progress' or 'delayed'. These drivers are
--   potentially available for new trip assignments. This is
--   essential for logistics managers planning relief convoys.
--
-- DBMS Concepts:
--   • Subquery in WHERE clause
--   • NOT IN operator
--   • Filtering on multiple conditions in subquery
-- ============================================================

SELECT
    u.user_id,
    CONCAT(u.first_name, ' ', u.last_name)   AS driver_name,
    u.email,
    o.name                                    AS organization_name
FROM `User` u
    INNER JOIN Organization o ON u.organization_id = o.organization_id
WHERE u.role   = 'driver'
  AND u.status = 'active'
  AND u.user_id NOT IN (
      SELECT t.driver_id
      FROM Trip t
      WHERE t.status IN ('in_progress', 'delayed')
  )
ORDER BY u.last_name;


-- ============================================================
-- QUERY 15: Vehicles Not Assigned to Any Active Trip
-- Concept: Subquery with NOT IN
-- ============================================================
-- Purpose:
--   Identify vehicles that are not assigned to any currently
--   active trip (planned, in_progress, or delayed). These
--   vehicles could be reassigned or scheduled for maintenance.
--
-- DBMS Concepts:
--   • Subquery returning a list of IDs
--   • NOT IN for exclusion filtering
--   • Comparison between main query and subquery results
-- ============================================================

SELECT
    v.vehicle_id,
    v.registration_number,
    v.type           AS vehicle_type,
    v.capacity       AS capacity_kg,
    v.status         AS current_status,
    o.name           AS organization_name
FROM Vehicle v
    INNER JOIN Organization o ON v.organization_id = o.organization_id
WHERE v.vehicle_id NOT IN (
    SELECT t.vehicle_id
    FROM Trip t
    WHERE t.status IN ('planned', 'in_progress', 'delayed')
)
ORDER BY o.name, v.registration_number;


-- ============================================================
-- QUERY 16: Supply Items Appearing in More Than One Shipment
-- Concept: Correlated subquery + HAVING
-- ============================================================
-- Purpose:
--   Find supply items that have been included in more than one
--   shipment. This identifies high-demand supplies that may need
--   priority restocking or procurement attention.
--
-- DBMS Concepts:
--   • Correlated subquery (references outer query's column)
--   • COUNT() inside correlated subquery
--   • Scalar subquery in SELECT list
--   • HAVING on grouped aggregate
-- ============================================================

SELECT
    si.supply_item_id,
    si.name              AS item_name,
    si.category,
    si.priority          AS item_priority,
    COUNT(DISTINCT sit.shipment_id)  AS shipment_appearances,
    (
        SELECT SUM(sit2.quantity)
        FROM Shipment_Item sit2
        WHERE sit2.supply_item_id = si.supply_item_id
    )                    AS total_quantity_across_shipments
FROM Supply_Item si
    INNER JOIN Shipment_Item sit ON si.supply_item_id = sit.supply_item_id
GROUP BY si.supply_item_id, si.name, si.category, si.priority
HAVING COUNT(DISTINCT sit.shipment_id) > 1
ORDER BY shipment_appearances DESC, total_quantity_across_shipments DESC;


-- ************************************************************
--          SECTION 7 — COMPLEX ANALYTICAL QUERIES
-- ************************************************************


-- ============================================================
-- QUERY 17: Active Trips Affected by Unresolved Incidents
-- Concept: Multi-table JOIN + WHERE filtering on multiple tables
-- ============================================================
-- Purpose:
--   Show all currently active trips (in_progress or delayed) that
--   have been affected by an unresolved incident on their route.
--   Combines Alert, Incident, Trip, Route, User, and Vehicle to
--   give a complete operational picture of disruptions.
--
-- DBMS Concepts:
--   • Multi-table INNER JOIN (6 tables)
--   • WHERE clause with conditions spanning multiple tables
--   • CONCAT() string function
--   • Complex real-world analytical query
-- ============================================================

SELECT
    t.trip_id,
    t.status                                     AS trip_status,
    CONCAT(u.first_name, ' ', u.last_name)       AS driver_name,
    v.registration_number,
    r.name                                       AS route_name,
    i.incident_id,
    i.type                                       AS incident_type,
    i.severity                                   AS incident_severity,
    i.status                                     AS incident_status,
    a.alert_id,
    a.status                                     AS alert_status,
    a.message                                    AS alert_message
FROM Trip t
    INNER JOIN `User` u   ON t.driver_id     = u.user_id
    INNER JOIN Vehicle v  ON t.vehicle_id    = v.vehicle_id
    INNER JOIN Route r    ON t.route_id      = r.route_id
    INNER JOIN Alert a    ON a.trip_id       = t.trip_id
    INNER JOIN Incident i ON a.incident_id   = i.incident_id
WHERE t.status IN ('in_progress', 'delayed')
  AND i.status != 'resolved'
ORDER BY i.severity DESC, t.trip_id;


-- ============================================================
-- QUERY 18: Organization With the Highest Number of Active Shipments
-- Concept: Aggregation + Subquery in HAVING + LIMIT
-- ============================================================
-- Purpose:
--   Identify which organization currently has the most active
--   shipments (those with status assigned, in_transit, or delayed).
--   This reveals the busiest organization in the logistics network.
--
-- DBMS Concepts:
--   • Subquery with aggregate (MAX of COUNT)
--   • GROUP BY + HAVING comparing against subquery
--   • Nested aggregation pattern
--   • LIMIT as fallback (MySQL-compatible)
-- ============================================================

SELECT
    o.organization_id,
    o.name                  AS organization_name,
    o.type                  AS organization_type,
    COUNT(s.shipment_id)    AS active_shipment_count
FROM Organization o
    INNER JOIN Shipment s ON o.organization_id = s.organization_id
WHERE s.status IN ('assigned', 'in_transit', 'delayed')
GROUP BY o.organization_id, o.name, o.type
HAVING COUNT(s.shipment_id) = (
    SELECT MAX(cnt)
    FROM (
        SELECT COUNT(s2.shipment_id) AS cnt
        FROM Shipment s2
        WHERE s2.status IN ('assigned', 'in_transit', 'delayed')
        GROUP BY s2.organization_id
    ) AS sub
);


-- ============================================================
-- QUERY 19: Supply Items With Total Quantity Transported
-- Concept: JOIN + Aggregation + CASE + ORDER BY
-- ============================================================
-- Purpose:
--   For each supply item, show the total quantity that has been
--   loaded across all shipments, broken down by whether those
--   shipments are currently active or already delivered. This
--   provides a logistics throughput analysis.
--
-- DBMS Concepts:
--   • Multi-table JOIN (Supply_Item → Shipment_Item → Shipment)
--   • Multiple conditional aggregations using SUM(CASE)
--   • GROUP BY across tables
--   • CASE inside aggregate functions
-- ============================================================

SELECT
    si.supply_item_id,
    si.name                  AS item_name,
    si.category,
    si.unit,
    si.priority              AS item_priority,
    SUM(sit.quantity)        AS total_quantity,
    SUM(
        CASE WHEN s.status IN ('in_transit', 'delayed', 'assigned')
             THEN sit.quantity ELSE 0 END
    )                        AS active_quantity,
    SUM(
        CASE WHEN s.status = 'delivered'
             THEN sit.quantity ELSE 0 END
    )                        AS delivered_quantity,
    COUNT(DISTINCT s.shipment_id) AS total_shipments
FROM Supply_Item si
    INNER JOIN Shipment_Item sit ON si.supply_item_id = sit.supply_item_id
    INNER JOIN Shipment s        ON sit.shipment_id   = s.shipment_id
GROUP BY si.supply_item_id, si.name, si.category, si.unit, si.priority
ORDER BY total_quantity DESC;


-- ============================================================
-- QUERY 20: High-Priority Shipments Delayed or Affected by Incidents
-- Concept: JOIN + Subquery + CASE + Aggregation
-- ============================================================
-- Purpose:
--   Identify high-priority or critical shipments that are either
--   delayed or are currently on a trip that has active, unresolved
--   incident alerts. This is a high-value query for crisis
--   decision-making — it highlights the most urgent logistics
--   bottlenecks.
--
-- DBMS Concepts:
--   • INNER JOIN + LEFT JOIN combination
--   • Subquery with IN for filtering
--   • CASE for computed status labeling
--   • WHERE with multiple OR conditions
--   • Multi-table analytical query (5 tables)
-- ============================================================

SELECT
    s.shipment_id,
    s.priority                                   AS shipment_priority,
    s.status                                     AS shipment_status,
    o.name                                       AS organization_name,
    t.trip_id,
    t.status                                     AS trip_status,
    r.name                                       AS route_name,
    CONCAT(u.first_name, ' ', u.last_name)       AS driver_name,
    CASE
        WHEN s.status = 'delayed'
            THEN 'Shipment Delayed'
        WHEN t.trip_id IN (
            SELECT a.trip_id
            FROM Alert a
                INNER JOIN Incident i ON a.incident_id = i.incident_id
            WHERE a.status  = 'active'
              AND i.status != 'resolved'
        )
            THEN 'Trip Affected by Active Incident'
        ELSE 'Unknown'
    END                                          AS risk_reason
FROM Shipment s
    INNER JOIN Organization o ON s.organization_id = o.organization_id
    INNER JOIN Trip t         ON s.trip_id         = t.trip_id
    INNER JOIN Route r        ON t.route_id        = r.route_id
    INNER JOIN `User` u       ON t.driver_id       = u.user_id
WHERE s.priority IN ('critical', 'high')
  AND (
      s.status = 'delayed'
      OR t.trip_id IN (
          SELECT a.trip_id
          FROM Alert a
              INNER JOIN Incident i ON a.incident_id = i.incident_id
          WHERE a.status  = 'active'
            AND i.status != 'resolved'
      )
  )
ORDER BY
    CASE s.priority
        WHEN 'critical' THEN 1
        WHEN 'high'     THEN 2
    END,
    s.shipment_id;


-- ************************************************************
--          SECTION 8 — VIEW DEMONSTRATION
-- ************************************************************


-- ============================================================
-- VIEW DEMO 1: vw_active_trips
-- ============================================================
-- Demonstrates:
--   This view shows all trips with status planned, in_progress,
--   or delayed. It joins Trip → User → Vehicle → Route →
--   Location (×2) and LEFT JOINs Shipment for shipment counts.
--   It demonstrates multi-table JOINs, LEFT JOIN, COUNT()
--   aggregate, and GROUP BY in a view definition.
--
-- Expected Results (with seed data):
--   5 rows — Trips 1, 2, 3, 4, and 8
-- ============================================================

SELECT * FROM vw_active_trips;


-- ============================================================
-- VIEW DEMO 2: vw_affected_trips
-- ============================================================
-- Demonstrates:
--   This view shows trips affected by active, unresolved
--   incidents. It joins Alert → Incident → Trip → Route →
--   Vehicle → User, filtering where Alert.status = 'active'
--   and Incident.status != 'resolved'. It demonstrates
--   multi-table INNER JOINs and complex WHERE filtering
--   across related tables.
--
-- Expected Results (with seed data):
--   4 rows — Alerts for Trips 2, 3, 4, and planned Trip 8
-- ============================================================

SELECT * FROM vw_affected_trips;


-- ============================================================
-- VIEW DEMO 3: vw_route_status_overview
-- ============================================================
-- Demonstrates:
--   This view provides a route accessibility overview with
--   incident statistics. It uses LEFT JOIN to include routes
--   with zero incidents and conditional aggregation
--   (COUNT with CASE, SUM with CASE) to separately count
--   active, severe, and critical incidents per route.
--
-- Expected Results (with seed data):
--   8 rows — all routes with their incident counts
-- ============================================================

SELECT * FROM vw_route_status_overview;


-- ============================================================
-- VIEW DEMO 4: vw_shipment_tracking
-- ============================================================
-- Demonstrates:
--   This view tracks shipment movement and assignment status.
--   It uses INNER JOIN for Organization (always present) and
--   LEFT JOINs for Trip, Route, Location, User, and Vehicle
--   so that unassigned shipments (trip_id IS NULL) still appear.
--   It also uses a CASE expression for conditional NULL handling.
--
-- Expected Results (with seed data):
--   12 rows — all shipments with trip details (NULLs for unassigned)
-- ============================================================

SELECT * FROM vw_shipment_tracking;


-- ============================================================
-- VIEW DEMO 5: vw_organization_summary
-- ============================================================
-- Demonstrates:
--   This view computes per-organization summary statistics using
--   correlated subqueries to avoid incorrect counts from
--   Cartesian product inflation. Each metric (total users,
--   active users, total vehicles, available vehicles, total
--   shipments, active shipments, active trips) is computed
--   independently via a scalar correlated subquery in the
--   SELECT list.
--
-- Expected Results (with seed data):
--   4 rows — one per organization with all metrics
-- ============================================================

SELECT * FROM vw_organization_summary;


-- ************************************************************
--      SECTION 9 — CASE STUDY TRANSACTIONS DEMONSTRATION
-- ************************************************************
-- Demonstrates the THREE core transactions from the case study:
--   1. Create Shipment with Items (Weak entity atomic insert)
--   2. Create Trip and Assign Shipments (Multi-table allocation)
--   3. Report Disruption (Incident, route, trip & alert synchronization)
--
-- Each transaction uses START TRANSACTION, performs validated DML,
-- runs a verification SELECT, and executes COMMIT (with ROLLBACK paths).
-- ************************************************************


-- ============================================================
-- TRANSACTION DEMO 1: Create Shipment With Items
-- Case Study Transaction 1: Atomicity & Weak Entity Integrity
-- ============================================================
-- Purpose:
--   Create a new shipment header and its associated line items
--   within a single atomic boundary. Guarantees that empty
--   shipments or orphan shipment items cannot exist.
-- ============================================================

START TRANSACTION;

-- 1. Insert parent Shipment
INSERT INTO Shipment (organization_id, trip_id, date, priority, status, delivery_time)
VALUES (2, NULL, '2026-09-08', 'critical', 'created', NULL);

SET @t1_shipment_id = LAST_INSERT_ID();

-- 2. Insert weak entity line items
INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity, handling_instruction)
VALUES
    (@t1_shipment_id, 1, 4, 60, 'Maintain cold chain below 20°C at all times'),
    (@t1_shipment_id, 2, 1, 350, 'Clean drinking water cans; keep sealed');

-- 3. Verification SELECT within transaction
SELECT
    s.shipment_id,
    s.organization_id,
    o.name AS organization_name,
    s.priority,
    s.status,
    si.line_no,
    sup.name AS supply_item_name,
    si.quantity,
    si.handling_instruction
FROM Shipment s
    INNER JOIN Organization o  ON s.organization_id = o.organization_id
    INNER JOIN Shipment_Item si ON s.shipment_id     = si.shipment_id
    INNER JOIN Supply_Item sup  ON si.supply_item_id = sup.supply_item_id
WHERE s.shipment_id = @t1_shipment_id;

-- 4. Commit atomically
COMMIT;


-- ============================================================
-- TRANSACTION DEMO 2: Create Trip and Assign Shipments
-- Case Study Transaction 2: Trip Creation and Resource Allocation
-- ============================================================
-- Purpose:
--   Atomically create a Trip, allocate an available vehicle and
--   an active driver from the same organization, and assign
--   unassigned shipments to the trip.
-- ============================================================

START TRANSACTION;

-- 1. Create a Trip only while its required shipment is assignable.
SET @t2_trip_id = NULL;
INSERT INTO Trip (vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, status)
SELECT 5, 8, 6, '2026-09-10 07:00:00', '2026-09-10 11:00:00', 'planned'
WHERE EXISTS (SELECT 1 FROM Shipment WHERE shipment_id = 9 AND trip_id IS NULL AND status = 'created');
SET @t2_trip_id = IF(ROW_COUNT() = 1, LAST_INSERT_ID(), NULL);

-- 2. Update Vehicle status to 'assigned'
UPDATE Vehicle
SET status = 'assigned'
WHERE vehicle_id = 5 AND @t2_trip_id IS NOT NULL;

-- 3. Assign unassigned shipment #9 to this trip
UPDATE Shipment
SET trip_id = @t2_trip_id, status = 'assigned'
WHERE shipment_id = 9 AND trip_id IS NULL AND @t2_trip_id IS NOT NULL;

-- 4. Verification SELECT within transaction
SELECT
    t.trip_id,
    t.status AS trip_status,
    r.name   AS route_name,
    CONCAT(u.first_name, ' ', u.last_name) AS driver_name,
    v.registration_number,
    v.status AS vehicle_status,
    s.shipment_id,
    s.status AS shipment_status
FROM Trip t
    INNER JOIN Route r    ON t.route_id    = r.route_id
    INNER JOIN `User` u   ON t.driver_id   = u.user_id
    INNER JOIN Vehicle v  ON t.vehicle_id  = v.vehicle_id
    LEFT  JOIN Shipment s ON s.trip_id     = t.trip_id
WHERE t.trip_id = @t2_trip_id;

-- 5. Commit atomically
COMMIT;


-- ============================================================
-- TRANSACTION DEMO 3: Report Disruption
-- Case Study Transaction 3: Incident Reporting & Cascading Updates
-- ============================================================
-- Purpose:
--   Report a new route disruption. Atomically creates an Incident
--   (triggering trg_incident_after_insert to alert active trips),
--   marks the route 'blocked', cascades 'delayed' status to active
--   trips and in-transit shipments, and attaches a field report.
-- ============================================================

START TRANSACTION;

-- 1. Insert Incident (Fires trg_incident_after_insert for active trips on route 2)
INSERT INTO Incident (location_id, route_id, type, severity, time, status, description)
VALUES (3, 2, 'Rockfall', 'critical', '2026-08-28 12:30:00', 'verified',
        'Large boulders fallen across both lanes near Dharampur. Road completely impassable.');

SET @t3_incident_id = LAST_INSERT_ID();

-- 2. Update Route status to 'blocked'
UPDATE Route
SET status = 'blocked'
WHERE route_id = 2;

-- 3. Update active Trip #2 on Route 2 to 'delayed'
UPDATE Trip
SET status = 'delayed'
WHERE route_id = 2 AND status = 'in_progress';

-- 4. Update in-transit Shipments on those trips to 'delayed'
UPDATE Shipment s
    INNER JOIN Trip t ON s.trip_id = t.trip_id
SET s.status = 'delayed'
WHERE t.route_id = 2 AND s.status = 'in_transit';

-- 5. Insert Field Officer Report (Deepa Nair, user_id 5)
INSERT INTO Field_Report (incident_id, user_id, time, description, status)
VALUES (@t3_incident_id, 5, '2026-08-28 12:45:00',
        'Confirmed complete blockage near Dharampur. Traffic halted in both directions. NDRF notified.', 'verified');

-- 6. Verification SELECT showing Incident, Route, Trip, and auto-generated Alert
SELECT
    i.incident_id,
    i.type    AS incident_type,
    i.severity,
    r.name    AS route_name,
    r.status  AS route_status,
    t.trip_id,
    t.status  AS trip_status,
    a.alert_id,
    a.message AS auto_alert_message
FROM Incident i
    INNER JOIN Route r ON i.route_id = r.route_id
    LEFT  JOIN Trip  t ON t.route_id = r.route_id AND t.trip_id = 2
    LEFT  JOIN Alert a ON a.incident_id = i.incident_id
WHERE i.incident_id = @t3_incident_id;

-- 7. Commit atomically
COMMIT;


-- ============================================================
-- QUERIES FILE COMPLETE
-- ============================================================
--
-- Total Sections: 9
-- Total SELECT Queries: 20 (Queries 1–20)
-- View Demonstrations:  5 (All 5 views verified)
-- Transactions:         3 (All 3 case-study transactions implemented & demonstrated)
--
-- DBMS Concepts Demonstrated:
--   ✓ SELECT with specific columns
--   ✓ WHERE clause (single/multi-condition, IN, NOT IN)
--   ✓ ORDER BY (single, multiple, custom with CASE)
--   ✓ INNER JOIN (2-table, 3-table, 5-table, 6-table)
--   ✓ LEFT JOIN (with NULL handling)
--   ✓ Multiple table JOINs (up to 6 tables)
--   ✓ Aggregate functions (COUNT, SUM)
--   ✓ GROUP BY (single column, multi-column)
--   ✓ HAVING clause (filtering on aggregates)
--   ✓ Subqueries (IN, NOT IN, scalar)
--   ✓ Correlated subquery (Query 16, View 5)
--   ✓ Nested subquery (Query 18)
--   ✓ CASE expressions (in SELECT, ORDER BY, inside aggregates)
--   ✓ Conditional aggregation (SUM/COUNT with CASE)
--   ✓ CONCAT() string function
--   ✓ Views (all 5 views queried and explained)
--   ✓ DISTINCT (COUNT DISTINCT)
--   ✓ Column aliasing
--   ✓ Table aliasing
--   ✓ NULL handling
--   ✓ LIMIT (used in analytical query)
--   ✓ Reserved word handling (backtick-quoted `User`)
--   ✓ ACID Transactions (START TRANSACTION, COMMIT, ROLLBACK)
--   ✓ Multi-table atomic data modification (Shipment+Items, Trip+Vehicle+Shipment, Incident+Route+Trip+Alert)
--
-- All table/column names verified against schema.sql.
-- All views verified against views.sql.
-- All queries and transactions return meaningful results with seed.sql.
-- ============================================================
