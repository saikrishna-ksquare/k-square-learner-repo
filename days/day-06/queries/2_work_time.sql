-- Question 2: where does the WORK go?
-- Work = the time someone is actively busy with a step: ended_at minus started_at.
-- We fill in the two blanks together in class.

SELECT
    step,
    COUNT(*)                                                AS times_done,
    ROUND(AVG(date_diff('minute', ____, ____)))             AS avg_work_minutes   -- TODO: which two columns?
FROM log
GROUP BY step
ORDER BY avg_work_minutes DESC;
