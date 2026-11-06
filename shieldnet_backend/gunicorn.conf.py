# ==============================================================================
# ShieldNet Production Gunicorn Configuration (Railway / Supabase / Docker)
# ==============================================================================
import os
import multiprocessing

# 1. Liaison réseau dynamique (Crucial pour Railway : écoute sur la variable d'environnement $PORT)
port = os.environ.get("PORT", "8000")
bind = f"0.0.0.0:{port}"

# 2. Gestion des Workers & Threads (Standard Haute Concurrence optimisé pour Railway 512MB RAM)
# Par défaut 2 workers et 4 threads (gthread) pour garantir un démarrage fluide sans risque d'OOM (Out Of Memory)
workers = int(os.environ.get("WEB_CONCURRENCY", "2"))
worker_class = "gthread"
threads = int(os.environ.get("GUNICORN_THREADS", "4"))
worker_connections = 1000

# 3. Timeouts & Résilience
timeout = int(os.environ.get("GUNICORN_TIMEOUT", "60"))
graceful_timeout = int(os.environ.get("GUNICORN_GRACEFUL_TIMEOUT", "30"))
keepalive = int(os.environ.get("GUNICORN_KEEPALIVE", "5"))

# 4. Protection contre les fuites mémoire (Recyclage périodique avec gigue aléatoire)
max_requests = int(os.environ.get("GUNICORN_MAX_REQUESTS", "1000"))
max_requests_jitter = int(os.environ.get("GUNICORN_MAX_REQUESTS_JITTER", "50"))

# 5. Observabilité & Journalisation
accesslog = "-"  # stdout
errorlog = "-"   # stderr
loglevel = os.environ.get("GUNICORN_LOG_LEVEL", "info")
access_log_format = '%(h)s %(l)s %(u)s %(t)s "%(r)s" %(s)s %(b)s "%(f)s" "%(a)s" (%(D)s µs)'

# 6. Cycle de vie des processus
def on_starting(server):
    server.log.info("Demarrage du serveur Gunicorn ShieldNet pour l'environnement de production...")

def post_fork(server, worker):
    server.log.info(f"Worker Gunicorn ShieldNet active (PID: {worker.pid})")
