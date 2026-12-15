-- ============================================================
-- RouteSync: Smart Logistics & Route Accessibility Management
-- Database Schema — MySQL 8+
-- ============================================================
-- Database: routesync_db
-- Core tables: 12; authentication credentials are stored in one support table.
-- ============================================================

CREATE DATABASE IF NOT EXISTS routesync_db;
USE routesync_db;

-- ============================================================
-- Disable FK checks during schema creation
-- ============================================================
SET FOREIGN_KEY_CHECKS = 0;

-- Drop tables in reverse dependency order if they exist
DROP TABLE IF EXISTS Alert;
DROP TABLE IF EXISTS Field_Report;
DROP TABLE IF EXISTS Shipment_Item;
DROP TABLE IF EXISTS Shipment;
DROP TABLE IF EXISTS Incident;
DROP TABLE IF EXISTS Trip;
DROP TABLE IF EXISTS Route;
DROP TABLE IF EXISTS Vehicle;
DROP TABLE IF EXISTS Auth_Credential;
DROP TABLE IF EXISTS User;
DROP TABLE IF EXISTS Supply_Item;
DROP TABLE IF EXISTS Location;
DROP TABLE IF EXISTS Organization;

SET FOREIGN_KEY_CHECKS = 1;

-- ============================================================
-- TABLE 1: Organization
-- Level 0 — No FK dependencies
-- ============================================================
CREATE TABLE Organization (
    organization_id INT AUTO_INCREMENT PRIMARY KEY,
    name            VARCHAR(255)                     NOT NULL,
    type            VARCHAR(100)                     NOT NULL,
    contact         VARCHAR(255)                     NOT NULL,
    status          ENUM('active', 'inactive')       NOT NULL DEFAULT 'active',
    created_at      TIMESTAMP                        DEFAULT CURRENT_TIMESTAMP
);
DESCRIBE Organization;
-- ============================================================
-- TABLE 2: Location
-- Level 0 — No FK dependencies
-- ============================================================
CREATE TABLE Location (
    location_id INT AUTO_INCREMENT PRIMARY KEY,
    name        VARCHAR(255)   NOT NULL,
    area        VARCHAR(255),
    district    VARCHAR(255),
    state       VARCHAR(255),
    pin_code    VARCHAR(10),
    latitude    DECIMAL(10,7)  NOT NULL,
    longitude   DECIMAL(10,7)  NOT NULL
);

-- ============================================================
-- TABLE 3: Supply_Item
-- Level 0 — No FK dependencies
-- ============================================================
CREATE TABLE Supply_Item (
    supply_item_id INT AUTO_INCREMENT PRIMARY KEY,
    name           VARCHAR(255)                                NOT NULL,
    category       VARCHAR(100)                                NOT NULL,
    unit           VARCHAR(50)                                 NOT NULL,
    priority       ENUM('critical', 'high', 'normal', 'low')  NOT NULL DEFAULT 'normal'
);

-- ============================================================
-- TABLE 4: User
-- Level 1 — Depends on: Organization
-- ============================================================
-- Relationship: Organization → User (One-to-Many)
-- Every User belongs to exactly one Organization.
-- ============================================================
CREATE TABLE User (
    user_id         INT AUTO_INCREMENT PRIMARY KEY,
    organization_id INT                                                                    NOT NULL,
    first_name      VARCHAR(100)                                                           NOT NULL,
    last_name       VARCHAR(100)                                                           NOT NULL,
    email           VARCHAR(255)                                                           NOT NULL,
    phone           VARCHAR(20),
    role            ENUM('admin', 'logistics_manager', 'driver', 'field_officer')          NOT NULL,
    status          ENUM('active', 'inactive')                                             NOT NULL DEFAULT 'active',
    created_at      TIMESTAMP                                                              DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (email),

    CONSTRAINT fk_user_organization
        FOREIGN KEY (organization_id) REFERENCES Organization(organization_id)
        ON DELETE RESTRICT
);

-- Supporting authentication table: keeps password hashes outside the 12-entity
-- logistics model while allowing users to self-register with unique passwords.
CREATE TABLE Auth_Credential (
    user_id       INT PRIMARY KEY,
    password_salt CHAR(32)  NOT NULL,
    password_hash CHAR(128) NOT NULL,
    changed_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_auth_credential_user
        FOREIGN KEY (user_id) REFERENCES User(user_id)
        ON DELETE CASCADE
);

-- ============================================================
-- TABLE 5: Vehicle
-- Level 1 — Depends on: Organization
-- ============================================================
-- Relationship: Organization → Vehicle (One-to-Many)
-- Every Vehicle belongs to exactly one Organization.
-- ============================================================
CREATE TABLE Vehicle (
    vehicle_id          INT AUTO_INCREMENT PRIMARY KEY,
    organization_id     INT                                                                NOT NULL,
    registration_number VARCHAR(50)                                                        NOT NULL,
    type                VARCHAR(50)                                                        NOT NULL,
    capacity            DECIMAL(10,2)                                                      NOT NULL,
    status              ENUM('available', 'assigned', 'in_transit', 'unavailable')         NOT NULL DEFAULT 'available',
    created_at          TIMESTAMP                                                          DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (registration_number),

    CONSTRAINT chk_vehicle_capacity CHECK (capacity > 0),

    CONSTRAINT fk_vehicle_organization
        FOREIGN KEY (organization_id) REFERENCES Organization(organization_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 6: Route
-- Level 1 — Depends on: Location (×2)
-- ============================================================
-- Relationships:
--   Location → Route (origin)  — One-to-Many
--   Location → Route (destination) — One-to-Many
-- Rule: Origin and destination cannot be the same.
-- ============================================================
CREATE TABLE Route (
    route_id               INT AUTO_INCREMENT PRIMARY KEY,
    name                   VARCHAR(255)                                                              NOT NULL,
    origin_location_id     INT                                                                       NOT NULL,
    destination_location_id INT                                                                      NOT NULL,
    distance               DECIMAL(10,2)                                                             NOT NULL,
    duration               DECIMAL(6,2)                                                              NOT NULL,
    status                 ENUM('accessible', 'partially_accessible', 'high_risk', 'blocked')       NOT NULL DEFAULT 'accessible',

    CONSTRAINT chk_route_origin_ne_destination CHECK (origin_location_id <> destination_location_id),

    CONSTRAINT fk_route_origin
        FOREIGN KEY (origin_location_id) REFERENCES Location(location_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_route_destination
        FOREIGN KEY (destination_location_id) REFERENCES Location(location_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 7: Trip
-- Level 2 — Depends on: Vehicle, User, Route
-- ============================================================
-- Relationships:
--   Vehicle → Trip (One-to-Many)  — Trip.vehicle_id FK
--   User → Trip (One-to-Many)     — Trip.driver_id FK (driver role only)
--   Route → Trip (One-to-Many)    — Trip.route_id FK
--
-- Rules:
--   - Only users with role = 'driver' can be assigned (enforced by trigger)
--   - Blocked routes cannot be selected (enforced by trigger)
--   - Driver and Vehicle must belong to the same Organization (enforced by trigger)
--   - Vehicle cannot have overlapping active trips (enforced in backend)
--   - Driver cannot have overlapping active trips (enforced in backend)
-- ============================================================
CREATE TABLE Trip (
    trip_id            INT AUTO_INCREMENT PRIMARY KEY,
    vehicle_id         INT                                                                     NOT NULL,
    driver_id          INT                                                                     NOT NULL,
    route_id           INT                                                                     NOT NULL,
    planned_start_time DATETIME                                                                NOT NULL,
    planned_end_time   DATETIME                                                                NOT NULL,
    actual_start_time  DATETIME,
    actual_end_time    DATETIME,
    status             ENUM('planned', 'in_progress', 'delayed', 'completed', 'cancelled')    NOT NULL DEFAULT 'planned',

    CONSTRAINT chk_trip_planned_times CHECK (planned_end_time > planned_start_time),

    CONSTRAINT fk_trip_vehicle
        FOREIGN KEY (vehicle_id) REFERENCES Vehicle(vehicle_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_trip_driver
        FOREIGN KEY (driver_id) REFERENCES User(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_trip_route
        FOREIGN KEY (route_id) REFERENCES Route(route_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 8: Incident
-- Level 2 — Depends on: Location, Route
-- ============================================================
-- Relationships:
--   Location → Incident (One-to-Many)  — Incident.location_id FK
--   Route → Incident (One-to-Many)     — Incident.route_id FK
--
-- Rule: Every Incident occurs at a Location and affects a Route.
-- ============================================================
CREATE TABLE Incident (
    incident_id INT AUTO_INCREMENT PRIMARY KEY,
    location_id INT                                                    NOT NULL,
    route_id    INT                                                    NOT NULL,
    type        VARCHAR(100)                                           NOT NULL,
    severity    ENUM('low', 'moderate', 'severe', 'critical')         NOT NULL,
    time        TIMESTAMP                                              DEFAULT CURRENT_TIMESTAMP,
    status      ENUM('reported', 'verified', 'resolved')              NOT NULL DEFAULT 'reported',
    description TEXT,

    CONSTRAINT fk_incident_location
        FOREIGN KEY (location_id) REFERENCES Location(location_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_incident_route
        FOREIGN KEY (route_id) REFERENCES Route(route_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 9: Shipment
-- Level 3 — Depends on: Organization, Trip (nullable)
-- ============================================================
-- Relationships:
--   Organization → Shipment (One-to-Many)  — Shipment.organization_id FK
--   Trip → Shipment (One-to-Many)          — Shipment.trip_id FK (nullable)
--
-- Rules:
--   - A Shipment can initially exist without a Trip (trip_id NULL)
--   - Every Shipment belongs to one Organization
--   - Delivered shipments cannot be assigned to new active trips (backend)
--   - Must contain at least one Supply Item (enforced in transaction)
-- ============================================================
CREATE TABLE Shipment (
    shipment_id     INT AUTO_INCREMENT PRIMARY KEY,
    organization_id INT                                                                        NOT NULL,
    trip_id         INT                                                                        DEFAULT NULL,
    date            DATE                                                                       NOT NULL,
    priority        ENUM('critical', 'high', 'normal', 'low')                                 NOT NULL DEFAULT 'normal',
    status          ENUM('created', 'assigned', 'in_transit', 'delayed', 'delivered', 'cancelled')  NOT NULL DEFAULT 'created',
    delivery_time   DATETIME,

    CONSTRAINT fk_shipment_organization
        FOREIGN KEY (organization_id) REFERENCES Organization(organization_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_shipment_trip
        FOREIGN KEY (trip_id) REFERENCES Trip(trip_id)
        ON DELETE SET NULL
);

-- ============================================================
-- TABLE 10: Shipment_Item — WEAK / ASSOCIATIVE ENTITY
-- Level 4 — Depends on: Shipment, Supply_Item
-- ============================================================
-- Resolves the Many-to-Many relationship: Shipment ↔ Supply_Item
--
-- Composite Primary Key: (shipment_id, line_no)
-- This is a WEAK ENTITY — it has no independent identity.
-- It cannot exist without its parent Shipment.
--
-- ON DELETE CASCADE: Removing a Shipment removes all its items.
-- ============================================================
CREATE TABLE Shipment_Item (
    shipment_id          INT          NOT NULL,
    line_no              INT          NOT NULL,
    supply_item_id       INT          NOT NULL,
    quantity             INT          NOT NULL,
    handling_instruction TEXT,

    PRIMARY KEY (shipment_id, line_no),

    CONSTRAINT chk_shipment_item_quantity CHECK (quantity > 0),

    CONSTRAINT fk_shipment_item_shipment
        FOREIGN KEY (shipment_id) REFERENCES Shipment(shipment_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_shipment_item_supply
        FOREIGN KEY (supply_item_id) REFERENCES Supply_Item(supply_item_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 11: Field_Report
-- Level 3 — Depends on: Incident, User
-- ============================================================
-- Relationships:
--   Incident → Field_Report (One-to-Many)  — Field_Report.incident_id FK
--   User → Field_Report (One-to-Many)       — Field_Report.user_id FK
--
-- Rule: Only users with role = 'field_officer' can submit (enforced by trigger)
-- ============================================================
CREATE TABLE Field_Report (
    report_id   INT AUTO_INCREMENT PRIMARY KEY,
    incident_id INT                                          NOT NULL,
    user_id     INT                                          NOT NULL,
    time        TIMESTAMP                                    DEFAULT CURRENT_TIMESTAMP,
    description TEXT                                         NOT NULL,
    status      ENUM('pending', 'verified', 'rejected')     NOT NULL DEFAULT 'pending',

    CONSTRAINT fk_field_report_incident
        FOREIGN KEY (incident_id) REFERENCES Incident(incident_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_field_report_user
        FOREIGN KEY (user_id) REFERENCES User(user_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- TABLE 12: Alert
-- Level 3 — Depends on: Incident, Trip
-- ============================================================
-- Relationships:
--   Incident → Alert (One-to-Many)  — Alert.incident_id FK
--   Trip → Alert (One-to-Many)      — Alert.trip_id FK
--
-- Rule: Prevent duplicate alerts for the same Incident + Trip pair.
-- ============================================================
CREATE TABLE Alert (
    alert_id    INT AUTO_INCREMENT PRIMARY KEY,
    incident_id INT                                                    NOT NULL,
    trip_id     INT                                                    NOT NULL,
    type        VARCHAR(100)                                           NOT NULL,
    severity    ENUM('low', 'moderate', 'severe', 'critical')         NOT NULL,
    time        TIMESTAMP                                              DEFAULT CURRENT_TIMESTAMP,
    status      ENUM('active', 'acknowledged', 'closed')              NOT NULL DEFAULT 'active',
    message     TEXT                                                   NOT NULL,

    UNIQUE (incident_id, trip_id),

    CONSTRAINT fk_alert_incident
        FOREIGN KEY (incident_id) REFERENCES Incident(incident_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_alert_trip
        FOREIGN KEY (trip_id) REFERENCES Trip(trip_id)
        ON DELETE RESTRICT
);

-- ============================================================
-- SCHEMA CREATION COMPLETE
-- ============================================================
-- 12 Tables created:
--   1. Organization        7. Trip
--   2. Location            8. Incident
--   3. Supply_Item         9. Shipment
--   4. User               10. Shipment_Item (Weak Entity)
--   5. Vehicle            11. Field_Report
--   6. Route              12. Alert
--
-- Constraints used:
--   - PRIMARY KEY          (12 tables, including 1 composite)
--   - FOREIGN KEY          (15 relationships)
--   - UNIQUE               (email, registration_number, incident+trip)
--   - NOT NULL              (all required columns)
--   - CHECK                (capacity > 0, quantity > 0, origin ≠ dest, end > start)
--   - ENUM                 (roles, statuses, severity, priority)
--   - ON DELETE CASCADE    (Shipment_Item — weak entity)
--   - ON DELETE RESTRICT   (all other FKs — protect referential integrity)
--   - ON DELETE SET NULL   (Shipment.trip_id — unassign on trip delete)
--   - DEFAULT              (status defaults, timestamps)
--
-- Next: triggers.sql, views.sql, seed.sql
-- ============================================================
