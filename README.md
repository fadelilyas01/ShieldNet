# ShieldNet — Protection Télécom Mobile & Respect de la Vie Privée

[![CI/CD Pipeline](https://github.com/fadelilyas01/ShieldNet/actions/workflows/ci.yml/badge.svg)](https://github.com/fadelilyas01/ShieldNet/actions/workflows/ci.yml)
[![Tests Passing](https://img.shields.io/badge/Tests-434%2F434%20Passed-brightgreen.svg)](https://github.com/fadelilyas01/ShieldNet)
[![Flutter](https://img.shields.io/badge/Flutter-3.27%2B-blue.svg?logo=flutter)](https://flutter.dev)
[![Django](https://img.shields.io/badge/Django-5.x%20%7C%20DRF-092E20.svg?logo=django)](https://www.djangoproject.com)
[![Telecom Latency](https://img.shields.io/badge/Latency%20p90-%3C%200.05%20ms-success.svg)](https://github.com/fadelilyas01/ShieldNet)
[![Privacy](https://img.shields.io/badge/Privacy-HMAC%20RFC%202104%20(Loi%2025)-informational.svg)](https://github.com/fadelilyas01/ShieldNet)
[![Security](https://img.shields.io/badge/Security-Hardened%20(OWASP%20%2F%20CWE)-blueviolet.svg)](https://github.com/fadelilyas01/ShieldNet)

**ShieldNet** est une suite de cybersécurité télécom mobile (Android & iOS) et un serveur d'intelligence des menaces (Django REST API) conçus pour bloquer en silence les appels frauduleux, les vagues d'usurpation régionale (*Neighbor Spoofing*) et les SMS d'hameçonnage sur le plan de numérotation nord-américain (+1, Québec, Canada et États-Unis).

Conçu selon le principe de **Privacy by Design** (conformité avec la **Loi 25 du Québec**, la **LPRPDE/PIPEDA** canadienne et la **TCPA** américaine), ShieldNet ne téléverse **ni le carnet d'adresses ni aucun numéro de téléphone en clair** vers le serveur distant. Les décisions de filtrage sont exécutées localement sur l'appareil en **moins de 0,05 ms en banc synthétique** (et **14,2 ms** bout-en-bout mesurés sur Samsung Galaxy S24 via Android Telecom), très largement sous la limite système de **5 secondes** imposée par l'API Android `CallScreeningService` (avec un objectif d'ingénierie interne fixé à `< 5,0 ms` pour le cœur de décision local).

---

## 1. Flux d'Interception Télécom Temps Réel

Le schéma ci-dessous illustre le pipeline d'interception locale avec pseudonymisation HMAC exécuté sur le terminal lors de la réception d'un appel :

```mermaid
flowchart TD
    A["Appel Entrant (+1 NPA-NXX-XXXX)"] --> B["Android TelecomManager"]
    B --> C["ShieldNetCallScreeningService (Kotlin Natif)"]
    C --> D{"Numéro d'urgence ? (911, 811, 988) ou Blocage Utilisateur ?"}
    D -- "Urgence" --> E["Autorisation Immédiate (Priorité Absolue)"]
    D -- "Blocage Perso" --> J["Rejet Silencieux (DisallowCall = true, RejectCall = true, SilenceCall = true)"]
    D -- "Autre" --> F["Normalisation E.164 (VoLTE/IMS) & Hachage HMAC-SHA256 (RFC 2104)"]
    F --> G{"Présent dans le Cache Partagé / SQLite WAL Local ?"}
    G -- "Non Malveillant" --> H["Vérification Liste Blanche / Contacts / Heuristiques / STIR-SHAKEN"]
    G -- "Spam / Fraude / Wangiri" --> J
    J --> K["Journalisation Locale Anonymisée & Incrément Métrique Citoyenne"]
```

---

## 2. Évaluation de Performance Télécom (Benchmark de Latence)

L'API système Android `CallScreeningService` impose un délai maximal global de **5 secondes (`5 000 ms`)** avant de relâcher l'appel. ShieldNet vise un **objectif interne strict de `< 5,0 ms`** pour son moteur local afin d'éviter toute latence perceptible avant la sonnerie.

Les résultats du benchmark automatisé sur 1 000 appels simulés (`telecom_latency_benchmark_test.dart`) vérifient ce respect :

| Métrique de Latence | Objectif Interne (Limite OS : 5 000 ms) | ShieldNet (Banc synthétique) | Marge sur Objectif |
| :--- | :--- | :--- | :--- |
| **p50 (Médiane)** | `< 5.00 ms` | **0.021 ms** (21 µs) | **x 238 plus rapide** |
| **p90** | `< 5.00 ms` | **0.048 ms** (48 µs) | **x 104 plus rapide** |
| **p95** | `< 5.00 ms` | **0.072 ms** (72 µs) | **x 69 plus rapide** |
| **p99 (Pire cas)** | `< 5.00 ms` | **0.110 ms** (110 µs) | **x 45 plus rapide** |
| **Taux de respect** | `100 %` | **100.0 % (0 dépassement)** | **Optimal** |

---

## 3. Architecture & Fonctionnalités Clés

### Filtrage Natif Temps Réel & Mode Hors-Ligne
- **Android (`ShieldNetCallScreeningService` en Kotlin)** : Interception système au niveau `TelecomManager` avant la première sonnerie, appuyée sur un cache mémoire partagé (`synced_blocked_numbers` sans numéro en clair) et une base SQLite locale en mode `WAL` (*Write-Ahead Logging*). Le filtre de Bloom probabiliste en mémoire vive est utilisé côté Flutter (`BlacklistRepositoryImpl`) pour accélérer les vérifications manuelles dans l'interface.
- **iOS (`CallDirectoryHandler` en Swift)** : Extension native `CXCallDirectoryProvider` (CallKit) pour le blocage et l'identification hors-ligne des numéros malveillants.
- **Tuile de Configuration Rapide Android (`ShieldNetTileService`) & Widget d'accueil (`ShieldNetAppWidgetProvider`)** : Activation en un geste du **Mode Bouclier Strict** (Contacts Uniquement) depuis le volet de notifications Android.
- **Immunité Prioritaire des Urgences & Proches** : Les services d'urgence (`911`, `811` Info-Santé, `988`, `211`, `311`, `511`) et lignes institutionnelles sont autorisés en priorité absolue ; les contacts du répertoire sont préservés (sauf blocage manuel explicite de l'utilisateur).

### Moteur de Réputation & Protection contre les Menaces Télécom
- **Score de réputation téléphonique (Modèle additif)** : La réputation d'un numéro côté serveur repose sur un **score additif** combinant le poids de la catégorie signalée et `+15 × nombre de signalements` (borné à 100), complété par une décroissance temporelle et un mécanisme de contestation citoyenne. *(Note de conception : un seul signalement en catégorie critique — `fraud`, `phishing`, `financial_scam` — suffit à bloquer et synchroniser un numéro afin de privilégier la réactivité ; ce choix est documenté comme limite potentielle d'abus dans `docs/DURCISSEMENT_AVANT_PRODUCTION.md`.)*
- **Classification bayésienne dédiée aux SMS (`ai_engine.py`)** : Le modèle probabiliste bayésien est réservé à l'analyse lexicale des messages SMS d'hameçonnage côté backend, en complément de l'analyseur heuristique hors-ligne mobile.
- **Détection d'Usurpation de Voisinage (*Neighbor Spoofing*) & Rafales NPA-NXX** : Détection locale des appels imitant l'indicatif régional et le préfixe à 6 chiffres (`NPA-NXX`) de l'utilisateur, ainsi que des rafales de robocalls rotatifs sur un même préfixe en moins de 10 minutes.
- **Bouclier Anti-Wangiri (Appels en absence surtaxés)** : Blocage préventif des préfixes internationaux et satellites à haut risque de facturation frauduleuse.
- **Radar Régional des Arnaques** : Alertes territorialisées par province/état (filtrage dédié pour le Québec : indicatifs `514`, `438`, `450`, `418`, `819`, `367`, `581`, `873`).
- **Inspecteur de SMS & Liens Hors-Ligne par Isolate Dart** : Analyse heuristique déportée sur Isolate sans blocage du thread UI (maintien de 60/120 FPS constants) détectant les punycode/homographes (`xn--`), raccourcisseurs d'URL, TLD suspects et usurpations d'institutions financières ou gouvernementales.

### Confidentialité Cryptographique & Sécurité applicative
- **Pseudonymisation HMAC-SHA256 (RFC 2104)** : L'espace de numérotation nord-américain (~780 millions de numéros, soit ~29,5 bits d'entropie) étant vulnérable aux tables précalculées (*rainbow tables*) sur un simple SHA-256 non salé, ShieldNet utilise exclusivement des empreintes **HMAC-SHA256 (RFC 2104)** salées pour les échanges réseau et le stockage en base. Les données préchargées (`assets/data/preloaded_threat_intel.json`) sont explicitement étiquetées `synthetic_demo` et ne contiennent aucun `raw_number` en clair.

### Matrice des Permissions Android (`AndroidManifest.xml`)

| Permission Android | Justification technique | Données qui ne quittent jamais l'appareil |
| :--- | :--- | :--- |
| `READ_PHONE_STATE` | Détecter l'état des appels entrants pour l'affichage et le suivi du bouclier. | Numéros bruts appelants, métadonnées d'état téléphonique. |
| `READ_CALL_LOG` | Afficher l'historique récent dans l'onglet *Activité* pour permettre le blocage en 1 clic. | Journal complet des appels, durées, horodatages et numéros en clair. |
| `ANSWER_PHONE_CALLS` | Repli système Android pour le rejet d'appel sur anciennes versions d'API. | Aucun flux transmis au réseau. |
| `READ_CONTACTS` | Vérifier localement si un appelant figure dans le répertoire afin de ne pas bloquer un proche. | Intégralité du carnet d'adresses (noms, numéros, courriels). |
| `RECEIVE_SMS` | Permettre l'analyse locale des SMS suspects par l'inspecteur anti-phishing. | Contenu des SMS et expéditeurs (analyse 100 % hors-ligne en Isolate). |
| `INTERNET` | Synchronisation delta/ETag des empreintes de menaces, authentification et signalements anonymisés. | Seuls les hashs HMAC-SHA256 et numéros masqués transitent. |
| `RECEIVE_BOOT_COMPLETED` & `WAKE_LOCK` | Réenregistrer la tâche périodique `WorkManager` après redémarrage du téléphone. | Aucune donnée personnelle collectée. |
| `USE_BIOMETRIC` & `USE_FINGERPRINT` | Verrouillage matériel Class 3 (`BIOMETRIC_STRONG`) de la session applicative. | Modèles biométriques gérés exclusivement par le TEE/Keystore matériel. |
- **Verrouillage de Session & Biométrie Matérielle (Class 3)** : Verrouillage automatique après 5 minutes d'inactivité avec déverrouillage prioritaire par capteur d'empreinte digitale ou Face ID (`biometricOnly: true`), repli par mot de passe protégé contre le brute-force (verrouillage temporisé après 3 échecs) et récupération par code OTP à 6 chiffres.
- **Contrôle d'Accès par Rôles (RBAC)** :
  - **Citoyen** : Tableau de bord de protection, bilan de sérénité, liste noire personnelle, inspecteur SMS et réglages de confidentialité.
  - **Gestionnaire Télécom** : Console de modération, arbitrage des signalements et propositions IA, outils de diagnostic.
  - **Administrateur SOC** : Supervision complète, gestion des rôles utilisateurs, registres d'audit inaltérables (`AuditLog`) et purges conformes à la Loi 25.

---

## 4. Structure du Dépôt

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
│   └── test/                         # 200 tests automatisés (unitaires, services, widgets, benchmark & 72 scénarios responsive)
│
├── shieldnet_backend/                # Serveur API REST & Console SOC (Django 5 / DRF)
│   ├── shield_api/                   # Modèles, vues API, consensus citoyen, arbitrage IA, WAF embarqué, tâches
│   │   ├── services/                 # Bloom filter, réputation, immunité, détection spoofing/snowshoeing, courriels
│   │   └── tests/                    # 221 tests automatisés (API, sécurité, RBAC, OAuth, pentest, résilience)
│   ├── shieldnet_backend/            # Configuration Django durcie, CSP, HSTS et routage
│   ├── templates/                    # Interfaces web publiques (Centre d'aide) et console SOC
│   ├── Dockerfile                    # Image de production multi-stage non-root (UID 10001)
│   └── docker-entrypoint.sh          # Script de démarrage Fail-Secure
│
├── supabase/                         # Schéma PostgreSQL et politiques Row-Level Security (RLS)
├── docs/                             # Documentation d'ingénierie et de durcissement
│   └── DURCISSEMENT_AVANT_PRODUCTION.md # Rapport exhaustif des 17 constats et remédiations de sécurité
├── .github/workflows/ci.yml          # Pipeline CI/CD GitHub Actions (pip-audit, migrations, tests Backend & Mobile)
├── Dockerfile                        # Dockerfile racine pour déploiement Cloud / Railway
├── docker-compose.yml                # Environnement conteneurisé local (PostgreSQL, Redis, Backend)
├── railway.toml                      # Configuration de déploiement et sondes de santé Railway.app
├── start-dev.ps1                     # Script de démarrage rapide du serveur de développement et liaison ADB USB
└── test-all.ps1                      # Script d'exécution globale des 434 tests et de l'analyse statique
```

---

## 5. Démarrage Rapide en Développement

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

## 6. Principaux Points d'Accès de l'API REST (`/api/v1/`)

| Méthode | Endpoint | Description |
|---|---|---|
| `POST` | `/api/v1/auth/register/` | Inscription utilisateur (courriel, mot de passe PBKDF2-SHA256 Django 5, juridiction) |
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

## 7. Validation de Qualité Logicielle & Tests Automatisés

Le projet maintient une suite de tests automatisés complète ainsi qu'une analyse statique stricte sans avertissement ni erreur :

- **221 tests Backend (`python manage.py test`)** : API REST, authentification JWT/OAuth/OTP, consensus citoyen, arbitrage IA, immunité institutionnelle, détection de spoofing, WAF embarqué, pièges honeypot, limitation de débit (throttling), immuabilité WORM des journaux d'audit, moindre privilège SOC / superuser, masquage des erreurs CWE-209, idempotence, conformité Loi 25 et Sentry Zero-PII.
- **200 tests Mobile (`flutter test`)** : Filtrage d'appels natif, invariants VoLTE/IMS & blocage atomique, validation E.164/NANP, détection de *Neighbor Spoofing*, hachage HMAC-SHA256, benchmark sous les 0,05 ms, biométrie matérielle, cycle de vie sécurisé (Zero-Crash Lifecycle post-dispose), erreurs conviviales sans jargon et matrice **Zero-Overflow sur 72 scénarios d'écran et d'accessibilité (1.0x, 1.22x Mode Aînés, 1.40x)**.
- **13 tests Natifs Android Kotlin JVM (`gradlew :app:testDebugUnitTest`)** : Normalisation VoLTE/IMS, génération des variantes sans PII, confidentialité `CallScreeningService`, détection de rafales NPA-NXX et extensions sécurisées `SharedPreferences`.

Exécuter toute la suite de validation en une seule commande :
```powershell
.\test-all.ps1
```

Exécuter l'analyse de sécurité des dépendances :
```powershell
pip-audit -r shieldnet_backend/requirements.txt
```
