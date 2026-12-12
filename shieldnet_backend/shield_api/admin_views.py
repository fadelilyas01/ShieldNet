import csv
import json
import logging
from collections import defaultdict
from django.http import JsonResponse, HttpResponse, Http404
from django.core.cache import cache
from django.shortcuts import render
from django.contrib.admin.views.decorators import staff_member_required
from django.views.decorators.http import require_POST, require_GET, require_http_methods
from django.utils import timezone
from .models import (
    BlacklistedNumber,
    SpamReport,
    SafeReport,
    AuditLog,
    AuditLogAction,
    AIDecisionProposal,
    AIProposalStatusChoices,
)
from .services import (
    hash_phone_number,
    mask_phone_number,
    AutomatedSpamVerifier,
    UnassignedAndSpoofDetector,
    AIArbitrageProposalEngine,
    FalsePositiveConsensusService,
    DatabaseSanitizerService,
)
from .ai_engine import ShieldNetAIEngine
from .throttles import get_client_ip
from .admin_security import throttle_operator_action

@staff_member_required
@require_http_methods(["GET", "POST"])
@throttle_operator_action(max_requests=60, window_seconds=60, prefix='sandbox_check')
def sandbox_check_view(request):
    """
    Testeur de numéro et analyse de réputation.
    Calcule l'empreinte HMAC-SHA256 et vérifie le statut dans la base de données.
    """
    if request.method == "POST":
        try:
            body = json.loads(request.body.decode('utf-8'))
            phone_number = body.get('phone_number', '').strip()
        except Exception:
            phone_number = request.POST.get('phone_number', '').strip()
    else:
        phone_number = request.GET.get('phone_number', '').strip()

    phone_number = phone_number[:32]
    if not phone_number:
        return JsonResponse({'error': 'Veuillez fournir un numéro de téléphone à analyser.'}, status=400)

    # Hachage cryptographique et masquage déterministe
    phone_hash = hash_phone_number(phone_number)
    masked = mask_phone_number(phone_number)

    # Évaluation algorithmique heuristique
    heuristic = AutomatedSpamVerifier.evaluate_number(phone_hash, phone_number)

    # Analyse du numéro (mots-clés, vélocité, faux-positifs)
    ai_diag = ShieldNetAIEngine.diagnose(phone_number=phone_number, phone_hash=phone_hash)

    # Recherche en base de données
    record = BlacklistedNumber.objects.filter(phone_hash=phone_hash).first()

    if record:
        status_label = "AUTORISÉ (DE CONFIANCE)" if record.is_whitelisted else ("BLOQUÉ" if record.is_blocked else "AUTORISÉ")
        return JsonResponse({
            'success': True,
            'phone_number': phone_number,
            'phone_hash': phone_hash,
            'masked_number': record.masked_number or masked,
            'exists_in_db': True,
            'is_blocked': record.is_blocked,
            'is_whitelisted': record.is_whitelisted,
            'whitelist_reason': record.whitelist_reason,
            'status': status_label,
            'risk_score': record.risk_score,
            'category': record.category,
            'category_display': record.get_category_display(),
            'reports_count': record.reports_count,
            'safe_reports_count': record.safe_reports_count,
            'consensus_score': round(record.consensus_score * 100, 1) if record.consensus_score else 0.0,
            'anomalies': heuristic.get('anomalies', []),
            'ai': ai_diag,
            'updated_at': record.updated_at.strftime('%d/%m/%Y %H:%M') if record.updated_at else '-',
        })
    else:
        eval_result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=phone_number,
        )
        if eval_result['is_spam'] or eval_result['is_unassigned_suspect']:
            status_label = "SUSPECT D'USURPATION (NON ATTRIBUÉ)"
        elif eval_result['reputation_status'] == 'verified_safe':
            status_label = "AUTORISÉ (DE CONFIANCE)"
        else:
            status_label = "INCONNU (NON RÉPERTORIÉ)"

        all_anomalies = list(dict.fromkeys(heuristic.get('anomalies', []) + eval_result.get('anomalies', [])))

        return JsonResponse({
            'success': True,
            'phone_number': phone_number,
            'phone_hash': phone_hash,
            'masked_number': masked,
            'exists_in_db': False,
            'is_blocked': eval_result['is_spam'],
            'is_whitelisted': False,
            'whitelist_reason': '',
            'status': status_label,
            'risk_score': eval_result['calculated_score'],
            'category': eval_result['category'] or 'unknown',
            'category_display': (eval_result['category'] or 'Non Répertorié').replace('_', ' ').title(),
            'reports_count': 0,
            'safe_reports_count': 0,
            'consensus_score': 0.0,
            'anomalies': all_anomalies,
            'ai': ai_diag,
            'updated_at': 'Jamais',
        })

@staff_member_required
@require_POST
@throttle_operator_action(max_requests=60, window_seconds=60, prefix='sandbox_action')
def sandbox_action_view(request):
    """
    Exécute une action directe de modération (bloquer ou blanchir) depuis le simulateur.
    Trace l'action dans le journal d'audit (AuditLog) avec attribution dynamique (WEB_ADMIN / WEB_MANAGER).
    """
    try:
        data = json.loads(request.body.decode('utf-8'))
    except Exception:
        data = request.POST

    phone_number = data.get('phone_number', '').strip()[:32]
    action = data.get('action', '').strip()  # 'block' ou 'whitelist'

    if not phone_number or action not in ['block', 'whitelist']:
        return JsonResponse({'error': 'Paramètres invalides (phone_number et action attendus).'}, status=400)

    phone_hash = hash_phone_number(phone_number)
    masked = mask_phone_number(phone_number)

    source = 'WEB_ADMIN' if request.user.is_superuser else 'WEB_MANAGER'
    role_label = 'admin' if request.user.is_superuser else 'gestionnaire'
    reason = 'manual_admin' if request.user.is_superuser else 'manual_manager'

    record, created = BlacklistedNumber.objects.get_or_create(
        phone_hash=phone_hash,
        defaults={'masked_number': masked, 'category': 'other'}
    )

    if action == 'block':
        record.is_blocked = True
        record.is_whitelisted = False
        record.whitelist_reason = ''
        record.risk_score = max(record.risk_score, 85)
        record.save()
        audit_action = AuditLogAction.MANUAL_ADD if created else AuditLogAction.APPROVE_BLOCK
        detail_msg = f"Numéro {masked} bloqué manuellement depuis le simulateur Web SOC (décision {role_label})."
    else:  # whitelist
        record.is_blocked = False
        record.is_whitelisted = True
        record.whitelist_reason = reason
        record.risk_score = 0
        record.save()
        audit_action = AuditLogAction.WHITELIST_UNBLOCK
        detail_msg = f"Numéro {masked} certifié conforme et autorisé depuis le simulateur Web SOC (décision {role_label})."

    # Enregistrement d'audit inaltérable avec attribution de rôle exacte (CWE-778)
    AuditLog.objects.create(
        user=request.user,
        action=audit_action,
        details=detail_msg,
        target_hash=phone_hash,
        source=source
    )

    return JsonResponse({
        'success': True,
        'message': detail_msg,
        'status': "BLOQUÉ" if record.is_blocked else "AUTORISÉ",
        'risk_score': record.risk_score,
        'is_blocked': record.is_blocked,
        'is_whitelisted': record.is_whitelisted,
    })

def sanitize_csv_cell(val) -> str:
    """
    Neutralise les injections de formules CSV (CWE-1236 / OWASP ASVS).
    Empêche l'exécution arbitraire de commandes dans Microsoft Excel / LibreOffice.
    """
    s = str(val) if val is not None else ''
    if s and s[0] in ('=', '+', '-', '@', '\t', '\r'):
        return f"'{s}"
    return s

@staff_member_required
@require_GET
@throttle_operator_action(max_requests=10, window_seconds=60, prefix='csv_export')
def export_blacklist_csv_view(request):
    """
    Exporte la liste noire intégrale en format CSV pour intégration dans les systèmes PBX / Asterisk.
    Sécurisé contre les injections de formules CSV (CWE-1236) et protégé contre le déni de service (CWE-770).
    """
    response = HttpResponse(content_type='text/csv; charset=utf-8')
    response['Content-Disposition'] = f'attachment; filename="shieldnet_blacklist_{timezone.now().strftime("%Y%m%d")}.csv"'
    
    # BOM UTF-8 pour ouverture directe parfaite dans Microsoft Excel
    response.write('\ufeff')
    writer = csv.writer(response)
    writer.writerow([
        'Empreinte SHA-256',
        'Numéro Masqué',
        'Catégorie',
        'Score de Risque (/100)',
        'Nombre de Signalements',
        'Avis Sûrs',
        'Taux de Consensus (%)',
        'Statut Bloqué',
        'Statut Autorisé',
        'Dernière Mise à Jour'
    ])

    for num in BlacklistedNumber.objects.all().order_by('-updated_at'):
        writer.writerow([
            sanitize_csv_cell(num.phone_hash),
            sanitize_csv_cell(num.masked_number or 'Inconnu'),
            sanitize_csv_cell(num.get_category_display()),
            num.risk_score,
            num.reports_count,
            num.safe_reports_count,
            round(num.consensus_score * 100, 1) if num.consensus_score else 0.0,
            'OUI' if num.is_blocked else 'NON',
            'OUI' if num.is_whitelisted else 'NON',
            num.updated_at.strftime('%Y-%m-%d %H:%M:%S') if num.updated_at else ''
        ])

    return response

@staff_member_required
@require_POST
@throttle_operator_action(max_requests=5, window_seconds=60, prefix='consensus_trigger')
def trigger_consensus_view(request):
    """
    Exécute un balayage de consensus anti-faux positifs à travers l'ensemble de la base.
    """
    rehabilitated_count = 0
    analyzed_count = 0

    source = 'WEB_ADMIN' if request.user.is_superuser else 'WEB_MANAGER'
    role_label = 'admin' if request.user.is_superuser else 'gestionnaire'

    candidates = BlacklistedNumber.objects.filter(safe_reports_count__gt=0)
    for cand in candidates:
        analyzed_count += 1
        if FalsePositiveConsensusService.apply_consensus_decision(cand.phone_hash):
            rehabilitated_count += 1

    AuditLog.objects.create(
        user=request.user,
        action=AuditLogAction.WHITELIST_UNBLOCK,
        details=f"Balayage d'auto-consensus exécuté ({role_label}) : {analyzed_count} numéros examinés, {rehabilitated_count} faux positifs réhabilités.",
        source=source
    )

    return JsonResponse({
        'success': True,
        'message': f"Balayage de consensus terminé : {analyzed_count} numéros analysés, {rehabilitated_count} faux positif(s) réhabilité(s) avec succès ({role_label}).",
        'analyzed': analyzed_count,
        'rehabilitated': rehabilitated_count,
    })

@staff_member_required
@require_POST
@throttle_operator_action(max_requests=3, window_seconds=300, prefix='purge_trigger')
def trigger_purge_view(request):
    """
    Purge les données de signalements orphelines et obsolètes de plus de 30 jours.
    Moindre privilège strict (CWE-269) : réservé exclusivement aux super-administrateurs système.
    """
    if not (request.user and request.user.is_active and request.user.is_superuser):
        return JsonResponse(
            {
                'error': 'Accès refusé : la purge de la base de données est strictement réservée aux super-administrateurs système (CWE-269).',
                'code': 'SUPERUSER_REQUIRED'
            },
            status=403
        )

    purged_count = DatabaseSanitizerService.purge_obsolete_and_unverified_junk()

    AuditLog.objects.create(
        user=request.user,
        action=AuditLogAction.PURGE_DATABASE,
        details=f"Purge automatique de maintenance exécutée par superuser : {purged_count} entrées de signalements obsolètes supprimées.",
        source='WEB_ADMIN'
    )

    return JsonResponse({
        'success': True,
        'message': f"Purge terminée avec succès : {purged_count} enregistrement(s) obsolète(s) supprimé(s).",
        'purged': purged_count,
    })

@staff_member_required
@require_POST
@throttle_operator_action(max_requests=60, window_seconds=60, prefix='triage_action')
def triage_action_view(request):
    """
    Exécute une action rapide de triage SOC sur un signalement en 1 clic :
    - 'escalate_block' : Force le blocage en liste noire avec score 95+
    - 'dismiss_safe' : Blanchit et réhabilite le numéro (faux positif avéré)
    - 'flag_watch' : Place le numéro sous surveillance heuristique
    """
    try:
        data = json.loads(request.body.decode('utf-8'))
    except Exception:
        data = request.POST

    report_id = data.get('report_id')
    action = data.get('action')

    if not report_id or action not in ['escalate_block', 'dismiss_safe', 'flag_watch']:
        return JsonResponse({'error': 'Paramètres report_id ou action invalides.'}, status=400)

    report = SpamReport.objects.filter(id=report_id).first()
    if not report:
        return JsonResponse({'error': f'Signalement {report_id} introuvable.'}, status=404)

    source = 'WEB_ADMIN' if request.user.is_superuser else 'WEB_MANAGER'
    role_label = 'admin' if request.user.is_superuser else 'gestionnaire'
    reason = 'manual_admin' if request.user.is_superuser else 'manual_manager'

    record, _ = BlacklistedNumber.objects.get_or_create(
        phone_hash=report.phone_hash,
        defaults={'category': report.category}
    )

    if action == 'escalate_block':
        record.is_blocked = True
        record.is_whitelisted = False
        record.whitelist_reason = ''
        record.risk_score = max(record.risk_score, 95)
        record.save()
        AIDecisionProposal.objects.filter(
            phone_hash=record.phone_hash,
            status=AIProposalStatusChoices.PENDING,
        ).update(
            status=AIProposalStatusChoices.APPROVED,
            reviewed_by=request.user,
            reviewed_at=timezone.now(),
            review_notes=f"Bloqué manuellement via l'interface de triage SOC par {role_label}.",
        )
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.APPROVE_BLOCK,
            details=f"Signalement {report.id} escaladé en blocage d'urgence ({record.masked_number or record.phone_hash[:12]}) par {role_label}.",
            target_hash=record.phone_hash,
            source=source
        )
        msg = f"Menace {record.masked_number or record.phone_hash[:10]} confirmée et bloquée sur tout le réseau."
    elif action == 'dismiss_safe':
        record.is_blocked = False
        record.is_whitelisted = True
        record.whitelist_reason = reason
        record.risk_score = 0
        record.save()
        AIDecisionProposal.objects.filter(
            phone_hash=record.phone_hash,
            status=AIProposalStatusChoices.PENDING,
        ).update(
            status=AIProposalStatusChoices.REJECTED,
            reviewed_by=request.user,
            reviewed_at=timezone.now(),
            review_notes=f"Blanchi et autorisé manuellement via l'interface de triage SOC par {role_label}.",
        )
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.WHITELIST_UNBLOCK,
            details=f"Signalement {report.id} réhabilité et autorisé (faux positif certifié par {role_label}).",
            target_hash=record.phone_hash,
            source=source
        )
        msg = f"Numéro {record.masked_number or record.phone_hash[:10]} autorisé et réhabilité avec succès."
    else:  # flag_watch
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.MANUAL_ADD,
            details=f"Signalement {report.id} placé sous surveillance accrue par {role_label}.",
            target_hash=record.phone_hash,
            source=source
        )
        msg = f"Numéro {record.masked_number or record.phone_hash[:10]} placé sous observation accrue."

    return JsonResponse({
        'success': True,
        'message': msg,
        'report_id': str(report_id),
        'action': action,
        'risk_score': record.risk_score,
        'is_blocked': record.is_blocked,
        'is_whitelisted': record.is_whitelisted,
    })

@staff_member_required
@require_GET
@throttle_operator_action(max_requests=120, window_seconds=60, prefix='telemetry_live')
def telemetry_live_view(request):
    """
    Flux de télémétrie en direct pour le mode salle de contrôle (Operations Room).
    Retourne les KPI, le score de résilience et le dernier événement d'interception.
    """
    from django.contrib.auth.models import User
    total_blocked = BlacklistedNumber.objects.filter(is_blocked=True).count()
    total_whitelisted = BlacklistedNumber.objects.filter(is_whitelisted=True).count()
    total_reports = SpamReport.objects.count()
    total_safe_reports = SafeReport.objects.count()
    total_users = User.objects.count()

    # Score de résilience cyber dynamique (0 - 100%)
    total_interceptions = total_blocked + total_whitelisted + total_reports
    resilience_score = 98.6
    if total_interceptions > 0:
        clean_ratio = (total_blocked + total_whitelisted) / (total_interceptions + 1)
        resilience_score = round(min(99.8, max(85.0, 92.0 + (clean_ratio * 7.5))), 1)

    latest_audit = AuditLog.objects.order_by('-created_at').first()
    latest_event = "Système nominal — Surveillance active des flux VoIP & GSM"
    if latest_audit:
        latest_event = f"{latest_audit.get_action_display()} : {latest_audit.details}"

    return JsonResponse({
        'kpi_blocked': total_blocked,
        'kpi_whitelisted': total_whitelisted,
        'kpi_reports': total_reports,
        'kpi_safe_reports': total_safe_reports,
        'kpi_users': total_users,
        'resilience_score': resilience_score,
        'latest_event': latest_event,
        'timestamp': timezone.now().strftime('%H:%M:%S'),
    })

@staff_member_required
@require_GET
@throttle_operator_action(max_requests=15, window_seconds=60, prefix='executive_report')
def executive_report_view(request):
    """
    Génère un rapport exécutif prêt pour impression / PDF A4
    (Threat Intelligence Executive Briefing) pour la direction et l'évaluation universitaire.
    """
    from django.contrib.auth.models import User
    from django.db.models import Count

    total_blocked = BlacklistedNumber.objects.filter(is_blocked=True).count()
    total_whitelisted = BlacklistedNumber.objects.filter(is_whitelisted=True).count()
    total_reports = SpamReport.objects.count()
    total_safe_reports = SafeReport.objects.count()
    total_users = User.objects.count()

    total_decided = total_blocked + total_whitelisted
    consensus_pct = round((total_whitelisted / total_decided * 100), 1) if total_decided > 0 else 100.0
    resilience_score = round(min(99.8, max(88.0, 92.0 + (consensus_pct * 0.07))), 1)

    categories_counts = list(BlacklistedNumber.objects.values('category').annotate(count=Count('category')).order_by('-count'))
    top_threats = BlacklistedNumber.objects.order_by('-risk_score', '-reports_count')[:10]
    recent_audits = AuditLog.objects.select_related('user').order_by('-created_at')[:8]

    context = {
        'generated_at': timezone.now(),
        'admin_user': request.user,
        'kpi_blocked': total_blocked,
        'kpi_whitelisted': total_whitelisted,
        'kpi_reports': total_reports,
        'kpi_safe_reports': total_safe_reports,
        'kpi_users': total_users,
        'consensus_pct': consensus_pct,
        'resilience_score': resilience_score,
        'categories_counts': categories_counts,
        'top_threats': top_threats,
        'recent_audits': recent_audits,
    }
    return render(request, 'admin/executive_report.html', context)

@staff_member_required
@require_GET
def admin_triage_dashboard_view(request):
    """
    Page dédiée plein écran pour le Centre de Triage SOC.
    Permet à l'opérateur d'examiner et de traiter tous les signalements de spams
    avec filtres par catégorie, recherche et actions rapides AJAX.
    """
    from django.core.paginator import Paginator

    category_filter = request.GET.get('category', '').strip()
    search_query = request.GET.get('q', '').strip()

    reports_qs = SpamReport.objects.select_related('reporter').order_by('-created_at')

    if category_filter:
        reports_qs = reports_qs.filter(category=category_filter)
    if search_query:
        reports_qs = reports_qs.filter(phone_hash__icontains=search_query)

    paginator = Paginator(reports_qs, 20)
    page_number = request.GET.get('page', 1)
    page_obj = paginator.get_page(page_number)

    phone_hashes = list({r.phone_hash for r in page_obj})
    # Préchargement groupé (évite les requêtes N+1 par signalement)
    existing_records = {}
    for b in BlacklistedNumber.objects.filter(phone_hash__in=phone_hashes).order_by('-risk_score', '-reports_count'):
        existing_records.setdefault(b.phone_hash, b)

    spam_by_hash = defaultdict(list)
    for s in SpamReport.objects.filter(phone_hash__in=phone_hashes).order_by('-created_at'):
        spam_by_hash[s.phone_hash].append(s)

    safe_by_hash = defaultdict(list)
    for s in SafeReport.objects.filter(phone_hash__in=phone_hashes).order_by('-created_at'):
        safe_by_hash[s.phone_hash].append(s)

    hashes_with_proposal = set(
        AIDecisionProposal.objects.filter(phone_hash__in=phone_hashes).values_list('phone_hash', flat=True)
    )

    triage_items = []
    for r in page_obj:
        rec = existing_records.get(r.phone_hash)
        ai_diag = ShieldNetAIEngine.diagnose(
            phone_number=rec.masked_number if rec and rec.masked_number else '',
            phone_hash=r.phone_hash,
            number_obj=rec,
            spam_reports=spam_by_hash.get(r.phone_hash, []),
            safe_reports=safe_by_hash.get(r.phone_hash, []),
        )
        triage_items.append({
            'report': r,
            'record': rec,
            'is_blocked': rec.is_blocked if rec else False,
            'is_whitelisted': rec.is_whitelisted if rec else False,
            'risk_score': rec.risk_score if rec else 0,
            'ai': ai_diag,
        })
        # Auto-génération de proposition décisionnelle IA uniquement si aucune proposition n'existe déjà (ni en attente, ni déjà arbitrée)
        if r.phone_hash not in hashes_with_proposal:
            AIArbitrageProposalEngine.analyze_and_propose(
                phone_hash=r.phone_hash,
                raw_number=rec.masked_number if rec and rec.masked_number else None,
            )
            hashes_with_proposal.add(r.phone_hash)

    pending_ai_proposals = AIDecisionProposal.objects.filter(status='PENDING').select_related('reviewed_by').order_by('-confidence_score')[:10]
    total_pending = SpamReport.objects.count()
    total_blocked = BlacklistedNumber.objects.filter(is_blocked=True).count()
    total_whitelisted = BlacklistedNumber.objects.filter(is_whitelisted=True).count()

    from django.contrib import admin as django_admin
    context = {
        **django_admin.site.each_context(request),
        'title': 'Centre de Triage SOC des Signalements',
        'triage_items': triage_items,
        'pending_ai_proposals': pending_ai_proposals,
        'page_obj': page_obj,
        'category_filter': category_filter,
        'search_query': search_query,
        'total_pending': total_pending,
        'total_blocked': total_blocked,
        'total_whitelisted': total_whitelisted,
        'has_permission': True,
    }
    return render(request, 'admin/triage_dashboard.html', context)

@staff_member_required
@require_POST
@throttle_operator_action(max_requests=60, window_seconds=60, prefix='ai_proposal_action')
def admin_ai_proposal_action_view(request, proposal_id):
    """
    Validation humaine souveraine d'une recommandation IA (Human-in-the-Loop).
    Permet à l'opérateur SOC d'approuver ou de rejeter en 1 clic la décision formulée par l'IA.
    """
    try:
        data = json.loads(request.body.decode('utf-8'))
    except Exception:
        data = request.POST

    action = (data.get('action') or '').strip().lower()
    notes = (data.get('notes') or '').strip()

    if action == 'approve':
        success = AIArbitrageProposalEngine.apply_human_approval(proposal_id, request.user, notes)
    elif action == 'reject':
        success = AIArbitrageProposalEngine.apply_human_rejection(proposal_id, request.user, notes)
    else:
        return JsonResponse({'error': 'Action non supportée (valeurs valides: approve, reject).'}, status=400)

    if not success:
        return JsonResponse({'error': 'Proposition introuvable ou déjà traitée.'}, status=404)

    return JsonResponse({
        'success': True,
        'proposal_id': str(proposal_id),
        'action': action,
        'message': f"Décision IA {'approuvée' if action == 'approve' else 'rejetée'} avec succès par l'opérateur.",
    })

@staff_member_required
@require_GET
def admin_sandbox_dashboard_view(request):
    """
    Page dédiée plein écran pour le Laboratoire d'Analyse Sandbox SOC.
    Permet à l'opérateur de tester tout numéro de téléphone ou empreinte,
    d'analyser les anomalies heuristiques et d'exécuter des actions directes.
    """
    recent_audits = AuditLog.objects.select_related('user').order_by('-created_at')[:8]
    recent_blacklisted = BlacklistedNumber.objects.order_by('-updated_at')[:8]

    from django.contrib import admin as django_admin
    context = {
        **django_admin.site.each_context(request),
        'title': "Simulateur Sandbox & Analyse Heuristique",
        'recent_audits': recent_audits,
        'recent_blacklisted': recent_blacklisted,
        'has_permission': True,
    }
    return render(request, 'admin/sandbox_dashboard.html', context)


def admin_honeypot_view(request, subpath=''):
    """
    Honeypot de sécurité pour intercepter et consigner les scans hostiles sur l'ancienne URL /admin/.
    Enregistre l'IP, le User-Agent et le chemin ciblé dans l'AuditLog, puis renvoie un 404 trompeur.
    Intègre une limitation de débit stricte (Anti-DoS) pour prévenir la saturation de l'AuditLog.
    """
    client_ip = get_client_ip(request)
    honeypot_throttle_key = f"honeypot_throttle:{client_ip}"
    hit_count = cache.get(honeypot_throttle_key, 0)

    if hit_count >= 10:
        # Trop de scans sur la même minute : rejeter immédiatement sans écriture disque (Anti-DoS)
        raise Http404("Page non trouvée.")

    cache.set(honeypot_throttle_key, hit_count + 1, timeout=60)
    user_agent = request.META.get('HTTP_USER_AGENT', 'Inconnu')[:250]
    path_targeted = request.path[:200]
    method = request.method

    try:
        AuditLog.objects.create(
            action=AuditLogAction.HONEYPOT_TRIGGERED,
            source='HONEYPOT',
            details=f"Scan hostile détecté sur URL d'administration feinte: {method} {path_targeted} | IP: {client_ip} | UA: {user_agent}"
        )
    except Exception as e:
        logging.getLogger('shieldnet.security').warning(f"Impossible de consigner l'alerte Honeypot: {e}")

    raise Http404("Page non trouvée.")


def custom_csrf_failure_view(request, reason=""):
    """
    Gestionnaire élégant et sécurisé des échecs CSRF (Zero-Vulnerability & UI/UX Excellence).
    Si le jeton a expiré ou si un formulaire de connexion était en cache navigateur,
    redirige automatiquement l'administrateur vers la page de connexion avec un jeton tout neuf
    au lieu d'exposer une page d'erreur 403 brute.
    """
    from django.shortcuts import redirect
    from django.conf import settings
    admin_slug = getattr(settings, 'DJANGO_ADMIN_URL', 'shield-ops-gateway').strip('/')
    if request.path.startswith(f'/{admin_slug}/login') or request.path.startswith('/admin/login'):
        return redirect(f'/{admin_slug}/login/?csrf_refresh=1')
    return render(request, 'public/csrf_error.html', {'reason': reason}, status=403)


@staff_member_required
@require_POST
@throttle_operator_action(max_requests=10, window_seconds=300, prefix='admin_revoke_sessions')
def revoke_all_admin_sessions_view(request):
    """
    Révoque immédiatement toutes les autres sessions Django actives ET tous les Refresh Tokens JWT
    de l'opérateur connecté (« Déconnecter tous mes autres appareils », CWE-613).
    """
    from django.contrib.sessions.models import Session
    from .views import revoke_all_refresh_tokens_for_user

    current_key = request.session.session_key
    user_id_str = str(request.user.pk)
    revoked_sessions = 0

    for sess in Session.objects.filter(expire_date__gte=timezone.now()):
        if sess.session_key == current_key:
            continue
        try:
            data = sess.get_decoded()
            if str(data.get('_auth_user_id', '')) == user_id_str:
                sess.delete()
                revoked_sessions += 1
        except Exception:
            continue

    revoked_jwts = revoke_all_refresh_tokens_for_user(request.user)
    request.session.cycle_key()

    source = 'WEB_ADMIN' if request.user.is_superuser else 'WEB_MANAGER'
    AuditLog.objects.create(
        user=request.user,
        action=AuditLogAction.ADMIN_SESSION_REVOKED,
        details=(
            f"Révocation globale des autres appareils par {request.user.username} : "
            f"{revoked_sessions} session(s) web et {revoked_jwts} jeton(s) JWT révoqués."
        ),
        source=source,
    )

    return JsonResponse({
        'success': True,
        'revoked_sessions': revoked_sessions,
        'revoked_jwts': revoked_jwts,
        'message': f"Déconnexion globale effectuée : {revoked_sessions} session(s) web et {revoked_jwts} jeton(s) mobile révoqués.",
    })


@staff_member_required
@require_POST
@throttle_operator_action(max_requests=20, window_seconds=300, prefix='admin_waf_unjail')
def admin_waf_unjail_view(request):
    """
    Libère manuellement une adresse IP de la quarantaine WAF embarquée (super-administrateurs uniquement).
    """
    if not (request.user and request.user.is_active and request.user.is_superuser):
        return JsonResponse(
            {'error': 'Accès refusé : le déblocage WAF est réservé aux super-administrateurs.', 'code': 'SUPERUSER_REQUIRED'},
            status=403,
        )

    import ipaddress
    from .middleware import EmbeddedWAFMiddleware

    try:
        data = json.loads((request.body or b'{}').decode('utf-8'))
    except (ValueError, UnicodeDecodeError):
        data = request.POST

    raw_ip = str(data.get('ip_address', '')).strip()
    try:
        validated_ip = str(ipaddress.ip_address(raw_ip))
    except ValueError:
        return JsonResponse({'error': 'Adresse IP invalide.', 'code': 'INVALID_IP'}, status=400)

    was_jailed = EmbeddedWAFMiddleware.unjail_ip(validated_ip)
    AuditLog.objects.create(
        user=request.user,
        action=AuditLogAction.WHITELIST_UNBLOCK,
        details=f"Déblocage WAF demandé pour l'IP {validated_ip} (était en quarantaine : {'oui' if was_jailed else 'non'}).",
        source='WEB_ADMIN',
    )

    return JsonResponse({
        'success': True,
        'ip_address': validated_ip,
        'was_jailed': was_jailed,
        'message': f"L'adresse IP {validated_ip} a été retirée de la quarantaine WAF." if was_jailed else f"L'adresse IP {validated_ip} n'était pas en quarantaine.",
    })


@staff_member_required
@require_POST
@throttle_operator_action(max_requests=20, window_seconds=60, prefix='admin_triage_bulk')
def admin_triage_bulk_action_view(request):
    """
    Exécute une action de triage SOC en masse (max 50 signalements par lot) :
    - 'escalate_block' : bloque tous les numéros sélectionnés
    - 'dismiss_safe' : réhabilite tous les numéros sélectionnés
    """
    try:
        data = json.loads((request.body or b'{}').decode('utf-8'))
    except (ValueError, UnicodeDecodeError):
        return JsonResponse({'error': 'Format JSON invalide.'}, status=400)

    report_ids = data.get('report_ids')
    action = str(data.get('action', '')).strip()
    if not isinstance(report_ids, list) or not report_ids or len(report_ids) > 50:
        return JsonResponse({'error': 'Sélectionnez entre 1 et 50 signalements.'}, status=400)
    if action not in ('escalate_block', 'dismiss_safe'):
        return JsonResponse({'error': 'Action de lot non supportée.'}, status=400)

    source = 'WEB_ADMIN' if request.user.is_superuser else 'WEB_MANAGER'
    role_label = 'admin' if request.user.is_superuser else 'gestionnaire'
    reason = 'manual_admin' if request.user.is_superuser else 'manual_manager'

    reports = list(SpamReport.objects.filter(id__in=report_ids))
    processed = 0
    for report in reports:
        record, _ = BlacklistedNumber.objects.get_or_create(
            phone_hash=report.phone_hash,
            defaults={'category': report.category},
        )
        if action == 'escalate_block':
            record.is_blocked = True
            record.is_whitelisted = False
            record.whitelist_reason = ''
            record.risk_score = max(record.risk_score, 95)
            record.save()
        else:
            record.is_blocked = False
            record.is_whitelisted = True
            record.whitelist_reason = reason
            record.risk_score = 0
            record.save()
        processed += 1

    if processed > 0:
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.APPROVE_BLOCK if action == 'escalate_block' else AuditLogAction.WHITELIST_UNBLOCK,
            details=f"Action de triage en masse ({action}) exécutée par {role_label} sur {processed} signalement(s).",
            source=source,
        )

    return JsonResponse({
        'success': True,
        'processed': processed,
        'action': action,
        'message': f"{processed} signalement(s) traité(s) avec succès.",
    })



