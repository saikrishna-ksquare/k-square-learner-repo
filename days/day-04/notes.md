
# Day 4 — Kubernetes Application Lifecycle Management
## ClaimDesk v1 → v2 → v1

> **Client scenario — Meridian Mutual**
>
> Ramesh Iyer has seen ClaimDesk running (Day 2) and rebuilt from source (Day 3). He now asks four questions that every production application owner eventually asks:
>
> 1. How do we release a new application version without planned downtime?
> 2. What happens when a newly released version contains a defect?
> 3. How do we handle increasing or decreasing traffic?
> 4. What happens when a Pod or container fails at 2 AM?
>
> **Today's answer: Kubernetes Deployments.**
>
> We will demonstrate rolling updates, rollbacks, manual scaling, and self-healing on our two-node Kubernetes cluster.
>
> Our primary application is ClaimDesk, backed by PostgreSQL. We will track one claim record through the application lifecycle and distinguish application availability from database durability.

---

## Learning Objectives

By the end of this lab, I should be able to:

- Explain the Deployment → ReplicaSet → Pod relationship.
- Build, tag, publish, and distinguish application image versions.
- Deploy an application using Kubernetes Deployments, Secrets, and Services.
- Understand how Kubernetes performs rolling updates.
- Inspect ReplicaSets during an application release.
- Roll back a defective application version.
- Scale application replicas without changing the image version.
- Distinguish container restarts from Pod replacement.
- Understand how Kubernetes controllers reconcile desired and actual state.
- Identify the limitations of applications backed by non-persistent databases.
- Troubleshoot common deployment, networking, and scheduling problems.

**Lab environment**

| Component | Configuration |
|---|---|
| Application | ClaimDesk |
| Container registry | Docker Hub |
| Image repository | `saikrishna120705/claimdesk` |
| Application versions | `day1`, `v1`, `v2` |
| Orchestration | Kubernetes |
| Cluster | Two nodes |
| Control-plane node | `kmaster` |
| Worker node | `kworkwer` |
| Application Deployment | `claimdesk` |
| Initial desired replicas | 2 |
| Database | PostgreSQL 16 |
| Service | NodePort |
| NodePort | `30080` |
| Application container port | `8000` |
| Database connection | `DATABASE_URL` |

---

# 1. Day 4 Architecture — The Complete Workflow

Today's lab follows three major stages:

1. Build and publish application versions.
2. Deploy the application to Kubernetes.
3. Manage the complete application lifecycle.

## 1.1 Complete lab workflow

```mermaid
flowchart TD
    A["Existing ClaimDesk source"] --> B["Task 1: Test existing v1"]
    B --> C["Tag day1 as v1"]
    C --> D["Push v1 to Docker Hub"]

    D --> E["Task 2: Modify application"]
    E --> F["Build v2 image"]
    F --> G["Push v2 to Docker Hub"]

    G --> H["Task 3: Deploy v1"]
    H --> I["Deployment + Secret"]
    I --> J["Two application Pods"]
    J --> K["NodePort Service"]
    K --> L["Create and verify claim"]

    L --> M["Task 4: Rolling update"]
    M --> N["v1 ReplicaSet → v2 ReplicaSet"]

    N --> O["Task 5: Rollback"]
    O --> P["Restore v1 template"]

    P --> Q["Task 6: Manual scaling"]
    Q --> R["2 → 5 → 1 replicas"]

    R --> S["Task 7: Self-healing"]
    S --> T["Delete Pod"]
    S --> U["Crash container"]

    T --> V["ReplicaSet creates replacement"]
    U --> W["Kubelet restarts container"]

    V --> X["Verify application recovery"]
    W --> X
```

## 1.2 Deployment hierarchy

The central Kubernetes relationship:

```mermaid
flowchart TD
    A["Deployment<br/>Desired state: 2 replicas, image v1"]
    B["ReplicaSet<br/>Maintains the required Pod count"]
    C["Pod 1<br/>ClaimDesk container"]
    D["Pod 2<br/>ClaimDesk container"]

    A --> B
    B --> C
    B --> D
```

A Deployment manages ReplicaSets, and ReplicaSets manage Pods.

| Kubernetes object | Responsibility |
|---|---|
| Deployment | Manages application releases, desired replica count, and rollout history |
| ReplicaSet | Ensures the required number of matching Pods exists |
| Pod | Smallest deployable Kubernetes unit, containing one or more containers |
| Container | Runs the actual application process |

### What happens when something changes?

```mermaid
flowchart TD
    A["Kubernetes observes a change"] --> B{"What changed?"}

    B -->|"Image or Pod template"| C["Create a new ReplicaSet"]
    B -->|"Replica count"| D["Update desired count"]
    B -->|"Pod disappears"| E["ReplicaSet creates replacement"]
    B -->|"Container process crashes"| F["Kubelet restarts container"]

    C --> G["New application generation"]
    D --> H["Same ReplicaSet"]
    E --> I["New Pod identity"]
    F --> J["Same Pod object"]
```

**Important distinction:**

- Changing the Pod template creates a new Deployment revision and normally a new ReplicaSet.
- Changing only the replica count does not create a new application version.
- Deleting a managed Pod does not delete the Deployment.
- A container restart does not necessarily create a new Pod.

---

# 2. Task 1 — v1: Prove It, Tag It, and Publish It

## 2.1 Objective

The assignment allowed reuse of an already-published image. My Day 1 image was suitable.

However, I did not directly assume that the image worked. I first tested it independently using plain Docker.

This established that the application could run before Kubernetes became involved.

**Environment:** `kmaster`

## 2.2 Start PostgreSQL and the application

Create a dedicated Docker network:

```bash
sudo docker network create claims-net
```

Start PostgreSQL:

```bash
sudo docker run -d \
  --name claims-db \
  --network claims-net \
  -e POSTGRES_USER=postgres \
  -e POSTGRES_PASSWORD=... \
  -e POSTGRES_DB=claimdesk \
  postgres:16-alpine
```

Start ClaimDesk v1:

```bash
sudo docker run -d \
  --name claimdesk-v1 \
  --network claims-net \
  -p 8080:8000 \
  -e DATABASE_URL='postgresql://postgres:...@claims-db:5432/claimdesk' \
  saikrishna120705/claimdesk:day1
```

### Architecture at this stage

```mermaid
flowchart LR
    A["Client / curl"] -->|"localhost:8080"| B["ClaimDesk v1<br/>Container port 8000"]
    B -->|"DATABASE_URL"| C["PostgreSQL<br/>claims-db:5432"]

    B --- D["Docker network<br/>claims-net"]
    C --- D
```

## 2.3 Verify the application

The following API operations were tested:

| API | Expected behavior | Observed result |
|---|---|---|
| `GET /health` | Health verification | `{"status":"ok"}` |
| `GET /claims` | Retrieve claims | `[]` |
| `POST /claims` | Create a claim | Claim ID 1, status submitted |
| `GET /claims` | Retrieve created claim | Previously created claim returned |

The important part was verifying the complete database interaction rather than only checking whether the container started.

![v1 tested standalone: health, empty list, POST, retrieval](day4-01-v1-docker-test.png)

*Evidence 01 — v1 running independently on Docker, with successful health and GET/POST operations.*

## 2.4 Tag the existing image as v1

```bash
sudo docker tag \
  saikrishna120705/claimdesk:day1 \
  saikrishna120705/claimdesk:v1
```

Publish the tag:

```bash
sudo docker push saikrishna120705/claimdesk:v1
```

Observed digest:

```text
v1: digest: sha256:8fc1a7d5ca19...
Every layer: Already exists
```

![Docker Hub with the v1 tag](day4-02-dockerhub-v1.png)

*Evidence 02 — Docker Hub displaying both day1 and v1 tags.*

## 2.5 Important concept — Image tags versus image digests

A Docker image tag is a human-readable reference to an image.

An image digest identifies the image content.

For example:

```text
day1 ─────┐
          ├──── sha256:8fc1a7d5ca19...
v1 ───────┘
```

Both tags refer to the same image content.

This explains why Docker Hub reported `Already exists`: the layers were already present.

**Why this matters in Kubernetes:**

Kubernetes uses the image reference in the Pod template. A change from v1 to v2 tells Kubernetes to deploy a different application image.

For production releases, immutable digest references are even stronger than mutable tags because they identify exact image content.

---

# 3. Task 2 — v2: Modify the Application and Build a New Image

## 3.1 Requirement

The new requirement:

> The claim description returned by `GET /claims` must be displayed in lowercase.

The modification was made in:

```text
claims-app/app/main.py
```

The scope was deliberately limited:

- `GET /claims` returns lowercase descriptions.
- `GET /claims/{id}` retains the original description format.
- PostgreSQL continues storing the original text.

## 3.2 Application code modification

**Before — v1**

```python
return conn.execute(
    "SELECT * FROM claims ORDER BY id DESC LIMIT %s",
    (limit,)
).fetchall()
```

**After — v2**

```python
rows = conn.execute(
    "SELECT * FROM claims ORDER BY id DESC LIMIT %s",
    (limit,)
).fetchall()

# v2: lowercase is a presentation-layer rule.
# The original database value remains unchanged.
return [
    {
        **row,
        "description": row["description"].lower()
    }
    for row in rows
]
```

## 3.3 Why modify the application instead of PostgreSQL?

This is an important software architecture decision.

The database should retain the original business data. Formatting can be handled by the application layer.

```mermaid
flowchart TD
    A["PostgreSQL"] --> B["Original stored description"]
    B --> C["ClaimDesk application"]

    C --> D["v1 response"]
    C --> E["v2 response"]

    D --> F["Original capitalization"]
    E --> G["Lowercase description"]
```

Example:

**Stored database value:**

```text
Laptop screen cracked during delivery
```

**v1 response:**

```json
{
  "description": "Laptop screen cracked during delivery"
}
```

**v2 response from GET /claims:**

```json
{
  "description": "laptop screen cracked during delivery"
}
```

The database value remains unchanged.

This allows the same database row to be presented differently by different application versions.

## 3.4 Source control and image build

The change was committed to my fork:

```text
Commit: 5f4a55e
```

The image was built from the Git clone rather than an undocumented VM modification.

```bash
sudo docker build \
  -t saikrishna120705/claimdesk:v2 .
```

Observed build time:

```text
11.0 seconds
```

The Day 1 multi-stage Dockerfile was reused:

```mermaid
flowchart TD
    A["Application source"] --> B["Docker build stage"]
    B --> C["Install/build dependencies"]
    C --> D["Runtime stage"]
    D --> E["Non-root appuser"]
    E --> F["ClaimDesk v2 image"]
```

This retains the separation between the build environment and the smaller runtime image.

## 3.5 Test v2 using the same database

The key experiment was to change the application image without changing the underlying database.

| Endpoint | v2 behavior |
|---|---|
| `GET /claims` | Lowercase description |
| `GET /claims/1` | Original capitalization |

![v2 docker test: lowercase list, original-format single claim](day4-03-v2-docker-test.png)

*Evidence 03 — The same stored record has different representations depending on the endpoint.*

## 3.6 Publish v2

```bash
sudo docker push saikrishna120705/claimdesk:v2
```

Observed digest:

```text
v2: sha256:3424271bafdb...
v1: sha256:8fc1a7d5ca19...
```

These are different image digests.

![Docker Hub containing both v1 and v2](day4-04-dockerhub-v1-v2.png)

*Evidence 04 — Both versions are available in the same Docker Hub repository.*

### What this experiment proves

| Property | v1 | v2 |
|---|---|---|
| Image tag | `v1` | `v2` |
| Image digest | `8fc1a7d5ca19...` | `3424271bafdb...` |
| List description | Original format | Lowercase |
| Database modification | No | No |
| Image content | Original | Updated |

**Key takeaway:** Versioning creates a controlled boundary between application releases. Kubernetes can replace the application image without requiring a database schema or stored-data change.

---

# 4. Task 3 — Deploy v1 on the Kubernetes Cluster

## 4.1 Inspect the existing environment before cleanup

Morning practice had left several Kubernetes objects behind.

Instead of deleting everything blindly, I inspected the existing resources and decided which objects could be reused.

| Object | Decision | Reason |
|---|---|---|
| `postgres` Deployment and Service | Keep | PostgreSQL was already running and accessible |
| `postgres-secret` | Keep | Existing PostgreSQL configuration |
| `claimdesk-secret` | Keep | Contains the `DATABASE_URL` required by ClaimDesk |
| `claimdeploy` Deployment | Delete | It used the instructor's image and had three replicas |
| `claim-service` Service | Delete and recreate | It selected `app=claimdeploy`, not `app=claimdesk` |
| `saipod` bare Pod | Delete | Unmanaged practice Pod; no controller would recreate it |

### Why delete the Deployment instead of deleting its Pods?

A Deployment owns a ReplicaSet, which owns its Pods.

Deleting only a managed Pod does not remove the desired replica count. The ReplicaSet notices the missing Pod and creates another one.

```mermaid
flowchart TD
    A["Deployment: 3 replicas"] --> B["ReplicaSet"]
    B --> C["Pod 1"]
    B --> D["Pod 2"]
    B --> E["Pod 3"]

    D --> F["Delete Pod 2"]
    F --> G["ReplicaSet detects only 2 Pods"]
    G --> H["Replacement Pod created"]
    H --> I["Desired count restored to 3"]
```

To remove the complete application workload, delete the Deployment:

```bash
kubectl delete deployment claimdeploy
```

This removes the Deployment-managed ReplicaSet and Pods through Kubernetes ownership and garbage-collection behavior.

**Operational rule:** Delete the controller when you intend to remove the workload. Delete an individual Pod when you intentionally want to test recovery.

## 4.2 Create the ClaimDesk Deployment

```bash
kubectl create deployment claimdesk \
  --image=saikrishna120705/claimdesk:v1 \
  --replicas=2
```

At this point, the Deployment has the image reference and replica count, but the application also needs its database connection configuration.

## 4.3 Inject database configuration from a Secret

```bash
kubectl set env deployment/claimdesk \
  --from=secret/claimdesk-secret
```

This injects the Secret's key-value pairs as environment variables into the application containers.

In our case, the important variable is:

```text
DATABASE_URL
```

Why use a Secret?

- Avoid hardcoding credentials into application images.
- Keep environment-specific configuration outside the image.
- Reuse the same application image across environments.
- Control access to sensitive configuration through Kubernetes RBAC.

**Production note:** Kubernetes Secrets are not automatically encrypted merely because they are called Secrets. Configure encryption at rest, RBAC restrictions, and an appropriate external secret-management strategy.

## 4.4 Wait for the rollout

```bash
kubectl rollout status deployment/claimdesk
```

Inspect resources:

```bash
kubectl get deployments
kubectl get pods -o wide
kubectl get services
kubectl get replicasets
```

### Important observation: Secret injection caused another rollout

The initial Deployment template did not contain the database environment variable.

The application therefore started without the required configuration.

Some revision-1 Pods entered an `Error` state.

When I ran `kubectl set env`, Kubernetes changed the Pod template. That change triggered another Deployment revision and another ReplicaSet.

This demonstrates an important Kubernetes principle:

> A change to the Pod template can create a new ReplicaSet, even when the container image has not changed.

## 4.5 Expose ClaimDesk through a NodePort Service

Apply the existing Service manifest:

```bash
kubectl apply -f claimdesk-service.yaml
```

The Service configuration exposes:

```text
NodePort:          30080
Service port:      80
Target port:       8000
Application port:  8000
```

### Request routing architecture

```mermaid
flowchart LR
    A["Client"] -->|"Node IP:30080"| B["NodePort"]
    B --> C["Kubernetes Service"]
    C --> D["Ready Pod 1:8000"]
    C --> E["Ready Pod 2:8000"]

    D --> F["ClaimDesk v1"]
    E --> G["ClaimDesk v1"]
    
    F --> H["PostgreSQL"]
    G --> H
```

NodePort exposes the Service through a port on each node, subject to cluster networking and firewall configuration.

The Service provides a stable network endpoint while Pod IPs can change.

**Important production detail:** Service traffic is normally directed to eligible endpoints. A properly configured readiness probe is essential to ensure that an application is not considered ready before it can safely receive traffic. Without an explicit readiness probe, the default readiness behavior is not a substitute for application-level health validation.

## 4.6 Verify the deployed application

The application was successfully deployed with:

```text
Deployment: claimdesk
Desired replicas: 2
Ready replicas: 2
```

![Deployment of v1: pods, service, all Running](day4-05-k8s-deploy-v1.png)

*Evidence 05 — ClaimDesk v1 deployed with two replicas, alongside PostgreSQL and the NodePort Service.*

Create a claim through the Service:

```text
Policy ID:     MM-POL-30789
Customer:      Sai Krishna
Claim type:    health
Amount:        12000.50
Description:   Laptop screen cracked during delivery
```

Observed result:

```text
id: 1
status: submitted
```

The `/info` endpoint was also tested:

```bash
curl -sS http://localhost:30080/info
```

Observed response:

```json
{
  "env": "dev",
  "host": "claimdesk-cd64c966f-w7bwf",
  "pid": 1
}
```

The `host` field identifies the Pod that handled the request.

This endpoint becomes especially useful when observing load distribution and Pod replacement.

![v1 API: claims + pod identity via /info](day4-06-k8s-v1-api.png)

*Evidence 06 — Successful API interaction and the Pod identity returned by `/info`.*

## 4.7 The surprise — the morning's claims disappeared

I expected the claim created during morning practice to remain available.

Instead:

```text
GET /claims → []
```

The next POST created:

```text
id: 1
```

This indicated that the application was connecting to an empty database state.

### Investigation

Three observations explained the behavior:

1. The PostgreSQL Pod showed `RESTARTS 1`.
2. The class `postgres.yaml` did not configure a persistent volume.
3. The application executed `CREATE TABLE IF NOT EXISTS`, recreating the missing table when it connected.

### Why did this happen?

A container's writable filesystem layer is not durable across container recreation.

Without a PersistentVolume or another durable storage mechanism, database files stored only inside the container filesystem can be lost when that container is recreated.

```mermaid
flowchart TD
    A["PostgreSQL container running"] --> B["Database files in container writable layer"]
    B --> C["Container restarts"]
    C --> D["Old writable layer is lost"]
    D --> E["New container starts"]
    E --> F["Database files absent"]
    F --> G["Application reconnects"]
    G --> H["Empty database/table recreated"]
```

### The important distinction

The claim created during Task 3 survived the subsequent application image changes because those changes did not intentionally modify PostgreSQL.

However, the earlier database state had already been lost when the PostgreSQL container restarted.

**Conclusion:** Application lifecycle management and data durability are separate concerns.

A Deployment can recover an application Pod, but it cannot magically recover database data that was stored only in an ephemeral container filesystem.

Persistent storage using PVs and PVCs is a required follow-up for a durable database deployment.

---

# 5. Task 4 — Rolling Update: v1 → v2

## 5.1 What is a rolling update?

A rolling update replaces application instances gradually rather than removing every old instance at once.

This allows the application to continue serving requests while Kubernetes creates and validates replacement Pods.

The Deployment controller manages this process by creating a new ReplicaSet and adjusting the replica counts of the old and new ReplicaSets.

## 5.2 Record the release reason

Before changing the image, annotate the Deployment:

```bash
kubectl annotate deployment/claimdesk \
  kubernetes.io/change-cause="v1 -> v2: display claim description in lowercase" \
  --overwrite
```

This adds a human-readable reason to the rollout history.

## 5.3 Change the image

```bash
kubectl set image deployment/claimdesk \
  claimdesk=saikrishna120705/claimdesk:v2
```

Monitor the rollout:

```bash
kubectl rollout status deployment/claimdesk
```

## 5.4 Understand the rolling update strategy

Inspect the strategy:

```bash
kubectl get deployment claimdesk \
  -o jsonpath='{.spec.strategy}{"\n"}'
```

Observed configuration:

```text
maxSurge: 25%
maxUnavailable: 25%
```

For two desired replicas:

- `maxSurge: 25%` rounds up to one additional Pod.
- `maxUnavailable: 25%` rounds down to zero unavailable Pods.

This means Kubernetes can temporarily run three Pods while maintaining the required availability constraints.

### Rolling update visualization

```mermaid
flowchart TD
    A["START<br/>v1: 2 Pods<br/>v2: 0 Pods"]

    A --> B["Create 1 additional v2 Pod"]
    B --> C["Wait for new Pod to become Ready"]
    C --> D["Reduce v1 from 2 to 1"]
    D --> E["Create another v2 Pod"]
    E --> F["Wait for new Pod to become Ready"]
    F --> G["Reduce v1 from 1 to 0"]
    G --> H["COMPLETE<br/>v1: 0 Pods<br/>v2: 2 Pods"]
```

### ReplicaSet progression observed in the lab

| Stage | v1 ReplicaSet | v2 ReplicaSet |
|---|---:|---:|
| Start | 2 | 0 |
| Surge | 2 | 1 |
| First replacement | 1 | 1 |
| Second replacement | 0 | 2 |
| Complete | 0 | 2 |

The old ReplicaSet remains available in Deployment history for rollback — it is parked at zero replicas, not deleted.

Retention is governed by `revisionHistoryLimit` (10 revisions by default).

## 5.5 What happens internally?

```mermaid
sequenceDiagram
    participant U as Operator
    participant D as Deployment Controller
    participant R1 as Old ReplicaSet v1
    participant R2 as New ReplicaSet v2
    participant S as Service

    U->>D: Update image to v2
    D->>R2: Create new ReplicaSet
    D->>R2: Increase desired replicas
    R2->>R2: Create v2 Pods
    R2->>S: Pods become eligible endpoints
    D->>R1: Reduce old replicas
    R1->>R1: Terminate old Pods
    D->>D: Reconcile desired state
    Note over R1,R2: Final state: v1=0, v2=2
```

## 5.6 Graceful termination

During the rollout, old Pods were observed moving through termination.

The application used Uvicorn and exited cleanly when it received SIGTERM.

The relevant lifecycle is:

```mermaid
flowchart TD
    A["Pod termination requested"] --> B["Termination begins"]
    B --> C["SIGTERM delivered"]
    C --> D["Application receives signal"]
    D --> E["Application performs graceful shutdown"]
    E --> F["Container exits"]
    F --> G["Pod removed"]
```

In production, graceful shutdown must also account for:

- `terminationGracePeriodSeconds`.
- Readiness changes before termination.
- In-flight requests.
- Connection draining.
- Long-running background work.
- Application-specific shutdown hooks.

A rolling update does not guarantee zero downtime for every application. It requires suitable readiness checks, enough available capacity, graceful termination, and compatible application behavior.

## 5.7 Verify v2

Check the Deployment:

```bash
kubectl get deployment claimdesk
```

Check ReplicaSets:

```bash
kubectl get replicasets
```

Check Pods:

```bash
kubectl get pods -o wide
```

Check rollout history:

```bash
kubectl rollout history deployment/claimdesk
```

![Rolling update: strategy, ReplicaSet generations, history](day4-07-rolling-update.png)

*Evidence 07 — Rolling update strategy, old and new ReplicaSets, and revision history.*

Now verify the same claim:

```bash
curl -sS http://localhost:30080/claims
```

Expected v2 behavior:

```json
{
  "description": "laptop screen cracked during delivery"
}
```

The `/info` endpoint was used to confirm that a new Pod generation was serving requests.

![API difference between versions: lowercase](day4-08-api-v1-vs-v2.png)

*Evidence 08 — The claim remains present, but the v2 list endpoint displays its description in lowercase.*

### What did we prove?

- The application image changed from v1 to v2.
- Kubernetes created a new ReplicaSet.
- The application was replaced progressively.
- The claim remained in PostgreSQL during the application update.
- The new application version returned the modified response.

---

# 6. Task 5 — Rollback: v2 → v1

## 6.1 Production scenario

Imagine that the v2 release introduces a defect.

The operations team decides to return to the previously working application version.

Kubernetes supports this through Deployment rollout history.

## 6.2 Record the rollback reason

```bash
kubectl annotate deployment/claimdesk \
  kubernetes.io/change-cause="rollback v2 -> v1: defect reported in v2" \
  --overwrite
```

Execute the rollback:

```bash
kubectl rollout undo deployment/claimdesk
```

## 6.3 How rollback works

A rollback restores an earlier Pod template.

It does not resurrect terminated Pods.

Instead, Kubernetes creates new Pods from the restored template.

```mermaid
flowchart TD
    A["Currently running v2"] --> B["kubectl rollout undo"]
    B --> C["Restore previous v1 Pod template"]
    C --> D["Reconcile ReplicaSet replica counts"]
    D --> E["Create new v1 Pods"]
    E --> F["Wait for desired state"]
    F --> G["v1 running again"]
```

**A useful analogy:** the old blueprint is reused, but the old building is not reconstructed.

## 6.4 What I observed

The rollback created new Pods:

```text
claimdesk-cd64c966f-4hsv2
claimdesk-cd64c966f-vqch2
```

The hash matched the earlier v1 ReplicaSet, but the Pod suffixes were new.

This is expected behavior.

## 6.5 Verify the actual image

```bash
kubectl get deployment claimdesk \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

Expected:

```text
saikrishna120705/claimdesk:v1
```

Verify application behavior:

```bash
curl -sS http://localhost:30080/claims
```

The original capitalization returned:

```json
{
  "description": "Laptop screen cracked during delivery"
}
```

The underlying database row had not been modified by the v2 presentation rule.

![Rollback: undo, reborn v1 pods, image field, rs table](day4-09-rollback.png)

*Evidence 09 — Rollback operation, restored v1 ReplicaSet, fresh Pods, and image verification.*

![Original format restored after rollback](day4-10-api-after-rollback.png)

*Evidence 10 — The original response format is restored after returning to v1.*

## 6.6 Understanding Deployment revision history

One interesting observation was that the rollout history after rollback did not look identical to the history before rollback.

**What `kubectl rollout history` actually printed after the rollback:**

```text
REVISION  CHANGE-CAUSE
1         <none>
3         rollback v2 -> v1: defect reported in v2
4         v1 -> v2: display claim description in lowercase
```

Revision 2 is missing, and the change-cause labels do not read like a tidy changelog. Since only three `claimdesk` ReplicaSets exist, the explanation is that **revision 2's number was re-issued as revision 4** when the returning ReplicaSet (`cd64c966f`) was re-registered during the rollback.

**Reconstructing the day as a timeline makes the mechanism visible:**

| Revision | ReplicaSet hash | Application configuration |
|---|---|---|
| 1 | `d8c74b567` | v1 without database environment |
| 2 → 4 | `cd64c966f` | v1 with `DATABASE_URL` — later re-registered as revision 4 ("v1 restored") |
| 3 | `7865f67c4b` | v2 |
| 5 | `b9b685fd5` | v1 with crash endpoint enabled |

Three conclusions:

1. A rollback is itself a rollout: the returning ReplicaSet is re-registered with a fresh revision number, which is why a revision number can disappear from the list.
2. A revision number identifies a Deployment revision, not a permanently unique application image — the same ReplicaSet template can be associated with a later revision after rollback.
3. Change-cause annotations are best-effort notes recorded around rollout time, not an audit log.

**Operational verification rule:**

Do not depend only on revision labels or change-cause descriptions.

Verify the actual image reference and the behavior returned by the application.

```bash
kubectl rollout history deployment/claimdesk

kubectl get deployment claimdesk \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'

curl -sS http://localhost:30080/claims
```

---

# 7. Task 6 — Manual Scaling: 2 → 5 → 1

## 7.1 What is scaling?

Scaling changes the number of application replicas.

A Deployment maintains the desired number of Pods by instructing its ReplicaSet to reconcile the replica count.

Scaling is not the same as deploying a new application version.

## 7.2 Scale up

```bash
kubectl scale deployment/claimdesk --replicas=5
```

Verify:

```bash
kubectl get deployment claimdesk
kubectl get pods -o wide
kubectl get replicasets
```

Observed:

```text
ReplicaSet: cd64c966f
Desired:    5
Current:    5
Ready:      5
```

![Scale up: 5 replicas Running, same ReplicaSet](day4-11-scale-up-5.png)

*Evidence 11 — Five running application Pods managed by the same ReplicaSet.*

### What changed?

- Three additional Pods were created.
- All Pods used the same ReplicaSet template.
- No new application image was introduced.
- No new application version was required.

## 7.3 Scale down

```bash
kubectl scale deployment/claimdesk --replicas=1
```

Verify:

```bash
kubectl get deployment claimdesk
kubectl get pods -o wide
```

Observed:

```text
Desired replicas: 1
Running application Pods: 1
```

![Scale down: 1 replica left, app still serving](day4-12-scale-down-1.png)

*Evidence 12 — One application replica remains and the Service continues serving requests.*

## 7.4 Important observation — Pod termination preference

During this experiment, the three newer Pods were terminated before one of the older Pods.

The surviving Pod was:

```text
vqch2
```

This was an observation from this particular execution, not a guaranteed Kubernetes rule.

Kubernetes Pod deletion selection considers several factors, including Pod priority, availability, scheduling considerations, and creation time.

Do not design production systems around an assumption that the newest Pod will always be deleted first.

## 7.5 Why scaling did not create a new ReplicaSet

The application image and Pod template did not change.

Only the desired replica count changed.

```mermaid
flowchart TD
    A["Deployment: claimdesk"] --> B["Existing ReplicaSet"]
    B --> C["2 Pods"]

    C --> D["Scale to 5"]
    D --> E["Same ReplicaSet"]
    E --> F["5 Pods"]

    F --> G["Scale to 1"]
    G --> H["Same ReplicaSet"]
    H --> I["1 Pod"]
```

### Scaling versus rolling update

| Property | Scaling | Rolling update |
|---|---|---|
| Image changes | No | Usually yes |
| Pod template changes | No | Yes |
| New ReplicaSet | No | Normally yes |
| Deployment revision | No new revision for replica-count-only changes | New revision |
| Main purpose | Change capacity | Change application version |

## 7.6 Production insight — Manual versus automatic scaling

This lab used manual scaling.

In a production cluster, the Horizontal Pod Autoscaler (HPA) can adjust replica counts based on configured metrics such as CPU or memory utilization, or supported custom metrics.

```mermaid
flowchart TD
    A["Application receives traffic"] --> B["Metrics collection"]
    B --> C["Horizontal Pod Autoscaler"]
    C --> D{"Capacity required?"}
    D -->|"Increase"| E["Increase Deployment replicas"]
    D -->|"Decrease"| F["Reduce Deployment replicas"]
    E --> G["ReplicaSet creates Pods"]
    F --> H["ReplicaSet terminates Pods"]
```

HPA is a follow-up topic, not something demonstrated in this lab.

Also remember that increasing replicas is useful only when the cluster has enough schedulable capacity and the application can safely run multiple instances.

---

# 8. Task 7 — Self-Healing: Container Restart vs Pod Replacement

## 8.1 What is self-healing?

Kubernetes uses controllers and node-level agents to maintain the desired state of workloads.

When something fails, Kubernetes attempts to recover automatically.

However, not every failure is handled by the same component.

This lab demonstrated two distinct recovery mechanisms:

1. Pod deletion → ReplicaSet replacement.
2. Container crash → kubelet container restart.

## 8.2 Enable the application's crash endpoint

The task mentioned using `/admin/crash` if the endpoint was enabled.

Inspection of `app/main.py` showed that the endpoint already existed.

It was:

- Hidden from the generated API documentation using `include_in_schema=False`.
- Controlled by `ENABLE_CRASH_ENDPOINT`.
- Disabled by default.

This is an important safety design: a destructive testing endpoint should not accidentally be enabled in normal application operation.

Enable it:

```bash
kubectl set env deployment/claimdesk \
  ENABLE_CRASH_ENDPOINT=true
```

This changes the Pod template and triggers another rollout.

The observed ReplicaSet was:

```text
b9b685fd5
```

Revision:

```text
5
```

Scale the Deployment to three replicas:

```bash
kubectl scale deployment/claimdesk --replicas=3
```

## 8.3 Failure scenario A — Delete a Pod

Command:

```bash
kubectl delete pod claimdesk-b9b685fd5-4jz2c
```

The ReplicaSet detected that the number of existing Pods had fallen below the desired count.

It created a replacement.

Observed:

```text
Deleted Pod:
claimdesk-b9b685fd5-4jz2c

Replacement:
claimdesk-b9b685fd5-zmthc
```

The replacement had the same ReplicaSet hash but a different Pod suffix.

### Recovery workflow

```mermaid
sequenceDiagram
    participant O as Operator
    participant RS as ReplicaSet
    participant K as Kubernetes API
    participant P as New Pod

    O->>K: Delete existing Pod
    K->>RS: Pod deletion observed
    RS->>RS: Compare actual count with desired count
    RS->>K: Create replacement Pod
    K->>P: Schedule replacement
    P->>P: Start container
    P-->>RS: Pod becomes Ready
    RS->>RS: Desired replica count restored
```

### Important observation — Pod IPs are not identities

The deleted Pod had:

```text
10.44.0.1
```

The replacement also received:

```text
10.44.0.1
```

The address was recycled from the node's available Pod IP pool.

This does not mean that Kubernetes guarantees IP reuse.

Pod IPs can change or be reused. The reliable workload identity should come from the Service or another stable discovery mechanism, not from a hardcoded Pod IP.

**Production rule:** Applications should communicate through Kubernetes Services or appropriate service-discovery mechanisms.

## 8.4 Failure scenario B — Crash the container

This time, instead of deleting the Pod object, I deliberately crashed the application process.

First, identify the target application:

```bash
curl -sS http://10.44.0.3:8000/info
```

Observed identity:

```text
Pod: 95jmm
PID: 1
IP: 10.44.0.3
```

Trigger the crash:

```bash
curl -X POST http://10.44.0.3:8000/admin/crash
```

Observed:

```text
curl: (52) Empty reply from server
```

This was expected because the application's crash endpoint used:

```python
os._exit(1)
```

The process exited before returning a normal HTTP response.

## 8.5 Observe the kubelet restart

Inspect the Pod:

```bash
kubectl get pods -o wide
```

Observed:

```text
95jmm   Running   1 (12s ago)   3m46s   10.44.0.3
```

The important observations:

- Same Pod name.
- Same Pod IP.
- Same Pod age.
- Restart count increased from 0 to 1.

The Pod object still existed.

The container process had crashed, so the kubelet restarted the container inside that Pod.

### Container restart lifecycle

```mermaid
flowchart TD
    A["Pod object exists"] --> B["Application container running"]
    B --> C["Application process crashes"]
    C --> D["Container exits"]
    D --> E["Kubelet observes failure"]
    E --> F["Restart policy permits restart"]
    F --> G["Container starts again"]
    G --> H["Same Pod object"]
    H --> I["Restart count increases"]
```

## 8.6 Compare both recovery mechanisms

```mermaid
flowchart TD
    A["Something breaks"] --> B{"Does the Pod object still exist?"}

    B -->|"Yes"| C["Container failure"]
    B -->|"No"| D["Pod deletion or node failure"]

    C --> E["Kubelet handles restart"]
    E --> F["Container restarted inside same Pod"]

    D --> G["ReplicaSet detects missing replica"]
    G --> H["Replacement Pod created"]

    F --> I["Same Pod identity"]
    H --> J["New Pod identity"]
```

| Property | Container restart | Pod replacement |
|---|---|---|
| Trigger | Container process exits | Pod is deleted or lost |
| Responsible component | Kubelet, subject to restart policy | ReplicaSet controller |
| Pod name | Same | New |
| Pod IP | Usually remains the same for an in-place container restart | May change or be reused |
| Pod age | Continues | Starts again |
| Restart count | Increases | New Pod starts with its own restart count |
| ReplicaSet desired count | Unchanged | Reconciled to desired count |

![Self-healing: pod replacement (new name) AND container restart (same pod, RESTARTS 1)](day4-13-pod-replacement+container-restart.png)

*Evidence 13 — Both recovery mechanisms demonstrated: a replacement Pod and a restarted container inside an existing Pod.*

## 8.7 What self-healing does not guarantee

Kubernetes self-healing is not equivalent to application correctness.

A container can repeatedly restart because of a bad configuration, a failed dependency, or a software defect.

A Pod can be Running but still be unable to serve useful requests.

For production workloads, configure:

- Readiness probes to determine whether traffic should be sent to a Pod.
- Liveness probes to detect an unhealthy application that should be restarted.
- Startup probes for applications that require longer initialization.
- Resource requests and limits.
- Appropriate restart policies and failure alerts.
- Logs, metrics, and distributed tracing.

**Exam answer:**

A container restart recovers a failed container inside an existing Pod through the kubelet. Pod replacement recovers a missing Pod through its managing controller, such as a ReplicaSet.

---

# 9. Kubernetes Concepts — Consolidated Learning Notes

## 9.1 Desired state and reconciliation

Kubernetes is a declarative orchestration platform.

We describe the desired state, and Kubernetes controllers repeatedly attempt to make the actual state match it.

```mermaid
flowchart LR
    A["Desired state<br/>2 replicas"] --> B["Controller reconciliation"]
    C["Actual state<br/>1 replica"] --> B
    B --> D["Create missing Pod"]
    D --> E["Actual state becomes 2 replicas"]
```

This reconciliation process is continuous, not a one-time action.

## 9.2 Deployment → ReplicaSet → Pod

- Deployment: manages rollout strategy, application template, and desired replicas.
- ReplicaSet: maintains the required number of matching Pods.
- Pod: provides the execution environment for containers.

## 9.3 Container image versioning

- Tags provide readable version references.
- Digests identify exact image content.
- Same digest means same image content.
- Different digests identify different image content.
- Versioned images enable controlled releases and rollback.

## 9.4 Rolling updates

- A new Pod template generally creates a new ReplicaSet.
- Old and new ReplicaSets temporarily coexist.
- `maxSurge` controls additional Pods allowed during rollout.
- `maxUnavailable` controls the permitted number of unavailable replicas.
- Readiness determines whether a Pod is eligible to receive Service traffic.

## 9.5 Deployment history and rollback

- Deployment revisions track Pod template changes.
- ReplicaSets retain previous templates for possible rollback.
- Rollback restores a previous template.
- Kubernetes creates new Pods from that template.
- Revision numbers should not be treated as permanent application version identifiers.

## 9.6 Scaling

- Scaling changes desired replicas.
- A replica-count-only change does not normally create a new ReplicaSet.
- HPA can automate scaling based on configured metrics.
- The cluster must have sufficient schedulable capacity.

## 9.7 Self-healing

- Kubelet restarts failed containers according to the Pod restart policy.
- ReplicaSet replaces missing Pods.
- Deployment manages ReplicaSet lifecycle.
- Pod IPs are ephemeral and should not be hardcoded.

## 9.8 Secrets and configuration

- Secrets provide sensitive configuration to containers.
- Environment injection changes the Pod template.
- A Pod template change can trigger a rollout.
- Credentials should not be embedded into application images.

## 9.9 Services

- Services provide a stable network abstraction.
- NodePort exposes a Service through a port on cluster nodes.
- Service endpoints track eligible backend Pods.
- Readiness probes improve traffic safety during rollouts.

## 9.10 Persistent storage

- Container writable layers are not durable database storage.
- A container restart can lose data stored only in its writable layer.
- PersistentVolumes and PersistentVolumeClaims provide storage abstractions.
- Database backups and restore procedures remain necessary even with persistent volumes.

## 9.11 Graceful termination

- Kubernetes initiates Pod termination.
- The container process receives SIGTERM.
- The application should stop accepting new work and finish in-flight requests.
- The process should exit within the termination grace period.

## 9.12 Scheduling and cluster capacity

The control-plane node had a scheduling taint, so application Pods ran on `kworkwer`.

This means the worker's available capacity constrained scale-up operations.

A Deployment can request more replicas than the cluster can schedule. In that situation, additional Pods can remain Pending.

## 9.13 Troubleshooting output

Prefer:

```bash
curl -sS
```

over:

```bash
curl -s
```

The `-s` option suppresses useful error messages. `-sS` keeps silent output behavior while still displaying errors.

---

# 10. Problems Encountered and Troubleshooting

| Problem | Root cause / explanation | Lesson |
|---|---|---|
| Blank curl output after Service creation | Silent curl mode hid errors; NodePort programming and endpoint propagation were still settling | Use `curl -sS` and inspect the Service and endpoints |
| Connection refused after rollouts | Temporary endpoint and dataplane changes during Pod replacement | Inspect readiness and endpoints before assuming a permanent failure |
| Morning's claims disappeared | PostgreSQL container restarted without persistent storage | Container recovery does not guarantee database durability |
| Revision history changed after rollback | Rollback created a new Deployment revision | Verify image and application behavior |
| All Pods scheduled on `kworkwer` | Control-plane scheduling taint on `kmaster` | Worker capacity determines available workload capacity |
| Docker login requested a browser | Docker device-code authentication flow | Follow the CLI authentication instructions |
| Initial Pods entered Error state | Application started before `DATABASE_URL` was injected | Configuration is part of the Pod template |
| Pod IP appeared again after deletion | IP allocation and reuse from the cluster's address pool | Pod IP is not a stable identity |

## 10.1 Troubleshooting decision tree

```mermaid
flowchart TD
    A["Application not responding"] --> B{"Are Pods Running?"}

    B -->|"No"| C["kubectl describe pod"]
    C --> D["Inspect events and container logs"]

    B -->|"Yes"| E{"Are Pods Ready?"}

    E -->|"No"| F["Inspect readiness probe and dependencies"]
    E -->|"Yes"| G{"Does Service have endpoints?"}

    G -->|"No"| H["Check Service selector and Pod labels"]
    G -->|"Yes"| I["Check NodePort, networking and application logs"]

    D --> J["Identify root cause"]
    F --> J
    H --> J
    I --> J

    J --> K["Apply corrective action"]
    K --> L["Verify API behavior"]
```

### Commands I would use first

```bash
# Overall application status
kubectl get deployment,pods,rs,svc -o wide

# Detailed Pod information
kubectl describe pod <pod-name>

# Application logs
kubectl logs <pod-name>

# Previous crashed container logs
kubectl logs <pod-name> --previous

# Deployment events and rollout history
kubectl describe deployment claimdesk
kubectl rollout history deployment/claimdesk

# Service configuration
kubectl describe service claimdesk

# Endpoint inspection
kubectl get endpoints
kubectl get endpointslices

# Application verification
curl -sS http://localhost:30080/health
curl -sS http://localhost:30080/claims
curl -sS http://localhost:30080/info
```

---

# 11. Complete Command Cheat Sheet

## 11.1 Docker image operations

```bash
# Pull the existing image
sudo docker pull saikrishna120705/claimdesk:day1

# Tag day1 as v1
sudo docker tag \
  saikrishna120705/claimdesk:day1 \
  saikrishna120705/claimdesk:v1

# Build v2
sudo docker build \
  -t saikrishna120705/claimdesk:v2 .

# Push versions
sudo docker push saikrishna120705/claimdesk:v1
sudo docker push saikrishna120705/claimdesk:v2
```

## 11.2 Deployment operations

```bash
# Create Deployment
kubectl create deployment claimdesk \
  --image=saikrishna120705/claimdesk:v1 \
  --replicas=2

# Inject Secret configuration
kubectl set env deployment/claimdesk \
  --from=secret/claimdesk-secret

# Enable crash endpoint for controlled testing
kubectl set env deployment/claimdesk \
  ENABLE_CRASH_ENDPOINT=true

# Apply NodePort Service
kubectl apply -f claimdesk-service.yaml

# Check rollout
kubectl rollout status deployment/claimdesk
```

## 11.3 Update and rollback

```bash
# Annotate release
kubectl annotate deployment/claimdesk \
  kubernetes.io/change-cause="v1 -> v2: display claim description in lowercase" \
  --overwrite

# Deploy v2
kubectl set image deployment/claimdesk \
  claimdesk=saikrishna120705/claimdesk:v2

# Inspect rollout history
kubectl rollout history deployment/claimdesk

# Roll back
kubectl rollout undo deployment/claimdesk

# Verify current image
kubectl get deployment claimdesk \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

## 11.4 Scaling

```bash
# Scale up
kubectl scale deployment/claimdesk --replicas=5

# Scale down
kubectl scale deployment/claimdesk --replicas=1

# Prepare self-healing test
kubectl scale deployment/claimdesk --replicas=3
```

## 11.5 Self-healing

```bash
# Delete a managed Pod
kubectl delete pod claimdesk-b9b685fd5-4jz2c

# Crash a container through the test endpoint
curl -X POST http://<pod-ip>:8000/admin/crash
```

## 11.6 Observation and verification

```bash
# List all major resources
kubectl get deployment,pods,svc,rs,endpoints -o wide

# Inspect rollout strategy
kubectl get deployment claimdesk \
  -o jsonpath='{.spec.strategy}{"\n"}'

# Inspect image
kubectl get deployment claimdesk \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'

# Inspect history
kubectl rollout history deployment/claimdesk

# Verify application
curl -sS http://localhost:30080/claims
curl -sS http://localhost:30080/info
```

---

# 12. Production Engineering Improvements — What Comes Next?

Today's implementation demonstrated the Deployment lifecycle. A production-ready ClaimDesk platform would need additional safeguards.

| Area | Current lab | Production improvement |
|---|---|---|
| Image management | Version tags | Immutable digest-based deployment |
| Availability | Two replicas | Readiness probes, disruption budgets, multiple worker nodes |
| Health checks | Manual API checks | Startup, readiness, and liveness probes |
| Scaling | Manual replicas | HPA and capacity planning |
| Configuration | Kubernetes Secret | External secret management and encryption at rest |
| Database | PostgreSQL without PV | PersistentVolume, PVC, backups, restore testing |
| Networking | NodePort | Ingress or Gateway API with TLS |
| Observability | `kubectl`, `curl` | Centralized logs, metrics, tracing, alerting |
| Security | Non-root application user | RBAC, network policies, image scanning, least privilege |
| Deployment safety | Rolling update | Automated tests, canary or blue-green deployment |
| Recovery | Manual rollback | Tested rollback and incident-response procedures |

## 12.1 A more production-oriented release pipeline

```mermaid
flowchart TD
    A["Developer pushes code"] --> B["Git repository"]
    B --> C["CI pipeline"]
    C --> D["Run automated tests"]
    D --> E{"Tests pass?"}

    E -->|"No"| F["Stop release"]
    E -->|"Yes"| G["Build container image"]

    G --> H["Scan image"]
    H --> I["Push immutable image"]
    I --> J["Update Kubernetes Deployment"]

    J --> K["Rolling update"]
    K --> L["Readiness verification"]

    L --> M{"Healthy release?"}
    M -->|"Yes"| N["Release complete"]
    M -->|"No"| O["Rollback / incident response"]
```

This is the natural next step after understanding manual Deployment lifecycle management.

---

# 13. Rules I Am Keeping from Today

1. Always use meaningful image versions instead of relying on `latest`.
2. Verify the image digest when exact image identity matters.
3. Inspect resources before deleting existing Kubernetes objects.
4. Delete controllers when removing an entire managed workload.
5. Watch rolling updates instead of checking only the final state.
6. Annotate release changes with meaningful descriptions.
7. Verify rollbacks through the actual image and application behavior.
8. Remember that scaling changes replica count, not application version.
9. Distinguish container restarts from Pod replacement.
10. Use Services instead of hardcoding Pod IPs.
11. Configure readiness probes before relying on rolling-update availability.
12. Handle SIGTERM and graceful shutdown correctly.
13. Never assume container writable storage is durable.
14. Use PVs, PVCs, backups, and restore testing for database durability.
15. Use `curl -sS` so that failures remain visible.
16. Check worker capacity before increasing replica counts.
17. Treat destructive testing endpoints as disabled-by-default features.
18. Keep application configuration separate from container images.

---

# 14. Screenshot Index — Lab Evidence

All 13 screenshots are part of the original lab evidence.

| Screenshot | Evidence |
|---|---|
| `day4-01-v1-docker-test.png` | Standalone v1: health, empty list, POST, retrieval |
| `day4-02-dockerhub-v1.png` | Docker Hub with v1 tag |
| `day4-03-v2-docker-test.png` | v2 lowercase list and original single-claim format |
| `day4-04-dockerhub-v1-v2.png` | Docker Hub containing both versions |
| `day4-05-k8s-deploy-v1.png` | Kubernetes v1 Deployment, Pods, Service |
| `day4-06-k8s-v1-api.png` | API verification and Pod identity |
| `day4-07-rolling-update.png` | Rolling update strategy, ReplicaSets, history |
| `day4-08-api-v1-vs-v2.png` | API response difference between versions |
| `day4-09-rollback.png` | Rollback, restored ReplicaSet, image verification |
| `day4-10-api-after-rollback.png` | Original format restored |
| `day4-11-scale-up-5.png` | Five replicas in the same ReplicaSet |
| `day4-12-scale-down-1.png` | One replica remaining and application serving |
| `day4-13-pod-replacement+container-restart.png` | Both self-healing mechanisms |

---

# Final Summary — Day 4

Today's lab demonstrated how Kubernetes manages the application lifecycle through Deployments and ReplicaSets.

We started with a working ClaimDesk v1 image, created a modified v2 image, deployed v1 on Kubernetes, and performed a rolling update. We then rolled back to v1, scaled the workload from two replicas to five and finally one, and tested two different self-healing mechanisms.

The most important architectural lesson was that application availability and data durability are separate concerns. Kubernetes can recreate application Pods and restart containers, but persistent storage and database recovery must be designed independently.

The result is a much stronger understanding of how production applications are released, monitored, scaled, and recovered.

> **The one-sentence takeaway:**
>
> A Kubernetes Deployment transforms application deployment from a manual replacement process into a continuously reconciled lifecycle—supporting controlled releases, rollbacks, scaling, and recovery—while durable data still requires deliberate storage and backup design.

**End of Day 4 — Kubernetes Application Lifecycle Management.**
