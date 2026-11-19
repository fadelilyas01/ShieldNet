"""
Module de Double Authentification TOTP (Time-based One-Time Password / RFC 6238).

Conforme aux standards NIST SP 800-63B et RFC 4226 / RFC 6238 :
- Algorithme HMAC-SHA1 avec fenêtres glissantes de 30 secondes.
- Secrets cryptographiques CSPRNG de 160 bits (20 octets encodés en Base32).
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
from typing import List, Tuple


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
    clean_username = urllib.parse.quote(username.strip())
    clean_issuer = urllib.parse.quote(issuer.strip())
    label = f"{clean_issuer}:{clean_username}"
    return f"otpauth://totp/{label}?secret={secret.upper()}&issuer={clean_issuer}&algorithm=SHA1&digits=6&period=30"


def calculate_totp_code(secret: str, timestamp: int = None, time_step: int = 30) -> str:
    """
    Calcule le code à 6 chiffres pour un horodatage donné selon RFC 6238.
    """
    if timestamp is None:
        timestamp = int(time.time())
    counter = timestamp // time_step

    # Normalisation du secret avec padding Base32
    clean_secret = secret.strip().upper()
    padded_secret = clean_secret + '=' * ((8 - len(clean_secret) % 8) % 8)
    key = base64.b32decode(padded_secret, casefold=True)

    # Troncature dynamique HMAC-SHA1
    msg = struct.pack(">Q", counter)
    h = hmac.new(key, msg, hashlib.sha1).digest()
    offset = h[-1] & 0x0F
    code = (struct.unpack(">I", h[offset:offset + 4])[0] & 0x7FFFFFFF) % 1000000
    return f"{code:06d}"


def verify_totp_code(secret: str, code: str, window: int = 1) -> bool:
    """
    Valide un code TOTP à 6 chiffres avec tolérance d'horloge de +/- window pas (par défaut +/- 30 secondes).
    Utilise impérativement hmac.compare_digest pour une vérification en temps constant (CWE-208).
    """
    if not secret or not code:
        return False
    clean_code = str(code).strip()
    if len(clean_code) != 6 or not clean_code.isdigit():
        return False

    now = int(time.time())
    for drift in range(-window, window + 1):
        try:
            expected = calculate_totp_code(secret, timestamp=now + (drift * 30))
            if hmac.compare_digest(expected, clean_code):
                return True
        except Exception:
            continue
    return False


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
