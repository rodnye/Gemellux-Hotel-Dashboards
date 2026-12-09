-- Mock data generator for consumption_data.
--
-- Rebuilds the table with one row per day and carrier from :start_date to
-- :end_date.
--
-- Usage: scripts/mock-data.sh (regenerates db/gemelluxdb.backup)

\set start_date '2026-01-01'
\set end_date '2026-12-09'

BEGIN;

SET client_min_messages = warning;
SELECT setseed(0.2026) \g /dev/null

DROP TABLE IF EXISTS consumption_data;

CREATE TABLE consumption_data (
    id SERIAL PRIMARY KEY,
    entity_id VARCHAR(255),
    date_observed DATE,
    carrier_type VARCHAR(100),
    unit VARCHAR(50),
    coverage INTEGER,
    day_plan INTEGER,
    day_real INTEGER,
    day_real_last_year INTEGER,
    month_plan INTEGER,
    month_real INTEGER,
    month_real_last_year INTEGER,
    year_plan INTEGER,
    year_real INTEGER,
    year_real_last_year INTEGER,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_consumption_date ON consumption_data (date_observed);
CREATE INDEX idx_consumption_carrier ON consumption_data (carrier_type);

-- Per-carrier parameters.
--   avg_cur / avg_prev: mean daily consumption this year / previous year
--   year_plan:          annual plan (current year)
--   season:             monthly factors Jan..Dec (mean ~1)
--   tank_*:             coverage simulation (stock refilled every tank_cycle days)
CREATE TEMP TABLE carrier_params (
    carrier_type TEXT PRIMARY KEY,
    unit TEXT,
    avg_cur NUMERIC,
    avg_prev NUMERIC,
    year_plan NUMERIC,
    season NUMERIC[],
    tank_capacity NUMERIC,
    tank_cycle INT
);

INSERT INTO carrier_params VALUES
    -- Summer air conditioning drives electricity.
    ('electricity',           'MW',   11600, 16000, 3730000,
        '{0.85,0.85,0.90,0.95,1.05,1.15,1.20,1.20,1.10,1.00,0.90,0.85}', NULL, NULL),
    -- Water and gas follow occupancy (high season Dec-Apr).
    ('water',                 'm3',     260,   305,   54250,
        '{1.05,1.10,1.10,1.00,0.95,0.95,1.05,1.05,0.90,0.90,0.95,1.00}', 42000, 95),
    ('liquefiedPetroleumGas', 'Lts',    167,   206,   43945,
        '{1.15,1.20,1.15,1.05,0.90,0.85,1.00,1.00,0.80,0.85,0.95,1.10}', 40000, 140),
    -- Boiler hot water: more in winter.
    ('boilerDiesel',          'Lts',    387,   592,  126840,
        '{1.15,1.15,1.10,1.00,0.95,0.90,0.90,0.90,0.90,0.95,1.05,1.15}', 44000, 70),
    ('occupiedRooms',         'U',       75,    96,   30000,
        '{1.15,1.20,1.15,1.05,0.90,0.85,1.00,1.00,0.80,0.85,0.95,1.10}', NULL, NULL);

-- Daily values for the requested range plus the previous year (for *_last_year).
CREATE TEMP TABLE daily AS
SELECT
    p.carrier_type,
    d::date AS d,
    extract(year FROM d)::int AS y,
    date_trunc('month', d)::date AS m,
    round(
        CASE WHEN extract(year FROM d) = extract(year FROM :'end_date'::date)
             THEN p.avg_cur ELSE p.avg_prev END
        * p.season[extract(month FROM d)::int]
        -- Weekends are busier.
        * CASE WHEN extract(isodow FROM d) IN (5, 6) THEN 1.06 ELSE 0.98 END
        * (0.92 + random() * 0.16)
    ) AS real,
    p.year_plan,
    p.season[extract(month FROM d)::int] AS season_f
FROM carrier_params p
CROSS JOIN generate_series(
    (:'start_date'::date - interval '1 year'),
    :'end_date'::date,
    interval '1 day'
) AS d;

-- Spread the annual plan over the days of the year by season.
-- (Only the year containing end_date has a real plan; the previous year is
-- generated for *_last_year, which never reads its plan.)
CREATE TEMP TABLE daily_plan AS
SELECT t.*,
       round(t.year_plan * t.season_f
             / sum(t.season_f) OVER (PARTITION BY t.carrier_type, t.y)
             * count(*) OVER (PARTITION BY t.carrier_type, t.y)
             / (make_date(t.y, 12, 31) - make_date(t.y, 1, 1) + 1)) AS day_plan
FROM daily t;

-- Running totals per month and year.
CREATE TEMP TABLE totals AS
SELECT
    carrier_type, d, y, m, real, day_plan,
    sum(real)     OVER (PARTITION BY carrier_type, m ORDER BY d) AS month_real,
    sum(day_plan) OVER (PARTITION BY carrier_type, m ORDER BY d) AS month_plan,
    sum(real)     OVER (PARTITION BY carrier_type, y ORDER BY d) AS year_real,
    sum(day_plan) OVER (PARTITION BY carrier_type, y ORDER BY d) AS year_plan
FROM daily_plan;

-- kWh per occupied room, derived from electricity / occupiedRooms.
INSERT INTO totals (carrier_type, d, y, m, real, day_plan,
                    month_real, month_plan, year_real, year_plan)
SELECT
    'kWhPerOccupiedRooms', e.d, e.y, e.m,
    round(e.real       / nullif(r.real, 0)),
    round(e.day_plan   / nullif(r.day_plan, 0)),
    round(e.month_real / nullif(r.month_real, 0)),
    round(e.month_plan / nullif(r.month_plan, 0)),
    round(e.year_real  / nullif(r.year_real, 0)),
    round(e.year_plan  / nullif(r.year_plan, 0))
FROM totals e
JOIN totals r ON r.d = e.d AND r.carrier_type = 'occupiedRooms'
WHERE e.carrier_type = 'electricity';

-- Coverage: stock refilled to a random level every tank_cycle days,
-- minus the consumption since the last refill.
CREATE TEMP TABLE refills AS
SELECT p.carrier_type, c AS cycle,
       p.tank_capacity * (0.85 + random() * 0.20) AS level
FROM carrier_params p
CROSS JOIN generate_series(0, 20) AS c
WHERE p.tank_cycle IS NOT NULL;

CREATE TEMP TABLE coverage AS
SELECT t.carrier_type, t.d,
       greatest(0, round(
           r.level - sum(t.real) OVER (
               PARTITION BY t.carrier_type, (t.d - :'start_date'::date) / p.tank_cycle
               ORDER BY t.d)
       )) AS coverage
FROM totals t
JOIN carrier_params p USING (carrier_type)
JOIN refills r ON r.carrier_type = t.carrier_type
              AND r.cycle = (t.d - :'start_date'::date) / p.tank_cycle
WHERE t.d >= :'start_date'::date;

INSERT INTO consumption_data (
    entity_id, date_observed, carrier_type, unit, coverage,
    day_plan, day_real, day_real_last_year,
    month_plan, month_real, month_real_last_year,
    year_plan, year_real, year_real_last_year,
    created_at
)
SELECT
    'ConsumptionObserved:HNC',
    t.d,
    t.carrier_type,
    coalesce(p.unit, 'U'),
    coalesce(c.coverage, 0),
    t.day_plan, t.real, ly.real,
    t.month_plan, t.month_real, ly.month_real,
    t.year_plan, t.year_real, ly.year_real,
    -- Readings arrive in the morning.
    t.d + time '07:58' + random() * interval '5 minutes'
FROM totals t
LEFT JOIN carrier_params p USING (carrier_type)
LEFT JOIN coverage c ON c.carrier_type = t.carrier_type AND c.d = t.d
LEFT JOIN totals ly ON ly.carrier_type = t.carrier_type
                   AND ly.d = (t.d - interval '1 year')::date
WHERE t.d BETWEEN :'start_date'::date AND :'end_date'::date
ORDER BY t.d, array_position(
    ARRAY['electricity', 'water', 'liquefiedPetroleumGas', 'boilerDiesel',
          'occupiedRooms', 'kWhPerOccupiedRooms'],
    t.carrier_type::text);

COMMIT;
