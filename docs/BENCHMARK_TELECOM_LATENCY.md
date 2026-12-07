# Rapport Scientifique de Banc d'Essais Télécom — ShieldNet

**Projet de Synthèse (Échéance : 11 décembre 2026)**  
**Objet :** Mesures de performance expérimentale, latence d'interception `onScreenCall` et optimisation de synchronisation réseau.

---

## 1. Contexte Expérimental & Objectifs

Dans une architecture de sécurité téléphonique mobile Android, le service système `CallScreeningService` intercepte les signaux d'appels entrants du réseau cellulaire. L'API Android impose un **délai maximal global de 5 secondes (`5 000 ms`)** avant de relâcher l'appel ; afin de ne pas retarder la sonnerie de manière perceptible, ShieldNet se fixe un **objectif d'ingénierie interne de `< 5,0 ms` (`5 000 µs`)** pour le cœur de décision local :
- Si le traitement dépassait le délai système de 5 secondes, le signal d'appel serait relâché sans filtrage par Android Telecom.
- Le banc d'essais a pour objectif de mesurer la distribution de latence ($p50$, $p90$, $p95$, $p99$), de vérifier la complexité en temps $O(1)$ et de valider l'impact de la synchronisation conditionnelle HTTP (ETag).

---

## 2. Tableau Récapitulatif des Mesures Expérimentales

| Métrique de Performance | Valeur Mesurée | Objectif Interne (Limite OS : 5 000 ms) | Marge sur Objectif |
| :--- | :---: | :---: | :---: |
| **Nombre d'appels synthétiques testés** | **1000 appels** | Échantillon représentatif ($N \ge 1000$) | Validé |
| **Taille de la base locale (Blacklist)** | **5000 numéros** | Standard métropolitain | Validé |
| **Latence médiane ($p50$)** | **7.30 µs (0.0073 ms)** | $< 5\,000$ µs | **> 99% d'avance** |
| **Latence au 90ᵉ percentile ($p90$)** | **9.80 µs (0.0098 ms)** | $< 5\,000$ µs | **> 98% d'avance** |
| **Latence au 95ᵉ percentile ($p95$)** | **10.10 µs (0.0101 ms)** | $< 5\,000$ µs | **> 97% d'avance** |
| **Latence au 99ᵉ percentile ($p99$)** | **13.02 µs (0.0130 ms)** | $< 5\,000$ µs | **> 95% d'avance** |
| **Latence maximale observée ($max$)** | **337.30 µs (0.3373 ms)** | $< 5\,000$ µs | **Conforme à 100%** |
| **Débit d'interception maximal** | **119,380 appels / sec** | Capacité temps-réel | Dépassement 1000x |
| **Hachage salé HMAC-SHA256 RFC 2104 ($p99$)** | **9.71 µs** | $< 100$ µs | Négligeable |
| **Économie bande passante (ETag 304)** | **100.0%** | Réduction trafic mobile | **0 octet transféré** |

---

## 3. Analyse & Interprétation des Résultats

1. **Conformité Temps-Réel :**  
   Avec une latence médiane de **7.30 µs** et un 99ᵉ percentile à **13.02 µs** en banc synthétique, le cœur de décision local s'exécute en **moins de 0.35 ms**, soit plus de **14 fois sous notre objectif interne de 5 ms** et plusieurs ordres de grandeur sous la limite OS Android de **5 secondes**.
2. **Double Étage de Filtrage (Filtre de Bloom + Hash Table) :**  
   Le filtre de Bloom probabiliste (8 Ko) permet d'éliminer immédiatement la quasi-totalité des appels légitimes en mémoire vive, sans sollicitation I/O sur le disque flash. L'index de recherche exact en temps constant $O(1)$ élimine les faux positifs résiduels.
3. **Optimisation ETag HTTP 304 (RFC 7232) :**  
   Grâce à la prise en charge de l'en-tête `If-None-Match`, un terminal mobile déjà synchronisé ne télécharge aucun octet lors des cycles de rafraîchissement d'arrière-plan, préservant ainsi l'autonomie de la batterie et réduisant les coûts de bande passante réseau.

---
*Rapport généré automatiquement par le banc d'essais `shieldnet_backend/scripts/benchmark_telecom_latency.py`.*
