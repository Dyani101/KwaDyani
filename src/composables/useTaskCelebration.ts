import { onScopeDispose, ref } from "vue";
import {
  chooseCelebrationVariant,
  getCompletionMessage,
  shouldAnimateCelebration,
  type CelebrationVariant,
} from "../domain/task-completion";

export type TaskCelebration = {
  id: number;
  variant: CelebrationVariant;
  message: string;
  animated: boolean;
};

export function useTaskCelebration() {
  const current = ref<TaskCelebration | null>(null);
  let previousVariant: CelebrationVariant | undefined;
  let nextId = 0;
  let dismissalTimer: number | undefined;

  function celebrate(privateTask: boolean, milestone: boolean) {
    if (dismissalTimer !== undefined) window.clearTimeout(dismissalTimer);

    const reducedMotion =
      window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
    const variant = chooseCelebrationVariant(
      Math.random,
      previousVariant,
      milestone,
    );
    previousVariant = variant;
    current.value = {
      id: ++nextId,
      variant,
      message: getCompletionMessage(privateTask, milestone),
      animated: shouldAnimateCelebration(reducedMotion),
    };
    dismissalTimer = window.setTimeout(
      () => {
        current.value = null;
        dismissalTimer = undefined;
      },
      reducedMotion ? 1600 : 2800,
    );
  }

  onScopeDispose(() => {
    if (dismissalTimer !== undefined) window.clearTimeout(dismissalTimer);
  });

  return { current, celebrate };
}
