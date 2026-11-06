-- =============================================================================
-- ShieldNet Supabase PostgreSQL Schema & Realtime Replication
-- =============================================================================

BEGIN;
--
-- Create model ContentType
--
CREATE TABLE "django_content_type" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(100) NOT NULL, "app_label" varchar(100) NOT NULL, "model" varchar(100) NOT NULL);
--
-- Alter unique_together for contenttype (1 constraint(s))
--
CREATE UNIQUE INDEX "django_content_type_app_label_model_76bd3d3b_uniq" ON "django_content_type" ("app_label", "model");
COMMIT;
BEGIN;
--
-- Change Meta options on contenttype
--
-- (no-op)
--
-- Alter field name on contenttype
--
CREATE TABLE "new__django_content_type" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(100) NULL, "app_label" varchar(100) NOT NULL, "model" varchar(100) NOT NULL);
INSERT INTO "new__django_content_type" ("id", "app_label", "model", "name") SELECT "id", "app_label", "model", "name" FROM "django_content_type";
DROP TABLE "django_content_type";
ALTER TABLE "new__django_content_type" RENAME TO "django_content_type";
CREATE UNIQUE INDEX "django_content_type_app_label_model_76bd3d3b_uniq" ON "django_content_type" ("app_label", "model");
--
-- Raw Python operation
--
-- THIS OPERATION CANNOT BE WRITTEN AS SQL
--
-- Remove field name from contenttype
--
ALTER TABLE "django_content_type" DROP COLUMN "name";
COMMIT;
BEGIN;
--
-- Create model Permission
--
CREATE TABLE "auth_permission" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(50) NOT NULL, "content_type_id" integer NOT NULL REFERENCES "django_content_type" ("id") DEFERRABLE INITIALLY DEFERRED, "codename" varchar(100) NOT NULL);
--
-- Create model Group
--
CREATE TABLE "auth_group" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(80) NOT NULL UNIQUE);
CREATE TABLE "auth_group_permissions" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "group_id" integer NOT NULL REFERENCES "auth_group" ("id") DEFERRABLE INITIALLY DEFERRED, "permission_id" integer NOT NULL REFERENCES "auth_permission" ("id") DEFERRABLE INITIALLY DEFERRED);
--
-- Create model User
--
CREATE TABLE "auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "password" varchar(128) NOT NULL, "last_login" datetime NOT NULL, "is_superuser" bool NOT NULL, "username" varchar(30) NOT NULL UNIQUE, "first_name" varchar(30) NOT NULL, "last_name" varchar(30) NOT NULL, "email" varchar(75) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
CREATE TABLE "auth_user_groups" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "user_id" integer NOT NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED, "group_id" integer NOT NULL REFERENCES "auth_group" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE "auth_user_user_permissions" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "user_id" integer NOT NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED, "permission_id" integer NOT NULL REFERENCES "auth_permission" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE UNIQUE INDEX "auth_permission_content_type_id_codename_01ab375a_uniq" ON "auth_permission" ("content_type_id", "codename");
CREATE INDEX "auth_permission_content_type_id_2f476e4b" ON "auth_permission" ("content_type_id");
CREATE UNIQUE INDEX "auth_group_permissions_group_id_permission_id_0cd325b0_uniq" ON "auth_group_permissions" ("group_id", "permission_id");
CREATE INDEX "auth_group_permissions_group_id_b120cbf9" ON "auth_group_permissions" ("group_id");
CREATE INDEX "auth_group_permissions_permission_id_84c5c92e" ON "auth_group_permissions" ("permission_id");
CREATE UNIQUE INDEX "auth_user_groups_user_id_group_id_94350c0c_uniq" ON "auth_user_groups" ("user_id", "group_id");
CREATE INDEX "auth_user_groups_user_id_6a12ed8b" ON "auth_user_groups" ("user_id");
CREATE INDEX "auth_user_groups_group_id_97559544" ON "auth_user_groups" ("group_id");
CREATE UNIQUE INDEX "auth_user_user_permissions_user_id_permission_id_14a6b632_uniq" ON "auth_user_user_permissions" ("user_id", "permission_id");
CREATE INDEX "auth_user_user_permissions_user_id_a95ead1b" ON "auth_user_user_permissions" ("user_id");
CREATE INDEX "auth_user_user_permissions_permission_id_1fbb5f2c" ON "auth_user_user_permissions" ("permission_id");
COMMIT;
BEGIN;
--
-- Alter field name on permission
--
CREATE TABLE "new__auth_permission" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(255) NOT NULL, "content_type_id" integer NOT NULL REFERENCES "django_content_type" ("id") DEFERRABLE INITIALLY DEFERRED, "codename" varchar(100) NOT NULL);
INSERT INTO "new__auth_permission" ("id", "content_type_id", "codename", "name") SELECT "id", "content_type_id", "codename", "name" FROM "auth_permission";
DROP TABLE "auth_permission";
ALTER TABLE "new__auth_permission" RENAME TO "auth_permission";
CREATE UNIQUE INDEX "auth_permission_content_type_id_codename_01ab375a_uniq" ON "auth_permission" ("content_type_id", "codename");
CREATE INDEX "auth_permission_content_type_id_2f476e4b" ON "auth_permission" ("content_type_id");
COMMIT;
BEGIN;
--
-- Alter field email on user
--
CREATE TABLE "new__auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "email" varchar(254) NOT NULL, "password" varchar(128) NOT NULL, "last_login" datetime NOT NULL, "is_superuser" bool NOT NULL, "username" varchar(30) NOT NULL UNIQUE, "first_name" varchar(30) NOT NULL, "last_name" varchar(30) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
INSERT INTO "new__auth_user" ("id", "password", "last_login", "is_superuser", "username", "first_name", "last_name", "is_staff", "is_active", "date_joined", "email") SELECT "id", "password", "last_login", "is_superuser", "username", "first_name", "last_name", "is_staff", "is_active", "date_joined", "email" FROM "auth_user";
DROP TABLE "auth_user";
ALTER TABLE "new__auth_user" RENAME TO "auth_user";
COMMIT;
BEGIN;
--
-- Alter field username on user
--
-- (no-op)
COMMIT;
BEGIN;
--
-- Alter field last_login on user
--
CREATE TABLE "new__auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "last_login" datetime NULL, "password" varchar(128) NOT NULL, "is_superuser" bool NOT NULL, "username" varchar(30) NOT NULL UNIQUE, "first_name" varchar(30) NOT NULL, "last_name" varchar(30) NOT NULL, "email" varchar(254) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
INSERT INTO "new__auth_user" ("id", "password", "is_superuser", "username", "first_name", "last_name", "email", "is_staff", "is_active", "date_joined", "last_login") SELECT "id", "password", "is_superuser", "username", "first_name", "last_name", "email", "is_staff", "is_active", "date_joined", "last_login" FROM "auth_user";
DROP TABLE "auth_user";
ALTER TABLE "new__auth_user" RENAME TO "auth_user";
COMMIT;
BEGIN;
--
-- Alter field username on user
--
-- (no-op)
COMMIT;
BEGIN;
--
-- Alter field username on user
--
CREATE TABLE "new__auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "username" varchar(150) NOT NULL UNIQUE, "password" varchar(128) NOT NULL, "last_login" datetime NULL, "is_superuser" bool NOT NULL, "first_name" varchar(30) NOT NULL, "last_name" varchar(30) NOT NULL, "email" varchar(254) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
INSERT INTO "new__auth_user" ("id", "password", "last_login", "is_superuser", "first_name", "last_name", "email", "is_staff", "is_active", "date_joined", "username") SELECT "id", "password", "last_login", "is_superuser", "first_name", "last_name", "email", "is_staff", "is_active", "date_joined", "username" FROM "auth_user";
DROP TABLE "auth_user";
ALTER TABLE "new__auth_user" RENAME TO "auth_user";
COMMIT;
BEGIN;
--
-- Alter field last_name on user
--
CREATE TABLE "new__auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "last_name" varchar(150) NOT NULL, "password" varchar(128) NOT NULL, "last_login" datetime NULL, "is_superuser" bool NOT NULL, "username" varchar(150) NOT NULL UNIQUE, "first_name" varchar(30) NOT NULL, "email" varchar(254) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
INSERT INTO "new__auth_user" ("id", "password", "last_login", "is_superuser", "username", "first_name", "email", "is_staff", "is_active", "date_joined", "last_name") SELECT "id", "password", "last_login", "is_superuser", "username", "first_name", "email", "is_staff", "is_active", "date_joined", "last_name" FROM "auth_user";
DROP TABLE "auth_user";
ALTER TABLE "new__auth_user" RENAME TO "auth_user";
COMMIT;
BEGIN;
--
-- Alter field name on group
--
CREATE TABLE "new__auth_group" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "name" varchar(150) NOT NULL UNIQUE);
INSERT INTO "new__auth_group" ("id", "name") SELECT "id", "name" FROM "auth_group";
DROP TABLE "auth_group";
ALTER TABLE "new__auth_group" RENAME TO "auth_group";
COMMIT;
BEGIN;
--
-- Raw Python operation
--
-- THIS OPERATION CANNOT BE WRITTEN AS SQL
COMMIT;
BEGIN;
--
-- Alter field first_name on user
--
CREATE TABLE "new__auth_user" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "first_name" varchar(150) NOT NULL, "password" varchar(128) NOT NULL, "last_login" datetime NULL, "is_superuser" bool NOT NULL, "username" varchar(150) NOT NULL UNIQUE, "last_name" varchar(150) NOT NULL, "email" varchar(254) NOT NULL, "is_staff" bool NOT NULL, "is_active" bool NOT NULL, "date_joined" datetime NOT NULL);
INSERT INTO "new__auth_user" ("id", "password", "last_login", "is_superuser", "username", "last_name", "email", "is_staff", "is_active", "date_joined", "first_name") SELECT "id", "password", "last_login", "is_superuser", "username", "last_name", "email", "is_staff", "is_active", "date_joined", "first_name" FROM "auth_user";
DROP TABLE "auth_user";
ALTER TABLE "new__auth_user" RENAME TO "auth_user";
COMMIT;
BEGIN;
--
-- Create model LogEntry
--
CREATE TABLE "django_admin_log" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "action_time" datetime NOT NULL, "object_id" text NULL, "object_repr" varchar(200) NOT NULL, "action_flag" smallint unsigned NOT NULL CHECK ("action_flag" >= 0), "change_message" text NOT NULL, "content_type_id" integer NULL REFERENCES "django_content_type" ("id") DEFERRABLE INITIALLY DEFERRED, "user_id" integer NOT NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE INDEX "django_admin_log_content_type_id_c4bce8eb" ON "django_admin_log" ("content_type_id");
CREATE INDEX "django_admin_log_user_id_c564eba6" ON "django_admin_log" ("user_id");
COMMIT;
BEGIN;
--
-- Alter field action_time on logentry
--
CREATE TABLE "new__django_admin_log" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "action_time" datetime NOT NULL, "object_id" text NULL, "object_repr" varchar(200) NOT NULL, "action_flag" smallint unsigned NOT NULL CHECK ("action_flag" >= 0), "change_message" text NOT NULL, "content_type_id" integer NULL REFERENCES "django_content_type" ("id") DEFERRABLE INITIALLY DEFERRED, "user_id" integer NOT NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
INSERT INTO "new__django_admin_log" ("id", "object_id", "object_repr", "action_flag", "change_message", "content_type_id", "user_id", "action_time") SELECT "id", "object_id", "object_repr", "action_flag", "change_message", "content_type_id", "user_id", "action_time" FROM "django_admin_log";
DROP TABLE "django_admin_log";
ALTER TABLE "new__django_admin_log" RENAME TO "django_admin_log";
CREATE INDEX "django_admin_log_content_type_id_c4bce8eb" ON "django_admin_log" ("content_type_id");
CREATE INDEX "django_admin_log_user_id_c564eba6" ON "django_admin_log" ("user_id");
COMMIT;
BEGIN;
--
-- Alter field action_flag on logentry
--
-- (no-op)
COMMIT;
BEGIN;
--
-- Create model Session
--
CREATE TABLE "django_session" ("session_key" varchar(40) NOT NULL PRIMARY KEY, "session_data" text NOT NULL, "expire_date" datetime NOT NULL);
CREATE INDEX "django_session_expire_date_a5c62663" ON "django_session" ("expire_date");
COMMIT;
BEGIN;
--
-- Create model BlacklistedNumber
--
CREATE TABLE "shield_api_blacklistednumber" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "phone_hash" varchar(64) NOT NULL UNIQUE, "masked_number" varchar(30) NULL, "category" varchar(30) NOT NULL, "risk_score" integer NOT NULL, "reports_count" integer NOT NULL, "is_blocked" bool NOT NULL, "is_whitelisted" bool NOT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL);
--
-- Create model SpamReport
--
CREATE TABLE "shield_api_spamreport" ("id" char(32) NOT NULL PRIMARY KEY, "phone_hash" varchar(64) NOT NULL, "category" varchar(30) NOT NULL, "comment" text NULL, "created_at" datetime NOT NULL, "reporter_id" integer NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE INDEX "shield_api_spamreport_phone_hash_88ee829f" ON "shield_api_spamreport" ("phone_hash");
CREATE INDEX "shield_api_spamreport_reporter_id_fb3587c1" ON "shield_api_spamreport" ("reporter_id");
COMMIT;
BEGIN;
--
-- Add field consensus_score to blacklistednumber
--
CREATE TABLE "new__shield_api_blacklistednumber" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "consensus_score" real NOT NULL, "phone_hash" varchar(64) NOT NULL UNIQUE, "masked_number" varchar(30) NULL, "category" varchar(30) NOT NULL, "risk_score" integer NOT NULL, "reports_count" integer NOT NULL, "is_blocked" bool NOT NULL, "is_whitelisted" bool NOT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL);
INSERT INTO "new__shield_api_blacklistednumber" ("id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", "consensus_score") SELECT "id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", 0.0 FROM "shield_api_blacklistednumber";
DROP TABLE "shield_api_blacklistednumber";
ALTER TABLE "new__shield_api_blacklistednumber" RENAME TO "shield_api_blacklistednumber";
--
-- Add field safe_reports_count to blacklistednumber
--
CREATE TABLE "new__shield_api_blacklistednumber" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "phone_hash" varchar(64) NOT NULL UNIQUE, "masked_number" varchar(30) NULL, "category" varchar(30) NOT NULL, "risk_score" integer NOT NULL, "reports_count" integer NOT NULL, "is_blocked" bool NOT NULL, "is_whitelisted" bool NOT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL, "consensus_score" real NOT NULL, "safe_reports_count" integer NOT NULL);
INSERT INTO "new__shield_api_blacklistednumber" ("id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", "consensus_score", "safe_reports_count") SELECT "id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", "consensus_score", 0 FROM "shield_api_blacklistednumber";
DROP TABLE "shield_api_blacklistednumber";
ALTER TABLE "new__shield_api_blacklistednumber" RENAME TO "shield_api_blacklistednumber";
--
-- Add field whitelist_reason to blacklistednumber
--
CREATE TABLE "new__shield_api_blacklistednumber" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "phone_hash" varchar(64) NOT NULL UNIQUE, "masked_number" varchar(30) NULL, "category" varchar(30) NOT NULL, "risk_score" integer NOT NULL, "reports_count" integer NOT NULL, "is_blocked" bool NOT NULL, "is_whitelisted" bool NOT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL, "consensus_score" real NOT NULL, "safe_reports_count" integer NOT NULL, "whitelist_reason" varchar(50) NULL);
INSERT INTO "new__shield_api_blacklistednumber" ("id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", "consensus_score", "safe_reports_count", "whitelist_reason") SELECT "id", "phone_hash", "masked_number", "category", "risk_score", "reports_count", "is_blocked", "is_whitelisted", "created_at", "updated_at", "consensus_score", "safe_reports_count", '' FROM "shield_api_blacklistednumber";
DROP TABLE "shield_api_blacklistednumber";
ALTER TABLE "new__shield_api_blacklistednumber" RENAME TO "shield_api_blacklistednumber";
--
-- Alter field is_whitelisted on blacklistednumber
--
-- (no-op)
--
-- Create model SafeReport
--
CREATE TABLE "shield_api_safereport" ("id" char(32) NOT NULL PRIMARY KEY, "phone_hash" varchar(64) NOT NULL, "reason" varchar(30) NOT NULL, "comment" text NULL, "ip_address" char(39) NULL, "created_at" datetime NOT NULL, "reporter_id" integer NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE INDEX "shield_api_safereport_phone_hash_5d4ee4e0" ON "shield_api_safereport" ("phone_hash");
CREATE INDEX "shield_api_safereport_reporter_id_83778e5f" ON "shield_api_safereport" ("reporter_id");
COMMIT;
BEGIN;
--
-- Create model AuditLog
--
CREATE TABLE "shield_api_auditlog" ("id" char(32) NOT NULL PRIMARY KEY, "action" varchar(40) NOT NULL, "details" text NOT NULL, "target_hash" varchar(64) NOT NULL, "source" varchar(20) NOT NULL, "created_at" datetime NOT NULL, "user_id" integer NULL REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE INDEX "shield_api_auditlog_user_id_014a3548" ON "shield_api_auditlog" ("user_id");
COMMIT;
BEGIN;
--
-- Alter field phone_hash on blacklistednumber
--
-- (no-op)
--
-- Alter field phone_hash on safereport
--
-- (no-op)
--
-- Alter field phone_hash on spamreport
--
-- (no-op)
--
-- Create index idx_audit_action_created on field(s) action, created_at of model auditlog
--
CREATE INDEX "idx_audit_action_created" ON "shield_api_auditlog" ("action", "created_at");
--
-- Create index idx_audit_hash_created on field(s) target_hash, created_at of model auditlog
--
CREATE INDEX "idx_audit_hash_created" ON "shield_api_auditlog" ("target_hash", "created_at");
--
-- Create index idx_bl_active_filter on field(s) is_blocked, is_whitelisted, risk_score of model blacklistednumber
--
CREATE INDEX "idx_bl_active_filter" ON "shield_api_blacklistednumber" ("is_blocked", "is_whitelisted", "risk_score");
--
-- Create index idx_bl_updated_at on field(s) updated_at of model blacklistednumber
--
CREATE INDEX "idx_bl_updated_at" ON "shield_api_blacklistednumber" ("updated_at");
--
-- Create index idx_bl_hash_blocked on field(s) phone_hash, is_blocked of model blacklistednumber
--
CREATE INDEX "idx_bl_hash_blocked" ON "shield_api_blacklistednumber" ("phone_hash", "is_blocked");
--
-- Create index idx_safe_hash_created on field(s) phone_hash, created_at of model safereport
--
CREATE INDEX "idx_safe_hash_created" ON "shield_api_safereport" ("phone_hash", "created_at");
--
-- Create index idx_safe_reason_created on field(s) reason, created_at of model safereport
--
CREATE INDEX "idx_safe_reason_created" ON "shield_api_safereport" ("reason", "created_at");
--
-- Create index idx_spam_hash_created on field(s) phone_hash, created_at of model spamreport
--
CREATE INDEX "idx_spam_hash_created" ON "shield_api_spamreport" ("phone_hash", "created_at");
--
-- Create index idx_spam_cat_created on field(s) category, created_at of model spamreport
--
CREATE INDEX "idx_spam_cat_created" ON "shield_api_spamreport" ("category", "created_at");
COMMIT;
BEGIN;
--
-- Create model UserProfile
--
CREATE TABLE "shield_api_userprofile" ("id" integer NOT NULL PRIMARY KEY AUTOINCREMENT, "country" varchar(2) NOT NULL, "province_or_state" varchar(50) NOT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL, "user_id" integer NOT NULL UNIQUE REFERENCES "auth_user" ("id") DEFERRABLE INITIALLY DEFERRED);
CREATE INDEX "shield_api_userprofile_country_2a37fb1a" ON "shield_api_userprofile" ("country");
CREATE INDEX "shield_api_userprofile_province_or_state_be93be56" ON "shield_api_userprofile" ("province_or_state");
CREATE INDEX "idx_profile_region" ON "shield_api_userprofile" ("country", "province_or_state");
COMMIT;
BEGIN;
--
-- Alter field action on auditlog
--
-- (no-op)
COMMIT;

-- =============================================================================
-- Durcissement Row Level Security (RLS) & Supabase Realtime
-- =============================================================================


-- 1. Activation de Row Level Security (RLS) sur toutes les tables exposées
ALTER TABLE IF EXISTS shield_api_blacklistednumber ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS shield_api_spamreport ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS shield_api_safereport ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS shield_api_auditlog ENABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS shield_api_userprofile ENABLE ROW LEVEL SECURITY;

-- 2. Politiques RLS pour la Liste Noire (Lecture publique pour le filtrage mobile)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE policyname = 'Allow public read active blacklisted numbers'
        AND tablename = 'shield_api_blacklistednumber'
    ) THEN
        CREATE POLICY "Allow public read active blacklisted numbers"
            ON shield_api_blacklistednumber
            FOR SELECT
            TO anon, authenticated
            USING (is_blocked = true AND is_whitelisted = false);
    END IF;
END $$;

-- 3. Politiques RLS pour les signalements utilisateurs (Insertion par utilisateur authentifié)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE policyname = 'Allow authenticated users submit spam reports'
        AND tablename = 'shield_api_spamreport'
    ) THEN
        CREATE POLICY "Allow authenticated users submit spam reports"
            ON shield_api_spamreport
            FOR INSERT
            TO authenticated
            WITH CHECK (true);
    END IF;
END $$;

-- 4. Publication Realtime Supabase pour diffusion instantanée vers l'application Flutter
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND tablename = 'shield_api_blacklistednumber'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE shield_api_blacklistednumber;
        END IF;
    END IF;
END $$;
