# Day 1 – ClaimDesk Docker Image Optimization

## 1. Objective

The objective of Day 1 was to optimize the ClaimDesk application Docker image and prepare it for a production-style container environment.

The main goals were:

- Measure the original Docker image size.
- Optimize the Dockerfile using a lightweight base image and multi-stage build.
- Exclude unnecessary files from the Docker build context.
- Run the application as a non-root user.
- Configure a Docker health check.
- Build and verify the optimized image.
- Prepare the image for Docker Hub and push the code changes to GitHub.

## 2. Initial Docker Image Measurement

Before making any changes, I built the original Docker image:

```bash
docker build -t claimdesk:before .
```

Then I checked the image details:

```bash
docker images
```

**Original image measurements:**

| Metric | Original Image |
|---|---:|
| Image tag | `claimdesk:before` |
| Disk usage | 1.75 GB |
| Content size | 456 MB |

**Observation:** The original Docker image used the full `python:3.12` base image. I used these measurements as the baseline for evaluating the optimization.

## 3. Dockerfile Optimization

I replaced the original Dockerfile with an optimized multi-stage Dockerfile using `python:3.12-slim`.

### Changes implemented

1. **Lightweight base image:** Used `python:3.12-slim` instead of the full Python image to reduce the base image size.

2. **Multi-stage build:** Created separate build and runtime stages. Dependencies are installed in the build stage and copied into the final runtime stage.

3. **Dependency installation:** Installed dependencies from `requirements.txt` using:

   ```dockerfile
   RUN pip install --no-cache-dir --prefix=/install -r requirements.txt
   ```

4. **Selective file copying:** Copied only the required application and scripts directories into the final image.

5. **Non-root user:** Created a dedicated user named `appuser` and switched to that user using `USER appuser`.

6. **Port declaration:** Added `EXPOSE 8000` to document the application's container port.

7. **Health check:** Configured a Docker `HEALTHCHECK` that calls the application's `/health` endpoint using Python's standard library.

8. **Python optimization settings:** Added `PYTHONDONTWRITEBYTECODE=1` and `PYTHONUNBUFFERED=1`.

### Multi-stage build structure

- **Build stage:** Installs Python dependencies into `/install`.
- **Runtime stage:** Starts from a fresh `python:3.12-slim` image and copies the installed dependencies and required application files.

This prevents unnecessary build-stage files from being included in the final runtime image.

## 4. Docker Build Context Optimization

Created a `.dockerignore` file in the same directory as the Dockerfile.

### `.dockerignore`

```text
.git
tests/
k8s/
__pycache__/
*.pyc
```

**Purpose:** These entries exclude Git metadata, tests, Kubernetes files, Python cache directories, and compiled Python files from the Docker build context.

This helps avoid sending unnecessary files to the Docker build process.

## 5. Build and Verify the Optimized Image

Built the optimized Docker image:

```bash
docker build -t claimdesk:day1 .
```

Then checked the image sizes:

```bash
docker images
```

**Optimized image measurements:**

| Metric | Original Image | Optimized Image |
|---|---:|---:|
| Image tag | `claimdesk:before` | `claimdesk:day1` |
| Disk usage | 1.75 GB | 252 MB |
| Content size | 456 MB | 60.6 MB |

### Image size improvement

- Original disk usage: **1.75 GB**
- Optimized disk usage: **252 MB**
- Approximate disk usage reduction: **85.6%**

The content size decreased from **456 MB to 60.6 MB**, an approximate reduction of **86.7%**.

**Learning:** Using a slim base image, multi-stage builds, and a clean build context can significantly reduce Docker image size.

## 6. Verify Non-root Container Execution

To verify which user runs inside the optimized container, I executed:

```bash
docker run --rm claimdesk:day1 whoami
```

**Output:**

```text
appuser
```

**Result:** The container runs as `appuser` rather than the root user.

**Learning:** Running containers as non-root reduces unnecessary privileges and improves container security.

## 7. Docker Hub Image Tagging

Prepared the optimized image with my Docker Hub repository name:

```bash
docker tag claimdesk:day1 saikrishna120705/claimdesk:day1
```

The local image list showed:

```text
claimdesk:day1
saikrishna120705/claimdesk:day1
```

Both tags referenced the same image ID:

```text
8fc1a7d5ca19
```

**Observation:** This confirms that the Docker Hub repository tag exists locally and points to the optimized image. A successful `docker push` is still required to confirm that the image has been uploaded to Docker Hub.

Push command:

```bash
docker push saikrishna120705/claimdesk:day1
```

## 8. GitHub Repository Update

Committed and pushed the Day 1 code changes to my GitHub repository.

**Repository:**

https://github.com/saikrishna-ksquare/k-square-learner-repo

**Branch:** `main`

**Successful push output:**

```text
13e2bca..fdf5203  main -> main
```

**Result:** The Git push completed successfully, and the `main` branch was updated.

## 9. Key Concepts Learned

1. Docker images and containers.
2. Lightweight Docker base images.
3. Multi-stage Docker builds.
4. Docker build context and `.dockerignore`.
5. Dependency installation and image-layer optimization.
6. Running containers with non-root users.
7. Docker `EXPOSE` and `HEALTHCHECK`.
8. Docker image tagging and registry workflows.
9. Git staging, commits, and pushing changes to GitHub.
10. Comparing Docker image sizes before and after optimization.

## 10. Final Outcome

Successfully optimized the ClaimDesk Docker image using a multi-stage build and the lightweight `python:3.12-slim` base image.

The measured Docker disk usage decreased from **1.75 GB to 252 MB**, an improvement of approximately **85.6%**.

Also:

- Created a `.dockerignore` file.
- Configured the container to run as the non-root `appuser`.
- Added a Docker health check for the `/health` endpoint.
- Built and tagged the optimized image locally.
- Verified that both local image tags reference the same image ID.
- Successfully pushed the code changes to the GitHub `main` branch.

**Overall:** Completed the Docker image optimization and non-root execution verification for the recorded Day 1 work. Docker Hub upload and Kubernetes deployment/testing remain separate verification steps.
