-- Question 4: for a claim without missing documents, how much of the total time is work, and how much is waiting?
-- Only claims WITHOUT missing documents (156 claims). Claims sent back by the supervisor are included.

WITH steps AS (
    SELECT
        claim_id, step, started_at, ended_at,
        LAG(ended_at) OVER (PARTITION BY claim_id ORDER BY started_at) AS previous_step_ended
    FROM log
),
per_claim AS (
    SELECT
        claim_id,
        SUM(date_diff('minute', started_at, ended_at))                       AS work_minutes,
        SUM(COALESCE(date_diff('minute', previous_step_ended, started_at), 0)) AS wait_minutes
    FROM steps
    GROUP BY claim_id
    HAVING COUNT(*) FILTER (WHERE step = 'Request missing documents') = 0
)
SELECT
    COUNT(*)                                   AS normal_claims,
    ROUND(AVG(work_minutes))                   AS avg_work_minutes,
    ROUND(AVG(wait_minutes))                   AS avg_wait_minutes,
    ROUND(AVG(work_minutes + wait_minutes))    AS avg_total_minutes,
    ROUND(100 * AVG(wait_minutes) / AVG(work_minutes + wait_minutes)) AS percent_waiting
FROM per_claim;
