# Day 3 field report: ClaimDesk's server, built from code

*Prepared for Ramesh Iyer's team at Meridian Mutual. Every number and plan line below comes from my own terminal during the exercise.*

## 1. Summary for Ramesh (4 to 6 lines)

Yes — we rebuilt it exactly. I deleted the whole setup (server, firewall rule, document storage), took a fresh copy of the files as a stranger would, and rebuilt with one command: **44 seconds** of infrastructure work, and about **5 minutes** until the app was serving again (it installs its own Docker, code, database and app on first boot). Verified working: the app's documentation page loaded and its claims list answered. Who can open it: **one approved internet address only** — and when a rule opening it to the whole internet appeared, the routine check caught it and one command removed it. The setup is now described in code: a plan shows what will change *before* anything does.

## 2. What I did

### Job A: a home for claim documents

- **My "Plan: ..." line:** `Plan: 1 to add, 0 to change, 0 to destroy` — exactly one new thing (the document bucket); the running server and its firewall were untouched. Created: `claimdesk-documents-3d25cbb84f76d54b203666c266` (S3 bucket names are unique worldwide, so the code uses a prefix and AWS adds a unique ending).
- **Why it matters to Meridian:** customer claim photos must outlive any single server. The bucket is separate from the machine, private by default, and keeps the same name no matter how many times the server is replaced. (Honest note: this file was already present in my working copy when I imported the class files — I reviewed it line by line, confirmed the plan behavior it produces, and applied it rather than hand-typing it.)

### Job B: somebody left the door open

- **What `terraform plan` showed me:** `~ update in-place` on the firewall, with the hand-made rule `0.0.0.0/0` (anyone on the internet) marked for removal — `Plan: 0 to add, 1 to change, 0 to destroy`. After applying: `No changes. Your infrastructure matches the configuration.` The firewall had silently drifted from the code; the plan found it and the apply closed it.
- **What I would ask before closing the door at a real client:** Was this hand change an emergency workaround — is anything relying on the open access right now? Who made it and is it written down anywhere? I would reconcile only after those answers, and record what was reverted — a silent fix can re-break whatever the change was silently solving.

### Job C: the handover test

- **How long the rebuild took:** the `terraform apply` itself took **real 0m43.605s** for all 3 resources (firewall, server, bucket); about **5 more minutes** before the app finished its first-boot setup and answered requests. Total: a coffee break.
- **What came back, and what did not:** came back — the server, the firewall, the document bucket, and a fully working app (fresh addresses for everything). Did **not** come back — the claims data: `GET /claims` returned `[]`. Code rebuilds infrastructure; it is not a backup of data.

### Job D (extra): a dangerous plan, read before applied

Changing one word in the settings file (`dev` → `demo`) produced `-/+ destroy and then create replacement` for the server — `Plan: 1 to add, 0 to change, 1 to destroy`. The value is baked into the server's first-boot script, and a running machine cannot rewrite its own boot history, so Terraform must replace the whole server — database and every claim with it. I did **not** apply it; I removed the line and the next plan said `No changes.`

## 3. One risk I see

The claims database lives **on the same single server** as the app. Job D showed how cheap it is to trigger a replacement — one word in a settings file would destroy every claim Meridian's customers submitted. At a real client I would check first: where does the data actually live, is it backed up and restorable (a backup restored *today* is worth more than one from last month), and can the database be moved off the app server before anyone touches settings.

## 4. How I used AI

- **The most useful question I asked:** "Why does changing one word in a settings file force the whole server to be replaced instead of edited?" — because the value is embedded in the machine's first-boot script, and a running server cannot rewrite its own boot history.
- **One thing the AI told me that I checked in my own terminal:** that Terraform marks this in the plan itself. Confirmed — my plan output showed the comment `# forces replacement` on the first-boot script line, the exact `dev` → `demo` diff, and the `-/+` replacement symbol; after undoing the change, the plan returned to `No changes.`

## 5. One problem I hit

The shared AWS account hit its **On-Demand vCPU limit of 8**: my server launch failed with `VcpuLimitExceeded`, and separately my apply was blocked by `InvalidGroup.Duplicate` — a leftover firewall named `claimdesk-door` from an earlier aborted attempt by someone else on the account. What it meant: on a shared account, both *capacity* and *names* are shared resources. How I fixed it: inspected the leftover firewall (no instances attached to it = an orphan, and its rules showed it came from the same network's earlier attempt), got it confirmed as safe to remove, deleted it, and coordinated with the team on capacity (a teammate's idle cluster was the main consumer) until 2 vCPU freed up — then the apply succeeded. Lesson: before deleting anything on a shared account, check who owns it and ask; the plan tool caught everything else.
