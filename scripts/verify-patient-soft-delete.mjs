/**
 * Static checks that migration 0040 still encodes the critical guards.
 * Run: node scripts/verify-patient-soft-delete.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0040_lock_patient_soft_delete.sql"),
  "utf8",
);
const reception = readFileSync(
  join(root, "src/features/reception/actions.ts"),
  "utf8",
);

const required = [
  "guard_patient_soft_delete",
  "Patient charts cannot be soft-deleted this way",
  "new.deleted_at is not distinct from old.deleted_at",
  "auth.uid() is null",
  "public.is_super_admin()",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

const fn = sql.match(
  /create or replace function public\.guard_patient_soft_delete\(\)[\s\S]*?\$\$;/,
);
assert.ok(fn, "guard_patient_soft_delete missing");
assert.match(fn[0], /deleted_at/);
assert.doesNotMatch(fn[0], /profile_id|hospital_id|full_name/);

assert.match(reception, /async function softDeleteOrphanPatient/);
assert.match(reception, /createAdminClient/);
assert.match(reception, /await softDeleteOrphanPatient\(patient\.id\)/);
assert.match(reception, /await softDeleteOrphanPatient\(createdPatientId\)/);
assert.equal(
  (reception.match(/\.update\(\{\s*deleted_at:/g) ?? []).length,
  1,
  "expected a single deleted_at update (inside softDeleteOrphanPatient)",
);

console.log("ok: 0040 patient soft-delete freeze + admin orphan rollback present");
