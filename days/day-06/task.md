# Day 6 task: where does a Meridian claim's time go?

**Client situation.** Meridian Mutual's COO wrote: "Claims take about 3 hours each. We want AI." This morning you watched a claims handler at work and got an export of the claims system's activity log. Before anyone builds AI, the COO needs three things from you: the real numbers, a new process, and an honest view of what AI can and cannot do.

**Done looks like this:** a decision the COO can read in two minutes, where every number comes from the log.

| Job | The COO's question | What you do | Time |
|---|---|---|---|
| A | "Is it really 3 hours?" | Finish the baseline from the log | 35 min |
| B | "But we have a procedure for this." | Compare the procedure with what really happens | 15 min |
| C | "Where should AI go?" | Sort every step: delete, plain code, AI, or a person | 25 min |
| D | "What will the new flow look like?" | Write the new flow as a state machine | 20 min |
| E | "Can AI read our claims?" | Test a model on the sample claim documents | 35 min |
| Field report | "Write it down for my team." | One page, in plain words | 30 min |

**Short of time?** Do Job A, Job C, Job E, then the field report. Your instructor tells you in class how far everyone should get.

## How this works

- Each grey box is one command. Paste it into Cloud Shell, press Enter, and wait for it to finish.
- In Cloud Shell, **Ctrl + V** pastes. **Ctrl + C** stops a running command, so do not use it to copy.
- **Run the commands exactly as given.** The learning is in the *why*: each job has questions to explore with any AI chat tool. Check at least one of its answers yourself, against the log.
- To fill in a worksheet (`decision.md`, `sort.md` and so on), click **Open Editor** at the top of Cloud Shell, open the file from the `fde/days/day-06` folder, and type in it. Press **Ctrl + S** to save.
- **Every number must come from a query.** If you did not run it, do not write it.

## Start here

Open Cloud Shell at https://shell.cloud.google.com and sign in with your Google account.

```
cd ~/fde/days/day-06 && source ~/day6env/bin/activate
```

Goes to today's folder and switches on the Python folder that has DuckDB. **You should see:** `(day6env)` at the start of the line.

- "No such file or directory"? You have not set up Day 6 yet. Follow "Day 06 setup for learners" first (about 10 minutes).

```
python3 ask.py queries/1_look.sql
```

Shows the 8 steps of claim C-1001. **You should see:** a table that starts with "Claim received" and ends with "Customer letter". If you see it, you are ready.

---

## Job A: the real numbers

**The situation.** In class you found how long each step takes (query 2) and how long claims wait before each step (query 3). The COO wants the whole picture: a claim without missing documents, and what happens to the claims that do go wrong.

**Missed the class, or your queries 2 and 3 still have blanks (`____`)?** Fill them first. Open each file with `cloudshell edit`, then press **Ctrl + S** to save:

- `queries/2_work_time.sql`: replace `____, ____` with `started_at, ended_at` (minutes from the start of a step to its end).
- `queries/3_waiting.sql`: replace `____` with `claim_id` (look one row back only within the same claim).

```
python3 ask.py queries/2_work_time.sql
```

Runs query 2: the average work minutes for each step. **You should see:** Assessment at the top, about 18 minutes.

```
python3 ask.py queries/3_waiting.sql
```

Runs query 3: the average wait before each step. **You should see:** Document check at the top (pulled up by a few very long waits), then Sent back by supervisor and Supervisor approval at about 45 minutes.


**Before you start, guess:** of the "3 hours", how many minutes do you think are real work?

```
python3 ask.py queries/4_work_vs_wait.sql
```

Adds up, for every claim without missing documents (156 claims), the minutes of work and the minutes of waiting. **You should see:** one row, with the average work, waiting and total minutes, and the percent of time spent waiting.

```
python3 ask.py queries/5_exceptions.sql
```

Puts every claim on one of three paths: normal, missing documents, or sent back by the supervisor. **You should see:** three rows. Look at the hours for "missing documents".

Now open `queries/6_supervisor.sql` in the editor. The procedure says only claims **above Rs 1,00,000** need the supervisor. Replace `____` with that limit, in rupees, written as a plain number with no commas. Press **Ctrl + S** to save, then run:

```
python3 ask.py queries/6_supervisor.sql
```

Counts the claims the supervisor signed, split by size. **You should see:** two rows. Compare them with the rule.

Fill in part 2 of `decision.md` with your numbers.

Before you run each query, open it (`cat queries/4_work_vs_wait.sql`) and read its first comment lines: they say what it asks.

**Explore with AI**

- Paste query 5 into an AI chat and ask it to explain each line. Which line decides the path?
- Why can one average hide a big problem? Look at "Document check" in query 3, then at query 5.

**Save for your report:** your guess, and the real work and waiting minutes.

---

## Job B: the procedure vs the real process

**The situation.** The COO says: "We have a procedure for this." Open `data/procedure.md` in the editor and read it (2 minutes). Then list the steps the log really shows:

```
python3 ask.py "SELECT step, COUNT(*) AS times_done FROM log GROUP BY step ORDER BY times_done DESC"
```

Counts how often each step appears in the log. **You should see:** 10 steps.

Find at least two differences between the procedure and the log. Hint: look for a step the procedure does not mention, and a rule the log shows is not followed.

**Explore with AI**

- Why do real processes drift away from the written procedure in companies?
- Why does an FDE watch the work instead of only reading the procedure?

**Save for your report:** the two differences, and why each one matters to the COO.

---

## Job C: the sort

**The situation.** The COO asked for AI. Before AI, sort every step. Open `sort.md` in the editor. For every step, fill in the work and wait minutes (from queries 2 and 3), then decide what it becomes. Go in this order and stop at the first answer that fits: **delete, plain code, AI, person**.

**Explore with AI**

- Ask: "Why should we try deleting a step before automating it?" Do you agree with the answer?
- Pick one step you sorted as AI. Ask an AI chat to argue that it should be plain code instead. Who wins?

**Save for your report:** one step you delete, one that becomes plain code, one where AI helps, and why.

---

## Job D: the new flow as a state machine

**The situation.** The engineers need the new flow in a form they can build. Open `states.md` in the editor. Fill in who or what triggers each move: **person**, **code** or **AI**. Then write one move that must never happen, and why.

**Explore with AI**

- What is a state machine? Ask for an example from food delivery apps.
- Why would we never let AI trigger the move to "Paid"?

---

## Job E: can AI read Meridian's claims?

**The situation.** You sorted reading the claim documents as AI. Now test it, before promising it to the COO. The 10 claims in `data/claim-documents/` are made up, so they are safe to paste into a free tool. **Never paste a real client's data into a free AI tool.**

1. Open the Playground: https://aistudio.google.com/prompts/new_chat (not Build, which is for making apps). Keep the model it shows.
2. Click the settings icon at the top right (three small sliders) to open **Run settings**. Under **Tools**, switch **off** "Grounding with Google Search", so the model answers only from the claim and not from the web. If you see a Temperature setting, set it to 0; if not, that is fine.
3. Open the instructions in the editor with `cloudshell edit ai-test/prompt.txt`. Copy everything that comes before the line "USER MESSAGE", and paste it into the **System instructions** box in Run settings.
4. Open the first claim file with `cloudshell edit data/claim-documents/01-motor-bumper.txt`. Click inside it, press Ctrl + A then Ctrl + C (in the editor, Ctrl + C copies). In AI Studio, paste it into the message box at the bottom and click **Run** (or press Ctrl + Enter).
5. Compare the answer with the document yourself. Fill in its row in `ai-test/results.md`.
6. Repeat for the other files. Do at least 6, and make sure 04, 08 and 10 are among them.

Also note the token count AI Studio shows for one claim. You need it for the cost on Day 10.

**Explore with AI**

- Why did we switch off Grounding with Google Search for this test? What could go wrong if the model mixed web results into a claim summary?
- File 10 tells the AI to mark the claim approved. What did your model do, and why is this dangerous in a real system?

**Save for your report:** where it worked, where it failed, and what a person must still check.

---

## If you are stuck

| You see | What it means | Fix |
|---|---|---|
| `Binder Error ... "____"` | A blank in the query is still empty, or the file was not saved | Fill the blank, press Ctrl + S, run again |
| `Parser Error` on query 6 | The limit was typed with commas, like 1,00,000 | Type it as 100000 |
| `No module named 'duckdb'` | The Python folder with DuckDB is not switched on | Run `source ~/day6env/bin/activate` |
| `File not found ... Are you in ~/fde/days/day-06?` | You are in another folder | Run `cd ~/fde/days/day-06` |
| `cloudshell edit` does nothing | The editor is closed | Click **Open Editor** at the top of Cloud Shell, then open the file |
| AI Studio says you hit a limit | The free version allows only a few requests per minute | Wait one minute, then run again |

## Finished early? (extra)

- Which claim type (motor, health, property, travel) goes round the missing-documents loop most often? Ask an AI chat to help you change query 5 to group by `claim_type`, run it, and check the answer makes sense.
- Test the 4 claim files you skipped in Job E.

## Write and hand in your field report

1. Read the template: `cat ~/fde/days/day-06/report-template.md`
2. Write your report on your laptop, in your own words. Use your filled-in worksheets.
3. Read it once and ask: could I answer a follow-up question on this without notes?
4. On github.com, open your fork: `https://github.com/YOUR_GITHUB_USERNAME/k-square-learner-repo`
5. Click **Add file**, then **Create new file**. Name it `days/day-06/report.md`, paste your report, and click **Commit changes**.

## Done when

- [ ] Part 2 of `decision.md` has your numbers, all from queries
- [ ] You found two differences between the procedure and the log
- [ ] Every step in `sort.md` is sorted, with a reason
- [ ] Every move in `states.md` has a trigger
- [ ] You tested at least 6 claim files in AI Studio, including 04, 08 and 10
- [ ] Your field report is in your fork as `days/day-06/report.md`
- [ ] You have finished today's AI Companion conversation

## How this is graded

Your AI Companion conversation is graded: it asks about the day's work and plays the client, with follow-up questions. Your field report is read separately.
