# ShieldNet — Filtrage d'appels indésirables et respect de la vie privée

ShieldNet est un projet de synthèse en génie logiciel dédié à la protection des citoyens contre les appels indésirables, les tentatives de fraude téléphonique et le démarchage automatisé (*robocalls*), principalement sur le plan de numérotation nord-américain (+1, Québec, Canada et États-Unis).

Conçu selon le principe de **protection de la vie privée dès la conception** (*Privacy by Design*), ShieldNet garantit qu'aucune donnée personnelle en clair n'est transmise ou stockée sur le serveur. Les décisions de blocage sont prises localement sur le terminal en moins de 2 millisecondes, en stricte conformité avec la **Loi 25 du Québec**, la **LPRPDE** canadienne et la **TCPA** américaine.

---

## 1. Principes Fondamentaux et Innovations Techniques

1. **Aucune collecte de carnet d'adresses** : Les contacts personnels restent confinés dans la mémoire locale du téléphone. Aucun contact n'est extrait, transmis ou indexé sur un serveur distant.
2. **Pseudonymisation cryptographique (HMAC-SHA256)** : Les numéros signalés ne transitent pas en clair dans les échanges applicatifs standards. Ils sont convertis localement en identifiants pseudonymisés (HMAC-SHA256) avant transmission. Conformément au modèle de menace, cette protection constitue une **pseudonymisation robuste** contre l'écoute passive et l'indexation non autorisée (et non une anonymisation garantie absolue, tout secret embarqué sur terminal mobile restant extractible en cas d'accès physique ou d'analyse dynamique). La feuille de route prévoit l'évaluation d'un protocole d'intersection privée d'ensembles (*Private Set Intersection — PSI*) ou OPRF.
3. **Interception locale instantanée (< 2 ms) & Filtrage par niveaux** : Sur Android, le filtrage s'appuie sur le service système `CallScreeningService` et une base SQLite locale en mode WAL (*Write-Ahead Logging*). Une politique d'évaluation par niveaux (Risque Faible, Risque Intermédiaire, Risque Élevé) prévient les faux positifs en interdisant le blocage automatique sur une seule heuristique isolée.
4. **Démarrage instantané (0 ms de latence perçue)** : Pré-chargement asynchrone parallélisé au démarrage (< 15 ms), élimination des écrans de chargement clignotants et accès direct à l'interface dès l'ouverture.
5. **Radar des arnaques territorialisé (Québec & Régions)** : Surveillance ciblée des vagues d'usurpation d'indicatifs. Pour un utilisateur au Québec, seules les alertes de ses indicatifs (514, 438, 450, 418, 819...) et de ses municipalités sont affichées, à l'exclusion stricte des juridictions extérieures.
6. **Espace « Mes numéros bloqués » strictement personnel** : L'onglet des numéros bloqués affiche exclusivement les numéros ajoutés personnellement par l'utilisateur, sans mélange avec la liste globale du serveur.
7. **Contrôle d'accès basé sur les rôles (RBAC)** : Cloisonnement strict entre les profils **Citoyen** (interface épurée, historique privé, paramètres essentiels), **Gestionnaire** (modération régionale, arbitrage IA, détection de faux positifs) et **Administrateur** (métriques SOC, purges globales, audit inaltérable).
8. **Sécurité de session et déverrouillage biométrique** : Verrouillage automatique de session après 5 minutes d'inactivité ou de mise en arrière-plan, déverrouillage biométrique prioritaire (Face ID / Empreinte digitale) et récupération de mot de passe par code OTP à 6 chiffres par courriel.
9. **Supervision Sentry & Confidentialité Totale (Zero-PII)** : Intégration de Sentry sur le mobile et le backend en mode *fail-secure* avec assainissement préventif systématique (masquage des numéros de téléphone, suppression des jetons d'autorisation, purge des données nominatives selon la Loi 25).
10. **Standard Ergonomique Zero-Overflow & Mode Aînés** : Interface adaptative testée sur 72 scénarios d'affichage (smartphones compacts à grands écrans) avec support complet du Mode Aînés (grossissement 1.22x) et de l'accessibilité avancée (1.40x) sans aucun débordement textuel. Typographie web standardisée (`line-height: 1.35 !important;`) éliminant tout rognage de caractères sur les boutons.
11. **URL d'administration SOC dynamiquement obscurcie** : Protection contre la reconnaissance automatisée par paramétrage d'une route secrète (`DJANGO_ADMIN_URL`), renvoyant un statut 404 et des pièges honeypots sur les chemins conventionnels (`/admin/`, `/wp-login.php`).
12. **Immunité absolue des services d'urgence** : Les numéros d'urgence (911, 811, 988, etc.) ainsi que les contacts favoris de l'utilisateur sont protégés et ne peuvent en aucun cas être filtrés.
13. **Filtre de Bloom Compact & Protection Anti-DoS (CWE-400 / CWE-369)** : Téléchargement optimisé d'une empreinte probabiliste en mémoire vive avec bornage strict de taille (8 192 à 524 288 bits) et mise en cache serveur (TTL 120s) pour immuniser le backend contre les saturations mémoire.
14. **Infrastructure Fail-Secure & Sondes Dissociées** : Démarrage conteneurisé bloquant en cas d'erreur de schéma en production, et séparation stricte de la sonde de vivacité (`/health/live/`) et de la sonde d'état applicatif (`/api/v1/healthz/`).

---

## 2. Structure du Projet

Le projet est divisé en deux composantes logicielles complémentaires avec une infrastructure de tests, de sécurité et de déploiement continu :

```text
ShieldNet/
├── ShieldNet/                # Application mobile client (Flutter & Kotlin natif)
│   ├── android/              # Service natif d'interception (CallScreeningService) & Gradle 8.13+
│   ├── lib/                  # Code source Flutter (Clean Architecture, Riverpod)
│   │   ├── core/             # Base de données WAL, réseau Dio, sécurité HMAC, services Sentry/Biométrie
│   │   └── features/         # Filtrage d'appels, paramètres RBAC, inspecteur SMS, onboarding
│   ├── l10n/                 # Fichiers de localisation bilingues (français / anglais)
│   └── test/                 # 201 tests automatisés (services, widgets, responsive 72 scénarios, Sentry)
│
├── shieldnet_backend/        # Serveur d'API REST et console de modération SOC (Django)
│   ├── shield_api/           # API REST, modèles, consensus citoyen, routage multi-bases, OTP, Sentry
│   │   └── tests/            # 175 tests automatisés (API, consensus, RBAC, OAuth, clustering, pentest)
│   ├── shieldnet_backend/    # Configuration générale, sécurité durcie et routage Django
│   ├── templates/            # Gabarits HTML durcis de la console d'administration SOC
│   ├── Dockerfile            # Image de production multi-stage durcie
│   └── docker-entrypoint.sh  # Script de démarrage Fail-Secure
│
├── docs/                     # Documentation technique et d'ingénierie
│   ├── ARCHITECTURE_ET_CONCEPTION.md           # Architecture Clean, SOLID, UML et flux séquentiels
│   ├── DEPLOIEMENT_ET_CI_CD.md                 # Guides Docker, Gunicorn/Nginx, GitHub Actions et Jenkins
│   ├── HA_DATABASE_CLUSTERING.md               # Haute disponibilité, réplication streaming et PgBouncer
│   ├── OPERATIONS_PRODUCTION_ET_MAINTENANCE.md # Guide des opérations SOC, PRA, alertes et checklists
│   └── SECURITY_AND_THREAT_MODEL.md            # Modèle de menace STRIDE, entropie NANP et Loi 25 QC
│
├── .github/workflows/ci.yml  # Pipeline GitHub Actions CI/CD (378 tests automatisés, linter, pip-audit)
├── Jenkinsfile               # Pipeline Jenkins CI/CD alternatif pour environnement sur site
├── docker-compose.jenkins.yml# Déploiement local du serveur Jenkins LTS conteneurisé
├── start-dev.ps1             # Script de démarrage automatisé de l'environnement de développement
└── test-all.ps1              # Script PowerShell d'exécution des 378 tests automatisés
```

---

## 3. Guide de Démarrage Rapide

### Prérequis
- **Python 3.10 ou supérieur** (recommandé : Python 3.12)
- **Flutter SDK 3.27 ou supérieur** (testé sur Flutter 3.47+)
- **Android Studio** avec un émulateur configuré (API 29+) ou un terminal Android en mode débogage USB
- **Docker** (optionnel, pour l'exécution de Jenkins ou de la pile conteneurisée)

---

### Étape 1 : Lancement du serveur backend (Django)

Dans un premier terminal :

```powershell
cd shieldnet_backend

# Créer et activer l'environnement virtuel
python -m venv venv
.\venv\Scripts\Activate.ps1

# Installer les dépendances
pip install -r requirements.txt

# Appliquer les migrations de base de données
python manage.py migrate

# Initialiser les comptes administrateur et gestionnaire par défaut
# (Les identifiants sécurisés sont configurés dans votre fichier .env)
python manage.py ensure_admin
python manage.py ensure_manager

# Démarrer le serveur de développement
python manage.py runserver 0.0.0.0:8000
```

Une fois le serveur en ligne :
- **Console d'administration SOC** : accessible via l'URL secrète configurée dans `DJANGO_ADMIN_URL` (ex. `http://127.0.0.1:8000/admin-portal-soc-3981a4/`). L'accès aux URL conventionnelles `/admin/` renvoie un statut 404 et déclenche un enregistrement honeypot.
- **Documentation Swagger / OpenAPI** : [http://127.0.0.1:8000/api/v1/docs/](http://127.0.0.1:8000/api/v1/docs/)
- **Sonde de vivacité (Liveness)** : [http://127.0.0.1:8000/health/live/](http://127.0.0.1:8000/health/live/)
- **Sonde d'état complet (Readiness)** : [http://127.0.0.1:8000/api/v1/healthz/](http://127.0.0.1:8000/api/v1/healthz/)

---

### Étape 2 : Lancement de l'application mobile (Flutter)

Dans un second terminal :

```powershell
cd ShieldNet

# Télécharger les paquets Flutter et générer les traductions bilingues
flutter pub get
flutter gen-l10n

# Lancer l'application sur l'émulateur ou l'appareil cible
flutter run
```

*Note : sur l'émulateur officiel Android, la machine hôte est automatiquement routée vers `10.0.2.2:8000` via le client intelligent [`ApiClient`](file:///C:/Projet/ShieldNet/ShieldNet/lib/core/network/api_client.dart).*

---

## 4. Tests Automatisés et Qualité du Code

Le projet intègre une suite de **378 tests automatisés validés à 100%** garantissant la non-régression, la résilience aux pannes et la conformité stricte de l'interface :

- **177 tests côté backend (Django)** : couvrent l'API REST, l'authentification JWT avec rotation, les codes OTP avec protection anti-bombardement (CWE-307), la vérification cryptographique Google et Apple OAuth, la mitigation des attaques temporelles (CWE-208), le pare-feu applicatif embarqué (Embedded WAF, détection User-Agents suspects, pièges honeypot et mise en quarantaine IP), le masquage Loi 25, le moteur d'arbitrage par consensus et IA avec API bidirectionnelle, le filtre de Bloom avec protection DoS (CWE-400 / CWE-369) et alias d'URL, le filtrage territorialisé, le clustering de bases de données (routeur primaire/réplique), l'intégration fail-secure de Sentry et les tests de pénétration d'URL d'administration.
- **201 tests côté mobile (Flutter)** : valident le filtrage d'appels natif, l'IA heuristique prédictive (*Neighbor Spoofing*, *Burst Dialing*), le hachage HMAC-SHA256, la gestion de session (timeout 5 min avec verrouillage biométrique), la résilience Sentry, le cloisonnement RBAC et la **matrice complète Zero-Overflow sur 72 scénarios** (résolutions 360x640, 375x667, 390x844 combinées aux facteurs d'échelle de texte 1.0x, 1.22x Mode Aînés, et 1.40x Accessibilité).

Pour exécuter l'ensemble des 378 tests et l'analyse statique Flutter en une seule commande :
```powershell
.\test-all.ps1
```

Pour exécuter l'audit automatisé de vulnérabilités sur les dépendances Python (Supply Chain) :
```powershell
pip-audit -r shieldnet_backend/requirements.txt
```

---

## 5. Pipelines d'Intégration Continue (CI/CD)

La qualité et l'intégrité du code sont automatisées à chaque validation via deux solutions prêtes à l'emploi :

### A. Pipeline Cloud GitHub Actions ([`.github/workflows/ci.yml`](file:///C:/Projet/ShieldNet/.github/workflows/ci.yml))
Exécuté automatiquement à chaque `push` ou `pull request` sur la branche principale :
- Configuration des environnements Python 3.12 et Flutter stable.
- Audit de vulnérabilités bloquant sur la supply chain (`pip-audit` — **0 CVE tolérée**).
- Vérification stricte des migrations Django (`makemigrations --check --dry-run`).
- Analyse statique du code Flutter (`flutter analyze` — **0 problème toléré**).
- Exécution de l'intégralité des **378 tests automatisés** (177 backend + 201 mobile).

### B. Pipeline Local / On-Premise Jenkins ([`Jenkinsfile`](file:///C:/Projet/ShieldNet/Jenkinsfile))
Pour les infrastructures sur site ou démonstrations locales :
1. **Environnement & Outils** : Détection des exécutables et versions (`python`, `flutter`, `git`).
2. **Backend — Validation & Tests (Django)** : Installation des dépendances, vérification stricte des migrations et exécution des 177 tests backend.
3. **Mobile — Analyse Statique (Flutter Linter)** : Analyse rigoureuse du code Dart avec `flutter analyze` (**0 avertissement**).
4. **Mobile — Tests Unitaires & Widgets (Flutter)** : Exécution de l'ensemble des 201 tests mobiles.
5. **Mobile — Compilation de l'APK Android** : Génération automatisée du binaire APK avec `flutter build apk --debug`.
6. **Archivage des Artefacts** : Conservation et mise à disposition directe du binaire APK compilé (`app-debug.apk`) dans Jenkins.

---

## 6. Références Documentaires

Pour approfondir les détails d'implémentation, de sécurité et d'exploitation :
- [Architecture logicielle et conception](file:///C:/Projet/ShieldNet/docs/ARCHITECTURE_ET_CONCEPTION.md)
- [Guide de déploiement et intégration continue](file:///C:/Projet/ShieldNet/docs/DEPLOIEMENT_ET_CI_CD.md)
- [Architecture Haute Disponibilité et clustering de données](file:///C:/Projet/ShieldNet/docs/HA_DATABASE_CLUSTERING.md)
- [Guide des opérations, maintenance et plan de continuité (PRA)](file:///C:/Projet/ShieldNet/docs/OPERATIONS_PRODUCTION_ET_MAINTENANCE.md)
- [Sécurité, modèle de menace STRIDE et conformité Loi 25](file:///C:/Projet/ShieldNet/docs/SECURITY_AND_THREAT_MODEL.md)
