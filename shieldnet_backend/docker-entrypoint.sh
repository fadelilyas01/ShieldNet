#!/bin/sh
set -e

# ==============================================================================
# Script d'Initialisation Conteneur Production (Railway / Docker / Kubernetes)
# ==============================================================================

echo "=== ShieldNet Telecom Security Suite ==="
echo "Environnement : ${DJANGO_ENV:-production}"
echo "Port d'écoute : ${PORT:-8000}"

# 1. Application automatique des migrations de base de données (PostgreSQL / Supabase)
if [ "${SKIP_MIGRATIONS}" != "true" ]; then
  echo "Application des migrations de base de données..."
  python manage.py migrate --noinput || {
    echo "ERREUR : Échec des migrations de base de données !"
    exit 1
  }
  echo "Migrations appliquées avec succès."
fi

# 2. Collecte des assets statiques de l'administration et des pages publiques
if [ "${SKIP_COLLECTSTATIC}" != "true" ]; then
  echo "Collecte des fichiers statiques..."
  python manage.py collectstatic --noinput --clear || true
fi

# 3. Lancement du serveur d'application Gunicorn durci
echo "Démarrage de Gunicorn..."
exec gunicorn -c gunicorn.conf.py shieldnet_backend.wsgi:application
