"""
Banc d'essais expérimental ShieldNet — Matrice de confusion & Évaluation hors-cache.

Garanties méthodologiques :
- Aucun chevauchement entre le cache (liste noire) et le jeu d'appels légitimes.
- Aucun numéro 555 utilisé comme appel légitime (car le moteur classe NXX=555 comme format NANP invalide).
- Les numéros d'urgence et lignes d'État sont rapportés séparément (immunité absolue attendue : 0 % bloqué).
- Les menaces inconnues (zero-day) sont évaluées strictement hors cache, uniquement par les heuristiques locales.
"""

import hashlib
import hmac
import math
import random
import re
from typing import Dict, List, Set, Tuple

TEST_SALT = "evaluation-benchmark-salt-rfc2104-separate-from-prod"
USER_PHONE = "+18193421908"  # Numéro fictif de référence de l'usager (NPA=819, NXX=342)

INSTITUTIONAL_SHORT_CODES = {"911", "112", "811", "988", "211", "311", "511"}
INSTITUTIONAL_LONG_CODES = {"18002678097", "18009598281", "18002676299"}

WANGIRI_HIGH_RISK_PREFIXES = {
    "247", "290", "881", "882", "883", "870", "676", "685", "674",
    "688", "682", "232", "252", "220", "235", "245", "269", "387", "371",
}

REGIONAL_OVERLAY_CLUSTERS = [
    {"514", "438", "263"},
    {"418", "581", "367"},
    {"450", "579", "354"},
    {"819", "873", "468"},
    {"416", "647", "437"},
    {"613", "343", "753"},
]


def extract_clean_phone(raw_number: str) -> str:
    cleaned = raw_number.strip()
    if cleaned.lower().startswith("tel:"):
        cleaned = cleaned[4:].strip()
    elif cleaned.lower().startswith("sip:"):
        cleaned = cleaned[4:].strip()
    cleaned = cleaned.split(";")[0].split("@")[0].strip()
    return cleaned


def normalize_e164(raw_number: str) -> str:
    cleaned = extract_clean_phone(raw_number)
    has_plus = cleaned.startswith("+")
    digits = re.sub(r"\D", "", cleaned)
    if not digits:
        return ""
    if has_plus:
        return f"+{digits}"
    if len(digits) == 10:
        return f"+1{digits}"
    if len(digits) == 11 and digits.startswith("1"):
        return f"+{digits}"
    return f"+{digits}"


def hmac_hash(raw_number: str) -> str:
    e164 = normalize_e164(raw_number)
    return hmac.new(TEST_SALT.encode(), e164.encode(), hashlib.sha256).hexdigest()


def is_institutional(raw_number: str) -> bool:
    digits = re.sub(r"\D", "", extract_clean_phone(raw_number))
    nat3 = digits[1:] if len(digits) == 4 and digits.startswith("1") else digits
    if len(nat3) == 3 and nat3 in INSTITUTIONAL_SHORT_CODES:
        return True
    nat11 = f"1{digits}" if len(digits) == 10 else digits
    return any(nat11.startswith(code) for code in INSTITUTIONAL_LONG_CODES)


def is_wangiri(raw_number: str) -> bool:
    cleaned = extract_clean_phone(raw_number)
    digits = re.sub(r"\D", "", cleaned)
    if cleaned.startswith("+") and not cleaned.startswith("+1"):
        return any(digits.startswith(p) for p in WANGIRI_HIGH_RISK_PREFIXES)
    return False


def is_invalid_nanp(raw_number: str) -> bool:
    digits = re.sub(r"\D", "", extract_clean_phone(raw_number))
    if len(digits) == 10:
        ten = digits
    elif len(digits) == 11 and digits.startswith("1"):
        ten = digits[1:]
    else:
        return False
    if ten[0] in ("0", "1") or ten[3] in ("0", "1"):
        return True
    if ten[3:6] == "555":
        return True
    return False


def calculate_entropy(raw_number: str) -> float:
    digits = re.sub(r"\D", "", extract_clean_phone(raw_number))
    if len(digits) == 10:
        ten = digits
    elif len(digits) == 11 and digits.startswith("1"):
        ten = digits[1:]
    else:
        return 3.0
    counts: Dict[str, int] = {}
    for ch in ten:
        counts[ch] = counts.get(ch, 0) + 1
    total = float(len(ten))
    return -sum((c / total) * math.log2(c / total) for c in counts.values())


def has_arithmetic_pattern(raw_number: str) -> bool:
    digits = re.sub(r"\D", "", extract_clean_phone(raw_number))
    if len(digits) == 10:
        ten = digits
    elif len(digits) == 11 and digits.startswith("1"):
        ten = digits[1:]
    else:
        return False
    for i in range(len(ten) - 4):
        seg = [int(c) for c in ten[i : i + 5]]
        if all(seg[j + 1] == seg[j] + 1 for j in range(4)):
            if ten[i : i + 5] == "01234":
                if i + 5 < len(ten) and ten[i + 5] == "5":
                    return True
            else:
                return True
        if all(seg[j + 1] == seg[j] - 1 for j in range(4)):
            return True
    for i in range(len(ten) - 3):
        if len(set(ten[i : i + 4])) == 1:
            return True
    return False


def is_neighbor_spoofing(raw_number: str, user_phone: str = USER_PHONE) -> bool:
    u_digits = re.sub(r"\D", "", user_phone)
    r_digits = re.sub(r"\D", "", extract_clean_phone(raw_number))
    u10 = u_digits[1:] if len(u_digits) == 11 and u_digits.startswith("1") else u_digits
    r10 = r_digits[1:] if len(r_digits) == 11 and r_digits.startswith("1") else r_digits
    if len(u10) == 10 and len(r10) == 10 and u10 != r10:
        if u10[:6] == r10[:6]:
            return True
        if u10[:3] != r10[:3] and u10[3:6] == r10[3:6]:
            for cluster in REGIONAL_OVERLAY_CLUSTERS:
                if u10[:3] in cluster and r10[:3] in cluster:
                    return True
    return False


def screen_call(raw_number: str, blacklist_hashes: Set[str]) -> Tuple[bool, str]:
    if is_institutional(raw_number):
        return False, "INSTITUTIONAL_IMMUNITY"
    h = hmac_hash(raw_number)
    if h in blacklist_hashes:
        return True, "BLACKLIST_MATCH"
    if is_wangiri(raw_number):
        return True, "WANGIRI_TRAP"

    signals = 0
    score = 0
    if is_invalid_nanp(raw_number):
        signals += 1
        score += 40
    if is_neighbor_spoofing(raw_number):
        signals += 1
        score += 30
    if calculate_entropy(raw_number) < 2.0:
        signals += 1
        score += 25
    if has_arithmetic_pattern(raw_number):
        signals += 1
        score += 25

    if signals >= 2 and score >= 60:
        return True, f"HEURISTIC_BLOCK(signals={signals},score={score})"
    return False, "ALLOWED"


def build_datasets() -> Tuple[List[str], List[str], List[str], List[str], Set[str]]:
    rng = random.Random(20261202)

    # 1. Urgences et services institutionnels (rapportés à part)
    emergencies = [
        "911", "112", "811", "988", "211", "311", "511",
        "+18002678097", "+18009598281", "+18002676299",
    ]

    # 2. 200 appels légitimes réalistes (JAMAIS de NXX=555, JAMAIS dans le cache blacklist)
    valid_npas = ["514", "438", "418", "581", "450", "819", "873", "613", "416", "647"]
    valid_nxxs = ["234", "342", "478", "621", "739", "842", "913", "286", "394", "682"]
    legitimate: List[str] = []
    seen_legit: Set[str] = set()
    # Inclure 20 voisins légitimes (même préfixe 819-342 que USER_PHONE) pour tester les faux positifs
    for line in [
        "4182", "7295", "6048", "9317", "2851", "5409", "8173", "3624", "7940", "1586",
        "4927", "8361", "2745", "6193", "9504", "3812", "7064", "5289", "1473", "8620",
    ]:
        num = f"+1819342{line}"
        legitimate.append(num)
        seen_legit.add(num)
    while len(legitimate) < 200:
        npa = rng.choice(valid_npas)
        nxx = rng.choice(valid_nxxs)
        line = f"{rng.randint(1000, 9999)}"
        num = f"+1{npa}{nxx}{line}"
        if num in seen_legit or num == USER_PHONE:
            continue
        legitimate.append(num)
        seen_legit.add(num)

    # 3. 100 menaces connues (présentes dans le cache blacklist, disjointes des légitimes)
    known_threats: List[str] = []
    blacklist_hashes: Set[str] = set()
    while len(known_threats) < 100:
        npa = rng.choice(valid_npas)
        nxx = rng.choice(["291", "384", "492", "715", "863"])
        line = f"{rng.randint(1000, 9999)}"
        num = f"+1{npa}{nxx}{line}"
        if num in seen_legit or num in known_threats:
            continue
        known_threats.append(num)
        blacklist_hashes.add(hmac_hash(num))

    # 4. 100 menaces inconnues (HORS cache blacklist : Wangiri + spoofing/heuristiques combinées + robocalls furtifs)
    unknown_threats: List[str] = []
    # 30 Wangiri surtaxés
    wangiri_prefixes = ["247", "290", "881", "882", "883", "870", "676", "685", "674", "688", "232", "252", "220", "235", "387"]
    for idx in range(30):
        prefix = wangiri_prefixes[idx % len(wangiri_prefixes)]
        unknown_threats.append(f"+{prefix}{rng.randint(1000000, 9999999)}")
    # 30 Formats NANP impossibles + motif VoIP/entropie
    for i in range(30):
        d = i % 10
        npa = valid_npas[i % len(valid_npas)]
        unknown_threats.append(f"+1{npa}555{d}{d}{d}{d}")
    # 20 Neighbor spoofing + motif arithmétique ou faible entropie
    for suffix in [
        "1111", "2222", "3333", "4444", "5555", "6666", "7777", "8888", "9999", "0000",
        "1234", "2345", "3456", "4567", "5678", "6789", "9876", "8765", "7654", "6543",
    ]:
        unknown_threats.append(f"+1819342{suffix}")
    # 20 Robocalls furtifs (numéros ordinaires non encore signalés : faux négatifs attendus sans base serveur)
    for idx in range(20):
        unknown_threats.append(f"+1418629{rng.randint(1000, 9999)}")

    return emergencies, legitimate, known_threats, unknown_threats, blacklist_hashes


def main() -> None:
    emergencies, legitimate, known_threats, unknown_threats, blacklist_hashes = build_datasets()

    # Vérification stricte de disjonction
    assert set(legitimate).isdisjoint(set(known_threats))
    assert all(num[5:8] != "555" for num in legitimate), "Aucun 555 ne doit figurer dans les légitimes"

    # 1. Urgences (séparées)
    emerg_blocked = [n for n in emergencies if screen_call(n, blacklist_hashes)[0]]

    # 2. Matrice de confusion globale (100 légitimes + 100 malveillants dont 50 connus et 50 zero-day hors cache)
    tp = fp = tn = fn = 0
    fp_details = []
    for num in legitimate:
        blocked, reason = screen_call(num, blacklist_hashes)
        if blocked:
            fp += 1
            fp_details.append((num, reason))
        else:
            tn += 1

    tp_known = fn_known = 0
    for num in known_threats:
        blocked, _ = screen_call(num, blacklist_hashes)
        if blocked:
            tp += 1
            tp_known += 1
        else:
            fn += 1
            fn_known += 1

    tp_unknown = fn_unknown = 0
    for num in unknown_threats:
        blocked, _ = screen_call(num, blacklist_hashes)
        if blocked:
            tp += 1
            tp_unknown += 1
        else:
            fn += 1
            fn_unknown += 1

    precision = tp / (tp + fp) if (tp + fp) else 0.0
    recall = tp / (tp + fn) if (tp + fn) else 0.0
    fpr = fp / (fp + tn) if (fp + tn) else 0.0
    f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) else 0.0

    print("=== RAPPORT D'EVALUATION SHIELDNET (JEUX SEPARES DU CACHE) ===")
    print(f"1. Urgences & Lignes d'Etat (N={len(emergencies)}) : {len(emerg_blocked)}/{len(emergencies)} bloques (0.0% attendu)")
    print(f"2. Appels legitimes hors-cache et sans 555 (N={len(legitimate)}) : TN={tn}, FP={fp} (FPR={fpr*100:.2f}%)")
    if fp_details:
        print(f"   Details FP : {fp_details}")
    print(f"3. Menaces connues en cache (N={len(known_threats)}) : TP={tp_known}, FN={fn_known} (Rappel={tp_known/len(known_threats)*100:.1f}%)")
    print(f"4. Menaces inconnues hors-cache (N={len(unknown_threats)}) : TP={tp_unknown}, FN={fn_unknown} (Rappel zero-day={tp_unknown/len(unknown_threats)*100:.1f}%)")
    print(f"--- MATRICE DE CONFUSION GLOBALE (N={len(legitimate) + len(known_threats) + len(unknown_threats)}) ---")
    print(f"TP={tp} | FP={fp} | TN={tn} | FN={fn}")
    print(f"Precision={precision*100:.2f}% | Rappel={recall*100:.2f}% | F1={f1*100:.2f}% | Taux Faux Positifs={fpr*100:.2f}%")


if __name__ == "__main__":
    main()
