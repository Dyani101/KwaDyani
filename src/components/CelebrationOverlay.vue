<script setup lang="ts">
import { computed, type CSSProperties } from "vue";
import { Sparkles } from "@lucide/vue";
import type { TaskCelebration } from "../composables/useTaskCelebration";

const props = defineProps<{
  celebration: TaskCelebration | null;
}>();

const particles = computed(() => {
  const variant = props.celebration?.variant;
  if (!variant || !props.celebration?.animated) return [];

  return Array.from({ length: 28 }, (_, index) => {
    const angle = (index / 28) * Math.PI * 2;
    const drift = 12 + ((index * 17) % 27);
    const vertical = 18 + ((index * 13) % 43);
    const direction = index % 2 === 0 ? -1 : 1;
    const glyphs: Record<typeof variant, string[]> = {
      "classic-burst": ["●", "◆", "■", "✦"],
      "star-shower": ["✦", "✧", "★", "✶"],
      "love-burst": ["♥", "♡", "✦", "✧"],
      "double-celebration": ["✦", "♥", "✧", "★"],
      "golden-moment": ["✦", "✧", "◆", "★"],
      "unexpected-surprise": ["✿", "☼", "✦", "❋"],
    };
    const fromSide = variant === "double-celebration";

    return {
      id: index,
      glyph: glyphs[variant][index % glyphs[variant].length],
      style: {
        "--start-x": fromSide ? `${direction * 22}vw` : "0vw",
        "--start-y":
          variant === "star-shower" ? `${-15 - ((index * 7) % 35)}vh` : "0vh",
        "--end-x": fromSide
          ? `${direction * (2 + (index % 7))}vw`
          : `${Math.cos(angle) * drift}vw`,
        "--end-y": fromSide
          ? `${(index % 2 ? -1 : 1) * vertical}vh`
          : `${Math.sin(angle) * vertical}vh`,
        "--delay": `${(index % 8) * 22}ms`,
        "--duration": `${1050 + (index % 5) * 110}ms`,
        "--rotation": `${direction * (90 + (index % 4) * 45)}deg`,
        "--size": `${12 + (index % 4) * 4}px`,
      } as CSSProperties,
    };
  });
});
</script>

<template>
  <Transition name="celebration">
    <div
      v-if="celebration"
      :key="celebration.id"
      class="celebration-overlay"
      :class="`celebration-${celebration.variant}`"
      role="status"
      aria-live="polite"
    >
      <div
        v-if="celebration.animated"
        class="celebration-particles"
        aria-hidden="true"
      >
        <span
          v-for="particle in particles"
          :key="particle.id"
          class="celebration-particle"
          :style="particle.style"
          >{{ particle.glyph }}</span
        >
      </div>
      <p class="celebration-message">
        <Sparkles :size="16" aria-hidden="true" />
        {{ celebration.message }}
      </p>
    </div>
  </Transition>
</template>
