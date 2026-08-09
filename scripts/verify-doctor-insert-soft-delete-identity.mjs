/**
 * Static checks that migration 0034 still encodes the critical guards.
 * Run: node scripts/verify-doctor-insert-soft-delete-identity.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sql = readFileSync(
  join(root, "supabase/migrations/0034_lock_doctor_insert_and_soft_delete_identity.sql"),
  "utf8",
);

const required = [
  "deleted_at is null",
  "guard_profile_deleted_at_change",
  "Only platform admins can restore a soft-deleted profile",
  "Not authorized to soft-delete this profile",
  "guard_doctor_insert_profile",
  "Doctor rows can only be linked to profiles with the doctor role",
  "Doctor profile must belong to the same hospital",
  "Cannot link a soft-deleted profile as a doctor",
  "guard_hospital_lifecycle_change",
  "Only platform admins can soft-delete or restore a hospital",
  "Only platform admins can activate or deactivate a hospital",
  "hospitals_select",
  "public.is_super_admin()",
  "guard_appointment_hospital_active",
  "Cannot create appointments for an inactive or deleted hospital",
  "current_doctor_id",
  "current_patient_id",
  "current_role",
  "is_staff",
];

for (const needle of required) {
  assert.match(sql, new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
}

// Ensure auth helpers filter soft-deleted profiles (not only comment text).
assert.match(
  sql,
  /create or replace function public\.current_role\(\)[\s\S]*?deleted_at is null/,
);
assert.match(
  sql,
  /create or replace function public\.is_staff\(\)[\s\S]*?deleted_at is null/,
);
assert.match(
  sql,
  /create or replace function public\.current_doctor_id\(\)[\s\S]*?d\.deleted_at is null[\s\S]*?pr\.deleted_at is null/,
);
assert.match(
  sql,
  /create or replace function public\.current_patient_id\(\)[\s\S]*?p\.deleted_at is null[\s\S]*?pr\.deleted_at is null/,
);

console.log("ok: 0034 doctor-insert / soft-delete identity guards present");
