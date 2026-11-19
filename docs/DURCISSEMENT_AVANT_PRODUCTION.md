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
| 7 | Connexion admin sans limitation de débit, `*.railway.app` autorisé | Élevée | Corrigé (verrouillage) ; 2FA à venir | `admin_security.py`, `test_preprod_hardening.py` |
| 8 | Plantage Kotlin si le sel est absent (`SecretKeySpec` clé vide) | Moyenne (disponibilité) | Corrigé | `ShieldNetCallScreeningService.kt`, `ShieldNetDatabaseHelper.kt` |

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

### 2.5 Administration Django (constat 7)
- Verrouillage de 15 minutes après 5 échecs par IP ou 10 échecs par compte (le bon mot de passe est
  aussi refusé pendant le verrouillage). Les identifiants sont hachés dans le cache.
- `ALLOWED_HOSTS` ne contient plus `.railway.app` : seul le domaine exact injecté par Railway
  (`RAILWAY_PUBLIC_DOMAIN`) et les domaines du projet sont acceptés.
- URL de l'admin non standard + honeypot sur `/admin/`.
- À venir : authentification à deux facteurs (`django-otp`) pour les comptes du personnel.

### 2.6 Service Android de filtrage d'appels (constat 8)
`hashPhoneNumber` renvoie une empreinte vide si le sel est absent (avant le premier lancement), et
`onScreenCall` est entièrement entouré d'un `try/catch`. Choix explicite : **en cas d'erreur, l'appel
est laissé passer**. Bloquer par défaut risquerait de couper un appel d'urgence ou un appel
légitime ; pour un filtre d'appels, la sécurité de l'utilisateur prime sur le blocage du pourriel.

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
