# Sécurité, modèle de menace et respect de la vie privée — ShieldNet

Ce document expose les principes de sécurité, l'évaluation des risques selon la méthodologie **STRIDE**, l'analyse mathématique de l'entropie des numéros téléphoniques et les mesures concrètes de conformité aux lois sur la protection des données (**Loi 25 du Québec** et **LPRPDE canadienne**).

---

## 1. Contexte réglementaire et protection de la vie privée

La majorité des applications d'identification d'appels existantes fonctionnent en téléversant l'intégralité du carnet d'adresses de leurs utilisateurs sur des serveurs distants. Cette pratique pose de sérieux problèmes de conformité avec la législation québécoise et canadienne :

- **Loi 25 du Québec** : Exige la protection des renseignements personnels dès la conception (*Privacy by Design*), la stricte minimisation de la collecte aux seules données indispensables et la transparence quant aux décisions automatisées.
- **LPRPDE (Canada)** : Impose le consentement éclairé de la personne concernée. L'envoi automatique de contacts tiers qui n'ont jamais consenti à ce traitement est directement contraire à ce principe.

### Les choix de conception de ShieldNet :
1. **Zéro accès au carnet d'adresses côté serveur** : Aucun contact n'est jamais lu, aspiré ou envoyé à un serveur. Les contacts demeurent strictement confinés à la mémoire volatile de l'appareil.
2. **Pseudonymisation cryptographique des échanges (HMAC-SHA256)** : Les numéros signalés ne sont pas stockés en clair dans les bases partagées et ne transitent pas en clair dans les requêtes de réputation. Ils sont convertis localement en identifiants pseudonymisés (HMAC-SHA256).
   > [!IMPORTANT]
   > **Clarification du modèle de menace (Threat Model Boundary)** : Un secret configuré ou dérivé sur un terminal client ne peut être considéré comme inviolable face à un attaquant disposant d'un accès physique ou d'outils d'analyse dynamique (reverse engineering / Frida). L'empreinte HMAC-SHA256 offre ainsi une **pseudonymisation robuste** contre l'écoute réseau passive, l'agrégation non sollicitée et les fuites d'indexation, mais ne constitue pas une anonymisation mathématique absolue. Les seules données quittant le mobile sont l'empreinte pseudonymisée et la catégorie de fraude associée (sans aucune métadonnée nominative, ni historique d'appels, ni carnet de contacts).
3. **Filtrage local autonome & Évaluation par niveaux** : L'interception et le contrôle des appels sont exécutés directement sur le téléphone via SQLite WAL et le filtre de Bloom en mémoire vive. Une politique par niveaux (Faible, Intermédiaire, Élevé) interdit le rejet automatique d'un appel sur un indice heuristique unique (entropie ou ressemblance d'indicatif) afin d'éliminer les faux positifs sur des numéros légitimes atypiques.
4. **Feuille de route cryptographique avancée** : Pour éliminer tout risque lié à la présence d'une clé de dérivation côté client, l'architecture prévoit l'expérimentation d'un protocole d'intersection privée d'ensembles (*Private Set Intersection — PSI*) ou d'un OPRF (*Oblivious Pseudorandom Function*).

---

## 2. Analyse mathématique de l'espace des numéros (NANP +1)

### 2.1. Taille de l'espace combinatoire
Le plan de numérotation nord-américain (**NANP**) régit les indicatifs sous le code pays `+1` (Canada et États-Unis). 

Chaque numéro suit la structure UIT-T E.164 :
$$\text{+1 } [N_1 X_1 X_2] - [N_2 X_3 X_4] - [X_5 X_6 X_7 X_8]$$

Selon les spécifications du CRTC et de l'ATIS :
- Le premier chiffre de l'indicatif régional et du central ($N_1, N_2$) est compris entre 2 et 9 (les chiffres 0 et 1 étant réservés pour le routage d'opérateur).
- Les autres chiffres ($X_i$) varient de 0 à 9.

Le nombre maximal théorique de combinaisons possibles est de :
$$N_{\text{théorique}} = 8 \times 10^2 \times 8 \times 10^2 \times 10^4 = 6{,}4 \times 10^9 \text{ combinaisons}$$

En retirant les numéros d'urgence et de services spéciaux (911, 811, 988, etc.), les plages réservées pour les tests (555-0100 à 555-0199) ainsi que les indicatifs régionaux non attribués, l'espace réel effectif s'élève à :
$$N_{\text{effectif}} \approx 7{,}8 \times 10^8 \text{ numéros (soit environ 780 millions)}$$

### 2.2. Entropie d'information et risque d'attaque par dictionnaire
L'entropie de Shannon associée à cet espace est de :
$$H = \log_2(7{,}8 \times 10^8) \approx 29{,}54 \text{ bits}$$

Une entropie d'environ 30 bits est très faible face aux capacités des ordinateurs modernes. Une carte graphique actuelle peut calculer plus de 25 milliards d'empreintes SHA-256 par seconde.

Générer une table d'inversion (*rainbow table*) pour couvrir l'ensemble des numéros de téléphone nord-américains ne prendrait que :
$$T = \frac{7{,}8 \times 10^8}{25 \times 10^9 \text{ calculs/sec}} \approx 31 \text{ millisecondes}$$

**Conclusion technique** : Un simple hachage SHA-256 sans sel est totalement inefficace pour protéger la vie privée des utilisateurs. L'emploi d'un code d'authentification de message avec clé secrète (**HMAC-SHA256**) est obligatoire pour rendre impossible la construction de dictionnaires précalculés hors du système.

---

## 3. Justification du choix HMAC-SHA256 face à Argon2id

Dans le domaine de la sécurité des mots de passe, on recommande habituellement des fonctions à mémoire dure comme **Argon2id** ou **bcrypt**. Dans le cadre de ShieldNet, ce choix a été écarté en raison des contraintes temps réel imposées par Android :

```text
Budget temporel alloué par Android CallScreeningService :
0 ms                  0.2 ms             1.7 ms                                100 ms
|---------------------|------------------|---------------------------------------|
[Appel Détecté]       [HMAC-SHA256]      [Recherche SQLite WAL]  [Décision Télécom]
                      (~0.15 ms)         (~1.5 ms)
```

1. **Délai système maximal** : L'API `CallScreeningService` d'Android accorde un délai très court (généralement moins de 100 à 200 ms) pour qualifier l'appel. Si l'application tarde à répondre, le système lève la main et fait sonner le téléphone pour ne pas bloquer les communications légitimes.
2. **Mesures sur appareil mobile** :
   - **HMAC-SHA256** : S'exécute en **~0,15 ms**. La chaîne complète (normalisation du numéro au format E.164, calcul de l'empreinte, vérification des numéros d'urgence et requête SQLite indexée) prend **moins de 2 ms au total**.
   - **Argon2id** (avec 64 Mo de mémoire et 3 itérations) : Prend entre **350 et 800 ms** sur un smartphone de milieu de gamme. Ce temps d'attente dépasse largement le délai système et rendrait le filtrage inopérant.

L'utilisation d'HMAC-SHA256 combinée à un sel secret d'infrastructure offre ainsi le juste équilibre entre vitesse d'exécution critique et résistance aux attaques par dictionnaire.

---

## 4. Modèle de menace STRIDE et contre-mesures

L'analyse des risques a été menée selon la méthodologie STRIDE pour chaque composant du système :

| Menace STRIDE | Scénario envisagé | Contre-mesure mise en place |
|---|---|---|
| **Spoofing (Usurpation)** | Un attaquant inonde l'API de faux signalements pour faire bloquer un numéro légitime (attaque Sybil). | **Moteur de consensus & Arbitrage IA** : Seuil minimal de 3 signalements indépendants, analyse par clusters NANP, contestations citoyennes et validation gestionnaire. |
| **Tampering (Altération)** | Interception ou falsification des listes de réputation lors de leur transit réseau (attaque MitM). | **Chiffrement TLS 1.3 / HTTPS**, Certificate Pinning sur l'application mobile et validation stricte du format hexadécimal 64 caractères. |
| **Repudiation (Répudiation)** | Un modérateur modifie ou retire un numéro de la liste sans laisser de trace. | **Journal d'audit inaltérable ([`AuditLog`](file:///C:/Projet/ShieldNet/shieldnet_backend/shield_api/models.py))** traçant systématiquement l'auteur de l'action, son adresse IP, la date UTC et les valeurs modifiées. |
| **Information Disclosure (Fuite)** | Vol ou fuite de la base de données PostgreSQL exposant les numéros des utilisateurs. | **Zéro numéro en clair** : Seules des empreintes HMAC-SHA256 sont stockées en base. Masquage systématique à l'affichage (`+1 819 *** **99`) et scrubber Sentry Zero-PII. |
| **Denial of Service (DDoS / DoS)** | Saturation mémoire du serveur par demande d'un filtre de Bloom gigantesque (CWE-400 / CWE-369) ou requêtes répétitives. | **Protection DoS du filtre de Bloom** : Bornage strict de `size_bits` (8 192 à 524 288 bits), cache serveur TTL 120s, rate limiting multi-niveaux avec Redis et pagination bornée (`limit <= 100`). |
| **Elevation of Privilege (Élévation)** | Tentative d'un utilisateur ordinaire d'accéder aux fonctions de modération, d'arbitrage IA ou de purge. | **Contrôle d'accès RBAC** strict avec vérification des rôles Citoyen, Gestionnaire et Administrateur, interdiction d'accès OAuth sur les profils sensibles. |

---

## 5. Mesures de sécurité complémentaires & Standard Zéro-Vulnérabilité

### 5.1. Comparaison à temps constant (CWE-208)
Pour éliminer toute attaque par canal auxiliaire temporel (*timing attacks*), toutes les vérifications de jetons, de clés API et d'empreintes dans le backend utilisent la fonction `secrets.compare_digest` / `hmac.compare_digest` de Python au lieu d'une comparaison standard `==`.

### 5.2. Filtre de Bloom pré-calculé & Protection DoS (CWE-400 / CWE-369)
Pour accélérer les consultations côté client et réduire l'usure de la mémoire de stockage :
- Le serveur met à disposition un filtre de Bloom probabiliste généré à partir des numéros indésirables connus ([`BloomFilterDownloadView`](file:///C:/Projet/ShieldNet/shieldnet_backend/shield_api/views.py#L358-L410)).
- Bornage strict de la mémoire allouée (1 Ko à 64 Ko maximum) éliminant tout crash par saturation mémoire (*OOM Killed*).
- Mise en cache mémoire côté serveur avec un TTL de 120 secondes (`bloom_filter_payload_{size}`).
- Le client peut tester la présence d'un hash en mémoire vive en temps constant $O(1)$ (< 0.1 ms).

### 5.3. Détection des environnements altérés
L'application mobile intègre une routine de vérification au démarrage pour détecter si l'appareil est déverrouillé (*root*) ou s'il utilise des binaires super-utilisateur (`su`), afin d'informer l'utilisateur des risques pour l'intégrité de ses données locales.

### 5.4. Durcissement des configurations d'environnement et politique TLS / HSTS
- **Validation d'entropie des secrets (`_validate_secrets`)** : Au démarrage du serveur Django, une inspection stricte vérifie que `SECRET_KEY`, `API_KEY` et `HMAC_SECRET_SALT` ne contiennent aucun préfixe par défaut de test (`dev-`, `test-`, `change-me`, `django-insecure`) et respectent une longueur minimale cryptographique (50 caractères pour Django, 32 pour les clés HMAC et API).
- **Interdiction formelle des jokers `ALLOWED_HOSTS`** : En mode production (`DJANGO_ENV=production`), la présence d'un caractère générique `*` provoque immédiatement un arrêt du serveur via `ImproperlyConfigured`.
- **Politique CORS & CSRF hermétique** : `CORS_ALLOW_ALL_ORIGINS` est forcé à `False` en production, et les origines fiables doivent être expressément déclarées sous protocole HTTPS (`CSRF_TRUSTED_ORIGINS`).
- **En-têtes TLS stricts et sécurité des cookies** : En production, `SECURE_SSL_REDIRECT=True`, `SECURE_PROXY_SSL_HEADER=('HTTP_X_FORWARDED_PROTO', 'https')`, `SECURE_HSTS_SECONDS=31536000` (HSTS actif 1 an avec sous-domaines et préchargement), `SESSION_COOKIE_SECURE=True`, `SESSION_COOKIE_HTTPONLY=True` et `CSRF_COOKIE_SECURE=True` garantissent l'inviolabilité des sessions contre les attaques par écoute et vol de cookies (CWE-614, CWE-1004).

### 5.5. Obscurcissement de l'URL d'administration SOC & Pièges Honeypots (CWE-200)
- L'URL de la console d'administration SOC est découplée de tout chemin standard via la variable `DJANGO_ADMIN_URL` (ex. `/admin-portal-soc-3981a4/`).
- Les requêtes ciblant les URL d'attaque usuelles (`/admin/`, `/admin/login/`, `/wp-login.php`, `/admin/shell/`) déclenchent une réponse HTTP 404 immédiate et sont captées par une vue sentinelle qui alerte le SOC et journalise les adresses IP d'origine.

### 5.6. Protection de la vie privée dans la télémétrie Sentry (Zero-PII & Loi 25 QC)
L'intégration du monitoring d'erreurs (Sentry) respecte un cadre strict de non-divulgation :
- **Mode Fail-Secure** : L'indisponibilité ou l'absence de clé DSN n'impacte jamais l'exécution du service de filtrage.
- **Assainissement préventif systématique** :
  - Masquage des numéros de téléphone (`+1 514 *** **99`).
  - Suppression automatique des jetons d'autorisation HTTP (`Bearer [REDACTED]`).
  - Désactivation de la collecte automatique d'adresses IP et d'identifiants machine (`send_default_pii = False` sur Django et Flutter).
  - Contournement automatique de l'envoi télémétrique lors de l'exécution des tests automatisés (`IS_TESTING = True`).

### 5.7. Cloisonnement strict des autorisations RBAC (CWE-285)
- Le profil **Citoyen** n'a aucun accès aux outils de modération, aux statistiques globales ni aux journaux d'audit.
- Le profil **Gestionnaire** a accès aux fonctions d'arbitrage régional et d'arbitrage IA, sans pouvoir purger la base ni modifier les paramètres système.
- Le profil **Administrateur** est le seul habilité à déclencher les purges et audits globaux, avec traçabilité cryptographique inaltérable dans la table `AuditLog`.

### 5.8. Mode Fail-Secure au Démarrage Conteneurisé (CWE-636)
Dans [`docker-entrypoint.sh`](file:///C:/Projet/ShieldNet/shieldnet_backend/docker-entrypoint.sh), l'exécution de migrations de schéma est une condition bloquante en production : en cas d'échec de migration (ex: base de données inaccessible ou corruption), le processus s'interrompt avec code d'erreur (`exit 1`), éliminant tout lancement en mode dégradé ou inconsistant.

---

## 6. Matrice de conformité avec la Loi 25 du Québec

| Exigence de la Loi 25 | Application dans ShieldNet |
|---|---|
| **Protection dès la conception (Art. 21.4)** | Utilisation exclusive d'empreintes HMAC-SHA256 non réversibles dès la saisie du numéro sur le terminal. |
| **Minimisation des données (Art. 4)** | Aucune lecture ni transfert du carnet de contacts personnels. Seules les données strictement utiles au filtrage sont manipulées. |
| **Séparation de la liste personnelle** | L'espace des numéros bloqués par l'utilisateur reste strictement personnel et dissocié de la base globale du serveur. |
| **Territorialité des alertes (Québec)** | Le radar régional filtre rigoureusement les données pour afficher uniquement les indicatifs et villes du Québec, protégeant l'utilisateur de toute diffusion inutile. |
| **Droit à l'effacement et rétention limitée** | Commande automatisée de purge (`purge_stale_reports`) supprimant les signalements inactifs au-delà de 90 jours (30 jours sous profil Québec strict). |
| **Droit de rectification et contestation** | Possibilité pour tout détenteur d'un numéro légitime de soumettre une contestation citoyenne pour réhabiliter son numéro. |
| **Imputabilité et traçabilité** | Journalisation complète et inaltérable des interventions des modérateurs dans la table `AuditLog`. |
| **Non-divulgation télémétrique (Zero-PII)** | Télémétrie Sentry sans adresse IP, avec masquage automatique des numéros et caviardage des jetons d'authentification. |
