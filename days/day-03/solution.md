# Day 3 solution: what you should have seen, and why

The finished code is in `server/`. The only new file is `storage.tf` (Job A).

## Job A: a home for claim documents

- **Plan:** 1 to add, 0 to change, 0 to destroy.
- **Why only 1?** Terraform compares the files with its notebook (the state). The server and the door are already in the notebook, so only the bucket is missing.
- **Why a bucket and not the server's disk?** The server can be deleted and rebuilt at any time, and its disk goes with it. A bucket lives on its own.
- **Common mistake:** pasting the code into `main.tf` in the middle of another block. `terraform plan` then shows an error with a line number. Put it in its own file.

## Job B: somebody left the door open

- **Plan:** 0 to add, 1 to change, 0 to destroy, with `- "0.0.0.0/0"` inside the door.
- **Why does Terraform want to remove a rule it did not make?** The file holds the full list of who may enter. Anything extra is a difference, so Terraform offers to remove it.
- **Close it or ask first?** Ask first, quickly. Someone opened it for a reason, and closing it may break what they are doing. With real customer data exposed, close it at once and then tell them. A good answer says which situation it is about.
- **What fixes it for good:** if the change was needed, put it in the code, reviewed. If not, find out how it could be done by hand at all.

## Job C: the handover test

- **Plan:** 3 to add. The apply itself takes under a minute; the app needs about 5 more minutes to install itself.
- **What came back:** the server, the door, the bucket, the app.
- **What did not:** the claims, anything stored in the old bucket, the old address, and the old bucket name (AWS adds a new ending).
- **The lesson:** code rebuilds the setup. Only a backup, or a database that lives outside the server, brings back the data.
- **Why `storage.tf` had to be copied:** it was never put in Git. At a client, the rule is: if it is not in Git, it is not handed over.

## Job D: a dangerous plan

- **Plan:** 1 to add, 0 to change, 1 to destroy (`-/+`, "must be replaced").
- **Why not in place?** The app's name is written into the script that runs on the server's first start. A server that already started will not run it again, so Terraform builds a new one.
- **Why it matters:** the database is on the same server, so every claim would be lost. This is why `-/+` on anything that holds data means stop and ask.

## What a good field report looks like

- The summary answers both of Ramesh's questions in plain words, with proof ("rebuilt in X minutes", "my phone could not open it").
- It says openly that the claims did not come back, and what should be done about it.
- The risk is specific, for example: "the database is on the same server, so replacing the server deletes the claims".
