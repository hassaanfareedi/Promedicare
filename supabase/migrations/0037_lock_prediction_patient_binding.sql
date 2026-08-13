-- ProMediCare AI — prediction ↔ patient binding (audit 0037)
--
-- Gaps left after 0005/0020/0021 and open party-freeze work (PR #6 / 0028):
-- 1. predictions_update (main: created_by OR can_access_patient; after PR #4/#14:
--    doctor/hospital_admin hospital scope) never freezes patient_id / hospital_id /
--    created_by. A JWT caller who may UPDATE can PATCH patient_id to another chart.
--    predictions_select allows patient_id = current_patient_id(), so the victim's
--    patient portal then shows someone else's screening PHI (symptoms, risk,
--    raw_output, explanation). On main, a patient can do this to themselves via
--    the created_by WITH CHECK short-circuit; after #4 only clinicians/admins can,
--    but the portal plant remains.
-- 2. PR #6's guard_appointment_party_change freezes hospital/doctor/patient/
--    department but omits prediction_id. Staff (or patients, via their UPDATE
--    policy) can rebind appointments.prediction_id to any predictions.id.
-- 3. book_appointment (0021 / PR #9) still allows p_prediction when
--    pr.created_by = auth.uid() even if pr.patient_id belongs to someone else —
--    so an ex-staff author can attach another patient's screening to their own
--    booking. Enforcing prediction.patient_id = appointment.patient_id on
--    INSERT/UPDATE closes that without replacing the RPC (compatible with #9).

-- ---------------------------------------------------------------------------
-- predictions: identity columns immutable for JWT callers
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

  return new;
end;
$$;

drop trigger if exists guard_prediction_identity_change on public.predictions;
create trigger guard_prediction_identity_change
  before update on public.predictions
  for each row execute function public.guard_prediction_identity_change();

revoke execute on function public.guard_prediction_identity_change() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- appointments: linked screening must belong to the visit patient
-- ---------------------------------------------------------------------------
create or replace function public.guard_appointment_prediction_patient()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if new.prediction_id is null then
    return new;
  end if;

  -- Fires only on INSERT or when prediction_id / patient_id are in the UPDATE
  -- target list, so routine status/schedule patches do not touch legacy rows.
  if not exists (
    select 1 from public.predictions pr
    where pr.id = new.prediction_id
      and pr.patient_id is not null
      and pr.patient_id = new.patient_id
      and pr.deleted_at is null
  ) then
    raise exception 'Appointment screening must belong to the appointment patient';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_appointment_prediction_patient on public.appointments;
create trigger guard_appointment_prediction_patient
  before insert or update of prediction_id, patient_id on public.appointments
  for each row execute function public.guard_appointment_prediction_patient();

revoke execute on function public.guard_appointment_prediction_patient() from anon, authenticated;
