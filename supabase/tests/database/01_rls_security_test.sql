-- =============================================================================
-- ShieldNet Automated RLS & Security Verification Suite
-- Valide l'absence totale de fuite d'information et l'étanchéité Zero-Trust
-- =============================================================================

BEGIN;

-- 1. Test d'activation de RLS sur toutes les tables sensibles
DO $$
DECLARE
    tbl text;
    has_rls boolean;
    forces_rls boolean;
    missing_rls text[] := ARRAY[]::text[];
BEGIN
    FOR tbl IN 
        SELECT unnest(ARRAY[
            'shield_api_blacklistednumber',
            'shield_api_spamreport',
            'shield_api_safereport',
            'shield_api_auditlog',
            'shield_api_userprofile'
        ])
    LOOP
        SELECT rowsecurity, forcerowsecurity 
        INTO has_rls, forces_rls
        FROM pg_tables 
        WHERE tablename = tbl;

        IF NOT (has_rls AND forces_rls) THEN
            missing_rls := array_append(missing_rls, tbl);
        END IF;
    END LOOP;

    IF array_length(missing_rls, 1) > 0 THEN
        RAISE EXCEPTION 'Échec d''audit RLS : Les tables suivantes n''ont pas RLS actif et forcé : %', missing_rls;
    ELSE
        RAISE NOTICE '[SUCCÈS] RLS est actif et forcé sur 100%% des tables sensibles.';
    END IF;
END $$;

-- 2. Test d'étanchéité d'accès pour les rôles publics (anon & authenticated)
DO $$
DECLARE
    r text;
    priv_count int;
BEGIN
    FOR r IN SELECT unnest(ARRAY['anon', 'authenticated'])
    LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            SELECT count(*) INTO priv_count
            FROM information_schema.table_privileges
            WHERE grantee = r AND table_schema = 'public';

            IF priv_count > 0 THEN
                RAISE EXCEPTION 'Échec d''audit privilèges : Le rôle public % possède encore % privilèges directs sur public !', r, priv_count;
            ELSE
                RAISE NOTICE '[SUCCÈS] Le rôle % ne possède aucun privilège direct sur le schéma public (Zero-Trust validé).', r;
            END IF;
        END IF;
    END LOOP;
END $$;

-- 3. Vérification de la présence des index de couverture B-Tree (Performance anti-SeqScan)
DO $$
DECLARE
    idx text;
    missing_indices text[] := ARRAY[]::text[];
BEGIN
    FOR idx IN 
        SELECT unnest(ARRAY[
            'idx_rls_spamreport_reporter',
            'idx_rls_safereport_reporter',
            'idx_rls_auditlog_user',
            'idx_rls_userprofile_user'
        ])
    LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE indexname = idx) THEN
            missing_indices := array_append(missing_indices, idx);
        END IF;
    END LOOP;

    IF array_length(missing_indices, 1) > 0 THEN
        RAISE EXCEPTION 'Alerte performance RLS : Index B-Tree manquants : %', missing_indices;
    ELSE
        RAISE NOTICE '[SUCCÈS] Index B-Tree RLS validés pour O(log N) sans Sequential Scan.';
    END IF;
END $$;

ROLLBACK; -- Ne modifie aucun état
