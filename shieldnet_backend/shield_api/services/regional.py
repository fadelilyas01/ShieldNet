import re
from django.utils import timezone


class RegionalThreatIntelligenceService:
    """
    Détection et analyse des vagues d'attaques téléphoniques régionales (Spoofing ciblé par indicatif).
    """
    QUEBEC_AREA_CODES = {
        '514': 'Montréal Centre-Ville (QC)',
        '438': 'Grand Montréal & Rive-Sud (QC)',
        '263': 'Montréal Métropole (QC)',
        '450': 'Laval & Couronnes (QC)',
        '579': 'Laval, Laurentides & Lanaudière (QC)',
        '354': 'Montérégie & Couronne Sud (QC)',
        '418': 'Capitale-Nationale & Est (QC)',
        '581': 'Québec Métropole & Saguenay (QC)',
        '367': 'Québec / Est (QC)',
        '819': 'Outaouais / Gatineau / Laurentides (QC)',
        '873': 'Gatineau, Mauricie & Abitibi (QC)',
        '468': 'Mauricie & Centre-du-Québec (QC)',
    }

    AREA_CODE_PROVINCE = {
        '514': 'QC', '438': 'QC', '263': 'QC', '450': 'QC', '579': 'QC', '354': 'QC',
        '418': 'QC', '581': 'QC', '367': 'QC', '819': 'QC', '873': 'QC', '468': 'QC',
        '613': 'ON', '416': 'ON', '647': 'ON', '905': 'ON',
        '604': 'BC', '778': 'BC',
        '403': 'AB', '780': 'AB',
        '204': 'MB',
        '902': 'NS',
        '212': 'NY', '718': 'NY', '917': 'NY',
        '213': 'CA', '310': 'CA', '415': 'CA', '619': 'CA',
        '312': 'IL', '773': 'IL',
        '713': 'TX', '214': 'TX', '512': 'TX',
        '305': 'FL', '407': 'FL',
        '202': 'DC',
        '206': 'WA',
        '617': 'MA',
        '404': 'GA',
        '215': 'PA',
        '602': 'AZ',
    }

    REGION_NAMES = {
        # Canada (Québec)
        '514': 'Montréal Centre-Ville (QC)',
        '438': 'Grand Montréal & Rive-Sud (QC)',
        '263': 'Montréal Métropole (QC)',
        '450': 'Laval & Couronnes (QC)',
        '579': 'Laval, Laurentides & Lanaudière (QC)',
        '354': 'Montérégie & Couronne Sud (QC)',
        '418': 'Capitale-Nationale & Est (QC)',
        '581': 'Québec Métropole & Saguenay (QC)',
        '367': 'Québec / Est (QC)',
        '819': 'Outaouais / Gatineau / Laurentides (QC)',
        '873': 'Gatineau, Mauricie & Abitibi (QC)',
        '468': 'Mauricie & Centre-du-Québec (QC)',

        # Canada (Ontario, Ouest, Atlantique)
        '613': 'Ottawa / Est Ontarien (ON)',
        '416': 'Toronto Centre (ON)',
        '647': 'Grand Toronto (ON)',
        '905': 'GTA / Hamilton / Niagara (ON)',
        '604': 'Grand Vancouver (BC)',
        '778': 'Colombie-Britannique (BC)',
        '403': 'Calgary & Sud (AB)',
        '780': 'Edmonton & Nord (AB)',
        '204': 'Winnipeg / Manitoba (MB)',
        '902': 'Nouvelle-Écosse / Atlantique (NS/PE)',

        # États-Unis (Principaux pôles et indicatifs métropolitains)
        '212': 'New York City / Manhattan (NY)',
        '718': 'New York City / Brooklyn / Queens (NY)',
        '917': 'New York Métropole (NY)',
        '213': 'Los Angeles Centre (CA)',
        '310': 'Los Angeles Ouest / Beverly Hills (CA)',
        '415': 'San Francisco / Bay Area (CA)',
        '619': 'San Diego (CA)',
        '312': 'Chicago Centre (IL)',
        '773': 'Chicago Métropole (IL)',
        '713': 'Houston (TX)',
        '214': 'Dallas / Fort Worth (TX)',
        '512': 'Austin (TX)',
        '305': 'Miami / Florida Keys (FL)',
        '407': 'Orlando / Floride Centrale (FL)',
        '202': 'Washington D.C. (District fédéral)',
        '206': 'Seattle / Washington (WA)',
        '617': 'Boston / Massachusetts (MA)',
        '404': 'Atlanta / Géorgie (GA)',
        '215': 'Philadelphie (PA)',
        '602': 'Phoenix / Arizona (AZ)',
    }

    @classmethod
    def get_regional_threat_report(cls, province: str = None) -> dict:
        from shield_api.models import BlacklistedNumber
        
        numbers = BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False).exclude(masked_number__isnull=True)
        
        regional_stats = {}
        for num in numbers:
            masked = num.masked_number or ''
            clean_digits = re.sub(r'\D', '', masked)
            code = None
            if len(clean_digits) >= 4 and clean_digits.startswith('1'):
                candidate = clean_digits[1:4]
                if candidate in cls.REGION_NAMES:
                    code = candidate
            elif len(clean_digits) >= 3:
                candidate = clean_digits[:3]
                if candidate in cls.REGION_NAMES:
                    code = candidate

            if not code:
                pattern = r'\b(' + '|'.join(cls.REGION_NAMES.keys()) + r')\b'
                match = re.search(pattern, masked)
                code = match.group(1) if match else 'AUTRE'
                
            if code not in regional_stats:
                province_code = cls.AREA_CODE_PROVINCE.get(
                    code, 'QC' if '(QC)' in cls.REGION_NAMES.get(code, '') else ''
                )
                regional_stats[code] = {
                    'area_code': code,
                    'region_name': cls.REGION_NAMES.get(code, 'Région NANP (Canada / É-U)'),
                    'province': province_code,
                    'total_spams': 0,
                    'top_category': num.category,
                    'categories': {},
                    'max_risk_score': 0,
                }
                
            entry = regional_stats[code]
            entry['total_spams'] += num.reports_count
            entry['categories'][num.category] = entry['categories'].get(num.category, 0) + num.reports_count
            if num.risk_score > entry['max_risk_score']:
                entry['max_risk_score'] = num.risk_score
                
            result_list = []
        for code, data in regional_stats.items():
            top_cat = max(data['categories'], key=data['categories'].get) if data['categories'] else 'fraud'
            data['top_category'] = top_cat
            del data['categories']
            
            if data['total_spams'] >= 20 or data['max_risk_score'] >= 90:
                data['alert_level'] = 'CRITIQUE'
            elif data['total_spams'] >= 5 or data['max_risk_score'] >= 60:
                data['alert_level'] = 'ÉLEVÉ'
            else:
                data['alert_level'] = 'MODÉRÉ'
                
            result_list.append(data)
            
        if province:
            prov_clean = str(province).strip().upper()
            if prov_clean == 'QC':
                result_list = [
                    r for r in result_list
                    if r.get('area_code') in cls.QUEBEC_AREA_CODES
                    or r.get('province') == 'QC'
                    or '(QC)' in r.get('region_name', '')
                ]
            else:
                result_list = [
                    r for r in result_list
                    if r.get('province') == prov_clean
                    or f"({prov_clean})" in r.get('region_name', '').upper()
                ]

        result_list.sort(key=lambda x: x['total_spams'], reverse=True)
        
        return {
            'generated_at': timezone.now().isoformat(),
            'total_regions_tracked': len(result_list),
            'province_filter': province.strip().upper() if province else None,
            'regions': result_list,
        }


class RegionalComplianceService:
    """
    Service d'arbitrage et d'application des réglementations télécoms et de protection
    de la vie privée en fonction du pays (Canada / États-Unis) et de la province/état.
    Garantit l'application des normes :
      - Loi 25 du Québec (CA-QC)
      - LPRPDE / PIPEDA & LCAP / CASL (Reste du Canada)
      - TCPA & CCPA / CPRA (Californie US-CA)
      - TCPA & TRACED Act FCC / FTC (Reste des États-Unis)
    """

    CANADIAN_PROVINCES = {
        'QC': 'Québec',
        'ON': 'Ontario',
        'BC': 'Colombie-Britannique',
        'AB': 'Alberta',
        'MB': 'Manitoba',
        'SK': 'Saskatchewan',
        'NS': 'Nouvelle-Écosse',
        'NB': 'Nouveau-Brunswick',
        'NL': 'Terre-Neuve-et-Labrador',
        'PE': 'Île-du-Prince-Édouard',
        'NT': 'Territoires du Nord-Ouest',
        'YT': 'Yukon',
        'NU': 'Nunavut',
    }

    US_STATES = {
        'AL': 'Alabama', 'AK': 'Alaska', 'AZ': 'Arizona', 'AR': 'Arkansas',
        'CA': 'Californie (California)', 'CO': 'Colorado', 'CT': 'Connecticut',
        'DE': 'Delaware', 'FL': 'Floride (Florida)', 'GA': 'Géorgie (Georgia)',
        'HI': 'Hawaï (Hawaii)', 'ID': 'Idaho', 'IL': 'Illinois', 'IN': 'Indiana',
        'IA': 'Iowa', 'KS': 'Kansas', 'KY': 'Kentucky', 'LA': 'Louisiane (Louisiana)',
        'ME': 'Maine', 'MD': 'Maryland', 'MA': 'Massachusetts', 'MI': 'Michigan',
        'MN': 'Minnesota', 'MS': 'Mississippi', 'MO': 'Missouri', 'MT': 'Montana',
        'NE': 'Nebraska', 'NV': 'Nevada', 'NH': 'New Hampshire', 'NJ': 'New Jersey',
        'NM': 'Nouveau-Mexique', 'NY': 'New York', 'NC': 'Caroline du Nord',
        'ND': 'Dakota du Nord', 'OH': 'Ohio', 'OK': 'Oklahoma', 'OR': 'Oregon',
        'PA': 'Pennsylvanie', 'RI': 'Rhode Island', 'SC': 'Caroline du Sud',
        'SD': 'Dakota du Sud', 'TN': 'Tennessee', 'TX': 'Texas', 'UT': 'Utah',
        'VT': 'Vermont', 'VA': 'Virginie', 'WA': 'Washington', 'WV': 'Virginie-Occidentale',
        'WI': 'Wisconsin', 'WY': 'Wyoming', 'DC': 'District of Columbia',
    }

    @classmethod
    def get_available_regions(cls) -> dict:
        """Retourne l'arborescence complète des pays et provinces/états supportés."""
        return {
            'countries': [
                {
                    'code': 'CA',
                    'name': 'Canada',
                    'flag': '🇨🇦',
                    'subdivision_type': 'province',
                    'subdivision_label': 'Province ou Territoire',
                    'provinces': [
                        {'code': code, 'name': name}
                        for code, name in cls.CANADIAN_PROVINCES.items()
                    ],
                },
                {
                    'code': 'US',
                    'name': 'États-Unis',
                    'flag': '🇺🇸',
                    'subdivision_type': 'state',
                    'subdivision_label': 'État américain (State)',
                    'states': [
                        {'code': code, 'name': name}
                        for code, name in cls.US_STATES.items()
                    ],
                },
            ]
        }

    @classmethod
    def normalize_region(cls, country: str, province_or_state: str) -> tuple[str, str]:
        c = (country or 'CA').strip().upper()
        if c not in ('CA', 'US'):
            c = 'CA'

        p = (province_or_state or '').strip().upper()
        if c == 'CA':
            if p not in cls.CANADIAN_PROVINCES:
                for code, name in cls.CANADIAN_PROVINCES.items():
                    if p in name.upper() or name.upper() in p:
                        p = code
                        break
                else:
                    p = 'QC'
        else:
            if p not in cls.US_STATES:
                for code, name in cls.US_STATES.items():
                    if p in name.upper() or name.upper() in p:
                        p = code
                        break
                else:
                    p = 'NY'

        return c, p

    @classmethod
    def get_compliance_for_region(cls, country: str, province_or_state: str) -> dict:
        """
        Détermine et applique les normes juridiques et réglementaires appropriées
        selon la combinaison Pays / Province / État.
        """
        c, p = cls.normalize_region(country, province_or_state)

        if c == 'CA' and p == 'QC':
            return {
                'country': 'CA',
                'country_name': 'Canada',
                'country_flag': '🇨🇦',
                'province_or_state': 'QC',
                'province_name': cls.CANADIAN_PROVINCES.get('QC', 'Québec'),
                'norm_key': 'LOI_25_QC',
                'norm_name': 'Loi 25 du Québec',
                'legal_framework': "Loi sur la protection des renseignements personnels dans le secteur privé (Loi 25 du Québec)",
                'regulator': "Commission d'accès à l'information du Québec (CAI) & CRTC",
                'description': "Protection stricte sous la Loi 25 québécoise : chiffrement HMAC-SHA256, zéro transmission de carnet de contacts, consentement exprès et purge de rétention sous 30 jours.",
                'data_retention_days': 30,
                'strict_consent_required': True,
                'telecom_standard': 'CRTC Décision 2019-403 & STIR/SHAKEN',
                'principles': [
                    "Confidentialité par défaut dès la conception (Privacy by Design)",
                    "Zéro indexation ni extraction du carnet d'adresses personnel",
                    "Empreintes cryptographiques locales HMAC-SHA256 avec sel",
                    "Droit d'accès, d'effacement et de portabilité des données",
                    "Purge automatisée des journaux d'audit et signalements sous 30 jours",
                ],
                'emergency_numbers': [
                    {'number': '911', 'label': 'Urgences vitales (Police, Pompiers, Ambulance)', 'immune': True},
                    {'number': '811', 'label': 'Info-Santé & Info-Social Québec', 'immune': True},
                    {'number': '988', 'label': 'Ligne de crise de suicide canadienne', 'immune': True},
                    {'number': '211', 'label': 'Services communautaires et sociaux', 'immune': True},
                ],
            }

        elif c == 'CA':
            prov_name = cls.CANADIAN_PROVINCES.get(p, p)
            return {
                'country': 'CA',
                'country_name': 'Canada',
                'country_flag': '🇨🇦',
                'province_or_state': p,
                'province_name': prov_name,
                'norm_key': 'PIPEDA_CASL_CRTC',
                'norm_name': f'LPRPDE / PIPEDA & LCAP ({prov_name})',
                'legal_framework': "Loi sur la protection des renseignements personnels et les documents électroniques (LPRPDE / PIPEDA) & Loi canadienne anti-pourriel (LCAP)",
                'regulator': "Commissariat à la protection de la vie privée du Canada (CPVP) & CRTC",
                'description': f"Conformité fédérale canadienne pour {prov_name} : protection de la vie privée LPRPDE, filtrage télécom validé CRTC et signalement au Centre antifraude du Canada.",
                'data_retention_days': 60,
                'strict_consent_required': True,
                'telecom_standard': 'CRTC 2019-403 / STIR-SHAKEN Canada',
                'principles': [
                    "Protection et traitement transparent selon la norme fédérale LPRPDE",
                    "Filtrage télécom conforme aux directives du CRTC",
                    "Consentement préalable pour le filtrage et l'analyse de pourriels",
                    "Signalement d'abus coordonné avec le Centre antifraude du Canada",
                ],
                'emergency_numbers': [
                    {'number': '911', 'label': 'Services d\'urgence', 'immune': True},
                    {'number': '811', 'label': 'Ligne d\'information santé provinciale', 'immune': True},
                    {'number': '988', 'label': 'Ligne de crise de suicide', 'immune': True},
                    {'number': '211', 'label': 'Ressources communautaires et d\'aide sociale', 'immune': True},
                ],
            }

        elif c == 'US' and p == 'CA':
            return {
                'country': 'US',
                'country_name': 'États-Unis',
                'country_flag': '🇺🇸',
                'province_or_state': 'CA',
                'province_name': 'Californie (California)',
                'norm_key': 'TCPA_CCPA_CALIFORNIA',
                'norm_name': 'TCPA & CCPA / CPRA (Californie)',
                'legal_framework': "Telephone Consumer Protection Act (47 U.S.C. § 227) & California Consumer Privacy Act (CCPA / CPRA)",
                'regulator': "California Privacy Protection Agency (CPPA), FCC & FTC",
                'description': "Conformité de pointe en Californie : respect des droits CCPA (Do Not Sell/Share PII), filtrage vocal STIR/SHAKEN mandaté par la FCC et protection TCPA.",
                'data_retention_days': 45,
                'strict_consent_required': True,
                'telecom_standard': 'FCC Robocall Mitigation Database & STIR/SHAKEN',
                'principles': [
                    "Garantie 'Do Not Sell or Share My Personal Information' (CCPA/CPRA)",
                    "Filtrage préventif des robocalls selon le standard fédéral TCPA",
                    "Vérification des niveaux d'attestation opérateur FCC STIR/SHAKEN",
                    "Zéro profilage ni commercialisation des données d'appels",
                ],
                'emergency_numbers': [
                    {'number': '911', 'label': 'Emergency Services (Police / Fire / EMS)', 'immune': True},
                    {'number': '988', 'label': 'Suicide & Crisis Lifeline', 'immune': True},
                    {'number': '311', 'label': 'Non-Emergency City Services', 'immune': True},
                    {'number': '211', 'label': 'Essential Community & Health Services', 'immune': True},
                ],
            }

        else:
            state_name = cls.US_STATES.get(p, p)
            return {
                'country': 'US',
                'country_name': 'États-Unis',
                'country_flag': '🇺🇸',
                'province_or_state': p,
                'province_name': state_name,
                'norm_key': 'TCPA_TRACED_FCC',
                'norm_name': f'TCPA & TRACED Act ({p})',
                'legal_framework': "Telephone Consumer Protection Act (TCPA) & Pallone-Thune TRACED Act (Public Law 116-105)",
                'regulator': "Federal Communications Commission (FCC) & Federal Trade Commission (FTC)",
                'description': f"Réglementation télécom américaine pour l'État de {state_name} : interception anti-robocall TCPA, respect du National DNC Registry et authentification FCC.",
                'data_retention_days': 60,
                'strict_consent_required': False,
                'telecom_standard': 'FCC TRACED Act STIR/SHAKEN Mandate',
                'principles': [
                    "Interception des appels automatisés non sollicités (TCPA)",
                    "Vérification cryptographique STIR/SHAKEN (Attestations A/B/C)",
                    "Respect du registre fédéral National Do Not Call (DNC)",
                    "Traitement local sécurisé sans transfert de numéros de contacts",
                ],
                'emergency_numbers': [
                    {'number': '911', 'label': 'Emergency Services', 'immune': True},
                    {'number': '988', 'label': 'Suicide & Crisis Lifeline', 'immune': True},
                    {'number': '311', 'label': 'Non-Emergency Municipal Services', 'immune': True},
                    {'number': '211', 'label': 'Community Resources & Information', 'immune': True},
                ],
            }
