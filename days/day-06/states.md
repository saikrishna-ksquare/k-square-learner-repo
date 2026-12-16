# The new claim flow, as a state machine

A **state** is where a claim is right now (like the status of a food order: placed, preparing, out for delivery, delivered).
A **move** takes a claim from one state to the next. Each move is triggered by a person, plain code, or AI.

## States

Received, Documents incomplete, Ready for assessment, Awaiting supervisor, Approved, Rejected, Paid

## Moves

Fill in who or what triggers each move: **person**, **code** or **AI**.

| From | To | When | Triggered by |
|---|---|---|---|
| Received | Documents incomplete | a required document is missing | |
| Received | Ready for assessment | all required documents are there | |
| Documents incomplete | Ready for assessment | the customer sends the missing document | |
| Ready for assessment | Approved | amount up to Rs 1 lakh, handler agrees | |
| Ready for assessment | Awaiting supervisor | amount above Rs 1 lakh | |
| Awaiting supervisor | Approved | supervisor agrees | |
| Awaiting supervisor | Ready for assessment | supervisor sends it back | |
| Ready for assessment | Rejected | not covered by the policy | |
| Approved | Paid | payment confirmed by Finance | |

**One move that must never happen:** write one move that should be impossible (for example, from Received straight to Paid), and say why.
