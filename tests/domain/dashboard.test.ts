import { describe, expect, it } from "vitest";
import {
  getDashboardPriorityTasks,
  getDashboardTaskStats,
  getMonthlyTaskSummary,
} from "../../src/domain/dashboard";
import type { Task } from "../../src/lib/database.types";

function task(overrides: Partial<Task> = {}): Task {
  return {
    id: "task",
    household_id: "household-1",
    title: "A household task",
    description: "",
    category: "Other",
    status: "todo",
    priority: "normal",
    assigned_to: [],
    due_at: null,
    reminder_at: null,
    tags: [],
    recurrence: "none",
    recurrence_interval: 1,
    attachments: [],
    created_by: "partner-1",
    created_at: "2026-01-01T00:00:00.000Z",
    updated_at: "2026-01-01T00:00:00.000Z",
    completed_at: null,
    reminder_sent_at: null,
    ...overrides,
  };
}

describe("dashboard task summary", () => {
  const now = new Date(2026, 0, 12, 12);
  const dueToday = new Date(2026, 0, 12, 9).toISOString();
  const overdue = new Date(2026, 0, 11, 9).toISOString();
  const tomorrow = new Date(2026, 0, 13, 9).toISOString();

  it("separates active due, overdue and upcoming tasks and excludes completed work", () => {
    const result = getDashboardTaskStats(
      [
        task({ id: "today", due_at: dueToday }),
        task({ id: "late", due_at: overdue }),
        task({ id: "next", due_at: tomorrow }),
        task({ id: "done", due_at: overdue, status: "done" }),
      ],
      now,
    );

    expect(result.dueToday.map((item) => item.id)).toEqual(["today"]);
    expect(result.overdue.map((item) => item.id)).toEqual(["late"]);
    expect(result.upcoming.map((item) => item.id)).toEqual(["next"]);
    expect(result.completion).toBe(25);
  });

  it("returns an empty, zero-percent summary for a new household", () => {
    expect(getDashboardTaskStats([], now)).toEqual({
      dueToday: [],
      overdue: [],
      upcoming: [],
      completed: [],
      completion: 0,
    });
  });

  it("puts due and urgent open tasks first and omits completed tasks", () => {
    const result = getDashboardPriorityTasks(
      [
        task({ id: "later", due_at: "2026-01-20T12:00:00.000Z" }),
        task({ id: "urgent", priority: "urgent" }),
        task({ id: "due-soon", due_at: "2026-01-13T12:00:00.000Z" }),
        task({
          id: "done",
          status: "done",
          due_at: "2026-01-01T12:00:00.000Z",
        }),
      ],
      3,
    );

    expect(result.map((item) => item.id)).toEqual([
      "due-soon",
      "later",
      "urgent",
    ]);
  });

  describe("monthly household summary", () => {
    it("counts tasks created and completed in the selected month", () => {
      const result = getMonthlyTaskSummary(
        [
          task({
            id: "completed",
            status: "done",
            created_at: "2026-02-02T12:00:00.000Z",
            completed_at: "2026-02-19T12:00:00.000Z",
          }),
          task({
            id: "still-active",
            status: "todo",
            created_at: "2026-02-10T12:00:00.000Z",
          }),
          task({
            id: "completed-next-month",
            status: "done",
            created_at: "2026-02-01T12:00:00.000Z",
            completed_at: "2026-03-01T00:00:00.000Z",
          }),
          task({
            id: "created-earlier",
            status: "done",
            created_at: "2026-01-31T20:00:00.000Z",
            completed_at: "2026-02-01T00:00:00.000Z",
          }),
        ],
        new Date(2026, 1, 1),
      );

      expect(result.completed.map((item) => item.id)).toEqual([
        "completed",
        "created-earlier",
      ]);
      expect(result.createdCount).toBe(3);
    });
  });
});
