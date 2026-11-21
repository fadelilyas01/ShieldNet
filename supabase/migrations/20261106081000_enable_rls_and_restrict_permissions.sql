-- =============================================================================
-- ShieldNet Supabase Database Hardening & Zero-Trust Access Restrictions
-- 1. Active Row-Level Security (RLS) sur toutes les tables publiques
-- 2. Force RLS (FORCE ROW LEVEL SECURITY) pour éliminer les contournements non-superuser
-- 3. Révoque tous les privilèges des rôles publics Supabase (anon, authenticated)
-- 4. Établit des politiques explicites RESTRICTIVE par défaut (Defense-in-Depth)
-- 5. Crée les index optimisés B-Tree sur les clés étrangères pour garantir O(log N)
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

-- 2. Forcer l'application de RLS même pour les rôles propriétaires non-superusers (CWE-284)
ALTER TABLE IF EXISTS "auth_user" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_blacklistednumber" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_spamreport" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_safereport" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_auditlog" FORCE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_userprofile" FORCE ROW LEVEL SECURITY;

-- 3. Révocation intégrale des privilèges d'accès direct pour les rôles Web PostgREST (anon, authenticated)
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

-- 4. Politiques explicites de Rejet par Défaut (Défense en profondeur)
-- Même en cas d'attribution accidentelle de GRANT futur, ces politiques bloquent tout accès non-superuser
DO $$
BEGIN
    -- shield_api_blacklistednumber
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'deny_direct_access_blacklistednumber') THEN
        CREATE POLICY "deny_direct_access_blacklistednumber" 
        ON "shield_api_blacklistednumber" 
        AS RESTRICTIVE 
        FOR ALL 
        TO public 
        USING (false);
    END IF;

    -- shield_api_spamreport
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'deny_direct_access_spamreport') THEN
        CREATE POLICY "deny_direct_access_spamreport" 
        ON "shield_api_spamreport" 
        AS RESTRICTIVE 
        FOR ALL 
        TO public 
        USING (false);
    END IF;

    -- shield_api_safereport
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'deny_direct_access_safereport') THEN
        CREATE POLICY "deny_direct_access_safereport" 
        ON "shield_api_safereport" 
        AS RESTRICTIVE 
        FOR ALL 
        TO public 
        USING (false);
    END IF;

    -- shield_api_auditlog
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'deny_direct_access_auditlog') THEN
        CREATE POLICY "deny_direct_access_auditlog" 
        ON "shield_api_auditlog" 
        AS RESTRICTIVE 
        FOR ALL 
        TO public 
        USING (false);
    END IF;

    -- shield_api_userprofile
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE policyname = 'deny_direct_access_userprofile') THEN
        CREATE POLICY "deny_direct_access_userprofile" 
        ON "shield_api_userprofile" 
        AS RESTRICTIVE 
        FOR ALL 
        TO public 
        USING (false);
    END IF;
END $$;

-- 5. Index de couverture B-Tree sur les identifiants pour garantir O(log N) et éliminer les SeqScan
CREATE INDEX IF NOT EXISTS "idx_rls_spamreport_reporter" ON "shield_api_spamreport" ("reporter_id");
CREATE INDEX IF NOT EXISTS "idx_rls_safereport_reporter" ON "shield_api_safereport" ("reporter_id");
CREATE INDEX IF NOT EXISTS "idx_rls_auditlog_user" ON "shield_api_auditlog" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_rls_userprofile_user" ON "shield_api_userprofile" ("user_id");

COMMIT;
