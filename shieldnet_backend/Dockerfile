# ==============================================================================
# Multi-Stage Hardened Production Dockerfile (DevSecOps Zero-Vulnerability Standard)
# Compatible Railway.app, Supabase PostgreSQL, Kubernetes & Docker Compose
# ==============================================================================

# Étape 1 : Builder (compilation des dépendances)
FROM python:3.11-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /build

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# Étape 2 : Runtime final minimal et durci
FROM python:3.11-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/install/bin:$PATH" \
    PYTHONPATH="/install/lib/python3.11/site-packages:$PYTHONPATH"

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq5 \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Copie des dépendances compilées depuis le builder
COPY --from=builder /install /install

# Copie du code applicatif
COPY . /app/

# Rendre le script d'entrée exécutable
RUN chmod +x /app/docker-entrypoint.sh

# Création de l'utilisateur non-privilégié dédié (UID/GID 10001) - Standard DevSecOps
RUN groupadd -g 10001 appgroup && \
    useradd -u 10001 -g appgroup -s /sbin/nologin -d /app appuser && \
    mkdir -p /app/staticfiles && \
    chown -R appuser:appgroup /app

USER 10001:10001

# Le port d'écoute est défini dynamiquement par Railway via la variable $PORT (défaut 8000)
EXPOSE 8000

# Sonde de santé applicative conforme LivenessProbe
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD curl -f -L http://localhost:${PORT:-8000}/health/live/ || exit 1

ENTRYPOINT ["/app/docker-entrypoint.sh"]
CMD ["gunicorn", "-c", "gunicorn.conf.py", "shieldnet_backend.wsgi:application"]
