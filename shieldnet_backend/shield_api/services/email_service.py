"""
ShieldNet Enterprise Email Dispatcher Service
Conçu selon les standards stricts de délivrabilité Google Postmaster, Yahoo Mail (2024+),
et la Loi canadienne C-28 (CASL) pour garantir l'arrivée directe en boîte de réception principale
sans déclencher les filtres anti-pourriel (anti-spam).
"""

import logging
import threading
import uuid
from typing import Optional, List, Dict
from django.conf import settings
from django.core.mail import EmailMultiAlternatives

logger = logging.getLogger('shield_api')


class ShieldNetEmailDispatcher:
    """
    Gestionnaire centralisé d'expédition de courriels transactionnels haute délivrabilité.
    Injecte les en-têtes RFC 5322, RFC 2369 et RFC 8058 requis par les fournisseurs de messagerie.
    """

    @classmethod
    def _resolve_sender_and_domain(cls) -> tuple[str, str, str]:
        """
        Résout l'adresse d'expédition, le nom d'affichage et le domaine canonique.
        Garantit que le domaine d'envoi correspond au domaine de production.
        """
        raw_from = getattr(settings, 'DEFAULT_FROM_EMAIL', '') or 'ShieldNet <no-reply@shieldnet.app>'
        if '<' in raw_from and '>' in raw_from:
            display_name = raw_from.split('<')[0].strip()
            sender_address = raw_from.split('<')[1].split('>')[0].strip()
        else:
            display_name = 'ShieldNet'
            sender_address = raw_from.strip()

        domain = sender_address.split('@')[-1] if '@' in sender_address else 'shieldnet.app'
        return raw_from, sender_address, domain

    @classmethod
    def _build_compliant_headers(
        cls,
        recipient_email: str,
        domain: str,
        sender_address: str,
        category: str = 'transactional'
    ) -> Dict[str, str]:
        """
        Construit les en-têtes d'authentification et de désabonnement conformes aux exigences 2024+.
        """
        unique_id = uuid.uuid4().hex
        message_id = f"<{unique_id}@{domain}>"
        
        reply_to = getattr(settings, 'SUPPORT_EMAIL', '') or f"support@{domain}"
        unsubscribe_url = f"https://{domain}/support/notifications/?email={recipient_email}"
        unsubscribe_mail = f"mailto:unsubscribe@{domain}?subject=unsubscribe"

        headers = {
            'Message-ID': message_id,
            'Reply-To': reply_to,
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
        from_header, sender_address, domain = cls._resolve_sender_and_domain()

        subject = f"Bienvenue sur ShieldNet, {display_name}"

        # Corps texte brut structuré pour un ratio texte/HTML optimal
        text_body = f"""Bonjour {display_name},

Votre compte ShieldNet ({recipient_email}) est maintenant actif et prêt à protéger vos communications.

Vos protections actives :
• Filtrage intelligent des appels indésirables et usurpations (STIR/SHAKEN)
• Analyse prédictive des liens suspects reçus par SMS
• Confidentialité absolue : vos contacts demeurent protégés sur votre appareil

Vous pouvez dès à présent utiliser l'application sur votre appareil mobile.

Pour toute question ou demande d'assistance, répondez directement à ce courriel ou écrivez à support@{domain}.

Bien cordialement,
L'équipe ShieldNet
--
ShieldNet • Cybersécurité et protection des télécommunications • Montréal, QC, Canada
Pour gérer vos préférences de notifications : https://{domain}/support/notifications/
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
                Besoin d'aide ou une question ? Répondez directement à ce message.<br><br>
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

        headers = cls._build_compliant_headers(recipient_email, domain, sender_address, category='welcome')

        def _send():
            try:
                msg = EmailMultiAlternatives(
                    subject=subject,
                    body=text_body,
                    from_email=from_header,
                    to=[recipient_email],
                    headers=headers,
                )
                msg.attach_alternative(html_body, "text/html")
                msg.send(fail_silently=False)
                logger.info(f"Courriel de bienvenue délivré avec succès à {recipient_email}")
            except Exception as e:
                logger.warning(f"Erreur envoi courriel de bienvenue à {recipient_email}: {e}")

        threading.Thread(target=_send, daemon=True).start()

    @classmethod
    def send_password_changed_email(cls, user, request=None) -> None:
        """
        Envoie un courriel d'alerte de sécurité informant de la modification de mot de passe.
        """
        if not user or not getattr(user, 'email', None):
            return

        recipient_email = user.email.strip()
        display_name = (user.first_name or "").strip() or recipient_email.split('@')[0].capitalize()
        from_header, sender_address, domain = cls._resolve_sender_and_domain()

        subject = "Votre mot de passe ShieldNet a été modifié"

        text_body = f"""Bonjour {display_name},

Le mot de passe associé à votre compte ShieldNet ({recipient_email}) vient d'être mis à jour avec succès.

Si vous êtes bien à l'origine de cette modification, aucune action supplémentaire n'est requise.

Si vous n'avez pas initié ce changement, veuillez contacter d'urgence notre équipe de sécurité en répondant à ce courriel ou via support@{domain}.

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
                Si vous êtes à l'origine de cette action, vous pouvez vous connecter en toute sécurité. Si vous n'avez pas demandé ce changement, répondez immédiatement à ce message pour bloquer tout accès non autorisé.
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

        headers = cls._build_compliant_headers(recipient_email, domain, sender_address, category='security_alert')

        def _send():
            try:
                msg = EmailMultiAlternatives(
                    subject=subject,
                    body=text_body,
                    from_email=from_header,
                    to=[recipient_email],
                    headers=headers,
                )
                msg.attach_alternative(html_body, "text/html")
                msg.send(fail_silently=False)
                logger.info(f"Courriel confirmation mot de passe délivré avec succès à {recipient_email}")
            except Exception as e:
                logger.warning(f"Erreur envoi confirmation mot de passe à {recipient_email}: {e}")

        threading.Thread(target=_send, daemon=True).start()

    @classmethod
    def send_otp_email(cls, recipient_email: str, otp_code: str) -> None:
        """
        Envoie un code de vérification OTP à 6 chiffres avec priorité élevée et protection anti-spam.
        """
        clean_email = recipient_email.strip().lower()
        from_header, sender_address, domain = cls._resolve_sender_and_domain()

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

        headers = cls._build_compliant_headers(clean_email, domain, sender_address, category='security_otp')

        def _send():
            try:
                msg = EmailMultiAlternatives(
                    subject=subject,
                    body=text_body,
                    from_email=from_header,
                    to=[clean_email],
                    headers=headers,
                )
                msg.attach_alternative(html_body, "text/html")
                msg.send(fail_silently=False)
                logger.info(f"Code OTP délivré avec succès à {clean_email}")
            except Exception as e:
                logger.warning(f"Erreur envoi OTP à {clean_email}: {e}")

        threading.Thread(target=_send, daemon=True).start()
