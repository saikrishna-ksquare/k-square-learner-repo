
# ==========================================
# STAGE 1: BUILD
# ==========================================
 
FROM python:3.12-slim AS build
 
# Python optimization settings
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
 
WORKDIR /build
 
# Copy only dependency file first
COPY requirements.txt .
 
# Install dependencies separately
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt
 
 
# ==========================================
# STAGE 2: RUNTIME
# ==========================================
 
FROM python:3.12-slim AS runtime
 
# Python runtime settings
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1
 
WORKDIR /app
 
# Copy only installed dependencies from build stage
COPY --from=build /install /usr/local
 
# Create a non-root user
RUN useradd --create-home --shell /usr/sbin/nologin appuser
 
# Copy only required application files
COPY --chown=appuser:appuser app ./app
COPY --chown=appuser:appuser scripts ./scripts
 
# Switch to non-root user
USER appuser
 
# Application port
EXPOSE 8000
 
# Application health check
HEALTHCHECK --interval=30s --timeout=3s \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health', timeout=2)" || exit 1
 
# Start FastAPI application
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]

