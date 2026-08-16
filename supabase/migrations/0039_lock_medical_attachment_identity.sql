-- ProMediCare AI — medical attachment identity freeze (audit 0039)
--
-- Gaps left after 0013/0020 and open PRs #4–#16 (RLS is the real boundary; the
-- anon key is public):
-- 1. medical_attachments UPDATE never freezes patient_id / appointment_id /
--    hospital_id / uploaded_by / file_path. PR #7 only requires patient_id to
--    match the *target* appointment when appointment_id is set, and restricts
--    who may UPDATE (uploader) — it does not stop that uploader (or, on main,
--    any same-hospital doctor with can_access_patient) from rebinding a lab /
--    imaging row onto another patient's chart. Setting appointment_id to null
--    skips the #7 match trigger entirely, so patient_id can be pointed at an
--    arbitrary chart. Patient portals and staff lists key off patient_id, so
--    this is silent clinical PHI misattribution / chart corruption.
-- 2. Soft-delete via PATCH deleted_at is unconstrained. Every app list filters
--    deleted_at IS NULL, and there is no server-action soft-delete path — so a
--    PostgREST UPDATE permanently hides labs/imaging from operational UIs
--    (same class as prediction soft-delete closed in #16 / 0038).

-- ---------------------------------------------------------------------------
-- medical_attachments: freeze chart linkage + storage path; block soft-delete
-- ---------------------------------------------------------------------------
create or replace function public.guard_medical_attachment_identity_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if (new.patient_id is distinct from old.patient_id)
     or (new.appointment_id is distinct from old.appointment_id)
     or (new.hospital_id is distinct from old.hospital_id)
     or (new.uploaded_by is distinct from old.uploaded_by)
     or (new.file_path is distinct from old.file_path) then
    raise exception 'Medical attachment patient, appointment, hospital, uploader, or file path cannot be reassigned';
  end if;

  if new.deleted_at is distinct from old.deleted_at then
    raise exception 'Medical attachments cannot be soft-deleted this way';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_medical_attachment_identity_change on public.medical_attachments;
create trigger guard_medical_attachment_identity_change
  before update on public.medical_attachments
  for each row execute function public.guard_medical_attachment_identity_change();

revoke execute on function public.guard_medical_attachment_identity_change() from anon, authenticated;
