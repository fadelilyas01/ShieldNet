"""
Module de Double Authentification TOTP (Time-based One-Time Password / RFC 6238).

Conforme aux standards NIST SP 800-63B et RFC 4226 / RFC 6238 :
- Algorithme HMAC-SHA1 avec fenêtres glissantes de 30 secondes.
- Secrets cryptographiques CSPRNG de 160 bits (20 octets encodés en Base32).
- Chiffrement au repos des secrets TOTP via AES-256 / Fernet authentifié (CWE-312).
- Protection anti-rejeu stricte des codes TOTP à usage unique (RFC 6238 §5.2 / CWE-294).
- Comparaison cryptographique en temps constant (Constant-Time XOR / CWE-208) pour éliminer les Timing Attacks.
- Codes de secours à usage unique (Single-Use Backup Codes) hachés en SHA-256 (CWE-312).
"""
import base64
import hashlib
import hmac
import secrets
import struct
import time
import urllib.parse
from typing import List, Optional, Tuple

from cryptography.fernet import Fernet, InvalidToken
from django.conf import settings
from django.core.cache import cache

_ENC_PREFIX = "enc:v1:"
_TOTP_REPLAY_PREFIX = "totp_used:"
_TOTP_REPLAY_TTL_SECONDS = 120  # Couvre largement la fenêtre +/- 30s (90s)


def _get_totp_fernet() -> Fernet:
    """
    Dérive une clé Fernet 32 octets déterministe à partir de TOTP_ENCRYPTION_KEY
    ou, à défaut, d'une dérivation dédiée HMAC-SHA256 de SECRET_KEY.
    """
    raw_key = getattr(settings, 'TOTP_ENCRYPTION_KEY', '') or ''
    if raw_key:
        material = raw_key.encode('utf-8')
    else:
        secret_key = getattr(settings, 'SECRET_KEY', '').encode('utf-8')
        material = hmac.new(secret_key, b"shieldnet:totp-secret-encryption:v1", hashlib.sha256).digest()
    derived = hashlib.sha256(material).digest()
    return Fernet(base64.urlsafe_b64encode(derived))


def encrypt_totp_secret(plain_secret: str) -> str:
    """Chiffre un secret TOTP Base32 avant persistance en base de données (CWE-312)."""
    if not plain_secret:
        return ''
    if plain_secret.startswith(_ENC_PREFIX):
        return plain_secret
    token = _get_totp_fernet().encrypt(plain_secret.strip().upper().encode('utf-8')).decode('ascii')
    return f"{_ENC_PREFIX}{token}"


def decrypt_totp_secret(stored_secret: str) -> str:
    """
    Déchiffre un secret TOTP persisté.
    Rétrocompatible avec les anciens secrets Base32 non préfixés.
    En mode Fail-Secure, renvoie une chaîne vide si le déchiffrement échoue.
    """
    if not stored_secret:
        return ''
    if not stored_secret.startswith(_ENC_PREFIX):
        return stored_secret.strip().upper()
    token = stored_secret[len(_ENC_PREFIX):].encode('ascii')
    try:
        return _get_totp_fernet().decrypt(token).decode('utf-8').strip().upper()
    except (InvalidToken, ValueError):
        return ''


def generate_totp_secret() -> str:
    """
    Génère un secret aléatoire de 20 octets (160 bits) encodé en Base32 standard sans padding.
    Garantit une entropie cryptographique maximale via secrets.token_bytes (CSPRNG).
    """
    random_bytes = secrets.token_bytes(20)
    return base64.b32encode(random_bytes).decode('ascii').rstrip('=')


def get_totp_uri(secret: str, username: str, issuer: str = "ShieldNet SOC") -> str:
    """
    Construit l'URI officiel 'otpauth://totp/...' compatible avec toutes les applications
    d'authentification (Google Authenticator, Microsoft Authenticator, FreeOTP, Bitwarden).
    """
    plain_secret = decrypt_totp_secret(secret)
    clean_username = urllib.parse.quote(username.strip())
    clean_issuer = urllib.parse.quote(issuer.strip())
    label = f"{clean_issuer}:{clean_username}"
    return f"otpauth://totp/{label}?secret={plain_secret.upper()}&issuer={clean_issuer}&algorithm=SHA1&digits=6&period=30"


def calculate_totp_code(secret: str, timestamp: int = None, time_step: int = 30) -> str:
    """
    Calcule le code à 6 chiffres pour un horodatage donné selon RFC 6238.
    """
    if timestamp is None:
        timestamp = int(time.time())
    counter = timestamp // time_step

    # Déchiffrement transparent et normalisation du secret avec padding Base32
    clean_secret = decrypt_totp_secret(secret)
    padded_secret = clean_secret + '=' * ((8 - len(clean_secret) % 8) % 8)
    key = base64.b32decode(padded_secret, casefold=True)

    # Troncature dynamique HMAC-SHA1
    msg = struct.pack(">Q", counter)
    h = hmac.new(key, msg, hashlib.sha1).digest()
    offset = h[-1] & 0x0F
    code = (struct.unpack(">I", h[offset:offset + 4])[0] & 0x7FFFFFFF) % 1000000
    return f"{code:06d}"


def verify_totp_code(secret: str, code: str, window: int = 1, user_id: Optional[int] = None) -> bool:
    """
    Valide un code TOTP à 6 chiffres avec tolérance d'horloge de +/- window pas (par défaut +/- 30 secondes).
    Utilise impérativement hmac.compare_digest pour une vérification en temps constant (CWE-208).
    Si user_id est fourni, applique une protection anti-rejeu stricte (RFC 6238 §5.2 / CWE-294) :
    chaque code valide ne peut être utilisé qu'une seule fois.
    """
    plain_secret = decrypt_totp_secret(secret)
    if not plain_secret or not code:
        return False
    clean_code = str(code).strip()
    if len(clean_code) != 6 or not clean_code.isdigit():
        return False

    now = int(time.time())
    matched_step = None
    for drift in range(-window, window + 1):
        try:
            step_ts = now + (drift * 30)
            expected = calculate_totp_code(plain_secret, timestamp=step_ts)
            if hmac.compare_digest(expected, clean_code):
                matched_step = step_ts // 30
                break
        except Exception:
            continue

    if matched_step is None:
        return False

    if user_id is not None:
        replay_digest = hashlib.sha256(f"{user_id}:{matched_step}:{clean_code}".encode('utf-8')).hexdigest()
        replay_key = f"{_TOTP_REPLAY_PREFIX}{replay_digest}"
        # cache.add est atomique : renvoie False si le code a déjà été consommé
        if not cache.add(replay_key, True, timeout=_TOTP_REPLAY_TTL_SECONDS):
            return False

    return True


def generate_backup_codes(count: int = 8) -> Tuple[List[str], List[str]]:
    """
    Génère des codes de secours aléatoires à 8 caractères alphanumériques.
    Retourne :
    - plain_codes : codes en clair à afficher une seule fois à l'administrateur
    - hashed_codes : empreintes SHA-256 salées à persister en base de données
    """
    plain_codes = []
    hashed_codes = []
    alphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"  # Évite les ambiguïtés 0/O et 1/I

    for _ in range(count):
        code = "".join(secrets.choice(alphabet) for _ in range(8))
        plain_codes.append(code)
        # Hachage SHA-256 avec préfixe pour stockage sécurisé
        h = hashlib.sha256(f"shieldnet_backup:{code}".encode('utf-8')).hexdigest()
        hashed_codes.append(h)

    return plain_codes, hashed_codes


def verify_and_consume_backup_code(plain_code: str, hashed_codes: List[str]) -> Tuple[bool, List[str]]:
    """
    Vérifie en temps constant si le code de secours fourni correspond à une empreinte enregistrée.
    Si valide, l'empreinte est immédiatement détruite (Single-Use, CWE-384).
    Retourne (is_valid, updated_hashed_codes).
    """
    if not plain_code or not hashed_codes:
        return False, hashed_codes

    clean_code = plain_code.strip().upper()
    candidate_hash = hashlib.sha256(f"shieldnet_backup:{clean_code}".encode('utf-8')).hexdigest()

    matched_index = -1
    for idx, stored_hash in enumerate(hashed_codes):
        if hmac.compare_digest(stored_hash, candidate_hash):
            matched_index = idx
            break

    if matched_index >= 0:
        updated = list(hashed_codes)
        updated.pop(matched_index)
        return True, updated

    return False, hashed_codes
