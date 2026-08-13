-- ProMediCare AI — prediction soft-delete + consultation note identity (audit 0038)
--
-- Gaps left after 0013/0020 and open PRs #4–#16 (RLS is the real boundary; the
-- anon key is public):
-- 1. predictions_update (after #4/#14: doctor/hospital_admin hospital scope) still
--    allows PATCH of deleted_at. Every app list filters deleted_at IS NULL
--    (doctor review queue, patient screenings, analytics counts), and after #14
--    staff SELECT also requires deleted_at IS NULL — so a peer clinician can
--    soft-delete any hospital screening and permanently hide it from operational
--    UIs (patient + doctors) with no review audit trail. Hard DELETE is already
--    super-admin only; soft-delete was never gated (unlike consultation_notes in
--    PR #10).
-- 2. consultation_notes UPDATE (after #4: assigned doctor) never freezes
--    appointment_id / patient_id / doctor_id. PR #7 only requires patient_id to
--    match the *target* appointment. An assigned doctor who owns two visits can
--    rebind a completed note onto another appointment (updating patient_id to
--    match), stripping the medical record from the completed visit and planting
--    that visit's SOAP/Rx text on another patient's chart.

-- ---------------------------------------------------------------------------
-- predictions: extend identity freeze to block soft-delete / restore
-- ---------------------------------------------------------------------------
create or replace function public.guard_prediction_identity_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if (new.patient_id is distinct from old.patient_id)
     or (new.hospital_id is distinct from old.hospital_id)
     or (new.created_by is distinct from old.created_by) then
    raise exception 'Prediction patient, hospital, or author cannot be reassigned this way';
  end if;

  if new.deleted_at is distinct from old.deleted_at then
    raise exception 'Predictions cannot be soft-deleted this way';
  end if;

  return new;
end;
$$;

-- Trigger already installed by 0037; recreate for environments that only apply
-- this file after a partial migrate, and keep the same name/timing.
drop trigger if exists guard_prediction_identity_change on public.predictions;
create trigger guard_prediction_identity_change
  before update on public.predictions
  for each row execute function public.guard_prediction_identity_change();

revoke execute on function public.guard_prediction_identity_change() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- consultation_notes: freeze visit / party identity after insert
-- ---------------------------------------------------------------------------
create or replace function public.guard_consultation_note_identity_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if (new.appointment_id is distinct from old.appointment_id)
     or (new.patient_id is distinct from old.patient_id)
     or (new.doctor_id is distinct from old.doctor_id) then
    raise exception 'Consultation note appointment, patient, or doctor cannot be reassigned';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_consultation_note_identity_change on public.consultation_notes;
create trigger guard_consultation_note_identity_change
  before update on public.consultation_notes
  for each row execute function public.guard_consultation_note_identity_change();

revoke execute on function public.guard_consultation_note_identity_change() from anon, authenticated;
