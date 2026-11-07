# ShieldNet Backend — API REST, Clustering & Console SOC (Django)

Serveur central de la plateforme **ShieldNet**, fournissant l'API REST haute performance pour l'application mobile, le moteur de modération par consensus citoyen contre les faux positifs, l'architecture haute disponibilité avec réplication de base de données et la console web SOC pour les analystes et administrateurs.

Développé avec **Python 3.12**, **Django 5.x** et **Django REST Framework (DRF)** selon le standard Zero-Vulnerability.

---

## 1. Rôle et Architecture Technique

Le backend assure sept missions critiques :

1. **Synchronisation différentielle (Delta Sync)** : Permet à l'application mobile de ne télécharger que les modifications récentes (nouveaux numéros bloqués ou réhabilitations), minimisant la consommation de données et de batterie.
2. **Collecte anonymisée par empreintes HMAC-SHA256** : Réception des signalements sous forme d'empreintes cryptographiques avec sel secret d'infrastructure. Aucun numéro de téléphone en clair n'est persisté en base de données.
3. **Moteur d'arbitrage et consensus citoyen** : Analyse continue des contestations pour réhabiliter automatiquement les correspondants légitimes (hôpitaux, cliniques médicales, livreurs).
4. **Radar des arnaques et veille régionale** : Détection en temps réel des campagnes d'appels frauduleux ciblées par indicatif et filtrage territorialisé strict (Québec : indicatifs 514, 438, 450, 418, 819... ou autres provinces).
5. **Haute Disponibilité & Répartition de Charge (Read/Write Splitting)** : Routeur dynamique `PrimaryReplicaDatabaseRouter` orientant les requêtes de consultation vers le nœud réplique et les écritures vers le primaire.
6. **Authentification durcie, OTP & Sessions** : Authentification par email/mot de passe (Argon2id), intégration officielle Google OAuth2 et Apple Sign-In, codes de vérification OTP par courriel avec protection anti-brute force, et rotation des jetons JWT.
7. **Console d'administration SOC dynamiquement obscurcie** : Interface de supervision protégée contre la reconnaissance automatisée via la variable d'environnement `DJANGO_ADMIN_URL` et des pièges honeypot sur les URL d'attaque usuelles.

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
| `GET` | `/api/v1/sync/status/` | Statut global de synchronisation et version du filtre Bloom |
| `POST` | `/api/v1/reports/` | Signalement d'un numéro indésirable sous forme d'empreinte HMAC |
| `POST` | `/api/v1/reports/safe/` | Contestation citoyenne pour la réhabilitation d'un numéro légitime |
| `GET` | `/api/v1/check/<hash>/` | Vérification unitaire du statut et du score d'un numéro |
| `POST` | `/api/v1/check/batch/` | Vérification groupée d'un lot de numéros récents |
| `GET` | `/api/v1/ai/diagnose/?phone_number=...` | Analyse explicative et prédiction heuristique sur un numéro |
| `GET` | `/api/v1/threats/regional/?province=QC` | Radar des arnaques ciblées filtré rigoureusement par juridiction |
| `GET` | `/api/v1/health/` | Sonde de bon fonctionnement du serveur et de la base de données |

### Administration SOC & Modération
| Méthode | URL | Rôle |
|---|---|---|
| `GET` | `/api/v1/admin/stats/` | Statistiques globales SOC (numéros bloqués, signalements, consensus) |
| `GET` | `/api/v1/admin/reports/` | Liste des signalements nécessitant une validation |
| `POST` | `/api/v1/admin/moderate/` | Décision de blocage ou de blanchiment direct par empreinte |
| `POST` | `/api/v1/admin/consensus-audit/` | Réévaluation automatique des seuils de consensus citoyen |
| `POST` | `/api/v1/admin/purge/` | Purge des signalements inactifs selon les délais légaux Loi 25 |
| `GET` | `/api/v1/admin/audit-logs/` | Journal inaltérable des actions de modération et d'administration |

---

## 3. Sécurité Avancée & Surveillance Sentry

- **Console SOC Obscurcie (`DJANGO_ADMIN_URL`)** :
  - Définie par variable d'environnement (ex. `DJANGO_ADMIN_URL=admin-portal-soc-3981a4/`).
  - L'accès aux chemins standards (`/admin/`, `/admin/login/`, `/wp-login.php`, etc.) retourne une erreur 404 et déclenche un enregistrement d'alerte sécurité (honeypot).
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

### 3. Exécution des Tests Automatisés (141 tests)
```powershell
# Exécuter l'ensemble de la suite de tests backend
python manage.py test shield_api
```
*La suite de tests (141/141 au vert) valide les modèles, l'authentification JWT/OAuth/Apple, les codes OTP, le consensus citoyen, le WAF embarqué et les pièges honeypot, le routage multi-bases, la télémétrie Sentry et la résistance aux injections SQL, XSS, SSRF et attaques temporelles.*

### 4. Démarrage du Serveur
```powershell
python manage.py runserver 0.0.0.0:8000
```

Accès aux services :
- **Console d'administration SOC** : `http://127.0.0.1:8000/<DJANGO_ADMIN_URL>/`
- **Documentation OpenAPI / Swagger** : [http://127.0.0.1:8000/api/v1/docs/](http://127.0.0.1:8000/api/v1/docs/)
- **Sonde de santé** : [http://127.0.0.1:8000/api/v1/health/](http://127.0.0.1:8000/api/v1/health/)
