-- Question 1: what does the client's export look like?
-- One row = one step of one claim: who did it, when it started, when it ended.

SELECT *
FROM log
WHERE claim_id = 'C-1001'
ORDER BY started_at;
