-- =============================================================================
-- ShieldNet Supabase Database Hardening & Zero-Trust Access Restrictions
-- 1. Active Row-Level Security (RLS) sur toutes les tables publiques
-- 2. Révoque tous les privilèges des rôles publics Supabase (anon, authenticated)
-- 3. Verrouille PostgREST pour forcer tout le trafic à passer par le backend sécurisé
-- =============================================================================

BEGIN;

-- 1. Activation stricte de Row-Level Security (RLS) sur chaque table du schéma public
ALTER TABLE IF EXISTS "auth_user" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "auth_user_groups" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "auth_user_user_permissions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "auth_group" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "auth_group_permissions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "auth_permission" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "django_admin_log" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "django_content_type" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "django_migrations" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "django_session" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_blacklistednumber" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_spamreport" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_safereport" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_auditlog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_userprofile" ENABLE ROW LEVEL SECURITY;

-- Forcer l'application de RLS même pour les propriétaires de tables non-superusers (CWE-284)
ALTER TABLE IF EXISTS "auth_user" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_blacklistednumber" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_spamreport" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_safereport" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_auditlog" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_userprofile" FORCE ROW LEVEL SECURITY;

-- 2. Révocation intégrale des privilèges d'accès direct pour les rôles Web PostgREST (anon, authenticated)
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON SCHEMA public FROM anon;
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon;
        REVOKE ALL ON ALL ROUTINES IN SCHEMA public FROM anon;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON ROUTINES FROM anon;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON SCHEMA public FROM authenticated;
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM authenticated;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM authenticated;
        REVOKE ALL ON ALL ROUTINES IN SCHEMA public FROM authenticated;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM authenticated;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM authenticated;
        ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON ROUTINES FROM authenticated;
    END IF;
END $$;

-- 3. Politique explicite par défaut : Rejet par défaut (Fail-Secure) pour tout accès non-superutilisateur
-- Les connexions Django utilisent le rôle "postgres" via le pooler transactionnel (port 6543)
-- et conservent leur accès administratif complet sans exposition de l'API PostgREST.

COMMIT;
