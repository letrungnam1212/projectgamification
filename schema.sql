-- Lớp Học XP: chạy toàn bộ tệp này 1 lần trong Supabase > SQL Editor
create table if not exists teachers(user_id uuid primary key references auth.users(id) on delete cascade);
create table if not exists docs(collection text not null, id text not null, data jsonb not null, primary key(collection,id));
create table if not exists portal(student_id text primary key, data jsonb not null, h text);
create table if not exists invites(student_id text primary key, code text unique not null);
create table if not exists links(user_id uuid not null references auth.users(id) on delete cascade, student_id text not null, name text not null default '', created_at timestamptz not null default now(), primary key(user_id,student_id));
create table if not exists submissions(
  id uuid primary key default gen_random_uuid(),
  student_id text not null,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  sender text not null default '',
  kind text not null check (kind in ('hw','reflect','note')),
  payload jsonb not null default '{}' check (length(payload::text) < 60000),
  files text[] not null default '{}' check (cardinality(files) <= 8),
  status text not null default 'new',
  reply text,
  created_at timestamptz not null default now());

create or replace function is_teacher() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from teachers where user_id=auth.uid()) $$;
create or replace function my_student(sid text) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from links where user_id=auth.uid() and student_id=sid) $$;
create or replace function link_student(p_code text, p_name text) returns text language plpgsql security definer set search_path=public as $$
declare sid text;
begin
  if auth.uid() is null then raise exception 'chua dang nhap'; end if;
  select student_id into sid from invites where code=upper(regexp_replace(p_code,'[^A-Za-z0-9]','','g'));
  if sid is null then raise exception 'ma khong dung'; end if;
  insert into links(user_id,student_id,name) values(auth.uid(),sid,left(p_name,60))
    on conflict(user_id,student_id) do update set name=excluded.name;
  return sid;
end $$;

alter table teachers enable row level security;
alter table docs enable row level security;
alter table portal enable row level security;
alter table invites enable row level security;
alter table links enable row level security;
alter table submissions enable row level security;

create policy t_self on teachers for select using (user_id=auth.uid());
create policy d_teacher on docs for all using (is_teacher()) with check (is_teacher());
create policy p_teacher on portal for all using (is_teacher()) with check (is_teacher());
create policy p_family on portal for select using (my_student(student_id));
create policy i_teacher on invites for all using (is_teacher()) with check (is_teacher());
create policy l_teacher on links for all using (is_teacher()) with check (is_teacher());
create policy l_own on links for select using (user_id=auth.uid());
create policy s_teacher on submissions for all using (is_teacher()) with check (is_teacher());
create policy s_read on submissions for select using (my_student(student_id));
create policy s_send on submissions for insert with check (user_id=auth.uid() and my_student(student_id) and status='new' and reply is null);

grant select,insert,update,delete on teachers,docs,portal,invites,links,submissions to authenticated;
revoke all on teachers,docs,portal,invites,links,submissions from anon;
revoke execute on function link_student(text,text) from public, anon;
grant execute on function link_student(text,text) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit) values('media','media',false,20971520) on conflict(id) do nothing;
create policy m_teacher on storage.objects for all to authenticated
  using (bucket_id='media' and is_teacher()) with check (bucket_id='media' and is_teacher());
create policy m_family_read on storage.objects for select to authenticated
  using (bucket_id='media' and my_student((storage.foldername(name))[1]) and coalesce((storage.foldername(name))[2],'')<>'private');
create policy m_family_add on storage.objects for insert to authenticated
  with check (bucket_id='media' and my_student((storage.foldername(name))[1]) and coalesce((storage.foldername(name))[2],'')<>'private');
