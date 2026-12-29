export type CelebrationVariant =
  | "classic-burst"
  | "star-shower"
  | "love-burst"
  | "double-celebration"
  | "golden-moment"
  | "unexpected-surprise";

const celebrationVariants: CelebrationVariant[] = [
  "classic-burst",
  "classic-burst",
  "star-shower",
  "love-burst",
  "double-celebration",
  "golden-moment",
  "unexpected-surprise",
];

const sharedMessages = [
  "Look at you! Getting things done.",
  "One less thing on the list. Beautiful.",
  "Home harmony +1.",
  "That's another one sorted!",
  "Little things. Big difference.",
  "You're making home happen.",
  "Boom! Done and dusted.",
  "Another win for the household.",
];

const privateMessages = [
  "A little love, well planned.",
  "Your surprise is taking shape.",
  "One thoughtful step, beautifully done.",
  "A little secret plan, one step closer.",
];

export function chooseCelebrationVariant(
  random: () => number = Math.random,
  previous?: CelebrationVariant,
  milestone = false,
): CelebrationVariant {
  if (milestone) return "golden-moment";

  const randomIndex = Math.min(
    celebrationVariants.length - 1,
    Math.max(0, Math.floor(random() * celebrationVariants.length)),
  );
  const selected = celebrationVariants[randomIndex];
  if (selected !== previous) return selected;

  for (let offset = 1; offset < celebrationVariants.length; offset += 1) {
    const next =
      celebrationVariants[(randomIndex + offset) % celebrationVariants.length];
    if (next !== previous) return next;
  }

  return selected;
}

export function getCompletionMessage(
  privateTask: boolean,
  milestone: boolean,
  random: () => number = Math.random,
) {
  if (milestone) {
    return privateTask
      ? "Every little detail is coming together."
      : "All caught up. Take that moment in.";
  }

  const messages = privateTask ? privateMessages : sharedMessages;
  const index = Math.min(
    messages.length - 1,
    Math.max(0, Math.floor(random() * messages.length)),
  );
  return messages[index];
}

export function shouldAnimateCelebration(reducedMotion: boolean) {
  return !reducedMotion;
}

export async function completeTaskOnce(
  taskId: string,
  inFlight: Set<string>,
  complete: () => Promise<boolean>,
  celebrate: () => void,
) {
  if (inFlight.has(taskId)) return false;

  inFlight.add(taskId);
  try {
    const completed = await complete();
    if (completed) celebrate();
    return completed;
  } finally {
    inFlight.delete(taskId);
  }
}
