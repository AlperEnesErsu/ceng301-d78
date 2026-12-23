-- CENG 301 Project, Card D78: Coworking Space Bookings
-- data.sql: synthetic data generator (PostgreSQL). Run after schema.sql:
--   psql -d <db> -f schema.sql
--   psql -d <db> -f data.sql
--
-- Period covered: 2025-01-01 .. 2026-06-30 (bookings on weekdays only).
-- setseed() makes every run produce the same data.
--
-- Guarantees built into the data:
--   F1  every (member, location) pair uses exactly one desk
--   R4  every company has at least one member
--   Q01 ~2% of room bookings have more attendees than the room's capacity
--   Q02 fixed-desk members come almost every weekday; ~40% never book rooms
--   Q03 one company in three always pays, so it shows 0 unpaid
--   Q08 a few double bookings are injected on purpose
--   Q09 events have 3..47 registrations, some on the event date or the day before
--   Q10 the smallest location (ANT1) stays under 50 distinct members
--   Q11 some members use a desk at every Istanbul location

BEGIN;

SELECT setseed(0.301);

-- random() is drawn in row order, and row order depends on the query plan.
-- This setting keeps joins in the order written, and ANALYZE members (below)
-- gives the first run the same statistics as later runs.
SET LOCAL join_collapse_limit = 1;

TRUNCATE registrations, events, invoices, room_booking,
    event_rentable_rooms, member_bookable_rooms, meeting_rooms,
    desk_booking, desks, members, companies, locations;

-- ---------------------------------------------------------------
-- Locations (with their community manager, R3)
-- ---------------------------------------------------------------
INSERT INTO locations VALUES
 ('IST1', 'Istanbul', 'Büyükdere Cad. 120, Şişli',          101, 'Elif Yılmaz',   '+90 532 100 0101', DATE '2023-02-01'),
 ('IST2', 'Istanbul', 'Bağdat Cad. 45, Kadıköy',             102, 'Murat Kaya',    '+90 532 100 0102', DATE '2023-06-15'),
 ('IST3', 'Istanbul', 'Meclis-i Mebusan Cad. 8, Beyoğlu',    103, 'Zeynep Aydın',  '+90 532 100 0103', DATE '2024-01-08'),
 ('ANK1', 'Ankara',   'Tunalı Hilmi Cad. 70, Çankaya',       104, 'Burak Demir',   '+90 532 100 0104', DATE '2023-03-20'),
 ('ANK2', 'Ankara',   'Eskişehir Yolu 9. km, Çankaya',       105, 'Ceren Koç',     '+90 532 100 0105', DATE '2024-04-01'),
 ('IZM1', 'Izmir',    'Cumhuriyet Blv. 140, Konak',          106, 'Onur Polat',    '+90 532 100 0106', DATE '2023-09-11'),
 ('BUR1', 'Bursa',    'FSM Blv. 33, Nilüfer',                107, 'Derya Arslan',  '+90 532 100 0107', DATE '2024-02-19'),
 ('ANT1', 'Antalya',  'Konyaaltı Cad. 50, Muratpaşa',        108, 'Kerem Bulut',   '+90 532 100 0108', DATE '2024-10-01');

-- Generator parameters per location (temporary, not part of the schema).
-- weight = share of members whose home is this location.
CREATE TEMP TABLE loc_param ON COMMIT DROP AS
SELECT v.*,
       SUM(weight) OVER (ORDER BY idx) - weight AS cum_lo,
       SUM(weight) OVER (ORDER BY idx)          AS cum_hi
FROM (VALUES
   (1, 'IST1', 120, 35, 0.30, 1.20),
   (2, 'IST2',  75, 22, 0.15, 1.20),
   (3, 'IST3',  55, 16, 0.11, 1.20),
   (4, 'ANK1',  70, 20, 0.14, 1.00),
   (5, 'ANK2',  45, 13, 0.09, 1.00),
   (6, 'IZM1',  75, 22, 0.16, 1.00),
   (7, 'BUR1',  30,  8, 0.04, 0.90),
   (8, 'ANT1',  20,  5, 0.01, 0.90)   -- newest, smallest location
) AS v(idx, location_code, n_desks, n_fixed, weight, price_factor);

-- ---------------------------------------------------------------
-- Desks: the first n_fixed desks of a location are FIXED, the rest HOT.
-- ---------------------------------------------------------------
INSERT INTO desks (desk_id, desk_type, location_code)
SELECT lp.location_code || '-' || lpad(n::text, 3, '0'),
       CASE WHEN n <= lp.n_fixed THEN 'FIXED' ELSE 'HOT' END,
       lp.location_code
FROM loc_param lp
CROSS JOIN LATERAL generate_series(1, lp.n_desks) AS n;

-- ---------------------------------------------------------------
-- Meeting rooms, 6 per location (R2):
--   k=1..3 member-bookable only, k=4..5 both, k=6 event-rentable only.
-- ---------------------------------------------------------------
CREATE TEMP TABLE room_type ON COMMIT DROP AS
SELECT * FROM (VALUES
   (1, 'Focus Room',    4, 150.00, NULL::numeric, NULL::int),
   (2, 'Huddle Room',   6, 200.00, NULL,          NULL),
   (3, 'Board Room',   10, 350.00, NULL,          NULL),
   (4, 'Workshop Hall',20, 600.00, 6000.00,       40),
   (5, 'Studio',       30, 800.00, 9000.00,       60),
   (6, 'Event Hall',   80, NULL,   15000.00,      150)
) AS t(k, room_name, capacity, hourly, day_rate, standing);

INSERT INTO meeting_rooms (room_id, location_code, name, capacity)
SELECT lp.idx * 10 + rt.k, lp.location_code,
       lp.location_code || ' ' || rt.room_name, rt.capacity
FROM loc_param lp CROSS JOIN room_type rt;

INSERT INTO member_bookable_rooms (room_id, member_hourly_rate)
SELECT lp.idx * 10 + rt.k, round(rt.hourly * lp.price_factor, 2)
FROM loc_param lp CROSS JOIN room_type rt
WHERE rt.hourly IS NOT NULL;

INSERT INTO event_rentable_rooms (room_id, event_day_rate, standing_capacity)
SELECT lp.idx * 10 + rt.k, round(rt.day_rate * lp.price_factor, 2), rt.standing
FROM loc_param lp CROSS JOIN room_type rt
WHERE rt.day_rate IS NOT NULL;

-- ---------------------------------------------------------------
-- Companies (150)
-- ---------------------------------------------------------------
INSERT INTO companies (company_id, name, tax_number)
SELECT i,
       (ARRAY['Anadolu','Boğaziçi','Ege','Karadeniz','Toros','Kapadokya','Marmara','Akdeniz',
              'Pusula','Mavi','Yeşil','Kuzey','Güney','Doğu','Batı','Zirve','Atlas','Nova',
              'Orion','Vega','Lima','Delta','Pera','Galata','Moda','Fener','Truva','Efes',
              'Sardes','Likya'])[1 + (i - 1) % 30]
       || ' ' ||
       (ARRAY['Yazılım','Tasarım','Danışmanlık','Medya','Lojistik','Finans','Enerji',
              'Mimarlık','Eğitim','Sağlık'])[1 + ((i - 1) / 30) % 10]
       || ' A.Ş.',
       (1000000000 + i * 48271)::text
FROM generate_series(1, 150) AS i;

-- ---------------------------------------------------------------
-- Members (1500). Members 1..150 work for companies 1..150, so every
-- company has at least one member (R4). The rest: ~70% employees
-- (bigger companies get more people), ~30% freelancers.
-- ---------------------------------------------------------------
INSERT INTO members (member_id, name, email, join_date, company_id)
SELECT i,
       fn || ' ' || ln,
       translate(lower(fn || '.' || ln), 'çğıöşü', 'cgiosu') || i || '@example.com',
       CASE WHEN r_join < 0.8
            THEN DATE '2022-01-01' + floor(random() * 1096)::int   -- 2022..2024
            ELSE DATE '2025-01-01' + floor(random() * 485)::int    -- 2025-01..2026-04
       END,
       CASE WHEN i <= 150 THEN i
            WHEN r_comp < 0.7 THEN 1 + floor(power(random(), 1.6) * 150)::int
            ELSE NULL
       END
FROM (
    SELECT i, random() AS r_join, random() AS r_comp,
           (ARRAY['Ahmet','Mehmet','Ayşe','Fatma','Elif','Zeynep','Emre','Burak','Selin','Deniz',
                  'Can','Ece','Merve','Kerem','Mert','Ceren','Gizem','Onur','Kaan','Derya',
                  'Seda','Tolga','Berk','Yasemin','Hakan','Nazlı','Arda','Pınar','Serkan','Tuğba',
                  'Volkan','Gamze','Barış','Ebru','Oğuz','Melis','Cem','Aslı','Umut','Damla'])
               [1 + floor(random() * 40)::int] AS fn,
           (ARRAY['Yılmaz','Kaya','Demir','Yıldız','Aydın','Arslan','Doğan','Kılıç','Aslan','Koç',
                  'Kurt','Polat','Kara','Erdoğan','Korkmaz','Güneş','Bulut','Tekin','Aksoy','Akın',
                  'Keskin','Ateş','Turan','Tan','Avcı','Yavuz','Karaca','Uçar','Bozkurt','Ekinci'])
               [1 + floor(random() * 30)::int] AS ln
    FROM generate_series(1, 1500) AS i
) s;

ANALYZE members;

-- ---------------------------------------------------------------
-- Which desk each member uses at each location (F1).
-- tier: fixed   = own FIXED desk, comes ~every weekday
--       medium  = HOT desk, ~30% of weekdays
--       light   = HOT desk, ~6% of weekdays
--       visitor = second location, ~5% of weekdays
--       nomad   = extra Istanbul locations (Q11), ~8% of weekdays
-- ---------------------------------------------------------------
CREATE TEMP TABLE member_loc (
    member_id     INT,
    location_code VARCHAR(10),
    tier          TEXT,
    intensity     NUMERIC,
    desk_id       VARCHAR(15),
    PRIMARY KEY (member_id, location_code)
) ON COMMIT DROP;

-- Home location, chosen by weight.
CREATE TEMP TABLE m_home ON COMMIT DROP AS
SELECT m.member_id, lp.location_code AS home
FROM (SELECT member_id, random() AS u FROM members) m
JOIN loc_param lp ON m.u >= lp.cum_lo AND m.u < lp.cum_hi;

-- Home rows: at each location, n_fixed random members get a FIXED desk.
INSERT INTO member_loc (member_id, location_code, tier)
SELECT x.member_id, x.home,
       CASE WHEN x.rn <= lp.n_fixed THEN 'fixed'
            WHEN random() < 0.4     THEN 'medium'
            ELSE 'light'
       END
FROM (SELECT h.*, row_number() OVER (PARTITION BY home ORDER BY random()) AS rn
      FROM m_home h) x
JOIN loc_param lp ON lp.location_code = x.home;

-- ~25% of members also visit one other location, bigger ones more often
-- (weighted random pick: smallest -ln(u)/weight wins).
INSERT INTO member_loc (member_id, location_code, tier)
SELECT h.member_id,
       (SELECT lp.location_code FROM loc_param lp
        WHERE lp.location_code <> h.home
        ORDER BY -ln(1 - random()) / lp.weight LIMIT 1),
       'visitor'
FROM m_home h
WHERE random() < 0.25
ON CONFLICT DO NOTHING;

-- 20 Istanbul members also work at the other Istanbul locations (Q11).
-- Picked into a table first: a random subquery inside the join could be
-- re-run per location and pick different members each time.
CREATE TEMP TABLE nomads ON COMMIT DROP AS
SELECT member_id FROM m_home
WHERE home IN ('IST1', 'IST2', 'IST3')
ORDER BY random() LIMIT 20;

INSERT INTO member_loc (member_id, location_code, tier)
SELECT n.member_id, ist.code, 'nomad'
FROM nomads n
CROSS JOIN (VALUES ('IST1'), ('IST2'), ('IST3')) AS ist(code)
ON CONFLICT DO NOTHING;

UPDATE member_loc SET intensity = CASE tier
    WHEN 'fixed'   THEN 0.90
    WHEN 'medium'  THEN 0.30
    WHEN 'light'   THEN 0.06
    WHEN 'visitor' THEN 0.05
    WHEN 'nomad'   THEN 0.08
END;

-- FIXED desks: one member per desk, so these never collide.
UPDATE member_loc ml
SET desk_id = ml.location_code || '-' || lpad(x.rn::text, 3, '0')
FROM (SELECT member_id, location_code,
             row_number() OVER (PARTITION BY location_code ORDER BY member_id) AS rn
      FROM member_loc WHERE tier = 'fixed') x
WHERE ml.member_id = x.member_id AND ml.location_code = x.location_code;

-- HOT desks: shared round-robin by everybody else.
UPDATE member_loc ml
SET desk_id = ml.location_code || '-' ||
              lpad((lp.n_fixed + 1 + (x.rn - 1) % (lp.n_desks - lp.n_fixed))::text, 3, '0')
FROM (SELECT member_id, location_code,
             row_number() OVER (PARTITION BY location_code ORDER BY random()) AS rn
      FROM member_loc WHERE tier <> 'fixed') x
JOIN loc_param lp ON lp.location_code = x.location_code
WHERE ml.member_id = x.member_id AND ml.location_code = x.location_code;

-- ---------------------------------------------------------------
-- Desk bookings. Each member books on a weekday with probability
-- `intensity`, always at their own desk for that location (F1).
-- Two members sharing a HOT desk on the same day: the first one wins
-- (random order), the other request is dropped by the primary key.
-- The dice roll `r` is a column of the (member, location, day) row and is
-- filtered outside the subquery. Written as `WHERE random() < intensity`,
-- the planner pushes it down to member_loc and rolls once per member
-- instead of once per day.
-- ---------------------------------------------------------------
INSERT INTO desk_booking (desk_id, booking_date, member_id, location_code)
SELECT desk_id, booking_date, member_id, location_code
FROM (
    SELECT ml.desk_id, d::date AS booking_date, ml.member_id, ml.location_code,
           ml.intensity, random() AS r
    FROM member_loc ml
    JOIN members m USING (member_id)
    CROSS JOIN generate_series(DATE '2025-01-01', DATE '2026-06-30', INTERVAL '1 day') AS d
    WHERE extract(isodow FROM d) < 6
      AND d::date >= m.join_date
) req
WHERE r < intensity
ORDER BY random()
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------
-- Room bookings. ~65% of members who joined before 2025 book rooms,
-- mostly at their home location. Each member-bookable room has five
-- 2-hour blocks per weekday (09, 11, 13, 15, 17); a booking fills
-- 1, 1.5 or 2 hours of its block, so generated bookings never overlap.
-- ---------------------------------------------------------------
CREATE TEMP TABLE ru_loc ON COMMIT DROP AS
SELECT h.home AS location_code, array_agg(m.member_id) AS arr, count(*) AS n
FROM members m JOIN m_home h USING (member_id)
WHERE m.join_date < DATE '2025-01-01' AND random() < 0.65
GROUP BY h.home;

CREATE TEMP TABLE ru_all ON COMMIT DROP AS
SELECT array_agg(x) AS arr, count(*) AS n FROM ru_loc, unnest(arr) AS x;

INSERT INTO room_booking (booking_id, room_id, member_id, start_time, end_time, attendees, price_charged)
SELECT row_number() OVER (ORDER BY start_time, room_id),
       room_id,
       CASE WHEN random() < 0.85
            THEN (SELECT arr[1 + floor(random() * n)::int] FROM ru_loc
                  WHERE ru_loc.location_code = s.location_code)
            ELSE (SELECT arr[1 + floor(random() * n)::int] FROM ru_all
                  WHERE s.room_id > 0)
       END,
       start_time,
       start_time + make_interval(mins => (hours * 60)::int),
       CASE WHEN random() < 0.02
            THEN capacity + 1 + floor(random() * 3)::int          -- over capacity (Q01)
            ELSE 1 + floor(random() * capacity)::int
       END,
       round(hours * rate * CASE WHEN random() < 0.15 THEN 0.85 ELSE 1 END, 2)
FROM (
    SELECT r.room_id, r.location_code, r.capacity, mb.member_hourly_rate AS rate,
           d::date + make_interval(hours => b) AS start_time,
           CASE WHEN random() < 0.45 THEN 1.0
                WHEN random() < 0.55 THEN 1.5
                ELSE 2.0
           END AS hours,
           random() AS r                       -- one roll per (room, day, block)
    FROM (generate_series(DATE '2025-01-01', DATE '2026-06-30', INTERVAL '1 day') AS d
          CROSS JOIN meeting_rooms r)
    JOIN (unnest(ARRAY[9, 11, 13, 15, 17]) AS b
          CROSS JOIN member_bookable_rooms mb) ON mb.room_id = r.room_id
    WHERE extract(isodow FROM d) < 6
) s
WHERE s.r < 0.28;

-- Inject 25 double bookings (Q08): same room, 30 minutes later, another member.
INSERT INTO room_booking (booking_id, room_id, member_id, start_time, end_time, attendees, price_charged)
SELECT (SELECT max(booking_id) FROM room_booking) + row_number() OVER (ORDER BY x.booking_id),
       x.room_id,
       (SELECT arr[1 + floor(random() * n)::int] FROM ru_all WHERE x.room_id > 0),
       x.start_time + INTERVAL '30 minutes',
       x.end_time   + INTERVAL '30 minutes',
       x.attendees,
       x.price_charged
FROM (SELECT * FROM room_booking ORDER BY random() LIMIT 25) x;

-- ---------------------------------------------------------------
-- Invoices: one per member per month with usage, issued on the 1st of
-- the following month. Desk day = 450.00. One company in three always
-- pays (Q03 shows 0 for them); others leave some invoices unpaid,
-- recent ones more often.
-- ---------------------------------------------------------------
INSERT INTO invoices (invoice_no, member_id, issue_date, amount, paid_date)
SELECT 100000 + row_number() OVER (ORDER BY u.month, u.member_id),
       u.member_id,
       (u.month + INTERVAL '1 month')::date,
       u.amount,
       CASE WHEN m.company_id % 3 = 0
                 THEN (u.month + INTERVAL '1 month')::date + floor(random() * 15)::int
            WHEN random() < CASE WHEN u.month >= DATE '2026-04-01' THEN 0.45 ELSE 0.88 END
                 THEN (u.month + INTERVAL '1 month')::date + floor(random() * 46)::int
            ELSE NULL
       END
FROM (
    SELECT member_id, month, sum(amount) AS amount
    FROM (
        SELECT member_id, date_trunc('month', booking_date)::date AS month, count(*) * 450.00 AS amount
        FROM desk_booking GROUP BY 1, 2
        UNION ALL
        SELECT member_id, date_trunc('month', start_time)::date, sum(price_charged)
        FROM room_booking GROUP BY 1, 2
    ) usage
    GROUP BY member_id, month
) u
JOIN members m USING (member_id);

-- ---------------------------------------------------------------
-- Events (150) and registrations (R1)
-- ---------------------------------------------------------------
INSERT INTO events (event_id, title, event_date)
SELECT i,
       (ARRAY['Founders Breakfast','Product Workshop','Networking Night','Tech Talk',
              'Design Sprint','Yoga Morning','Startup Pitch Day','Legal Clinic'])
           [1 + floor(random() * 8)::int] || ' #' || i,
       DATE '2025-01-01' + floor(random() * 546)::int
FROM generate_series(1, 150) AS i;

-- 3..47 registrations per event. ~25% register on the event date or the
-- day before. ~20% never rate the event (feedback_score NULL).
INSERT INTO registrations (member_id, event_id, registered_at, feedback_score)
SELECT member_id, event_id, registered_at, feedback_score
FROM (
    SELECT 1 + floor(random() * 1500)::int AS member_id,
           e.event_id,
           e.event_date
             - (CASE WHEN random() < 0.25 THEN floor(random() * 2)
                     ELSE 2 + floor(random() * 28) END)::int
             + make_interval(hours => 8 + floor(random() * 12)::int,
                             mins  => floor(random() * 60)::int) AS registered_at,
           CASE WHEN random() < 0.20 THEN NULL
                ELSE 1 + floor(power(random(), 0.6) * 5)::int
           END AS feedback_score
    FROM events e
    CROSS JOIN LATERAL generate_series(1, 3 + floor(random() * 45)::int + 0 * e.event_id) AS k
) r
ON CONFLICT DO NOTHING;

COMMIT;

ANALYZE;

-- Row counts
SELECT 'locations' AS table_name, count(*) FROM locations
UNION ALL SELECT 'companies',             count(*) FROM companies
UNION ALL SELECT 'members',               count(*) FROM members
UNION ALL SELECT 'desks',                 count(*) FROM desks
UNION ALL SELECT 'desk_booking',          count(*) FROM desk_booking
UNION ALL SELECT 'meeting_rooms',         count(*) FROM meeting_rooms
UNION ALL SELECT 'member_bookable_rooms', count(*) FROM member_bookable_rooms
UNION ALL SELECT 'event_rentable_rooms',  count(*) FROM event_rentable_rooms
UNION ALL SELECT 'room_booking',          count(*) FROM room_booking
UNION ALL SELECT 'invoices',              count(*) FROM invoices
UNION ALL SELECT 'events',                count(*) FROM events
UNION ALL SELECT 'registrations',         count(*) FROM registrations;
