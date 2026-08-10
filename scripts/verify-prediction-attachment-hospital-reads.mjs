/**
 * Static checks that migration 0035 still encodes the critical guards.
 * Run: node scripts/verify-prediction-attachment-hospital-reads.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0035_lock_prediction_attachment_hospital_reads.sql"),
  "utf8",
);

const required = [
  "predictions_select",
  "predictions_update",
  "attachments_select",
  "patient_id = public.current_patient_id()",
  "hospital_id = public.current_hospital_id()",
  "hospital_id is null",
  "public.current_role() in ('doctor', 'hospital_admin')",
  "p.hospital_id = public.current_hospital_id()",
  "p.profile_id = auth.uid()",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

// Staff prediction SELECT must NOT fall back to can_access_patient (appointment
// branch is the cross-hospital leak). Presence in comments is fine; the policy
// body after "create policy predictions_select" must not call it.
const selectPolicy = sql.match(
  /create policy predictions_select[\s\S]*?(?=create policy predictions_update|create policy attachments_select|$)/,
);
assert.ok(selectPolicy, "predictions_select policy missing");
assert.doesNotMatch(selectPolicy[0], /can_access_patient/);

const updatePolicy = sql.match(
  /create policy predictions_update[\s\S]*?(?=create policy attachments_select|$)/,
);
assert.ok(updatePolicy, "predictions_update policy missing");
assert.doesNotMatch(updatePolicy[0], /can_access_patient/);

const attachPolicy = sql.match(/create policy attachments_select[\s\S]*$/);
assert.ok(attachPolicy, "attachments_select policy missing");
assert.doesNotMatch(attachPolicy[0], /can_access_patient/);
assert.match(attachPolicy[0], /hospital_id = public\.current_hospital_id\(\)/);

console.log("ok: 0035 prediction/attachment hospital-read guards present");
