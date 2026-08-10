-- ProMediCare AI — hospital-scope prediction + attachment reads (audit 0035)
--
-- Gaps left after 0004/0005/0013/0020 (RLS is the real boundary; the anon key
-- is public):
-- 1. predictions_select authorized staff via can_access_patient(), whose
--    appointment branch is true for ANY appointment at the caller's hospital
--    (including cancelled / soft-deleted). A patient who screened at Hospital A
--    then booked (or once booked) at Hospital B lets B staff SELECT A’s full
--    screening PHI (symptoms, raw_output, risk, explanation) — and the doctor
--    review queue surfaces those rows with no hospital_id filter.
-- 2. predictions_update used the same helper, so B staff could PATCH A’s
--    screening status / clinical fields via PostgREST.
-- 3. medical_attachments SELECT used can_access_patient() without requiring
--    attachment.hospital_id = current_hospital_id(), leaking cross-tenant file
--    metadata (names, paths, sizes). Storage folder tenancy still blocks bytes.
--
-- Fix: staff may only read/write predictions and read attachments for rows
-- whose hospital_id matches their tenant (or, for null-hospital screenings,
-- patients whose chart hospital_id matches). Patients keep access to their
-- own screenings; super admins keep platform access.

-- ---------------------------------------------------------------------------
-- predictions: SELECT scoped by tenant (not appointment-branch patient access)
-- ---------------------------------------------------------------------------
drop policy if exists predictions_select on public.predictions;
create policy predictions_select on public.predictions for select to authenticated
  using (
    created_by = auth.uid()
    or patient_id = public.current_patient_id()
    or public.is_super_admin()
    or (
      public.is_staff()
      and deleted_at is null
      and hospital_id is not null
      and hospital_id = public.current_hospital_id()
    )
    or (
      -- Online screenings before the patient joins a hospital: visible only to
      -- staff of the patient's current chart hospital (not via any appointment).
      public.is_staff()
      and deleted_at is null
      and hospital_id is null
      and exists (
        select 1 from public.patients p
        where p.id = predictions.patient_id
          and p.hospital_id is not null
          and p.hospital_id = public.current_hospital_id()
          and p.deleted_at is null
      )
    )
  );

-- ---------------------------------------------------------------------------
-- predictions: UPDATE — clinicians/admins of the prediction's hospital only
-- (patients must not dismiss or rewrite clinical screening fields).
-- ---------------------------------------------------------------------------
drop policy if exists predictions_update on public.predictions;
create policy predictions_update on public.predictions for update to authenticated
  using (
    public.is_super_admin()
    or (
      public.current_role() in ('doctor', 'hospital_admin')
      and deleted_at is null
      and hospital_id is not null
      and hospital_id = public.current_hospital_id()
    )
    or (
      public.current_role() in ('doctor', 'hospital_admin')
      and deleted_at is null
      and hospital_id is null
      and exists (
        select 1 from public.patients p
        where p.id = predictions.patient_id
          and p.hospital_id is not null
          and p.hospital_id = public.current_hospital_id()
          and p.deleted_at is null
      )
    )
  )
  with check (
    public.is_super_admin()
    or (
      public.current_role() in ('doctor', 'hospital_admin')
      and deleted_at is null
      and hospital_id is not null
      and hospital_id = public.current_hospital_id()
    )
    or (
      public.current_role() in ('doctor', 'hospital_admin')
      and deleted_at is null
      and hospital_id is null
      and exists (
        select 1 from public.patients p
        where p.id = predictions.patient_id
          and p.hospital_id is not null
          and p.hospital_id = public.current_hospital_id()
          and p.deleted_at is null
      )
    )
  );

-- ---------------------------------------------------------------------------
-- medical_attachments: SELECT requires same-hospital row (or owning patient)
-- ---------------------------------------------------------------------------
drop policy if exists attachments_select on public.medical_attachments;
create policy attachments_select on public.medical_attachments for select to authenticated
  using (
    deleted_at is null
    and (
      public.is_super_admin()
      or (
        public.is_staff()
        and hospital_id = public.current_hospital_id()
      )
      or exists (
        select 1 from public.patients p
        where p.id = medical_attachments.patient_id
          and p.profile_id = auth.uid()
          and p.deleted_at is null
      )
    )
  );
