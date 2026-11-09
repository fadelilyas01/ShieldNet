import re
import hmac
import hashlib
from django.conf import settings


def hash_phone_number(phone_number: str) -> str:
    if not phone_number or not isinstance(phone_number, str):
        return ""
    cleaned = phone_number.strip()
    digits = re.sub(r'\D', '', cleaned)
    if not digits:
        return ""
    has_plus = cleaned.startswith('+')
    normalized = f"+{digits}" if has_plus else (f"+1{digits}" if len(digits) == 10 else f"+{digits}")
    salt = getattr(settings, 'HASH_SALT', '')
    if not salt:
        raise ValueError("Paramètre de sécurité HASH_SALT manquant dans la configuration.")
    return hmac.new(salt.encode('utf-8'), normalized.encode('utf-8'), hashlib.sha256).hexdigest()


def mask_phone_number(phone_number: str) -> str:
    if not phone_number or not isinstance(phone_number, str):
        return '***'
    digits = re.sub(r'\D', '', phone_number)
    if len(digits) == 10:
        digits = f"1{digits}"
    if len(digits) == 11 and digits.startswith('1'):
        # Format NANP standard: +1 NPA NXX XX**
        npa = digits[1:4]
        nxx = digits[4:7]
        line = digits[7:11]
        return f"+1 {npa} {nxx} {line[:2]}**"
    cleaned = phone_number.strip()
    if len(cleaned) < 6:
        return '***'
    return f"{cleaned[:5]} *** **{cleaned[-2:]}"


def mask_email(email: str) -> str:
    """
    Masque une adresse courriel pour préserver la vie privée et respecter la Loi 25.
    Exemple: 'citoyen.montreal@gmail.com' -> 'c***l@gmail.com'
    Robuste contre toutes entrées malformées, partielles ou non-chaînes.
    """
    if not email or not isinstance(email, str) or '@' not in email:
        return 'Anonyme'
    clean = email.strip()
    if '@' not in clean:
        return 'Anonyme'
    parts = clean.split('@', 1)
    local_part, domain = parts[0].strip(), parts[1].strip()
    if not local_part or not domain:
        return 'Anonyme'
    if len(local_part) <= 2:
        masked_local = f"{local_part[0]}***"
    else:
        masked_local = f"{local_part[0]}***{local_part[-1]}"
    return f"{masked_local}@{domain}"


def get_canonical_email(email: str) -> str:
    """
    Normalise l'adresse courriel pour contrer l'évasion du rate-limiting (CWE-307)
    par sous-adressage (+tag) et insertion de points spécifiques à Gmail/Google Workspace.
    Exemple: 'a.l.i.c.e+spam@gmail.com' -> 'alice@gmail.com'
    """
    clean = str(email or '').strip().lower()
    if '@' not in clean:
        return clean
    parts = clean.split('@', 1)
    local_part, domain = parts[0].strip(), parts[1].strip()
    if domain in ('gmail.com', 'googlemail.com'):
        local_part = local_part.split('+')[0].replace('.', '')
    else:
        local_part = local_part.split('+')[0]
    return f"{local_part}@{domain}"
