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
