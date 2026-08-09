-- ProMediCare AI — doctor insert binding + soft-delete identity (audit 0034)
--
-- Gaps left after 0003/0005/0020 (RLS is the real boundary; the anon key is public):
-- 1. doctors_insert only checked hospital_id = current_hospital_id(). A hospital
--    admin could PostgREST-INSERT a doctors row for ANY profile_id (patient,
--    receptionist, cross-tenant account) without promoting role or matching
--    tenancy. That plants a clinical identity: doctor_directory listing,
--    current_doctor_id(), availability management, and booking targets.
-- 2. current_role / is_staff / is_hospital_admin / is_super_admin /
--    current_hospital_id ignored profiles.deleted_at. Soft-deleted accounts
--    vanished from staff listings (app filters null) but retained full JWT
--    portal + RLS privileges. Victims could also clear their own deleted_at
--    via profiles_update (id = auth.uid()).
-- 3. hospitals_update let hospital admins PATCH deleted_at / is_active.
--    hospitals_select requires deleted_at is null even for super_admin, so a
--    single PATCH made the tenant disappear from every JWT-visible query with
--    no RLS recovery path. book_appointment also ignored hospital soft-delete.

-- ---------------------------------------------------------------------------
-- Auth helpers: soft-deleted profiles have no role / hospital / staff flags
-- ---------------------------------------------------------------------------
create or replace function public.current_role()
returns public.user_role
language sql stable security definer set search_path = public as $$
  select role from public.profiles
  where id = auth.uid() and deleted_at is null;
$$;

create or replace function public.current_hospital_id()
returns uuid
language sql stable security definer set search_path = public as $$
  select hospital_id from public.profiles
  where id = auth.uid() and deleted_at is null;
$$;

create or replace function public.is_super_admin()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select role = 'super_admin' from public.profiles
    where id = auth.uid() and deleted_at is null
  ), false);
$$;

create or replace function public.is_hospital_admin()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select role = 'hospital_admin' from public.profiles
    where id = auth.uid() and deleted_at is null
  ), false);
$$;

create or replace function public.is_staff()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select role in ('doctor', 'receptionist', 'hospital_admin', 'super_admin')
    from public.profiles
    where id = auth.uid() and deleted_at is null
  ), false);
$$;

-- Clinical identity helpers must not resolve through a soft-deleted login
-- (and still honor clinical-row soft-delete from migration 0027).
create or replace function public.current_patient_id()
returns uuid
language sql stable security definer set search_path = public as $$
  select p.id
  from public.patients p
  join public.profiles pr on pr.id = p.profile_id
  where p.profile_id = auth.uid()
    and p.deleted_at is null
    and pr.deleted_at is null;
$$;

create or replace function public.current_doctor_id()
returns uuid
language sql stable security definer set search_path = public as $$
  select d.id
  from public.doctors d
  join public.profiles pr on pr.id = d.profile_id
  where d.profile_id = auth.uid()
    and d.deleted_at is null
    and pr.deleted_at is null;
$$;

-- ---------------------------------------------------------------------------
-- profiles: control who may set / clear deleted_at
-- ---------------------------------------------------------------------------
create or replace function public.guard_profile_deleted_at_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.deleted_at is not distinct from old.deleted_at then
    return new;
  end if;

  -- Trusted backend (migrations / service role) has no JWT: skip.
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  -- Restoring a soft-deleted login is platform-admin only.
  if old.deleted_at is not null and new.deleted_at is null then
    raise exception 'Only platform admins can restore a soft-deleted profile';
  end if;

  -- Hospital admins may offboard non-admin accounts in their hospital.
  -- Blocks self-hide by hospital_admin / stealth self-delete by staff.
  if new.deleted_at is not null and old.deleted_at is null then
    if public.is_hospital_admin()
       and old.hospital_id is not null
       and old.hospital_id = public.current_hospital_id()
       and old.role in ('doctor', 'receptionist', 'patient')
       and old.id is distinct from auth.uid() then
      return new;
    end if;
    raise exception 'Not authorized to soft-delete this profile';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_profile_deleted_at_change on public.profiles;
create trigger guard_profile_deleted_at_change
  before update on public.profiles
  for each row execute function public.guard_profile_deleted_at_change();

revoke execute on function public.guard_profile_deleted_at_change() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- doctors: bind INSERT to a live, same-hospital doctor-role profile
-- ---------------------------------------------------------------------------
create or replace function public.guard_doctor_insert_profile()
returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_role public.user_role;
  v_hospital uuid;
  v_deleted timestamptz;
begin
  -- Trusted backend (migrations / service role) has no JWT: skip.
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  select role, hospital_id, deleted_at
    into v_role, v_hospital, v_deleted
  from public.profiles
  where id = new.profile_id;

  if v_role is null then
    raise exception 'Doctor profile_id must reference an existing profile';
  end if;
  if v_deleted is not null then
    raise exception 'Cannot link a soft-deleted profile as a doctor';
  end if;
  if v_role is distinct from 'doctor' then
    raise exception 'Doctor rows can only be linked to profiles with the doctor role';
  end if;
  if v_hospital is distinct from new.hospital_id then
    raise exception 'Doctor profile must belong to the same hospital';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_doctor_insert_profile on public.doctors;
create trigger guard_doctor_insert_profile
  before insert on public.doctors
  for each row execute function public.guard_doctor_insert_profile();

revoke execute on function public.guard_doctor_insert_profile() from anon, authenticated;

-- ---------------------------------------------------------------------------
-- hospitals: lifecycle columns are platform-admin only; super_admin can see
-- soft-deleted tenants for recovery; booking rejects deleted/inactive sites.
-- ---------------------------------------------------------------------------
create or replace function public.guard_hospital_lifecycle_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if new.deleted_at is distinct from old.deleted_at then
    raise exception 'Only platform admins can soft-delete or restore a hospital';
  end if;

  if new.is_active is distinct from old.is_active then
    raise exception 'Only platform admins can activate or deactivate a hospital';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_hospital_lifecycle_change on public.hospitals;
create trigger guard_hospital_lifecycle_change
  before update on public.hospitals
  for each row execute function public.guard_hospital_lifecycle_change();

revoke execute on function public.guard_hospital_lifecycle_change() from anon, authenticated;

drop policy if exists hospitals_select on public.hospitals;
create policy hospitals_select on public.hospitals for select to anon, authenticated
  using (
    public.is_super_admin()
    or (
      deleted_at is null
      and (is_active or id = public.current_hospital_id())
    )
  );

create or replace function public.guard_appointment_hospital_active()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if public.is_super_admin() then return new; end if;

  if not exists (
    select 1 from public.hospitals h
    where h.id = new.hospital_id
      and h.deleted_at is null
      and h.is_active
  ) then
    raise exception 'Cannot create appointments for an inactive or deleted hospital';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_appointment_hospital_active on public.appointments;
create trigger guard_appointment_hospital_active
  before insert on public.appointments
  for each row execute function public.guard_appointment_hospital_active();

revoke execute on function public.guard_appointment_hospital_active() from anon, authenticated;
