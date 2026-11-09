# ShieldNet Backend — API REST, Clustering & Console SOC (Django)

Serveur central de la plateforme **ShieldNet**, fournissant l'API REST haute performance pour l'application mobile, le moteur de modération par consensus citoyen et arbitrage IA contre les faux positifs, l'architecture haute disponibilité avec réplication de base de données et la console web SOC pour les analystes et administrateurs.

Développé avec **Python 3.12**, **Django 5.x** et **Django REST Framework (DRF)** selon le standard Zero-Vulnerability (ANSSI / OWASP Top 10 2021 / CWE Top 25 2024).

---

## 1. Rôle et Architecture Technique

Le backend assure huit missions critiques :

1. **Synchronisation différentielle (Delta Sync) & Filtre de Bloom** : Permet à l'application mobile de ne télécharger que les modifications récentes ou une empreinte probabiliste compacte en mémoire vive (avec protection DoS stricte et mise en cache serveur), minimisant la consommation de bande passante et de batterie.
2. **Collecte anonymisée par empreintes HMAC-SHA256** : Réception des signalements sous forme d'empreintes cryptographiques avec sel secret d'infrastructure. Aucun numéro de téléphone en clair n'est persisté en base de données.
3. **Moteur d'arbitrage par consensus citoyen et IA** : Analyse continue des contestations pour réhabiliter automatiquement les correspondants légitimes (hôpitaux, cliniques médicales, livreurs), avec synchronisation bidirectionnelle des propositions IA entre la console mobile et le portail SOC.
4. **Radar des arnaques et veille régionale** : Détection en temps réel des campagnes d'appels frauduleux ciblées par indicatif et filtrage territorialisé strict (Québec : indicatifs 514, 438, 450, 418, 819... ou autres provinces).
5. **Haute Disponibilité & Répartition de Charge (Read/Write Splitting)** : Routeur dynamique `PrimaryReplicaDatabaseRouter` orientant les requêtes de consultation vers le nœud réplique et les écritures vers le primaire.
6. **Authentification durcie, OTP & Sessions** : Authentification par email/mot de passe (Argon2id), intégration officielle Google OAuth2 et Apple Sign-In, codes de vérification OTP par courriel avec protection anti-bombardement (CWE-307), et rotation sécurisée des jetons JWT.
7. **Console d'administration SOC dynamiquement obscurcie** : Interface de supervision protégée contre la reconnaissance automatisée via la variable d'environnement `DJANGO_ADMIN_URL`, renvoyant un statut 404 et déclenchant des alertes de sécurité honeypot sur les URL conventionnelles.
8. **Infrastructure Fail-Secure & Sondes Dissociées** : Démarrage conteneurisé bloquant (`exit 1`) en cas d'échec de migration en production, et séparation rigoureuse de la sonde de vivacité (`/health/live/`) de la sonde d'état applicatif complète (`/api/v1/healthz/`).

---

## 2. Points d'Accès de l'API REST (`/api/v1/`)

Toutes les requêtes de l'application cliente sont authentifiées par clé d'API (`X-API-Key`) ou par jeton JWT :

### Authentification & Gestion de Compte
| Méthode | URL | Rôle |
|---|---|---|
| `POST` | `/api/v1/auth/register/` | Inscription d'un nouvel utilisateur (Email, mot de passe, région) |
| `POST` | `/api/v1/auth/login/` | Connexion par courriel et mot de passe (retourne JWT tokens + profil RBAC) |
| `POST` | `/api/v1/auth/email/send-otp/` | Envoi d'un code OTP à 6 chiffres par courriel avec rate-limiting strict |
| `POST` | `/api/v1/auth/email/verify-otp/` | Vérification de l'OTP et réinitialisation de mot de passe |
| `POST` | `/api/v1/auth/google/` | Authentification via jeton Google ID Token validé cryptographiquement |
| `POST` | `/api/v1/auth/apple/` | Authentification via jeton Apple ID Token avec validation des clés publiques Apple |
| `GET` | `/api/v1/auth/me/` | Récupération du profil courant et validation de session active |
| `POST` | `/api/v1/auth/password/change/` | Modification sécurisée du mot de passe avec confirmation par courriel |
| `POST` | `/api/v1/auth/token/refresh/` | Rafraîchissement du jeton d'accès JWT |

### Filtrage, Synchronisation & Radar
| Méthode | URL | Rôle |
|---|---|---|
| `GET` | `/api/v1/blacklist/?since=...` | Téléchargement incrémental ou complet de la liste de blocage |
| `GET` | `/api/v1/sync/status/` | Statut global de synchronisation et métadonnées du filtre de Bloom |
| `GET` | `/api/v1/sync/bloom-filter/` | Téléchargement du filtre de Bloom compact (borné de 1 Ko à 64 Ko avec cache 120s) |
| `POST` | `/api/v1/reports/` | Signalement d'un numéro indésirable sous forme d'empreinte HMAC |
| `POST` | `/api/v1/reports/safe/` | Contestation citoyenne pour la réhabilitation d'un numéro légitime |
| `GET` | `/api/v1/check/<hash>/` | Vérification unitaire du statut et du score d'un numéro (avec mise en cache) |
| `POST` | `/api/v1/check/batch/` | Vérification groupée d'un lot de numéros récents |
| `GET` | `/api/v1/ai/diagnose/?phone_number=...` | Analyse explicative et prédiction heuristique sur un numéro |
| `GET` | `/api/v1/threats/regional/?province=QC` | Radar des arnaques ciblées filtré rigoureusement par juridiction |
| `GET` | `/health/live/` | Sonde de vivacité ultra-légère pour conteneur / orchestration (Liveness Probe) |
| `GET` | `/health/ready/` | Sonde de préparation vérifiant la disponibilité applicative (Readiness Probe) |
| `GET` | `/api/v1/healthz/` | Sonde globale vérifiant la base de données PostgreSQL et le cache Redis |

### Administration SOC, Arbitrage IA & Modération
| Méthode | URL | Rôle |
|---|---|---|
| `GET` | `/api/v1/admin/stats/` | Statistiques globales SOC (numéros bloqués, signalements, consensus) |
| `GET` | `/api/v1/admin/reports/` | Liste des signalements nécessitant une validation |
| `POST` | `/api/v1/admin/moderate/` | Décision de blocage ou de blanchiment direct par empreinte |
| `GET` | `/api/v1/admin/ai-proposals/` | Consultation des propositions d'arbitrage générées par l'IA |
| `POST` | `/api/v1/admin/ai-proposals/` | Validation ou rejet bidirectionnel d'une proposition d'IA |
| `POST` | `/api/v1/admin/consensus-audit/` | Réévaluation automatique des seuils de consensus citoyen |
| `POST` | `/api/v1/admin/purge/` | Purge des signalements inactifs selon les délais légaux Loi 25 |
| `GET` | `/api/v1/admin/audit-logs/` | Journal inaltérable des actions avec pagination protégée et bornée |

---

## 3. Sécurité Avancée, WAF & Surveillance Sentry

- **Console SOC Obscurcie (`DJANGO_ADMIN_URL`)** :
  - Définie par variable d'environnement (ex. `DJANGO_ADMIN_URL=admin-portal-soc-3981a4/`).
  - L'accès aux chemins conventionnels (`/admin/`, `/admin/login/`, `/wp-login.php`, etc.) retourne une erreur 404 et déclenche un enregistrement d'alerte sécurité (honeypot).
- **Protection Anti-DoS sur le Filtre de Bloom (CWE-400 / CWE-369)** :
  - Bornage mathématique strict du paramètre `size_bits` entre 8 192 (1 Ko) et 524 288 (64 Ko).
  - Mise en cache mémoire du payload généré avec un TTL de 120 secondes pour prévenir les saturations processeur et mémoire.
- **Surveillance Sentry en Mode Fail-Secure** :
  - Initialisation protégée : l'application fonctionne parfaitement même si Sentry est injoignable ou désactivé.
  - Conformité Loi 25 QC : `send_default_pii = False`, filtrage automatique des données nominatives et des en-têtes d'autorisation.
  - Contournement automatique lors de l'exécution des tests unitaires (`IS_TESTING`).
- **Pare-feu Applicatif Embarqué (Embedded WAF)** :
  - Inspection proactive des User-Agents suspects (`sqlmap`, `nikto`, `nmap`).
  - Détection et neutralisation des injections dans les chaînes de requête (*Path Traversal*, SQLi, XSS).
  - Pièges honeypots sur les fichiers sensibles (`/.env`, `/.git/config`) avec mise en quarantaine immédiate de l'adresse IP attaquante (*IP Jail* 30 minutes).
- **Protection Anti-Brute Force** :
  - Rate limiting matériel et logiciel sur les points d'accès sensibles (`/api/v1/auth/login/`, `/send-otp/`, `/verify-otp/`).
- **En-têtes HTTP Durcis** :
  - Content Security Policy (CSP) sans `'unsafe-eval'`.
  - HSTS configuré avec un délai de 1 an (`SECURE_HSTS_SECONDS=31536000`).
  - Cookies de session sécurisés (`HttpOnly`, `SameSite=Strict`, `Secure`).

---

## 4. Installation et Démarrage Local

### 1. Environnement Virtuel et Dépendances
```powershell
cd shieldnet_backend

# Créer et activer l'environnement virtuel
python -m venv venv
.\venv\Scripts\Activate.ps1

# Installer les dépendances
pip install -r requirements.txt
```

### 2. Base de Données et Initialisation des Profils
```powershell
# Appliquer les migrations
python manage.py migrate

# Initialiser le compte administrateur et le gestionnaire
python manage.py ensure_admin
python manage.py ensure_manager
```

### 3. Exécution des Tests Automatisés (177 tests)
```powershell
# Exécuter l'ensemble de la suite de tests backend
python manage.py test
```
*La suite de tests (177/177 au vert) valide les modèles, l'authentification JWT/OAuth/Apple, les codes OTP, le consensus citoyen, le WAF embarqué, les pièges honeypot, le routage multi-bases, la télémétrie Sentry, le filtre de Bloom durci, l'arbitrage IA et la résistance aux injections SQL, XSS, SSRF et attaques temporelles.*

### 4. Démarrage du Serveur
```powershell
python manage.py runserver 0.0.0.0:8000
```

Accès aux services :
- **Console d'administration SOC** : `http://127.0.0.1:8000/<DJANGO_ADMIN_URL>/`
- **Documentation OpenAPI / Swagger** : [http://127.0.0.1:8000/api/v1/docs/](http://127.0.0.1:8000/api/v1/docs/)
- **Sonde de vivacité** : [http://127.0.0.1:8000/health/live/](http://127.0.0.1:8000/health/live/)
- **Sonde de santé globale** : [http://127.0.0.1:8000/api/v1/healthz/](http://127.0.0.1:8000/api/v1/healthz/)
