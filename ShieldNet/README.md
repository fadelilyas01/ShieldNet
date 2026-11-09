# ShieldNet — Application Multiplateforme & Client Android Natif (Flutter & Kotlin)

Application cliente sécurisée de la plateforme **ShieldNet**, conçue pour filtrer les appels indésirables et détecter les fraudes téléphoniques sur Android (avec service natif Kotlin `CallScreeningService`), tout en supportant les environnements multiplateformes (Web, iOS, Windows, macOS, Linux).

L'application applique rigoureusement les principes de **Privacy by Design** (conformité Loi 25 du Québec, LPRPDE/PIPEDA et TCPA). Les décisions de filtrage sont prises localement sur le terminal en moins de 2 millisecondes. Aucun contact n'est jamais aspiré ni transmis vers des serveurs distants, et aucun numéro en clair n'est stocké en base.

---

## 1. Fonctionnement du Filtrage d'Appels Natif

L'interception s'appuie sur le service système Android `CallScreeningService` implémenté en Kotlin, connecté à une base SQLite locale opérant en mode Write-Ahead Logging (WAL) :

```text
[ Appel Entrant ]
       │
       ▼
[ Gestionnaire d'appels Android (Telecom) ]
       │
       ▼
[ ShieldNetCallScreeningService (Kotlin) ]
       │
       ├── 1. Vérification prioritaire d'immunité (911, 811, 988, contacts favoris)
       ├── 2. Normalisation du numéro au format international E.164 (+1)
       ├── 3. Calcul de l'empreinte cryptographique HMAC-SHA256 (< 0.2 ms)
       ├── 4. Consultation du filtre de Bloom probabiliste en mémoire vive (< 0.1 ms)
       ├── 5. Consultation indexée B-Tree de la base SQLite locale (< 1.5 ms)
       │
       ▼
[ Décision en moins de 2 ms ]
       ├── Numéro indésirable ──> Rejet silencieux immédiat (CallResponse.disallowCall)
       └── Numéro légitime    ──> Sonnerie normale
```

### Pourquoi une décision locale ?
Le sous-système de téléphonie d'Android impose une réponse quasi-instantanée (moins de quelques dizaines de millisecondes). Une requête réseau à chaque appel entrant provoquerait des retards inacceptables et exposerait la vie privée de l'utilisateur. En conservant la liste des empreintes de blocage localement dans SQLite WAL et en mémoire via le filtre de Bloom, ShieldNet garantit une décision en **moins de 2 millisecondes**, sans aucune dépendance envers la connectivité réseau.

---

## 2. Sécurité de Session, Authentification & Contrôle d'Accès (RBAC)

### Verrouillage Automatique de Session (5 minutes)
- **Détection d'arrière-plan** : Piloté par `WidgetsBindingObserver` et le service [`SessionTimeoutService`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/services/session_timeout_service.dart), l'application enregistre précisément chaque transition vers les états `paused` et `inactive`.
- **Seuil d'inactivité** : Toute absence prolongée au-delà de 5 minutes (300 secondes) verrouille automatiquement l'interface pour protéger les données confidentielles.
- **Persistance sécurisée** : L'horodatage est mémorisé de façon fiable pour survivre aux cycles de vie de l'OS.

### Déverrouillage Biométrique Unifié
- **Biométrie native (Touch ID / Face ID / Empreinte)** : L'écran [`SessionLockScreen`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/widgets/session_lock_screen.dart) pilote l'authentification avec un verrou strict empêchant les invites multiples simultanées.
- **Repli sur mot de passe** : En cas d'échec biométrique ou de refus, l'utilisateur bascule sur une saisie de mot de passe sécurisée.

### Récupération de Mot de Passe par Code OTP
- **Feuille interactive [`ForgotPasswordSheet`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/widgets/forgot_password_sheet.dart)** :
  1. Envoi d'un code OTP à 6 chiffres par courriel sécurisé avec limitation anti-brute force.
  2. Vérification cryptographique et saisie du nouveau mot de passe.
  3. Reconnexion et déverrouillage transparents de la session.

### Authentification OAuth2 (Google & Apple)
- Prise en charge officielle de **Google Sign-In** et **Apple Sign-In** avec validation cryptographique des jetons côté backend.
- Stockage chiffré des jetons JWT (access & refresh) via `flutter_secure_storage`.

### Cloisonnement RBAC (Citoyen, Gestionnaire, Administrateur)
L'application adapte dynamiquement l'interface selon le rôle de l'utilisateur :
- **Citoyen / Utilisateur** : Interface épurée focalisée sur la protection personnelle, l'historique privé, les paramètres de notifications et la transparence Loi 25.
- **Gestionnaire** : Accès aux métriques de modération, consultation et arbitrage des propositions d'IA synchronisées de façon bidirectionnelle avec le backend, gestion des listes de confiance régionales.
- **Administrateur** : Vue SOC globale, console d'administration, synchronisation delta forcée, audit de sécurité et métriques système.

---

## 3. Télémétrie & Supervision Sentry (Zero-PII)

L'application intègre le service [`SentryService`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/services/sentry_service.dart) pour la capture et le diagnostic des anomalies en production :
- **Mode Fail-Secure** : Si aucun DSN n'est configuré ou si le service distant est inaccessible, l'application démarre et fonctionne normalement en mode local sans dégradation de service.
- **Assainissement préventif systématique (PII Scrubbing)** :
  - Masquage automatique des numéros de téléphone (`+1 514 *** **99`).
  - Remplacement des jetons d'authentification (`Bearer [REDACTED]`, tokens JWT).
  - Suppression stricte des adresses IP et identifiants matériels selon la Loi 25 du Québec (`sendDefaultPii = false`).
- **Capture centralisée** : Interception unifiée des exceptions Flutter (`FlutterError.onError`), asynchrones (`PlatformDispatcher.onError`), et des erreurs de rendu (`ErrorWidget.builder`).

---

## 4. Standard Ergonomique Zero-Overflow & Mode Aînés

Pour garantir une expérience irréprochable sur l'ensemble du parc mobile :
- **Matrice de tests responsive sur 72 scénarios** : Validation systématique sur smartphones compacts (360x640), formats intermédiaires (375x667) et grands écrans modernes (390x844).
- **Adaptation typographique dynamique** : Prise en charge des facteurs d'échelle textuelle standard (1.0x), Mode Aînés (1.22x) et Grande Accessibilité (1.40x) sans aucun débordement de pixels (*zero overflow*).
- **Composants d'interface adaptatifs** :
  - [`ShieldButton`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/widgets/shield_button.dart) : Bouton d'action sécurisé avec réduction d'échelle vectorielle automatique (`FittedBox`).
  - [`ShieldCard`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/widgets/shield_card.dart) : Surface matérielle avec dégradés subtils, éliminant les collisions de bordures.
  - Onglets adaptatifs et barres d'actions avec retour automatique à la ligne (`Wrap`) et contraintes de hauteur explicites.

---

## 5. Structure du Code Source

Le code est structuré selon les règles de la **Clean Architecture**, avec injection de dépendances et gestion d'état par **Riverpod** :

```text
ShieldNet/
├── android/
│   ├── app/build.gradle.kts                   # Configuration Android & Gradle 8.13+
│   └── app/src/main/kotlin/.../
│       ├── ShieldNetCallScreeningService.kt   # Service natif d'interception d'appels (< 2 ms)
│       ├── ShieldNetDatabaseHelper.kt         # Gestionnaire SQLite natif partagé
│       ├── ShieldNetAppWidgetProvider.kt      # Widget d'écran d'accueil Android
│       └── MainActivity.kt                    # Pont Flutter <-> Android
│
├── lib/
│   ├── core/
│   │   ├── database/                          # SQLite local, requêtes WAL & migrations
│   │   ├── network/                           # Client HTTP Dio, fallbacks d'URL & certificate pinning
│   │   ├── providers/                         # Notifiers Riverpod (auth, thème, langue, région)
│   │   ├── security/                          # Hachage HMAC-SHA256 & utilitaires cryptographiques
│   │   ├── services/                          # Biométrie, session timeout, Sentry & sync arrière-plan
│   │   ├── theme/                             # Thèmes sombre et clair conformes Material 3
│   │   └── widgets/                           # ShieldButton, ShieldCard, SessionLockScreen, AuthGate
│   │
│   ├── features/
│   │   ├── call_filtering/                    # Dashboard, radar québécois, historique et numéros bloqués
│   │   ├── onboarding/                        # Écrans d'accueil et configuration initiale
│   │   ├── settings/                          # Paramètres RBAC, Sécurité, Préférences, console admin
│   │   └── sms_inspector/                     # Analyseur heuristique de SMS frauduleux
│   │
│   ├── l10n/                                  # Traductions bilingues ARB (français et anglais)
│   └── main.dart                              # Point d'entrée avec initialisation Sentry et Riverpod
│
└── test/                                      # 201 tests automatisés (100% validés)
    ├── services/                              # Tests auth, API, synchronisation delta et Sentry
    ├── unit/                                  # Tests radar Québec, IA heuristique, cryptographie HMAC
    └── widgets/                               # Tests d'interface et matrice responsive 72 scénarios
```

---

## 6. Commandes Utiles pour le Développement

```powershell
# Télécharger les dépendances du projet
flutter pub get

# Générer les classes de localisation bilingue
flutter gen-l10n

# Exécuter l'analyse statique du code (0 avertissement toléré)
flutter analyze

# Exécuter l'intégralité des 201 tests automatisés
flutter test

# Exécuter spécifiquement la matrice de tests Zero-Overflow
flutter test test/widgets/responsive_overflow_test.dart

# Lancer l'application sur émulateur ou appareil connecté
flutter run
```
