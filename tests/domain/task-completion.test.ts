import { describe, expect, it, vi } from "vitest";
import {
  chooseCelebrationVariant,
  completeTaskOnce,
  getCompletionMessage,
  shouldAnimateCelebration,
} from "../../src/domain/task-completion";

describe("task completion celebrations", () => {
  it("offers every visual variation and avoids repeating the previous one", () => {
    const variants = Array.from({ length: 7 }, (_, index) =>
      chooseCelebrationVariant(() => index / 7),
    );

    expect(new Set(variants).size).toBe(6);
    expect(chooseCelebrationVariant(() => 0, variants[0])).not.toBe(
      variants[0],
    );
    expect(chooseCelebrationVariant(() => 0, undefined, true)).toBe(
      "golden-moment",
    );
  });

  it("uses a private-task message and suppresses motion when requested", () => {
    expect(getCompletionMessage(true, false, () => 0)).toBe(
      "A little love, well planned.",
    );
    expect(shouldAnimateCelebration(true)).toBe(false);
    expect(shouldAnimateCelebration(false)).toBe(true);
  });

  it("celebrates only once after a confirmed completion", async () => {
    const inFlight = new Set<string>();
    const celebrate = vi.fn();
    let releaseCompletion!: (completed: boolean) => void;
    const complete = vi.fn(
      () =>
        new Promise<boolean>((resolve) => {
          releaseCompletion = resolve;
        }),
    );

    const first = completeTaskOnce("task-1", inFlight, complete, celebrate);
    const duplicate = await completeTaskOnce(
      "task-1",
      inFlight,
      complete,
      celebrate,
    );
    releaseCompletion(true);

    await expect(first).resolves.toBe(true);
    expect(duplicate).toBe(false);
    expect(complete).toHaveBeenCalledTimes(1);
    expect(celebrate).toHaveBeenCalledTimes(1);
  });

  it("does not celebrate a failed or already-completed task", async () => {
    const inFlight = new Set<string>();
    const celebrate = vi.fn();

    await expect(
      completeTaskOnce("task-1", inFlight, async () => false, celebrate),
    ).resolves.toBe(false);
    await expect(
      completeTaskOnce(
        "task-2",
        inFlight,
        async () => {
          throw new Error("Database unavailable");
        },
        celebrate,
      ),
    ).rejects.toThrow("Database unavailable");

    expect(celebrate).not.toHaveBeenCalled();
    expect(inFlight.size).toBe(0);
  });
});
