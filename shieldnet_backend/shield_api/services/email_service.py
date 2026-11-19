"""
ShieldNet Enterprise Email Dispatcher Service
Conçu selon les standards stricts de délivrabilité Google Postmaster, Yahoo Mail (2024+),
et la Loi canadienne C-28 (CASL) pour garantir l'arrivée directe en boîte de réception principale
sans déclencher les filtres anti-pourriel (anti-spam).
"""

import json
import logging
import threading
import urllib.error
import urllib.request
import uuid
from typing import Dict
from django.conf import settings
from django.core.mail import EmailMultiAlternatives

logger = logging.getLogger('shield_api')


class ShieldNetEmailDispatcher:
    """
    Gestionnaire centralisé d'expédition de courriels transactionnels haute délivrabilité.
    Injecte les en-têtes RFC 5322, RFC 2369 et RFC 8058 requis par les fournisseurs de messagerie.
    Prend en charge l'API HTTPS Resend (Port 443) ainsi que le relais SMTP de secours.
    """

    @classmethod
    def _dispatch_payload(
        cls,
        recipient_email: str,
        subject: str,
        text_body: str,
        html_body: str,
        headers: Dict[str, str],
        from_header: str,
        log_label: str = 'Courriel',
    ) -> None:
        """
        Expédie le courriel de manière asynchrone et résiliente :
        1. Priorité à l'API HTTPS Resend (Port 443) si RESEND_API_KEY est configurée (indispensable sur Railway).
        2. Repli automatique sur le transport SMTP classique si Resend n'est pas actif.
        """
        def _send():
            clean_recipient = recipient_email.strip()
            resend_key = getattr(settings, 'RESEND_API_KEY', '') or ''

            # Voie 1 : API REST HTTPS Resend (Port 443 - Bypasse tout blocage SMTP cloud)
            if resend_key:
                try:
                    resend_from = getattr(settings, 'RESEND_FROM_EMAIL', '') or 'ShieldNet <onboarding@resend.dev>'
                    payload = {
                        'from': resend_from,
                        'to': [clean_recipient],
                        'subject': subject,
                        'html': html_body,
                        'text': text_body,
                        'headers': headers,
                    }
                    data = json.dumps(payload).encode('utf-8')
                    req = urllib.request.Request(
                        'https://api.resend.com/emails',
                        data=data,
                        headers={
                            'Authorization': f'Bearer {resend_key}',
                            'Content-Type': 'application/json',
                            'User-Agent': 'ShieldNet-Security-Dispatcher/1.0',
                        },
                        method='POST',
                    )
                    with urllib.request.urlopen(req, timeout=10) as resp:
                        res_body = resp.read().decode('utf-8')
                        res_data = json.loads(res_body)
                        email_id = res_data.get('id', 'N/A')
                        logger.info(f"{log_label} délivré avec succès via Resend HTTPS (Port 443) à {clean_recipient} [ID: {email_id}]")
                        return
                except urllib.error.HTTPError as http_err:
                    err_resp = http_err.read().decode('utf-8', errors='ignore')
                    logger.warning(f"Erreur Resend API ({http_err.code}) pour {clean_recipient}: {err_resp}")
                except Exception as ex:
                    logger.warning(f"Exception Resend HTTPS pour {clean_recipient}: {ex}")

            # Voie 2 : Relais SMTP classique (si Resend non configuré ou échec)
            try:
                if not getattr(settings, 'EMAIL_HOST_USER', None) and not resend_key:
                    logger.info(f"[SIMULATION] Courriel ({log_label}) simulé pour {clean_recipient} (aucun transport configuré).")
                    return

                msg = EmailMultiAlternatives(
                    subject=subject,
                    body=text_body,
                    from_email=from_header,
                    to=[clean_recipient],
                    headers=headers,
                )
                msg.attach_alternative(html_body, "text/html")
                msg.send(fail_silently=False)
                logger.info(f"{log_label} délivré avec succès via SMTP à {clean_recipient}")
            except Exception as e:
                logger.warning(f"Erreur envoi {log_label} à {clean_recipient}: {e}")

        threading.Thread(target=_send, daemon=True).start()

    @classmethod
    def _resolve_sender_and_domain(cls) -> tuple[str, str, str, str, str]:
        """
        Résout l'adresse d'expédition, le nom d'affichage, le domaine du service,
        le domaine SMTP et l'adresse de support officielle.
        """
        raw_from = getattr(settings, 'DEFAULT_FROM_EMAIL', '') or 'ShieldNet <no-reply@shieldnet.app>'
        if '<' in raw_from and '>' in raw_from:
            sender_address = raw_from.split('<')[1].split('>')[0].strip()
        else:
            sender_address = raw_from.strip()

        # Domaine pour l'en-tête Message-ID (RFC 5322) correspondant à l'émetteur direct
        mail_domain = sender_address.split('@')[-1] if '@' in sender_address else 'shieldnet.app'

        # Domaine officiel du service et de l'organisation pour les liens et mentions
        service_domain = getattr(settings, 'CANONICAL_DOMAIN', '') or 'shieldnet.app'

        # Adresse officielle du support ShieldNet (ne dépend pas du compte relais personnel)
        support_email = getattr(settings, 'SUPPORT_EMAIL', '') or f"support@{service_domain}"

        return raw_from, sender_address, service_domain, mail_domain, support_email

    @classmethod
    def _build_compliant_headers(
        cls,
        recipient_email: str,
        mail_domain: str,
        service_domain: str,
        support_email: str,
        category: str = 'transactional'
    ) -> Dict[str, str]:
        """
        Construit les en-têtes d'authentification et de désabonnement conformes aux exigences 2024+.
        """
        unique_id = uuid.uuid4().hex
        message_id = f"<{unique_id}@{mail_domain}>"

        unsubscribe_url = f"https://{service_domain}/support/notifications/?email={recipient_email}"
        unsubscribe_mail = f"mailto:{support_email}?subject=unsubscribe"

        headers = {
            'Message-ID': message_id,
            'Reply-To': support_email,
            'X-Entity-Ref-ID': unique_id,
            'X-Auto-Response-Suppress': 'OOF, AutoReply',
            'Precedence': 'bulk' if category != 'security_otp' else 'list',
            'List-Unsubscribe': f"<{unsubscribe_mail}>, <{unsubscribe_url}>",
            'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
        }
        return headers

    @classmethod
    def send_welcome_email(cls, user, request=None) -> None:
        """
        Envoie le courriel de confirmation d'accueil pour tout nouvel utilisateur (Google, Apple, Password).
        Optimisé pour atterrir directement dans l'onglet 'Principal' de Gmail/Outlook.
        """
        if not user or not getattr(user, 'email', None):
            return

        recipient_email = user.email.strip()
        display_name = (user.first_name or "").strip() or recipient_email.split('@')[0].capitalize()
        from_header, sender_address, service_domain, mail_domain, support_email = cls._resolve_sender_and_domain()

        subject = f"Bienvenue sur ShieldNet, {display_name}"

        # Corps texte brut structuré pour un ratio texte/HTML optimal
        text_body = f"""Bonjour {display_name},

Votre compte ShieldNet ({recipient_email}) est maintenant actif et prêt à protéger vos communications.

Vos protections actives :
• Filtrage intelligent des appels indésirables et usurpations (STIR/SHAKEN)
• Analyse prédictive des liens suspects reçus par SMS
• Confidentialité absolue : vos contacts demeurent protégés sur votre appareil

Vous pouvez dès à présent utiliser l'application sur votre appareil mobile.

Pour toute question ou demande d'assistance, répondez directement à ce courriel ou écrivez à {support_email}.

Bien cordialement,
L'équipe ShieldNet
--
ShieldNet • Cybersécurité et protection des télécommunications • Montréal, QC, Canada
Pour gérer vos préférences de notifications : https://{service_domain}/support/notifications/
"""

        # Gabarit HTML moderne, sobre, sans éléments suspects
        html_body = f"""<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="color-scheme" content="light">
  <title>{subject}</title>
</head>
<body style="margin: 0; padding: 0; background-color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #1E293B;">
  <!-- Pré-en-tête invisible pour un aperçu propre dans la boîte de réception -->
  <div style="display: none; max-height: 0px; overflow: hidden; mso-hide: all; font-size: 1px; line-height: 1px; color: #F8FAFC; opacity: 0;">
    Votre compte ShieldNet est actif. Vos protections d'appels et SMS sont désormais en place.
  </div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color: #F8FAFC; padding: 32px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width: 560px; background-color: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 12px; overflow: hidden; box-shadow: 0 1px 3px rgba(0, 0, 0, 0.05);">
          <!-- En-tête -->
          <tr>
            <td style="background-color: #0F172A; padding: 26px 32px; text-align: center;">
              <div style="font-size: 22px; font-weight: 800; color: #38BDF8; letter-spacing: 1.5px; text-transform: uppercase;">SHIELDNET</div>
              <div style="font-size: 13px; color: #94A3B8; margin-top: 4px;">Protection et confidentialité des télécommunications</div>
            </td>
          </tr>
          <!-- Contenu Principal -->
          <tr>
            <td style="padding: 32px 32px 24px 32px;">
              <h1 style="margin: 0 0 16px 0; font-size: 18px; font-weight: 700; color: #0F172A;">Bonjour {display_name},</h1>
              <p style="margin: 0 0 20px 0; font-size: 14px; line-height: 1.6; color: #334155;">
                Votre compte <strong>{recipient_email}</strong> a été configuré avec succès. Vos services de protection sont désormais actifs sur votre appareil.
              </p>
              
              <div style="background-color: #F8FAFC; border: 1px solid #E2E8F0; border-left: 4px solid #0284C7; border-radius: 8px; padding: 18px 20px; margin: 24px 0;">
                <div style="font-size: 13px; font-weight: 700; color: #0F172A; margin-bottom: 10px;">Vos boucliers de protection :</div>
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
                  <tr>
                    <td style="padding: 4px 0; font-size: 13px; color: #475569; line-height: 1.6;">
                      <strong>• Filtrage d'appels :</strong> Neutralisation des appels frauduleux et robots spammeurs.
                    </td>
                  </tr>
                  <tr>
                    <td style="padding: 4px 0; font-size: 13px; color: #475569; line-height: 1.6;">
                      <strong>• Inspecteur SMS :</strong> Analyse intelligente des liens et avertissements contre le phishing.
                    </td>
                  </tr>
                  <tr>
                    <td style="padding: 4px 0; font-size: 13px; color: #475569; line-height: 1.6;">
                      <strong>• Confidentialité garantie :</strong> Vos contacts demeurent strictement sur votre smartphone.
                    </td>
                  </tr>
                </table>
              </div>

              <p style="margin: 0 0 20px 0; font-size: 14px; line-height: 1.6; color: #334155;">
                Vous pouvez gérer vos préférences de filtrage directement depuis l'application ShieldNet.
              </p>

              <p style="margin: 28px 0 0 0; font-size: 13px; line-height: 1.5; color: #64748B; border-top: 1px solid #E2E8F0; padding-top: 18px;">
                Besoin d'aide ou une question ? Répondez directement à ce message ou écrivez à <a href="mailto:{support_email}" style="color: #0284C7; text-decoration: none;">{support_email}</a>.<br><br>
                Bien cordialement,<br>
                <strong>L'équipe ShieldNet</strong>
              </p>
            </td>
          </tr>
          <!-- Pied de page conforme CASL -->
          <tr>
            <td style="background-color: #F8FAFC; padding: 16px 32px; text-align: center; border-top: 1px solid #E2E8F0;">
              <p style="margin: 0; font-size: 11px; color: #94A3B8; line-height: 1.5;">
                ShieldNet &bull; Montréal, QC, Canada<br>
                Ce message transactionnel est envoyé à la suite de la création de votre compte ShieldNet.
              </p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>"""

        headers = cls._build_compliant_headers(recipient_email, mail_domain, service_domain, support_email, category='welcome')
        cls._dispatch_payload(
            recipient_email=recipient_email,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            headers=headers,
            from_header=from_header,
            log_label="Courriel de bienvenue",
        )

    @classmethod
    def send_password_changed_email(cls, user, request=None) -> None:
        """
        Envoie un courriel d'alerte de sécurité informant de la modification de mot de passe.
        """
        if not user or not getattr(user, 'email', None):
            return

        recipient_email = user.email.strip()
        display_name = (user.first_name or "").strip() or recipient_email.split('@')[0].capitalize()
        from_header, sender_address, service_domain, mail_domain, support_email = cls._resolve_sender_and_domain()

        subject = "Votre mot de passe ShieldNet a été modifié"

        text_body = f"""Bonjour {display_name},

Le mot de passe associé à votre compte ShieldNet ({recipient_email}) vient d'être mis à jour avec succès.

Si vous êtes bien à l'origine de cette modification, aucune action supplémentaire n'est requise.

Si vous n'avez pas initié ce changement, veuillez contacter d'urgence notre équipe de sécurité en répondant à ce courriel ou via {support_email}.

Bien cordialement,
L'équipe Sécurité ShieldNet
--
ShieldNet • Cybersécurité et protection des télécommunications • Montréal, QC, Canada
"""

        html_body = f"""<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>{subject}</title>
</head>
<body style="margin: 0; padding: 0; background-color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #1E293B;">
  <div style="display: none; max-height: 0px; overflow: hidden; mso-hide: all; font-size: 1px; line-height: 1px; color: #F8FAFC; opacity: 0;">
    Alerte sécurité : Le mot de passe de votre compte ShieldNet a été modifié.
  </div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color: #F8FAFC; padding: 32px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width: 560px; background-color: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 12px; overflow: hidden;">
          <tr>
            <td style="background-color: #0F172A; padding: 24px 32px; text-align: center;">
              <div style="font-size: 20px; font-weight: 800; color: #38BDF8; letter-spacing: 1.5px; text-transform: uppercase;">SHIELDNET</div>
              <div style="font-size: 13px; color: #94A3B8; margin-top: 4px;">Alerte de sécurité de votre compte</div>
            </td>
          </tr>
          <tr>
            <td style="padding: 32px 32px 24px 32px;">
              <h1 style="margin: 0 0 16px 0; font-size: 18px; font-weight: 700; color: #0F172A;">Bonjour {display_name},</h1>
              <p style="margin: 0 0 18px 0; font-size: 14px; line-height: 1.6; color: #334155;">
                Le mot de passe de votre compte <strong>{recipient_email}</strong> a été modifié avec succès.
              </p>
              <p style="margin: 0 0 20px 0; font-size: 14px; line-height: 1.6; color: #334155;">
                Si vous êtes à l'origine de cette action, vous pouvez vous connecter en toute sécurité. Si vous n'avez pas demandé ce changement, répondez immédiatement à ce message ou écrivez à <a href="mailto:{support_email}" style="color: #0284C7; text-decoration: none;">{support_email}</a> pour bloquer tout accès non autorisé.
              </p>
              <p style="margin: 28px 0 0 0; font-size: 13px; line-height: 1.5; color: #64748B; border-top: 1px solid #E2E8F0; padding-top: 18px;">
                Bien cordialement,<br>
                <strong>L'équipe Sécurité ShieldNet</strong>
              </p>
            </td>
          </tr>
          <tr>
            <td style="background-color: #F8FAFC; padding: 16px 32px; text-align: center; border-top: 1px solid #E2E8F0;">
              <p style="margin: 0; font-size: 11px; color: #94A3B8;">ShieldNet &bull; Montréal, QC, Canada</p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>"""

        headers = cls._build_compliant_headers(recipient_email, mail_domain, service_domain, support_email, category='security_alert')
        cls._dispatch_payload(
            recipient_email=recipient_email,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            headers=headers,
            from_header=from_header,
            log_label="Courriel confirmation mot de passe",
        )

    @classmethod
    def send_otp_email(cls, recipient_email: str, otp_code: str) -> None:
        """
        Envoie un code de vérification OTP à 6 chiffres avec priorité élevée et protection anti-spam.
        """
        clean_email = recipient_email.strip().lower()
        from_header, sender_address, service_domain, mail_domain, support_email = cls._resolve_sender_and_domain()

        subject = f"Votre code de vérification ShieldNet : {otp_code}"

        text_body = f"""Bonjour,

Voici votre code de sécurité à 6 chiffres pour vous connecter à ShieldNet :

{otp_code}

Ce code est confidentiel et expire dans 10 minutes. Ne le transmettez à personne.

Si vous n'êtes pas à l'origine de cette demande, veuillez ignorer ce message.

Bien cordialement,
L'équipe ShieldNet
--
ShieldNet • Cybersécurité et protection des télécommunications • Montréal, QC, Canada
"""

        html_body = f"""<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>{subject}</title>
</head>
<body style="margin: 0; padding: 0; background-color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #1E293B;">
  <div style="display: none; max-height: 0px; overflow: hidden; mso-hide: all; font-size: 1px; line-height: 1px; color: #F8FAFC; opacity: 0;">
    Votre code de vérification ShieldNet est {otp_code}. Valide pendant 10 minutes.
  </div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color: #F8FAFC; padding: 32px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width: 520px; background-color: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 12px; overflow: hidden;">
          <tr>
            <td style="background-color: #0F172A; padding: 24px 32px; text-align: center;">
              <div style="font-size: 20px; font-weight: 800; color: #38BDF8; letter-spacing: 1.5px; text-transform: uppercase;">SHIELDNET</div>
              <div style="font-size: 13px; color: #94A3B8; margin-top: 4px;">Code de vérification sécurisé</div>
            </td>
          </tr>
          <tr>
            <td style="padding: 32px 32px 24px 32px; text-align: center;">
              <p style="margin: 0 0 16px 0; font-size: 14px; line-height: 1.5; color: #334155;">
                Voici votre code de sécurité pour vous connecter à votre compte ShieldNet :
              </p>
              <div style="background-color: #F1F5F9; border: 2px dashed #CBD5E1; border-radius: 10px; padding: 18px 24px; font-size: 32px; font-weight: 800; letter-spacing: 8px; color: #0284C7; display: inline-block; margin: 12px 0 20px 0; font-family: 'Courier New', monospace;">
                {otp_code}
              </div>
              <p style="margin: 0 0 12px 0; font-size: 13px; color: #64748B;">
                Ce code expire dans <strong>10 minutes</strong>. Pour votre sécurité, ne le partagez jamais.
              </p>
              <p style="margin: 24px 0 0 0; font-size: 12px; color: #94A3B8; border-top: 1px solid #E2E8F0; padding-top: 16px;">
                Si vous n'êtes pas à l'origine de cette demande, vous pouvez ignorer cet e-mail.
              </p>
            </td>
          </tr>
          <tr>
            <td style="background-color: #F8FAFC; padding: 14px 32px; text-align: center; border-top: 1px solid #E2E8F0;">
              <p style="margin: 0; font-size: 11px; color: #94A3B8;">ShieldNet &bull; Montréal, QC, Canada</p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>"""

        headers = cls._build_compliant_headers(clean_email, mail_domain, service_domain, support_email, category='security_otp')
        cls._dispatch_payload(
            recipient_email=clean_email,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            headers=headers,
            from_header=from_header,
            log_label="Code OTP",
        )

