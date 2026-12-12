-- =============================================================================
-- ShieldNet Defense-in-Depth : RLS & Verrouillage des Nouvelles Tables
-- Protège shield_api_supporttransaction, shield_api_aidecisionproposal,
-- shield_api_immunenumberregistry et token_blacklist_* contre tout accès direct
-- PostgREST ou compromission latérale (CWE-284 / CWE-89).
-- =============================================================================

BEGIN;

-- 1. Activation et forçage RLS sur toutes les tables récentes du schéma public
ALTER TABLE IF EXISTS "shield_api_supporttransaction" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_supporttransaction" FORCE ROW LEVEL SECURITY;

ALTER TABLE IF EXISTS "shield_api_aidecisionproposal" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_aidecisionproposal" FORCE ROW LEVEL SECURITY;

ALTER TABLE IF EXISTS "shield_api_immunenumberregistry" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "shield_api_immunenumberregistry" FORCE ROW LEVEL SECURITY;

ALTER TABLE IF EXISTS "token_blacklist_outstandingtoken" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "token_blacklist_outstandingtoken" FORCE ROW LEVEL SECURITY;

ALTER TABLE IF EXISTS "token_blacklist_blacklistedtoken" ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS "token_blacklist_blacklistedtoken" FORCE ROW LEVEL SECURITY;

-- 2. Révocation stricte de tous les droits pour anon et authenticated
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM authenticated;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM authenticated;
    END IF;
END $$;

-- 3. Politiques RESTRICTIVE Deny-by-Default (zéro fuite même si un GRANT est ajouté par erreur)
DO $$
DECLARE
    tbl text;
    pol text;
    target_tables text[] := ARRAY[
        'shield_api_supporttransaction',
        'shield_api_aidecisionproposal',
        'shield_api_immunenumberregistry',
        'token_blacklist_outstandingtoken',
        'token_blacklist_blacklistedtoken'
    ];
BEGIN
    FOREACH tbl IN ARRAY target_tables LOOP
        IF to_regclass(format('public.%I', tbl)) IS NOT NULL THEN
            pol := 'deny_direct_access_' || tbl;
            IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = tbl AND policyname = pol) THEN
                EXECUTE format(
                    'CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR ALL TO public USING (false) WITH CHECK (false);',
                    pol, tbl
                );
            END IF;
        END IF;
    END LOOP;
END $$;

-- 4. Immuabilité WORM au niveau base de données sur shield_api_supporttransaction & shield_api_auditlog
-- Même une injection SQL ou un accès applicatif compromis ne peut ni UPDATE ni DELETE ces registres.
CREATE OR REPLACE FUNCTION shieldnet_auth.prevent_worm_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
    RAISE EXCEPTION 'WORM Violation: modification ou suppression interdite sur la table %', TG_TABLE_NAME;
END;
$$;

REVOKE ALL ON FUNCTION shieldnet_auth.prevent_worm_mutation() FROM PUBLIC;

DO $$
BEGIN
    IF to_regclass('public.shield_api_supporttransaction') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_worm_supporttransaction ON public.shield_api_supporttransaction;
        CREATE TRIGGER trg_worm_supporttransaction
            BEFORE UPDATE OR DELETE ON public.shield_api_supporttransaction
            FOR EACH ROW EXECUTE FUNCTION shieldnet_auth.prevent_worm_mutation();
    END IF;

    IF to_regclass('public.shield_api_auditlog') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_worm_auditlog ON public.shield_api_auditlog;
        CREATE TRIGGER trg_worm_auditlog
            BEFORE UPDATE OR DELETE ON public.shield_api_auditlog
            FOR EACH ROW EXECUTE FUNCTION shieldnet_auth.prevent_worm_mutation();
    END IF;
END $$;

COMMIT;
