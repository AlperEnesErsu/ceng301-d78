-- CENG 301 Project, Card D78: Coworking Space Bookings
-- indexes.sql: section 5, EXPLAIN (ANALYZE) of Q06 and Q10 before and
-- after one index each. Run after schema.sql and data.sql:
--   psql -d <db> -f indexes.sql > index_analysis.txt
--
-- Before each EXPLAIN the query is run once (warm-up) so the table is in
-- the cache and the timings compare plans, not disk reads. Single timings
-- vary; for the report take the median of several runs.
--
-- Index for Q06: desk_booking (booking_date, member_id)
--   Q06 reads the 2025 desk bookings (~65% of desk_booking) twice: once
--   for the per-company counts and once in the >= ALL subquery. The index
--   holds both columns Q06 needs from desk_booking (filter + join), so both
--   reads become Index Only Scans that never visit the table.
-- Index for Q10: desk_booking (booking_date, location_code, member_id)
--   Q10 keeps ~6% of desk_booking (March 2026), and the index holds every
--   column Q10 uses, so an Index Only Scan reads only that date range.

\pset pager off

DROP INDEX IF EXISTS idx_desk_booking_date_member;
DROP INDEX IF EXISTS idx_desk_booking_date_loc_member;
VACUUM ANALYZE desk_booking;   -- fresh statistics and visibility map

-- ===============================================================
-- BEFORE: only the indexes PostgreSQL creates for keys
-- ===============================================================

\echo '===== Q06 before index ====='
SELECT count(*) AS warm_up FROM (
    SELECT c.company_id, c.name, COUNT(*) AS desk_bookings
    FROM companies c
    JOIN members m      ON m.company_id = c.company_id
    JOIN desk_booking d ON d.member_id = m.member_id
    WHERE d.booking_date >= '2025-01-01' AND d.booking_date < '2026-01-01'
    GROUP BY c.company_id, c.name
    HAVING COUNT(*) >= ALL (
        SELECT COUNT(*)
        FROM members m2
        JOIN desk_booking d2 ON d2.member_id = m2.member_id
        WHERE m2.company_id IS NOT NULL
          AND d2.booking_date >= '2025-01-01' AND d2.booking_date < '2026-01-01'
        GROUP BY m2.company_id
    )
) w;

EXPLAIN (ANALYZE, BUFFERS)
SELECT c.company_id, c.name, COUNT(*) AS desk_bookings
FROM companies c
JOIN members m      ON m.company_id = c.company_id
JOIN desk_booking d ON d.member_id = m.member_id
WHERE d.booking_date >= '2025-01-01' AND d.booking_date < '2026-01-01'
GROUP BY c.company_id, c.name
HAVING COUNT(*) >= ALL (
    SELECT COUNT(*)
    FROM members m2
    JOIN desk_booking d2 ON d2.member_id = m2.member_id
    WHERE m2.company_id IS NOT NULL
      AND d2.booking_date >= '2025-01-01' AND d2.booking_date < '2026-01-01'
    GROUP BY m2.company_id
)
ORDER BY c.company_id;

\echo '===== Q10 before index ====='
SELECT count(*) AS warm_up FROM (
    SELECT location_code, COUNT(*), COUNT(DISTINCT member_id)
    FROM desk_booking
    WHERE booking_date >= DATE '2026-03-01'
      AND booking_date <  DATE '2026-04-01'
    GROUP BY location_code
    HAVING COUNT(DISTINCT member_id) >= 50
) w;

EXPLAIN (ANALYZE, BUFFERS)
SELECT location_code,
       COUNT(*)                  AS desk_bookings,
       COUNT(DISTINCT member_id) AS distinct_members
FROM desk_booking
WHERE booking_date >= DATE '2026-03-01'
  AND booking_date <  DATE '2026-04-01'
GROUP BY location_code
HAVING COUNT(DISTINCT member_id) >= 50
ORDER BY desk_bookings DESC, location_code;

-- ===============================================================
-- AFTER: Q06 with its index
-- ===============================================================

CREATE INDEX idx_desk_booking_date_member
    ON desk_booking (booking_date, member_id);
VACUUM ANALYZE desk_booking;

\echo '===== Q06 after index ====='
SELECT count(*) AS warm_up FROM (
    SELECT c.company_id, c.name, COUNT(*) AS desk_bookings
    FROM companies c
    JOIN members m      ON m.company_id = c.company_id
    JOIN desk_booking d ON d.member_id = m.member_id
    WHERE d.booking_date >= '2025-01-01' AND d.booking_date < '2026-01-01'
    GROUP BY c.company_id, c.name
    HAVING COUNT(*) >= ALL (
        SELECT COUNT(*)
        FROM members m2
        JOIN desk_booking d2 ON d2.member_id = m2.member_id
        WHERE m2.company_id IS NOT NULL
          AND d2.booking_date >= '2025-01-01' AND d2.booking_date < '2026-01-01'
        GROUP BY m2.company_id
    )
) w;

EXPLAIN (ANALYZE, BUFFERS)
SELECT c.company_id, c.name, COUNT(*) AS desk_bookings
FROM companies c
JOIN members m      ON m.company_id = c.company_id
JOIN desk_booking d ON d.member_id = m.member_id
WHERE d.booking_date >= '2025-01-01' AND d.booking_date < '2026-01-01'
GROUP BY c.company_id, c.name
HAVING COUNT(*) >= ALL (
    SELECT COUNT(*)
    FROM members m2
    JOIN desk_booking d2 ON d2.member_id = m2.member_id
    WHERE m2.company_id IS NOT NULL
      AND d2.booking_date >= '2025-01-01' AND d2.booking_date < '2026-01-01'
    GROUP BY m2.company_id
)
ORDER BY c.company_id;

-- ===============================================================
-- AFTER: Q10 with its index
-- ===============================================================

CREATE INDEX idx_desk_booking_date_loc_member
    ON desk_booking (booking_date, location_code, member_id);
VACUUM ANALYZE desk_booking;

\echo '===== Q10 after index ====='
SELECT count(*) AS warm_up FROM (
    SELECT location_code, COUNT(*), COUNT(DISTINCT member_id)
    FROM desk_booking
    WHERE booking_date >= DATE '2026-03-01'
      AND booking_date <  DATE '2026-04-01'
    GROUP BY location_code
    HAVING COUNT(DISTINCT member_id) >= 50
) w;

EXPLAIN (ANALYZE, BUFFERS)
SELECT location_code,
       COUNT(*)                  AS desk_bookings,
       COUNT(DISTINCT member_id) AS distinct_members
FROM desk_booking
WHERE booking_date >= DATE '2026-03-01'
  AND booking_date <  DATE '2026-04-01'
GROUP BY location_code
HAVING COUNT(DISTINCT member_id) >= 50
ORDER BY desk_bookings DESC, location_code;
