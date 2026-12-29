begin;

select plan(18);

insert into auth.users (id, email)
values
  ('10000000-0000-0000-0000-000000000001', 'private-task-a@example.test'),
  ('10000000-0000-0000-0000-000000000002', 'private-task-b@example.test');

insert into public.households (id, name, created_by)
values (
  '20000000-0000-0000-0000-000000000001',
  'Private task test home',
  '10000000-0000-0000-0000-000000000001'
);

insert into public.household_memberships (household_id, user_id, role)
values
  (
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    'owner'
  ),
  (
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    'partner'
  );

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '10000000-0000-0000-0000-000000000001',
  true
);
select set_config('request.jwt.claim.role', 'authenticated', true);

insert into public.tasks (id, household_id, title, created_by)
values (
  '30000000-0000-0000-0000-000000000001',
  '20000000-0000-0000-0000-000000000001',
  'Shared task',
  '10000000-0000-0000-0000-000000000001'
);

insert into public.tasks (id, household_id, title, visibility, created_by)
values (
  '30000000-0000-0000-0000-000000000002',
  '20000000-0000-0000-0000-000000000001',
  'Private plan',
  'private',
  '10000000-0000-0000-0000-000000000001'
);

insert into public.task_comments (household_id, task_id, author_id, body)
values (
  '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000002',
  '10000000-0000-0000-0000-000000000001',
  'A private note'
);

select is(
  (select visibility from public.tasks where id = '30000000-0000-0000-0000-000000000001'),
  'shared',
  'existing task default stays shared'
);
select is(
  (select count(*)::integer from public.tasks where id = '30000000-0000-0000-0000-000000000002'),
  1,
  'creator can read their private task'
);

select set_config(
  'request.jwt.claim.sub',
  '10000000-0000-0000-0000-000000000002',
  true
);
select is(
  (select count(*)::integer from public.tasks where id = '30000000-0000-0000-0000-000000000001'),
  1,
  'partner can read shared tasks'
);
select is(
  (select count(*)::integer from public.tasks where id = '30000000-0000-0000-0000-000000000002'),
  0,
  'partner cannot fetch a private task by id'
);
select is(
  (select count(*)::integer from public.task_comments where task_id = '30000000-0000-0000-0000-000000000002'),
  0,
  'partner cannot read private task comments'
);
select is(
  (select count(*)::integer from public.activity_events where entity_id = '30000000-0000-0000-0000-000000000002'),
  0,
  'private task creates no household activity'
);
select is(
  (select count(*)::integer from public.notifications where entity_id = '30000000-0000-0000-0000-000000000002'),
  0,
  'private task creates no partner notification'
);
select throws_ok(
  $$select public.complete_household_task('30000000-0000-0000-0000-000000000002'::uuid);$$,
  'P0001',
  'Task not found',
  'partner cannot complete a private task by id'
);
select is(
  (
    with changed as (
      update public.tasks
      set title = 'Partner changed this'
      where id = '30000000-0000-0000-0000-000000000002'
      returning id
    )
    select count(*)::integer from changed
  ),
  0,
  'partner cannot update a private task'
);
select is(
  (
    with removed as (
      delete from public.tasks
      where id = '30000000-0000-0000-0000-000000000002'
      returning id
    )
    select count(*)::integer from removed
  ),
  0,
  'partner cannot delete a private task'
);

select set_config(
  'request.jwt.claim.sub',
  '10000000-0000-0000-0000-000000000001',
  true
);
select is(
  (
    with changed as (
      update public.tasks
      set title = 'Updated private plan'
      where id = '30000000-0000-0000-0000-000000000002'
      returning id
    )
    select count(*)::integer from changed
  ),
  1,
  'creator can edit their private task'
);
select is(
  public.complete_household_task('30000000-0000-0000-0000-000000000002'::uuid),
  true,
  'creator can complete their private task'
);
select is(
  (select status::text from public.tasks where id = '30000000-0000-0000-0000-000000000002'),
  'done',
  'private task completion persists'
);
select is(
  public.complete_household_task('30000000-0000-0000-0000-000000000002'::uuid),
  false,
  'repeated completion does not create a second completion event'
);

insert into public.tasks (id, household_id, title, visibility, created_by)
values (
  '30000000-0000-0000-0000-000000000003',
  '20000000-0000-0000-0000-000000000001',
  'Private task to delete',
  'private',
  '10000000-0000-0000-0000-000000000001'
);
select is(
  (
    with removed as (
      delete from public.tasks
      where id = '30000000-0000-0000-0000-000000000003'
      returning id
    )
    select count(*)::integer from removed
  ),
  1,
  'creator can delete their private task'
);

select is(
  (
    with changed as (
      update public.tasks
      set visibility = 'shared'
      where id = '30000000-0000-0000-0000-000000000002'
      returning id
    )
    select count(*)::integer from changed
  ),
  1,
  'creator can convert a private task to shared'
);

select set_config(
  'request.jwt.claim.sub',
  '10000000-0000-0000-0000-000000000002',
  true
);
select is(
  (select count(*)::integer from public.tasks where id = '30000000-0000-0000-0000-000000000002'),
  1,
  'partner can read the task after it becomes shared'
);
select is(
  (select count(*)::integer from public.task_comments where task_id = '30000000-0000-0000-0000-000000000002'),
  1,
  'partner can read its comments after it becomes shared'
);

select * from finish();
rollback;
