-- 0. RESET TABLES FOR CLEAN RE-RUNS
DROP TABLE IF EXISTS inactive_logs;
DROP TABLE IF EXISTS trips;
DROP TABLE IF EXISTS bikes;
DROP TABLE IF EXISTS stations;

-- 1. CREATE TABLES
CREATE TABLE stations (
   station_id INT PRIMARY KEY,
   station_name VARCHAR(100) NOT NULL,
   district VARCHAR(50),
   dock_capacity INT
);

CREATE TABLE bikes (
   bike_id INT PRIMARY KEY,
   bike_type VARCHAR(20), -- 'classic' or 'electric'
   in_service_date DATE,
   status VARCHAR(20) -- 'active' or 'inactive'
);

CREATE TABLE trips (
   trip_id INT PRIMARY KEY,
   bike_id INT,
   start_station_id INT,
   end_station_id INT,
   rider_type VARCHAR(20), -- 'member' or 'casual'
   start_time TIMESTAMP NULL,
   end_time TIMESTAMP NULL,
   FOREIGN KEY (bike_id) REFERENCES bikes(bike_id),
   FOREIGN KEY (start_station_id) REFERENCES stations(station_id),
   FOREIGN KEY (end_station_id) REFERENCES stations(station_id)
);

CREATE TABLE inactive_logs (
   log_id INT PRIMARY KEY,
   bike_id INT,
   service_date DATE,
   issue_type VARCHAR(50),
   FOREIGN KEY (bike_id) REFERENCES bikes(bike_id)
);

-- 2. INSERT SAMPLE DATA
INSERT INTO stations VALUES
   (1, 'Central Transit Hub', 'Downtown', 30),
   (2, 'RiverFront Park', 'Waterfront', 20),
   (3, 'University Commons', 'Campus District', 20),
   (4, 'Tech Innovation Plaza', 'Midtown', 24);

INSERT INTO bikes VALUES
   (101, 'electric', '2025-05-10', 'active'),
   (102, 'classic', '2025-06-15', 'active'),
   (103, 'electric', '2025-07-01', 'active'),
   (104, 'classic', '2025-04-20', 'inactive'),
   (105, 'electric', '2025-08-12', 'active');

INSERT INTO trips VALUES
   (9001, 101, 1, 3, 'member', '2026-10-14 08:05:00', '2026-10-14 08:23:00'),
   (9002, 102, 1, 4, 'member', '2026-10-14 08:15:00', '2026-10-14 08:37:00'),
   (9003, 103, 3, 1, 'member', '2026-10-14 08:40:00', '2026-10-14 08:58:00'),
   (9004, 101, 3, 2, 'casual', '2026-10-14 12:10:00', '2026-10-14 12:46:00'),
   (9005, 105, 2, 4, 'casual', '2026-10-14 13:00:00', '2026-10-14 13:42:00'),
   (9006, 102, 4, 1, 'member', '2026-10-14 17:10:00', '2026-10-14 17:34:00'),
   (9007, 103, 1, 2, 'casual', '2026-10-14 17:25:00', '2026-10-14 17:55:00'),
   (9008, 105, 4, 3, 'member', '2026-10-14 17:45:00', '2026-10-14 18:04:00'),
   (9009, 101, 2, 2, 'casual', '2026-10-14 18:00:00', '2026-10-14 17:15:00'), -- bad timestamp (end < start)
   (9010, 102, 1, 3, 'member', '2026-10-15 08:02:00', '2026-10-15 08:21:00');

INSERT INTO inactive_logs VALUES
   (701, 104, '2026-10-02', 'Brake pads replaced'),
   (702, 101, '2026-09-18', 'Battery diagnostic');

-- 3. IDENTIFY TRIPS WITH INVALID TIMESTAMPS
SELECT
   trip_id,
   bike_id,
   start_time,
   end_time
FROM trips
WHERE end_time IS NULL
   OR start_time IS NULL
   OR end_time <= start_time;

-- 4. NET BIKE CHANGE BY STATION
WITH valid_trips AS (
   SELECT *
   FROM trips
   WHERE end_time > start_time
),
departures AS (
   SELECT start_station_id AS station_id, COUNT(*) AS trips_out
   FROM valid_trips
   GROUP BY start_station_id
),
arrivals AS (
   SELECT end_station_id AS station_id, COUNT(*) AS trips_in
   FROM valid_trips
   GROUP BY end_station_id
)
SELECT 
   s.station_name,
   s.district,
   s.dock_capacity,
   COALESCE(d.trips_out, 0) AS trips_out,
   COALESCE(a.trips_in, 0) AS trips_in,
   COALESCE(a.trips_in, 0) - COALESCE(d.trips_out, 0) AS net_bike_change
FROM stations s
LEFT JOIN departures d ON s.station_id = d.station_id
LEFT JOIN arrivals a ON s.station_id = a.station_id
ORDER BY net_bike_change ASC;

-- 5. RIDER TYPE SUMMARY
SELECT
   rider_type,
   COUNT(*) AS total_trips,
   ROUND(AVG(TIMESTAMPDIFF(SECOND, start_time, end_time) / 60.0), 1) AS avg_duration_mins
FROM trips
WHERE end_time > start_time
GROUP BY rider_type
ORDER BY total_trips DESC;

-- 6. FLEET USAGE & LATEST SERVICE RANKING
WITH bike_usage AS (
   SELECT
      b.bike_id,
      b.bike_type,
      b.status,
      COUNT(t.trip_id) AS completed_trips,
      ROUND(COALESCE(SUM(TIMESTAMPDIFF(SECOND, t.start_time, t.end_time) / 60.0), 0), 1) AS total_ride_mins
   FROM bikes b
   LEFT JOIN trips t 
      ON b.bike_id = t.bike_id
      AND t.end_time > t.start_time
   GROUP BY b.bike_id, b.bike_type, b.status
),
latest_service AS (
   SELECT
      bike_id,
      service_date AS last_service_date,
      issue_type AS last_issue,
      ROW_NUMBER() OVER (PARTITION BY bike_id ORDER BY service_date DESC, log_id DESC) AS rn
   FROM inactive_logs
)
SELECT
   DENSE_RANK() OVER (ORDER BY u.total_ride_mins DESC) AS usage_rank,
   u.bike_id,
   u.bike_type,
   u.status,
   u.completed_trips,
   u.total_ride_mins,
   ls.last_service_date,
   ls.last_issue
FROM bike_usage u
LEFT JOIN latest_service ls 
   ON u.bike_id = ls.bike_id
   AND ls.rn = 1
ORDER BY usage_rank, u.bike_id;
