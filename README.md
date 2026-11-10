# ShieldNet — Protection Télécom Mobile & Respect de la Vie Privée

**ShieldNet** est une suite de cybersécurité télécom mobile (Android & iOS) et un serveur d'intelligence des menaces (Django REST API) conçus pour bloquer en silence les appels frauduleux, les vagues d'usurpation régionale (*Neighbor Spoofing*) et les SMS d'hameçonnage sur le plan de numérotation nord-américain (+1, Québec, Canada et États-Unis).

Conçu selon le principe de **Privacy by Design** (conformité stricte avec la **Loi 25 du Québec**, la **LPRPDE/PIPEDA** canadienne et la **TCPA** américaine), ShieldNet garantit qu'**aucun carnet d'adresses ni aucun numéro en clair** n'est téléversé sur un serveur distant. Les décisions de filtrage sont prises localement sur l'appareil en **moins de 2 millisecondes**.

---

## 1. Architecture & Fonctionnalités Clés

### Filtrage Natif Temps Réel (< 2 ms) & Mode Hors-Ligne
- **Android (`ShieldNetCallScreeningService` en Kotlin)** : Interception système au niveau `TelecomManager` avant la première sonnerie, appuyée sur un filtre de Bloom probabiliste en mémoire vive (< 0,1 ms) et une base SQLite locale en mode `WAL` (*Write-Ahead Logging*, < 1,5 ms).
- **iOS (`CallDirectoryHandler` en Swift)** : Extension native `CXCallDirectoryProvider` (CallKit) pour le blocage et l'identification hors-ligne des numéros malveillants.
- **Tuile de Configuration Rapide Android (`ShieldNetTileService`) & Widget d'accueil (`ShieldNetAppWidgetProvider`)** : Activation en un geste du **Mode Bouclier Strict** (Contacts Uniquement) depuis le volet de notifications Android.
- **Immunité Inviolable des Urgences & Proches** : Les services d'urgence (`911`, `811` Info-Santé, `988`) et les contacts enregistrés de l'utilisateur ne sont jamais filtrés.

### Protection contre les Menaces Télécom Modernes
- **Détection d'Usurpation de Voisinage (*Neighbor Spoofing*)** : Détection locale des appels imitant l'indicatif régional et le préfixe à 6 chiffres (`NPA-NXX`) de l'utilisateur.
- **Bouclier Anti-Wangiri (Appels en absence surtaxés)** : Blocage préventif des préfixes internationaux et satellites à haut risque de facturation frauduleuse.
- **Radar Régional des Arnaques** : Alertes territorialisées par province/état (filtrage dédié pour le Québec : indicatifs `514`, `438`, `450`, `418`, `819`, `367`, `581`, `873`).
- **Inspecteur de SMS & Liens Hors-Ligne** : Analyse heuristique locale des messages texte et détection des URL d'hameçonnage (punycode/homographes `xn--`, raccourcisseurs d'URL, TLD suspects, usurpation bancaire ou gouvernementale).

### Confidentialité Cryptographique & Sécurité applicative
- **Pseudonymisation HMAC-SHA256** : L'espace de numérotation nord-américain (~780 millions de numéros, soit ~29,5 bits d'entropie) étant vulnérable aux tables précalculées (*rainbow tables*) sur un simple SHA-256 non salé, ShieldNet utilise exclusivement des empreintes **HMAC-SHA256** salées pour les échanges réseau et le stockage en base.
- **Verrouillage de Session & Biométrie Matérielle (Class 3)** : Verrouillage automatique après 5 minutes d'inactivité avec déverrouillage prioritaire par capteur d'empreinte digitale ou Face ID (`biometricOnly: true`), repli par mot de passe protégé contre le brute-force (verrouillage temporisé après 3 échecs) et récupération par code OTP à 6 chiffres.
- **Contrôle d'Accès par Rôles (RBAC)** :
  - **Citoyen** : Tableau de bord de protection, bilan de sérénité, liste noire personnelle, inspecteur SMS et réglages de confidentialité.
  - **Gestionnaire Télécom** : Console de modération, arbitrage des signalements et propositions IA, outils de diagnostic.
  - **Administrateur SOC** : Supervision complète, gestion des rôles utilisateurs, registres d'audit inaltérables (`AuditLog`) et purges conformes à la Loi 25.

---

## 2. Structure du Dépôt

```text
ShieldNet/
├── ShieldNet/                        # Application mobile Flutter (Android & iOS)
│   ├── android/                      # Moteur natif Kotlin (CallScreeningService, TileService, AppWidget, SQLite WAL)
│   ├── ios/                          # Runner iOS & Extension CallKit (ShieldNetCallExtension)
│   ├── lib/
│   │   ├── core/                     # Base SQLite WAL, client Dio, cryptographie HMAC, biométrie, Sentry, thème
│   │   ├── features/
│   │   │   ├── call_filtering/       # Accueil, activité, radar régional, contrôleurs et cas d'utilisation
│   │   │   ├── community/            # Impact citoyen et contribution communautaire
│   │   │   ├── onboarding/           # Configuration initiale et permissions natives
│   │   │   ├── settings/             # Paramètres, sécurité, liste blanche d'urgence, console Admin/SOC
│   │   │   └── sms_inspector/        # Analyseur hors-ligne de SMS et liens suspects
│   │   ├── l10n/                     # Localisation bilingue (Français / Anglais)
│   │   └── main.dart                 # Point d'entrée sécurisé (ErrorBoundary, Sentry Zero-PII, Riverpod)
│   └── test/                         # 176 tests automatisés (unitaires, services, widgets & 72 scénarios responsive)
│
├── shieldnet_backend/                # Serveur API REST & Console SOC (Django 5 / DRF)
│   ├── shield_api/                   # Modèles, vues API, consensus citoyen, arbitrage IA, WAF embarqué, tâches
│   │   ├── services/                 # Bloom filter, réputation, immunité, détection spoofing/snowshoeing, courriels
│   │   └── tests/                    # 187 tests automatisés (API, sécurité, RBAC, OAuth, pentest, résilience)
│   ├── shieldnet_backend/            # Configuration Django durcie, CSP, HSTS et routage
│   ├── templates/                    # Interfaces web publiques (Centre d'aide) et console SOC
│   ├── Dockerfile                    # Image de production multi-stage non-root (UID 10001)
│   └── docker-entrypoint.sh          # Script de démarrage Fail-Secure
│
├── supabase/                         # Schéma PostgreSQL et politiques Row-Level Security (RLS)
├── .github/workflows/ci.yml          # Pipeline CI/CD GitHub Actions (pip-audit, migrations, tests Backend & Mobile)
├── Dockerfile                        # Dockerfile racine pour déploiement Cloud / Railway
├── docker-compose.yml                # Environnement conteneurisé local (PostgreSQL, Redis, Backend)
├── railway.toml                      # Configuration de déploiement et sondes de santé Railway.app
├── start-dev.ps1                     # Script de démarrage rapide du serveur de développement et liaison ADB USB
└── test-all.ps1                      # Script d'exécution globale des 363 tests et de l'analyse statique
```

---

## 3. Démarrage Rapide en Développement

### Prérequis
- **Python 3.11+** (recommandé : Python 3.12)
- **Flutter SDK 3.27+**
- **Android Studio** (SDK Android API 29+) ou **Xcode** (pour iOS)

### A. Lancer le serveur Backend (Django)

Option automatique sous Windows PowerShell (applique les migrations, initialise les profils, configure `adb reverse tcp:8000 tcp:8000` et démarre le serveur) :
```powershell
.\start-dev.ps1
```

Ou manuellement :
```powershell
cd shieldnet_backend
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
cp .env.example .env

python manage.py migrate
python manage.py ensure_admin
python manage.py ensure_manager
python manage.py runserver 0.0.0.0:8000
```

Points d'accès locaux :
- **API REST** : `http://127.0.0.1:8000/api/v1/`
- **Documentation OpenAPI / Swagger** : `http://127.0.0.1:8000/api/v1/docs/`
- **Centre d'Aide & FAQ Public** : `http://127.0.0.1:8000/help/`
- **Sondes de santé** : `/health/live/` (Liveness) et `/api/v1/healthz/` (Readiness DB/Cache)
- **Portail SOC** : `http://127.0.0.1:8000/<DJANGO_ADMIN_URL>/` (les routes standards `/admin/` renvoient un statut 404 et activent le piège honeypot).

### B. Lancer l'application Mobile (Flutter)

```powershell
cd ShieldNet
cp .env.example .env
flutter pub get
flutter gen-l10n
flutter run
```

---

## 4. Principaux Points d'Accès de l'API REST (`/api/v1/`)

| Méthode | Endpoint | Description |
|---|---|---|
| `POST` | `/api/v1/auth/register/` | Inscription utilisateur (courriel, mot de passe Argon2id, juridiction) |
| `POST` | `/api/v1/auth/login/` | Connexion et émission de jetons JWT (Access + Refresh) |
| `POST` | `/api/v1/auth/google/` & `/apple/` | Authentification OAuth2 Google et Sign in with Apple |
| `POST` | `/api/v1/auth/email/send-otp/` | Envoi d'un code OTP à 6 chiffres par courriel (anti-brute force) |
| `POST` | `/api/v1/auth/email/verify-otp/` | Vérification du code OTP et réinitialisation du mot de passe |
| `GET` | `/api/v1/blacklist/?since=...` | Synchronisation différentielle (Delta Sync) de la liste noire |
| `GET` | `/api/v1/sync/bloom-filter/` | Téléchargement du filtre de Bloom compact (borné de 1 Ko à 64 Ko, cache 120s) |
| `POST` | `/api/v1/reports/` | Signalement communautaire d'un numéro indésirable (empreinte HMAC) |
| `POST` | `/api/v1/reports/safe/` | Contestation citoyenne d'un faux positif |
| `GET` | `/api/v1/check/<hash>/` | Vérification unitaire d'une empreinte HMAC-SHA256 |
| `GET` | `/api/v1/threats/regional/` | Alertes d'arnaques filtrées par province ou état (`?province=QC`) |
| `GET/POST` | `/api/v1/admin/*` | Statistiques SOC, arbitrage IA, modération, rôles RBAC et journaux d'audit |

---

## 5. Validation, Sécurité & Tests Automatisés (363 Tests)

Le projet maintient **363 tests automatisés à 100 % de réussite** ainsi qu'une analyse statique stricte sans aucun avertissement :

- **187 tests Backend (`python manage.py test`)** : API REST, authentification JWT/OAuth/OTP, consensus citoyen, arbitrage IA, immunité institutionnelle, détection de spoofing, WAF embarqué, pièges honeypot, limitation de débit (throttling), idempotence, conformité Loi 25 et Sentry Zero-PII.
- **176 tests Mobile (`flutter test`)** : Filtrage d'appels, validation E.164/NANP, détection de *Neighbor Spoofing*, hachage HMAC-SHA256, biométrie matérielle, expiration de session, erreurs conviviales sans jargon et matrice **Zero-Overflow sur 72 scénarios d'écran et d'accessibilité (1.0x, 1.22x Mode Aînés, 1.40x)**.

Exécuter toute la suite de validation en une seule commande :
```powershell
.\test-all.ps1
```

Vérifier l'absence de vulnérabilités sur les dépendances Python :
```powershell
pip-audit -r shieldnet_backend/requirements.txt
```
