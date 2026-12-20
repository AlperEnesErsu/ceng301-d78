-- CENG 301 Project, Card D78: Coworking Space Bookings
-- schema.sql (PostgreSQL)
--
-- Design decisions:
--   R3: 1:1 manages with total participation on both sides
--       -> community manager merged into locations.
--   R2: ISA (overlap allowed, covering) -> one table per class.
--   F3: location_code copied into desk_booking, kept consistent
--       by a composite FK to desks (desk_id, location_code).

DROP TABLE IF EXISTS registrations, events, invoices, room_booking,
    event_rentable_rooms, member_bookable_rooms, meeting_rooms,
    desk_booking, desks, members, companies, locations CASCADE;

-- ---------------------------------------------------------------
-- Locations and their community manager (R3)
-- NOT NULL: every location has a manager.
-- UNIQUE:   a manager looks after one location only.
-- ---------------------------------------------------------------
CREATE TABLE locations (
    location_code      VARCHAR(10)  PRIMARY KEY,
    city               VARCHAR(50)  NOT NULL,
    address            VARCHAR(200) NOT NULL,
    manager_staff_id   INT          NOT NULL UNIQUE,
    manager_name       VARCHAR(100) NOT NULL,
    manager_phone      VARCHAR(20)  NOT NULL,
    manager_start_date DATE         NOT NULL
);

-- ---------------------------------------------------------------
-- Companies and members (R4)
-- A company with members cannot be deleted (ON DELETE RESTRICT).
-- "At least one member per company" and "delete the company when
-- its last member leaves" need triggers; see the report.
-- ---------------------------------------------------------------
CREATE TABLE companies (
    company_id INT          PRIMARY KEY,
    name       VARCHAR(100) NOT NULL,
    tax_number VARCHAR(20)  NOT NULL UNIQUE
);

CREATE TABLE members (
    member_id  INT          PRIMARY KEY,
    name       VARCHAR(100) NOT NULL,
    email      VARCHAR(120) NOT NULL UNIQUE,
    join_date  DATE         NOT NULL,
    company_id INT          REFERENCES companies ON DELETE RESTRICT  -- NULL = freelancer
);

-- ---------------------------------------------------------------
-- Desks and desk bookings (F1, F2, F3)
-- ---------------------------------------------------------------
CREATE TABLE desks (
    desk_id       VARCHAR(15) PRIMARY KEY,
    desk_type     VARCHAR(5)  NOT NULL CHECK (desk_type IN ('HOT', 'FIXED')),
    location_code VARCHAR(10) NOT NULL REFERENCES locations,
    UNIQUE (desk_id, location_code)          -- target of the composite FK below
);

-- Weak entity: identified by its desk and the booking date.
-- location_code is redundant (F3); the composite FK guarantees it
-- always equals the desk's real location.
-- 3NF but not BCNF: desk_id -> location_code, desk_id is not a key.
-- F1 (member, location -> desk) spans rows of different dates and
-- is not enforced by DDL; see the report.
CREATE TABLE desk_booking (
    desk_id       VARCHAR(15) NOT NULL,
    booking_date  DATE        NOT NULL,
    member_id     INT         NOT NULL REFERENCES members,
    location_code VARCHAR(10) NOT NULL,
    PRIMARY KEY (desk_id, booking_date),
    FOREIGN KEY (desk_id, location_code) REFERENCES desks (desk_id, location_code)
);

-- ---------------------------------------------------------------
-- Meeting rooms, ISA (R2)
-- Overlap: the same room_id may appear in both subclass tables.
-- Covering ("no room is neither") is not enforced by DDL; see the report.
-- ---------------------------------------------------------------
CREATE TABLE meeting_rooms (
    room_id       INT          PRIMARY KEY,
    location_code VARCHAR(10)  NOT NULL REFERENCES locations,
    name          VARCHAR(100) NOT NULL,
    capacity      INT          NOT NULL CHECK (capacity > 0)
);

CREATE TABLE member_bookable_rooms (
    room_id            INT          PRIMARY KEY REFERENCES meeting_rooms ON DELETE CASCADE,
    member_hourly_rate NUMERIC(8,2) NOT NULL CHECK (member_hourly_rate > 0)
);

CREATE TABLE event_rentable_rooms (
    room_id           INT           PRIMARY KEY REFERENCES meeting_rooms ON DELETE CASCADE,
    event_day_rate    NUMERIC(10,2) NOT NULL CHECK (event_day_rate > 0),
    standing_capacity INT           NOT NULL CHECK (standing_capacity > 0)
);

-- Members can only book member-bookable rooms (FK to the subclass).
-- Deliberately no CHECK attendees <= capacity (Q01 looks for such rows)
-- and no overlap exclusion (Q08 looks for double bookings).
CREATE TABLE room_booking (
    booking_id    INT           PRIMARY KEY,
    room_id       INT           NOT NULL REFERENCES member_bookable_rooms,
    member_id     INT           NOT NULL REFERENCES members,
    start_time    TIMESTAMP     NOT NULL,
    end_time      TIMESTAMP     NOT NULL,
    attendees     INT           NOT NULL CHECK (attendees > 0),
    price_charged NUMERIC(10,2) NOT NULL CHECK (price_charged >= 0),
    CHECK (end_time > start_time)
);

-- ---------------------------------------------------------------
-- Invoices
-- ---------------------------------------------------------------
CREATE TABLE invoices (
    invoice_no INT           PRIMARY KEY,
    member_id  INT           NOT NULL REFERENCES members,
    issue_date DATE          NOT NULL,
    amount     NUMERIC(10,2) NOT NULL CHECK (amount > 0),
    paid_date  DATE,                                        -- NULL = unpaid
    CHECK (paid_date IS NULL OR paid_date >= issue_date)
);

-- ---------------------------------------------------------------
-- Events and registrations (R1, M:N)
-- ---------------------------------------------------------------
CREATE TABLE events (
    event_id   INT          PRIMARY KEY,
    title      VARCHAR(150) NOT NULL,
    event_date DATE         NOT NULL
);

CREATE TABLE registrations (
    member_id      INT       NOT NULL REFERENCES members,
    event_id       INT       NOT NULL REFERENCES events,
    registered_at  TIMESTAMP NOT NULL,
    feedback_score INT       CHECK (feedback_score BETWEEN 1 AND 5),  -- NULL = not rated yet
    PRIMARY KEY (member_id, event_id)
);
