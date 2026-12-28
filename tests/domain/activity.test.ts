import { describe, expect, it } from "vitest";
import { getHouseholdFeed } from "../../src/domain/activity";
import type {
  ActivityEvent,
  HouseholdNotification,
} from "../../src/lib/database.types";

function activityEvent(overrides: Partial<ActivityEvent> = {}): ActivityEvent {
  return {
    id: "event-1",
    household_id: "household-1",
    actor_id: "partner-1",
    kind: "task_completed",
    summary: "completed Clean the kitchen",
    entity_id: "task-1",
    created_at: "2026-12-29T10:00:00.000Z",
    ...overrides,
  };
}

function notification(
  overrides: Partial<HouseholdNotification> = {},
): HouseholdNotification {
  return {
    id: "notification-1",
    household_id: "household-1",
    recipient_id: "partner-2",
    actor_id: "partner-1",
    kind: "task_completed",
    title: "completed Clean the kitchen",
    body: "Clean the kitchen",
    entity_id: "task-1",
    read_at: null,
    created_at: "2026-12-29T10:00:00.000Z",
    ...overrides,
  };
}

describe("household activity feed", () => {
  it("merges matching updates into activity and keeps standalone reminders", () => {
    const feed = getHouseholdFeed(
      [activityEvent()],
      [
        notification(),
        notification({
          id: "reminder-1",
          kind: "task_reminder",
          title: "A gentle reminder",
          body: "Pick up medication",
          entity_id: "task-2",
          created_at: "2026-12-29T11:00:00.000Z",
        }),
      ],
    );

    expect(feed).toHaveLength(2);
    expect(feed[0]).toMatchObject({
      id: "notification-reminder-1",
      summary: "A gentle reminder",
      detail: "Pick up medication",
      notification: { id: "reminder-1", read_at: null },
    });
    expect(feed[1]).toMatchObject({
      id: "event-1",
      summary: "completed Clean the kitchen",
      notification: { id: "notification-1", read_at: null },
    });
  });
});
