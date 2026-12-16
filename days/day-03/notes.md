# Day 3 — Infrastructure as Code: Building ClaimDesk with Terraform

## 1. Objective: Infrastructure That Can Rebuild Itself

**Client scenario — Meridian Mutual**

Ramesh Iyer, Head of IT at Meridian Mutual, asks:

> "You rebuilt it, and you wrote the files. What if my team does it? And what if somebody changes something by hand on a Saturday night?"

Today's objective was to demonstrate that infrastructure can be:

- Defined entirely through code.
- Recreated by another engineer using the same files.
- Monitored for configuration drift.
- Repaired when someone changes infrastructure manually.
- Rebuilt without depending on the original engineer.

**Core concept:** Infrastructure as Code (IaC) means managing infrastructure through machine-readable configuration files instead of relying on manual cloud-console operations.

---

## 2. Architecture — ClaimDesk Infrastructure

The application infrastructure was provisioned using Terraform on AWS.

### Infrastructure components

| Component | AWS / Terraform resource | Responsibility |
|---|---|---|
| Ubuntu image | `data "aws_ami"` | Finds the latest suitable Ubuntu AMI |
| Security group | `aws_security_group` | Controls inbound network traffic |
| EC2 instance | `aws_instance` | Hosts the ClaimDesk application |
| S3 bucket | `aws_s3_bucket` | Stores claim documents independently of the server |
| First-boot automation | `user_data` | Installs dependencies and starts the application |

### Infrastructure workflow

```text
                  MERIDIAN MUTUAL — CLAIMDESK

                  Terraform Configuration
                           |
             +-------------+-------------+
             |             |             |
          AMI Lookup   Security Group   EC2 Instance
             |             |             |
         Ubuntu AMI     Port 80 only    t3.micro
                        approved IP        |
                                           |
                                     User Data Script
                                           |
                              +------------+------------+
                              |            |            |
                         Install       Clone Code   Build Docker
                         Docker/Git       |           Image
                                          |             |
                                      PostgreSQL    Start App
                                          |             |
                                          +------+------+
                                                 |
                                          ClaimDesk API
                                           Port 80
                                                 |
                                      http://<server-ip>/docs

                    Separate Storage Layer
                              |
                         Private S3
                              |
                       Claim Documents
```

**Important distinction:** The EC2 instance hosts the application, while S3 provides independent document storage. This separation is important because rebuilding a server should not automatically mean losing persistent business data.

---

## 3. The Terraform Workflow

Terraform follows a declarative infrastructure management approach.

The core commands are:

```bash
terraform init
terraform plan
terraform apply
terraform destroy
```

| Command | Purpose |
|---|---|
| `terraform init` | Initializes the working directory and downloads required providers |
| `terraform plan` | Previews infrastructure changes |
| `terraform apply` | Executes the approved infrastructure changes |
| `terraform destroy` | Destroys Terraform-managed infrastructure |

**Golden rule:** Always inspect the execution plan before applying changes.

---

## 4. Practical Execution — Jobs A, B, C and D

### Initial Setup — Catch-up

Before starting the day's tasks:

1. Cloned the class repository.
2. Created `terraform.tfvars` containing my laptop's public IP address.
3. Initialized Terraform.
4. Applied the initial infrastructure configuration.

Terminal evidence:

```text
Plan: 2 to add, 0 to change, 0 to destroy.
```

The two resources were:
- Security group.
- EC2 instance.

The first server was successfully provisioned from Terraform configuration.

Proof — the application's documentation page, served by that Terraform-built server:

![ClaimDesk docs page served by the Terraform-built server](docs_url_output.png)

*The address in the browser bar belonged to this first server, which Job C later destroyed — the screenshot therefore shows nothing that still exists.*

### Job A — Create an S3 Bucket

**Objective:** Store claim documents independently of the EC2 instance.

Added a private S3 bucket — the actual `storage.tf` I applied:

```hcl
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

Using `bucket_prefix` allows AWS to generate a globally unique bucket name.

Terraform plan:

```text
Plan: 1 to add, 0 to change, 0 to destroy.
```

Bucket created:

```text
claimdesk-documents-3d25cbb84f76d54b203666c266
```

**What this demonstrates:**

Terraform already knew about the EC2 instance and security group through its state file. Therefore, it proposed adding only the new S3 bucket.

This demonstrates incremental infrastructure management.

### Job B — Detect and Repair Configuration Drift

**Objective:** Understand what happens when someone manually changes live infrastructure.

I manually opened port 80 to the entire internet using the AWS CLI:

```bash
aws ec2 authorize-security-group-ingress \
  --group-id $(terraform output -raw door_id) \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0
```

This changed the actual AWS configuration without updating the Terraform configuration.

Next, I executed:

```bash
terraform plan
```

Terraform detected the difference.

Observed plan:

```text
~ update in-place

- 0.0.0.0/0

Plan: 0 to add, 1 to change, 0 to destroy.
```

I then applied the configuration:

```bash
terraform apply
```

Final verification:

```text
No changes.
```

**What I learned: Configuration Drift**

Configuration drift occurs when the actual infrastructure differs from the desired configuration defined in code.

Terraform can detect this difference during planning and propose changes to bring the infrastructure back into alignment.

Real-world examples include:
- Someone modifying firewall rules through the AWS Console.
- An engineer manually changing an EC2 configuration.
- Emergency hotfixes performed directly on production infrastructure.

**Key takeaway:** Terraform helps maintain consistency between declared infrastructure and actual cloud resources.

### Job C — Destroy and Rebuild from Scratch

**Objective:** Prove that another engineer can recreate the infrastructure using the configuration files.

First, I destroyed the existing infrastructure:

```bash
terraform destroy
```

Terminal evidence:

```text
3 destroyed
```

The three resources were:
- EC2 instance.
- Security group.
- S3 bucket.

Next, I simulated a handover to another engineer.

1. Cloned a fresh copy of the repository.
2. Copied my `storage.tf` configuration into the new clone.
3. Added my local settings file.
4. Initialized Terraform.
5. Applied the configuration.

Execution:

```bash
time terraform apply
```

Terminal evidence:

```text
Plan: 3 to add, 0 to change, 0 to destroy.

real    0m43.605s
```

The application was successfully recreated at a new public IP address after the instance completed its first-boot initialization.

I verified the claims endpoint: on the app's documentation page I expanded **GET /claims**, clicked **Try it out**, then **Execute**.

Response:

```json
[]
```

**What this demonstrates: Infrastructure Reproducibility**

The infrastructure could be recreated from configuration files without manually rebuilding the server.

However, the application returned with an empty claims database.

This demonstrates an important distinction:

- Infrastructure reproducibility means recreating servers, networking, and storage resources.
- Data durability means preserving business data across failures and rebuilds.

Terraform configuration is not a substitute for database backups.

### Job D — Understand Resource Replacement

**Objective:** Understand how a small configuration change can trigger complete resource replacement.

I changed one word in the settings:

```text
dev → demo
```

Then I executed:

```bash
terraform plan
```

Terraform displayed:

```text
-/+ destroy and then create replacement

Plan: 1 to add, 0 to change, 1 to destroy.
```

This indicated that the changed configuration affected an attribute requiring EC2 instance replacement.

The attribute was `user_data`, the first-boot script. The script is rendered with `templatefile()`, which fills the `app_env` blank from the `app_env` variable in `terraform.tfvars`. A running server cannot rewrite its own first boot, and `user_data_replace_on_change = true` in `main.tf` makes that explicit — so Terraform must destroy and recreate the whole instance, and the database on it with every claim.

I inspected the plan but deliberately did not apply it.

After reverting the change:

```bash
terraform plan
```

Result:

```text
No changes.
```

**What I learned:**

Terraform uses different symbols to communicate infrastructure changes:

| Symbol | Meaning |
|---|---|
| `+` | Create a resource |
| `-` | Destroy a resource |
| `~` | Update a resource in place |
| `-/+` | Destroy and recreate a resource |

A minor configuration change can have significant infrastructure consequences.

Always inspect replacement operations before approving an apply.

---

## 5. Important Terraform Concepts

### 5.1 Infrastructure as Code (IaC)

IaC is the practice of defining and managing infrastructure through configuration files.

Benefits:
- Repeatable infrastructure deployments.
- Version-controlled configuration.
- Easier collaboration and handovers.
- Reduced manual configuration errors.
- Consistent development and production environments.

### 5.2 Terraform State

Terraform maintains a state file, commonly named:

```text
terraform.tfstate
```

It records Terraform's knowledge of the managed infrastructure and maps configuration resources to real infrastructure objects.

Why it matters:

When I added the S3 bucket in Job A, Terraform proposed only one addition because it already knew about the existing EC2 instance and security group.

**Important:** State files can contain sensitive infrastructure information and must be protected.

### 5.3 Data Sources vs Resources

| Data source | Resource |
|---|---|
| Retrieves information about existing objects | Creates or manages infrastructure |
| Does not create the object | Manages the object's lifecycle |
| Example: `data "aws_ami"` | Example: `resource "aws_instance"` |

Example:

```hcl
data "aws_ami" "ubuntu" {
  most_recent = true

  # AMI lookup filters
}
```

A data source looks up an existing Ubuntu AMI rather than building an AMI itself.

The configuration also used:

```hcl
lifecycle {
  ignore_changes = [ami]
}
```

This prevents Terraform from proposing an instance update solely because the AMI lookup returns a different AMI later.

### 5.4 Variables and terraform.tfvars

Variables allow configuration values to differ between environments or engineers without changing the main Terraform code.

Example — the real variable from today's `variables.tf`:

```hcl
variable "my_ip" {
  description = "Your laptop's internet address, from https://checkip.amazonaws.com"
  type        = string

  validation {
    condition     = can(cidrhost("${var.my_ip}/32", 0))
    error_message = "my_ip must be 4 numbers with dots, for example 203.0.113.25. Open https://checkip.amazonaws.com on your laptop and copy what it shows."
  }
}
```

Example settings:

```hcl
my_ip = "203.0.113.25"
```

The `validation` block makes Terraform reject a malformed address before anything is even planned — fail fast on bad input.

The `/32` suffix is appended by `main.tf` itself (`cidr_blocks = ["${var.my_ip}/32"]`), so `terraform.tfvars` holds the bare address; `/32` CIDR notation represents exactly one IPv4 address.

The `terraform.tfvars` file contains personal configuration values and should not be committed to Git.

### 5.5 Output Blocks

Terraform outputs expose useful values after provisioning.

Examples include:
- Application URL.
- Security group ID.
- EC2 public IP.

A value can be retrieved using:

```bash
terraform output -raw door_id
```

This is particularly useful when combining Terraform with AWS CLI commands.

### 5.6 First-Boot Automation — User Data

The EC2 instance used a first-boot script through `user_data`.

The script automatically performed these operations:

1. Installed Docker and Git.
2. Cloned the application repository and built the ClaimDesk Docker image.
3. Generated a random database password — on the server itself, so nobody ever types it, sees it, or stores it in Git.
4. Started PostgreSQL with that password, on a private Docker network with no ports open to the outside.
5. Started the application on port 80, connected to the database.

This is an example of automated server provisioning.

Instead of manually connecting to an EC2 instance and installing dependencies, the machine initializes itself during startup.

---

## 6. Production Engineering Lessons

### 6.1 Infrastructure and Data Are Different

Rebuilding infrastructure does not automatically restore application data.

In this exercise:
- The EC2 instance was destroyed and recreated.
- The application returned successfully.
- The claims endpoint returned an empty array.

Production systems need:
- Persistent database storage.
- Automated database backups.
- Backup retention policies.
- Recovery procedures.
- Regular restoration testing.

S3 document storage and database persistence are separate concerns.

### 6.2 Partial Terraform Applies

My first EC2 provisioning attempt failed because the AWS account had reached its On-Demand vCPU quota.

However, the security group had already been created successfully.

Terraform recorded that resource in its state.

The next plan proposed only the missing resource.

**Lesson:** Terraform can track successfully created resources even when an apply operation fails partway through. Always inspect the resulting state and plan before retrying.

### 6.3 Shared AWS Account Quotas

The AWS account had an On-Demand vCPU quota of 8, which was already consumed by other users' resources.

Error:

```text
VcpuLimitExceeded
```

Deleting individual instances did not solve the issue because an Auto Scaling Group kept recreating them.

The actual resolution was coordination with the cluster owner, who removed the idle cluster and freed 4 vCPUs.

**Lesson:** Cloud quotas are shared account-level constraints. Investigate resource ownership before deleting anything.

### 6.4 Shared Resource Naming

Another issue occurred:

```text
InvalidGroup.Duplicate
```

The security group name `claimdesk-door` already existed in the VPC.

I inspected the resource and confirmed it was an orphan without attached instances before removing it.

**Lesson:** Always inspect ownership and dependencies before removing shared cloud resources.

### 6.5 Git Hygiene with Terraform

Files that should not be committed:

```gitignore
.terraform/
*.tfstate
*.tfstate.*
terraform.tfvars
```

Why?

| File | Reason |
|---|---|
| `.terraform/` | Contains downloaded provider and working-directory data |
| `*.tfstate*` | May contain sensitive infrastructure information |
| `terraform.tfvars` | Contains personal or environment-specific values |

The `storage.tf` file was also deliberately kept outside Git during the exercise to demonstrate that files existing only on one engineer's machine are not automatically transferred during a handover.

---

## 7. Commands Cheat Sheet

### Terraform commands

```bash
# Initialize Terraform
terraform init

# Preview infrastructure changes
terraform plan

# Apply infrastructure changes
terraform apply

# Destroy managed infrastructure
terraform destroy

# List managed resources
terraform state list

# Retrieve an output value
terraform output -raw door_id

# Measure infrastructure deployment time
time terraform apply
```

### AWS CLI — Inspect Running Instances

```bash
aws ec2 describe-instances \
  --region ap-south-1 \
  --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].{
    Id:InstanceId,
    Life:InstanceLifecycle,
    Name:Tags[?Key==`Name`]|[0].Value
  }'
```

### AWS CLI — Inspect Service Quotas

```bash
aws service-quotas list-service-quotas \
  --service-code ec2 \
  --region ap-south-1 \
  --query "Quotas[?contains(QuotaName, 'On-Demand')].{
    Name:QuotaName,
    Code:QuotaCode,
    Value:Value
  }"
```

### AWS CLI — Simulate an Insecure Firewall Change

```bash
aws ec2 authorize-security-group-ingress \
  --group-id $(terraform output -raw door_id) \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0
```

Note: This last command intentionally introduces an insecure rule for the drift-detection exercise. Do not use it in production.

---

## 8. Problems Encountered and Solutions

| Problem | Root cause | Resolution / Lesson |
|---|---|---|
| `VcpuLimitExceeded` | Shared account vCPU quota exhausted | Coordinate with resource owner |
| `InvalidGroup.Duplicate` | Existing security group with same name | Inspect dependencies and ownership before removal |
| Apply cancelled | Enter pressed instead of typing `yes` | Terraform requires explicit approval |
| Two clones, two remotes | State and workflow split across repository clones | Maintain one clone and one consistent workflow |
| Incorrect quota code | Assumed quota code was incorrect | List actual quotas instead of guessing |

---

## 9. Rules to Follow in Real Projects

1. Never approve a Terraform plan without reviewing it.
2. Pay special attention to `-/+` replacement operations.
3. Never commit Terraform state files or personal `.tfvars` files.
4. Never expose state files or sensitive configuration in reports or AI tools.
5. Inspect resource ownership before deleting anything in shared AWS accounts.
6. Maintain one consistent Git workflow per project.
7. Separate infrastructure configuration from persistent application data.
8. Use backups and recovery procedures for production databases.
9. Use Terraform plans to review infrastructure changes before execution.
10. Treat infrastructure changes as code-reviewable engineering decisions.

---

## 10. Final Outcome — What Day 3 Demonstrated

| Capability | Practical evidence |
|---|---|
| Infrastructure provisioning | Created EC2 and security group |
| Infrastructure extension | Added private S3 bucket |
| Drift detection | Terraform detected manually modified firewall rules |
| Drift remediation | Applied configuration and restored expected rules |
| Reproducibility | Destroyed and rebuilt infrastructure from fresh files |
| Automation | EC2 initialized the application using user data |
| Change impact analysis | Detected EC2 replacement from a configuration change |
| Troubleshooting | Resolved quota and duplicate-resource issues |

### The Most Important Takeaway

**Infrastructure as Code is not just about creating servers. It is about making infrastructure reproducible, reviewable, consistent, and maintainable.**

A production engineer should be able to answer three questions:

1. Can another engineer recreate this infrastructure?
2. Can we detect and correct unauthorized infrastructure changes?
3. Can we recover the application and its data independently?

Day 3 demonstrated the first two and exposed why the third requires a separate data durability strategy.

**End of Day 3 — Terraform and Infrastructure as Code.**