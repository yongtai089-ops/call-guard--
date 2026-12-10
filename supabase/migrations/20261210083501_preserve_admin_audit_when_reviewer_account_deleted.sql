-- Applied to the Call Guard production project as migration
-- 20261210083501_preserve_admin_audit_when_reviewer_account_deleted.
--
-- Keep moderation audit records when a reviewer deletes their account.
-- The reviewer identity is anonymized by setting admin_user_id to NULL.
ALTER TABLE private.admin_audit_log
  ALTER COLUMN admin_user_id DROP NOT NULL;

ALTER TABLE private.admin_audit_log
  DROP CONSTRAINT admin_audit_log_admin_user_id_fkey;

ALTER TABLE private.admin_audit_log
  ADD CONSTRAINT admin_audit_log_admin_user_id_fkey
  FOREIGN KEY (admin_user_id)
  REFERENCES auth.users(id)
  ON DELETE SET NULL;

COMMENT ON COLUMN private.admin_audit_log.admin_user_id IS
  'Reviewer Auth user ID; set to NULL if the reviewer deletes their account so the audit event remains without retaining a deleted identity.';
