# Day 1: ClaimDesk — Docker Image Optimization

## 1. Objective

ClaimDesk is an insurance claims management app (Python/FastAPI backend, PostgreSQL database). The client's requirement: *"Your claims app runs on your laptop. Ours has to run for 40 claims handlers, every working day. Show me it can."*

The Day 1 goal: measure the starter Docker image, optimize it the way production teams do — small base image, multi-stage build, clean build context, non-root user, health check — and publish it to a container registry.

> **Environment note:** my setup uses **Docker Hub** (`saikrishna120705/claimdesk:day1`) as the registry and an **AWS EC2 Ubuntu VM** as my workstation. The Kubernetes deployment half of the project is documented separately in **[days/day-02/notes.md](../day-02/notes.md)**.

## Table of Contents

1. Objective
2. Measuring the Starter Image (Baseline)
3. Dockerfile Optimization
4. Build Context: `.dockerignore`
5. Building and Verifying the Optimized Image
6. Results: Size Before vs After
7. Non-Root Verification
8. Publishing to Docker Hub
9. Pushing the Work to GitHub
10. Key Concepts Learned
11. Final Outcome

## 2. Measuring the Starter Image (Baseline)

Before changing anything, I built the starter Dockerfile to get a baseline:

```bash
docker build -t claimdesk:before .
docker images
```

**Baseline measurements:**

| Metric | Original image (`claimdesk:before`) |
|---|---:|
| Disk usage | 1.75 GB |
| Content size | 456 MB |

**Why it was so big:** the starter used the full `python:3.12` base image — which ships compilers, build tools and package caches that a runtime app never needs — and it inherited the whole project context.

## 3. Dockerfile Optimization

I replaced the starter Dockerfile with an optimized **multi-stage build** on `python:3.12-slim`.

### The optimized Dockerfile

```dockerfile
# ==========================================
# STAGE 1: BUILD
# ==========================================
FROM python:3.12-slim AS build

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /build

# Copy only the dependency file first
COPY requirements.txt .

# Install dependencies separately, into a dedicated prefix
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt


# ==========================================
# STAGE 2: RUNTIME
# ==========================================
FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# Copy only the installed dependencies from the build stage
COPY --from=build /install /usr/local

# Create a dedicated non-root user
RUN useradd --create-home --shell /usr/sbin/nologin appuser

# Copy only the files the app actually needs
COPY --chown=appuser:appuser app ./app
COPY --chown=appuser:appuser scripts ./scripts

# Run as the non-root user
USER appuser

EXPOSE 8000

# Docker can tell if the app is alive (slim has no curl, so use Python)
HEALTHCHECK --interval=30s --timeout=3s \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health', timeout=2)" || exit 1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

### What each change solves

| Change | Why it matters |
|---|---|
| `python:3.12-slim` base | Runtime-only Python; drops compilers and build tooling the app never uses |
| Multi-stage build | Dependencies are installed in stage 1 and **only the installed packages** are copied into stage 2 (`COPY --from=build /install /usr/local`) — build tools never ship in the final image |
| `pip install --prefix=/install` | Installs into a dedicated folder so stage 2 can copy the whole dependency tree in one clean step |
| Only `app/` + `scripts/` copied | Source code only — no tests, docs or cluster manifests inside the image |
| `COPY --chown=appuser:appuser` | App files are owned by the app user, not root |
| `useradd appuser` + `USER appuser` | Container runs unprivileged — a compromised container can't act as root |
| `EXPOSE 8000` | Documents the port the app listens on |
| `HEALTHCHECK` calling `/health` | Docker can detect a hung/broken app, not just an exited process (the slim image has no `curl`, so it uses Python's stdlib `urllib`) |
| `PYTHONDONTWRITEBYTECODE=1` | No `.pyc` files written inside the container |
| `PYTHONUNBUFFERED=1` | Logs stream immediately instead of being buffered |

**Multi-stage logic in one line:** build in stage 1, ship only the results in stage 2.

## 4. Build Context: `.dockerignore`

```
.git
tests/
k8s/
__pycache__/
*.pyc
```

| Entry | Why excluded |
|---|---|
| `.git` | Version history has no place in a runtime image (and shouldn't be published) |
| `tests/` | Tests are a dev-time concern, not runtime |
| `k8s/` | Cluster manifests, not app code |
| `__pycache__/`, `*.pyc` | Regenerable caches; stale caches can even mask bugs |

A smaller build context means faster builds, smaller images and fewer accidental leaks (no `.git` history inside a published image).

## 5. Building and Verifying the Optimized Image

```bash
docker build -t claimdesk:day1 .
docker images
```

Both tags exist locally and point to the **same image ID** (`8fc1a7d5ca19`) — `docker tag` gives an existing image a second name; it does not rebuild or copy layers:

```
claimdesk:day1                 same image ID
saikrishna120705/claimdesk:day1  same image ID
```

## 6. Results: Size Before vs After

| Metric | Original (`claimdesk:before`) | Optimized (`claimdesk:day1`) | Reduction |
|---|---:|---:|---:|
| Disk usage | 1.75 GB | **252 MB** | **~85.6%** |
| Content size | 456 MB | 60.6 MB | ~86.7% |

**Why it matters:** smaller images pull much faster — critical later, when Kubernetes schedules a pod on a new node and must download the image before starting it — and they cost less to store and transfer, with a smaller attack surface.

## 7. Non-Root Verification

```bash
docker run --rm claimdesk:day1 whoami
```

Actual output:

```
appuser
```

The container runs as `appuser`, not `root`. If the app is ever compromised, the attacker does not get root privileges inside the container.

## 8. Publishing to Docker Hub

```bash
docker tag claimdesk:day1 saikrishna120705/claimdesk:day1
docker push saikrishna120705/claimdesk:day1
```

| Part of the name | Meaning |
|---|---|
| `saikrishna120705` | Docker Hub username (namespace) |
| `claimdesk` | Repository name |
| `day1` | Tag (version label) |

The push completed successfully, so the image is publicly pullable as `docker.io/saikrishna120705/claimdesk:day1` — the exact address the Kubernetes manifest uses to deploy ClaimDesk.

## 9. Pushing the Work to GitHub

The optimized `Dockerfile` and the new `.dockerignore` were committed and pushed to my fork:

- Repository: `https://github.com/saikrishna-ksquare/k-square-learner-repo`
- Branch: `main`
- Result: push completed (`main -> main`), so the grader can see the actual files, not only the story.

## 10. Key Concepts Learned

1. **Multi-stage builds** separate build-time tooling from runtime dependencies — build in stage 1, ship only the results.
2. **Base image choice** dominates image size: `python:3.12` → `python:3.12-slim` removed tooling the app never uses.
3. **`.dockerignore`** keeps the build context small and prevents accidental leaks (no `.git` history inside a published image).
4. **Non-root containers** (`USER appuser`) reduce the impact of any container compromise.
5. **`HEALTHCHECK`** lets Docker distinguish "container is running" from "app is actually working".
6. **Tagging** gives one image multiple names — local name for building, registry path for pushing.
7. **Registries** are the bridge between `docker build` and Kubernetes: whatever the registry, Kubernetes pulls by address.

## 11. Final Outcome

- Measured the baseline: **1.75 GB** starter image.
- Optimized to **252 MB (~85.6% smaller)**; content size 456 MB → 60.6 MB — via a multi-stage build on `python:3.12-slim`, a clean `.dockerignore` build context, a non-root `appuser` and a working `/health` Docker healthcheck.
- Verified the container runs as non-root (`whoami` → `appuser`).
- Published the image to Docker Hub as `saikrishna120705/claimdesk:day1`.
- Committed the `Dockerfile` and `.dockerignore` to my GitHub fork.

➡️ **Next:** the Kubernetes half — running this image on a real cluster with 2 replicas and PostgreSQL — is documented in **[days/day-02/notes.md](../day-02/notes.md)**.
