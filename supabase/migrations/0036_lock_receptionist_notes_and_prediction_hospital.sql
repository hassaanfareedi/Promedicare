-- ProMediCare AI — receptionist clinical-note reads + prediction hospital bind (audit 0036)
--
-- Gaps left after 0005/0013/0020 (RLS is the real boundary; the anon key is public):
-- 1. notes_select authorized via can_access_appointment(), which is true for ANY
--    same-hospital staff including receptionists. Front-desk JWTs can therefore
--    PostgREST-SELECT full SOAP notes, diagnoses, and prescriptions hospital-wide.
--    Migration 0020 intentionally kept medical-files storage away from reception;
--    consultation_notes SELECT was never aligned.
-- 2. predictions_insert required only created_by + patient access and never bound
--    hospital_id to the patient chart. A patient (or any authorized inserter) can
--    plant a pending_review row with hospital_id set to another tenant. Once staff
--    SELECT keys off hospital_id (audit 0035 / PR #14), that forged screening lands
--    in the foreign hospital's doctor review queue.
--
-- Fix: clinical note SELECT limited to clinicians/admins, owning patients, and
-- super admins; prediction INSERT requires hospital_id to match the patient chart
-- (null only when the chart hospital is also null) and patient ownership.

-- ---------------------------------------------------------------------------
-- consultation_notes: front-desk must not read clinical content
-- ---------------------------------------------------------------------------
drop policy if exists notes_select on public.consultation_notes;
create policy notes_select on public.consultation_notes for select to authenticated
  using (
    public.is_super_admin()
    or patient_id = public.current_patient_id()
    or (
      public.current_role() in ('doctor', 'hospital_admin')
      and public.can_access_appointment(appointment_id)
    )
  );

-- ---------------------------------------------------------------------------
-- predictions: bind tenant column on insert; only owning patient (or super admin)
-- ---------------------------------------------------------------------------
drop policy if exists predictions_insert on public.predictions;
create policy predictions_insert on public.predictions for insert to authenticated
  with check (
    created_by = auth.uid()
    and (
      public.is_super_admin()
      or patient_id = public.current_patient_id()
    )
    and (
      exists (
        select 1 from public.patients p
        where p.id = patient_id
          and p.hospital_id is not distinct from hospital_id
      )
    )
  );
