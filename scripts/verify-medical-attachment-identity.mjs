/**
 * Static checks that migration 0039 still encodes the critical guards.
 * Run: node scripts/verify-medical-attachment-identity.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0039_lock_medical_attachment_identity.sql"),
  "utf8",
);

const required = [
  "guard_medical_attachment_identity_change",
  "Medical attachment patient, appointment, hospital, uploader, or file path cannot be reassigned",
  "Medical attachments cannot be soft-deleted this way",
  "new.patient_id is distinct from old.patient_id",
  "new.appointment_id is distinct from old.appointment_id",
  "new.hospital_id is distinct from old.hospital_id",
  "new.uploaded_by is distinct from old.uploaded_by",
  "new.file_path is distinct from old.file_path",
  "new.deleted_at is distinct from old.deleted_at",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

const fn = sql.match(
  /create or replace function public\.guard_medical_attachment_identity_change\(\)[\s\S]*?\$\$;/,
);
assert.ok(fn, "guard_medical_attachment_identity_change missing");
assert.match(fn[0], /patient_id/);
assert.match(fn[0], /appointment_id/);
assert.match(fn[0], /hospital_id/);
assert.match(fn[0], /uploaded_by/);
assert.match(fn[0], /file_path/);
assert.match(fn[0], /deleted_at/);
assert.doesNotMatch(fn[0], /file_name|mime_type|kind/);

console.log("ok: 0039 medical attachment identity + soft-delete freeze present");
