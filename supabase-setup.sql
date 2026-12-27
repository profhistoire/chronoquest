create table if not exists public.student_responses (
  id uuid primary key default gen_random_uuid(),
  student_id uuid references auth.users(id) on delete set null,
  student_email text not null,
  student_name text not null,
  classroom text not null,
  quest_id text not null,
  quest_title text not null,
  subject text not null default 'histoire',
  score numeric not null check (score >= 0),
  max_score numeric not null check (max_score > 0),
  score_percent numeric not null check (score_percent >= 0 and score_percent <= 100),
  competencies jsonb not null default '{}'::jsonb,
  answers jsonb,
  source text not null check (source in ('game', 'teacher')),
  created_at timestamptz not null default now(),
  constraint student_responses_score_limit check (score <= max_score)
);

alter table public.student_responses
  add column if not exists student_id uuid references auth.users(id) on delete set null,
  add column if not exists subject text not null default 'histoire';

create index if not exists student_responses_student_id_created_at_idx
  on public.student_responses (student_id, created_at desc);

alter table public.student_responses enable row level security;

revoke all on table public.student_responses from public, anon, authenticated;
grant select, insert on table public.student_responses to authenticated;

drop policy if exists "Teachers can read all responses" on public.student_responses;
drop policy if exists "Teachers can read responses for permitted subjects" on public.student_responses;
drop policy if exists "Teachers can submit responses" on public.student_responses;
drop policy if exists "Allow anonymous response submissions" on public.student_responses;
drop policy if exists "Allow authenticated response submissions" on public.student_responses;

create table if not exists public.hub_games (
  id text primary key,
  title text not null,
  description text not null default '',
  game_type text not null default 'quiz',
  subject text not null default 'histoire',
  topic text not null default 'À classer',
  assessment_expectations text[] not null default array[]::text[],
  classrooms text[] not null default array['*']::text[],
  code text,
  url text,
  image_data text,
  is_hidden boolean not null default false,
  updated_at timestamptz not null default now()
);

alter table public.hub_games
  add column if not exists description text not null default '',
  add column if not exists game_type text not null default 'quiz',
  add column if not exists subject text not null default 'histoire',
  add column if not exists topic text not null default 'À classer',
  add column if not exists assessment_expectations text[] not null default array[]::text[],
  add column if not exists is_hidden boolean not null default false;

alter table public.hub_games enable row level security;
revoke all on table public.hub_games from public, anon, authenticated;
grant select on table public.hub_games to authenticated;
grant insert, update, delete on table public.hub_games to authenticated;

drop policy if exists "Anyone can view published games" on public.hub_games;

create table if not exists public.hub_teacher_access (
  email text primary key check (email = lower(email)),
  display_name text not null default '',
  subjects text[] not null default array['histoire', 'geographie', 'sciences_economiques']::text[],
  is_admin boolean not null default false
);

alter table public.hub_teacher_access
  add column if not exists display_name text not null default '',
  add column if not exists subjects text[] not null default array['histoire', 'geographie', 'sciences_economiques']::text[],
  add column if not exists is_admin boolean not null default false;

alter table public.hub_teacher_access enable row level security;
revoke all on table public.hub_teacher_access from public, anon, authenticated;

create or replace function public.is_hub_teacher()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.hub_teacher_access
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

revoke all on function public.is_hub_teacher() from public, anon;
grant execute on function public.is_hub_teacher() to authenticated;

create or replace function public.is_hub_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.hub_teacher_access
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
      and is_admin
  );
$$;

create or replace function public.get_hub_teacher_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'is_admin', access.is_admin,
    'subjects', access.subjects
  )
  from public.hub_teacher_access as access
  where access.email = lower(coalesce(auth.jwt() ->> 'email', ''));
$$;

create or replace function public.hub_teacher_can_access_subject(requested_subject text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.hub_teacher_access as access
    where access.email = lower(coalesce(auth.jwt() ->> 'email', ''))
      and (
        access.is_admin
        or requested_subject = any(access.subjects)
      )
  );
$$;

revoke all on function public.is_hub_admin() from public, anon;
revoke all on function public.get_hub_teacher_profile() from public, anon;
revoke all on function public.hub_teacher_can_access_subject(text) from public, anon;
grant execute on function public.is_hub_admin() to authenticated;
grant execute on function public.get_hub_teacher_profile() to authenticated;
grant execute on function public.hub_teacher_can_access_subject(text) to authenticated;

grant select, insert, update, delete on public.hub_teacher_access to authenticated;
drop policy if exists "Teachers can read their own access profile" on public.hub_teacher_access;
create policy "Teachers can read their own access profile"
  on public.hub_teacher_access
  for select
  to authenticated
  using (
    lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    or public.is_hub_admin()
  );

drop policy if exists "Admins can manage teacher access" on public.hub_teacher_access;
create policy "Admins can manage teacher access"
  on public.hub_teacher_access
  for all
  to authenticated
  using (public.is_hub_admin())
  with check (public.is_hub_admin());

create table if not exists public.hub_game_attributions (
  game_id text primary key references public.hub_games(id) on delete cascade,
  created_by_email text,
  created_at timestamptz not null default now()
);

alter table public.hub_game_attributions enable row level security;
revoke all on table public.hub_game_attributions from public, anon, authenticated;
grant select on table public.hub_game_attributions to authenticated;

drop policy if exists "Teachers can read game attributions" on public.hub_game_attributions;
create policy "Teachers can read game attributions"
  on public.hub_game_attributions
  for select
  to authenticated
  using (
    public.is_hub_teacher()
    and exists (
      select 1
      from public.hub_games as games
      where games.id = hub_game_attributions.game_id
        and public.hub_teacher_can_access_subject(games.subject)
    )
  );

create or replace function public.capture_hub_game_attribution()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.hub_game_attributions (game_id, created_by_email, created_at)
  values (
    new.id,
    nullif(lower(coalesce(auth.jwt() ->> 'email', '')), ''),
    now()
  );
  return new;
end;
$$;

revoke all on function public.capture_hub_game_attribution() from public, anon, authenticated;
drop trigger if exists hub_games_capture_attribution on public.hub_games;
create trigger hub_games_capture_attribution
  after insert on public.hub_games
  for each row
  execute function public.capture_hub_game_attribution();

create table if not exists public.game_exercises (
  id uuid primary key default gen_random_uuid(),
  game_id text not null references public.hub_games(id) on delete cascade,
  level int4 not null,
  problem text not null,
  content jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists game_exercises_game_id_level_idx
  on public.game_exercises (game_id, level);

alter table public.game_exercises enable row level security;
revoke all on table public.game_exercises from public, anon, authenticated;
grant select on table public.game_exercises to anon, authenticated;
grant insert, update, delete on table public.game_exercises to authenticated;

drop policy if exists "Anyone can read game exercises" on public.game_exercises;
create policy "Anyone can read game exercises"
  on public.game_exercises
  for select
  to anon, authenticated
  using (true);

drop policy if exists "Teachers can manage game exercises" on public.game_exercises;
create policy "Teachers can manage game exercises"
  on public.game_exercises
  for all
  to authenticated
  using (public.is_hub_teacher())
  with check (public.is_hub_teacher());

create table if not exists public.student_answers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  game_id text not null references public.hub_games(id) on delete cascade,
  exercise_id uuid not null references public.game_exercises(id) on delete cascade,
  score int4 not null check (score >= 0),
  student_response jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists student_answers_user_id_created_at_idx
  on public.student_answers (user_id, created_at desc);

create index if not exists student_answers_game_id_created_at_idx
  on public.student_answers (game_id, created_at desc);

create index if not exists student_answers_exercise_id_idx
  on public.student_answers (exercise_id);

alter table public.student_answers enable row level security;
revoke all on table public.student_answers from public, anon, authenticated;
grant select, insert on table public.student_answers to authenticated;

drop policy if exists "Students can read their own answers" on public.student_answers;
create policy "Students can read their own answers"
  on public.student_answers
  for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Teachers can read all student answers" on public.student_answers;

drop policy if exists "Students can save their own answers" on public.student_answers;
create policy "Students can save their own answers"
  on public.student_answers
  for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1
      from public.game_exercises
      where game_exercises.id = student_answers.exercise_id
        and game_exercises.game_id = student_answers.game_id
    )
  );

create table if not exists public.student_roster (
  email text primary key check (email = lower(email)),
  name text not null,
  classroom text not null,
  updated_at timestamptz not null default now()
);

alter table public.student_roster enable row level security;
revoke all on table public.student_roster from public, anon, authenticated;
grant select on table public.student_roster to authenticated;
drop policy if exists "Students and teachers can read authorized roster rows" on public.student_roster;
drop policy if exists "Teachers can add roster rows" on public.student_roster;
drop policy if exists "Teachers can update roster rows" on public.student_roster;

create table if not exists public.hub_teacher_students (
  teacher_email text not null references public.hub_teacher_access(email) on delete cascade,
  student_email text not null references public.student_roster(email) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (teacher_email, student_email)
);

create index if not exists hub_teacher_students_student_email_idx
  on public.hub_teacher_students (student_email);

alter table public.hub_teacher_students enable row level security;
revoke all on table public.hub_teacher_students from public, anon, authenticated;
grant select, insert, update, delete on public.hub_teacher_students to authenticated;

drop policy if exists "Teachers can read their own student assignments" on public.hub_teacher_students;
create policy "Teachers can read their own student assignments"
  on public.hub_teacher_students
  for select
  to authenticated
  using (
    lower(teacher_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    or public.is_hub_admin()
  );

drop policy if exists "Admins can manage student assignments" on public.hub_teacher_students;
create policy "Admins can manage student assignments"
  on public.hub_teacher_students
  for all
  to authenticated
  using (public.is_hub_admin())
  with check (public.is_hub_admin());

create or replace function public.hub_teacher_can_access_student(requested_email text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_hub_admin() or exists (
    select 1
    from public.hub_teacher_students as assignments
    where lower(assignments.teacher_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
      and lower(assignments.student_email) = lower(coalesce(requested_email, ''))
  );
$$;

create or replace function public.hub_teacher_can_access_student_user(requested_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_hub_admin() or exists (
    select 1
    from auth.users as users
    join public.hub_teacher_students as assignments
      on lower(assignments.student_email) = lower(users.email)
    where users.id = requested_user_id
      and lower(assignments.teacher_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

revoke all on function public.hub_teacher_can_access_student(text) from public, anon;
revoke all on function public.hub_teacher_can_access_student_user(uuid) from public, anon;
grant execute on function public.hub_teacher_can_access_student(text) to authenticated;
grant execute on function public.hub_teacher_can_access_student_user(uuid) to authenticated;

create or replace function public.register_hub_students(student_rows jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_teacher_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  current_is_admin boolean := public.is_hub_admin();
  student_row jsonb;
  student_email text;
  student_name text;
  student_classroom text;
begin
  if not public.is_hub_teacher() then
    raise exception 'Action réservée au compte enseignant autorisé.';
  end if;
  if jsonb_typeof(student_rows) <> 'array' or jsonb_array_length(student_rows) = 0 then
    raise exception 'La liste des élèves doit être un tableau non vide.';
  end if;

  for student_row in select value from jsonb_array_elements(student_rows)
  loop
    student_email := lower(trim(coalesce(student_row ->> 'email', '')));
    student_name := trim(coalesce(student_row ->> 'name', ''));
    student_classroom := trim(coalesce(student_row ->> 'classroom', ''));

    if student_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
      or student_name = ''
      or student_classroom = '' then
      raise exception 'Chaque élève doit avoir un nom, une classe et une adresse e-mail valide.';
    end if;

    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(student_email, 0)
    );

    if not current_is_admin
      and exists (
        select 1 from public.student_roster as roster
        where roster.email = student_email
      )
      and not exists (
        select 1
        from public.hub_teacher_students as assignments
        where assignments.teacher_email = current_teacher_email
          and assignments.student_email = student_email
      ) then
      raise exception 'Cet élève est déjà enregistré ou doit être attribué par l’administratrice.';
    end if;

    insert into public.student_roster (email, name, classroom)
    values (student_email, student_name, student_classroom)
    on conflict (email) do update
      set name = excluded.name,
          classroom = excluded.classroom,
          updated_at = now();

    if not current_is_admin then
      insert into public.hub_teacher_students (teacher_email, student_email)
      values (current_teacher_email, student_email)
      on conflict (teacher_email, student_email) do nothing;
    end if;
  end loop;
end;
$$;

revoke all on function public.register_hub_students(jsonb) from public, anon;
grant execute on function public.register_hub_students(jsonb) to authenticated;

drop policy if exists "Teachers can read all student answers" on public.student_answers;
create policy "Teachers can read assigned student answers"
  on public.student_answers
  for select
  to authenticated
  using (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_student_user(user_id)
  );

drop policy if exists "Students and teachers can read authorized roster rows" on public.student_roster;
create policy "Students and teachers can read authorized roster rows"
  on public.student_roster
  for select
  to authenticated
  using (
    public.hub_teacher_can_access_student(email)
    or lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );

create or replace function public.get_hub_unavailable_game_ids()
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(games.id), array[]::text[])
  from public.hub_games as games
  where exists (
    select 1
    from public.student_roster as roster
    where lower(roster.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
      and (
        games.is_hidden
        or (
          not ('*' = any(games.classrooms))
          and not exists (
            select 1
            from unnest(games.classrooms) as target(classroom)
            where lower(target.classroom) = lower(roster.classroom)
          )
        )
      )
  );
$$;

revoke all on function public.get_hub_unavailable_game_ids() from public, anon;
grant execute on function public.get_hub_unavailable_game_ids() to authenticated;

drop policy if exists "Users can view published games for their class" on public.hub_games;
create policy "Users can view published games for their class"
  on public.hub_games
  for select
  to authenticated
  using (
    (
      public.is_hub_teacher()
      and public.hub_teacher_can_access_subject(subject)
    )
    or (
      is_hidden = false
      and exists (
        select 1
        from public.student_roster as roster
        where lower(roster.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
          and (
            '*' = any(classrooms)
            or exists (
              select 1
              from unnest(classrooms) as target(classroom)
              where lower(target.classroom) = lower(roster.classroom)
            )
          )
      )
    )
  );

drop policy if exists "Students can read their own responses" on public.student_responses;
create policy "Students can read their own responses"
  on public.student_responses
  for select
  to authenticated
  using (student_id = (select auth.uid()));

drop policy if exists "Teachers can read all responses" on public.student_responses;
drop policy if exists "Teachers can read responses for permitted subjects" on public.student_responses;
create policy "Teachers can read responses for permitted subjects"
  on public.student_responses
  for select
  to authenticated
  using (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
    and public.hub_teacher_can_access_student(student_email)
  );

drop policy if exists "Students can submit their own game responses" on public.student_responses;
create policy "Students can submit their own game responses"
  on public.student_responses
  for insert
  to authenticated
  with check (
    student_id = (select auth.uid())
    and lower(student_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    and source = 'game'
    and exists (
      select 1
      from public.student_roster
      where lower(student_roster.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

drop policy if exists "Teachers can submit responses" on public.student_responses;
create policy "Teachers can submit responses"
  on public.student_responses
  for insert
  to authenticated
  with check (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
    and public.hub_teacher_can_access_student(student_email)
  );

update public.student_responses as responses
  set subject = games.subject
  from public.hub_games as games
  where responses.quest_id = games.id;

create or replace function public.link_response_student_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.student_id is null then
    select users.id
      into new.student_id
      from auth.users as users
      where lower(users.email) = lower(new.student_email)
      order by users.created_at
      limit 1;
  end if;
  return new;
end;
$$;

revoke all on function public.link_response_student_account() from public, anon, authenticated;

drop trigger if exists student_responses_link_student_account on public.student_responses;
create trigger student_responses_link_student_account
  before insert on public.student_responses
  for each row
  execute function public.link_response_student_account();

update public.student_responses as responses
  set student_id = users.id
  from auth.users as users
  where responses.student_id is null
    and lower(responses.student_email) = lower(users.email);

drop policy if exists "Teachers can add games" on public.hub_games;
create policy "Teachers can add games"
  on public.hub_games
  for insert
  to authenticated
  with check (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
  );

drop policy if exists "Teachers can update games" on public.hub_games;
create policy "Teachers can update games"
  on public.hub_games
  for update
  to authenticated
  using (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
  )
  with check (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
  );

drop policy if exists "Teachers can delete games" on public.hub_games;
create policy "Teachers can delete games"
  on public.hub_games
  for delete
  to authenticated
  using (
    public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
  );

insert into public.hub_teacher_access (email, display_name, is_admin)
values ('droeven.jennifer@thillorrain.be', 'Administratrice ChronoQuest', true)
on conflict (email) do update
set is_admin = true;

create table if not exists public.assessment_expectations (
  id text primary key,
  subject text not null check (subject in ('histoire', 'geographie', 'sciences_economiques')),
  topic text not null,
  criterion text not null check (criterion in ('C1', 'C2', 'C3', 'C4')),
  label text not null
);

alter table public.assessment_expectations
  drop constraint if exists assessment_expectations_subject_check;
alter table public.assessment_expectations
  add constraint assessment_expectations_subject_check
  check (subject in ('histoire', 'geographie', 'sciences_economiques', 'commun'));

insert into public.assessment_expectations (id, subject, topic, criterion, label) values
  ('hist-m1-c1-polytheisme', 'histoire', 'Moment clé 1', 'C1', 'Identifier les caractéristiques d’un polythéisme antique.'),
  ('hist-m1-c1-chronologie', 'histoire', 'Moment clé 1', 'C1', 'Situer chronologiquement les civilisations antiques étudiées.'),
  ('hist-m1-c2-traces', 'histoire', 'Moment clé 1', 'C2', 'Exploiter des traces et documents historiques sur les polythéismes antiques.'),
  ('hist-m1-c3-pouvoirs', 'histoire', 'Moment clé 1', 'C3', 'Expliquer les liens entre pouvoir politique et pouvoir religieux.'),
  ('hist-m1-c4-reponse', 'histoire', 'Moment clé 1', 'C4', 'Structurer une réponse cohérente sur les polythéismes antiques.'),
  ('hist-m2-c1-reperes', 'histoire', 'Moment clé 2', 'C1', 'Dater l’apparition des monothéismes et nommer leurs textes et lieux de culte.'),
  ('hist-m2-c2-traces', 'histoire', 'Moment clé 2', 'C2', 'Exploiter des traces et documents historiques sur les monothéismes.'),
  ('hist-m2-c3-expansion', 'histoire', 'Moment clé 2', 'C3', 'Caractériser l’expansion en Méditerranée et expliquer les contacts, échanges ou conflits.'),
  ('hist-m2-c4-reponse', 'histoire', 'Moment clé 2', 'C4', 'Structurer une réponse cohérente sur l’expansion des monothéismes.'),
  ('hist-m3-c1-reperes', 'histoire', 'Moment clé 3', 'C1', 'Mobiliser les repères relatifs à la Réforme du XVIe siècle et à l’essor du protestantisme.'),
  ('hist-m3-c2-traces', 'histoire', 'Moment clé 3', 'C2', 'Exploiter des traces et documents historiques sur la Réforme.'),
  ('hist-m3-c3-causes-impacts', 'histoire', 'Moment clé 3', 'C3', 'Expliquer les causes de la scission et ses impacts politiques et sociaux.'),
  ('hist-m3-c4-reponse', 'histoire', 'Moment clé 3', 'C4', 'Structurer une réponse cohérente sur les divisions de la chrétienté.'),
  ('hist-m4-c1-reperes', 'histoire', 'Moment clé 4', 'C1', 'Mobiliser les repères sur les Lumières, la Constitution belge et les libertés.'),
  ('hist-m4-c2-traces', 'histoire', 'Moment clé 4', 'C2', 'Exploiter des traces et documents sur les Lumières et les libertés.'),
  ('hist-m4-c3-evolution', 'histoire', 'Moment clé 4', 'C3', 'Expliquer l’évolution des rapports entre État, société et religions.'),
  ('hist-m4-c4-libertes', 'histoire', 'Moment clé 4', 'C4', 'Présenter de façon cohérente les fondements de la liberté de conscience et de culte.'),
  ('geo-t1-c1-reperes', 'geographie', 'Thème 1', 'C1', 'Identifier les foyers de forte densité et les grandes agglomérations.'),
  ('geo-t1-c2-cartes', 'geographie', 'Thème 1', 'C2', 'Exploiter des documents cartographiques pour décrire l’occupation du sol.'),
  ('geo-t1-c3-localisation', 'geographie', 'Thème 1', 'C3', 'Expliquer les facteurs naturels et humains de localisation des villes et du peuplement.'),
  ('geo-t1-c4-demarche', 'geographie', 'Thème 1', 'C4', 'Analyser avec rigueur la structure centre, banlieue et périphérie.'),
  ('geo-t2-c1-massifs', 'geographie', 'Thème 2', 'C1', 'Localiser les principaux massifs forestiers boréaux et tropicaux menacés.'),
  ('geo-t2-c2-documents', 'geographie', 'Thème 2', 'C2', 'Exploiter des documents cartographiques, paysagers ou statistiques sur les forêts.'),
  ('geo-t2-c3-causes-effets', 'geographie', 'Thème 2', 'C3', 'Expliquer les causes humaines et les répercussions environnementales et socio-économiques de la déforestation.'),
  ('geo-t2-c4-demarche', 'geographie', 'Thème 2', 'C4', 'Structurer une analyse géographique rigoureuse de la déforestation.'),
  ('geo-t3-c1-reperes', 'geographie', 'Thème 3', 'C1', 'Distinguer agriculture vivrière, productiviste et intensive.'),
  ('geo-t3-c2-documents', 'geographie', 'Thème 3', 'C2', 'Exploiter des documents sur les paysages ruraux et les usages des sols.'),
  ('geo-t3-c3-mutations', 'geographie', 'Thème 3', 'C3', 'Expliquer les transformations des paysages et évaluer leurs impacts environnementaux et sociaux.'),
  ('geo-t3-c4-demarche', 'geographie', 'Thème 3', 'C4', 'Structurer une analyse géographique cohérente des mutations agricoles.'),
  ('ses-t1-c1-concepts', 'sciences_economiques', 'Sujet 1', 'C1', 'Distinguer commerce traditionnel et e-commerce, décrire la consommation collaborative et les notions d’offre, de demande et de prix.'),
  ('ses-t1-c2-informations', 'sciences_economiques', 'Sujet 1', 'C2', 'Exploiter des informations économiques, sociales et numériques.'),
  ('ses-t1-c3-analyse', 'sciences_economiques', 'Sujet 1', 'C3', 'Analyser identité et traces numériques, protection des données, cyberharcèlement, fracture numérique et algorithmes.'),
  ('ses-t1-c4-argumentation', 'sciences_economiques', 'Sujet 1', 'C4', 'Construire une argumentation cohérente et un avis critique sur les échanges numériques.'),
  ('common-c1-vocabulaire', 'commun', 'transversal', 'C1', 'Transversal — Mobiliser les repères, notions et mots-clés adaptés au sujet étudié.'),
  ('common-c2-documents', 'commun', 'transversal', 'C2', 'Transversal — Prélever et organiser des informations utiles à partir de documents, cartes, données ou témoignages.'),
  ('common-c3-analyse', 'commun', 'transversal', 'C3', 'Transversal — Répondre à la question en expliquant les faits et en tenant compte du contexte.'),
  ('common-c4-communication', 'commun', 'transversal', 'C4', 'Transversal — Construire une réponse claire et structurée, justifiée par des exemples ou des preuves.')
on conflict (id) do update
set subject = excluded.subject,
    topic = excluded.topic,
    criterion = excluded.criterion,
    label = excluded.label;

alter table public.assessment_expectations enable row level security;
revoke all on table public.assessment_expectations from public, anon, authenticated;
grant select on table public.assessment_expectations to authenticated;

drop policy if exists "Authenticated users can read assessment expectations" on public.assessment_expectations;
create policy "Authenticated users can read assessment expectations"
  on public.assessment_expectations
  for select
  to authenticated
  using (true);

create table if not exists public.student_assessment_events (
  id bigint generated by default as identity primary key,
  student_id uuid references auth.users(id) on delete set null,
  student_email text not null,
  student_name text not null default '',
  classroom text not null default '',
  subject text not null check (subject in ('histoire', 'geographie', 'sciences_economiques')),
  topic text not null,
  criterion text not null check (criterion in ('C1', 'C2', 'C3', 'C4')),
  expectation_id text references public.assessment_expectations(id) on delete restrict,
  level text not null check (level in ('A', 'B', 'C', 'D')),
  mission_title text not null default '',
  score_percent numeric,
  source text not null check (source in ('game', 'teacher', 'override')),
  source_response_id uuid references public.student_responses(id) on delete set null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.student_assessment_events
  add column if not exists mission_title text not null default '',
  add column if not exists score_percent numeric;

alter table public.student_assessment_events
  drop constraint if exists student_assessment_events_score_percent_check;
alter table public.student_assessment_events
  add constraint student_assessment_events_score_percent_check
  check (score_percent is null or score_percent between 0 and 100);

create index if not exists student_assessment_events_student_topic_idx
  on public.student_assessment_events (student_email, subject, topic, created_at desc);
create index if not exists student_assessment_events_expectation_idx
  on public.student_assessment_events (expectation_id, created_at desc);

alter table public.student_assessment_events enable row level security;
revoke all on table public.student_assessment_events from public, anon, authenticated;
grant select, insert on table public.student_assessment_events to authenticated;
grant usage, select on sequence public.student_assessment_events_id_seq to authenticated;

drop policy if exists "Students and teachers can read assessment evidence" on public.student_assessment_events;
drop policy if exists "Students and teachers can read assigned assessment evidence" on public.student_assessment_events;
create policy "Students and teachers can read assigned assessment evidence"
  on public.student_assessment_events
  for select
  to authenticated
  using (
    student_id = (select auth.uid())
    or (
      public.is_hub_teacher()
      and public.hub_teacher_can_access_subject(subject)
      and public.hub_teacher_can_access_student(student_email)
    )
  );

drop policy if exists "Teachers can add assessment overrides" on public.student_assessment_events;
create policy "Teachers can add assessment overrides"
  on public.student_assessment_events
  for insert
  to authenticated
  with check (
    source = 'override'
    and created_by = (select auth.uid())
    and public.is_hub_teacher()
    and public.hub_teacher_can_access_subject(subject)
    and public.hub_teacher_can_access_student(student_email)
  );

create table if not exists public.hub_assessment_settings (
  setting_key text primary key check (setting_key = 'aggregation_mode'),
  aggregation_mode text not null check (aggregation_mode in ('average', 'latest', 'best')),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.hub_assessment_settings
  drop constraint if exists hub_assessment_settings_aggregation_mode_check;
alter table public.hub_assessment_settings
  add constraint hub_assessment_settings_aggregation_mode_check
  check (aggregation_mode in ('average', 'latest', 'best'));

insert into public.hub_assessment_settings (setting_key, aggregation_mode)
values ('aggregation_mode', 'average')
on conflict (setting_key) do update
set aggregation_mode = excluded.aggregation_mode,
    updated_at = now()
where hub_assessment_settings.updated_by is null;

alter table public.hub_assessment_settings enable row level security;
revoke all on table public.hub_assessment_settings from public, anon, authenticated;
grant select, insert, update on table public.hub_assessment_settings to authenticated;

drop policy if exists "Authenticated users can read assessment settings" on public.hub_assessment_settings;
create policy "Authenticated users can read assessment settings"
  on public.hub_assessment_settings
  for select
  to authenticated
  using (true);

drop policy if exists "Teachers can update assessment settings" on public.hub_assessment_settings;
create policy "Teachers can update assessment settings"
  on public.hub_assessment_settings
  for all
  to authenticated
  using (public.is_hub_teacher())
  with check (public.is_hub_teacher());

create or replace function public.assessment_level_from_percent(p_percent numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_percent >= 90 then 'A'
    when p_percent >= 75 then 'B'
    when p_percent >= 60 then 'C'
    else 'D'
  end;
$$;

revoke all on function public.assessment_level_from_percent(numeric) from public, anon, authenticated;

create or replace function public.link_assessment_student_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.expectation_id is not null and not exists (
    select 1
    from public.assessment_expectations as expectations
    where expectations.id = new.expectation_id
      and expectations.subject = new.subject
      and expectations.topic = new.topic
      and expectations.criterion = new.criterion
  ) and not exists (
    select 1
    from public.assessment_expectations as expectations
    where expectations.id = new.expectation_id
      and expectations.subject = 'commun'
      and expectations.topic = 'transversal'
      and expectations.criterion = new.criterion
  ) then
    raise exception 'The assessment expectation does not match the subject, topic, and criterion.';
  end if;

  if new.student_id is null then
    select users.id
      into new.student_id
      from auth.users as users
      where lower(users.email) = lower(new.student_email)
      order by users.created_at
      limit 1;
  end if;
  if new.created_by is null then
    new.created_by := auth.uid();
  end if;
  return new;
end;
$$;

revoke all on function public.link_assessment_student_account() from public, anon, authenticated;

drop trigger if exists student_assessment_events_link_accounts on public.student_assessment_events;
create trigger student_assessment_events_link_accounts
  before insert on public.student_assessment_events
  for each row
  execute function public.link_assessment_student_account();

create or replace function public.record_assessment_evidence_from_response()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  mission_topic text;
  selected_expectations text[];
  criterion_key text;
  expectation_key text;
  expectation_criterion text;
  criterion_percent numeric;
  criterion_level text;
begin
  select games.topic, games.assessment_expectations
    into mission_topic, selected_expectations
    from public.hub_games as games
    where games.id = new.quest_id;

  if not found then
    return new;
  end if;

  selected_expectations := coalesce(selected_expectations, array[]::text[]);
  foreach criterion_key in array array['C1', 'C2', 'C3', 'C4'] loop
    criterion_percent := nullif(new.competencies ->> criterion_key, '')::numeric;
    if criterion_percent is null and exists (
      select 1
      from public.assessment_expectations as expectations
      where expectations.id = any(selected_expectations)
        and (
          (
            expectations.subject = new.subject
            and expectations.topic = mission_topic
          )
          or (
            expectations.subject = 'commun'
            and expectations.topic = 'transversal'
          )
        )
        and expectations.criterion = criterion_key
    ) then
      criterion_percent := new.score_percent;
    end if;

    if criterion_percent is not null then
      criterion_level := public.assessment_level_from_percent(criterion_percent);
      insert into public.student_assessment_events (
        student_id, student_email, student_name, classroom, subject, topic,
        criterion, expectation_id, level, mission_title, score_percent,
        source, source_response_id, created_by
      ) values (
        new.student_id, new.student_email, new.student_name, new.classroom, new.subject,
        mission_topic, criterion_key, null, criterion_level, new.quest_title,
        criterion_percent, new.source, new.id, auth.uid()
      );
    end if;
  end loop;

  foreach expectation_key in array selected_expectations loop
    select expectations.criterion
      into expectation_criterion
      from public.assessment_expectations as expectations
      where expectations.id = expectation_key
        and (
          (
            expectations.subject = new.subject
            and expectations.topic = mission_topic
          )
          or (
            expectations.subject = 'commun'
            and expectations.topic = 'transversal'
          )
        );
    if not found then
      continue;
    end if;

    criterion_percent := nullif(new.competencies ->> expectation_criterion, '')::numeric;
    if criterion_percent is null then
      criterion_percent := new.score_percent;
    end if;

    insert into public.student_assessment_events (
      student_id, student_email, student_name, classroom, subject, topic,
      criterion, expectation_id, level, mission_title, score_percent,
      source, source_response_id, created_by
    ) values (
      new.student_id, new.student_email, new.student_name, new.classroom, new.subject,
      mission_topic, expectation_criterion,
      expectation_key,
      public.assessment_level_from_percent(criterion_percent),
      new.quest_title, criterion_percent, new.source, new.id, auth.uid()
    );
  end loop;

  return new;
end;
$$;

revoke all on function public.record_assessment_evidence_from_response() from public, anon, authenticated;

drop trigger if exists student_responses_record_assessment_evidence on public.student_responses;
create trigger student_responses_record_assessment_evidence
  after insert on public.student_responses
  for each row
  execute function public.record_assessment_evidence_from_response();
