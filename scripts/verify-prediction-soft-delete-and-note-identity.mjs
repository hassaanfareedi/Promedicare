/**
 * Static checks that migration 0038 still encodes the critical guards.
 * Run: node scripts/verify-prediction-soft-delete-and-note-identity.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0038_lock_prediction_soft_delete_and_note_identity.sql"),
  "utf8",
);

const required = [
  "guard_prediction_identity_change",
  "Predictions cannot be soft-deleted this way",
  "new.deleted_at is distinct from old.deleted_at",
  "guard_consultation_note_identity_change",
  "Consultation note appointment, patient, or doctor cannot be reassigned",
  "new.appointment_id is distinct from old.appointment_id",
  "new.patient_id is distinct from old.patient_id",
  "new.doctor_id is distinct from old.doctor_id",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

const predFn = sql.match(
  /create or replace function public\.guard_prediction_identity_change\(\)[\s\S]*?\$\$;/,
);
assert.ok(predFn, "guard_prediction_identity_change missing");
assert.match(predFn[0], /deleted_at/);
assert.match(predFn[0], /patient_id/);
assert.match(predFn[0], /hospital_id/);
assert.match(predFn[0], /created_by/);

const noteFn = sql.match(
  /create or replace function public\.guard_consultation_note_identity_change\(\)[\s\S]*?\$\$;/,
);
assert.ok(noteFn, "guard_consultation_note_identity_change missing");
assert.match(noteFn[0], /appointment_id/);
assert.doesNotMatch(noteFn[0], /subjective|diagnosis|prescription/);

console.log("ok: 0038 prediction soft-delete freeze + note identity freeze present");
