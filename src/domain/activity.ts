import type {
  ActivityEvent,
  HouseholdNotification,
} from "../lib/database.types";

export type HouseholdFeedEntry = {
  id: string;
  kind: string;
  actorId: string | null;
  summary: string;
  detail: string | null;
  createdAt: string;
  notification: HouseholdNotification | null;
};

export function getHouseholdFeed(
  events: ActivityEvent[],
  notifications: HouseholdNotification[],
): HouseholdFeedEntry[] {
  const unmatchedNotifications = new Map(
    notifications.map((notification) => [notification.id, notification]),
  );

  const entries = events.map((event): HouseholdFeedEntry => {
    let matchingNotification: HouseholdNotification | undefined;
    let nearestDistance = Number.POSITIVE_INFINITY;

    for (const notification of unmatchedNotifications.values()) {
      const matchesEvent =
        notification.kind === event.kind &&
        notification.actor_id === event.actor_id &&
        notification.entity_id === event.entity_id;
      if (!matchesEvent) continue;
      const distance = Math.abs(
        Date.parse(notification.created_at) - Date.parse(event.created_at),
      );
      if (distance < nearestDistance) {
        matchingNotification = notification;
        nearestDistance = distance;
      }
    }

    if (nearestDistance > 60_000) matchingNotification = undefined;

    if (matchingNotification) {
      unmatchedNotifications.delete(matchingNotification.id);
    }

    return {
      id: event.id,
      kind: event.kind,
      actorId: event.actor_id,
      summary: event.summary,
      detail: null,
      createdAt: event.created_at,
      notification: matchingNotification ?? null,
    };
  });

  for (const notification of unmatchedNotifications.values()) {
    entries.push({
      id: `notification-${notification.id}`,
      kind: notification.kind,
      actorId: notification.actor_id,
      summary: notification.title,
      detail: notification.body,
      createdAt: notification.created_at,
      notification,
    });
  }

  return entries.sort(
    (a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt),
  );
}
