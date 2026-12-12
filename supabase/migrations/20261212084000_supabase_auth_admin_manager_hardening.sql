-- =============================================================================
-- ShieldNet Supabase Auth Hardening pour Admin & Manager (Zero-Vulnerability)
-- =============================================================================
-- 1. Schéma privé non exposé PostgREST : shieldnet_auth
-- 2. Custom Access Token Hook : lit exclusivement app_metadata (JAMAIS user_metadata)
--    et injecte des claims signés (shieldnet_role, shieldnet_mfa_verified)
-- 3. Before User Created Guard : rejette toute tentative d'usurpation de rôle à l'inscription
-- 4. Helper RLS AAL2 : impose MFA (aal2) + rôle app_metadata valide
-- 5. Helper d'attribution de rôle réservé à postgres/service_role avec révocation des sessions
-- =============================================================================

BEGIN;

-- 1. Création d'un schéma privé non exposé par l'API PostgREST
CREATE SCHEMA IF NOT EXISTS shieldnet_auth;

REVOKE ALL ON SCHEMA shieldnet_auth FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON SCHEMA shieldnet_auth FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON SCHEMA shieldnet_auth FROM authenticated;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
        GRANT USAGE ON SCHEMA shieldnet_auth TO supabase_auth_admin;
    END IF;
END $$;

-- 2. Custom Access Token Hook (exécuté par GoTrue / Supabase Auth avant émission du JWT)
-- Règle critique : n'utilise JAMAIS user_metadata (modifiable par l'utilisateur).
CREATE OR REPLACE FUNCTION shieldnet_auth.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    claims jsonb;
    app_meta jsonb;
    raw_role text;
    normalized_role text;
    current_aal text;
BEGIN
    claims := COALESCE(event -> 'claims', '{}'::jsonb);
    app_meta := COALESCE(claims -> 'app_metadata', '{}'::jsonb);
    raw_role := lower(trim(COALESCE(app_meta ->> 'role', 'user')));

    -- Liste blanche stricte des rôles autorisés
    IF raw_role IN ('admin', 'manager') THEN
        normalized_role := raw_role;
    ELSE
        normalized_role := 'user';
    END IF;

    current_aal := lower(COALESCE(claims ->> 'aal', 'aal1'));

    -- Injection de claims signés immuables
    claims := jsonb_set(claims, '{shieldnet_role}', to_jsonb(normalized_role), true);
    claims := jsonb_set(claims, '{shieldnet_mfa_verified}', to_jsonb(current_aal = 'aal2'), true);

    event := jsonb_set(event, '{claims}', claims, true);
    RETURN event;
END;
$$;

-- 3. Before User Created Guard : bloque toute tentative d'élévation de privilège à l'inscription
CREATE OR REPLACE FUNCTION shieldnet_auth.before_user_created_guard(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    user_meta jsonb;
    forbidden_keys text[] := ARRAY['role', 'shieldnet_role', 'is_admin', 'is_superuser', 'is_staff'];
    k text;
BEGIN
    user_meta := COALESCE(event -> 'user' -> 'user_metadata', '{}'::jsonb);

    FOREACH k IN ARRAY forbidden_keys LOOP
        IF user_meta ? k THEN
            RETURN jsonb_build_object(
                'error',
                jsonb_build_object(
                    'http_code', 403,
                    'message', 'Attributs de privilèges non autorisés lors de la création de compte.'
                )
            );
        END IF;
    END LOOP;

    RETURN '{}'::jsonb;
END;
$$;

-- 4. Helper RLS : vérifie que le JWT courant porte un rôle privilégié dans app_metadata ET aal2 (MFA)
CREATE OR REPLACE FUNCTION shieldnet_auth.is_privileged_aal2(allowed_roles text[] DEFAULT ARRAY['admin', 'manager'])
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
    SELECT
        COALESCE((SELECT auth.jwt() ->> 'aal'), 'aal1') = 'aal2'
        AND COALESCE((SELECT auth.jwt() -> 'app_metadata' ->> 'role'), 'user') = ANY(allowed_roles);
$$;

-- 5. Attribution sécurisée de rôle Admin/Manager (réservée à postgres / service_role)
-- Révoque immédiatement les sessions actives de l'utilisateur lors d'une rétrogradation.
CREATE OR REPLACE FUNCTION shieldnet_auth.set_user_role(target_user_id uuid, new_role text)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    clean_role text;
BEGIN
    clean_role := lower(trim(COALESCE(new_role, '')));
    IF clean_role NOT IN ('admin', 'manager', 'user') THEN
        RAISE EXCEPTION 'Rôle invalide : % (valeurs autorisées: admin, manager, user)', new_role;
    END IF;

    UPDATE auth.users
    SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', clean_role),
        updated_at = now()
    WHERE id = target_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Utilisateur Supabase introuvable : %', target_user_id;
    END IF;

    -- En cas de rétrogradation en utilisateur standard, révoquer immédiatement toutes ses sessions actives
    IF clean_role = 'user' THEN
        DELETE FROM auth.sessions WHERE user_id = target_user_id;
    END IF;
END;
$$;

-- 6. Révocation stricte d'exécution sur PUBLIC, anon, authenticated (Moindre privilège absolu)
REVOKE ALL ON FUNCTION shieldnet_auth.custom_access_token_hook(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION shieldnet_auth.before_user_created_guard(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION shieldnet_auth.is_privileged_aal2(text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION shieldnet_auth.set_user_role(uuid, text) FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA shieldnet_auth FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA shieldnet_auth FROM authenticated;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
        GRANT EXECUTE ON FUNCTION shieldnet_auth.custom_access_token_hook(jsonb) TO supabase_auth_admin;
        GRANT EXECUTE ON FUNCTION shieldnet_auth.before_user_created_guard(jsonb) TO supabase_auth_admin;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        GRANT USAGE ON SCHEMA shieldnet_auth TO service_role;
        GRANT EXECUTE ON FUNCTION shieldnet_auth.set_user_role(uuid, text) TO service_role;
    END IF;
END $$;

COMMIT;
