-- CJNHA Academy database (Neon Postgres + Neon Auth + Data API)
-- Every write that matters goes through a SECURITY DEFINER function, so points,
-- approvals and quiz answers can't be faked from the browser.

create extension if not exists pgcrypto;

create table if not exists public.admins(
  user_id text primary key,
  label text,
  added_at timestamptz default now()
);

create table if not exists public.students(
  id text primary key,                         -- registration number, e.g. CJN-26-7KQ4XM
  user_id text unique,                         -- neon_auth user id
  login_email text,
  first text not null, middle text default '', last text not null,
  email text default '', phone text default '', location text default '',
  dob date, gender text default '', id_number text default '',
  track text default 'Hospitality Academy', cohort text default '',
  title text default 'Academy trainee', bio text default '',
  skills text default '', exp text default '', education text default '',
  next_of_kin text default '', photo text default '',
  profile jsonb not null default '{}',         -- mentor assessment, scores, testimonial
  status text not null default 'pending' check (status in ('pending','approved','rejected','suspended')),
  source text default 'register',              -- register | pdf-import | admin
  created_at timestamptz default now(),
  approved_at timestamptz, approved_by text,
  last_seen timestamptz
);

create table if not exists public.categories(
  id text primary key default 'c'||substr(md5(random()::text),1,8),
  name text not null unique,
  sort int default 0
);

create table if not exists public.articles(
  id text primary key default 'a'||substr(md5(random()::text),1,10),
  title text not null,
  category_id text references public.categories(id) on delete set null,
  kind text not null default 'article' check (kind in ('article','video','audio')),
  image text default '', media_url text default '', media_link text default '',
  excerpt text default '', body text default '',
  author text default 'Carl Joshua Ncube', published date default current_date,
  minutes int default 4,
  status text not null default 'published' check (status in ('published','draft')),
  created_at timestamptz default now(), updated_at timestamptz default now()
);

create table if not exists public.questions(
  id text primary key default 'q'||substr(md5(random()::text),1,10),
  article_id text not null references public.articles(id) on delete cascade,
  sort int default 0,
  prompt text not null,
  options jsonb not null default '[]',         -- ["A","B","C","D"]
  answer int not null default 0,               -- index of the correct option (hidden from students)
  explain text default ''
);

create table if not exists public.progress(
  user_id text not null,
  student_id text not null references public.students(id) on delete cascade,
  article_id text not null references public.articles(id) on delete cascade,
  opened_at timestamptz default now(),
  read_done boolean default false,
  media_pct int default 0,
  seconds int default 0,
  quiz_best int, quiz_total int, quiz_attempts int default 0,
  updated_at timestamptz default now(),
  primary key(user_id, article_id)
);

create table if not exists public.points(
  id bigserial primary key,
  user_id text not null,
  student_id text not null references public.students(id) on delete cascade,
  article_id text references public.articles(id) on delete set null,
  reason text not null,                        -- read | video | audio | quiz | quiz_perfect | daily | bonus
  pts int not null,
  at timestamptz default now()
);
create unique index if not exists points_once on public.points(user_id, coalesce(article_id,''), reason) where reason in ('read','video','audio','quiz_perfect');
create unique index if not exists points_daily on public.points(user_id, ((at at time zone 'Africa/Harare')::date)) where reason='daily';

create table if not exists public.events(
  id bigserial primary key,
  user_id text, student_id text,
  kind text not null,                          -- login | view | open | read | media | quiz | register
  article_id text, page text,
  meta jsonb default '{}',
  at timestamptz default now()
);
create index if not exists events_at on public.events(at desc);
create index if not exists events_student on public.events(student_id, at desc);

create table if not exists public.settings(
  key text primary key,
  value jsonb not null
);
insert into public.settings(key,value) values
 ('points', '{"read":10,"video":15,"audio":15,"correct":5,"perfect":10,"daily":2}'),
 ('site',   '{"whatsapp":"263774280811"}')
on conflict (key) do nothing;

-- ---------- helpers ----------
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.admins where user_id = auth.user_id()::text) $$;

create or replace function public.my_student_id() returns text language sql stable security definer set search_path=public as
$$ select id from public.students where user_id = auth.user_id()::text $$;

create or replace function public.is_approved() returns boolean language sql stable security definer set search_path=public as
$$ select public.is_admin() or exists(select 1 from public.students where user_id = auth.user_id()::text and status='approved') $$;

create or replace function public.pt(k text) returns int language sql stable security definer set search_path=public as
$$ select coalesce((value->>k)::int,0) from public.settings where key='points' $$;

create or replace function public.new_reg() returns text language plpgsql volatile security definer set search_path=public as $$
declare a text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; r text; i int;
begin
  loop
    r := 'CJN-' || to_char(now(),'YY') || '-';
    for i in 1..6 loop r := r || substr(a, 1 + floor(random()*length(a))::int, 1); end loop;
    exit when not exists(select 1 from public.students where id=r);
  end loop;
  return r;
end $$;

-- ---------- RLS ----------
alter table public.admins enable row level security;
alter table public.students enable row level security;
alter table public.categories enable row level security;
alter table public.articles enable row level security;
alter table public.questions enable row level security;
alter table public.progress enable row level security;
alter table public.points enable row level security;
alter table public.events enable row level security;
alter table public.settings enable row level security;

drop policy if exists adm_sel on public.admins;
create policy adm_sel on public.admins for select to authenticated using (user_id = auth.user_id()::text or public.is_admin());

drop policy if exists st_sel on public.students;
create policy st_sel on public.students for select to authenticated using (user_id = auth.user_id()::text or public.is_admin());
drop policy if exists st_adm on public.students;
create policy st_adm on public.students for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists cat_sel on public.categories;
create policy cat_sel on public.categories for select to authenticated using (public.is_approved());
drop policy if exists cat_adm on public.categories;
create policy cat_adm on public.categories for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists art_sel on public.articles;
create policy art_sel on public.articles for select to authenticated using ((status='published' and public.is_approved()) or public.is_admin());
drop policy if exists art_adm on public.articles;
create policy art_adm on public.articles for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists q_sel on public.questions;
create policy q_sel on public.questions for select to authenticated using (public.is_approved());
drop policy if exists q_adm on public.questions;
create policy q_adm on public.questions for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists pr_sel on public.progress;
create policy pr_sel on public.progress for select to authenticated using (user_id = auth.user_id()::text or public.is_admin());
drop policy if exists po_sel on public.points;
create policy po_sel on public.points for select to authenticated using (user_id = auth.user_id()::text or public.is_admin());
drop policy if exists po_adm on public.points;
create policy po_adm on public.points for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists ev_sel on public.events;
create policy ev_sel on public.events for select to authenticated using (public.is_admin());
drop policy if exists set_sel on public.settings;
create policy set_sel on public.settings for select to authenticated using (true);
drop policy if exists set_adm on public.settings;
create policy set_adm on public.settings for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Students may read questions but never the answer column.
revoke all on public.questions from authenticated;
grant select (id, article_id, sort, prompt, options) on public.questions to authenticated;
-- Admins read answers through this function.
create or replace function public.admin_questions(aid text) returns setof public.questions language sql stable security definer set search_path=public as
$$ select * from public.questions where article_id=aid and public.is_admin() order by sort, id $$;

-- Direct writes to progress/events are blocked; functions below do it.
revoke insert, update, delete on public.progress, public.events, public.points, public.questions from authenticated;
grant select on all tables in schema public to authenticated;
revoke select on public.questions from authenticated;
grant select (id, article_id, sort, prompt, options) on public.questions to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- ---------- public (signed-out) functions ----------
grant usage on schema public to anonymous;
-- Look up the sign-in email for a registration number (used by the QR login and "sign in with reg number").
create or replace function public.login_hint(reg text) returns text language sql stable security definer set search_path=public as
$$ select login_email from public.students where id = upper(trim(reg)) $$;
revoke all on function public.login_hint(text) from public;
grant execute on function public.login_hint(text) to anonymous, authenticated;

-- ---------- student functions ----------
create or replace function public.register_student(p jsonb) returns text language plpgsql volatile security definer set search_path=public as $$
declare uid text := auth.user_id()::text; r text; em text;
begin
  if uid is null then raise exception 'Please sign in first'; end if;
  select id into r from public.students where user_id=uid;
  if r is not null then return r; end if;
  select email into em from neon_auth."user" where id::text = uid;
  if coalesce(trim(p->>'first'),'')='' or coalesce(trim(p->>'last'),'')='' then raise exception 'First name and surname are required'; end if;
  r := public.new_reg();
  insert into public.students(id,user_id,login_email,first,middle,last,email,phone,location,dob,gender,track,title,bio,skills,exp,education,next_of_kin,photo,status,source)
  values(r,uid,em,trim(p->>'first'),coalesce(trim(p->>'middle'),''),trim(p->>'last'),coalesce(p->>'email',em),coalesce(p->>'phone',''),coalesce(p->>'location',''),
    nullif(p->>'dob','')::date,coalesce(p->>'gender',''),coalesce(nullif(p->>'track',''),'Hospitality Academy'),'Academy trainee',coalesce(p->>'bio',''),
    coalesce(p->>'skills',''),coalesce(p->>'exp',''),coalesce(p->>'education',''),coalesce(p->>'next_of_kin',''),left(coalesce(p->>'photo',''),400000),'pending','register');
  insert into public.events(user_id,student_id,kind,meta) values(uid,r,'register','{}');
  return r;
end $$;

create or replace function public.update_my_profile(p jsonb) returns void language plpgsql volatile security definer set search_path=public as $$
begin
  update public.students set
    phone=coalesce(p->>'phone',phone), location=coalesce(p->>'location',location), bio=coalesce(p->>'bio',bio),
    skills=coalesce(p->>'skills',skills), exp=coalesce(p->>'exp',exp), education=coalesce(p->>'education',education),
    photo=case when p ? 'photo' then left(p->>'photo',400000) else photo end
  where user_id=auth.user_id()::text;
end $$;

create or replace function public.log_event(k text, aid text default null, pg text default null, m jsonb default '{}') returns int language plpgsql volatile security definer set search_path=public as $$
declare uid text := auth.user_id()::text; sid text; pts int := 0;
begin
  if uid is null then return 0; end if;
  select id into sid from public.students where user_id=uid;
  if k not in ('login','view','open','page') then k := 'other'; end if;
  insert into public.events(user_id,student_id,kind,article_id,page,meta) values(uid,sid,k,aid,left(pg,80),coalesce(m,'{}'));
  update public.students set last_seen=now() where id=sid;
  if sid is not null and k='open' and aid is not null then
    insert into public.progress(user_id,student_id,article_id) values(uid,sid,aid) on conflict do nothing;
  end if;
  if sid is not null and exists(select 1 from public.students where id=sid and status='approved') then
    begin
      insert into public.points(user_id,student_id,reason,pts) values(uid,sid,'daily',public.pt('daily'));
      pts := public.pt('daily');
    exception when unique_violation then pts := 0; end;
  end if;
  return pts;
end $$;

-- kind: read (scrolled to the end), video / audio (percentage watched or listened)
create or replace function public.mark_progress(aid text, kind text, pct int default 100, secs int default 0) returns int language plpgsql volatile security definer set search_path=public as $$
declare uid text := auth.user_id()::text; sid text; pts int := 0; a public.articles;
begin
  select id into sid from public.students where user_id=uid and status='approved';
  if sid is null then return 0; end if;
  select * into a from public.articles where id=aid and status='published';
  if a.id is null then return 0; end if;
  pct := greatest(0, least(100, coalesce(pct,0)));
  insert into public.progress(user_id,student_id,article_id) values(uid,sid,aid) on conflict do nothing;
  update public.progress set
    read_done = read_done or kind='read',
    media_pct = greatest(media_pct, case when kind in ('video','audio') then pct else 0 end),
    seconds = seconds + greatest(0, least(coalesce(secs,0), 3600)),
    updated_at = now()
  where user_id=uid and article_id=aid;
  if (kind='read') or (kind in ('video','audio') and pct>=90) then
    begin
      insert into public.points(user_id,student_id,article_id,reason,pts) values(uid,sid,aid,kind,public.pt(kind));
      pts := public.pt(kind);
      insert into public.events(user_id,student_id,kind,article_id,meta) values(uid,sid,case when kind='read' then 'read' else 'media' end,aid,jsonb_build_object('pct',pct,'type',kind));
    exception when unique_violation then pts := 0; end;
  end if;
  return pts;
end $$;

-- answers: {"<question id>": <option index>, ...}. Returns score, points earned and the correct answers.
create or replace function public.submit_quiz(aid text, answers jsonb) returns jsonb language plpgsql volatile security definer set search_path=public as $$
declare uid text := auth.user_id()::text; sid text; q record; total int := 0; score int := 0; prev int; earned int := 0; res jsonb := '[]';
begin
  select id into sid from public.students where user_id=uid and status='approved';
  if sid is null then raise exception 'Your account is waiting for approval'; end if;
  for q in select * from public.questions where article_id=aid order by sort, id loop
    total := total + 1;
    if (answers->>q.id) is not null and (answers->>q.id)::int = q.answer then score := score + 1; end if;
    res := res || jsonb_build_object('id',q.id,'answer',q.answer,'chosen',(answers->>q.id)::int,'explain',q.explain);
  end loop;
  if total = 0 then raise exception 'This article has no questionnaire yet'; end if;
  insert into public.progress(user_id,student_id,article_id) values(uid,sid,aid) on conflict do nothing;
  select quiz_best into prev from public.progress where user_id=uid and article_id=aid;
  update public.progress set quiz_best=greatest(coalesce(quiz_best,0),score), quiz_total=total, quiz_attempts=quiz_attempts+1, updated_at=now()
   where user_id=uid and article_id=aid;
  -- points only for improvement over the best earlier score
  if score > coalesce(prev,0) then
    earned := (score - coalesce(prev,0)) * public.pt('correct');
    insert into public.points(user_id,student_id,article_id,reason,pts) values(uid,sid,aid,'quiz',earned);
  end if;
  if score = total then
    begin
      insert into public.points(user_id,student_id,article_id,reason,pts) values(uid,sid,aid,'quiz_perfect',public.pt('perfect'));
      earned := earned + public.pt('perfect');
    exception when unique_violation then null; end;
  end if;
  insert into public.events(user_id,student_id,kind,article_id,meta) values(uid,sid,'quiz',aid,jsonb_build_object('score',score,'total',total));
  return jsonb_build_object('score',score,'total',total,'earned',earned,'results',res);
end $$;

create or replace function public.leaderboard(lim int default 50) returns table(id text, name text, photo text, track text, cohort text, pts bigint, reads bigint, quizzes bigint)
language sql stable security definer set search_path=public as $$
  select s.id, s.first||' '||s.last, case when length(s.photo)<300000 then s.photo else '' end, s.track, s.cohort,
    coalesce(sum(p.pts),0), count(*) filter (where p.reason='read'), count(*) filter (where p.reason='quiz')
  from public.students s left join public.points p on p.student_id=s.id
  where s.status='approved' and public.is_approved()
  group by s.id order by 6 desc, 2 limit lim $$;

create or replace function public.my_summary() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object(
    'points', coalesce((select sum(pts) from public.points where user_id=auth.user_id()::text),0),
    'rank', (select r from (select student_id, rank() over (order by sum(pts) desc) r from public.points group by student_id) x where student_id=public.my_student_id()),
    'reads', (select count(*) from public.progress where user_id=auth.user_id()::text and read_done),
    'media', (select count(*) from public.progress where user_id=auth.user_id()::text and media_pct>=90),
    'quizzes', (select count(*) from public.progress where user_id=auth.user_id()::text and quiz_attempts>0),
    'admin', public.is_admin()) $$;

-- ---------- admin functions ----------
create or replace function public.set_status(sid text, st text) returns void language plpgsql volatile security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'Admins only'; end if;
  update public.students set status=st, approved_at=case when st='approved' then now() else approved_at end, approved_by=auth.user_id()::text where id=sid;
end $$;

create or replace function public.admin_stats(days int default 30) returns jsonb language sql stable security definer set search_path=public as $$
  select case when not public.is_admin() then null else jsonb_build_object(
    'students', (select count(*) from public.students where status='approved'),
    'pending', (select count(*) from public.students where status='pending'),
    'active7', (select count(distinct student_id) from public.events where at > now()-interval '7 days' and student_id is not null),
    'active1', (select count(distinct student_id) from public.events where at > now()-interval '1 day' and student_id is not null),
    'reads', (select count(*) from public.points where reason='read' and at > now()-make_interval(days=>days)),
    'quizzes', (select count(*) from public.events where kind='quiz' and at > now()-make_interval(days=>days)),
    'avgquiz', (select round(avg(quiz_best::numeric*100/nullif(quiz_total,0))) from public.progress where quiz_total>0),
    'points', (select coalesce(sum(pts),0) from public.points),
    'daily', (select coalesce(jsonb_agg(x order by d),'[]') from (select to_char(d,'YYYY-MM-DD') d,
        (select count(distinct student_id) from public.events e where (e.at at time zone 'Africa/Harare')::date=d and student_id is not null) users,
        (select count(*) from public.events e where (e.at at time zone 'Africa/Harare')::date=d and kind in ('open','read','media','quiz')) reads
       from generate_series((now() at time zone 'Africa/Harare')::date - (days-1), (now() at time zone 'Africa/Harare')::date, interval '1 day') d) x),
    'top', (select coalesce(jsonb_agg(x),'[]') from (select a.id, a.title, a.kind,
        count(distinct e.student_id) filter (where e.kind='open') readers,
        count(*) filter (where e.kind='read' or e.kind='media') completed,
        round(avg((e.meta->>'score')::numeric*100/nullif((e.meta->>'total')::numeric,0)) filter (where e.kind='quiz')) avgscore
       from public.articles a left join public.events e on e.article_id=a.id group by a.id order by 4 desc, 5 desc limit 20) x),
    'recent', (select coalesce(jsonb_agg(x),'[]') from (select e.at, e.kind, e.page, e.meta, s.id sid, s.first||' '||s.last name, a.title
       from public.events e left join public.students s on s.id=e.student_id left join public.articles a on a.id=e.article_id
       order by e.at desc limit 60) x),
    'people', (select coalesce(jsonb_agg(x),'[]') from (select s.id, s.first||' '||s.last name, s.status, s.last_seen,
        (select count(*) from public.events e where e.student_id=s.id and e.kind='login') logins,
        (select count(*) from public.progress p where p.student_id=s.id) opened,
        (select count(*) from public.progress p where p.student_id=s.id and (p.read_done or p.media_pct>=90)) finished,
        (select coalesce(sum(pts),0) from public.points p where p.student_id=s.id) pts,
        (select string_agg(a.title, ' · ' order by p.updated_at desc) from (select * from public.progress p2 where p2.student_id=s.id order by updated_at desc limit 3) p join public.articles a on a.id=p.article_id) reading
       from public.students s order by s.last_seen desc nulls last) x)
  ) end $$;

grant execute on all functions in schema public to authenticated;
revoke execute on function public.new_reg() from authenticated, public;

create or replace function public.admin_save_questions(aid text, qs jsonb) returns void language plpgsql volatile security definer set search_path=public as $$
declare q jsonb; i int := 0;
begin
  if not public.is_admin() then raise exception 'Admins only'; end if;
  delete from public.questions where article_id=aid;
  for q in select * from jsonb_array_elements(coalesce(qs,'[]')) loop
    i := i + 1;
    insert into public.questions(article_id,sort,prompt,options,answer,explain)
    values(aid,i,q->>'prompt',coalesce(q->'options','[]'),coalesce((q->>'answer')::int,0),coalesce(q->>'explain',''));
  end loop;
end $$;
grant execute on function public.admin_save_questions(text,jsonb) to authenticated;

create or replace function public.admin_points(sid text, pts int, why text) returns void language plpgsql volatile security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'Admins only'; end if;
  insert into public.points(user_id,student_id,reason,pts) select coalesce(user_id,'-'),id,'bonus',pts from public.students where id=sid;
  insert into public.events(user_id,student_id,kind,meta) values(auth.user_id()::text,sid,'bonus',jsonb_build_object('pts',pts,'why',why));
end $$;

create or replace function public.admin_new_reg() returns text language plpgsql volatile security definer set search_path=public as $$
begin if not public.is_admin() then raise exception 'Admins only'; end if; return public.new_reg(); end $$;

-- Public profile fields of approved students, for classmates (no phone, email, ID or next of kin).
create or replace function public.roster() returns table(id text, first text, middle text, last text, track text, cohort text, title text, bio text, skills text, exp text, location text, photo text, profile jsonb)
language sql stable security definer set search_path=public as $$
  select id, first, middle, last, track, cohort, title, bio, skills, exp, location, photo, profile
  from public.students where status='approved' and public.is_approved() order by cohort, first $$;

grant execute on all functions in schema public to authenticated;
revoke execute on function public.new_reg() from authenticated, public;

-- Job board (Backstage → Jobs). Approved students read published jobs; only admins write.
create table if not exists public.jobs(id text primary key default 'j'||substr(md5(random()::text),1,10), role text not null, org text default '', location text default '', sector text default 'Hotel', type text default 'Full-time', pay text default '', deadline text default '', apply_how text default '', summary text default '', duties text default '', requirements text default '', image text default '', serve int default 0, hours int default 0, status text not null default 'published' check (status in ('published','draft','closed')), source_text text default '', created_at timestamptz default now(), updated_at timestamptz default now());
alter table public.jobs enable row level security;
create policy jobs_sel on public.jobs for select to authenticated using ((status='published' and public.is_approved()) or public.is_admin());
create policy jobs_adm on public.jobs for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.jobs to authenticated;
-- log_event also accepts 'apply'

-- CV builder: each student's CV answers live on their own row
alter table public.students add column if not exists cv jsonb;
create or replace function public.update_my_cv(data jsonb) returns jsonb
language plpgsql security definer set search_path=public as $$
declare sid text := public.my_student_id();
begin
  if sid is null then raise exception 'not a student'; end if;
  if octet_length(data::text) > 450000 then raise exception 'CV too large'; end if;
  update public.students set cv = data || jsonb_build_object('updated', now()) where id = sid;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function public.update_my_cv(jsonb) to authenticated;

-- Signed-out visitors may only run the registration-number lookup (and the helpers the row rules use)
revoke execute on function public.update_my_cv(jsonb) from public, anonymous;
revoke execute on function public.admin_new_reg, public.admin_points, public.admin_questions,
  public.admin_save_questions, public.admin_stats, public.set_status, public.leaderboard,
  public.log_event, public.mark_progress, public.my_summary, public.roster, public.submit_quiz,
  public.update_my_profile, public.register_student, public.pt from public, anonymous;
