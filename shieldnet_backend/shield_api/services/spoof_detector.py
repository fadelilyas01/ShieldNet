import re


class UnassignedAndSpoofDetector:
    """
    Détecteur de fraude télécom avancé pour neutraliser l'usurpation de numéros non attribués
    (Unassigned / Unallocated Number Spoofing), le spoofing de proximité (Neighbor Spoofing),
    et l'exploitation de passerelles VoIP non authentifiées (STIR/SHAKEN Attestation C).
    Comble l'angle mort des appels automatisés sur des numéros sans historique en base.
    """
    NANP_REGEX = re.compile(r'^\+1([2-9]\d{2})([2-9]\d{2})(\d{4})$')
    N11_CODES = {'211', '311', '411', '511', '611', '711', '811', '911'}
    TOLL_FREE_NPAS = {'800', '888', '877', '866', '855', '844', '833'}

    # Codes régionaux réservés pour l'expansion future du NANP (chiffre central = 9) :
    RESERVED_EXPANSION_NPAS = re.compile(r'^[2-9]9\d$')

    # Préfixes internationaux à haut risque de rappel surtaxé (Wangiri / Callback traps)
    WANGIRI_PREFIXES = {
        '247', '290', '881', '882', '883', '870', '676', '685', '674', '688',
        '682', '232', '252', '220', '235', '245', '269', '387', '371'
    }

    @classmethod
    def evaluate(
        cls,
        phone_hash: str,
        raw_number: str = None,
        attestation: str = None,
        target_phone: str = None,
    ) -> dict:
        score = 0
        anomalies = []
        category = 'unverified'
        is_unassigned_suspect = False
        is_neighbor_spoof = False
        is_impossible_routing = False
        attestation_clean = (attestation or '').strip().upper()[:1]
        if attestation_clean not in ('A', 'B', 'C'):
            attestation_clean = None

        if raw_number:
            clean = raw_number.strip()
            digits = re.sub(r'\D', '', clean)
            has_plus = clean.startswith('+')
            if len(digits) == 10 and not has_plus:
                digits = f"1{digits}"
            e164 = f"+{digits}"

            # Détection Wangiri internationale
            for wp in cls.WANGIRI_PREFIXES:
                if digits.startswith(wp):
                    score += 95
                    anomalies.append(f"Destination internationale à haut risque de rappel frauduleux Wangiri (+{wp})")
                    category = 'wangiri_trap'
                    is_unassigned_suspect = True
                    break

            match = cls.NANP_REGEX.match(e164)
            if match:
                npa, nxx, line = match.group(1), match.group(2), match.group(3)

                # Règle A : Central N11 réservé
                if nxx in cls.N11_CODES:
                    score += 100
                    is_impossible_routing = True
                    is_unassigned_suspect = True
                    category = 'spoofed_unallocated'
                    anomalies.append(f"Routage impossible : Le code central NXX ({nxx}) est un code de service public N11 réservé.")

                # Règle B : Plage fictive réservée 555-01xx
                elif nxx == '555' and line.startswith('01'):
                    score += 95
                    is_impossible_routing = True
                    is_unassigned_suspect = True
                    category = 'fictitious_number'
                    anomalies.append("Plage fictive 555-01xx réservée aux fictions et tests télécoms (non attribuable).")

                # Règle C : Indicatifs réservés expansion NANP ([2-9]9x)
                elif cls.RESERVED_EXPANSION_NPAS.match(npa):
                    score += 90
                    is_unassigned_suspect = True
                    category = 'unallocated_npa'
                    anomalies.append(f"Indicatif régional {npa} réservé pour l'expansion du plan de numérotation (non attribué).")

                # Règle D : Appel sortant depuis un numéro sans frais (Toll-Free)
                elif npa in cls.TOLL_FREE_NPAS:
                    if attestation_clean != 'A':
                        score += 55
                        anomalies.append(f"Appel sortant émis depuis un numéro sans frais ({npa}) sans attestation opérateur légitime.")
                        category = 'toll_free_spoof'

                # Règle E : Motif synthétique répétitif ou séquentiel
                if line in ('0000', '1111', '2222', '3333', '4444', '5555', '6666', '7777', '8888', '9999', '1234', '4321'):
                    score += 50
                    anomalies.append(f"Suffixe de ligne artificiel ({line}) caractéristique d'un générateur de numérotation prédictive.")

                # Règle F : Détection du Neighbor Spoofing
                if target_phone:
                    target_digits = re.sub(r'\D', '', target_phone)
                    if len(target_digits) == 10:
                        target_digits = f"1{target_digits}"
                    target_e164 = f"+{target_digits}"
                    target_match = cls.NANP_REGEX.match(target_e164)
                    if target_match:
                        t_npa, t_nxx = target_match.group(1), target_match.group(2)
                        if npa == t_npa and nxx == t_nxx and line != target_match.group(3):
                            is_neighbor_spoof = True
                            if attestation_clean != 'A':
                                score += 55
                                category = 'neighbor_spoof'
                                is_unassigned_suspect = True
                                anomalies.append(f"Usurpation de proximité (Neighbor Spoofing) : même indicatif ({npa}) et central ({nxx}) que votre ligne.")

                # Analyse spectrale & arithmétique avancée
                try:
                    from ..ai_engine import ShannonEntropyAnalyzer, ArithmeticSequenceAnalyzer
                    entropy_res = ShannonEntropyAnalyzer.evaluate_entropy_risk(e164)
                    if entropy_res.get('is_synthetic', False):
                        score += 35
                        anomalies.append(entropy_res['description'])
                    seq_res = ArithmeticSequenceAnalyzer.evaluate_sequences(e164)
                    if seq_res.get('has_pattern', False):
                        score += 45
                        anomalies.append(seq_res['description'])
                except Exception:
                    pass

            else:
                if not (len(digits) >= 8 and not digits.startswith('1')):
                    score += 65
                    is_impossible_routing = True
                    anomalies.append("Format téléphonique invalide ou longueur hors norme télécom internationale.")

        # 2. Évaluation de l'Attestation STIR/SHAKEN
        if attestation_clean == 'A':
            score = max(0, score - 40)
            is_unassigned_suspect = False
        elif attestation_clean == 'B':
            score += 15
            anomalies.append("Attestation STIR/SHAKEN niveau B : Propriété du numéro non certifiée par l'opérateur.")
        elif attestation_clean == 'C':
            score += 55
            is_unassigned_suspect = True
            if category == 'unverified':
                category = 'unverified_voip'
            anomalies.append("Attestation STIR/SHAKEN niveau C : Passerelle VoIP non sécurisée / Appel non authentifié.")

        calculated_score = min(100, max(0, score))
        is_spam = calculated_score >= 50 or is_impossible_routing or is_unassigned_suspect

        if calculated_score >= 80:
            reputation_status = 'confirmed_threat'
        elif calculated_score >= 50 or is_unassigned_suspect or is_neighbor_spoof:
            reputation_status = 'suspected_spoof'
        elif attestation_clean == 'A' and calculated_score <= 20:
            reputation_status = 'verified_safe'
        else:
            reputation_status = 'unverified'

        if calculated_score <= 25:
            action_recommendation = 'ALLOW'
        elif calculated_score <= 49:
            action_recommendation = 'INFORM'
        elif calculated_score <= 79:
            action_recommendation = 'SCREEN'
        else:
            action_recommendation = 'BLOCK'

        return {
            'calculated_score': calculated_score,
            'is_spam': is_spam,
            'reputation_status': reputation_status,
            'action_recommendation': action_recommendation,
            'is_unassigned_suspect': is_unassigned_suspect,
            'is_neighbor_spoof': is_neighbor_spoof,
            'is_impossible_routing': is_impossible_routing,
            'category': category if is_spam else None,
            'anomalies': anomalies,
            'attestation': attestation_clean,
        }
