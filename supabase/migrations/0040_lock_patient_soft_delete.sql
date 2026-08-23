-- ProMediCare AI — lock patient chart soft-delete (audit 0040)
--
-- Gaps left after 0005/0013/0020 (RLS is the real boundary; the anon key is public):
-- patients_update authorizes the owning patient and same-hospital staff without
-- freezing deleted_at. Every operational chart query filters deleted_at IS NULL
-- (reception/admin/doctor patient lists, getPatientMedicalFile, visitor_lookup,
-- patient records gate). A PostgREST PATCH of deleted_at therefore hides the
-- entire medical chart from clinical UIs while appointments/notes/attachments
-- remain in the database — silent loss of chart access during active care.
-- Patients can also soft-delete their own portal chart the same way.
--
-- Legitimate app soft-delete is only the reception walk-in / booking rollback
-- for a just-created orphan chart (no profile_id, no appointments). Those paths
-- use the service-role client after this migration so JWT callers cannot abuse
-- the same column.

-- ---------------------------------------------------------------------------
-- patients: freeze deleted_at for JWT callers
-- ---------------------------------------------------------------------------
create or replace function public.guard_patient_soft_delete()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.deleted_at is not distinct from old.deleted_at then
    return new;
  end if;

  -- Trusted backend (migrations / service role) has no JWT: skip.
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  raise exception 'Patient charts cannot be soft-deleted this way';
end;
$$;

drop trigger if exists guard_patient_soft_delete on public.patients;
create trigger guard_patient_soft_delete
  before update on public.patients
  for each row execute function public.guard_patient_soft_delete();

revoke execute on function public.guard_patient_soft_delete() from anon, authenticated;
