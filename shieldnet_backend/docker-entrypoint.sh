#!/bin/sh
set -e

# ==============================================================================
# Script d'Initialisation Conteneur Production (Railway / Docker / Kubernetes)
# ==============================================================================

echo "=== ShieldNet Telecom Security Suite ==="
echo "Environnement : ${DJANGO_ENV:-production}"
echo "Port d'ecoute : ${PORT:-8000}"

# Eviter l'auto-recursion si Railway passe le chemin du script en argument
if [ "$1" = "/app/docker-entrypoint.sh" ] || [ "$1" = "docker-entrypoint.sh" ]; then
  shift
fi

# 1. Collecte des assets statiques de l'administration et des pages publiques (WhiteNoise)
if [ "${SKIP_COLLECTSTATIC}" != "true" ]; then
  echo "Collecte des fichiers statiques avec WhiteNoise..."
  python manage.py collectstatic --noinput || true
fi

# 2. Application automatique des migrations de base de donnees (PostgreSQL / Supabase)
if [ "${SKIP_MIGRATIONS}" != "true" ]; then
  echo "Application des migrations de base de donnees..."
  MIGRATION_SUCCESS=0
  for attempt in 1 2 3 4 5; do
    echo "Tentative de migration $attempt / 5..."
    if python manage.py migrate --noinput; then
      MIGRATION_SUCCESS=1
      echo "Migrations appliquees avec succes."
      break
    fi
    echo "Echec tentative $attempt. Nouvelle tentative dans $((attempt * 2)) secondes..."
    sleep $((attempt * 2))
  done

  if [ $MIGRATION_SUCCESS -eq 0 ]; then
    echo "=================================================================="
    echo "AVERTISSEMENT : Echec de l'application des migrations."
    echo "Verifiez la variable DATABASE_URL dans Railway :"
    echo " - Supabase Transaction Pooler : port 6543 (IPv4)"
    echo " - Utilisateur requis sur le pooler : postgres.[PROJECT-REF]"
    echo " - Mot de passe sans caracteres speciaux non encodes"
    echo "=================================================================="
    if [ "${STRICT_MIGRATIONS}" = "true" ] || [ "${DJANGO_ENV}" = "production" ] || [ -n "${RAILWAY_ENVIRONMENT}" ] || [ -n "${RAILWAY_PROJECT_ID}" ]; then
      echo "ERREUR CRITIQUE : Mode Fail-Secure actif en production. Arret du conteneur car les migrations ont echoue."
      exit 1
    fi
  fi
fi

# 3. Purge légale Loi 25 (rétention maximale 30 jours, y compris les IP du honeypot).
#    Exécutée à chaque démarrage en complément du cron quotidien Railway
#    (commande : python manage.py purge_expired_records). Un échec ne bloque pas le démarrage
#    mais est signalé explicitement dans les journaux.
if [ "${SKIP_RETENTION_PURGE}" != "true" ]; then
  echo "Purge de retention Loi 25 (30 jours)..."
  if ! python manage.py purge_expired_records --days "${RETENTION_DAYS:-30}"; then
    echo "AVERTISSEMENT : la purge de retention a echoue. Verifier le cron quotidien."
  fi
  # Suppression des jetons JWT expires de la liste noire (donnees devenues inutiles)
  python manage.py flushexpiredtokens || echo "AVERTISSEMENT : flushexpiredtokens a echoue."
fi

# 4. Lancement de Gunicorn ou de la commande passee en parametre
if [ $# -gt 0 ]; then
  echo "Execution de la commande : $@"
  exec "$@"
else
  echo "Demarrage de Gunicorn..."
  exec gunicorn -c gunicorn.conf.py shieldnet_backend.wsgi:application
fi
