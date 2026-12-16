-- Question 6: Meridian's procedure says only claims ABOVE Rs 1,00,000 need the supervisor.
-- Is that what really happens? Count the claims the supervisor signed, by claim size.

SELECT
    CASE WHEN amount_inr > ____ THEN 'above 1 lakh' ELSE '1 lakh or less' END AS claim_size,   -- TODO: the limit, in rupees
    COUNT(DISTINCT claim_id) AS claims_signed_by_supervisor
FROM log
WHERE step IN ('Supervisor approval', 'Sent back by supervisor')
GROUP BY claim_size;
