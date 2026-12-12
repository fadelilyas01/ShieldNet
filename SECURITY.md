# Politique de Sécurité — ShieldNet

## Versions prises en charge

| Version | Statut de support sécurité |
| :--- | :--- |
| `1.0.x` (branche `main`) | Prise en charge active |
| `< 1.0.0` | Non prise en charge |

## Architecture de sécurité & Vie privée (Loi 25)

ShieldNet applique une approche **Privacy by Design** et de défense en profondeur :

- **Pseudonymisation des numéros (RFC 2104)** : les échanges entre le client mobile et l'API REST utilisent exclusivement des empreintes **HMAC-SHA256** salées et des numéros masqués. Le carnet d'adresses et le journal d'appels ne quittent jamais l'appareil.
- **Stockage mobile durci** : le cache natif Android (`shieldnet_prefs.xml`) ne stocke aucun numéro en clair (`$phoneHash:$sha256(variant)`), le sel cryptographique est stocké dans `EncryptedSharedPreferences` (Keystore matériel AES-256-GCM), et les sessions applicatives supportent la biométrie matérielle Class 3 (`BIOMETRIC_STRONG`).
- **Backend & Base de données** : authentification JWT avec rotation et révocation (`token_blacklist`), mots de passe hachés via `PBKDF2-SHA256` (Django 5 natif), double authentification 2FA TOTP (RFC 6238) pour les opérateurs SOC, journaux d'audit WORM immuables, ségrégation RBAC Admin / Gestionnaire, et isolation **Row-Level Security (`FORCE ROW LEVEL SECURITY`)** sur Supabase PostgreSQL.
- **Documentation complète des durcissements** : voir [docs/DURCISSEMENT_AVANT_PRODUCTION.md](docs/DURCISSEMENT_AVANT_PRODUCTION.md).

## Signaler une vulnérabilité

Si vous découvrez une faille de sécurité dans ShieldNet :

1. **Ne publiez pas d'issue publique** contenant un exploit ou des détails exploitables.
2. Contactez l'équipe mainteneuse via un signalement privé (*GitHub Security Advisories* sur le dépôt `fadelilyas01/ShieldNet` ou par courriel sécurisé auprès du responsable du projet).
3. Incluez une description claire du composant affecté, les étapes de reproduction et l'impact estimé.

### Délais de prise en charge

- **Accusé de réception** : sous 48 heures ouvrables.
- **Évaluation et plan de correctif** : sous 7 jours pour les vulnérabilités critiques ou élevées.
- **Divulgation coordonnée** : après déploiement et vérification du correctif.
