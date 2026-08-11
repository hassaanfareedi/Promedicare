/**
 * Static checks that migration 0036 still encodes the critical guards.
 * Run: node scripts/verify-receptionist-notes-and-prediction-hospital.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0036_lock_receptionist_notes_and_prediction_hospital.sql"),
  "utf8",
);

const required = [
  "notes_select",
  "predictions_insert",
  "public.current_role() in ('doctor', 'hospital_admin')",
  "patient_id = public.current_patient_id()",
  "p.hospital_id is not distinct from hospital_id",
  "created_by = auth.uid()",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

const notesPolicy = sql.match(
  /create policy notes_select[\s\S]*?(?=create policy predictions_insert|$)/,
);
assert.ok(notesPolicy, "notes_select policy missing");
assert.doesNotMatch(notesPolicy[0], /is_staff\s*\(/);
assert.match(notesPolicy[0], /can_access_appointment/);

const insertPolicy = sql.match(/create policy predictions_insert[\s\S]*$/);
assert.ok(insertPolicy, "predictions_insert policy missing");
assert.doesNotMatch(insertPolicy[0], /can_access_patient/);
assert.match(insertPolicy[0], /hospital_id is not distinct from hospital_id/);

console.log("ok: 0036 receptionist notes + prediction hospital insert guards present");
