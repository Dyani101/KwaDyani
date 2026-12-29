alter table public.tasks
  add column if not exists visibility text not null default 'shared';

alter table public.profiles
  add column if not exists celebrations_enabled boolean not null default true;

update public.tasks set visibility = 'shared' where visibility is null;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'tasks_visibility_check'
      and conrelid = 'public.tasks'::regclass
  ) then
    alter table public.tasks
      add constraint tasks_visibility_check
      check (visibility in ('shared', 'private'));
  end if;
end;
$$;

create index if not exists tasks_household_visibility_idx
  on public.tasks(household_id, visibility, created_by);

create or replace function public.can_access_task(target_task_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.tasks t
    where t.id = target_task_id
      and public.is_household_member(t.household_id)
      and (t.visibility = 'shared' or t.created_by = auth.uid())
  );
$$;

create or replace function public.can_access_task_entity(target_entity_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  task_household uuid;
  task_owner uuid;
  task_visibility text;
begin
  if target_entity_id is null then return true; end if;
  select household_id, created_by, visibility
    into task_household, task_owner, task_visibility
    from public.tasks
    where id = target_entity_id;
  if not found then return true; end if;
  return public.is_household_member(task_household)
    and (task_visibility = 'shared' or task_owner = auth.uid());
end;
$$;

revoke all on function public.can_access_task(uuid) from public;
revoke all on function public.can_access_task_entity(uuid) from public;
grant execute on function public.can_access_task(uuid) to authenticated;
grant execute on function public.can_access_task_entity(uuid) to authenticated;

create or replace function public.validate_private_task()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
    and (
      new.created_by is distinct from old.created_by
      or new.household_id is distinct from old.household_id
    ) then
    raise exception 'Task creator and household cannot be changed';
  end if;

  if new.visibility = 'private' and exists (
    select 1
    from unnest(new.assigned_to) as assignment(user_id)
    where assignment.user_id <> new.created_by
  ) then
    raise exception 'Private tasks can only be assigned to their creator';
  end if;
  return new;
end;
$$;

create trigger tasks_private_validation
before insert or update on public.tasks
for each row execute function public.validate_private_task();

drop policy if exists "Household members read tasks" on public.tasks;
drop policy if exists "Household members create tasks" on public.tasks;
drop policy if exists "Household members update tasks" on public.tasks;
drop policy if exists "Household members delete tasks" on public.tasks;

create policy "Members read shared tasks and their own private tasks"
on public.tasks for select
using (
  public.is_household_member(household_id)
  and (visibility = 'shared' or created_by = auth.uid())
);

create policy "Members create shared tasks and private tasks for themselves"
on public.tasks for insert
with check (
  public.is_household_member(household_id)
  and created_by = auth.uid()
);

create policy "Members update shared tasks and their own private tasks"
on public.tasks for update
using (
  public.is_household_member(household_id)
  and (visibility = 'shared' or created_by = auth.uid())
)
with check (
  public.is_household_member(household_id)
  and (visibility = 'shared' or created_by = auth.uid())
);

create policy "Members delete shared tasks and their own private tasks"
on public.tasks for delete
using (
  public.is_household_member(household_id)
  and (visibility = 'shared' or created_by = auth.uid())
);

drop policy if exists "Household members read task comments" on public.task_comments;
drop policy if exists "Household members add task comments" on public.task_comments;
drop policy if exists "Authors edit their comments" on public.task_comments;
drop policy if exists "Authors delete their comments" on public.task_comments;

create policy "Members read comments on accessible tasks"
on public.task_comments for select
using (
  public.is_household_member(household_id)
  and public.can_access_task(task_id)
);

create policy "Members comment on accessible tasks"
on public.task_comments for insert
with check (
  public.is_household_member(household_id)
  and author_id = auth.uid()
  and public.can_access_task(task_id)
);

create policy "Authors edit comments on accessible tasks"
on public.task_comments for update
using (
  author_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task(task_id)
)
with check (
  author_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task(task_id)
);

create policy "Authors delete comments on accessible tasks"
on public.task_comments for delete
using (
  author_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task(task_id)
);

drop policy if exists "Users read their notifications" on public.notifications;
create policy "Users read notifications for accessible entities"
on public.notifications for select
using (
  recipient_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task_entity(entity_id)
);

drop policy if exists "Users update their notifications" on public.notifications;
create policy "Users update their accessible notifications"
on public.notifications for update
using (
  recipient_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task_entity(entity_id)
)
with check (
  recipient_id = auth.uid()
  and public.is_household_member(household_id)
  and public.can_access_task_entity(entity_id)
);

drop policy if exists "Household members read activity" on public.activity_events;
create policy "Members read activity for accessible entities"
on public.activity_events for select
using (
  public.is_household_member(household_id)
  and public.can_access_task_entity(entity_id)
);

drop function public.complete_household_task(uuid);

create function public.complete_household_task(target_task_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  current_task public.tasks%rowtype;
  next_due timestamptz;
  next_reminder timestamptz;
begin
  select * into current_task
  from public.tasks
  where id = target_task_id
  for update;

  if not found or not public.can_access_task(target_task_id) then
    raise exception 'Task not found';
  end if;
  if current_task.status = 'done' then return false; end if;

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
      household_id, visibility, title, description, category, status, priority,
      assigned_to, due_at, reminder_at, tags, recurrence, recurrence_interval,
      attachments, created_by
    ) values (
      current_task.household_id, current_task.visibility, current_task.title,
      current_task.description, current_task.category, 'todo',
      current_task.priority, current_task.assigned_to, next_due, next_reminder,
      current_task.tags, current_task.recurrence,
      current_task.recurrence_interval, current_task.attachments,
      current_task.created_by
    );
  end if;

  return true;
end;
$$;

revoke all on function public.complete_household_task(uuid) from public;
grant execute on function public.complete_household_task(uuid) to authenticated;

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
  select household_id into home_id
  from public.household_memberships
  where user_id = actor;
  if home_id is null then return; end if;

  for due_task in
    select *
    from public.tasks
    where household_id = home_id
      and reminder_at <= now()
      and reminder_sent_at is null
      and status <> 'done'
      and (visibility = 'shared' or created_by = actor)
    for update skip locked
  loop
    update public.tasks set reminder_sent_at = now() where id = due_task.id;
    insert into public.notifications(
      household_id, recipient_id, actor_id, kind, title, body, entity_id
    )
    select
      home_id, member.user_id, actor, 'task_reminder',
      'A gentle reminder', due_task.title, due_task.id
    from public.household_memberships member
    where member.household_id = home_id
      and (
        (due_task.visibility = 'private' and member.user_id = due_task.created_by)
        or (
          due_task.visibility = 'shared'
          and (
            cardinality(due_task.assigned_to) = 0
            or member.user_id = any(due_task.assigned_to)
          )
        )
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
  actor uuid;
  event_kind text;
  event_summary text;
begin
  if tg_op = 'DELETE' then
    if old.visibility = 'private' then return old; end if;
    actor := coalesce(auth.uid(), old.created_by);
    insert into public.activity_events(household_id, actor_id, kind, summary, entity_id)
    values (old.household_id, actor, 'task_deleted', 'removed ' || old.title, old.id);
    return old;
  end if;

  if new.visibility = 'private' then
    if tg_op = 'UPDATE' and old.visibility = 'shared' then
      delete from public.activity_events
      where entity_id = new.id and kind like 'task_%';
      delete from public.notifications
      where entity_id = new.id and kind like 'task_%';
    end if;
    return new;
  end if;

  actor := coalesce(auth.uid(), new.created_by);
  if tg_op = 'INSERT' then
    event_kind := 'task_created';
    event_summary := 'added ' || new.title;
  elsif old.status is distinct from new.status then
    event_kind := case
      when new.status = 'done' then 'task_completed'
      else 'task_status_changed'
    end;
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
  insert into public.notifications(
    household_id, recipient_id, actor_id, kind, title, body, entity_id
  )
  select new.household_id, member.user_id, actor, event_kind, event_summary,
    new.title, new.id
  from public.household_memberships member
  where member.household_id = new.household_id and member.user_id <> actor;
  return new;
end;
$$;

drop trigger if exists tasks_activity_created on public.tasks;
drop trigger if exists tasks_activity_updated on public.tasks;
drop trigger if exists tasks_activity_deleted on public.tasks;

create trigger tasks_activity_created
after insert on public.tasks
for each row execute function public.record_task_activity();

create trigger tasks_activity_updated
after update of title, description, category, status, priority, assigned_to,
  due_at, reminder_at, tags, recurrence, recurrence_interval, visibility
on public.tasks
for each row execute function public.record_task_activity();

create trigger tasks_activity_deleted
after delete on public.tasks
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
  select title into task_title
  from public.tasks
  where id = new.task_id and visibility = 'shared';
  if not found then return new; end if;

  insert into public.activity_events(household_id, actor_id, kind, summary, entity_id)
  values (new.household_id, new.author_id, 'task_comment', 'commented on ' || task_title, new.task_id);
  insert into public.notifications(
    household_id, recipient_id, actor_id, kind, title, body, entity_id
  )
  select new.household_id, member.user_id, new.author_id, 'task_comment',
    'New task comment', task_title, new.task_id
  from public.household_memberships member
  where member.household_id = new.household_id and member.user_id <> new.author_id;
  return new;
end;
$$;
