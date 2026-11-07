from django.shortcuts import render
from django.http import JsonResponse

def help_center_view(request):
    """
    Centre d'assistance et FAQ public ShieldNet.
    Accessible sans authentification par l'application mobile et les abonnés.
    """
    return render(request, 'public/help_center.html', {
        'page_title': "Centre d'Assistance & FAQ"
    })


def app_launch_view(request):
    """
    Page de redirection automatique et manuelle pour ouvrir l'application ShieldNet.
    Supporte les deep links shieldnet:// depuis les courriels ou navigateurs.
    """
    return render(request, 'public/app_open.html')


def custom_404_view(request, exception=None):
    """
    Gestionnaire officiel des erreurs 404 (Web & API REST).
    - API & Appels programmatiques : Réponse JSON normalisée.
    - Navigateurs Web : Page HTML ergonomique avec liens d'orientation.
    """
    accept_header = request.headers.get('Accept', '')
    is_api = request.path.startswith('/api/') or 'application/json' in accept_header

    if is_api:
        return JsonResponse({
            'error': 'Ressource introuvable.',
            'code': 'RESOURCE_NOT_FOUND',
            'path': request.path
        }, status=404)

    return render(request, 'public/404.html', {
        'page_title': 'Page Introuvable (404) — ShieldNet',
        'requested_path': request.path,
    }, status=404)
