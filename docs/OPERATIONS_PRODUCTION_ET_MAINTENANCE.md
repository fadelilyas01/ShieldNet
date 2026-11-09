# ShieldNet — Guide des Opérations, Déploiement, Maintenance & Scalabilité

Ce document constitue la référence opérationnelle pour la mise en production, l'exploitation quotidienne, la maintenance préventive et la gestion des incidents de la plateforme **ShieldNet** (Mobile Flutter + Backend Django REST).

---

## 1. Matrice des Rôles et Responsabilités (RACI)

| Domaine d'activité | DevOps / SysAdmin | Analyste Sécurité / SOC | Développeur Backend | Développeur Mobile |
|---|:---:|:---:|:---:|:---:|
| Déploiement et orchestration serveur | **R** / **A** | C | C | I |
| Gestion des clés et secrets de production | **A** | **R** | C | C |
| Surveillance de la réputation & modération | I | **R** / **A** | I | I |
| Déblocage urgent de faux-positifs | I | **R** / **A** | C | I |
| Mises à jour de schémas & migrations BD | C | I | **R** / **A** | I |
| Publication et compatibilité mobile | I | I | C | **R** / **A** |
| Gestion de crise et reprise après incident (PRA) | **R** | **A** | C | C |

*Légende : **R** = Réalisateur (Responsible), **A** = Décideur (Accountable), **C** = Consulté (Consulted), **I** = Informé (Informed).*

---

## 2. Checklist de Déploiement en Production (Go-Live Checklist)

Avant toute bascule en production réelle, valider l'ensemble des points de contrôle suivants :

### A. Sécurité, Environnement & Variables de Production
- [ ] Créer le fichier `.env.production` à partir du template modèle `shieldnet_backend/.env.production.example` (permissions `chmod 600`).
- [ ] `DJANGO_ENV=production` et `DJANGO_DEBUG=False` impérativement configurés.
- [ ] `ALLOWED_HOSTS` configuré avec les domaines réels sans caractère générique (`*` est formellement interdit en production et lève une exception `ImproperlyConfigured`).
- [ ] `CORS_ALLOW_ALL_ORIGINS=False` et `CORS_ALLOWED_ORIGINS` restreint aux domaines d'administration autorisés (`https://admin.shieldnet.app`).
- [ ] `CSRF_TRUSTED_ORIGINS` configuré avec le protocole HTTPS pour tous les hôtes autorisés.
- [ ] Secrets de production validés (aucun préfixe de dev tel que `dev-`, `test-`, `change-me`, `django-insecure` ; minimum 50 caractères pour `SECRET_KEY`, 32 pour `API_KEY` et `HMAC_SECRET_SALT`).
- [ ] TLS / HTTPS durci :
  - `SECURE_SSL_REDIRECT=True`
  - `SECURE_PROXY_SSL_HEADER=('HTTP_X_FORWARDED_PROTO', 'https')` (derrière reverse-proxy Nginx / ALB / Railway Edge)
  - `SECURE_HSTS_SECONDS=31536000` (1 an) avec `SECURE_HSTS_INCLUDE_SUBDOMAINS=True` et `SECURE_HSTS_PRELOAD=True`
  - `SESSION_COOKIE_SECURE=True`, `CSRF_COOKIE_SECURE=True`, `SESSION_COOKIE_HTTPONLY=True`
  - `SECURE_REFERRER_POLICY=strict-origin-when-cross-origin`
- [ ] `DJANGO_ADMIN_URL` configuré sur un chemin secret non conventionnel (ex. `admin-portal-soc-3981a4/`) et tests d'étanchéité honeypot validés (404 sur `/admin/`).
- [ ] `SENTRY_DSN` configuré pour le suivi des erreurs avec assainissement PII vérifié (`send_default_pii = False`).
- [ ] Protection DoS du filtre de Bloom validée (taille bornée entre 8 192 et 524 288 bits, cache 120s actif).
- [ ] En-tête `X-API-Version: 1.0.0` présent sur chaque réponse API.

### B. Conteneurisation & Infrastructure Fail-Secure
- [ ] Script [`docker-entrypoint.sh`](file:///C:/Projet/ShieldNet/shieldnet_backend/docker-entrypoint.sh) vérifié : arrêt bloquant (`exit 1`) en cas d'échec de migration en production.
- [ ] Configuration des sondes Railway / Kubernetes vérifiée :
  - Sonde de vivacité (Liveness) pointant sur `/health/live/` (timeout 120s).
  - Sonde d'état (Readiness) pointant sur `/health/ready/` et `/api/v1/healthz/`.
- [ ] Audit des dépendances validé : `pip-audit -r requirements.txt` ne détecte aucune vulnérabilité.
- [ ] Audit statique et dépendances validé : `pip-audit -r requirements.txt` ne rapporte aucune vulnérabilité (0 critique, 0 élevée, 0 moyenne, 0 faible) et l'ensemble des 378 tests automatisés de `test-all.ps1` sont au vert.

### C. Base de Données et Cache
- [ ] PostgreSQL 16 configuré avec collation UTF-8 et extension `pg_trgm` (si requise).
- [ ] Index B-Tree validés sur les colonnes de filtrage critique (`phone_hash`, `is_blocked`, `updated_at`).
- [ ] Redis 7 provisionné avec mot de passe fort et persistance RDB/AOF activée.
- [ ] Connection Pooling configuré (ex. PgBouncer : pool de 50 connexions pour 500 clients concurrents).

### D. Application Mobile Flutter
- [ ] Fichier `.env` mobile initialisé selon le gabarit `ShieldNet/.env.production.example`.
- [ ] `API_BASE_URL` configuré sur l'URL HTTPS finale de production (ex. `https://api.shieldnet.app/api/v1`).
- [ ] `CERTIFICATE_PINNING_ENABLED=true` avec empreinte SHA-256 du certificat de production valide.
- [ ] Build release compilé sans drapeaux de debug (`flutter build apk --release` ou AAB pour Google Play).
- [ ] Obfuscation du code activée (`--obfuscate --split-debug-info=...`).
- [ ] Clé API et sel de hachage injectés via variables de compilation sécurisées (`--dart-define` ou `.env.production`).
- [ ] Télémétrie Sentry mobile initialisée en mode *fail-secure* avec assainissement PII validé.
- [ ] Suite de tests Zero-Overflow validée (72/72 scénarios résolutions et échelles de texte 1.0x, 1.22x, 1.40x).

---

## 3. Stratégie de Sauvegardes & Reprise après Incident (PRA / DRP)

### Objectifs de Continuité d'Activité
- **RTO (Recovery Time Objective) :** < 15 minutes en cas de sinistre serveur.
- **RPO (Recovery Point Objective) :** < 1 heure de perte de données maximale.

### A. Procédure de Sauvegarde Automatisée

Un script cron quotidien (`/usr/local/bin/shieldnet_backup.sh`) effectue la sauvegarde à chaud :

```bash
#!/usr/bin/env bash
set -eo pipefail

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_DIR="/var/backups/shieldnet"
DATABASE="shieldnet_prod"

mkdir -p "${BACKUP_DIR}"

# 1. Dump chiffré de la base de données PostgreSQL
pg_dump -U postgres -Fc "${DATABASE}" | openssl enc -aes-256-cbc -salt -pbkdf2 \
  -pass file:/etc/shieldnet/backup.key \
  -out "${BACKUP_DIR}/shieldnet_db_${TIMESTAMP}.dump.enc"

# 2. Synchronisation sécurisée vers un stockage hors-site (S3 / R2)
aws s3 cp "${BACKUP_DIR}/shieldnet_db_${TIMESTAMP}.dump.enc" s3://shieldnet-backups-vault/daily/

# 3. Rétention : suppression des dumps locaux de plus de 14 jours
find "${BACKUP_DIR}" -type f -name "*.dump.enc" -mtime +14 -delete
```

### B. Procédure de Restauration d'Urgence

1. **Rapatrier le dump le plus récent :**
   ```bash
   aws s3 cp s3://shieldnet-backups-vault/daily/shieldnet_db_YYYYMMDD_HHMMSS.dump.enc /tmp/
   ```

2. **Déchiffrer l'archive :**
   ```bash
   openssl enc -d -aes-256-cbc -pbkdf2 \
     -pass file:/etc/shieldnet/backup.key \
     -in /tmp/shieldnet_db_YYYYMMDD_HHMMSS.dump.enc \
     -out /tmp/shieldnet_db.dump
   ```

3. **Restaurer la base de données :**
   ```bash
   pg_restore -U postgres -d shieldnet_prod --clean --if-exists /tmp/shieldnet_db.dump
   rm -f /tmp/shieldnet_db.dump /tmp/shieldnet_db_*.dump.enc
   ```

4. **Vérifier l'intégrité :**
   ```bash
   docker compose exec web python manage.py check
   docker compose exec web python manage.py test
   ```

---

## 4. Politique de Déploiement et de Rollback

### Déploiement Zero-Downtime (Rolling Updates)
1. **Migrations additives uniquement :** Ne jamais renommer ni supprimer de colonne dans la même version applicative.
   - Étape 1 : Ajouter la nouvelle colonne en `null=True`.
   - Étape 2 : Déployer le nouveau code backend qui écrit dans les deux colonnes.
   - Étape 3 : Script de remplissage des anciennes lignes.
   - Étape 4 (Version suivante) : Supprimer l'ancienne colonne.
2. **Bascule de conteneurs :** Utiliser les sondes de santé (`/health/live/` et `/health/ready/`) avant de rediriger le trafic Nginx ou le load balancer.

### Procédure de Rollback Immédiat
Si une anomalie critique ou une régression est constatée post-déploiement :

```bash
# 1. Rétablir immédiatement l'image Docker précédente
docker compose stop web
docker compose up -d web:previous-tag

# 2. Si une migration de base doit être annulée :
docker compose exec web python manage.py migrate shield_api 000X_previous_migration

# 3. Vider le cache Redis pour éliminer tout résidu incohérent
docker compose exec redis redis-cli FLUSHDB

# 4. Vérifier la reprise du service
curl -I https://api.shieldnet.app/health/live/
curl -I https://api.shieldnet.app/api/v1/healthz/
```

---

## 5. Maintenance Préventive et Tâches Récurrentes

```bash
# Nettoyage des signalements inactifs (Conformité Loi 25)
python manage.py purge_stale_reports --days=90

# Réévaluation manuelle des seuils de consensus citoyen
python manage.py run_consensus_audit

# Vérification des métriques de santé
curl -s http://127.0.0.1:8000/api/v1/metrics/
```
