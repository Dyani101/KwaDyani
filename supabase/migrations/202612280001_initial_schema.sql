create extension if not exists pgcrypto with schema extensions;

create type public.task_status as enum ('todo', 'in_progress', 'done');
create type public.task_priority as enum ('low', 'normal', 'high', 'urgent');
create type public.task_recurrence as enum ('none', 'daily', 'weekly', 'monthly', 'custom');
create type public.shopping_list_kind as enum ('monthly_groceries', 'general');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Home partner',
  avatar_url text,
  created_at timestamptz not null default now()
);

create table public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table public.household_memberships (
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  role text not null check (role in ('owner', 'partner')),
  created_at timestamptz not null default now(),
  primary key (household_id, user_id)
);
create index household_memberships_household_idx on public.household_memberships(household_id);

create table public.household_invitations (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  token_hash text not null unique,
  invited_by uuid not null references public.profiles(id),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);
create index household_invitations_expiry_idx on public.household_invitations(expires_at);

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 40),
  color text not null default '#d8c5ee',
  icon text not null default 'sparkles',
  created_at timestamptz not null default now(),
  unique (household_id, name)
);

create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 160),
  description text not null default '',
  category text not null default 'Other',
  status public.task_status not null default 'todo',
  priority public.task_priority not null default 'normal',
  assigned_to uuid[] not null default '{}',
  due_at timestamptz,
  reminder_at timestamptz,
  tags text[] not null default '{}',
  recurrence public.task_recurrence not null default 'none',
  recurrence_interval integer not null default 1 check (recurrence_interval between 1 and 365),
  attachments text[] not null default '{}',
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  reminder_sent_at timestamptz,
  check (cardinality(assigned_to) <= 2)
);
create index tasks_household_status_idx on public.tasks(household_id, status);
create index tasks_due_idx on public.tasks(household_id, due_at) where due_at is not null;
create index tasks_created_idx on public.tasks(household_id, created_at desc);

create table public.task_comments (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  task_id uuid not null references public.tasks(id) on delete cascade,
  author_id uuid not null references public.profiles(id),
  body text not null check (length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index task_comments_task_idx on public.task_comments(task_id, created_at);

create table public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 100),
  kind public.shopping_list_kind not null default 'general',
  month date,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check (
    (kind = 'monthly_groceries' and month is not null)
    or (kind = 'general' and month is null)
  )
);
create unique index shopping_lists_household_month_idx
  on public.shopping_lists(household_id, kind, month)
  where kind = 'monthly_groceries';
create index shopping_lists_household_created_idx on public.shopping_lists(household_id, created_at desc);

create table public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  list_id uuid not null references public.shopping_lists(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 160),
  quantity text not null default '1',
  estimated_price numeric(10, 2) check (estimated_price is null or estimated_price >= 0),
  purchased boolean not null default false,
  assigned_to uuid[] not null default '{}',
  added_by uuid not null references public.profiles(id),
  purchased_by uuid references public.profiles(id),
  purchased_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (cardinality(assigned_to) <= 2)
);
create index shopping_items_list_idx on public.shopping_items(list_id, purchased, created_at);
create index shopping_items_household_idx on public.shopping_items(household_id);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  kind text not null,
  title text not null,
  body text not null default '',
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_unread_idx on public.notifications(recipient_id, created_at desc) where read_at is null;

create table public.activity_events (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  actor_id uuid not null references public.profiles(id),
  kind text not null,
  summary text not null,
  entity_id uuid,
  created_at timestamptz not null default now()
);
create index activity_events_household_idx on public.activity_events(household_id, created_at desc);

create or replace function public.is_household_member(target_household uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.household_memberships
    where household_id = target_household and user_id = auth.uid()
  );
$$;

create or replace function public.profiles_share_household(target_user uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select target_user = auth.uid()
    or exists (
      select 1
      from public.household_memberships mine
      join public.household_memberships theirs using (household_id)
      where mine.user_id = auth.uid() and theirs.user_id = target_user
    );
$$;

create or replace function public.enforce_two_household_members()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform 1 from public.households where id = new.household_id for update;
  if (select count(*) from public.household_memberships where household_id = new.household_id) >= 2 then
    raise exception 'This household already has two partners';
  end if;
  return new;
end;
$$;
create trigger household_membership_limit
before insert on public.household_memberships
for each row execute function public.enforce_two_household_members();

create or replace function public.validate_household_assignments()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'shopping_items' and not exists (
    select 1
    from public.shopping_lists l
    where l.id = new.list_id and l.household_id = new.household_id
  ) then
    raise exception 'Shopping items must belong to a list in this household';
  end if;
  if exists (
    select 1
    from unnest(new.assigned_to) assigned_user
    where not exists (
      select 1 from public.household_memberships m
      where m.household_id = new.household_id and m.user_id = assigned_user
    )
  ) then
    raise exception 'Assignments must belong to this household';
  end if;
  return new;
end;
$$;
create trigger tasks_validate_assignments
before insert or update of assigned_to, household_id on public.tasks
for each row execute function public.validate_household_assignments();
create trigger shopping_items_validate_assignments
before insert or update of assigned_to, household_id on public.shopping_items
for each row execute function public.validate_household_assignments();

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  if tg_table_name = 'tasks' then
    new.completed_at = case when new.status = 'done' then coalesce(old.completed_at, now()) else null end;
  end if;
  return new;
end;
$$;
create trigger tasks_touch_updated_at before update on public.tasks
for each row execute function public.touch_updated_at();
create trigger shopping_items_touch_updated_at before update on public.shopping_items
for each row execute function public.touch_updated_at();

create or replace function public.validate_task_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (
    select 1
    from public.tasks t
    where t.id = new.task_id and t.household_id = new.household_id
  ) then
    raise exception 'Comments must belong to a task in this household';
  end if;
  return new;
end;
$$;
create trigger task_comments_validate before insert or update on public.task_comments
for each row execute function public.validate_task_comment();

create or replace function public.reset_task_reminder()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.reminder_at is distinct from old.reminder_at or new.due_at is distinct from old.due_at then
    new.reminder_sent_at = null;
  end if;
  return new;
end;
$$;
create trigger tasks_reset_reminder before update of reminder_at, due_at on public.tasks
for each row execute function public.reset_task_reminder();

create or replace function public.create_profile_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), split_part(new.email, '@', 1), 'Home partner')
  );
  return new;
end;
$$;
create trigger auth_user_create_profile
after insert on auth.users
for each row execute function public.create_profile_for_new_user();

create or replace function public.create_household(household_name text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  new_household uuid;
  groceries_list uuid;
begin
  if auth.uid() is null then raise exception 'You must be signed in'; end if;
  if exists (select 1 from public.household_memberships where user_id = auth.uid()) then
    raise exception 'Your account already belongs to a household';
  end if;
  insert into public.households(name, created_by)
  values (trim(household_name), auth.uid())
  returning id into new_household;
  insert into public.household_memberships(household_id, user_id, role)
  values (new_household, auth.uid(), 'owner');

  insert into public.categories(household_id, name, color, icon) values
    (new_household, 'Cleaning', '#e8dcf5', 'sparkles'),
    (new_household, 'Groceries', '#dcebd9', 'shopping-basket'),
    (new_household, 'Shopping', '#f9dce5', 'shopping-bag'),
    (new_household, 'Errands', '#dce8f6', 'map-pin'),
    (new_household, 'Household maintenance', '#f5e8c8', 'wrench'),
    (new_household, 'Important purchases', '#f2d8ce', 'star'),
    (new_household, 'Personal', '#e6e1f5', 'heart'),
    (new_household, 'Other', '#e8e6df', 'circle-dashed');

  insert into public.tasks(household_id, title, category, recurrence, created_by) values
    (new_household, 'Clean the couch', 'Cleaning', 'none', auth.uid()),
    (new_household, 'Go get medication', 'Errands', 'none', auth.uid()),
    (new_household, 'Get rid of the old beds', 'Household maintenance', 'none', auth.uid()),
    (new_household, 'Purchase new bedding', 'Important purchases', 'none', auth.uid()),
    (new_household, 'Go purchase our rings', 'Important purchases', 'none', auth.uid()),
    (new_household, 'Do this month''s groceries', 'Groceries', 'monthly', auth.uid());

  insert into public.shopping_lists(household_id, name, kind, month, created_by)
  values (new_household, 'Monthly groceries', 'monthly_groceries', date_trunc('month', current_date)::date, auth.uid())
  returning id into groceries_list;

  insert into public.activity_events(household_id, actor_id, kind, summary)
  values (new_household, auth.uid(), 'household_created', 'started your home together');
  return new_household;
end;
$$;

create or replace function public.create_household_invitation()
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  home_id uuid;
  token text;
begin
  select household_id into home_id from public.household_memberships where user_id = auth.uid();
  if home_id is null then raise exception 'Create a household before inviting a partner'; end if;
  if (select count(*) from public.household_memberships where household_id = home_id) >= 2 then
    raise exception 'Your household already has two partners';
  end if;
  token := encode(gen_random_bytes(24), 'hex');
  update public.household_invitations
  set expires_at = now()
  where household_id = home_id and accepted_at is null and expires_at > now();
  insert into public.household_invitations(household_id, token_hash, invited_by, expires_at)
  values (home_id, encode(digest(token, 'sha256'), 'hex'), auth.uid(), now() + interval '7 days');
  return token;
end;
$$;

create or replace function public.accept_household_invitation(invitation_token text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  invite public.household_invitations%rowtype;
begin
  if auth.uid() is null then raise exception 'Sign in before accepting an invitation'; end if;
  if exists (select 1 from public.household_memberships where user_id = auth.uid()) then
    raise exception 'Your account already belongs to a household';
  end if;
  select * into invite
  from public.household_invitations
  where token_hash = encode(digest(trim(invitation_token), 'sha256'), 'hex')
  for update;
  if not found or invite.accepted_at is not null or invite.expires_at <= now() then
    raise exception 'This invitation is invalid or has expired';
  end if;
  if (select count(*) from public.household_memberships where household_id = invite.household_id) >= 2 then
    raise exception 'This household already has two partners';
  end if;
  insert into public.household_memberships(household_id, user_id, role)
  values (invite.household_id, auth.uid(), 'partner');
  update public.household_invitations set accepted_at = now() where id = invite.id;
  insert into public.activity_events(household_id, actor_id, kind, summary)
  values (invite.household_id, auth.uid(), 'partner_joined', 'joined the household');
  insert into public.notifications(household_id, recipient_id, actor_id, kind, title, body)
  select invite.household_id, m.user_id, auth.uid(), 'partner_joined', 'Your partner is home', 'Your household is ready to sync.'
  from public.household_memberships m
  where m.household_id = invite.household_id and m.user_id <> auth.uid();
  return invite.household_id;
end;
$$;

create or replace function public.complete_household_task(target_task_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  current_task public.tasks%rowtype;
  next_due timestamptz;
  next_reminder timestamptz;
begin
  select * into current_task from public.tasks where id = target_task_id for update;
  if not found or not public.is_household_member(current_task.household_id) then
    raise exception 'Task not found';
  end if;
  if current_task.status = 'done' then return; end if;
  update public.tasks set status = 'done' where id = target_task_id;
  if current_task.recurrence <> 'none' then
    if current_task.due_at is null then
      next_due := null;
      next_reminder := null;
    else
      next_due := case current_task.recurrence
        when 'daily' then current_task.due_at + (current_task.recurrence_interval || ' days')::interval
        when 'weekly' then current_task.due_at + (7 * current_task.recurrence_interval || ' days')::interval
        when 'monthly' then current_task.due_at + make_interval(months => current_task.recurrence_interval)
        when 'custom' then current_task.due_at + make_interval(days => current_task.recurrence_interval)
        else null
      end;
      next_reminder := case
        when current_task.reminder_at is null or current_task.due_at is null then null
        else next_due - (current_task.due_at - current_task.reminder_at)
      end;
    end if;
    insert into public.tasks(
      household_id, title, description, category, status, priority, assigned_to,
      due_at, reminder_at, tags, recurrence, recurrence_interval, attachments, created_by
    ) values (
      current_task.household_id, current_task.title, current_task.description, current_task.category,
      'todo', current_task.priority, current_task.assigned_to, next_due, next_reminder,
      current_task.tags, current_task.recurrence, current_task.recurrence_interval,
      current_task.attachments, current_task.created_by
    );
  end if;
end;
$$;

create or replace function public.dispatch_due_task_reminders()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  home_id uuid;
  due_task public.tasks%rowtype;
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'You must be signed in'; end if;
  select household_id into home_id from public.household_memberships where user_id = actor;
  if home_id is null then return; end if;
  for due_task in
    select * from public.tasks
    where household_id = home_id
      and reminder_at <= now()
      and reminder_sent_at is null
      and status <> 'done'
    for update skip locked
  loop
    update public.tasks set reminder_sent_at = now() where id = due_task.id;
    insert into public.notifications(household_id, recipient_id, actor_id, kind, title, body, entity_id)
    select home_id, member.user_id, actor, 'task_reminder', 'A gentle reminder', due_task.title, due_task.id
    from public.household_memberships member
    where member.household_id = home_id
      and (
        cardinality(due_task.assigned_to) = 0
        or member.user_id = any(due_task.assigned_to)
      );
  end loop;
end;
$$;

create or replace function public.record_task_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  actor uuid := coalesce(auth.uid(), new.created_by);
  event_kind text;
  event_summary text;
begin
  if tg_op = 'INSERT' then
    event_kind := 'task_created';
    event_summary := 'added ' || new.title;
  elsif old.status is distinct from new.status then
    event_kind := case when new.status = 'done' then 'task_completed' else 'task_status_changed' end;
    event_summary := case
      when new.status = 'done' then 'completed ' || new.title
      when new.status = 'in_progress' then 'started ' || new.title
      else 'moved ' || new.title || ' to To do'
    end;
  else
    event_kind := 'task_updated';
    event_summary := 'updated ' || new.title;
  end if;
  insert into public.activity_events(household_id, actor_id, kind, summary, entity_id)
  values (new.household_id, actor, event_kind, event_summary, new.id);
  insert into public.notifications(household_id, recipient_id, actor_id, kind, title, body, entity_id)
  select new.household_id, m.user_id, actor, event_kind, event_summary, new.title, new.id
  from public.household_memberships m
  where m.household_id = new.household_id and m.user_id <> actor;
  return new;
end;
$$;
create trigger tasks_activity_created after insert on public.tasks
for each row execute function public.record_task_activity();
create trigger tasks_activity_updated after update of title, description, category, status, priority, assigned_to, due_at, reminder_at, tags, recurrence, recurrence_interval on public.tasks
for each row execute function public.record_task_activity();

create or replace function public.record_comment_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  task_title text;
begin
  select title into task_title from public.tasks where id = new.task_id;
  insert into public.activity_events(household_id, actor_id, kind, summary, entity_id)
  values (new.household_id, new.author_id, 'task_comment', 'commented on ' || task_title, new.task_id);
  insert into public.notifications(household_id, recipient_id, actor_id, kind, title, body, entity_id)
  select new.household_id, m.user_id, new.author_id, 'task_comment', 'New task comment', task_title, new.task_id
  from public.household_memberships m
  where m.household_id = new.household_id and m.user_id <> new.author_id;
  return new;
end;
$$;
create trigger task_comments_activity after insert on public.task_comments
for each row execute function public.record_comment_activity();

create or replace function public.record_shopping_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  actor uuid := coalesce(auth.uid(), new.added_by);
  event_kind text;
  event_summary text;
begin
  if tg_op = 'INSERT' then
    event_kind := 'shopping_item_added';
    event_summary := 'added ' || new.name || ' to the shopping list';
  elsif new.purchased then
    event_kind := 'shopping_item_purchased';
    event_summary := 'picked up ' || new.name;
  else
    event_kind := 'shopping_item_unpurchased';
    event_summary := 'put ' || new.name || ' back on the list';
  end if;
  insert into public.activity_events(household_id, actor_id, kind, summary, entity_id)
  values (new.household_id, actor, event_kind, event_summary, new.id);
  insert into public.notifications(household_id, recipient_id, actor_id, kind, title, body, entity_id)
  select new.household_id, m.user_id, actor, event_kind, 'Shopping list updated', event_summary, new.id
  from public.household_memberships m
  where m.household_id = new.household_id and m.user_id <> actor;
  return new;
end;
$$;
create trigger shopping_items_added_activity after insert on public.shopping_items
for each row execute function public.record_shopping_activity();
create trigger shopping_items_purchased_activity after update of purchased on public.shopping_items
for each row execute function public.record_shopping_activity();

alter table public.profiles enable row level security;
alter table public.households enable row level security;
alter table public.household_memberships enable row level security;
alter table public.household_invitations enable row level security;
alter table public.categories enable row level security;
alter table public.tasks enable row level security;
alter table public.task_comments enable row level security;
alter table public.shopping_lists enable row level security;
alter table public.shopping_items enable row level security;
alter table public.notifications enable row level security;
alter table public.activity_events enable row level security;

create policy "Profiles are visible within a household" on public.profiles
for select using (public.profiles_share_household(id));
create policy "Users update their own profile" on public.profiles
for update using (id = auth.uid()) with check (id = auth.uid());

create policy "Members read their household" on public.households
for select using (public.is_household_member(id));
create policy "Members see their household partners" on public.household_memberships
for select using (public.is_household_member(household_id));
create policy "Household members read categories" on public.categories
for select using (public.is_household_member(household_id));
create policy "Household members create categories" on public.categories
for insert with check (public.is_household_member(household_id));
create policy "Household members update categories" on public.categories
for update using (public.is_household_member(household_id)) with check (public.is_household_member(household_id));
create policy "Household members delete categories" on public.categories
for delete using (public.is_household_member(household_id));

create policy "Household members read tasks" on public.tasks
for select using (public.is_household_member(household_id));
create policy "Household members create tasks" on public.tasks
for insert with check (public.is_household_member(household_id) and created_by = auth.uid());
create policy "Household members update tasks" on public.tasks
for update using (public.is_household_member(household_id)) with check (public.is_household_member(household_id));
create policy "Household members delete tasks" on public.tasks
for delete using (public.is_household_member(household_id));

create policy "Household members read task comments" on public.task_comments
for select using (public.is_household_member(household_id));
create policy "Household members add task comments" on public.task_comments
for insert with check (public.is_household_member(household_id) and author_id = auth.uid());
create policy "Authors edit their comments" on public.task_comments
for update using (author_id = auth.uid() and public.is_household_member(household_id))
with check (author_id = auth.uid() and public.is_household_member(household_id));
create policy "Authors delete their comments" on public.task_comments
for delete using (author_id = auth.uid() and public.is_household_member(household_id));

create policy "Household members read shopping lists" on public.shopping_lists
for select using (public.is_household_member(household_id));
create policy "Household members create shopping lists" on public.shopping_lists
for insert with check (public.is_household_member(household_id) and created_by = auth.uid());
create policy "Household members update shopping lists" on public.shopping_lists
for update using (public.is_household_member(household_id)) with check (public.is_household_member(household_id));
create policy "Household members delete shopping lists" on public.shopping_lists
for delete using (public.is_household_member(household_id));

create policy "Household members read shopping items" on public.shopping_items
for select using (public.is_household_member(household_id));
create policy "Household members add shopping items" on public.shopping_items
for insert with check (public.is_household_member(household_id) and added_by = auth.uid());
create policy "Household members update shopping items" on public.shopping_items
for update using (public.is_household_member(household_id)) with check (public.is_household_member(household_id));
create policy "Household members delete shopping items" on public.shopping_items
for delete using (public.is_household_member(household_id));

create policy "Users read their notifications" on public.notifications
for select using (recipient_id = auth.uid() and public.is_household_member(household_id));
create policy "Users update their notifications" on public.notifications
for update using (recipient_id = auth.uid()) with check (recipient_id = auth.uid());
create policy "Household members read activity" on public.activity_events
for select using (public.is_household_member(household_id));

grant execute on function public.create_household(text) to authenticated;
grant execute on function public.create_household_invitation() to authenticated;
grant execute on function public.accept_household_invitation(text) to authenticated;
grant execute on function public.complete_household_task(uuid) to authenticated;
grant execute on function public.dispatch_due_task_reminders() to authenticated;

alter publication supabase_realtime add table public.household_memberships;
alter publication supabase_realtime add table public.tasks;
alter publication supabase_realtime add table public.shopping_lists;
alter publication supabase_realtime add table public.shopping_items;
alter publication supabase_realtime add table public.notifications;
alter publication supabase_realtime add table public.activity_events;
