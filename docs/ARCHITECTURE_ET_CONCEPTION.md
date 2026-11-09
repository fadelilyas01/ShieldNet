# Architecture logicielle et conception — ShieldNet

Ce document détaille l'architecture globale, la modélisation des composants et les flux de données du projet **ShieldNet**. Il présente les choix d'ingénierie retenus pour concilier réactivité en temps réel sur mobile, fonctionnement hors-ligne (*offline-first*), robustesse aux attaques par déni de service et protection rigoureuse de la vie privée.

---

## 1. Principes d'architecture et séparation des responsabilités

Le système ShieldNet est articulé autour de trois environnements complémentaires :

1. **L'application mobile (Flutter / Dart)** : Fournit l'interface utilisateur réactive, la gestion d'état avec Riverpod et les appels réseau avec Dio en gérant le cache et les erreurs hors-ligne.
2. **Le module natif Android (Kotlin)** : Implémente le `CallScreeningService` du système d'exploitation pour intercepter les appels entrants en temps réel, avec une contrainte de réponse rapide (< 100 ms).
3. **Le backend (Django / Python)** : Propose une API REST, la gestion des comptes et permissions (RBAC), le moteur de réputation collaborative, l'arbitrage IA et un journal d'audit inaltérable pour les actions administratives.

Afin de faciliter la maintenance et d'éviter un couplage fort avec les bibliothèques externes, le code Flutter suit les principes de la **Clean Architecture** :

```mermaid
flowchart TD
    subgraph Presentation_Layer ["Couche Présentation (lib/features/*/presentation)"]
        UI_Pages["Pages (Dashboard, Settings, SmsInspector, AdminConsole)"]
        UI_Widgets["Composants graphiques réutilisables"]
        Controllers["Contrôleurs d'état (Riverpod Notifiers)"]
    end

    subgraph Domain_Layer ["Couche Domaine (lib/features/*/domain) - Dart pur"]
        UseCases["Cas d'utilisation (AnalyzeSmsUseCase, CheckNumberUseCase)"]
        Entities["Entités métier (AdminStats, AuditLogEntry, PhishingResult)"]
        RepoInterfaces["Interfaces de dépôts (AdminRepository, BlacklistRepository)"]
    end

    subgraph Data_Layer ["Couche Données (lib/features/*/data)"]
        RepoImpl["Implémentations (AdminRepositoryImpl, BlacklistRepositoryImpl)"]
        DataSources["Sources de données (ApiService, DatabaseHelper)"]
        DTOs["Modèles de transfert de données (BlacklistedNumber)"]
    end

    subgraph Core_Layer ["Socle transverse (lib/core)"]
        Crypto["Cryptographie (HMAC-SHA256, normalisation E.164)"]
        Network["Client HTTP (Dio, gestion des erreurs et intercepteurs)"]
        Database["Base de données locale SQLite (DatabaseHelper en mode WAL)"]
        Services["Services d'arrière-plan et synchronisation"]
    end

    subgraph Native_Android ["Module natif Android (android/app/src/main/kotlin)"]
        CallScreening["ShieldNetCallScreeningService (Interception système)"]
        NativeDB["ShieldNetDatabaseHelper (Lecture directe SQLite)"]
    end

    subgraph Backend_Django ["Serveur Backend (Django REST Framework)"]
        DjangoAPI["API REST (/api/v1/sync/delta, /check, /reports)"]
        DjangoDB["Base de données PostgreSQL / SQLite"]
    end

    UI_Widgets --> UI_Pages
    UI_Pages --> Controllers
    Controllers --> UseCases
    UseCases --> RepoInterfaces
    UseCases --> Entities
    RepoImpl -.-> RepoInterfaces
    RepoImpl --> DataSources
    DataSources --> Database
    DataSources --> Network
    CallScreening --> NativeDB
    Database -.->|"Partage SQLite"| NativeDB
    Network -.->|"Requêtes HTTPS (HMAC)"| DjangoAPI
    DjangoAPI --> DjangoDB
```

### Avantages de ce découpage
- **Indépendance des règles métier** : Le calcul du score de risque, l'analyse heuristique des SMS et les logiques de décision ne dépendent d'aucun framework graphique.
- **Facilité des tests** : Les interfaces permettent d'injecter facilement des mocks lors des tests automatisés (201 tests côté Flutter et 175 tests côté Django, soit 376 tests validés au total avec 100% de réussite).

---

## 2. Diagramme de composants du système

L'application a été conçue selon une approche *offline-first*. Même en l'absence de réseau mobile ou Wi-Fi, le filtrage téléphonique reste 100 % opérationnel grâce à la base de données locale synchronisée et au filtre de Bloom en mémoire vive.

```mermaid
flowchart TD
    subgraph Mobile ["Téléphone Android (Utilisateur)"]
        Telecom["Système Téléphonie Android (Telecom)"]
        
        subgraph Native_Kotlin ["Module Natif Kotlin"]
            ScreenService["ShieldNetCallScreeningService"]
            NativeDB["Accès SQLite Natif"]
        end
        
        LocalDB[("Base locale (shieldnet.db en WAL)")]
        
        subgraph App_Flutter ["Application Mobile Flutter"]
            UI["Interface Utilisateur"]
            StateMgr["Gestion d'état Riverpod"]
            CryptoEngine["Module HMAC-SHA256"]
            OfflineQueue["Service de synchronisation"]
        end
    end

    subgraph Backend ["Serveur Backend ShieldNet"]
        subgraph Django ["API Django REST"]
            AuthAPI["Authentification et Permissions RBAC"]
            DeltaAPI["Synchronisation différentielle"]
            BloomAPI["Filtre de Bloom Compact (Cache 120s)"]
            ConsensusAPI["Gestion du consensus communautaire"]
            AuditAPI["Journal d'audit administratif"]
            RepEngine["Moteur de réputation et arbitrage IA"]
        end
        CentralDB[("Base de données centrale")]
    end

    Telecom -->|"Appel entrant détecté"| ScreenService
    ScreenService -->|"Vérification empreinte rapide (moins de 2 ms)"| NativeDB
    NativeDB -->|"Lecture indexée B-Tree"| LocalDB
    LocalDB -->|"Mise à jour SQLite"| StateMgr
    
    UI -->|"Action utilisateur"| StateMgr
    StateMgr -->|"Hachage normalisé"| CryptoEngine
    OfflineQueue -->|"GET /sync/delta"| DeltaAPI
    OfflineQueue -->|"GET /sync/bloom-filter/"| BloomAPI
    DeltaAPI -->|"Lecture deltas"| CentralDB
    BloomAPI -->|"Lecture empreintes"| CentralDB
    ConsensusAPI -->|"Seuil de signalements"| CentralDB
    AuditAPI -->|"Traçabilité inaltérable"| CentralDB
    RepEngine -->|"Calcul du score"| CentralDB
```

---

## 3. Diagramme de classes UML (Client mobile)

Voici l'organisation des classes et interfaces principales du client Flutter :

```mermaid
classDiagram
    %% Couche Domaine
    class AdminRepository {
        <<interface>>
        +getStats() Future~AdminStats~
        +getAuditLogs(int page, int limit) Future~List~
        +purgeInactiveEntries(int days) Future~int~
        +runConsensusAudit() Future~Map~
        +getAiProposals() Future~List~
        +applyAiProposal(String proposalId, bool approved) Future~bool~
    }

    class AdminStats {
        +int totalBlacklisted
        +int verifiedSpam
        +int activeCommunityReports
        +int totalProtectedUsers
        +DateTime lastSyncTimestamp
        +fromMap(Map map) AdminStats
    }

    class AuditLogEntry {
        +String id
        +String action
        +String performedBy
        +DateTime timestamp
        +String details
        +String ipAddress
        +fromMap(Map map) AuditLogEntry
    }

    class AnalyzeSmsUseCase {
        -SmsPhishingDetector detector
        +call(String text) PhishingResult
        +extractUrls(String text) List~String~
    }

    class PhishingResult {
        +bool isSuspicious
        +double riskScore
        +List~String~ detectedKeywords
        +List~String~ suspiciousUrls
        +String recommendation
    }

    %% Couche Données
    class AdminRepositoryImpl {
        -ApiService apiService
        +getStats() Future~AdminStats~
        +getAuditLogs(int page, int limit) Future~List~
        +purgeInactiveEntries(int days) Future~int~
        +runConsensusAudit() Future~Map~
        +getAiProposals() Future~List~
        +applyAiProposal(String proposalId, bool approved) Future~bool~
    }

    %% Socle Technique
    class ApiService {
        -Dio dio
        -DatabaseHelper dbHelper
        +syncBlacklistWithBackend(bool delta) Future~int~
        +downloadBloomFilter() Future~Uint8List~
        +reportSpamNumber(String hash, String reason) Future~bool~
        +submitSafeReport(String hash, String category, String notes) Future~bool~
        +checkNumbersBatch(List hashes) Future~Map~
        +checkNumberReputation(String hash) Future~Map~
    }

    class DatabaseHelper {
        <<singleton>>
        -Database database
        +instance DatabaseHelper
        +insertBlacklistBatch(List items) Future~int~
        +isNumberBlocked(String hash) Future~bool~
        +isEmergencyNumber(String number) Future~bool~
        +getAllEmergencyContacts() Future~List~
    }

    class CryptoUtils {
        <<utility>>
        +normalizePhoneNumber(String raw) String
        +computeHmacSha256(String phone, String salt) String
        +maskPhoneNumber(String phone) String
    }

    %% Composants Android Natifs
    class ShieldNetCallScreeningService {
        +onScreenCall(CallDetails details) void
        -evaluateIncomingCall(String number) CallResponse
    }

    class ShieldNetDatabaseHelper {
        +isNumberBlocked(String hash) Boolean
        +isEmergencyNumber(String rawNumber) Boolean
    }

    %% Relations
    AdminRepository <|.. AdminRepositoryImpl : implements
    AdminRepositoryImpl --> ApiService : uses
    AdminRepository --> AdminStats : returns
    AdminRepository --> AuditLogEntry : returns
    AnalyzeSmsUseCase --> PhishingResult : returns
    ApiService --> DatabaseHelper : syncs
    ApiService --> CryptoUtils : hashes
    ShieldNetCallScreeningService --> ShieldNetDatabaseHelper : queries
    ShieldNetDatabaseHelper ..> DatabaseHelper : shares_db
```

---

## 4. Application pratique des principes SOLID

La structure du code s'appuie sur les principes de conception orientée objet :

| Principe | Application concrète dans ShieldNet |
|---|---|
| **Responsabilité unique (SRP)** | Chaque classe a une tâche bien délimitée. Par exemple, `CryptoUtils` s'occupe exclusivement de la normalisation et du hachage, tandis que `AnalyzeSmsUseCase` gère l'évaluation de texte sans se soucier de l'affichage. |
| **Ouvert / Fermé (OCP)** | Les règles d'évaluation peuvent être étendues (ajout de nouveaux critères, filtres par indicatif, etc.) sans altérer la logique centrale de stockage ou de présentation. |
| **Substitution de Liskov (LSP)** | Les implémentations de dépôts (`AdminRepositoryImpl`) respectent strictement les contrats d'interface, ce qui permet de les remplacer par des simulacres (*mocks*) dans les tests sans surprise. |
| **Ségrégation des interfaces (ISP)** | Les interfaces sont divisées par fonctionnalités (administration, vérification de numéros, analyse SMS) pour éviter que les composants ne dépendent de méthodes superflues. |
| **Inversion des dépendances (DIP)** | Les contrôleurs d'affichage dépendent d'abstractions de cas d'utilisation injectées par Riverpod, plutôt que d'instancier directement des classes de bas niveau (comme les clients HTTP). |

---

## 5. Flux fonctionnels clés

### 5.1. Interception d'un appel entrant en temps réel (< 2 ms)
Lorsqu'un appel arrive, le système Android transmet le numéro au service d'interception. La priorité absolue est donnée à la non-interférence avec les numéros d'urgence :

```mermaid
sequenceDiagram
    autonumber
    actor Appelant as Appelant
    participant AndroidOS as "Téléphonie Android"
    participant NativeService as "ShieldNetCallScreeningService (Kotlin)"
    participant NativeDB as "Base SQLite locale (shieldnet.db)"
    actor Utilisateur as Destinataire

    Appelant->>AndroidOS: Appel entrant (+1 514-555-0199)
    AndroidOS->>NativeService: onScreenCall(callDetails)
    
    %% Contrôle de priorité absolue : urgences
    Note over NativeService,NativeDB: Vérification immédiate d'immunité (911, 811, 988, favoris)
    NativeService->>NativeDB: isEmergencyNumber(rawNumber)
    alt Numéro d'urgence ou contact prioritaire
        NativeDB-->>NativeService: Oui
        NativeService->>AndroidOS: respondToCall(ALLOW)
        AndroidOS->>Utilisateur: Sonnerie normale prioritaire
    else Numéro ordinaire
        NativeDB-->>NativeService: Non
        
        %% Hachage et consultation de la liste
        Note over NativeService: Normalisation E.164 + HMAC-SHA256 (moins de 0.2 ms)
        NativeService->>NativeDB: isNumberBlocked(phoneHash)
        
        alt Numéro présent dans la liste de blocage
            NativeDB-->>NativeService: Oui (numéro indésirable)
            NativeService->>AndroidOS: respondToCall(DISALLOW, rejet silencieux)
            Note over AndroidOS: Appel bloqué sans sonnerie (moins de 2 ms)
            NativeService->>NativeDB: logBlockedCallEvent(phoneHash, date)
        else Numéro absent de la liste
            NativeDB-->>NativeService: Non
            
            alt Mode Contacts uniquement activé et numéro inconnu
                NativeService->>AndroidOS: respondToCall(SILENCE, renvoi messagerie)
            else Mode normal
                NativeService->>AndroidOS: respondToCall(ALLOW)
                AndroidOS->>Utilisateur: Sonnerie normale
            end
        end
    end
```

---

### 5.2. Synchronisation incrémentale (Delta Sync)
Pour économiser la bande passante mobile et la batterie, le client ne télécharge pas l'ensemble de la base à chaque fois. Il demande uniquement les changements intervenus depuis sa dernière version connue :

```mermaid
sequenceDiagram
    autonumber
    participant Scheduler as "Tâche d'arrière-plan (WorkManager)"
    participant SyncService as "BackgroundSyncService"
    participant ApiService as "Client HTTP Dio"
    participant DjangoAPI as "API Backend (/api/v1/sync/delta)"
    participant LocalDB as "Base SQLite locale"

    Scheduler->>SyncService: Déclenchement planifié
    SyncService->>LocalDB: Récupération version locale (sync_version)
    LocalDB-->>SyncService: version = 142
    
    SyncService->>ApiService: syncDelta(since_version = 142)
    ApiService->>DjangoAPI: GET /api/v1/sync/delta?since_version=142
    DjangoAPI-->>ApiService: 200 OK (new_version: 145, active: [h1, h2], removed: [h3])
    
    Note over ApiService,LocalDB: Transaction SQLite locale
    ApiService->>LocalDB: Début de transaction
    ApiService->>LocalDB: Ajout ou mise à jour des numéros (h1, h2)
    ApiService->>LocalDB: Suppression des numéros réhabilités (h3)
    ApiService->>LocalDB: Enregistrement nouvelle version = 145
    ApiService->>LocalDB: Validation de transaction (commit)
    
    ApiService-->>SyncService: Synchronisation réussie (+2 ajoutés, -1 retiré)
    SyncService-->>Scheduler: Fin de la tâche
```

---

### 5.3. Analyse de SMS dans l'inspecteur
L'utilisateur peut coller un message douteux pour obtenir une évaluation immédiate. Le texte reste analysé localement sur le terminal, préservant la confidentialité des correspondances privées :

```mermaid
sequenceDiagram
    autonumber
    actor Utilisateur as Utilisateur
    participant UI as "Page SmsInspector"
    participant UseCase as "AnalyzeSmsUseCase"
    participant Detector as "SmsPhishingDetector (Heuristique)"
    participant ApiService as "Client HTTP"
    participant Backend as "API Django"

    Utilisateur->>UI: Coller le SMS et lancer l'analyse
    UI->>UseCase: call(smsText)
    
    UseCase->>Detector: analyzeText(smsText)
    Note over Detector: Recherche de motifs (urgence, faux colis, usurpation)
    Detector-->>UseCase: Résultat local (score de risque, URL détectée)
    
    opt Si une URL est présente dans le texte et le réseau disponible
        UseCase->>ApiService: checkUrlReputation(url)
        ApiService->>Backend: POST /api/v1/check-url/
        Backend-->>ApiService: Confirmation menace (is_malicious: true, category: PHISHING)
        ApiService-->>UseCase: Confirmation de menace
    end
    
    UseCase-->>UI: Synthèse finale (niveau de risque, indicateurs et conseils)
    UI->>Utilisateur: Affichage du rapport clair
```

---

### 5.4. Signalement participatif et modération par consensus
Le modèle collaboratif permet aux utilisateurs de signaler les numéros indésirables, tout en prévenant les abus grâce à un seuil de consensus :

```mermaid
sequenceDiagram
    autonumber
    actor Utilisateur as Utilisateur
    participant App as "Application ShieldNet"
    participant Crypto as "Module HMAC-SHA256"
    participant Backend as "API Django (/api/v1/reports/)"
    participant Consensus as "Moteur de consensus"
    participant Admin as "Interface de modération"

    Utilisateur->>App: Signalement de spam ou contestation légitime
    App->>Crypto: Calcul de l'empreinte normalisée avec sel
    Crypto-->>App: Hash HMAC-SHA256 (aucun numéro transmis en clair)
    
    alt Cas d'un signalement de spam
        App->>Backend: POST /api/v1/reports/ (phone_hash: h, category: FRAUD)
        Backend-->>App: Signalement enregistré
        
        Consensus->>Consensus: Vérification du seuil (utilisateurs distincts)
        alt Seuil atteint (au moins 3 signalements indépendants)
            Consensus->>Backend: Ajout en liste de blocage et traçabilité dans l'AuditLog
        else Seuil non atteint
            Consensus->>Backend: Conservation en surveillance
        end
    else Cas d'une contestation (numéro légitime signalé par erreur)
        App->>Backend: POST /api/v1/reports/safe/ (phone_hash: h, category: HEALTH)
        Consensus->>Consensus: Évaluation du ratio contestations / signalements
        Consensus->>Backend: Réhabilitation du numéro (retrait du blocage)
        Consensus->>Backend: Journalisation de l'action dans l'AuditLog
        Backend-->>App: Contestation prise en compte
    end
    
    Admin->>Backend: Suivi et ajustements manuels éventuels par les administrateurs
```

---

### 5.5. Radar régional des arnaques et filtrage territorialisé (Québec)
Pour offrir une protection immédiate et pertinente sans encombrer l'utilisateur avec des alertes hors de son périmètre géographique, ShieldNet adapte dynamiquement le flux d'alertes à la province de l'utilisateur :

```mermaid
sequenceDiagram
    autonumber
    actor Utilisateur as Utilisateur au Québec
    participant App as "Application Mobile (Dashboard / Radar)"
    participant Provider as "regionalThreatsProvider"
    participant Backend as "API Django (/api/v1/threats/regional/?province=QC)"
    participant ThreatService as "RegionalThreatIntelligenceService"

    Utilisateur->>App: Ouverture de l'accueil
    App->>Provider: Lecture de la région (province = 'QC')
    Provider->>Backend: GET /api/v1/threats/regional/?province=QC
    Backend->>ThreatService: get_regional_threat_report(province='QC')
    
    Note over ThreatService: Filtrage strict : indicatifs 514, 438, 263, 450, 579, 354, 418, 581, 367, 819, 873, 468
    Note over ThreatService: Exclusion totale des autres provinces (ON 416...) et États US (NY 212...)
    ThreatService-->>Backend: Rapport filtré (Montréal, Laval, Québec, Gatineau...)
    Backend-->>Provider: Réponse 200 OK (liste épurée des villes québécoises)
    Provider-->>App: Affichage du « Radar des arnaques au Québec »
    App->>Utilisateur: Bandeau « Alerte Québec • (514) » et liste détaillée locale
```

---

### 5.6. Architecture de démarrage instantané et fluidité (0 ms de délai perçu)
Pour éliminer les temps de chargement et l'impression d'application figée au lancement, le pipeline d'initialisation de ShieldNet sépare les tâches critiques des opérations secondaires :

```mermaid
flowchart TD
    subgraph Boot_Phase ["Phase 1 : Démarrage parallèle ultra-rapide (< 15 ms)"]
        BootInit["WidgetsFlutterBinding.ensureInitialized()"]
        ParallelTasks["Future.wait([\n  dotenv.load(),\n  SharedPreferences.getInstance(),\n  AuthService.getCurrentUser()\n])"]
        BootInit --> ParallelTasks
    end

    subgraph First_Frame ["Phase 2 : Rendu immédiat (Frame 1 - 0 ms de délai)"]
        MountUI["Montage immédiat de MainTabNavigationScreen\n(Pas d'écran intermédiaire ni spinner de chargement)"]
        ParallelTasks --> MountUI
    end

    subgraph Deferred_IO ["Phase 3 : Tâches de fond différées (> 700 ms - 2.5 s)"]
        DeferredDB["Ouverture et migration SQLite locale"]
        DeferredSync["Vérification presse-papier & Métriques appels récents"]
        DeferredServices["Initialisation WorkManager & Tâches d'arrière-plan"]
        MountUI -.->|"Après premier affichage"| DeferredDB
        MountUI -.->|"Après premier affichage"| DeferredSync
        MountUI -.->|"Après 2.5 secondes"| DeferredServices
    end
```

Grâce à ce découpage, l'utilisateur a la main immédiatement, les gestes tactiles répondent sans aucune latence et les opérations lourdes d'I/O s'exécutent en arrière-plan en toute transparence.

---

### 5.7. Architecture de supervision et télémétrie Sentry (Fail-Secure & Zero-PII)
La surveillance de la disponibilité et la capture des anomalies en production reposent sur une architecture respectant strictement la Loi 25 du Québec :

```mermaid
flowchart TD
    subgraph Mobile_App ["Application Mobile (Flutter)"]
        FlutterErrors["FlutterError.onError"]
        PlatformErrors["PlatformDispatcher.onError"]
        RenderErrors["ErrorWidget.builder"]
        AppLogger["AppLogger.error()"]
        
        subgraph SentryScrubber ["Moteur d'assainissement préventif (SentryService)"]
            MaskPhone["Masquage des numéros (+1 514 *** **99)"]
            RedactTokens["Redaction Bearer & JWT [REDACTED]"]
            StripPII["sendDefaultPii = false (Zéro IP / Hardware ID)"]
        end
        
        SentryFlutter["SentryFlutter.captureException / captureMessage"]
    end

    subgraph Sentry_Cloud ["Serveur Sentry Sécurisé"]
        AlertSOC["Tableau de bord des incidents et alertes SOC"]
    end

    FlutterErrors --> MaskPhone
    PlatformErrors --> RedactTokens
    RenderErrors --> StripPII
    AppLogger --> MaskPhone
    MaskPhone --> SentryFlutter
    RedactTokens --> SentryFlutter
    StripPII --> SentryFlutter
    SentryFlutter -.->|"Envoi HTTPS sécurisé (Fail-Secure)"| AlertSOC
```

- **Fail-Secure** : En cas d'absence de configuration DSN ou d'échec réseau, l'application démarre et continue d'assurer le filtrage local sans interruption.
- **Assainissement des miettes (Breadcrumbs)** : Les URL réseau et données de requêtes sont filtrées pour éliminer toute information nominative.

---

### 5.8. Modèle de cloisonnement des rôles (RBAC) Mobile et Backend
L'accès aux fonctionnalités et aux écrans de configuration est régi par une matrice de permissions à trois niveaux :

| Rôle | Niveau d'accès | Vues et actions autorisées sur mobile | Droits API Backend |
|:---|:---:|:---|:---|
| **Citoyen** | Utilisateur standard | Dashboard personnel, historique d'appels local, gestion de ses propres numéros bloqués, bascule Mode Aînés, préférences Loi 25. | Consultation blacklist, envoi signalements, contestation légitime, gestion de son compte. |
| **Gestionnaire** | Superviseur régional | Toutes les vues Citoyen + métriques régionales, outils de vérification rapide de numéros, accès aux alertes de consensus et arbitrage IA. | Accès modération (`/admin/reports/`, `/admin/moderate/`), arbitrage IA (`/admin/ai-proposals/`). |
| **Administrateur** | Administrateur SOC | Toutes les vues Gestionnaire + console d'administration SOC, bouton de synchronisation delta forcée, audit de sécurité système. | Pleins pouvoirs : audit logs (`/admin/audit-logs/`), statistiques globales, purges système. |

Sur mobile, le composant `SettingsPage` affiche un badge distinctif et adapte dynamiquement les sections visibles selon le rôle décodé du jeton JWT.

---

### 5.9. Architecture Zero-Overflow & Ergonomie Adaptative
Pour éliminer les débordements visuels (*overflow*) sur les écrans de petite taille ou lors de l'activation des options d'accessibilité :
- **Mise à l'échelle dynamique vectorielle** : Les boutons d'action utilisent `ShieldButton` avec réduction proportionnelle automatique (`FittedBox(fit: BoxFit.scaleDown)`).
- **Adaptation typographique** : Prise en charge sans faille des facteurs d'échelle `1.0x` (standard), `1.22x` (Mode Aînés pour personnes âgées) et `1.40x` (Grande accessibilité).
- **Matrice responsive de 72 scénarios** : Validée par tests automatisés sur les résolutions 360x640, 375x667 et 390x844.

---

### 5.10. Protection de l'URL d'Administration SOC (Obscurcissement & Honeypot)
Pour prévenir la reconnaissance automatisée par les robots et scanners de vulnérabilités :
- L'URL de la console d'administration est configurable via la variable d'environnement `DJANGO_ADMIN_URL` (ex. `admin-portal-soc-3981a4/`).
- Toute tentative d'accès sur les chemins conventionnels (`/admin/`, `/admin/login/`, `/wp-login.php`, `/admin/shell/`) renvoie un code HTTP 404 strict et journalise un événement d'alerte sécurité (honeypot) pour le SOC.

---

### 5.11. Architecture du Filtre de Bloom & Protection Anti-DoS (CWE-400 / CWE-369)
Pour permettre un contrôle instantané en mémoire vive sans requête réseau et sans risque de saturation des ressources serveur :
- **Confinement de taille mathématique** : La vue `BloomFilterDownloadView` borne formellement la taille du filtre (`size_bits`) entre 8 192 (1 Ko) et 524 288 (64 Ko), empêchant tout attaquant de demander des gigaoctets de mémoire pour crasher Gunicorn par OOM.
- **Mise en cache serveur active** : Le filtre calculé est conservé en mémoire sous `bloom_filter_payload_{size}` avec un TTL de 120 secondes, immunisant le serveur contre les attaques de type Cache Stampede.
- **Résolution O(1) sur le terminal** : Le client mobile charge les bits en mémoire vive, offrant une réponse en moins de 0.1 ms avec 0 faux négatifs garantis.

---

### 5.12. Moteur d'Arbitrage IA & Synchronisation Bidirectionnelle Mobile / SOC
Le moteur d'intelligence artificielle évalue en permanence les signalements, clusters d'usurpation (*snowshoeing*) et motifs de spam pour soumettre des propositions d'arbitrage :
- **Génération des propositions** : L'IA formule des recommandations de blocage ou de blanchiment basées sur la récurrence, les plages NANP et l'historique des signalements.
- **Arbitrage humain en boucle (Human-in-the-Loop)** : Les propositions peuvent être validées ou rejetées indifféremment depuis la console web d'administration SOC ou directement depuis la console mobile par les utilisateurs ayant le rôle Gestionnaire ou Administrateur.
- **Synchronisation d'état bidirectionnelle** : Toute décision prise sur un canal met à jour instantanément la base centrale, invalide le cache des numéros concernés et empêche toute réapparition de proposition déjà arbitrée.

---

### 5.13. Architecture Fail-Secure & Découplage des Sondes SRE (Liveness / Readiness)
L'infrastructure conteneurisée applique le principe de défense en profondeur :
- **Démarrage conteneurisé Fail-Secure** : Dans `docker-entrypoint.sh`, toute erreur lors des migrations de base de données en production interrompt immédiatement le conteneur (`exit 1`), éliminant l'exécution de Gunicorn sur un schéma désynchronisé.
- **Dissociation Liveness vs Readiness** :
  - **Liveness Probe (`/health/live/`)** : Sonde légère vérifiant la vie du processus Python sans interroger la base de données.
  - **Readiness Probe (`/health/ready/` et `/api/v1/healthz/`)** : Sonde complète vérifiant la connectivité à PostgreSQL et au cache Redis avant d'acheminer le trafic utilisateur.
- Ce découplage empêche les redémarrages intempestifs en cascade lors de pics de charge sur la base de données.

---

### 5.14. Standard Typographique & Éradication des Débordements Web
La console d'administration SOC a fait l'objet d'une refonte ergonomique éradiquant tout débordement de lettres et de boutons :
- **Standardisation de la hauteur de ligne** : Application universelle de `line-height: 1.35 !important;` pour les boutons et l'ensemble de leurs éléments enfants (`button *`, `.btn *`, `.ops-btn *`).
- **Confinement dimensionnel** : `box-sizing: border-box !important;` forcé sur tous les éléments cliquables pour garantir que les bordures et espacements ne repoussent pas les caractères en dehors des limites.
- **Retour à la ligne adaptatif** : Application systématique de `flex-wrap: wrap !important;` sur les groupes d'actions, garantissant une lisibilité parfaite des libellés longs sur tous les formats d'écrans.
