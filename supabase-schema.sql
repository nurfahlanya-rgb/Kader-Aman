create table if not exists public.surveys (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  fisik smallint not null check (fisik between 1 and 5),
  psi smallint not null check (psi between 1 and 5),
  akd smallint not null check (akd between 1 and 5),
  sen smallint not null check (sen between 1 and 5),
  trf smallint not null check (trf between 1 and 5)
);

create table if not exists public.reports (
  code text primary key,
  created_at timestamptz not null default now(),
  kat text not null check (kat in ('Berjalan sesuai aturan', 'Tidak sesuai aturan')),
  rin text not null,
  isi text not null check (length(isi) between 10 and 5000),
  bukti text not null default '',
  anonymous boolean not null default true,
  pel_nama text,
  pel_nim text,
  status smallint not null default 0 check (status between 0 and 3),
  seen_at timestamptz
);

create table if not exists public.mentors (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  nama text not null check (length(nama) between 3 and 120),
  nim text not null check (nim ~ '^[0-9]{5,20}$'),
  posisi text not null check (posisi in ('Mentor', 'Mentee')),
  status smallint not null default 0 check (status between 0 and 2),
  message text not null default ''
);

alter table public.surveys enable row level security;
alter table public.reports enable row level security;
alter table public.mentors enable row level security;
revoke all on public.surveys, public.reports, public.mentors from anon, authenticated;

create or replace function public.submit_survey(
  p_fisik smallint, p_psi smallint, p_akd smallint, p_sen smallint, p_trf smallint
) returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  insert into public.surveys (fisik, psi, akd, sen, trf)
  values (p_fisik, p_psi, p_akd, p_sen, p_trf);
end;
$$;

create or replace function public.submit_report(
  p_kat text, p_rin text, p_isi text, p_bukti text,
  p_anonymous boolean, p_nama text, p_nim text
) returns text
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_code text := 'KA-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 24));
begin
  if p_kat not in ('Berjalan sesuai aturan', 'Tidak sesuai aturan') then
    raise exception 'Kategori laporan tidak valid';
  end if;
  if length(trim(coalesce(p_isi, ''))) < 10 or length(p_isi) > 5000 then
    raise exception 'Kronologi harus berisi 10–5000 karakter';
  end if;
  if not p_anonymous and (
    length(trim(coalesce(p_nama, ''))) < 3 or
    coalesce(p_nim, '') !~ '^[0-9]{5,20}$'
  ) then
    raise exception 'Nama atau NIM pelapor tidak valid';
  end if;

  insert into public.reports (code, kat, rin, isi, bukti, anonymous, pel_nama, pel_nim)
  values (
    v_code, p_kat, coalesce(p_rin, ''), trim(p_isi), coalesce(p_bukti, ''),
    p_anonymous,
    case when p_anonymous then null else trim(p_nama) end,
    case when p_anonymous then null else p_nim end
  );
  return v_code;
end;
$$;

create or replace function public.report_status(p_code text)
returns jsonb
language sql security definer set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'kode', code, 'kat', kat, 'created_at', created_at,
    'status', status, 'seen_at', seen_at
  )
  from public.reports
  where code = upper(trim(p_code))
  limit 1;
$$;

create or replace function public.register_mentor(p_nama text, p_nim text, p_posisi text)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if length(trim(coalesce(p_nama, ''))) < 3 or length(p_nama) > 120 then
    raise exception 'Nama tidak valid';
  end if;
  if coalesce(p_nim, '') !~ '^[0-9]{5,20}$' then
    raise exception 'NIM tidak valid';
  end if;
  if p_posisi not in ('Mentor', 'Mentee') then
    raise exception 'Pilihan pendaftaran tidak valid';
  end if;
  insert into public.mentors (nama, nim, posisi) values (trim(p_nama), p_nim, p_posisi);
end;
$$;

create or replace function public.public_dashboard()
returns jsonb
language sql security definer set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'survey_count', (select count(*) from public.surveys),
    'survey_avg', coalesce((
      select jsonb_build_object(
        'fisik', avg(fisik), 'psi', avg(psi), 'akd', avg(akd),
        'sen', avg(sen), 'trf', avg(trf)
      ) from public.surveys
    ), '{}'::jsonb),
    'report_count', (select count(*) from public.reports),
    'resolved_count', (select count(*) from public.reports where status = 3),
    'success_count', (select count(*) from public.reports where kat = 'Berjalan sesuai aturan')
  );
$$;

create or replace function public.public_mentors()
returns jsonb
language sql security definer set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'nama', nama, 'posisi', posisi, 'status', status, 'message', message
  ) order by created_at), '[]'::jsonb)
  from public.mentors;
$$;

create or replace function public.admin_dashboard()
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'admin' then
    raise exception 'Akses admin diperlukan' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'reports', coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc) from public.reports r), '[]'::jsonb),
    'mentors', coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at desc) from public.mentors m), '[]'::jsonb)
  );
end;
$$;

create or replace function public.admin_update_report(p_code text, p_status smallint, p_seen boolean)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'admin' then
    raise exception 'Akses admin diperlukan' using errcode = '42501';
  end if;
  if p_status not between 0 and 3 then raise exception 'Status laporan tidak valid'; end if;
  update public.reports
  set status = p_status, seen_at = case when p_seen then coalesce(seen_at, now()) else null end
  where code = p_code;
  if not found then raise exception 'Laporan tidak ditemukan'; end if;
end;
$$;

create or replace function public.admin_update_mentor(p_id uuid, p_status smallint, p_message text)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'admin' then
    raise exception 'Akses admin diperlukan' using errcode = '42501';
  end if;
  if p_status not between 0 and 2 then raise exception 'Status mentoring tidak valid'; end if;
  update public.mentors
  set status = p_status, message = coalesce(p_message, '')
  where id = p_id;
  if not found then raise exception 'Pendaftar mentoring tidak ditemukan'; end if;
end;
$$;

revoke all on function public.submit_survey(smallint, smallint, smallint, smallint, smallint) from public;
revoke all on function public.submit_report(text, text, text, text, boolean, text, text) from public;
revoke all on function public.report_status(text) from public;
revoke all on function public.register_mentor(text, text, text) from public;
revoke all on function public.public_dashboard() from public;
revoke all on function public.public_mentors() from public;
revoke all on function public.admin_dashboard() from public;
revoke all on function public.admin_update_report(text, smallint, boolean) from public;
revoke all on function public.admin_update_mentor(uuid, smallint, text) from public;

grant execute on function public.submit_survey(smallint, smallint, smallint, smallint, smallint) to anon, authenticated;
grant execute on function public.submit_report(text, text, text, text, boolean, text, text) to anon, authenticated;
grant execute on function public.report_status(text) to anon, authenticated;
grant execute on function public.register_mentor(text, text, text) to anon, authenticated;
grant execute on function public.public_dashboard() to anon, authenticated;
grant execute on function public.public_mentors() to anon, authenticated;
grant execute on function public.admin_dashboard() to authenticated;
grant execute on function public.admin_update_report(text, smallint, boolean) to authenticated;
grant execute on function public.admin_update_mentor(uuid, smallint, text) to authenticated;
