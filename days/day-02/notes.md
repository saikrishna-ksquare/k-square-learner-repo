# Day 2: Deploying ClaimDesk on Kubernetes (AWS EKS)

In this session I deployed ClaimDesk on **AWS EKS**, continuing from where Day 1 ended: the optimized image was already built and pushed to **Docker Hub** (`saikrishna120705/claimdesk:day1`). This day was about Kubernetes in practice: connecting to a managed cluster, writing and applying manifests, scheduling problems, self-healing pods, Services, ConfigMaps/Secrets, port forwarding and verifying an app end-to-end.

> **Environment note:** my setup uses AWS (EC2 + EKS, region `ap-south-1`) instead of the Google Cloud setup described in the Day 1 task text, and my registry is **Docker Hub** instead of a cloud container registry. All outputs below are from my own terminal.

## Table of Contents

1. Task Overview
2. AWS Services Used
3. Tools Already Prepared (Day 1 Setup)
4. Connecting to the EKS Cluster
5. Kubernetes Fundamentals
6. Kubernetes Architecture
7. Namespaces
8. The Kubernetes Manifests
9. Deployment Order and Applied Resources
10. Troubleshooting Part 1: Pods Stuck in Pending ("Too many pods")
11. Troubleshooting Part 2: The Second Node Would Not Launch (VcpuLimitExceeded)
12. The Fix: A Spot Node Group
13. Verifying the Final Deployment
14. Port Forwarding
15. Seeding the Database
16. Retrieving the Claims (API Verification)
17. Application Pod Failure Test (Pending)
18. PostgreSQL Pod Failure Test (Pending)
19. App Pod Failure vs Database Pod Failure
20. Security Notes
21. Operational Lessons (Git and AWS Quotas)
22. Key Learnings
23. Final Conclusion

## 1. Task Overview

ClaimDesk is an insurance claims management app with a Python (FastAPI) backend and PostgreSQL for storage.

At the start of this session the image was already on Docker Hub, but every attempt to run it on Kubernetes failed: the app pod was in `CrashLoopBackOff` and the new pods were `Pending`. The goal of this session was to get **2 ClaimDesk replicas + 1 PostgreSQL pod** all `1/1 Running`, and to verify the app end-to-end.

**Objectives**

- Connect to the EKS cluster with `kubectl` and understand what is running.
- Read and complete the Kubernetes manifests (ConfigMap, Secret, Deployments, Services).
- Deploy PostgreSQL and ClaimDesk declaratively with `kubectl apply`.
- Diagnose and fix pods stuck in `Pending` (pod-per-node limits).
- Diagnose and fix a node group that could not launch a second node (cloud vCPU quota).
- Access the app through port forwarding, seed 4 sample claims and read them back through the API.
- Understand self-healing (app pods) vs data durability (database pods).

## 2. AWS Services Used

| Service | Full form | What it does in my setup |
|---|---|---|
| EC2 | Elastic Compute Cloud | My Ubuntu control box (`sai-test`) where I run kubectl, git and the AWS CLI |
| EKS | Elastic Kubernetes Service | Managed Kubernetes cluster (`sai-cluster`) — AWS runs the control plane |
| IAM | Identity and Access Management | The node instance role that lets worker nodes join the cluster |
| VPC | Virtual Private Cloud | The network/subnets the worker nodes live in |
| Auto Scaling | — | The node group's ASG, which launches/terminates worker nodes |
| Service Quotas | — | Where the On-Demand vCPU limit lives (this caused the main outage of the day) |

**Registry choice: Docker Hub vs AWS ECR.** Both are container registries. Docker Hub is a general-purpose public registry; ECR is AWS-managed and integrates tightly with IAM and EKS. My image (`saikrishna120705/claimdesk:day1`) was already on Docker Hub from Day 1, and EKS can pull public Docker Hub images directly, so no ECR transfer was needed in my flow. If the cluster ever needs private images or rate-limit-free pulls, moving to ECR would be the natural next step.

## 3. Tools Already Prepared (Day 1 Setup)

The EC2 control box already had everything from the earlier setup, so no reinstallation was needed:

| Tool | Purpose | Verified with |
|---|---|---|
| AWS CLI | Talks to AWS (EKS, EC2, Service Quotas) | `aws --version` |
| kubectl | Talks to the Kubernetes API | `kubectl get nodes` |
| git | Version control, pushing to GitHub | `git status` |
| python3 + pip | Runs `scripts/seed.py` | `python3 --version` |

One thing that was **not** installed: the `httpx` Python library needed by the seed script — this caused an error later (section 15).

## 4. Connecting to the EKS Cluster

```bash
aws eks list-clusters --region ap-south-1
```

```json
{
    "clusters": ["nyshada-cluster", "sai-cluster"]
}
```

Two clusters exist in this account (the other one belongs to a teammate — I worked only in mine). kubectl was already pointed at the right one:

```bash
kubectl config current-context
```

```
arn:aws:eks:ap-south-1:598337577732:cluster/sai-cluster
```

A kubeconfig file (`~/.kube/config`) stores how kubectl reaches a cluster: the API server address, the authentication details and the current context.

## 5. Kubernetes Fundamentals

Kubernetes is a **container orchestration platform**: it schedules containers across machines, restarts what fails, keeps the desired number of replicas and gives stable networking.

| Docker | Kubernetes |
|---|---|
| Builds container images | Deploys containerized applications |
| Runs one container | Manages many pods across many nodes |
| Packages app + dependencies | Maintains desired state (replicas, recovery) |
| Pushes images to a registry | Pulls images from a registry |

| Concept | Explanation |
|---|---|
| Cluster | All machines managed by Kubernetes |
| Node | One worker machine where pods run |
| Pod | Smallest deployable unit; holds one or more containers |
| Deployment | Declares the desired state of an app (image, replicas) |
| ReplicaSet | Created by a Deployment; keeps the replica count correct |
| Service | A stable network address in front of pods |
| ConfigMap / Secret | Configuration (non-sensitive / sensitive) injected into pods |
| Manifest | YAML file describing resources declaratively |

How they connect:

```text
Deployment (desired state)
   └── ReplicaSet (keeps the replica count)
         ├── Pod 1 -> claimdesk container
         └── Pod 2 -> claimdesk container
```

## 6. Kubernetes Architecture

```text
        ┌─────────────────────────────────────┐
        │   EKS-managed control plane         │
        │   API server | Scheduler | etcd     │
        └──────────────────┬──────────────────┘
                           │
        ┌──────────────────┼──────────────────┐
        v                  v                  v
  ┌───────────┐     ┌───────────┐      ┌───────────┐
  │  Node 1   │     │  Node 2   │      │  Node 3   │
  │ kubelet   │     │ kubelet   │      │ kubelet   │
  │ aws-node  │     │ aws-node  │      │ aws-node  │
  │ kube-proxy│     │ kube-proxy│      │ kube-proxy│
  │ pods      │     │ pods      │      │ pods      │
  └───────────┘     └───────────┘      └───────────┘
```

| Component | Purpose |
|---|---|
| API server | Receives every Kubernetes request (kubectl talks to it) |
| Scheduler | Decides which node runs a new pod |
| Controller manager | Keeps actual state = desired state (this is what replaced my dead pod) |
| etcd | Stores all cluster state |
| kubelet | Node agent; runs/monitors the assigned pods |
| kube-proxy | Service networking on each node |

In EKS, AWS manages the control plane; I only manage worker nodes and workloads.

## 7. Namespaces

A namespace logically separates resources inside one cluster. Standard namespaces: `default` (where resources land without `-n`), `kube-system` (system components), `kube-public`, `kube-node-lease`.

```bash
kubectl get namespaces
```

My ClaimDesk and PostgreSQL resources run in the **`default`** namespace, so no `-n` flag was needed anywhere. On a shared cluster, giving each person/team their own namespace would be the cleaner convention — worth adopting in a future iteration of this project.

## 8. The Kubernetes Manifests

Three YAML files in `claims-app/k8s/` define everything:

| File | Contains |
|---|---|
| `config.yaml` | ConfigMap `claimdesk-config` + Secret `claimdesk-secret` |
| `postgres.yaml` | PostgreSQL Deployment + Service |
| `app.yaml` | ClaimDesk Deployment (2 replicas) + Service |

### 8.1 config.yaml — ConfigMap and Secret

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: claimdesk-config
data:
  APP_ENV: "dev"
---
apiVersion: v1
kind: Secret
metadata:
  name: claimdesk-secret
type: Opaque
stringData:
  POSTGRES_PASSWORD: "CHANGE_ME"
  DATABASE_URL: "postgresql://claims:CHANGE_ME@postgres:5432/claims"
```

- The **ConfigMap** holds non-sensitive settings (`APP_ENV=dev`).
- The **Secret** holds credentials. I filled both `CHANGE_ME` placeholders with the **same** password — they must match, or the app cannot authenticate to the database.
- Anatomy of the URL: `postgresql://claims:PASSWORD@postgres:5432/claims` → user `claims`, password, host `postgres` (the **Service name** acts as the DNS name), port 5432, database `claims`.
- The real password exists **only on my VM, uncommitted**. The copy on GitHub keeps placeholders — the Day 1 task explicitly forbids uploading the real one. (An accidental early commit of a config file was caught and removed before it was ever pushed.)

### 8.2 postgres.yaml — the database

Key points (file was complete; I read and applied it):

```yaml
image: postgres:16-alpine
env:
  POSTGRES_PASSWORD:
    valueFrom:
      secretKeyRef: {name: claimdesk-secret, key: POSTGRES_PASSWORD}
volumeMounts:
  - name: data
    mountPath: /var/lib/postgresql/data
volumes:
  - name: data
    emptyDir: {}
```

- The password is injected from the **Secret** (never hardcoded).
- `emptyDir` is storage that **lives and dies with the pod** — intentional in this exercise, so the failure test shows data loss. Days 2/4 of the course replace it with persistent storage.

### 8.3 app.yaml — the application (two required changes)

```yaml
spec:
  replicas: 2                     # was 1 — we want redundancy
  ...
        image: docker.io/saikrishna120705/claimdesk:day1
```

- **Change 1:** `replicas: 1 → 2` — if one pod fails, the other keeps serving.
- **Change 2:** the image address. The starter file pointed at a Google Artifact Registry path with a placeholder project ID; I replaced it with my real Docker Hub image: `docker.io/saikrishna120705/claimdesk:day1`.
- Env wiring: `APP_ENV` from the ConfigMap, `DATABASE_URL` from the Secret, plus `ENABLE_CRASH_ENDPOINT=true` (class demo only — never in production).
- Service: `port: 80 → targetPort: 8000`, selector `app: claimdesk`.

## 9. Deployment Order and Applied Resources

Order matters: configuration first (the Secret the database needs), then the database, then the app.

```bash
kubectl apply -f k8s/config.yaml -f k8s/postgres.yaml
kubectl apply -f k8s/app.yaml
```

Actual output:

```
configmap/claimdesk-config unchanged
secret/claimdesk-secret configured
deployment.apps/postgres unchanged
service/postgres unchanged
deployment.apps/claimdesk configured
service/claimdesk unchanged
```

`configured` vs `created` shows declarative power: the resources already existed, and `apply` updated only what changed (the Secret's password, the Deployment's replicas/image).

## 10. Troubleshooting Part 1: Pods Stuck in Pending ("Too many pods")

After applying, both the new app pod and the postgres pod stayed `Pending`:

```bash
kubectl describe pod postgres-5b8785d7fd-lsnnw
kubectl describe pod claimdesk-7b559979d4-5r8vn
```

Events from both:

```
Warning  FailedScheduling  default-scheduler
0/1 nodes are available: 1 Too many pods.
preemption: 0/1 nodes are available: 1 No preemption victims found for incoming pod.
```

**"Too many pods" is not a CPU/memory problem.** On EKS every pod consumes a pod-IP from the node's network interfaces, so each instance type has a hard pod cap. Checking it:

```bash
kubectl get node -o custom-columns=NAME:.metadata.name,INSTANCE:.status.nodeInfo.instanceType,MAXPODS:.status.capacity.pods
```

```
NAME                                           MAXPODS
ip-192-168-26-37.ap-south-1.compute.internal   4
```

The single node allowed only **4 pods**, and all slots were occupied:

| Pod on the node | Type |
|---|---|
| `aws-node` | EKS system |
| `kube-proxy` | EKS system |
| `coredns` | EKS system |
| `claimdesk-5f78b867fc-246qh` (CrashLoopBackOff) | my old app pod — still holding a slot even while crashing |

I needed **3** new pods (2 ClaimDesk + 1 Postgres) with only 0–1 free slots. Conclusion: the cluster needed a **second node**.

## 11. Troubleshooting Part 2: The Second Node Would Not Launch (VcpuLimitExceeded)

I scaled my managed node group to 2:

```bash
aws eks update-nodegroup-config --cluster-name sai-cluster \
  --nodegroup-name sai-nodegroup \
  --scaling-config minSize=2,maxSize=2,desiredSize=2 --region ap-south-1
```

The update was accepted (`status: InProgress`) but the second node never appeared, and the node group went `DEGRADED`:

```bash
aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name eks-sai-nodegroup-58d13c37-4215-10cc-d059-f4c76935c129 \
  --region ap-south-1 --output text --query 'Activities[].Cause'
```

The ASG retried the launch roughly every 4 minutes for over an hour — every attempt failed. The exact reason came from the node group health:

```bash
aws eks describe-nodegroup --cluster-name sai-cluster \
  --nodegroup-name sai-nodegroup --region ap-south-1 \
  --query 'nodegroup.health.issues[].{Code:code,Message:message}'
```

```json
{
    "Code": "AsgInstanceLaunchFailures",
    "Message": "Could not launch On-Demand Instances. VcpuLimitExceeded - You have
    requested more vCPU capacity than your current vCPU limit of 8 allows for the
    instance bucket that the specified instance type belongs to."
}
```

**Root cause:** the account's On-Demand vCPU quota is **8**, and the account already runs 5 × `t3.micro` (2 vCPU each = 10 vCPU) — including instances belonging to other users, which I must not touch. With usage already over the limit, **no new On-Demand instance could ever launch**, so the ASG retried forever.

Listing all running instances confirmed the math:

```bash
aws ec2 describe-instances --region ap-south-1 \
  --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].{Id:InstanceId,Type:InstanceType,Name:Tags[?Key==`Name`]|[0].Value}'
```

| Instance | Type | Name |
|---|---|---|
| i-06ee0… | t3.micro | nyshada-cluster node |
| i-0ee6d… | t3.micro | sai-cluster node (mine) |
| i-0550… | t3.micro | productionTest |
| i-0f07… | t3.micro | sai-test (my control box) |
| i-0303… | t3.micro | nyshada-cluster node |

A Service Quotas increase request (`L-1216C45A`, desired 16) was filed — but approval timing is out of my control, so I used a faster, zero-impact fix.

## 12. The Fix: A Spot Node Group

**Spot instances use a separate vCPU quota from On-Demand.** Checking it:

```bash
aws service-quotas list-service-quotas --service-code ec2 --region ap-south-1 \
  --query "Quotas[?contains(QuotaName, 'Spot')].{Name:QuotaName,Code:QuotaCode,Value:Value}"
```

→ *"All Standard (A, C, D, H, I, M, R, T, Z) Spot Instance Requests" (`L-34B43A08`) = **8.0**, with zero Spot usage.*

So I created a second managed node group using **Spot capacity**, reusing my existing node IAM role and subnets:

```bash
aws eks create-nodegroup --cluster-name sai-cluster \
  --nodegroup-name sai-spot-ng --region ap-south-1 \
  --node-role arn:aws:iam::598337577732:role/eksctl-sai-cluster-nodegroup-sai-n-NodeInstanceRole-uGe12KnuBvn4 \
  --subnets subnet-002f743e3b034ee50 subnet-089c0defc9fb3b32f \
  --scaling-config minSize=2,maxSize=2,desiredSize=2 \
  --instance-types t3.micro --capacity-type SPOT \
  --ami-type AL2023_x86_64_STANDARD
```

Result: `"status": "CREATING"`, and within minutes both Spot nodes joined the cluster. To stop the On-Demand group's endless failing retries, I scaled it back to its real size:

```bash
aws eks update-nodegroup-config --cluster-name sai-cluster \
  --nodegroup-name sai-nodegroup \
  --scaling-config minSize=1,maxSize=2,desiredSize=1 --region ap-south-1
```

**Why this was the right fix:** it touched nobody else's instances, needed no approval, cost almost nothing (Spot t3.micro), and the pods are lab workloads where Spot interruption risk is acceptable.

## 13. Verifying the Final Deployment

```bash
kubectl get nodes
```

```
NAME                                            STATUS   ROLES    VERSION
ip-192-168-19-243.ap-south-1.compute.internal   Ready    <none>   v1.37.3-eks-ea69a9e
ip-192-168-26-37.ap-south-1.compute.internal    Ready    <none>   v1.37.3-eks-ea69a9e
ip-192-168-62-78.ap-south-1.compute.internal    Ready    <none>   v1.37.3-eks-ea69a9e
```

Three nodes: 1 On-Demand + 2 Spot. Then:

```bash
kubectl get pods -o wide
```

```
NAME                        READY   STATUS    RESTARTS   IP              NODE
claimdesk-c75d4664b-kv2dj   1/1     Running   0          192.168.1.113   ip-192-168-19-243...
claimdesk-c75d4664b-sqsxq   1/1     Running   0          192.168.42.15   ip-192-168-62-78...
postgres-5b8785d7fd-lsnnw   1/1     Running   0          192.168.7.82    ip-192-168-26-37...
```

**All three pods `1/1 Running`**, and the two ClaimDesk replicas landed on **different nodes** — so a single node failure cannot take the app offline. The old `CrashLoopBackOff` pod (`claimdesk-5f78b867fc-246qh`) disappeared on its own: once the new pods went Ready, the Deployment terminated the old one. That is self-healing observed live, with no manual restart.

Common pod statuses I met along the way:

| Status | Meaning |
|---|---|
| Pending | Scheduler cannot place the pod (my case: no pod slots) |
| ContainerCreating | Image pulled, container starting |
| Running | Working |
| CrashLoopBackOff | Container starts, crashes, restarts with growing backoff (my old pod) |
| ImagePullBackOff | Image cannot be pulled (wrong address / private registry) |

## 14. Port Forwarding

The `claimdesk` Service is a `ClusterIP` — reachable only inside the cluster. Port forwarding tunnels a local port to it:

```bash
kubectl port-forward svc/claimdesk 8080:80 &
```

```
Forwarding from 127.0.0.1:8080 -> 8000
Forwarding from [::1]:8080 -> 8000
```

```text
EC2 localhost:8080 → claimdesk Service (port 80) → one ClaimDesk pod (port 8000)
```

Notes: `8080` is my local port, `80` the Service port, and the Service forwards to the container's `8000`. Port-forward is a **development tool** — it pins to one pod and is not a production ingress. Health endpoint for a quick check: `curl localhost:8080/health`.

## 15. Seeding the Database

Seeding = inserting sample data so there is something to read. ClaimDesk ships a seed script:

```bash
python3 scripts/seed.py http://localhost:8080
```

**Error encountered (real):**

```
ModuleNotFoundError: No module named 'httpx'
```

The script uses `httpx` to send HTTP requests. On this Ubuntu 24.04 box pip was missing too, and the default `pip install` was blocked by the PEP 668 "externally managed environment" guard; a first install also failed because pip tried to uninstall a Debian-owned package. The working sequence:

```bash
apt update && apt install -y python3-pip
pip3 install --break-system-packages --ignore-installed httpx
python3 scripts/seed.py http://localhost:8080
```

Actual output:

```
created claim 1 Priya Nair
created claim 2 Arjun Mehta
created claim 3 Fatima Shaikh
created claim 4 Rahul Verma
```

(The script POSTs each sample claim to `/claims`; the app writes them into PostgreSQL.)

## 16. Retrieving the Claims (API Verification)

```bash
curl -s localhost:8080/claims
```

Actual output:

```json
[{"policy_number":"MM-POL-40112","customer_name":"Rahul Verma","claim_type":"travel","amount":"18200.00","description":"Lost baggage, Delhi to Singapore","id":4,"status":"submitted"},
 {"policy_number":"MM-POL-31877","customer_name":"Fatima Shaikh","claim_type":"property","amount":"76000.00","description":"Water leak from upstairs flat","id":3,"status":"submitted"},
 {"policy_number":"MM-POL-20981","customer_name":"Arjun Mehta","claim_type":"health","amount":"128500.00","description":"Knee surgery, planned","id":2,"status":"submitted"},
 {"policy_number":"MM-POL-10234","customer_name":"Priya Nair","claim_type":"motor","amount":"45000.00","description":"Rear bumper damage, parking lot","id":1,"status":"submitted"}]
```

| ID | Customer | Type | Amount |
|---|---|---|---|
| 1 | Priya Nair | motor | 45,000.00 |
| 2 | Arjun Mehta | health | 128,500.00 |
| 3 | Fatima Shaikh | property | 76,000.00 |
| 4 | Rahul Verma | travel | 18,200.00 |

This proves the full path works: **curl → port-forward → Service → app pod → postgres Service → PostgreSQL pod → data written and read back.**

## 17. Application Pod Failure Test (Pending)

⏳ **Status: PENDING** — deliberately skipped this session to protect the running environment; the observations below are theory, plus one real observation already made.

- **Theory:** deleting one claimdesk pod makes the ReplicaSet see 1/2 replicas and create a replacement with a new name/IP (possibly on another node). The 4 claims survive — they live in PostgreSQL, not in the app pod. If the port-forward was pinned to the deleted pod, it dies and must be restarted.
- **Real supporting observation from today:** the old crash-looping pod `claimdesk-5f78b867fc-246qh` was replaced **automatically** by the Deployment once the corrected pods became Ready — the same self-healing mechanism, observed live during the rollout (old pod vanished, new pods `c75d4664b-*` appeared on two different nodes, with no manual restart).

## 18. PostgreSQL Pod Failure Test (Pending)

⏳ **Status: PENDING** — not run this session; below is the expected behavior based on the manifest design.

- Deleting the postgres pod deletes its `emptyDir` volume → **all claims are wiped**. Kubernetes replaces the pod automatically, but the replacement starts with an empty database → `GET /claims` would return `[]`.
- Kubernetes can recreate a pod, but it cannot resurrect data stored in a deleted ephemeral volume.
- **The fix (upcoming days):** `PersistentVolume` + `PersistentVolumeClaim` (+ `StorageClass`, e.g. Amazon EBS) so a replacement database pod reconnects to existing storage, plus regular backups.

## 19. App Pod Failure vs Database Pod Failure

| Aspect | App pod failure | Database pod failure |
|---|---|---|
| Pod recreated automatically | Yes | Yes |
| Another replica already running | Yes (2 replicas) | No (1 replica) |
| Does the pod hold the data? | No | Yes (emptyDir) |
| Data lost on pod deletion | No | Yes |
| Main concept | **Availability** (redundancy) | **Durability** (persistence) |
| Proper solution | Replicas + self-healing | Persistent volumes + backups |

**The key insight of this day:** self-healing restores *pods*, not *data*. Application availability and data durability are two different problems needing two different mechanisms.

## 20. Security Notes

- The real database password exists only on my VM, as an **uncommitted** change; the GitHub copy of `config.yaml` keeps `CHANGE_ME` placeholders.
- `config.yaml` must never be force-added, and the local backup archive (`k8s-configs.tar.gz`) containing it must never be committed.
- Secrets in YAML are only a Day-1-level simplification — base64/`stringData` is not encryption. Proper secret handling is scheduled for a later day.
- AWS credentials and `.pem` keys never go into the repo either.

## 21. Operational Lessons (Git and AWS Quotas)

Two non-Kubernetes problems cost real time today — recording them so they don't repeat:

1. **Pushing to the wrong remote.** My VM clone's `origin` pointed at a teammate's repo (`ayushrajsd/...`), so `git push` failed with `403 Permission denied`. Fix: `git remote set-url origin <my-fork-url>`. Lesson: always check `git remote -v` before blaming credentials.
2. **Two clones of the same repo** (one under `/root/fde`, one under `/home/ubuntu`) caused a divergent-history push rejection (`fetch first`) and nearly caused a stray duplicate commit to be published. Fix: `git pull --rebase origin main` before pushing, `git reset --hard origin/main` to discard an unwanted stray commit, and from now on: **one clone, one workflow.**
3. **Read the full error chain.** `Pending` → scheduler message → pod capacity → node group health → ASG activities → quota. Each layer pointed at the next; guessing would have wasted hours.

## 22. Key Learnings

1. Deployments → ReplicaSets → Pods: the desired-state chain that makes self-healing possible.
2. Services give stable DNS names (`postgres`) even as pod IPs change — that's how the app finds the database.
3. ConfigMaps and Secrets inject configuration from outside the image.
4. Pod density on EKS is limited by ENI/IP addresses per instance type (`MAXPODS=4` on t3.micro), not just CPU/RAM.
5. Cloud quotas are real deployment blockers; Spot vs On-Demand use different quota buckets.
6. `kubectl describe pod` (Events section) is the first place to look for scheduling problems.
7. `emptyDir` storage is ephemeral — fine for demos, unacceptable for databases in production.
8. Port forwarding is a dev-time bridge into ClusterIP Services.

## 23. Final Conclusion

I deployed ClaimDesk on AWS EKS with 2 application replicas and 1 PostgreSQL pod, all `1/1 Running`, spread across multiple worker nodes (including two Spot nodes I added to work around an account vCPU quota). I diagnosed a scheduler failure (`Too many pods`) through to its root cause (`VcpuLimitExceeded`) and solved it without waiting for a quota approval or touching anyone else's resources. I then verified the application end-to-end through port-forwarding: health, seeding of 4 sample claims, and reading them back through the API.

The failure experiments (deleting an app pod; deleting the database pod) are pending and will be completed in a later session; the underlying mechanisms were already observed live during the rollout, and the expected outcomes are documented above with the reasoning. The day's biggest takeaway: **Kubernetes keeps applications available by design, but keeps data durable only if you design for it.**
