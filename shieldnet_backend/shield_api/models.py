import uuid
from django.db import models
from django.core.validators import RegexValidator
from django.contrib.auth.models import User

sha256_validator = RegexValidator(
    regex=r'^[a-fA-F0-9]{64}$',
    message="L'empreinte phone_hash doit être un hash SHA-256 hexadécimal valide de 64 caractères."
)

class CategoryChoices(models.TextChoices):
    FRAUD = 'fraud', 'Fraude / Arnaque'
    TELEMARKETING = 'telemarketing', 'Démarchage commercial'
    FINANCIAL_SCAM = 'financial_scam', 'Arnaque financière'
    PHISHING = 'phishing', 'Hameçonnage / Phishing'
    ROBOCALL = 'robocall', 'Appel automatisé / Robocall'
    OTHER = 'other', 'Autre nuisance'

class BlacklistedNumber(models.Model):
    """
    Représente un numéro dans la liste noire globale collaborative.
    """
    phone_hash = models.CharField(
        max_length=64,
        unique=True,
        db_index=True,
        validators=[sha256_validator],
        help_text="Empreinte SHA-256 anonymisée du numéro de téléphone"
    )
    masked_number = models.CharField(
        max_length=30,
        blank=True,
        null=True,
        help_text="Numéro partiellement masqué pour affichage admin (ex: +1 819 *** **67)"
    )
    category = models.CharField(
        max_length=30,
        choices=CategoryChoices.choices,
        default=CategoryChoices.FRAUD
    )
    risk_score = models.IntegerField(
        default=0,
        help_text="Score de réputation calculé de 0 (faible) à 100 (extrême)"
    )
    reports_count = models.IntegerField(
        default=1,
        help_text="Nombre total de signalements croisés"
    )
    is_blocked = models.BooleanField(
        default=True,
        help_text="Indique si le numéro est actif dans la liste noire diffusée au mobile"
    )
    is_whitelisted = models.BooleanField(
        default=False,
        help_text="Indique si le numéro a été blanchi / approuvé (faux positif résolu)"
    )
    whitelist_reason = models.CharField(
        max_length=50,
        blank=True,
        null=True,
        default='',
        help_text="Origine de la décision de blanchiment : 'auto_consensus', 'manual_admin', etc."
    )
    safe_reports_count = models.IntegerField(
        default=0,
        help_text="Nombre total d'avis favorables ou contestations de faux positif soumis"
    )
    consensus_score = models.FloatField(
        default=0.0,
        help_text="Score de consensualité légitime calculé de 0.0 (100% spam) à 1.0 (100% légitime)"
    )
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = "Numéro Indésirable"
        verbose_name_plural = "Liste Noire Globale"
        ordering = ['-risk_score', '-reports_count']
        indexes = [
            models.Index(fields=['is_blocked', 'is_whitelisted', 'risk_score'], name='idx_bl_active_filter'),
            models.Index(fields=['updated_at'], name='idx_bl_updated_at'),
            models.Index(fields=['phone_hash', 'is_blocked'], name='idx_bl_hash_blocked'),
        ]

    def __str__(self):
        return f"{self.masked_number or self.phone_hash[:12]} (Score: {self.risk_score})"

class SpamReport(models.Model):
    """
    Représente un signalement individuel soumis par un utilisateur mobile.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    reporter = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='spam_reports'
    )
    phone_hash = models.CharField(
        max_length=64,
        db_index=True,
        validators=[sha256_validator],
        help_text="Empreinte SHA-256 du numéro signalé"
    )
    category = models.CharField(max_length=30, choices=CategoryChoices.choices)
    comment = models.TextField(blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = "Signalement utilisateur"
        verbose_name_plural = "Signalements communautaires"
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['phone_hash', 'created_at'], name='idx_spam_hash_created'),
            models.Index(fields=['category', 'created_at'], name='idx_spam_cat_created'),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=['reporter', 'phone_hash'],
                condition=models.Q(reporter__isnull=False),
                name='unique_reporter_spam_report_per_hash',
            )
        ]

    def __str__(self):
        return f"Signalement {self.category} -> {self.phone_hash[:10]}"

class SafeReasonChoices(models.TextChoices):
    LEGITIMATE_SERVICE = 'service', 'Service légitime / Entreprise certifiée'
    PERSONAL_CONTACT = 'personal', 'Contact personnel / Famille / Ami'
    DELIVERY = 'delivery', 'Service de livraison / Transport'
    MEDICAL = 'medical', 'Santé / Cabinet médical / Urgence'
    MISTAKE = 'mistake', 'Erreur de signalement préalable'
    OTHER = 'other', 'Autre usage légitime'

class SafeReport(models.Model):
    """
    Représente un avis favorable ou une contestation de blocage émise par un utilisateur.
    Brique fondamentale du mécanisme de consensualité pour la détection automatique des faux positifs.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    reporter = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='safe_reports'
    )
    phone_hash = models.CharField(
        max_length=64,
        db_index=True,
        validators=[sha256_validator],
        help_text="Empreinte SHA-256 du numéro contesté"
    )
    reason = models.CharField(
        max_length=30,
        choices=SafeReasonChoices.choices,
        default=SafeReasonChoices.LEGITIMATE_SERVICE
    )
    comment = models.TextField(blank=True, null=True)
    ip_address = models.GenericIPAddressField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = "Avis de légitimité"
        verbose_name_plural = "Avis de légitimité (Consensualité)"
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['phone_hash', 'created_at'], name='idx_safe_hash_created'),
            models.Index(fields=['reason', 'created_at'], name='idx_safe_reason_created'),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=['reporter', 'phone_hash'],
                condition=models.Q(reporter__isnull=False),
                name='unique_reporter_safe_report_per_hash',
            )
        ]

    def __str__(self):
        return f"Avis légitime {self.reason} -> {self.phone_hash[:10]}"


class AuditLogAction(models.TextChoices):
    APPROVE_BLOCK = 'APPROVE_BLOCK', 'Approuver et Bloquer'
    WHITELIST_UNBLOCK = 'WHITELIST_UNBLOCK', 'Débloquer et Blanchir'
    MANUAL_ADD = 'MANUAL_ADD', 'Ajout Manuel'
    DELETE_NUMBER = 'DELETE_NUMBER', 'Suppression de la Liste Noire'
    DELETE_REPORT = 'DELETE_REPORT', 'Suppression de Signalement'
    PURGE_DATABASE = 'PURGE_DATABASE', 'Purge de la Base'
    PASSWORD_CHANGE = 'PASSWORD_CHANGE', 'Changement de Mot de Passe'
    HONEYPOT_TRIGGERED = 'HONEYPOT_TRIGGERED', 'Honeypot Déclenché'
    AI_PROPOSAL_APPROVED = 'AI_PROPOSAL_APPROVED', 'Approbation Décision IA'
    AI_PROPOSAL_REJECTED = 'AI_PROPOSAL_REJECTED', 'Rejet Décision IA'
    IMMUNITY_REGISTERED = 'IMMUNITY_REGISTERED', 'Enregistrement Immunité'
    ADMIN_LOGIN_SUCCESS = 'ADMIN_LOGIN_SUCCESS', 'Connexion Admin Réussie'
    ADMIN_LOGIN_LOCKED = 'ADMIN_LOGIN_LOCKED', 'Verrouillage Force Brute Admin'
    ADMIN_2FA_ENABLED = 'ADMIN_2FA_ENABLED', 'Activation 2FA Admin'
    ADMIN_2FA_DISABLED = 'ADMIN_2FA_DISABLED', 'Désactivation 2FA Admin'
    ADMIN_SESSION_REVOKED = 'ADMIN_SESSION_REVOKED', 'Révocation Session Admin'
    ADMIN_IP_DENIED = 'ADMIN_IP_DENIED', 'Accès Admin Bloqué (IP non autorisée)'
    SUPPORT_PAYMENT_VERIFIED = 'SUPPORT_PAYMENT_VERIFIED', 'Contribution Soutien Vérifiée'

class AuditLog(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.ForeignKey(User, on_delete=models.SET_NULL, null=True, blank=True, related_name='audit_logs')
    action = models.CharField(max_length=40, choices=AuditLogAction.choices)
    details = models.TextField(blank=True, default='')
    target_hash = models.CharField(max_length=64, blank=True, default='')
    source = models.CharField(max_length=20, default='MOBILE_ADMIN')  # 'WEB_ADMIN' ou 'MOBILE_ADMIN'
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = "Journal d'Audit"
        verbose_name_plural = "Journaux d'Audit"
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['action', 'created_at'], name='idx_audit_action_created'),
            models.Index(fields=['target_hash', 'created_at'], name='idx_audit_hash_created'),
        ]

    def __str__(self):
        return f"[{self.source}] {self.action} par {self.user or 'Système'} ({self.created_at.strftime('%Y-%m-%d %H:%M')})"

    def save(self, *args, **kwargs):
        # Immuabilité WORM (Write Once, Read Many) : Interdiction formelle d'altérer un journal existant
        if self.pk and not self._state.adding and AuditLog.objects.filter(pk=self.pk).exists():
            raise PermissionError("WORM Violation: Un enregistrement du journal d'audit est strictement immuable.")
        super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        # Immuabilité WORM : Interdiction formelle de supprimer un enregistrement d'audit
        raise PermissionError("WORM Violation: La suppression d'un journal d'audit est formellement interdite.")


class CountryChoices(models.TextChoices):
    CANADA = 'CA', 'Canada'
    USA = 'US', 'États-Unis'

class UserProfile(models.Model):
    """
    Profil régional et juridictionnel étendu associé à un compte utilisateur.
    Permet d'appliquer les réglementations locales (Loi 25 QC, CRTC, TCPA FCC)
    et de localiser les utilisateurs dans les interfaces d'administration Web et Mobile.
    """
    user = models.OneToOneField(User, on_delete=models.CASCADE, related_name='profile')
    country = models.CharField(
        max_length=2,
        choices=CountryChoices.choices,
        default=CountryChoices.CANADA,
        db_index=True,
        help_text="Pays de résidence de l'utilisateur (CA: Canada, US: États-Unis)"
    )
    province_or_state = models.CharField(
        max_length=50,
        default='QC',
        db_index=True,
        help_text="Province/Territoire canadien (ex: QC, ON) ou État américain (ex: NY, CA)"
    )
    two_factor_secret = models.CharField(
        max_length=255,
        blank=True,
        default='',
        help_text="Secret partagé TOTP chiffré au repos (Fernet / RFC 6238) pour la double authentification"
    )
    is_two_factor_enabled = models.BooleanField(
        default=False,
        db_index=True,
        help_text="Indique si la double authentification (2FA TOTP) est active sur ce compte"
    )
    two_factor_backup_codes = models.JSONField(
        default=list,
        blank=True,
        help_text="Liste des hashs de codes de secours à usage unique (CSPRNG)"
    )
    auth_provider = models.CharField(
        max_length=20,
        default='email',
        db_index=True,
        help_text="Fournisseur d'authentification primaire ('email', 'google', 'apple')"
    )
    is_password_set = models.BooleanField(
        default=True,
        db_index=True,
        help_text="Indique si l'utilisateur a défini un mot de passe autonome"
    )
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    def enable_two_factor(self, secret: str, hashed_backup_codes: list):
        from .totp import encrypt_totp_secret
        self.two_factor_secret = encrypt_totp_secret(secret)
        self.two_factor_backup_codes = hashed_backup_codes
        self.is_two_factor_enabled = True
        self.save(update_fields=['two_factor_secret', 'two_factor_backup_codes', 'is_two_factor_enabled', 'updated_at'])

    def disable_two_factor(self):
        self.two_factor_secret = ''
        self.two_factor_backup_codes = []
        self.is_two_factor_enabled = False
        self.save(update_fields=['two_factor_secret', 'two_factor_backup_codes', 'is_two_factor_enabled', 'updated_at'])

    class Meta:
        verbose_name = "Profil Régional Utilisateur"
        verbose_name_plural = "Profils Régionaux Utilisateurs"
        indexes = [
            models.Index(fields=['country', 'province_or_state'], name='idx_profile_region'),
        ]

    def __str__(self):
        country_display = "Canada (CA)" if self.country == 'CA' else "États-Unis (US)"
        return f"{self.user.username} [{country_display} - {self.province_or_state}]"


from django.db.models.signals import post_save
from django.dispatch import receiver

@receiver(post_save, sender=User)
def create_or_update_user_profile(sender, instance, created, **kwargs):
    """
    Garantit que chaque utilisateur Django dispose systématiquement
    d'un profil régional UserProfile associé dès sa création.
    """
    if created:
        UserProfile.objects.get_or_create(user=instance)
    else:
        if hasattr(instance, 'profile'):
            instance.profile.save()


# =========================================================================
# REGISTRE D'IMMUNITÉ INSTITUTIONNELLE & PROPOSITIONS DÉCISIONNELLES IA
# =========================================================================

class InstitutionCategoryChoices(models.TextChoices):
    HEALTH_HOSPITAL = 'health', 'Santé / Hôpitaux / Cliniques / 811'
    EMERGENCY_SECURITY = 'emergency', 'Urgence / Police / Pompiers / 911'
    EDUCATION_SCHOOL = 'education', 'Éducation / Écoles / Universités'
    PUBLIC_SERVICE = 'public_service', 'Services Publics / Ville / 311'
    FINANCIAL_FRAUD_ALERT = 'financial_alert', 'Alerte Fraude Bancaire / 2FA'


class ImmuneNumberRegistry(models.Model):
    """
    Registre d'Immunité Institutionnelle et de Santé Publique.
    Tout numéro présent dans ce registre bénéficie d'une immunité totale :
    il ne peut être bloqué automatiquement, éliminant les faux positifs critiques.
    """
    phone_hash = models.CharField(
        max_length=64,
        unique=True,
        db_index=True,
        validators=[sha256_validator],
        help_text="Empreinte SHA-256 anonymisée du numéro protégé"
    )
    institution_name = models.CharField(
        max_length=150,
        help_text="Nom officiel de l'établissement (ex: CHU Sainte-Justine, Info-Santé 811)"
    )
    category = models.CharField(
        max_length=30,
        choices=InstitutionCategoryChoices.choices,
        default=InstitutionCategoryChoices.HEALTH_HOSPITAL
    )
    masked_number = models.CharField(
        max_length=30,
        blank=True,
        null=True,
        help_text="Numéro masqué pour affichage de supervision"
    )
    notes = models.TextField(blank=True, default='')
    is_active = models.BooleanField(default=True, help_text="Immunité active")
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = "Registre d'Immunité Télécom"
        verbose_name_plural = "Registres d'Immunité (Santé & Urgences)"
        ordering = ['institution_name']
        indexes = [
            models.Index(fields=['phone_hash', 'is_active'], name='idx_immune_hash_active'),
        ]

    def __str__(self):
        return f"{self.institution_name} ({self.get_category_display()})"


class AIProposalActionChoices(models.TextChoices):
    BLOCK_PERMANENT = 'BLOCK_PERMANENT', 'Inscrire en Liste Noire (Bloquer)'
    WHITELIST_CONFIRMED = 'WHITELIST_CONFIRMED', 'Blanchir et Débloquer (Faux Positif)'
    IMMUNIZE_INSTITUTION = 'IMMUNIZE_INSTITUTION', 'Accorder l\'Immunité Institutionnelle'
    SUSPEND_MONITOR = 'SUSPEND_MONITOR', 'Maintenir sous Veille Active'


class AIRiskLevelChoices(models.TextChoices):
    GREEN = 'GREEN', 'Vert (Faible Risque - Autoriser)'
    YELLOW = 'YELLOW', 'Jaune (Risque Modéré - Informer)'
    ORANGE = 'ORANGE', 'Orange (Risque Élevé - Filtrer/Call Screen)'
    RED = 'RED', 'Rouge (Risque Critique - Rejet Immédiat)'


class AIProposalStatusChoices(models.TextChoices):
    PENDING = 'PENDING', 'En Attente de Validation Humaine'
    APPROVED = 'APPROVED', 'Approuvé par Opérateur SOC'
    REJECTED = 'REJECTED', 'Rejeté par Opérateur SOC'


class AIDecisionProposal(models.Model):
    """
    File d'arbitrage et de propositions décisionnelles par IA (Human-in-the-Loop).
    L'IA analyse les signaux faibles, l'usurpation et le snowshoeing, formule une recommandation
    argumentée, et attend la validation souveraine d'un opérateur humain.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    phone_hash = models.CharField(max_length=64, db_index=True, validators=[sha256_validator])
    masked_number = models.CharField(max_length=30, blank=True, null=True)
    proposed_action = models.CharField(max_length=30, choices=AIProposalActionChoices.choices)
    confidence_score = models.FloatField(default=0.0, help_text="Confiance du modèle IA de 0.0 à 1.0")
    risk_level = models.CharField(max_length=10, choices=AIRiskLevelChoices.choices, default=AIRiskLevelChoices.YELLOW)
    reasoning_fr = models.TextField(help_text="Explication pédagogique en français pour l'opérateur")
    detected_patterns = models.JSONField(default=list, help_text="Liste des anomalies et motifs détectés")
    status = models.CharField(max_length=20, choices=AIProposalStatusChoices.choices, default=AIProposalStatusChoices.PENDING, db_index=True)
    reviewed_by = models.ForeignKey(User, on_delete=models.SET_NULL, null=True, blank=True, related_name='reviewed_proposals')
    reviewed_at = models.DateTimeField(null=True, blank=True)
    review_notes = models.TextField(blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = "Recommandation Décisionnelle IA"
        verbose_name_plural = "Recommandations IA (Human-in-the-Loop)"
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['status', 'created_at'], name='idx_ai_prop_status_created'),
            models.Index(fields=['phone_hash', 'status'], name='idx_ai_prop_hash_status'),
        ]

    def __str__(self):
        return f"Proposition IA [{self.get_proposed_action_display()}] sur {self.phone_hash[:10]} ({round(self.confidence_score * 100)}%)"


class SupportTransaction(models.Model):
    """
    Registre immuable WORM des contributions volontaires vérifiées par Stripe (Apple Pay / Google Pay / Carte).
    Conforme PCI-DSS SAQ A : aucune donnée bancaire ni PII nominative stockée.
    Chaque entrée est scellée cryptographiquement par HMAC-SHA256 côté serveur (CWE-345)
    et protégée contre tout rejeu via les contraintes d'unicité stripe_event_id et stripe_session_id (CWE-294).
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    stripe_event_id = models.CharField(max_length=128, unique=True, db_index=True)
    stripe_session_id = models.CharField(max_length=128, unique=True, db_index=True)
    tier_id = models.CharField(max_length=32, db_index=True)
    amount_cents = models.PositiveIntegerField(help_text="Montant validé en cents")
    currency = models.CharField(max_length=8, default='CAD')
    payment_method = models.CharField(max_length=32, default='card')
    livemode = models.BooleanField(default=False)
    integrity_seal = models.CharField(
        max_length=64,
        validators=[sha256_validator],
        help_text="Scellement cryptographique HMAC-SHA256 calculé côté serveur",
    )
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        verbose_name = "Contribution Soutien Vérifiée"
        verbose_name_plural = "Contributions Soutien (Registre WORM)"
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['livemode', 'created_at'], name='idx_support_tx_live_created'),
        ]

    def __str__(self):
        return f"Soutien {self.amount_cents / 100:.2f} {self.currency} ({self.tier_id})"

    def save(self, *args, **kwargs):
        if self.pk and not self._state.adding and SupportTransaction.objects.filter(pk=self.pk).exists():
            raise PermissionError("WORM Violation: Une transaction vérifiée est strictement immuable.")
        super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise PermissionError("WORM Violation: La suppression d'une transaction vérifiée est formellement interdite.")


