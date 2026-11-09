"""
ShieldNet Services Architecture (Modular Clean Architecture)
Module souverain découplé pour la logique métier, la détection de menaces,
la conformité réglementaire et l'arbitrage décisionnel IA.
"""

from .crypto_utils import (
    hash_phone_number,
    mask_phone_number,
    mask_email,
    get_canonical_email,
)
from .sanitizer import (
    DatabaseSanitizerService,
    AutomatedSpamVerifier,
)
from .spoof_detector import (
    UnassignedAndSpoofDetector,
)
from .consensus import (
    FalsePositiveConsensusService,
)
from .reputation import (
    ReputationService,
)
from .bloom_filter import (
    BloomFilterService,
)
from .regional import (
    RegionalThreatIntelligenceService,
    RegionalComplianceService,
)
from .immunity import (
    ImmunityService,
)
from .snowshoeing import (
    SnowshoeingClusterDetector,
)
from .ai_arbitrage import (
    AIArbitrageProposalEngine,
)
from .email_service import (
    ShieldNetEmailDispatcher,
)

__all__ = [
    'hash_phone_number',
    'mask_phone_number',
    'mask_email',
    'get_canonical_email',
    'DatabaseSanitizerService',
    'AutomatedSpamVerifier',
    'UnassignedAndSpoofDetector',
    'FalsePositiveConsensusService',
    'ReputationService',
    'BloomFilterService',
    'RegionalThreatIntelligenceService',
    'RegionalComplianceService',
    'ImmunityService',
    'SnowshoeingClusterDetector',
    'AIArbitrageProposalEngine',
    'ShieldNetEmailDispatcher',
]
