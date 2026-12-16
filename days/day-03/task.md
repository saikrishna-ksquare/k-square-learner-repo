# Day 3 task: prove that anyone can rebuild ClaimDesk

**Client situation.** This morning you showed Ramesh Iyer, Meridian Mutual's Head of IT, that ClaimDesk's server can be built from code. He replies: "Good. But *you* rebuilt it, and you wrote the files. What if my team does it? And what if somebody changes something by hand on a Saturday night?"

**Done looks like this:** Ramesh's team could take your files, rebuild the server without you, and spot any change made by hand.

| Job | Ramesh's worry | What you do | Time |
|---|---|---|---|
| A | "Where will customers' claim documents go?" | Add a private storage bucket, in code | 20 min |
| B | "What if someone changes it by hand?" | Open the door by hand, catch it with a plan, close it | 25 min |
| C | "Could my team rebuild it without you?" | Delete everything, rebuild from a fresh copy of the code, timed | 35 min |
| Field report | "Write it down for my team." | One page, in plain words | 40 min |
| Job D (extra) | "What does a dangerous change look like?" | Read a plan that replaces the server | 15 min |

**Short of time?** Do Job A, Job B, then the field report. Your instructor tells you in class how far everyone should get.

## How this works

- Each grey box is one command. Paste it into your VM's terminal, press Enter, and wait for it to finish.
- In the browser terminal, **Ctrl + Shift + V** pastes. **Ctrl + C** stops a running command, so do not use it to copy.
- **Run the commands exactly as given.** The learning is in the *why*: each job has questions to explore with any AI chat tool. Check at least one of its answers in your own terminal.
- Never paste passwords, `terraform.tfvars` or `terraform.tfstate` into an AI tool or your report.
- **Read every plan before you type `yes`.**

## Start here

You need the server from this morning. Check it:

```
cd ~/day3/server
```

Goes to the server's Terraform files.

```
terraform state list
```

Shows what Terraform remembers. **You should see:** 3 lines: the Ubuntu lookup, the server, the door.

- Nothing there, or you did not finish this morning? Do "Catch up" at the end first (about 10 minutes).

---

## Job A: a home for claim documents

**The situation.** Customers will send photos of damage with their claims. They need a private place, described in code like everything else.

**Before you start, guess:** the server and the door already exist. If you add one bucket to the files, how many things will the plan add?

```
nano storage.tf
```

Opens a new, empty file. Paste this, then **Ctrl + O**, **Enter** to save and **Ctrl + X** to close:

```
resource "aws_s3_bucket" "documents" {
  bucket_prefix = "claimdesk-documents-"

  tags = {
    purpose = "claim documents"
  }
}

output "documents_bucket" {
  description = "Name of the bucket for claim documents"
  value       = aws_s3_bucket.documents.bucket
}
```

What it says: one bucket, private (AWS's default). AWS adds a unique ending to the name, because bucket names are unique worldwide. The `output` prints the final name.

```
terraform plan
```

**You should see:** "Plan: 1 to add, 0 to change, 0 to destroy". Terraform leaves the server alone: it already exists.

```
terraform apply
```

Read the plan, then type `yes`. **You should see:** "Apply complete! Resources: 1 added" and the bucket's name.

**Explore with AI**

- Why does Terraform not build the server a second time?
- Why should claim documents live in a bucket and not on the server's own disk?

**Save for your report:** your guess, and the "Plan: ..." line.

---

## Job B: somebody left the door open

**The situation.** It is Saturday night. A colleague wants to show ClaimDesk to a friend, so he opens the door to the whole internet by hand. He means to undo it on Monday. He forgets.

You play the colleague. This is safe here, for a few minutes: the app only holds made-up claims.

```
aws ec2 authorize-security-group-ingress --group-id $(terraform output -raw door_id) --protocol tcp --port 80 --cidr 0.0.0.0/0
```

Adds a rule by hand: anyone (`0.0.0.0/0`) may open the web page. `terraform output -raw door_id` fills in the door's name. **You should see:** `"Return": true`.

Now open your `app_url` on your phone, with Wi-Fi off. It opens. This morning it did not. (`terraform output app_url` prints it again.) Chrome may first warn that the site is not secure. That is expected: this lab uses `http`. Choose to continue to the site.

It is Monday. You are the FDE, and you know nothing about Saturday. Run your usual check:

```
terraform plan
```

**You should see:** `~` next to the door, a `-` in front of `0.0.0.0/0`, and "Plan: 0 to add, 1 to change, 0 to destroy". Terraform found the hand-made rule. This difference between the code and the real world is called **drift**.

**Stop and think:** at a client, would you close it at once, or ask first? Write down your answer.

```
terraform apply
```

Type `yes`. The door goes back to what the code says.

```
terraform plan
```

**You should see:** "No changes". Try your phone again: it cannot open the page any more.

**Explore with AI**

- What is drift, and why does it happen in real companies?
- When could closing the door at once be the wrong thing to do?

**Save for your report:** the line that showed the open door, and your answer to "close it or ask first?".

---

## Job C: the handover test

**The situation.** Ramesh's engineer, Kavya, gets your files. She was never in your class. Can she rebuild the setup? You play Kavya: a new folder, and only what is in the files.

First, delete what exists. In this lab that is safe. **At a client you never run this without a written yes.**

```
terraform destroy
```

Read the list: 3 things (the server, the door, the bucket). Type `yes`. **You should see:** "Destroy complete! Resources: 3 destroyed."

Now you are Kavya. Get a fresh copy:

```
git clone --branch day-03-start https://github.com/ayushrajsd/k-square-learner-repo ~/handover
```

Downloads the files into a new folder, `~/handover`. A long note about "detached HEAD" is normal.

```
cp ~/day3/server/storage.tf ~/handover/server/
```

Copies your new file from Job A. **Why is this needed?** You never put it in Git, so Kavya would not have it. A file that only you have is not handed over.

```
cd ~/handover/server
```

```
cp terraform.tfvars.example terraform.tfvars
```

Kavya makes her own settings file.

```
nano terraform.tfvars
```

Put your laptop's address in place of `YOUR_IP` (open https://checkip.amazonaws.com on your laptop). Save and close.

```
terraform init
```

**You should see:** "Terraform has been successfully initialized!"

```
time terraform apply
```

`time` measures how long it takes. Read the plan: "3 to add". Type `yes`. Write down the `real` time it prints at the end.

Wait about 5 minutes, then open the new `app_url` on your laptop. Chrome may show the same warning again, because the address is new. ClaimDesk is back. Now open **GET /claims**, click **Try it out**, then **Execute**.

**You should see:** an empty list, `[]`. The setup came back from code. The claim you added this morning did not: code is not a backup of data.

**Explore with AI**

- What comes back when you rebuild from code, and what does not?
- How would a real client keep its claims safe when a server is replaced?

**Save for your report:** the `real` time, and what did not come back.

---

## Job D (extra): read a dangerous plan

**The situation.** Ramesh asks for a tiny change: the app should say `demo` instead of `dev`.

```
cd ~/handover/server
```

Skipped Job C? Use `cd ~/day3/server` instead.

```
echo 'app_env = "demo"' >> terraform.tfvars
```

Adds one line to your settings file.

**Guess first:** will Terraform change the server in place (`~`), or delete it and build a new one (`-/+`)?

```
terraform plan
```

**You should see:** `-/+`, "must be replaced", and "Plan: 1 to add, 0 to change, 1 to destroy". The database lives on this server, so every claim would go with it. One small word in a settings file, one very big effect. **Do not apply it.** Undo the line:

```
sed -i '$d' terraform.tfvars
```

Deletes the last line of the file.

```
terraform plan
```

**You should see:** "No changes".

---

## Write and hand in your field report

1. Read the template: `cat ~/day3/days/day-03/report-template.md`
2. Write your report on your laptop, in your own words.
3. Read it once and ask: could I answer a follow-up question on this without notes?
4. On github.com, open your fork: `https://github.com/YOUR_GITHUB_USERNAME/k-square-learner-repo`
5. Click **Add file**, then **Create new file**. Name it `days/day-03/report.md`, paste your report, and click **Commit changes**.

## Done when

- [ ] Your plan for Job A said 1 to add
- [ ] You caught the open door with `terraform plan`, and closed it
- [ ] ClaimDesk opened again after the rebuild, from `~/handover`
- [ ] Your field report is in your fork as `days/day-03/report.md`
- [ ] You have finished today's AI Companion conversation
- [ ] You have deleted everything (next step)

## Before you log off: delete everything

A running server uses up your free AWS credits, even at night. You have the code, so you can have it all back in minutes.

```
cd ~/handover/server && terraform destroy
```

Type `yes`. Skipped Job C? Run it in `~/day3/server` instead.

```
cd ~/day3/warmup && terraform destroy -var account_id=$(aws sts get-caller-identity --query Account --output text)
```

Deletes this morning's warm-up bucket. Type `yes`.

```
sudo poweroff
```

Stops your VM.

## Catch up (if you did not finish this morning)

```
[ -d ~/day3 ] || git clone --branch day-03-start https://github.com/ayushrajsd/k-square-learner-repo ~/day3
```

```
cd ~/day3/server && cp terraform.tfvars.example terraform.tfvars && nano terraform.tfvars
```

Put your laptop's address in place of `YOUR_IP`. Save and close.

```
terraform init && terraform apply
```

Read the plan ("2 to add") and type `yes`. Wait about 5 minutes, then open `app_url`.

## If you are stuck

| What you see | What to do |
|---|---|
| "Unable to locate credentials" | Your VM is not signed in to AWS. See the "Day 03 setup for learners" guide, "Sign your VM in to AWS". |
| `my_ip must be 4 numbers with dots` | Open https://checkip.amazonaws.com on your laptop and put exactly that in `terraform.tfvars`. |
| The page does not open | If Chrome warns that the site is not secure, choose to continue. Otherwise wait until 6 minutes after the apply. Check the link starts with `http://`, not `https://`. Then check your laptop's address again: it changes when you change Wi-Fi. If it changed, edit `terraform.tfvars` and run `terraform apply`. |
| Still no page after 10 minutes | Run `aws ec2 get-console-output --instance-id $(terraform output -raw server_id) --latest --output text \| grep -i claimdesk`. It shows how far the server got (step 1 to 4). Stuck at step 1 or 2? Run `terraform apply -replace=aws_instance.claimdesk` to get a new server, and wait again. |
| `InvalidGroup.Duplicate` (claimdesk-door already exists) | A door is left from an earlier try. Run `terraform destroy` in the folder where you built it (`~/day3/server` or `~/handover/server`), then apply again. |
| `VcpuLimitExceeded` | Your account runs too many machines. Ask for help before you delete anything. |
| Terraform asks for `var.account_id` | Press Ctrl + C. Run `export TF_VAR_account_id=$(aws sts get-caller-identity --query Account --output text)`, then try again. |
| `InvalidPermission.Duplicate` in Job B | The rule is already there. Go on to the plan. |
| `destination path ... already exists` in Job C | You cloned before. Run `rm -rf ~/handover`, but only after `terraform destroy` there. |
| Terraform says `Killed`, or the VM freezes | The VM ran out of memory. Run `bash ~/day3/scripts/day-03-ready.sh`, then try again. |
| The terminal closed | Click **Connect** again and go back to the folder you were in. |
