-- Question 3: where does the WAITING go?
-- Waiting = the gap between one step ending and the next step of the same claim starting.
-- LAG looks one row back inside the same claim: "when did the previous step end?"
-- We fill in the blank together in class.

WITH steps AS (
    SELECT
        claim_id,
        step,
        started_at,
        ended_at,
        LAG(ended_at) OVER (PARTITION BY ____ ORDER BY started_at) AS previous_step_ended   -- TODO: group the rows by what?
    FROM log
)
SELECT
    step,
    ROUND(AVG(date_diff('minute', previous_step_ended, started_at))) AS avg_wait_before_minutes
FROM steps
WHERE previous_step_ended IS NOT NULL
GROUP BY step
ORDER BY avg_wait_before_minutes DESC;
