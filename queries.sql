-- CENG 301 Project, Card D78: Coworking Space Bookings
-- queries.sql (PostgreSQL). Run after schema.sql and data.sql.
--
-- Booked hours = (end_time - start_time) in seconds / 3600.
-- Q06 and Q10 filter dates as ranges (>= start AND < end) instead of
-- EXTRACT, so the indexes analysed in indexes.sql can be used.

-- [Q01]
SELECT DISTINCT m.member_id, m.name
FROM members m
JOIN room_booking rb  ON rb.member_id = m.member_id
JOIN meeting_rooms r  ON r.room_id = rb.room_id
WHERE rb.attendees > r.capacity
ORDER BY m.member_id;

-- [Q02]
-- Desk days and room hours per member and month. The desk part and the
-- room part are stacked with UNION ALL and summed per member and month.
-- Desk days count distinct dates: two desks on one day is one desk day.
DROP VIEW IF EXISTS v_member_month;
CREATE VIEW v_member_month AS
SELECT member_id, month,
       SUM(desk_days)  AS desk_days,
       SUM(room_hours) AS room_hours
FROM (
    SELECT member_id,
           DATE_TRUNC('month', booking_date)::date AS month,
           COUNT(DISTINCT booking_date) AS desk_days,
           0 AS room_hours
    FROM desk_booking
    GROUP BY member_id, DATE_TRUNC('month', booking_date)
    UNION ALL
    SELECT member_id,
           DATE_TRUNC('month', start_time)::date,
           0,
           ROUND(SUM(EXTRACT(EPOCH FROM end_time - start_time) / 3600), 2)
    FROM room_booking
    GROUP BY member_id, DATE_TRUNC('month', start_time)
) t
GROUP BY member_id, month;

SELECT member_id, desk_days, room_hours
FROM v_member_month
WHERE month = '2026-03-01'
  AND desk_days > 20
  AND room_hours = 0
ORDER BY desk_days DESC, member_id;

-- [Q03]
-- The invoice conditions are in ON, not WHERE: in WHERE they would drop
-- the companies that must show 0.
SELECT c.company_id, c.name,
       COALESCE(SUM(i.amount), 0) AS unpaid_amount
FROM companies c
LEFT JOIN members m  ON m.company_id = c.company_id
LEFT JOIN invoices i ON i.member_id = m.member_id
                    AND i.paid_date IS NULL
                    AND EXTRACT(YEAR FROM i.issue_date) = 2026
GROUP BY c.company_id, c.name
ORDER BY unpaid_amount DESC, c.company_id;

-- [Q04]
SELECT mb.room_id, mb.member_hourly_rate, er.event_day_rate,
       ROUND(SUM(rb.price_charged)
             / SUM(EXTRACT(EPOCH FROM rb.end_time - rb.start_time) / 3600), 2)
           AS avg_price_per_hour
FROM member_bookable_rooms mb
JOIN event_rentable_rooms er ON er.room_id = mb.room_id
JOIN room_booking rb         ON rb.room_id = mb.room_id
WHERE EXTRACT(YEAR FROM rb.start_time) = 2026
GROUP BY mb.room_id, mb.member_hourly_rate, er.event_day_rate
ORDER BY mb.room_id;

-- [Q05]
SELECT m.member_id, m.name
FROM members m
JOIN desk_booking d ON d.member_id = m.member_id
WHERE d.location_code = 'IST1'
  AND EXTRACT(YEAR FROM d.booking_date) = 2026
EXCEPT
SELECT m.member_id, m.name
FROM members m
JOIN room_booking rb ON rb.member_id = m.member_id
WHERE EXTRACT(YEAR FROM rb.start_time) = 2026
ORDER BY member_id;

-- [Q06]
-- >= ALL keeps every company that ties for the maximum.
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

-- [Q07]
SELECT rb.booking_id,
       r.name AS room_name,
       r.location_code,
       m.name AS member_name,
       c.name AS company_name,
       ROUND(EXTRACT(EPOCH FROM rb.end_time - rb.start_time) / 3600, 2) AS booked_hours
FROM room_booking rb
JOIN meeting_rooms r ON r.room_id = rb.room_id
JOIN locations l     ON l.location_code = r.location_code
JOIN members m       ON m.member_id = rb.member_id
JOIN companies c     ON c.company_id = m.company_id
WHERE l.city = 'Istanbul'
  AND EXTRACT(YEAR FROM rb.start_time) = 2026
  AND EXTRACT(MONTH FROM rb.start_time) = 4
ORDER BY rb.booking_id;

-- [Q08]
-- Two bookings overlap when each starts before the other ends.
SELECT a.room_id,
       a.booking_id AS first_booking_id,
       a.start_time AS first_start,
       b.booking_id AS second_booking_id,
       b.start_time AS second_start
FROM room_booking a
JOIN room_booking b ON b.room_id = a.room_id
                   AND a.booking_id < b.booking_id
                   AND a.start_time < b.end_time
                   AND b.start_time < a.end_time
ORDER BY a.room_id, a.start_time, a.booking_id;

-- [Q09]
-- AVG skips NULL scores (not rated yet).
SELECT e.event_id, e.title,
       COUNT(*) AS registrations,
       ROUND(AVG(r.feedback_score), 2) AS average_feedback,
       SUM(CASE WHEN r.registered_at::date >= e.event_date - 1
                 AND r.registered_at::date <= e.event_date
                THEN 1 ELSE 0 END) AS late_registrations
FROM events e
JOIN registrations r ON r.event_id = e.event_id
WHERE EXTRACT(YEAR FROM e.event_date) = 2026
GROUP BY e.event_id, e.title
HAVING COUNT(*) >= 10
ORDER BY average_feedback DESC, e.event_id;

-- [Q10]
SELECT location_code,
       COUNT(*) AS desk_bookings,
       COUNT(DISTINCT member_id) AS distinct_members
FROM desk_booking
WHERE booking_date >= '2026-03-01' AND booking_date < '2026-04-01'
GROUP BY location_code
HAVING COUNT(DISTINCT member_id) >= 50
ORDER BY desk_bookings DESC, location_code;

-- [Q11]
-- A member qualifies when the number of Istanbul locations they booked a
-- desk at equals the number of Istanbul locations.
SELECT m.member_id, m.name
FROM members m
JOIN desk_booking d ON d.member_id = m.member_id
JOIN locations l    ON l.location_code = d.location_code
WHERE l.city = 'Istanbul'
GROUP BY m.member_id, m.name
HAVING COUNT(DISTINCT l.location_code) = (
    SELECT COUNT(*) FROM locations WHERE city = 'Istanbul'
)
ORDER BY m.member_id;
