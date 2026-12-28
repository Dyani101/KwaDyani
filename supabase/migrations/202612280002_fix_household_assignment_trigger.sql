create or replace function public.validate_household_assignments()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'shopping_items' then
    if not exists (
      select 1
      from public.shopping_lists l
      where l.id = new.list_id and l.household_id = new.household_id
    ) then
      raise exception 'Shopping items must belong to a list in this household';
    end if;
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

grant usage on schema public to authenticated;
grant select, insert, update, delete
  on public.profiles,
     public.households,
     public.household_memberships,
     public.categories,
     public.tasks,
     public.task_comments,
     public.shopping_lists,
     public.shopping_items,
     public.notifications,
     public.activity_events
  to authenticated;
