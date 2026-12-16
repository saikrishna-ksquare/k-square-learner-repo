-- Question 5: the exception paths. How many claims leave the happy path, and what does it cost?

WITH per_claim AS (
    SELECT
        claim_id,
        CASE
            WHEN COUNT(*) FILTER (WHERE step = 'Request missing documents') > 0 THEN 'missing documents'
            WHEN COUNT(*) FILTER (WHERE step = 'Sent back by supervisor') > 0   THEN 'sent back by supervisor'
            ELSE 'normal'
        END AS path,
        date_diff('minute', MIN(started_at), MAX(ended_at)) AS total_minutes
    FROM log
    GROUP BY claim_id
)
SELECT
    path,
    COUNT(*)                         AS claims,
    ROUND(AVG(total_minutes) / 60, 1) AS avg_total_hours
FROM per_claim
GROUP BY path
ORDER BY claims DESC;
