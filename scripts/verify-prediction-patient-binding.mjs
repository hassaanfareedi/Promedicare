/**
 * Static checks that migration 0037 still encodes the critical guards.
 * Run: node scripts/verify-prediction-patient-binding.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0037_lock_prediction_patient_binding.sql"),
  "utf8",
);

const required = [
  "guard_prediction_identity_change",
  "Prediction patient, hospital, or author cannot be reassigned this way",
  "guard_appointment_prediction_patient",
  "Appointment screening must belong to the appointment patient",
  "pr.patient_id = new.patient_id",
  "before insert or update of prediction_id, patient_id",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

assert.match(sql, /new\.patient_id is distinct from old\.patient_id/);
assert.match(sql, /new\.hospital_id is distinct from old\.hospital_id/);
assert.match(sql, /new\.created_by is distinct from old\.created_by/);

// Executable body must require prediction.patient_id = appointment.patient_id
// (not the weaker created_by OR used by book_appointment today).
const bindFn = sql.match(
  /create or replace function public\.guard_appointment_prediction_patient\(\)[\s\S]*?\$\$;/,
);
assert.ok(bindFn, "guard_appointment_prediction_patient missing");
assert.match(bindFn[0], /pr\.patient_id = new\.patient_id/);
assert.doesNotMatch(bindFn[0], /created_by/);

console.log("ok: 0037 prediction identity freeze + appointment screening bind present");
