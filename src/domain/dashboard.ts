import type { Task } from "../lib/database.types";

const startOfToday = (now: Date) => {
  const today = new Date(now);
  today.setHours(0, 0, 0, 0);
  return today;
};

export function getDashboardTaskStats(tasks: Task[], now = new Date()) {
  const today = startOfToday(now);
  const tomorrow = new Date(today);
  tomorrow.setDate(tomorrow.getDate() + 1);
  const active = tasks.filter((task) => task.status !== "done");

  return {
    dueToday: active.filter((task) => {
      if (!task.due_at) return false;
      const due = new Date(task.due_at);
      return due >= today && due < tomorrow;
    }),
    overdue: active.filter(
      (task) => task.due_at && new Date(task.due_at) < today,
    ),
    upcoming: active
      .filter((task) => task.due_at && new Date(task.due_at) >= tomorrow)
      .sort((a, b) => Date.parse(a.due_at!) - Date.parse(b.due_at!))
      .slice(0, 4),
    completed: tasks.filter((task) => task.status === "done"),
    completion: tasks.length
      ? Math.round(
          (tasks.filter((task) => task.status === "done").length /
            tasks.length) *
            100,
        )
      : 0,
  };
}

export function getDashboardPriorityTasks(tasks: Task[], limit = 3) {
  const priorityOrder: Record<Task["priority"], number> = {
    urgent: 0,
    high: 1,
    normal: 2,
    low: 3,
  };

  return tasks
    .filter((task) => task.status !== "done")
    .sort((a, b) => {
      const dueA = a.due_at ? Date.parse(a.due_at) : Number.POSITIVE_INFINITY;
      const dueB = b.due_at ? Date.parse(b.due_at) : Number.POSITIVE_INFINITY;
      return (
        dueA - dueB ||
        priorityOrder[a.priority] - priorityOrder[b.priority] ||
        Date.parse(b.created_at) - Date.parse(a.created_at)
      );
    })
    .slice(0, limit);
}

export function getMonthlyTaskSummary(tasks: Task[], month: Date) {
  const start = new Date(month.getFullYear(), month.getMonth(), 1);
  const end = new Date(month.getFullYear(), month.getMonth() + 1, 1);
  const isInMonth = (value: string | null) => {
    if (!value) return false;
    const date = new Date(value);
    return date >= start && date < end;
  };

  return {
    completed: tasks
      .filter((task) => task.status === "done" && isInMonth(task.completed_at))
      .sort(
        (a, b) => Date.parse(b.completed_at!) - Date.parse(a.completed_at!),
      ),
    createdCount: tasks.filter((task) => isInMonth(task.created_at)).length,
  };
}
