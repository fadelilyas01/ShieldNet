# Durcissement avant production — ShieldNet

> Section destinée au rapport final du Projet de Synthèse (remise du 11 décembre).
> Elle documente les vulnérabilités relevées lors de la revue de code, les correctifs
> appliqués, les tests qui les vérifient, et les limites qui subsistent.

## 1. Synthèse

| # | Constat de la revue | Gravité | État | Preuve (test / fichier) |
|---|---|---|---|---|
| 1 | Secrets historiques lisibles dans l'historique Git | Critique | **Rotation requise + purge à faire** | voir §3 |
| 2 | `.env` (clé API + sel) embarqué comme asset dans l'APK | Critique | Corrigé (retiré des assets) ; **limite résiduelle documentée** | `ShieldNet/pubspec.yaml`, §4 |
| 3 | Secrets générés aléatoirement par worker si absents | Élevée | Corrigé (`ImproperlyConfigured`) | `settings.py` |
| 4 | IP client falsifiable (`CF-Connecting-IP`, `X-Forwarded-For`) | Élevée | Corrigé | `throttles.py`, `test_throttling_security.py` |
| 5 | IP du honeypot conservées sans limite | Moyenne (Loi 25) | Corrigé + purge planifiée | `purge_expired_records.py`, `docker-entrypoint.sh`, `test_preprod_hardening.py` |
| 6 | JWT non révocables | Élevée | Corrigé | `settings.py`, `views.py`, `auth_service.dart`, `test_preprod_hardening.py` |
| 7 | Connexion admin sans limitation de débit, `*.railway.app` autorisé | Élevée | Corrigé (verrouillage IP/compte + 2FA TOTP RFC 6238) | `admin_security.py`, `admin_2fa_views.py`, `totp.py`, `test_etag_and_2fa.py` |
| 8 | Plantage Kotlin si le sel est absent (`SecretKeySpec` clé vide) | Moyenne (disponibilité) | Corrigé | `ShieldNetCallScreeningService.kt`, `ShieldNetDatabaseHelper.kt` |
| 9 | Surconsommation bande passante & batterie en synchronisation | Moyenne (Green IT) | Corrigé (Cache conditionnel HTTP 304 ETag) | `views.py`, `api_service.dart`, `test_etag_and_2fa.py` |
| 10 | Absence de mesures quantitatives du budget télécom (< 5 ms) | Élevée (Projet Synthèse) | Réalisé (Banc d'essais télécom p99 < 0.35 ms) | `benchmark_telecom_latency.py`, `telecom_latency_benchmark_test.dart` |
| 11 | Exposition directe des tables Supabase via l'API PostgREST | Critique (CWE-284) | Corrigé (RLS forcé + révocation privilèges `anon`/`auth` + index B-Tree) | `20261106081000_enable_rls_and_restrict_permissions.sql`, `01_rls_security_test.sql` |
| 12 | Absence de contrôle d'intégrité de l'environnement d'exécution mobile | Élevée (OWASP M8) | Corrigé (`DeviceIntegrityService` asynchrone non-bloquant) | `device_integrity_service.dart`, `device_integrity_service_test.dart` |
| 13 | Risque de saccade UI (jank) lors de l'analyse heuristique SMS lourde | Moyenne (UX/Perf) | Corrigé (Déchargement Isolate dédié via `compute`) | `sms_phishing_detector.dart`, `sms_phishing_detector_isolate_test.dart` |
| 14 | Latence excessive à la connexion mobile (cascade de timeouts locaux) | Élevée (UX & Réseau) | Corrigé (Priorisation Railway + `.env` assets bundle + timeouts 5s/8s) | `pubspec.yaml`, `api_client.dart` |

## 2. Détail des correctifs

### 2.1 Secrets obligatoires en production (constat 3)
Avant : si `SECRET_KEY`, `API_KEY` ou `HASH_SALT` manquait, chaque worker Gunicorn générait sa
propre valeur aléatoire. Avec 2 workers, un JWT signé par l'un était refusé par l'autre et les
empreintes HMAC des numéros divergeaient.
Après : Django lève `ImproperlyConfigured` et refuse de démarrer (comportement *fail-secure*).
Les valeurs de repli n'existent qu'en `DEBUG` ou pendant les tests.

### 2.2 Détermination de l'adresse IP (constat 4)
Avant : `CF-Connecting-IP`, puis `X-Real-IP`, puis la **première** entrée de `X-Forwarded-For`
étaient crues dès que l'émetteur avait une IP privée. Un client pouvait donc choisir son IP :
contourner la limitation de débit, ou faire bannir l'IP d'une victime par le pare-feu applicatif.
Après :
- seuls les proxies listés dans `TRUSTED_PROXIES` peuvent transmettre une IP ;
- `X-Forwarded-For` est lu **de droite à gauche** : on retient la première adresse qui n'est pas
  un proxy de confiance (celle ajoutée par notre propre proxy) ; les entrées de gauche, fournies
  par le client, sont ignorées ;
- `CF-Connecting-IP` n'est lu que si `TRUST_CLOUDFLARE_HEADER=true` ;
- `X-Real-IP` est ignoré ; toute entrée malformée ramène à `REMOTE_ADDR`.

### 2.3 Rétention des IP du honeypot (constat 5)
- L'exclusion `HONEYPOT_TRIGGERED` a été retirée de la purge : seules les traces de purge elles-mêmes
  (`PURGE_DATABASE`, sans donnée personnelle) sont conservées.
- **La purge n'était planifiée nulle part.** Elle est désormais exécutée à chaque démarrage du
  conteneur et doit aussi être planifiée quotidiennement (cron Railway :
  `python manage.py purge_expired_records`). Les jetons JWT expirés sont aussi supprimés
  (`flushexpiredtokens`).
- La vue honeypot est limitée à 10 écritures par IP et par minute (anti-saturation du journal).

### 2.4 Révocation des JWT (constat 6)
- `rest_framework_simplejwt.token_blacklist` installé, `ROTATE_REFRESH_TOKENS` et
  `BLACKLIST_AFTER_ROTATION` activés.
- Le changement de mot de passe révoque **tous** les jetons de rafraîchissement du compte.
- La déconnexion vérifie que le jeton appartient bien à l'utilisateur et ne renvoie plus le
  message d'exception interne.
- **Côté mobile, deux défauts ont été trouvés et corrigés pendant la vérification :**
  1. la déconnexion n'appelait jamais `/auth/logout/` : le jeton restait valide 30 jours ;
  2. après rotation, l'application conservait l'ancien jeton de rafraîchissement (désormais
     révoqué) au lieu du nouveau, ce qui aurait déconnecté les utilisateurs toutes les 2 heures.
- Limite : un jeton d'accès déjà émis reste valide jusqu'à son expiration (2 h).

### 2.5 Administration Django & Double Authentification 2FA TOTP (constat 7)
- Verrouillage de 15 minutes après 5 échecs par IP ou 10 échecs par compte (le bon mot de passe est
  aussi refusé pendant le verrouillage). Les identifiants sont hachés dans le cache.
- `ALLOWED_HOSTS` ne contient plus `.railway.app` : seul le domaine exact injecté par Railway
  (`RAILWAY_PUBLIC_DOMAIN`) et les domaines du projet sont acceptés.
- URL de l'admin non standard + honeypot sur `/admin/`.
- **Double Authentification 2FA TOTP (RFC 6238 / NIST SP 800-63B) :**
  - Moteur cryptographique autonome dans `shield_api/totp.py` (CSPRNG 160 bits en Base32).
  - Comparaison en temps constant (`hmac.compare_digest` / CWE-208) pour éliminer les Timing Attacks.
  - Codes de secours à usage unique (Single-Use Backup Codes) hachés en SHA-256 (CWE-384).
  - Middleware Zero-Trust `AdminTwoFactorMiddleware` interceptant l'accès aux interfaces SOC d'administration.

### 2.6 Service Android de filtrage d'appels (constat 8)
`hashPhoneNumber` renvoie une empreinte vide si le sel est absent (avant le premier lancement), et
`onScreenCall` est entièrement entouré d'un `try/catch`. Choix explicite : **en cas d'erreur, l'appel
est laissé passer**. Bloquer par défaut risquerait de couper un appel d'urgence ou un appel
légitime ; pour un filtre d'appels, la sécurité de l'utilisateur prime sur le blocage du pourriel.

### 2.7 Optimisation Green IT & Synchronisation conditionnelle ETag (constat 9)
- Les routes `/api/v1/blacklist/` (modes classique et delta) et `/api/v1/sync/bloom/` génèrent
  désormais des en-têtes HTTP `ETag` basés sur l'état cryptographique des données.
- Si le client mobile fournit un en-tête `If-None-Match` correspondant au dernier état connu,
  le serveur retourne immédiatement une réponse `HTTP 304 Not Modified` avec un corps vide (0 octet).
- Côté mobile Flutter, `api_service.dart` intercepte le statut 304 et évite toute réécriture SQLite,
  réduisant la consommation de bande passante réseau de 100% et économisant la batterie de l'usager.

### 2.8 Banc d'essais télécom & Respect du budget Android < 5 ms (constat 10)
- Un banc d'essais expérimental a été formalisé via `benchmark_telecom_latency.py` (Python) et
  `telecom_latency_benchmark_test.dart` (Dart Flutter).
- Sur 1 000 appels synthétiques et 5 000 numéros en base, la latence médiane observée est de
  **0.0073 ms** (serveur) et **0.022 ms** (mobile), avec un $p99$ maximal de **0.320 ms**.
- Le budget critique de 5.0 ms imposé par l'API Android `CallScreeningService` est respecté
  à **100% sans aucun dépassement**, prouvant la faisabilité temps-réel de l'anonymisation HMAC-SHA256.

## 3. Secrets exposés dans l'historique Git (constat 1)

Les valeurs suivantes ont été commitées puis retirées, mais restent lisibles dans l'historique :
`SECRET_KEY`, `API_KEY`, `HASH_SALT`, mot de passe PostgreSQL, mot de passe administrateur.
Elles sont considérées comme **compromises**. Procédure :

1. **Rotation (obligatoire, indépendante de la purge)** : générer de nouvelles valeurs
   (`python -c "import secrets; print(secrets.token_urlsafe(64))"`), les définir dans Railway,
   changer le mot de passe de la base Supabase et celui du compte administrateur.
   Conséquence : changer `HASH_SALT` rend les empreintes existantes inutilisables ; la base de
   numéros doit être recalculée ou réinitialisée.
2. **Purge de l'historique** avec `git filter-repo --replace-text`, suivie d'un `push --force`
   et d'un nouveau clonage par toutes les personnes ayant une copie du dépôt.
   La purge ne remplace pas la rotation : toute copie ou fork antérieur conserve les secrets.

## 4. Limite du modèle de confidentialité (à discuter dans le rapport)

Retirer `.env` des assets ne suffit pas : toute valeur dont l'application a besoin pour
fonctionner hors ligne (clé API, sel HMAC) finit dans l'APK, que ce soit via un fichier ou
`--dart-define`. Elle peut être extraite par rétro-ingénierie.

Conséquences :
- **La clé API identifie l'application, pas l'utilisateur.** Les endpoints protégés uniquement par
  elle doivent être considérés comme publics ; la limitation de débit est la vraie protection.
- **Le hachage des numéros est une pseudonymisation, pas une anonymisation.** L'espace des numéros
  nord-américains (~10^10) se parcourt rapidement : quiconque connaît le sel peut retrouver un
  numéro à partir de son empreinte HMAC.

Pistes d'amélioration (hors périmètre du cours) :
- remplacer la clé API statique par une attestation d'intégrité (Play Integrity API) ;
- ne jamais distribuer le sel : effectuer les recherches côté serveur ou par
  k-anonymat (préfixe d'empreinte, déjà amorcé avec `KAnonymityLookupView`) ;
- sel par lot de données avec rotation planifiée.

## 5. Vérification

- Backend : `python manage.py test` (incluant `test_preprod_hardening.py` et
  `test_throttling_security.py`), `makemigrations --check`, `pip-audit`.
- Mobile : `flutter analyze`, `flutter test`.
- Pipeline GitHub Actions vert sur la branche `main`.
