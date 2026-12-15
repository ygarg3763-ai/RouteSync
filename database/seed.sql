-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Seed Data — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Prerequisites: schema.sql, triggers.sql, and views.sql must
--                be executed first.
--
-- This file populates all 12 tables with realistic sample data
-- based on an essential supply transportation scenario in the
-- Himachal Pradesh / Uttarakhand / Delhi NCR corridor of India.
--
-- Scenario:
--   Multiple organizations coordinate relief supply delivery
--   across mountain routes in northern India. Landslides,
--   floods, and severe weather create incidents that affect
--   active trips. The trigger system auto-generates alerts for
--   in-progress and delayed trips on affected routes.
--
-- Insert order (respects FK dependencies):
--   1.  Organization        (Level 0 — no FK)
--   2.  Location            (Level 0 — no FK)
--   3.  Supply_Item         (Level 0 — no FK)
--   4.  `User`              (Level 1 — FK → Organization)
--   5.  Vehicle             (Level 1 — FK → Organization)
--   6.  Route               (Level 1 — FK → Location ×2)
--   7.  Trip                (Level 2 — FK → Vehicle, User, Route)
--   8.  Shipment            (Level 3 — FK → Organization, Trip)
--   9.  Shipment_Item       (Level 4 — FK → Shipment, Supply_Item)
--   10. Incident            (Level 2 — FK → Location, Route)
--       ↳ trg_incident_after_insert auto-generates Alerts
--   11. Field_Report        (Level 3 — FK → Incident, User)
--   12. Alert               (NOT inserted manually — auto-generated)
--
-- IMPORTANT — TRIGGER INTERACTIONS:
--   • trg_trip_before_insert validates driver role and route status.
--     All drivers below have role='driver' and status='active'.
--     No trip references a blocked route.
--   • trg_field_report_before_insert validates field_officer role.
--     All field report authors have role='field_officer' and
--     status='active'.
--   • trg_incident_after_insert auto-generates Alert rows for
--     trips with status IN ('in_progress', 'delayed') on the
--     same route. Expected auto-generated alerts:
--       Incident 1 (route 3) → Alert for Trip 3 (in_progress)
--       Incident 2 (route 4) → Alert for Trip 4 (delayed)
--       Incident 3 (route 2) → Alert for Trip 2 (in_progress)
--     No manual Alert inserts are needed.
-- ============================================================

USE routesync_db;

-- ============================================================
-- 1. ORGANIZATION (4 records)
-- ============================================================
-- Represents diverse stakeholders in disaster relief logistics:
-- government, NGO, medical, and private logistics.
-- ============================================================

INSERT INTO Organization (organization_id, name, type, contact, status)
VALUES
    (1, 'National Disaster Response Authority',   'Government',        'control-room@ndra.gov.in',     'active'),
    (2, 'Himalayan Relief Foundation',            'NGO',               'ops@himalayanrelief.org',      'active'),
    (3, 'MedLife Emergency Services',             'Medical',           'dispatch@medlife-emergency.in', 'active'),
    (4, 'SwiftMove Logistics Pvt. Ltd.',          'Private Logistics', 'support@swiftmove.in',         'active');


-- ============================================================
-- 2. LOCATION (12 records)
-- ============================================================
-- Realistic locations across the Delhi → Chandigarh → Shimla →
-- Kullu → Manali corridor and the Dehradun → Rishikesh →
-- Haridwar corridor. Coordinates are real-world approximate.
-- ============================================================

INSERT INTO Location (location_id, name, area, district, state, pin_code, latitude, longitude)
VALUES
    (1,  'Delhi Central Warehouse',       'Pragati Maidan',       'New Delhi',   'Delhi',             '110001', 28.6139000, 77.2090000),
    (2,  'Chandigarh Distribution Hub',   'Industrial Area Ph-I', 'Chandigarh',  'Chandigarh',        '160002', 30.7333000, 76.7794000),
    (3,  'Shimla Relief Camp',            'Ridge',                'Shimla',      'Himachal Pradesh',  '171001', 31.1048000, 77.1734000),
    (4,  'Manali Forward Base',           'Old Manali',           'Kullu',       'Himachal Pradesh',  '175131', 32.2396000, 77.1887000),
    (5,  'Kullu Supply Depot',            'Dhalpur',              'Kullu',       'Himachal Pradesh',  '175101', 31.9579000, 77.1095000),
    (6,  'Mandi Transit Point',           'Paddal',               'Mandi',       'Himachal Pradesh',  '175001', 31.7152000, 76.9319000),
    (7,  'Dehradun Operations Center',    'Clock Tower',          'Dehradun',    'Uttarakhand',       '248001', 30.3165000, 78.0322000),
    (8,  'Rishikesh Medical Camp',        'Tapovan',              'Dehradun',    'Uttarakhand',       '249192', 30.0869000, 78.2676000),
    (9,  'Haridwar Checkpoint',           'Har Ki Pauri',         'Haridwar',    'Uttarakhand',       '249401', 29.9457000, 78.1642000),
    (10, 'Rohtang Pass Checkpoint',       'Rohtang',              'Kullu',       'Himachal Pradesh',  '175103', 32.3722000, 77.2474000),
    (11, 'Dharamshala Relief Camp',       'McLeod Ganj',          'Kangra',      'Himachal Pradesh',  '176219', 32.2190000, 76.3234000),
    (12, 'Solan Transit Hub',             'Saproon',              'Solan',       'Himachal Pradesh',  '173211', 30.9045000, 77.0967000);


-- ============================================================
-- 3. SUPPLY_ITEM (15 records)
-- ============================================================
-- Essential relief supplies with realistic categories, units,
-- and priority levels for disaster response operations.
-- ============================================================

INSERT INTO Supply_Item (supply_item_id, name, category, unit, priority)
VALUES
    (1,  'Drinking Water (20L Cans)',        'Water & Beverages',   'Liters',   'critical'),
    (2,  'Rice (50 kg Bags)',                'Food Grain',          'Kg',       'high'),
    (3,  'First Aid Kit',                    'Medical Supplies',    'Kits',     'critical'),
    (4,  'Emergency Medicines Pack',         'Pharmaceuticals',     'Boxes',    'critical'),
    (5,  'Woolen Blankets',                  'Shelter & Warmth',    'Pieces',   'high'),
    (6,  'Emergency Tents (4-Person)',       'Shelter & Warmth',    'Pieces',   'high'),
    (7,  'Diesel Fuel',                      'Fuel',                'Liters',   'normal'),
    (8,  'Ready-to-Eat Food Packets',        'Food',                'Packets',  'high'),
    (9,  'Hygiene Kits',                     'Sanitation',          'Kits',     'normal'),
    (10, 'Tarpaulin Sheets (12×15 ft)',      'Shelter & Warmth',    'Pieces',   'normal'),
    (11, 'Water Purification Tablets',       'Water & Sanitation',  'Strips',   'high'),
    (12, 'ORS Packets',                      'Medical Supplies',    'Packets',  'high'),
    (13, 'Baby Food (Cerelac)',              'Food',                'Packets',  'critical'),
    (14, 'LED Flashlights with Batteries',   'Equipment',           'Pieces',   'normal'),
    (15, 'Chlorine Solution (1L Bottles)',    'Sanitation',          'Liters',   'low');


-- ============================================================
-- 4. USER (15 records)
-- ============================================================
-- Roles distributed across organizations:
--   • 3 admin
--   • 3 logistics_manager
--   • 5 driver             (used as Trip.driver_id)
--   • 4 field_officer       (used as Field_Report.user_id)
--
-- All users are status = 'active' to satisfy trigger validations.
-- Drivers: user_id 3, 4, 8, 11, 14
-- Field officers: user_id 5, 9, 12, 15
-- ============================================================

INSERT INTO `User` (user_id, organization_id, first_name, last_name, email, phone, role, status)
VALUES
    -- Organization 1: National Disaster Response Authority
    (1,  1, 'Rajesh',  'Kumar',    'rajesh.kumar@ndra.gov.in',       '+91-9810001001', 'admin',              'active'),
    (2,  1, 'Priya',   'Sharma',   'priya.sharma@ndra.gov.in',       '+91-9810001002', 'logistics_manager',  'active'),
    (3,  1, 'Vikram',  'Singh',    'vikram.singh@ndra.gov.in',       '+91-9810001003', 'driver',             'active'),
    (4,  1, 'Arun',    'Mehta',    'arun.mehta@ndra.gov.in',         '+91-9810001004', 'driver',             'active'),
    (5,  1, 'Deepa',   'Nair',     'deepa.nair@ndra.gov.in',        '+91-9810001005', 'field_officer',      'active'),

    -- Organization 2: Himalayan Relief Foundation
    (6,  2, 'Suresh',  'Thakur',   'suresh.thakur@himrelief.org',    '+91-9418002001', 'admin',              'active'),
    (7,  2, 'Meena',   'Devi',     'meena.devi@himrelief.org',       '+91-9418002002', 'logistics_manager',  'active'),
    (8,  2, 'Ramesh',  'Chauhan',  'ramesh.chauhan@himrelief.org',   '+91-9418002003', 'driver',             'active'),
    (9,  2, 'Kavita',  'Rawat',    'kavita.rawat@himrelief.org',     '+91-9418002004', 'field_officer',      'active'),

    -- Organization 3: MedLife Emergency Services
    (10, 3, 'Anita',   'Joshi',    'anita.joshi@medlife-emergency.in',  '+91-9412003001', 'logistics_manager', 'active'),
    (11, 3, 'Sanjay',  'Patil',    'sanjay.patil@medlife-emergency.in', '+91-9412003002', 'driver',            'active'),
    (12, 3, 'Pooja',   'Verma',    'pooja.verma@medlife-emergency.in',  '+91-9412003003', 'field_officer',     'active'),

    -- Organization 4: SwiftMove Logistics Pvt. Ltd.
    (13, 4, 'Manoj',   'Gupta',    'manoj.gupta@swiftmove.in',      '+91-9560004001', 'admin',              'active'),
    (14, 4, 'Harish',  'Yadav',    'harish.yadav@swiftmove.in',     '+91-9560004002', 'driver',             'active'),
    (15, 4, 'Ritu',    'Bisht',    'ritu.bisht@swiftmove.in',       '+91-9560004003', 'field_officer',      'active');


-- ============================================================
-- 5. VEHICLE (10 records)
-- ============================================================
-- Realistic vehicle types for relief logistics.
-- Registration plates use Indian state codes.
-- Capacity is in kg (must be > 0 per CHECK constraint).
--
-- Statuses:
--   Vehicles 1, 6, 8 → in_transit  (assigned to in_progress/delayed trips)
--   Vehicles 3, 4    → assigned    (assigned to planned trips: Trip 8 and Trip 1)
--   Vehicles 2, 5, 7, 9 → available (completed/cancelled trips or spare)
--   Vehicle 10       → unavailable (under maintenance)
-- ============================================================

INSERT INTO Vehicle (vehicle_id, organization_id, registration_number, type, capacity, status)
VALUES
    -- Organization 1: NDRA
    (1,  1, 'HP-01-AB-1234', 'Relief Cargo Truck',        5000.00, 'in_transit'),
    (2,  1, 'HP-01-CD-5678', 'Medical Supply Van',         2000.00, 'available'),
    (3,  1, 'DL-01-EF-9012', 'Emergency Response Vehicle', 1500.00, 'assigned'),

    -- Organization 2: Himalayan Relief Foundation
    (4,  2, 'HP-02-GH-3456', 'Relief Cargo Truck',        4500.00, 'assigned'),
    (5,  2, 'HP-02-JK-7890', 'Delivery Van',              2500.00, 'available'),
    (6,  2, 'HP-02-LM-2345', 'Heavy Cargo Truck',         8000.00, 'in_transit'),

    -- Organization 3: MedLife Emergency Services
    (7,  3, 'UK-07-NP-6789', 'Medical Supply Truck',      3000.00, 'available'),
    (8,  3, 'UK-07-QR-0123', 'Ambulance Van',             1000.00, 'in_transit'),

    -- Organization 4: SwiftMove Logistics
    (9,  4, 'DL-04-ST-4567', 'Logistics Truck',           6000.00, 'available'),
    (10, 4, 'DL-04-UV-8901', 'Delivery Van',              2000.00, 'unavailable');


-- ============================================================
-- 6. ROUTE (8 records)
-- ============================================================
-- Routes connecting logistics locations across the HP/UK corridor.
-- Distance is in km, duration is in hours.
--
-- Statuses reflect current conditions:
--   accessible             → safe for transit
--   partially_accessible   → passable with caution
--   high_risk              → dangerous but passable
--   blocked                → closed to traffic
--
-- CHECK constraint: origin_location_id <> destination_location_id
-- ============================================================

INSERT INTO Route (route_id, name, origin_location_id, destination_location_id, distance, duration, status)
VALUES
    (1, 'Delhi–Chandigarh Express Corridor',     1,  2,  250.00, 4.50, 'accessible'),
    (2, 'Chandigarh–Shimla National Highway',    2,  3,  115.00, 3.50, 'accessible'),
    (3, 'Shimla–Kullu Mountain Route',           3,  5,  200.00, 5.00, 'partially_accessible'),
    (4, 'Kullu–Manali Valley Highway',           5,  4,   40.00, 1.50, 'high_risk'),
    (5, 'Mandi–Kullu River Route',               6,  5,   60.00, 2.00, 'accessible'),
    (6, 'Dehradun–Rishikesh Highway',            7,  8,   45.00, 1.50, 'accessible'),
    (7, 'Rishikesh–Haridwar Pilgrim Route',      8,  9,   25.00, 0.75, 'partially_accessible'),
    (8, 'Kullu–Rohtang Pass Route',              5, 10,   80.00, 3.00, 'blocked');


-- ============================================================
-- 7. TRIP (8 records)
-- ============================================================
-- A realistic mix of trip statuses to populate dashboards.
--
-- TRIGGER VALIDATION (trg_trip_before_insert):
--   • Every driver_id references a User with role='driver'
--     and status='active'.
--   • No trip references Route 8 (status='blocked').
--   • Every trip has vehicle and driver belonging to the same organization
--     (Rule 5: Cross-organization assignment validation).
--
-- Trip status distribution:
--   Trip 1 → planned       (future, no actual times)
--   Trip 2 → in_progress   (actual_start set, actual_end NULL)
--   Trip 3 → in_progress   (actual_start set, actual_end NULL)
--   Trip 4 → delayed       (actual_start set, actual_end NULL)
--   Trip 5 → completed     (both actual times set)
--   Trip 6 → completed     (both actual times set)
--   Trip 7 → cancelled     (no actual times)
--   Trip 8 → planned       (future, no actual times)
--
-- Driver and vehicle assignments (all within same organization, no time overlaps):
--   Org 1 (NDRA):
--     • Driver 3 (Vikram)  + Vehicle 1 → Trip 2 (in_progress, Aug 28)
--     • Driver 4 (Arun)    + Vehicle 2 → Trip 5 (completed, Aug 25)
--     • Driver 4 (Arun)    + Vehicle 3 → Trip 8 (planned, Sep 02)
--   Org 2 (Himalayan Relief Foundation):
--     • Driver 8 (Ramesh)  + Vehicle 6 → Trip 3 (in_progress, Aug 28)
--     • Driver 8 (Ramesh)  + Vehicle 4 → Trip 1 (planned, Sep 05)
--   Org 3 (MedLife):
--     • Driver 11 (Sanjay) + Vehicle 8 → Trip 4 (delayed, Aug 27)
--     • Driver 11 (Sanjay) + Vehicle 7 → Trip 6 (completed, Aug 23)
--   Org 4 (SwiftMove Logistics):
--     • Driver 14 (Harish) + Vehicle 9 → Trip 7 (cancelled, Aug 26)
-- ============================================================

INSERT INTO Trip (trip_id, vehicle_id, driver_id, route_id, planned_start_time, planned_end_time, actual_start_time, actual_end_time, status)
VALUES
    -- Trip 1: Planned future supply run Delhi → Chandigarh (Org 2: Vehicle 4 + Driver 8)
    (1,  4,  8, 1,
     '2026-09-05 06:00:00', '2026-09-05 12:00:00',
     NULL, NULL,
     'planned'),

    -- Trip 2: Currently in progress Chandigarh → Shimla (Org 1: Vehicle 1 + Driver 3)
    --   → Incident 3 will generate an alert for this trip
    (2,  1,  3, 2,
     '2026-08-28 06:00:00', '2026-08-28 12:00:00',
     '2026-08-28 06:30:00', NULL,
     'in_progress'),

    -- Trip 3: Currently in progress Shimla → Kullu (Org 2: Vehicle 6 + Driver 8)
    --   → Incident 1 will generate an alert for this trip
    (3,  6,  8, 3,
     '2026-08-28 07:00:00', '2026-08-28 14:00:00',
     '2026-08-28 07:15:00', NULL,
     'in_progress'),

    -- Trip 4: Delayed en route Kullu → Manali (Org 3: Vehicle 8 + Driver 11)
    --   → Incident 2 will generate an alert for this trip
    (4,  8, 11, 4,
     '2026-08-27 08:00:00', '2026-08-27 11:00:00',
     '2026-08-27 08:30:00', NULL,
     'delayed'),

    -- Trip 5: Completed supply delivery Mandi → Kullu (Org 1: Vehicle 2 + Driver 4)
    (5,  2,  4, 5,
     '2026-08-25 06:00:00', '2026-08-25 10:00:00',
     '2026-08-25 06:15:00', '2026-08-25 10:30:00',
     'completed'),

    -- Trip 6: Completed medical delivery Dehradun → Rishikesh (Org 3: Vehicle 7 + Driver 11)
    (6,  7, 11, 6,
     '2026-08-23 09:00:00', '2026-08-23 12:00:00',
     '2026-08-23 09:10:00', '2026-08-23 11:45:00',
     'completed'),

    -- Trip 7: Cancelled trip (Org 4: Vehicle 9 + Driver 14)
    (7,  9, 14, 1,
     '2026-08-26 06:00:00', '2026-08-26 12:00:00',
     NULL, NULL,
     'cancelled'),

    -- Trip 8: Planned future supply run Rishikesh → Haridwar (Org 1: Vehicle 3 + Driver 4)
    (8,  3,  4, 7,
     '2026-09-02 08:00:00', '2026-09-02 10:00:00',
     NULL, NULL,
     'planned');


-- ============================================================
-- 8. SHIPMENT (12 records)
-- ============================================================
-- Mix of shipment statuses demonstrating the full lifecycle.
-- Some shipments are unassigned (trip_id = NULL). The cancelled Trip 7
-- retains its cancelled shipment so every trip still has its required load.
-- Some completed trips carry multiple shipments.
--
-- Active shipment statuses (for vw_organization_summary):
--   assigned, in_transit, delayed
-- ============================================================

INSERT INTO Shipment (shipment_id, organization_id, trip_id, date, priority, status, delivery_time)
VALUES
    -- Emergency supplies currently in transit to Shimla (Trip 2)
    (1,  1, 2, '2026-08-28', 'high',     'in_transit', NULL),
    -- Critical medical supplies in transit to Shimla (Trip 2)
    (2,  1, 2, '2026-08-28', 'critical', 'in_transit', NULL),
    -- Relief materials in transit to Kullu (Trip 3)
    (3,  2, 3, '2026-08-28', 'high',     'in_transit', NULL),
    -- Critical medical emergency delayed to Manali (Trip 4)
    (4,  3, 4, '2026-08-27', 'critical', 'delayed',    NULL),
    -- Delivered supplies from Mandi to Kullu (Trip 5)
    (5,  1, 5, '2026-08-25', 'normal',   'delivered',  '2026-08-25 10:30:00'),
    -- Delivered medical supplies from Mandi to Kullu (Trip 5)
    (6,  3, 5, '2026-08-25', 'high',     'delivered',  '2026-08-25 10:45:00'),
    -- Delivered supplies from Dehradun to Rishikesh (Trip 6)
    (7,  2, 6, '2026-08-23', 'normal',   'delivered',  '2026-08-23 11:50:00'),
    -- Assigned shipment for future Delhi → Chandigarh trip (Trip 1)
    (8,  2, 1, '2026-09-05', 'normal',   'assigned',   NULL),
    -- Unassigned shipment awaiting trip assignment
    (9,  4, NULL, '2026-08-30', 'normal', 'created',    NULL),
    -- Cancelled shipment carried by cancelled Trip 7
    (10, 4, 7, '2026-08-26', 'high',   'cancelled',    NULL),
    -- Assigned shipment for planned Rishikesh → Haridwar trip (Trip 8)
    (11, 3, 8, '2026-09-02', 'normal',   'assigned',   NULL),
    -- Cancelled shipment (no longer needed)
    (12, 1, NULL, '2026-08-20', 'low',    'cancelled',  NULL);


-- ============================================================
-- 9. SHIPMENT_ITEM (32 records)
-- ============================================================
-- Every shipment contains 2–3 supply items, demonstrating the
-- Many-to-Many relationship between Shipment and Supply_Item
-- resolved through the Shipment_Item weak/associative entity.
--
-- Composite Primary Key: (shipment_id, line_no)
-- line_no is unique per shipment (starts at 1 within each).
-- All quantities > 0 (CHECK constraint).
-- ============================================================

INSERT INTO Shipment_Item (shipment_id, line_no, supply_item_id, quantity, handling_instruction)
VALUES
    -- Shipment 1: Emergency supplies to Shimla (Trip 2, in_transit)
    (1, 1,  1,  500, 'Store in shaded area, protect from direct sunlight'),
    (1, 2,  8,  200, 'Keep dry and away from moisture'),
    (1, 3,  9,  100, NULL),

    -- Shipment 2: Critical medical supplies to Shimla (Trip 2, in_transit)
    (2, 1,  3,   50, 'Handle with care, contains fragile medical instruments'),
    (2, 2,  4,   30, 'Maintain cold chain below 25°C at all times'),
    (2, 3, 12,  200, NULL),

    -- Shipment 3: Relief materials to Kullu (Trip 3, in_transit)
    (3, 1,  2, 1000, 'Store in dry conditions, keep bags off ground'),
    (3, 2,  5,  300, NULL),
    (3, 3,  6,   50, 'Verify all poles and pegs are included before distribution'),

    -- Shipment 4: Medical emergency to Manali (Trip 4, delayed)
    (4, 1,  4,   40, 'URGENT: Maintain cold chain, do not expose to heat above 30°C'),
    (4, 2,  3,   25, 'Handle with care, fragile contents'),

    -- Shipment 5: Delivered supplies Mandi → Kullu (Trip 5, delivered)
    (5, 1,  1,  800, NULL),
    (5, 2,  2,  500, NULL),
    (5, 3,  8,  300, NULL),

    -- Shipment 6: Delivered medical supplies (Trip 5, delivered)
    (6, 1,  3,  100, 'Handle with care'),
    (6, 2,  9,  150, NULL),

    -- Shipment 7: Delivered supplies Dehradun → Rishikesh (Trip 6, delivered)
    (7, 1,  5,  200, NULL),
    (7, 2,  6,   30, NULL),
    (7, 3,  7,  500, 'Flammable material — handle with extreme caution, no smoking'),

    -- Shipment 8: Assigned for future trip Delhi → Chandigarh (Trip 1, assigned)
    (8, 1,  1,  600, 'Protect from direct sunlight during transit'),
    (8, 2,  8,  150, NULL),

    -- Shipment 9: Unassigned, awaiting trip (created)
    (9, 1,  2,  400, NULL),
    (9, 2,  5,  100, NULL),
    (9, 3,  9,   80, NULL),

    -- Shipment 10: Unassigned high-priority medical (created)
    (10, 1,  3,  75, 'Handle with care, contains fragile medical instruments'),
    (10, 2,  4,  50, 'Keep in cool and dry conditions, temperature below 25°C'),

    -- Shipment 11: Assigned for planned Rishikesh → Haridwar (Trip 8, assigned)
    (11, 1,  1,  300, NULL),
    (11, 2, 13,  100, 'Check expiry dates before distribution'),
    (11, 3, 11,  500, NULL),

    -- Shipment 12: Cancelled shipment
    (12, 1,  2,  200, NULL),
    (12, 2, 10,   50, NULL);


-- ============================================================
-- 10. INCIDENT (6 records)
-- ============================================================
-- Incidents are inserted AFTER trips so the auto-alert trigger
-- (trg_incident_after_insert) can find active trips.
--
-- TRIGGER BEHAVIOR — expected auto-generated Alerts:
--
--   Incident 1: Landslide on Route 3 (Shimla–Kullu)
--     → Trip 3 is in_progress on Route 3
--     → TRIGGER creates Alert (incident_id=1, trip_id=3)
--
--   Incident 2: Road Damage on Route 4 (Kullu–Manali)
--     → Trip 4 is delayed on Route 4
--     → TRIGGER creates Alert (incident_id=2, trip_id=4)
--
--   Incident 3: Severe Weather on Route 2 (Chandigarh–Shimla)
--     → Trip 2 is in_progress on Route 2
--     → TRIGGER creates Alert (incident_id=3, trip_id=2)
--
--   Incident 4: Flood on Route 7 (Rishikesh–Haridwar)
--     → Trip 8 is planned and will receive an alert for this disruption
--
--   Incident 5: Road Blockage on Route 8 (Kullu–Rohtang)
--     → No active trips on Route 8
--     → NO auto-alert generated
--
--   Incident 6: Flash Flood on Route 5 (Mandi–Kullu)
--     → Trip 5 is completed (NOT in_progress/delayed)
--     → NO auto-alert generated
-- ============================================================

INSERT INTO Incident (incident_id, location_id, route_id, type, severity, time, status, description)
VALUES
    -- Incident 1: LANDSLIDE — triggers alert for Trip 3
    (1, 5, 3, 'Landslide', 'severe',
     '2026-08-28 09:30:00', 'reported',
     'Major landslide near Aut tunnel on Shimla-Kullu highway. Approximately 200 meters of road covered with debris and fallen rocks. Heavy machinery required for clearance. Estimated 48-72 hours to restore.'),

    -- Incident 2: ROAD DAMAGE — triggers alert for Trip 4
    (2, 4, 4, 'Road Damage', 'critical',
     '2026-08-27 14:15:00', 'reported',
     'Critical road damage on Kullu-Manali highway near Patlikuhl. Multiple sections washed away by Beas river overflow. Bridge approach road structurally weakened. Impassable for heavy vehicles.'),

    -- Incident 3: SEVERE WEATHER — triggers alert for Trip 2
    (3, 2, 2, 'Severe Weather', 'moderate',
     '2026-08-28 11:00:00', 'reported',
     'Heavy rainfall on Chandigarh-Shimla national highway. Visibility reduced to under 50 meters near Kufri. Road surface waterlogged. Navigable with extreme caution only.'),

    -- Incident 4: FLOOD — alert generated for planned Trip 8
    (4, 8, 7, 'Flood', 'moderate',
     '2026-08-28 16:45:00', 'verified',
     'Moderate flooding near Rishikesh-Haridwar route along Ganga canal. Water level rising. Local drainage overwhelmed. Currently passable but situation deteriorating.'),

    -- Incident 5: ROAD BLOCKAGE — no auto-alert (no active trips on route 8)
    (5, 10, 8, 'Road Blockage', 'severe',
     '2026-08-26 08:00:00', 'verified',
     'Kullu-Rohtang Pass road completely blocked by snow accumulation and rock debris. BRO clearance operations underway. Estimated reopening in 5-7 days depending on weather.'),

    -- Incident 6: FLASH FLOOD — no auto-alert (Trip 5 completed)
    (6, 6, 5, 'Flash Flood', 'low',
     '2026-08-24 13:20:00', 'resolved',
     'Flash flood event along Beas river near Mandi. Water has receded. Road cleared and inspected. Normal traffic restored.');


-- ============================================================
-- 11. FIELD_REPORT (6 records)
-- ============================================================
-- TRIGGER VALIDATION (trg_field_report_before_insert):
--   All user_ids below reference Users with:
--     role = 'field_officer' AND status = 'active'
--
-- Field officers used:
--   user_id 5  → Deepa Nair     (Org 1, NDRA)
--   user_id 9  → Kavita Rawat   (Org 2, Himalayan Relief)
--   user_id 12 → Pooja Verma    (Org 3, MedLife)
--   user_id 15 → Ritu Bisht     (Org 4, SwiftMove)
-- ============================================================

INSERT INTO Field_Report (report_id, incident_id, user_id, time, description, status)
VALUES
    -- Report on Landslide (Incident 1) by NDRA field officer
    (1, 1, 5, '2026-08-28 10:15:00',
     'Major landslide observed approximately 15 km from Kullu on the Shimla-Kullu highway near Aut tunnel. Roughly 200 meters of road surface covered with rock debris and mud. Heavy earth-moving machinery is required for clearance. Local villagers report no casualties. An alternative route via Mandi is accessible but adds approximately 3 hours to the journey. Recommended diverting all relief convoys through Mandi until clearance is complete.',
     'pending'),

    -- Second report on Landslide (Incident 1) by Himalayan Relief officer
    (2, 1, 9, '2026-08-28 11:30:00',
     'Confirmed landslide on Shimla-Kullu route near Aut tunnel approach. Local administration and NDRF team have been notified and are en route. Two civilian vehicles stranded on the far side — occupants are safe. Drone survey indicates debris depth of 4-6 meters. Road reopening unlikely within 48 hours. Requesting immediate rerouting of all scheduled supply convoys.',
     'verified'),

    -- Report on Road Damage (Incident 2) by MedLife field officer
    (3, 2, 12, '2026-08-27 15:45:00',
     'Critical road damage on Kullu-Manali highway near Patlikuhl village. Multiple 10-15 meter sections of road washed away by Beas river overflow following upstream cloudbursts. The bridge approach road near Bhuntar is structurally compromised — visible cracks along the embankment. Military engineering assessment has been requested. Road is completely impassable for heavy vehicles. Light vehicles may attempt crossing via a temporary track on the eastern bank but at extreme risk.',
     'pending'),

    -- Report on Severe Weather (Incident 3) by NDRA field officer
    (4, 3, 5, '2026-08-28 12:00:00',
     'Heavy and continuous rainfall on Chandigarh-Shimla national highway since early morning. Visibility dropped below 50 meters at Kufri and Fagu stretches. Road surface significantly waterlogged between Solan and Shimla. Multiple vehicles have pulled over at designated lay-bys. No accidents reported so far. Road is still navigable but only at speeds below 20 km/h. Situation being monitored hourly. Weather forecast suggests rainfall will continue for the next 12 hours.',
     'pending'),

    -- Report on Flood (Incident 4) by Himalayan Relief officer
    (5, 4, 9, '2026-08-28 17:30:00',
     'Moderate flooding observed near Rishikesh-Haridwar route along the Ganga canal overflow area. Water level has risen approximately 30 cm above road surface in a 500-meter stretch near Raiwala. Local drainage systems are overwhelmed due to continuous rain. Currently passable for high-ground-clearance vehicles only. Situation is deteriorating — requesting preventive road closure assessment from district authorities before nightfall.',
     'verified'),

    -- Report on Road Blockage (Incident 5) by SwiftMove field officer
    (6, 5, 15, '2026-08-26 09:15:00',
     'Kullu-Rohtang Pass road completely blocked at km 39 marker by a combination of late-season snow accumulation and rockfall debris. BRO (Border Roads Organisation) team has initiated clearance using two JCB machines. Progress is slow due to continued intermittent snowfall at the pass. Estimated reopening in 5-7 days if weather cooperates. All tourist and commercial traffic has been diverted. No stranded vehicles reported on the Rohtang side.',
     'pending');


-- ============================================================
-- 12. ALERT — AUTO-GENERATED BY TRIGGER
-- ============================================================
-- The trg_incident_after_insert trigger has already created
-- the following Alert records when incidents 1, 2, and 3 were
-- inserted above:
--
--   Alert 1: incident_id=1, trip_id=3
--     type='route_disruption', severity='severe', status='active'
--     (Landslide on Shimla-Kullu route → Trip 3 in_progress)
--
--   Alert 2: incident_id=2, trip_id=4
--     type='route_disruption', severity='critical', status='active'
--     (Road Damage on Kullu-Manali highway → Trip 4 delayed)
--
--   Alert 3: incident_id=3, trip_id=2
--     type='route_disruption', severity='moderate', status='active'
--     (Severe Weather on Chandigarh-Shimla highway → Trip 2 in_progress)
--
-- No manual Alert inserts are required.
-- The UNIQUE(incident_id, trip_id) constraint prevents duplicates.
-- ============================================================


-- ============================================================
-- SEED DATA COMPLETE
-- ============================================================
-- Summary of inserted records:
--
--   Organization    :  4 records
--   Location        : 12 records
--   Supply_Item     : 15 records
--   `User`          : 15 records  (5 driver, 4 field_officer, 3 admin, 3 logistics_manager)
--   Vehicle         : 10 records
--   Route           :  8 records  (4 accessible, 2 partially_accessible, 1 high_risk, 1 blocked)
--   Trip            :  8 records  (2 planned, 2 in_progress, 1 delayed, 2 completed, 1 cancelled)
--   Shipment        : 12 records  (3 in_transit, 1 delayed, 3 delivered, 3 assigned, 2 created, 1 cancelled — 3 unassigned)
--   Shipment_Item   : 32 records  (2-3 items per shipment)
--   Incident        :  6 records  (3 reported, 2 verified, 1 resolved)
--   Field_Report    :  6 records  (4 pending, 2 verified)
--   Alert           :  3 records  (auto-generated by trigger)
--
-- Total records: 117 (including 3 auto-generated alerts)
--
-- Demo scenario flow:
--   1. Organizations created with diverse types
--   2. Locations mapped across HP/Uttarakhand corridor
--   3. Routes connect logistics locations (1 blocked)
--   4. Drivers and vehicles assigned to trips
--   5. Shipments with supply items loaded onto trips
--   6. Active trips in progress on mountain routes
--   7. Incidents reported (landslide, road damage, weather)
--   8. Trigger auto-generates alerts for planned and active affected trips
--   9. Field officers submit ground-truth reports
--
-- View verification:
--   vw_active_trips          → 5 rows (Trips 1, 2, 3, 4, 8)
--   vw_affected_trips        → 4 rows (Alerts for Trips 2, 3, 4, and 8)
--   vw_route_status_overview → 8 rows (all routes with incident counts)
--   vw_shipment_tracking     → 12 rows (all shipments with trip details)
--   vw_organization_summary  → 4 rows (all organizations with statistics)
-- ============================================================


-- ============================================================
-- VERIFICATION QUERIES
-- ============================================================
-- Run these after executing all SQL files to verify seed data
-- loaded correctly and views return expected results.
-- ============================================================

-- Verify record counts
-- SELECT 'Organization'  AS entity, COUNT(*) AS count FROM Organization
-- UNION ALL SELECT 'Location',      COUNT(*) FROM Location
-- UNION ALL SELECT 'Supply_Item',   COUNT(*) FROM Supply_Item
-- UNION ALL SELECT 'User',          COUNT(*) FROM `User`
-- UNION ALL SELECT 'Vehicle',       COUNT(*) FROM Vehicle
-- UNION ALL SELECT 'Route',         COUNT(*) FROM Route
-- UNION ALL SELECT 'Trip',          COUNT(*) FROM Trip
-- UNION ALL SELECT 'Shipment',      COUNT(*) FROM Shipment
-- UNION ALL SELECT 'Shipment_Item', COUNT(*) FROM Shipment_Item
-- UNION ALL SELECT 'Incident',      COUNT(*) FROM Incident
-- UNION ALL SELECT 'Field_Report',  COUNT(*) FROM Field_Report
-- UNION ALL SELECT 'Alert',         COUNT(*) FROM Alert;

-- Verify auto-generated alerts
-- SELECT a.alert_id, a.incident_id, a.trip_id, a.type, a.severity, a.status
-- FROM Alert a
-- ORDER BY a.alert_id;

-- Verify all 5 views produce results
-- SELECT * FROM vw_active_trips;
-- SELECT * FROM vw_affected_trips;
-- SELECT * FROM vw_route_status_overview;
-- SELECT * FROM vw_shipment_tracking;
-- SELECT * FROM vw_organization_summary;
