<script setup lang="ts">
import { computed, onMounted, onUnmounted, reactive, ref, watch } from "vue";
import {
  Activity,
  AlertCircle,
  ArrowRight,
  ArrowUpRight,
  Bell,
  CalendarDays,
  Check,
  CheckCheck,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Circle,
  CircleCheck,
  Clock,
  CloudOff,
  Copy,
  Heart,
  House,
  HousePlus,
  KeyRound,
  LayoutGrid,
  LockKeyhole,
  List,
  LoaderCircle,
  LogOut,
  MessageCircle,
  Plus,
  Repeat2,
  Search,
  Send,
  ShoppingBag,
  ShoppingBasket,
  ShoppingCart,
  Sparkles,
  Trash2,
  Users,
  X,
} from "@lucide/vue";
import { useRegisterSW } from "virtual:pwa-register/vue";
import {
  getDashboardTaskStats,
  getDashboardPriorityTasks,
  getMonthlyTaskSummary,
} from "./domain/dashboard";
import { getHouseholdFeed, type HouseholdFeedEntry } from "./domain/activity";
import { completeTaskOnce } from "./domain/task-completion";
import type {
  Recurrence,
  ShoppingItem,
  Task,
  TaskPriority,
  TaskStatus,
  TaskVisibility,
} from "./lib/database.types";
import { isSupabaseConfigured, supabase } from "./lib/supabase";
import { useHousehold } from "./composables/useHousehold";
import { useTaskCelebration } from "./composables/useTaskCelebration";
import CelebrationOverlay from "./components/CelebrationOverlay.vue";

type Page = "home" | "tasks" | "shopping" | "activity";
type TaskView = "board" | "list";
type AuthMode = "login" | "signup" | "forgot" | "recovery";

const home = useHousehold();
const page = ref<Page>("home");
const taskView = ref<TaskView>("board");
const authMode = ref<AuthMode>(
  new URLSearchParams(window.location.hash.slice(1)).get("type") === "recovery"
    ? "recovery"
    : "login",
);
const email = ref("");
const password = ref("");
const newPassword = ref("");
const confirmPassword = ref("");
const displayName = ref("");
const householdDraft = ref("");
const invitationDraft = ref("");
const inviteCode = ref("");
const showPeoplePanel = ref(false);
const createInviteBusy = ref(false);
const authBusy = ref(false);
const actionBusy = ref(false);
const errorMessage = ref("");
const successMessage = ref("");
const searchQuery = ref("");
const selectedCategory = ref("All categories");
const selectedPriority = ref("All priorities");
const selectedVisibility = ref<"all" | TaskVisibility>("all");
const shoppingKind = ref<"monthly_groceries" | "general">("monthly_groceries");
const selectedMonthlyListId = ref("");
const selectedGeneralListId = ref("");
const itemName = ref("");
const itemQuantity = ref("1");
const itemPrice = ref("");
const showTaskEditor = ref(false);
const editingTask = ref<Task | null>(null);
const taskCelebration = useTaskCelebration();
const completionInFlight = new Set<string>();
const completionPulseId = ref("");
let completionPulseTimer: number | undefined;
const taskCommentsText = ref("");
const taskDraft = reactive({
  title: "",
  description: "",
  category: "Other",
  status: "todo" as TaskStatus,
  priority: "normal" as TaskPriority,
  assigned_to: [] as string[],
  dueDate: "",
  reminderDate: "",
  tagsText: "",
  recurrence: "none" as Recurrence,
  recurrenceInterval: 1,
  visibility: "shared" as TaskVisibility,
});

const { needRefresh, updateServiceWorker } = useRegisterSW();

const navItems = [
  { id: "home" as const, label: "Home", icon: House },
  { id: "tasks" as const, label: "Tasks", icon: CheckCheck },
  { id: "shopping" as const, label: "Shopping", icon: ShoppingBasket },
  { id: "activity" as const, label: "Activity", icon: Activity },
];

const pageTitle = computed(
  () => navItems.find((item) => item.id === page.value)?.label ?? "Home",
);
const firstName = computed(
  () =>
    home.profiles.value
      .find((profile) => profile.id === home.user.value?.id)
      ?.display_name.split(" ")[0] ?? "friend",
);
const todayLabel = new Intl.DateTimeFormat("en-ZA", {
  weekday: "long",
  day: "numeric",
  month: "long",
}).format(new Date());
const selectedMonth = ref(
  new Date(new Date().getFullYear(), new Date().getMonth(), 1),
);
const selectedMonthLabel = computed(() =>
  new Intl.DateTimeFormat("en-ZA", { month: "long", year: "numeric" }).format(
    selectedMonth.value,
  ),
);
const isCurrentMonth = computed(() => {
  const now = new Date();
  return (
    selectedMonth.value.getFullYear() === now.getFullYear() &&
    selectedMonth.value.getMonth() === now.getMonth()
  );
});
const monthlySummary = computed(() =>
  getMonthlyTaskSummary(home.tasks.value, selectedMonth.value),
);
const taskStats = computed(() => getDashboardTaskStats(home.tasks.value));
const activeTasks = computed(() =>
  home.tasks.value.filter((task) => task.status !== "done"),
);
const dashboardTasks = computed(() =>
  getDashboardPriorityTasks(home.tasks.value),
);
const completeCount = computed(
  () => home.tasks.value.filter((task) => task.status === "done").length,
);
const taskCategories = computed(() => [
  "All categories",
  ...new Set(home.tasks.value.map((task) => task.category)),
]);
const filteredTasks = computed(() => {
  const query = searchQuery.value.trim().toLowerCase();
  return home.tasks.value.filter((task) => {
    const matchesQuery =
      !query ||
      task.title.toLowerCase().includes(query) ||
      task.description.toLowerCase().includes(query) ||
      task.tags.some((tag) => tag.toLowerCase().includes(query));
    const matchesCategory =
      selectedCategory.value === "All categories" ||
      task.category === selectedCategory.value;
    const matchesPriority =
      selectedPriority.value === "All priorities" ||
      task.priority === selectedPriority.value;
    const matchesVisibility =
      selectedVisibility.value === "all" ||
      task.visibility === selectedVisibility.value;
    return (
      matchesQuery && matchesCategory && matchesPriority && matchesVisibility
    );
  });
});
const currentShoppingList = computed(() => {
  const lists = home.shoppingLists.value.filter(
    (list) => list.kind === shoppingKind.value,
  );
  const selectedListId =
    shoppingKind.value === "general"
      ? selectedGeneralListId.value
      : selectedMonthlyListId.value;
  if (selectedListId)
    return lists.find((list) => list.id === selectedListId) ?? lists[0] ?? null;
  return lists[0] ?? null;
});
const monthlyShoppingLists = computed(() =>
  home.shoppingLists.value.filter((list) => list.kind === "monthly_groceries"),
);
const generalShoppingLists = computed(() =>
  home.shoppingLists.value.filter((list) => list.kind === "general"),
);
const visibleShoppingItems = computed(() =>
  home.shoppingItems.value.filter(
    (item) => item.list_id === currentShoppingList.value?.id,
  ),
);
const boughtCount = computed(
  () => visibleShoppingItems.value.filter((item) => item.purchased).length,
);
const groceryEstimate = computed(() =>
  visibleShoppingItems.value.reduce(
    (total, item) => total + (item.estimated_price ?? 0),
    0,
  ),
);
const householdFeed = computed(() =>
  getHouseholdFeed(home.activity.value, home.notifications.value),
);
const activityFeed = computed(() => householdFeed.value.slice(0, 12));

let authSubscription: { unsubscribe: () => void } | null = null;
let onlineHandler: (() => void) | null = null;
let offlineHandler: (() => void) | null = null;

function showError(error: unknown) {
  if (error instanceof Error) {
    errorMessage.value = error.message;
  } else if (
    typeof error === "object" &&
    error !== null &&
    "message" in error &&
    typeof error.message === "string"
  ) {
    errorMessage.value = error.message;
  } else {
    errorMessage.value = "That didn't work. Please try again.";
  }
  successMessage.value = "";
}

async function runAction(action: () => Promise<void>) {
  errorMessage.value = "";
  successMessage.value = "";
  actionBusy.value = true;
  try {
    await action();
  } catch (error) {
    showError(error);
  } finally {
    actionBusy.value = false;
  }
}

async function submitAuth() {
  if (!supabase) return;
  authBusy.value = true;
  errorMessage.value = "";
  successMessage.value = "";
  try {
    if (authMode.value === "recovery") {
      if (newPassword.value !== confirmPassword.value) {
        throw new Error("The passwords do not match.");
      }
      const result = await supabase.auth.updateUser({
        password: newPassword.value,
      });
      if (result.error) throw result.error;
      authMode.value = "login";
      password.value = "";
      newPassword.value = "";
      confirmPassword.value = "";
      successMessage.value = "Your password has been updated.";
    } else if (authMode.value === "forgot") {
      const result = await supabase.auth.resetPasswordForEmail(
        email.value.trim(),
        { redirectTo: window.location.origin },
      );
      if (result.error) throw result.error;
      successMessage.value =
        "If an account exists for that email, a password reset link is on its way.";
    } else if (authMode.value === "signup") {
      const result = await supabase.auth.signUp({
        email: email.value.trim(),
        password: password.value,
        options: {
          data: { display_name: displayName.value.trim() },
          emailRedirectTo: window.location.origin,
        },
      });
      if (result.error) throw result.error;
      if (!result.data.session) {
        successMessage.value =
          "Check your email for a confirmation link, then come back to sign in.";
      }
    } else {
      const result = await supabase.auth.signInWithPassword({
        email: email.value.trim(),
        password: password.value,
      });
      if (result.error) throw result.error;
    }
  } catch (error) {
    showError(error);
  } finally {
    authBusy.value = false;
  }
}

function changeAuthMode(mode: AuthMode) {
  authMode.value = mode;
  errorMessage.value = "";
  successMessage.value = "";
}

function moveSelectedMonth(amount: number) {
  selectedMonth.value = new Date(
    selectedMonth.value.getFullYear(),
    selectedMonth.value.getMonth() + amount,
    1,
  );
}

async function resendConfirmation() {
  if (!supabase) return;
  if (!email.value.trim()) {
    errorMessage.value = "Enter your email address first.";
    successMessage.value = "";
    return;
  }

  authBusy.value = true;
  errorMessage.value = "";
  successMessage.value = "";
  try {
    const result = await supabase.auth.resend({
      type: "signup",
      email: email.value.trim(),
      options: { emailRedirectTo: window.location.origin },
    });
    if (result.error) throw result.error;
    successMessage.value =
      "We sent a fresh confirmation link. Open it on this device, then sign in.";
  } catch (error) {
    showError(error);
  } finally {
    authBusy.value = false;
  }
}

async function signOut() {
  const client = supabase;
  if (!client) return;
  await runAction(async () => {
    const result = await client.auth.signOut();
    if (result.error) throw result.error;
  });
}

async function signOutFromPeoplePanel() {
  showPeoplePanel.value = false;
  await signOut();
}

function goHome() {
  page.value = "home";
  showPeoplePanel.value = false;
  window.scrollTo({ top: 0, behavior: "smooth" });
}

async function createHousehold() {
  const client = supabase;
  if (!client) return;
  await runAction(async () => {
    const result = await client.rpc("create_household", {
      household_name: householdDraft.value.trim(),
    });
    if (result.error) throw result.error;
    householdDraft.value = "";
    await home.loadHousehold();
  });
}

async function acceptInvitation() {
  await runAction(async () => {
    await home.acceptInvitation(invitationDraft.value);
    invitationDraft.value = "";
  });
}

async function createInvitation() {
  createInviteBusy.value = true;
  errorMessage.value = "";
  try {
    inviteCode.value = await home.createInvitation();
  } catch (error) {
    showError(error);
  } finally {
    createInviteBusy.value = false;
  }
}

async function copyInvite() {
  try {
    await navigator.clipboard.writeText(inviteCode.value);
    successMessage.value = "Invitation code copied.";
  } catch {
    successMessage.value =
      "Copy isn't available here. Select and copy the code above.";
  }
}

function resetTaskDraft(task?: Task) {
  editingTask.value = task ?? null;
  taskDraft.title = task?.title ?? "";
  taskDraft.description = task?.description ?? "";
  taskDraft.category =
    task?.category ?? home.categories.value[0]?.name ?? "Other";
  taskDraft.status = task?.status ?? "todo";
  taskDraft.priority = task?.priority ?? "normal";
  taskDraft.visibility = task?.visibility ?? "shared";
  taskDraft.assigned_to =
    taskDraft.visibility === "private" && home.user.value
      ? [home.user.value.id]
      : [...(task?.assigned_to ?? [])];
  taskDraft.dueDate = task?.due_at
    ? new Date(task.due_at).toISOString().slice(0, 10)
    : "";
  taskDraft.reminderDate = task?.reminder_at
    ? new Date(task.reminder_at).toISOString().slice(0, 16)
    : "";
  taskDraft.tagsText = task?.tags.join(", ") ?? "";
  taskDraft.recurrence = task?.recurrence ?? "none";
  taskDraft.recurrenceInterval = task?.recurrence_interval ?? 1;
  taskCommentsText.value = "";
  showTaskEditor.value = true;
  if (task) void runAction(() => home.loadComments(task.id));
}

watch(
  () => taskDraft.visibility,
  (visibility) => {
    if (visibility === "private") {
      taskDraft.assigned_to = home.user.value ? [home.user.value.id] : [];
    }
  },
);

async function completeTaskWithCelebration(
  task: Task,
  complete: () => Promise<boolean>,
  visibility = task.visibility,
) {
  const isLastOpenTask =
    home.tasks.value.filter((item) => item.status !== "done").length === 1;

  await completeTaskOnce(task.id, completionInFlight, complete, () => {
    if (!home.celebrationsEnabled.value) return;
    taskCelebration.celebrate(visibility === "private", isLastOpenTask);
    completionPulseId.value = task.id;
    if (completionPulseTimer !== undefined)
      window.clearTimeout(completionPulseTimer);
    completionPulseTimer = window.setTimeout(() => {
      completionPulseId.value = "";
      completionPulseTimer = undefined;
    }, 700);
  });
}

async function saveTask() {
  if (!taskDraft.title.trim()) {
    errorMessage.value = "Give your task a name first.";
    return;
  }
  await runAction(async () => {
    const input = {
      title: taskDraft.title.trim(),
      description: taskDraft.description.trim(),
      category: taskDraft.category,
      status: taskDraft.status,
      priority: taskDraft.priority,
      assigned_to:
        taskDraft.visibility === "private" && home.user.value
          ? [home.user.value.id]
          : [...taskDraft.assigned_to],
      due_at: taskDraft.dueDate
        ? new Date(`${taskDraft.dueDate}T12:00:00`).toISOString()
        : null,
      reminder_at: taskDraft.reminderDate
        ? new Date(taskDraft.reminderDate).toISOString()
        : null,
      tags: taskDraft.tagsText
        .split(",")
        .map((tag) => tag.trim())
        .filter(Boolean),
      recurrence: taskDraft.recurrence,
      recurrence_interval: taskDraft.recurrenceInterval,
      visibility: taskDraft.visibility,
    };
    if (editingTask.value) {
      const task = editingTask.value;
      if (input.status === "done" && task.status !== "done") {
        await home.updateTask(task.id, {
          ...input,
          status: task.status,
        });
        await completeTaskWithCelebration(
          { ...task, ...input, status: task.status },
          () => home.completeTask(task),
          input.visibility,
        );
      } else {
        await home.updateTask(task.id, input);
      }
      successMessage.value = "Your task is up to date.";
    } else {
      await home.createTask(input);
      successMessage.value = "Task added to your household.";
    }
    showTaskEditor.value = false;
  });
}

async function changeTaskStatus(task: Task, status: TaskStatus) {
  await runAction(async () => {
    if (status === "done") {
      await completeTaskWithCelebration(task, () => home.completeTask(task));
    } else {
      await home.updateTask(task.id, { status });
    }
  });
}

function deleteTask(task: Task) {
  if (!window.confirm(`Delete “${task.title}”? This can't be undone.`)) return;
  void runAction(() => home.deleteTask(task.id));
}

function changeCelebrationSetting(event: Event) {
  const input = event.currentTarget;
  if (!(input instanceof HTMLInputElement)) return;
  const nextValue = input.checked;
  input.checked = home.celebrationsEnabled.value;
  void runAction(() => home.setCelebrationsEnabled(nextValue));
}

async function postComment() {
  if (!editingTask.value || !taskCommentsText.value.trim()) return;
  await runAction(async () => {
    await home.addComment(editingTask.value!.id, taskCommentsText.value.trim());
    taskCommentsText.value = "";
  });
}

async function addItem() {
  if (!itemName.value.trim() || !currentShoppingList.value) return;
  const price = itemPrice.value.trim() ? Number(itemPrice.value) : null;
  if (price !== null && (!Number.isFinite(price) || price < 0)) {
    errorMessage.value = "Enter a valid price, or leave it blank.";
    return;
  }
  await runAction(async () => {
    await home.addShoppingItem(
      currentShoppingList.value!.id,
      itemName.value.trim(),
      itemQuantity.value.trim() || "1",
      price,
      [],
    );
    itemName.value = "";
    itemQuantity.value = "1";
    itemPrice.value = "";
  });
}

async function createGeneralList() {
  const name = window.prompt("Give your shopping list a name");
  if (!name?.trim()) return;
  await runAction(async () => {
    selectedGeneralListId.value = await home.createShoppingList(
      name.trim(),
      "general",
    );
    shoppingKind.value = "general";
  });
}

function setShoppingKind(kind: "monthly_groceries" | "general") {
  shoppingKind.value = kind;
  if (kind === "general" && !selectedGeneralListId.value) {
    selectedGeneralListId.value = generalShoppingLists.value[0]?.id ?? "";
  }
  if (kind === "monthly_groceries" && !selectedMonthlyListId.value) {
    selectedMonthlyListId.value = monthlyShoppingLists.value[0]?.id ?? "";
  }
}

function createCategory() {
  const name = window.prompt("Name your new household category");
  if (!name?.trim()) return;
  void runAction(async () => {
    await home.createCategory(name.trim());
    taskDraft.category = name.trim();
  });
}

function onCategoryChange(event: Event) {
  const value = (event.target as HTMLSelectElement).value;
  if (value === "__add_category") createCategory();
  else taskDraft.category = value;
}

function selectedAssignee(item: ShoppingItem) {
  if (item.assigned_to.length > 1) return "both";
  return item.assigned_to[0] ?? "";
}

function updateItemAssignee(item: ShoppingItem, value: string) {
  const assignees =
    value === "both"
      ? [home.user.value?.id, home.partner.value?.id].filter(
          (id): id is string => Boolean(id),
        )
      : value
        ? [value]
        : [];
  void runAction(() =>
    home.updateShoppingItem(item.id, { assigned_to: assignees }),
  );
}

async function toggleItem(item: ShoppingItem) {
  await runAction(() =>
    home.updateShoppingItem(item.id, { purchased: !item.purchased }),
  );
}

function actorName(actorId: string) {
  return (
    home.profiles.value.find((profile) => profile.id === actorId)
      ?.display_name ?? "Someone at home"
  );
}

function formatRelative(value: string) {
  const time = Date.parse(value);
  const difference = Date.now() - time;
  if (difference < 60_000) return "Just now";
  if (difference < 3_600_000) return `${Math.floor(difference / 60_000)}m ago`;
  if (difference < 86_400_000)
    return `${Math.floor(difference / 3_600_000)}h ago`;
  return new Intl.DateTimeFormat("en-ZA", {
    day: "numeric",
    month: "short",
  }).format(new Date(value));
}

function formatDue(value: string | null) {
  if (!value) return "Whenever";
  return new Intl.DateTimeFormat("en-ZA", {
    day: "numeric",
    month: "short",
  }).format(new Date(value));
}

function dashboardDueLabel(task: Task) {
  if (!task.due_at) return "No due date";
  const due = new Date(task.due_at);
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const tomorrow = new Date(today);
  tomorrow.setDate(tomorrow.getDate() + 1);
  if (due < today) return "Overdue";
  if (due < tomorrow) return "Due today";
  return formatDue(task.due_at);
}

function markFeedEntryRead(entry: HouseholdFeedEntry) {
  const notification = entry.notification;
  if (!notification || notification.read_at || !home.connected.value) return;
  void runAction(() => home.markNotificationRead(notification.id));
}

function priorityLabel(priority: TaskPriority) {
  return priority[0].toUpperCase() + priority.slice(1);
}

function categoryTone(category: string) {
  const tones: Record<string, string> = {
    Cleaning: "lilac",
    Groceries: "sage",
    Shopping: "blush",
    Errands: "blue",
    "Household maintenance": "butter",
    "Important purchases": "peach",
    Personal: "rose",
    Other: "stone",
  };
  return tones[category] ?? "lilac";
}

onMounted(async () => {
  if (supabase) {
    const sessionResult = await supabase.auth.getSession();
    if (sessionResult.error) showError(sessionResult.error);
    home.setUser(sessionResult.data.session?.user ?? null);
    const { data } = supabase.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY") authMode.value = "recovery";
      home.setUser(session?.user ?? null);
    });
    authSubscription = data.subscription;
  }
  onlineHandler = () => home.setOnline(true);
  offlineHandler = () => home.setOnline(false);
  window.addEventListener("online", onlineHandler);
  window.addEventListener("offline", offlineHandler);
});

onUnmounted(() => {
  authSubscription?.unsubscribe();
  if (onlineHandler) window.removeEventListener("online", onlineHandler);
  if (offlineHandler) window.removeEventListener("offline", offlineHandler);
  if (completionPulseTimer !== undefined)
    window.clearTimeout(completionPulseTimer);
});
</script>

<template>
  <main v-if="!isSupabaseConfigured" class="setup-screen">
    <div class="setup-card">
      <a class="brand" href="/" aria-label="KwaDyani home">
        <span class="brand-mark"><House :size="20" /></span>
        <span>KwaDyani<small>Our Home, In Sync.</small></span>
      </a>
      <div class="setup-art" aria-hidden="true">
        <div class="sun"></div>
        <div class="home-illustration">⌂</div>
        <span class="art-heart">♥</span>
        <span class="art-sparkle">✦</span>
      </div>
      <p class="eyebrow">Your household, in sync</p>
      <h1>Make room for<br /><em>the good stuff.</em></h1>
      <p class="setup-copy">
        Your shared home deserves a home of its own. Connect Supabase to bring
        your tasks, lists and household updates together.
      </p>
      <div class="setup-callout">
        <AlertCircle :size="18" />
        <div>
          <strong>Supabase setup required</strong>
          <span
            >Add your Supabase project URL and anon key to
            <code>.env.local</code>, then apply the migration.</span
          >
        </div>
      </div>
      <p class="setup-foot">
        No demo data lives in your browser. Your household stays yours.
      </p>
    </div>
  </main>

  <main
    v-else-if="!home.user.value || authMode === 'recovery'"
    class="auth-screen"
  >
    <div class="auth-aside">
      <a class="brand brand-light" href="/">
        <span class="brand-mark"><House :size="20" /></span>
        <span>KwaDyani<small>Our Home, In Sync.</small></span>
      </a>
      <div class="auth-mantra">
        <div class="auth-orbit"><Heart :size="31" fill="currentColor" /></div>
        <p class="eyebrow">Made for your two</p>
        <h1>Life feels lighter<br />when it’s <em>shared.</em></h1>
        <p>Shared plans. One home, all in sync.</p>
      </div>
      <div class="auth-aside-footer">
        <span>Two people, one home</span
        ><Heart :size="14" fill="currentColor" />
      </div>
    </div>
    <section class="auth-panel">
      <div class="auth-form-wrap">
        <div class="mobile-brand brand">
          <span class="brand-mark"><House :size="20" /></span>
          <span>KwaDyani<small>Our Home, In Sync.</small></span>
        </div>
        <p class="eyebrow">
          {{
            authMode === "login"
              ? "Welcome back"
              : authMode === "signup"
                ? "A home for your home"
                : authMode === "forgot"
                  ? "Account recovery"
                  : "Choose a new password"
          }}
        </p>
        <h2>
          {{
            authMode === "login"
              ? "Come on in."
              : authMode === "signup"
                ? "Let’s get you settled."
                : authMode === "forgot"
                  ? "Reset your password."
                  : "Set a new password."
          }}
        </h2>
        <p class="auth-subtitle">
          {{
            authMode === "login"
              ? "Your home is right where you left it."
              : authMode === "signup"
                ? "Create your account, then invite your partner."
                : authMode === "forgot"
                  ? "Enter your email and we’ll send a secure reset link."
                  : "Choose a new password for your KwaDyani account."
          }}
        </p>
        <div v-if="errorMessage" class="inline-alert error-alert">
          <AlertCircle :size="16" />{{ errorMessage }}
        </div>
        <div v-if="successMessage" class="inline-alert success-alert">
          <Check :size="16" />{{ successMessage }}
        </div>
        <form class="auth-form" @submit.prevent="submitAuth">
          <label v-if="authMode === 'signup'" class="field">
            <span>Your name</span>
            <input
              v-model="displayName"
              autocomplete="name"
              placeholder="What should we call you?"
              required
            />
          </label>
          <label v-if="authMode !== 'recovery'" class="field">
            <span>Email address</span>
            <input
              v-model="email"
              autocomplete="email"
              type="email"
              placeholder="you@example.com"
              required
            />
          </label>
          <label
            v-if="authMode === 'login' || authMode === 'signup'"
            class="field"
          >
            <span>Password</span>
            <input
              v-model="password"
              :autocomplete="
                authMode === 'signup' ? 'new-password' : 'current-password'
              "
              type="password"
              minlength="8"
              placeholder="At least 8 characters"
              required
            />
          </label>
          <label v-if="authMode === 'recovery'" class="field">
            <span>New password</span>
            <input
              v-model="newPassword"
              autocomplete="new-password"
              type="password"
              minlength="8"
              placeholder="At least 8 characters"
              required
            />
          </label>
          <label v-if="authMode === 'recovery'" class="field">
            <span>Confirm new password</span>
            <input
              v-model="confirmPassword"
              autocomplete="new-password"
              type="password"
              minlength="8"
              placeholder="Enter the new password again"
              required
            />
          </label>
          <button
            v-if="authMode === 'login'"
            class="auth-forgot"
            type="button"
            @click="changeAuthMode('forgot')"
          >
            Forgot password?
          </button>
          <button
            class="button button-primary button-wide"
            type="submit"
            :disabled="authBusy || !home.connected.value"
          >
            <LoaderCircle v-if="authBusy" class="spin" :size="17" />
            {{
              authMode === "login"
                ? "Sign in to your home"
                : authMode === "signup"
                  ? "Create my account"
                  : authMode === "forgot"
                    ? "Send reset link"
                    : "Update password"
            }}
            <ArrowRight v-if="!authBusy" :size="17" />
          </button>
          <button
            v-if="authMode === 'signup'"
            class="auth-resend"
            type="button"
            :disabled="authBusy || !home.connected.value"
            @click="resendConfirmation"
          >
            Resend confirmation email
          </button>
        </form>
        <p class="auth-switch">
          {{
            authMode === "login"
              ? "New to KwaDyani?"
              : authMode === "signup"
                ? "Already have an account?"
                : "Remembered your password?"
          }}
          <button
            type="button"
            @click="changeAuthMode(authMode === 'login' ? 'signup' : 'login')"
          >
            {{
              authMode === "login"
                ? "Create an account"
                : authMode === "signup"
                  ? "Sign in"
                  : "Back to sign in"
            }}
          </button>
        </p>
        <p class="privacy-note">
          <Heart :size="13" /> Just you, your person, and your home.
        </p>
      </div>
    </section>
  </main>

  <main
    v-else-if="
      !home.householdId.value && (home.loading.value || home.error.value)
    "
    class="household-check-screen"
    aria-live="polite"
  >
    <div class="household-check-card">
      <LoaderCircle
        v-if="home.loading.value"
        class="spin household-check-icon"
        :size="26"
      />
      <AlertCircle v-else class="household-check-icon" :size="26" />
      <h1>
        {{
          home.loading.value
            ? "Checking your home…"
            : "We couldn’t load your home."
        }}
      </h1>
      <p v-if="home.loading.value">Connecting to your shared household.</p>
      <p v-else>{{ home.error.value }}</p>
      <button
        v-if="!home.loading.value"
        class="button button-soft"
        type="button"
        @click="home.loadHousehold()"
      >
        Try again
      </button>
    </div>
  </main>

  <main v-else-if="!home.householdId.value" class="onboarding-screen">
    <div class="onboarding-top">
      <a class="brand" href="/"
        ><span class="brand-mark"><House :size="20" /></span
        ><span>KwaDyani<small>Our Home, In Sync.</small></span></a
      >
      <button class="text-button" type="button" @click="signOut">
        <LogOut :size="16" /> Sign out
      </button>
    </div>
    <div class="onboarding-content">
      <span class="onboarding-icon"><HousePlus :size="28" /></span>
      <p class="eyebrow">Your home starts here</p>
      <h1>Let’s make it<br /><em>yours together.</em></h1>
      <p class="onboarding-copy">
        Create a household and invite your partner, or join theirs with an
        invitation code.
      </p>
      <div v-if="errorMessage" class="inline-alert error-alert">
        <AlertCircle :size="16" />{{ errorMessage }}
      </div>
      <div class="onboarding-cards">
        <form class="onboarding-card" @submit.prevent="createHousehold">
          <div class="onboarding-card-icon icon-lilac">
            <HousePlus :size="20" />
          </div>
          <div>
            <h2>Create your home</h2>
            <p>Start fresh and invite your partner in.</p>
          </div>
          <label class="field"
            ><span>Give your home a name</span
            ><input
              v-model="householdDraft"
              placeholder="The Dyani home"
              maxlength="80"
              required
          /></label>
          <button
            class="button button-primary button-wide"
            :disabled="actionBusy || !home.connected.value"
          >
            Create household <ArrowRight :size="16" />
          </button>
        </form>
        <div class="onboarding-divider"><span>or</span></div>
        <form class="onboarding-card" @submit.prevent="acceptInvitation">
          <div class="onboarding-card-icon icon-sage">
            <KeyRound :size="20" />
          </div>
          <div>
            <h2>Join your partner</h2>
            <p>Have an invitation code? You’re almost home.</p>
          </div>
          <label class="field"
            ><span>Invitation code</span
            ><input
              v-model="invitationDraft"
              placeholder="Paste your code here"
              required
          /></label>
          <button
            class="button button-soft button-wide"
            :disabled="actionBusy || !home.connected.value"
          >
            Join household <ArrowRight :size="16" />
          </button>
        </form>
      </div>
      <p class="privacy-note">
        <Users :size="14" /> Each home is just for two. Always.
      </p>
    </div>
  </main>

  <div v-else class="app-layout">
    <aside class="sidebar">
      <a
        class="brand sidebar-brand"
        href="/"
        aria-label="KwaDyani home"
        @click.prevent="goHome"
      >
        <span class="brand-mark"><House :size="20" /></span>
        <span>KwaDyani<small>Our Home, In Sync.</small></span>
      </a>
      <div class="household-switcher">
        <span class="household-avatar"><House :size="16" /></span>
        <span class="household-name">{{ home.householdName.value }}</span>
        <ChevronDown :size="15" />
      </div>
      <p class="nav-caption">YOUR HOME</p>
      <nav class="main-nav" aria-label="Main navigation">
        <button
          v-for="item in navItems"
          :key="item.id"
          type="button"
          :class="['nav-link', { active: page === item.id }]"
          @click="page = item.id"
        >
          <span class="nav-icon"
            ><component :is="item.icon" :size="18" :stroke-width="1.8"
          /></span>
          <span>{{ item.label }}</span>
          <span
            v-if="item.id === 'activity' && home.unreadCount.value"
            class="nav-count"
            >{{ home.unreadCount.value }}</span
          >
          <span
            v-else-if="item.id === 'tasks' && activeTasks.length"
            class="nav-count muted-count"
            >{{ activeTasks.length }}</span
          >
          <span
            v-if="item.id === 'activity' && home.unreadCount.value"
            class="unread-dot"
            aria-label="Unread notifications"
          ></span>
        </button>
      </nav>
      <div class="sidebar-spacer"></div>
      <div class="partner-card">
        <p class="nav-caption">YOUR PEOPLE</p>
        <div class="partner-row">
          <span class="avatar avatar-you">{{
            firstName.slice(0, 1).toUpperCase()
          }}</span>
          <span
            ><strong>{{ firstName }} <small>You</small></strong
            ><small>At home</small></span
          >
          <span class="online-indicator"></span>
        </div>
        <div v-if="home.partner.value" class="partner-row">
          <span class="avatar avatar-partner">{{
            home.partner.value.display_name.slice(0, 1).toUpperCase()
          }}</span>
          <span
            ><strong>{{ home.partner.value.display_name }}</strong
            ><small>Your partner</small></span
          >
          <span class="online-indicator"></span>
        </div>
        <button
          v-else
          class="invite-partner"
          type="button"
          @click="createInvitation"
        >
          <span class="invite-plus"><Plus :size="14" /></span>
          {{ createInviteBusy ? "Making a code..." : "Invite your person" }}
        </button>
        <div v-if="inviteCode" class="invite-code-box">
          <small>Share this private code · valid 7 days</small>
          <div>
            <code>{{ inviteCode }}</code><button
              type="button"
              aria-label="Copy invitation"
              @click="copyInvite"
            >
              <Copy :size="14" />
            </button>
          </div>
        </div>
      </div>
      <button class="profile-button" type="button" @click="signOut">
        <span class="avatar avatar-you">{{
          firstName.slice(0, 1).toUpperCase()
        }}</span>
        <span class="profile-copy"
          ><strong>{{
            home.profiles.value.find(
              (profile) => profile.id === home.user.value?.id,
            )?.display_name ?? firstName
          }}</strong
          ><small>Sign out</small></span
        >
        <LogOut :size="16" />
      </button>
    </aside>

    <section class="main-panel">
      <header class="topbar">
        <button
          class="mobile-header-brand"
          type="button"
          aria-label="Go to home dashboard"
          @click="goHome"
        >
          <span class="brand-mark"><House :size="18" /></span
          ><span class="mobile-brand-copy"
            ><strong>KwaDyani</strong
            ><small>{{ home.householdName.value }}</small></span
          >
        </button>
        <div class="breadcrumb">
          <span>{{ home.householdName.value }}</span><span
            class="breadcrumb-slash"
            >/</span
          ><strong>{{ pageTitle }}</strong>
        </div>
        <div class="topbar-actions">
          <div :class="['sync-state', { offline: !home.connected.value }]">
            <CloudOff v-if="!home.connected.value" :size="14" />
            <span class="sync-dot" v-else></span>
            {{ home.connected.value ? "All synced" : "Offline · read only" }}
          </div>
          <button
            class="icon-button notification-button"
            type="button"
            aria-label="Activity"
            @click="page = 'activity'"
          >
            <Bell :size="19" />
            <span v-if="home.unreadCount.value" class="red-dot"></span>
          </button>
          <button
            class="avatar avatar-you topbar-avatar"
            type="button"
            aria-label="Open Your People"
            :aria-expanded="showPeoplePanel"
            aria-controls="people-panel"
            @click="showPeoplePanel = !showPeoplePanel"
          >
            {{ firstName.slice(0, 1).toUpperCase() }}
          </button>
        </div>
      </header>

      <div
        v-if="errorMessage || home.error.value || successMessage"
        class="toast-region"
        role="status"
      >
        <div
          v-if="errorMessage || home.error.value"
          class="inline-alert error-alert"
        >
          <AlertCircle :size="16" />{{ errorMessage || home.error.value
          }}<button
            type="button"
            aria-label="Dismiss"
            @click="
              errorMessage = '';
              home.error.value = '';
            "
          >
            <X :size="15" />
          </button>
        </div>
        <div v-else-if="successMessage" class="inline-alert success-alert">
          <Check :size="16" />{{ successMessage
          }}<button
            type="button"
            aria-label="Dismiss"
            @click="successMessage = ''"
          >
            <X :size="15" />
          </button>
        </div>
      </div>
      <div v-if="!home.connected.value" class="offline-notice">
        <CloudOff :size="15" /> You’re offline. Your last view stays on screen;
        reconnect to make changes safely.
      </div>
      <div
        v-if="home.loading.value && !home.tasks.value.length"
        class="loading-state"
      >
        <LoaderCircle class="spin" :size="25" /><span
          >Bringing your home together…</span
        >
      </div>

      <div v-else class="content-area">
        <template v-if="page === 'home'">
          <div class="welcome-heading">
            <div>
              <p class="eyebrow">{{ todayLabel }}</p>
              <h1>
                Welcome home, {{ firstName }} <span class="heart-emoji">♥</span>
              </h1>
              <p>Your household at a glance.</p>
            </div>
            <button
              class="button button-primary quick-add"
              type="button"
              :disabled="!home.connected.value"
              @click="resetTaskDraft()"
            >
              <Plus :size="17" /> Add a task
            </button>
          </div>
          <section class="welcome-banner">
            <div class="banner-copy">
              <span class="banner-kicker"
                ><Sparkles :size="14" /> YOUR HOME, IN SYNC</span
              >
              <h2>
                Good things happen<br />when you do them <em>together.</em>
              </h2>
              <p>
                {{
                  home.partner.value
                    ? `You and ${home.partner.value.display_name.split(" ")[0]} are making a lovely home.`
                    : "Invite your person and start making a lovely home."
                }}
              </p>
            </div>
            <div class="banner-illustration" aria-hidden="true">
              <div class="banner-sun"></div>
              <div class="banner-window"></div>
              <div class="banner-house">⌂</div>
              <span class="banner-heart">♥</span
              ><span class="banner-star">✦</span>
            </div>
          </section>

          <div
            :class="[
              'dashboard-priorities',
              { 'updates-first': home.unreadCount.value > 0 },
            ]"
          >
            <section class="section-card dashboard-tasks-card">
              <div class="section-heading">
                <div>
                  <span class="section-icon"><CheckCheck :size="17" /></span>
                  <div>
                    <h2>Your tasks</h2>
                    <p>
                      {{
                        activeTasks.length
                          ? `${activeTasks.length} still to do`
                          : "Your household at a glance"
                      }}
                    </p>
                  </div>
                </div>
                <button class="text-link" type="button" @click="page = 'tasks'">
                  View all <ArrowRight :size="14" />
                </button>
              </div>
              <div v-if="dashboardTasks.length" class="dashboard-task-list">
                <article
                  v-for="task in dashboardTasks"
                  :key="task.id"
                  class="dashboard-task-row"
                >
                  <button
                    class="task-check"
                    :class="{ 'task-check-pop': completionPulseId === task.id }"
                    type="button"
                    :disabled="
                      !home.connected.value || completionInFlight.has(task.id)
                    "
                    :aria-label="`Complete ${task.title}`"
                    @click="changeTaskStatus(task, 'done')"
                  >
                    <Circle :size="19" />
                  </button>
                  <button
                    class="dashboard-task-copy"
                    type="button"
                    @click="resetTaskDraft(task)"
                  >
                    <strong
                      >{{ task.title }}
                      <LockKeyhole
                        v-if="task.visibility === 'private'"
                        class="task-inline-lock"
                        :size="12"
                        aria-label="Private task"
                    /></strong>
                    <small
                      >{{ task.category }} ·
                      {{
                        task.status === "in_progress" ? "In progress" : "To do"
                      }}</small
                    >
                  </button>
                  <span
                    :class="[
                      'due-pill',
                      { overdue: dashboardDueLabel(task) === 'Overdue' },
                    ]"
                    >{{ dashboardDueLabel(task) }}</span
                  >
                </article>
              </div>
              <div v-else class="dashboard-tasks-empty">
                <span class="task-empty-check"><Check :size="16" /></span>
                <div>
                  <strong>You’re all caught up.</strong>
                  <span>No open tasks right now.</span>
                </div>
                <button
                  class="text-link"
                  type="button"
                  :disabled="!home.connected.value"
                  @click="resetTaskDraft()"
                >
                  Add a task <Plus :size="14" />
                </button>
              </div>
            </section>

            <section class="stats-grid" aria-label="Household summary">
              <button
                class="stat-card progress-card"
                type="button"
                aria-label="View household tasks"
                @click="page = 'tasks'"
              >
                <span class="stat-topline">
                  <span class="stat-icon stat-icon-lilac"
                    ><CheckCheck :size="18" /></span
                  ><span class="stat-label">Home tasks</span
                  ><ArrowUpRight :size="16" class="stat-arrow" />
                </span>
                <span class="stat-number">
                  {{ taskStats.completion }}<small>%</small>
                </span>
                <span class="progress-track">
                  <span :style="{ width: `${taskStats.completion}%` }"></span>
                </span>
                <span class="stat-description">
                  {{ completeCount }} of {{ home.tasks.value.length }} tasks
                  complete
                </span>
              </button>
              <button
                class="stat-card"
                type="button"
                aria-label="View household tasks"
                @click="page = 'tasks'"
              >
                <span class="stat-topline">
                  <span class="stat-icon stat-icon-peach"
                    ><Clock :size="18" /></span
                  ><span class="stat-label">Due today</span>
                </span>
                <span class="stat-number">{{ taskStats.dueToday.length }}</span>
                <span class="stat-description">
                  {{
                    taskStats.overdue.length
                      ? `${taskStats.overdue.length} overdue · view tasks`
                      : activeTasks.length
                        ? `${activeTasks.length} open tasks · view`
                        : "No open tasks · view"
                  }}
                </span>
              </button>
              <button
                class="stat-card"
                type="button"
                aria-label="View shopping list"
                @click="page = 'shopping'"
              >
                <span class="stat-topline">
                  <span class="stat-icon stat-icon-sage"
                    ><ShoppingCart :size="18" /></span
                  ><span class="stat-label">On the list</span>
                </span>
                <span class="stat-number">
                  {{
                    visibleShoppingItems.filter((item) => !item.purchased)
                      .length
                  }}
                </span>
                <span class="stat-description">
                  {{
                    visibleShoppingItems.some((item) => !item.purchased)
                      ? `${currentShoppingList?.name ?? "Monthly groceries"} · ${boughtCount} picked up`
                      : "No items · view shopping"
                  }}
                </span>
              </button>
            </section>
          </div>

          <section class="section-card month-review">
            <div class="month-review-header">
              <div class="month-review-title">
                <span class="section-icon section-icon-sage"
                  ><CalendarDays :size="19"
                /></span>
                <div>
                  <p class="eyebrow">Household record</p>
                  <h2>Household work</h2>
                </div>
              </div>
              <div class="month-controls" aria-label="Choose a month">
                <button
                  type="button"
                  aria-label="Previous month"
                  @click="moveSelectedMonth(-1)"
                >
                  <ChevronLeft :size="18" />
                </button>
                <span aria-live="polite">{{ selectedMonthLabel }}</span>
                <button
                  type="button"
                  aria-label="Next month"
                  :disabled="isCurrentMonth"
                  @click="moveSelectedMonth(1)"
                >
                  <ChevronRight :size="18" />
                </button>
              </div>
            </div>
            <div class="month-review-summary">
              <div class="month-metric month-completed">
                <strong>{{ monthlySummary.completed.length }}</strong>
                <span>tasks completed</span>
              </div>
              <div class="month-metric">
                <strong>{{ monthlySummary.createdCount }}</strong>
                <span>tasks added</span>
              </div>
              <div class="month-completed-list">
                <p class="month-list-title">
                  Completed in {{ selectedMonthLabel }}
                </p>
                <div
                  v-if="!monthlySummary.completed.length"
                  class="month-empty"
                >
                  No tasks completed during this month.
                </div>
                <button
                  v-for="task in monthlySummary.completed"
                  :key="task.id"
                  :class="[
                    'month-task-row',
                    { 'month-task-row-private': task.visibility === 'private' },
                  ]"
                  type="button"
                  @click="resetTaskDraft(task)"
                >
                  <span class="month-task-check"><Check :size="15" /></span>
                  <span class="month-task-copy">
                    <strong>{{ task.title }}</strong>
                    <small>
                      <LockKeyhole
                        v-if="task.visibility === 'private'"
                        :size="11"
                      />{{ task.category }}
                    </small>
                  </span>
                  <time :datetime="task.completed_at ?? undefined">{{
                    task.completed_at ? formatDue(task.completed_at) : ""
                  }}</time>
                </button>
              </div>
            </div>
          </section>

          <div class="dashboard-columns">
            <section class="section-card today-card">
              <div class="section-heading">
                <div>
                  <span class="section-icon"><CalendarDays :size="17" /></span>
                  <div>
                    <h2>On your plate</h2>
                    <p>Tasks due today or overdue</p>
                  </div>
                </div>
                <button class="text-link" type="button" @click="page = 'tasks'">
                  All tasks <ArrowRight :size="14" />
                </button>
              </div>
              <div
                v-if="!taskStats.dueToday.length && !taskStats.overdue.length"
                class="empty-inline"
              >
                <span class="empty-flower">✿</span
                ><strong>Clear skies today</strong
                ><small>No tasks due. Enjoy the breathing room.</small>
              </div>
              <div v-else class="compact-task-list">
                <article
                  v-for="task in [
                    ...taskStats.overdue,
                    ...taskStats.dueToday,
                  ].slice(0, 5)"
                  :key="task.id"
                  class="compact-task"
                >
                  <button
                    class="task-check"
                    :class="{ 'task-check-pop': completionPulseId === task.id }"
                    type="button"
                    :disabled="
                      !home.connected.value || completionInFlight.has(task.id)
                    "
                    :aria-label="`Complete ${task.title}`"
                    @click="changeTaskStatus(task, 'done')"
                  >
                    <Circle :size="19" />
                  </button>
                  <button
                    class="compact-task-copy"
                    type="button"
                    @click="resetTaskDraft(task)"
                  >
                    <strong
                      >{{ task.title }}
                      <LockKeyhole
                        v-if="task.visibility === 'private'"
                        class="task-inline-lock"
                        :size="12"
                        aria-label="Private task" /></strong
                    ><small
                      >{{ task.category }} ·
                      {{
                        task.assigned_to.length
                          ? task.assigned_to.map(actorName).join(", ")
                          : "Anyone"
                      }}</small
                    >
                  </button>
                  <span
                    :class="[
                      'due-pill',
                      {
                        overdue:
                          task.due_at &&
                          new Date(task.due_at) <
                            new Date(new Date().setHours(0, 0, 0, 0)),
                      },
                    ]"
                    >{{
                      task.due_at &&
                      new Date(task.due_at) <
                        new Date(new Date().setHours(0, 0, 0, 0))
                        ? "Overdue"
                        : "Today"
                    }}</span
                  >
                </article>
              </div>
            </section>
            <section class="section-card activity-card">
              <div class="section-heading">
                <div>
                  <span class="section-icon section-icon-sage"
                    ><Activity :size="17"
                  /></span>
                  <div>
                    <h2>Recent activity</h2>
                    <p>Tasks, shopping and updates</p>
                  </div>
                </div>
                <button
                  class="icon-link"
                  type="button"
                  aria-label="View activity"
                  @click="page = 'activity'"
                >
                  <ArrowUpRight :size="17" />
                </button>
              </div>
              <div
                v-if="!activityFeed.length"
                class="empty-inline compact-empty"
              >
                <span class="empty-flower">✦</span
                ><strong>Your story starts here</strong
                ><small>New household activity will show up here.</small>
              </div>
              <div v-else class="activity-list">
                <article
                  v-for="entry in activityFeed.slice(0, 4)"
                  :key="entry.id"
                  class="activity-row"
                >
                  <span
                    :class="[
                      'activity-avatar',
                      entry.actorId === home.user.value?.id
                        ? 'avatar-you'
                        : 'avatar-partner',
                    ]"
                    >{{
                      (entry.actorId ? actorName(entry.actorId) : "KwaDyani")
                        .slice(0, 1)
                        .toUpperCase()
                    }}</span
                  >
                  <p>
                    <strong>{{
                      entry.actorId
                        ? actorName(entry.actorId).split(" ")[0]
                        : "KwaDyani"
                    }}</strong>
                    {{ entry.summary
                    }}<small>{{ formatRelative(entry.createdAt) }}</small>
                  </p>
                </article>
              </div>
            </section>
          </div>

          <section class="section-card upcoming-card">
            <div class="section-heading">
              <div>
                <span class="section-icon section-icon-butter"
                  ><Sparkles :size="17"
                /></span>
                <div>
                  <h2>Coming up</h2>
                  <p>A gentle look at what’s next</p>
                </div>
              </div>
              <button class="text-link" type="button" @click="page = 'tasks'">
                See all <ArrowRight :size="14" />
              </button>
            </div>
            <div v-if="!taskStats.upcoming.length" class="upcoming-empty">
              No future dates yet. Add a due date when a task needs one.
            </div>
            <div v-else class="upcoming-grid">
              <article
                v-for="task in taskStats.upcoming"
                :key="task.id"
                class="upcoming-item"
                @click="resetTaskDraft(task)"
              >
                <span class="upcoming-date">{{
                  formatDue(task.due_at)
                }}</span><strong>{{ task.title }}</strong
                ><small>{{ task.category }}</small>
              </article>
            </div>
          </section>
        </template>

        <template v-else-if="page === 'tasks'">
          <div class="page-heading">
            <div>
              <p class="eyebrow">Your household tasks</p>
              <h1>Household tasks</h1>
              <p>Shared responsibilities and room for private plans.</p>
            </div>
            <button
              class="button button-primary"
              type="button"
              :disabled="!home.connected.value"
              @click="resetTaskDraft()"
            >
              <Plus :size="17" /> New task
            </button>
          </div>
          <section class="task-toolbar">
            <label class="search-field"
              ><Search :size="17" /><input
                v-model="searchQuery"
                placeholder="Find a task…"
                aria-label="Search tasks"
            /></label>
            <div class="filter-selects">
              <select
                v-model="selectedCategory"
                aria-label="Filter by category"
              >
                <option v-for="category in taskCategories" :key="category">
                  {{ category }}
                </option>
              </select>
              <select
                v-model="selectedPriority"
                aria-label="Filter by priority"
              >
                <option>All priorities</option>
                <option>low</option>
                <option>normal</option>
                <option>high</option>
                <option>urgent</option>
              </select>
              <select
                v-model="selectedVisibility"
                aria-label="Filter by task visibility"
              >
                <option value="all">All tasks</option>
                <option value="shared">Shared</option>
                <option value="private">Private</option>
              </select>
            </div>
            <div class="view-toggle" role="group" aria-label="Task view">
              <button
                :class="{ selected: taskView === 'board' }"
                type="button"
                aria-label="Board view"
                @click="taskView = 'board'"
              >
                <LayoutGrid :size="17" />
              </button>
              <button
                :class="{ selected: taskView === 'list' }"
                type="button"
                aria-label="List view"
                @click="taskView = 'list'"
              >
                <List :size="17" />
              </button>
            </div>
          </section>
          <div v-if="!filteredTasks.length" class="empty-card">
            <span class="empty-big-icon"><CheckCheck :size="25" /></span>
            <h2>
              {{
                home.tasks.value.length
                  ? "Nothing matches that search"
                  : "No household tasks yet"
              }}
            </h2>
            <p>
              {{
                home.tasks.value.length
                  ? "Try a different name or filter."
                  : "Add a household task and you’ll be on your way."
              }}
            </p>
            <button
              v-if="!home.tasks.value.length"
              class="button button-primary"
              type="button"
              @click="resetTaskDraft()"
            >
              <Plus :size="16" /> Add your first task
            </button>
          </div>
          <div v-else-if="taskView === 'board'" class="kanban-board">
            <section
              v-for="column in [
                { id: 'todo' as const, title: 'To do', icon: Circle },
                {
                  id: 'in_progress' as const,
                  title: 'In progress',
                  icon: Clock,
                },
                { id: 'done' as const, title: 'Done', icon: CircleCheck },
              ]"
              :key="column.id"
              class="kanban-column"
            >
              <header class="column-heading">
                <div>
                  <component :is="column.icon" :size="16" />
                  <h2>{{ column.title }}</h2>
                </div>
                <span>{{
                  filteredTasks.filter((task) => task.status === column.id)
                    .length
                }}</span>
              </header>
              <div class="kanban-cards">
                <article
                  v-for="task in filteredTasks.filter(
                    (item) => item.status === column.id,
                  )"
                  :key="task.id"
                  :class="[
                    'task-card',
                    {
                      'task-card-private': task.visibility === 'private',
                      'task-card-complete': completionPulseId === task.id,
                    },
                  ]"
                >
                  <div class="task-card-top">
                    <div class="task-card-badges">
                      <span
                        :class="[
                          'category-pill',
                          `tone-${categoryTone(task.category)}`,
                        ]"
                        >{{ task.category }}</span
                      >
                      <span
                        v-if="task.visibility === 'private'"
                        class="private-task-pill"
                        ><LockKeyhole :size="11" /> Private</span
                      >
                    </div>
                    <button
                      class="card-menu"
                      type="button"
                      :aria-label="`Edit ${task.title}`"
                      @click="resetTaskDraft(task)"
                    >
                      <ChevronDown :size="16" />
                    </button>
                  </div>
                  <button
                    class="task-title-button"
                    type="button"
                    @click="resetTaskDraft(task)"
                  >
                    {{ task.title }}
                  </button>
                  <p v-if="task.description" class="task-description">
                    {{ task.description }}
                  </p>
                  <div v-if="task.tags.length" class="task-tags">
                    <span v-for="tag in task.tags.slice(0, 3)" :key="tag"
                      >#{{ tag }}</span
                    >
                  </div>
                  <div class="task-card-footer">
                    <span
                      :class="['priority-mark', `priority-${task.priority}`]"
                      ><i></i>{{ priorityLabel(task.priority) }}</span
                    ><span class="task-due"
                      ><CalendarDays :size="13" />{{
                        formatDue(task.due_at)
                      }}</span
                    >
                  </div>
                  <div class="task-card-bottom">
                    <div v-if="task.assigned_to.length" class="avatar-stack">
                      <span
                        v-for="id in task.assigned_to"
                        :key="id"
                        :title="actorName(id)"
                        class="avatar mini-avatar"
                        >{{ actorName(id).slice(0, 1).toUpperCase() }}</span
                      >
                    </div>
                    <span v-else class="unassigned"
                      >Anyone can pick this up</span
                    >
                    <select
                      :value="task.status"
                      :aria-label="`Status for ${task.title}`"
                      :disabled="completionInFlight.has(task.id)"
                      @change="
                        changeTaskStatus(
                          task,
                          ($event.target as HTMLSelectElement)
                            .value as TaskStatus,
                        )
                      "
                    >
                      <option value="todo">To do</option>
                      <option value="in_progress">In progress</option>
                      <option value="done">Done</option>
                    </select>
                  </div>
                </article>
              </div>
              <button
                v-if="column.id !== 'done'"
                class="add-column-task"
                type="button"
                :disabled="!home.connected.value"
                @click="resetTaskDraft()"
              >
                <Plus :size="15" /> Add a task
              </button>
            </section>
          </div>
          <section v-else class="section-card task-list-view">
            <article
              v-for="task in filteredTasks"
              :key="task.id"
              :class="[
                'list-task',
                {
                  'list-task-private': task.visibility === 'private',
                  'list-task-complete': completionPulseId === task.id,
                },
              ]"
            >
              <button
                class="task-check"
                :class="{ 'task-check-pop': completionPulseId === task.id }"
                type="button"
                :disabled="
                  !home.connected.value ||
                  task.status === 'done' ||
                  completionInFlight.has(task.id)
                "
                :aria-label="`Complete ${task.title}`"
                @click="changeTaskStatus(task, 'done')"
              >
                <CircleCheck v-if="task.status === 'done'" :size="19" /><Circle
                  v-else
                  :size="19"
                />
              </button>
              <button
                class="list-task-title"
                type="button"
                @click="resetTaskDraft(task)"
              >
                <strong>{{ task.title }}</strong><small>{{
                  task.description || task.category
                }}</small>
              </button>
              <span
                :class="[
                  'category-pill',
                  `tone-${categoryTone(task.category)}`,
                ]"
                >{{ task.category }}</span
              >
              <span
                v-if="task.visibility === 'private'"
                class="private-task-pill"
                ><LockKeyhole :size="11" /> Private</span
              >
              <span :class="['priority-mark', `priority-${task.priority}`]"
                ><i></i>{{ priorityLabel(task.priority) }}</span
              >
              <span class="task-due"
                ><CalendarDays :size="13" />{{ formatDue(task.due_at) }}</span
              >
              <button
                class="icon-button small-icon-button"
                type="button"
                :aria-label="`Edit ${task.title}`"
                @click="resetTaskDraft(task)"
              >
                <ChevronDown :size="16" />
              </button>
            </article>
          </section>
        </template>

        <template v-else-if="page === 'shopping'">
          <div class="page-heading">
            <div>
              <p class="eyebrow">Shared household shopping</p>
              <h1>Shopping together</h1>
              <p>Groceries and household purchases in one shared place.</p>
            </div>
            <button
              class="button button-soft"
              type="button"
              @click="createGeneralList"
            >
              <Plus :size="17" /> New list
            </button>
          </div>
          <div class="shopping-tabs">
            <button
              :class="{ selected: shoppingKind === 'monthly_groceries' }"
              type="button"
              @click="setShoppingKind('monthly_groceries')"
            >
              <ShoppingBasket :size="16" /> Monthly groceries
            </button>
            <button
              :class="{ selected: shoppingKind === 'general' }"
              type="button"
              @click="setShoppingKind('general')"
            >
              <ShoppingBag :size="16" /> General shopping
            </button>
          </div>
          <section class="shopping-panel">
            <header class="shopping-panel-header">
              <div>
                <span class="shopping-list-icon"
                  ><ShoppingBasket :size="20"
                /></span>
                <div>
                  <p class="eyebrow">
                    {{
                      shoppingKind === "monthly_groceries"
                        ? "THIS MONTH"
                        : "YOUR SHARED LIST"
                    }}
                  </p>
                  <h2>
                    {{ currentShoppingList?.name ?? "Monthly groceries" }}
                  </h2>
                </div>
              </div>
              <div class="shopping-tally">
                <strong
                  >{{ visibleShoppingItems.length - boughtCount
                  }}<small> left</small></strong
                ><span>{{ boughtCount }} picked up</span>
              </div>
            </header>
            <div class="shopping-progress">
              <span
                :style="{
                  width: `${visibleShoppingItems.length ? (boughtCount / visibleShoppingItems.length) * 100 : 0}%`,
                }"
              ></span>
            </div>
            <div
              v-if="
                shoppingKind === 'general' && generalShoppingLists.length > 1
              "
              class="list-picker"
            >
              <label for="general-list-select">Shopping list</label
              ><select id="general-list-select" v-model="selectedGeneralListId">
                <option
                  v-for="list in generalShoppingLists"
                  :key="list.id"
                  :value="list.id"
                >
                  {{ list.name }}
                </option>
              </select>
            </div>
            <div
              v-if="
                shoppingKind === 'monthly_groceries' &&
                monthlyShoppingLists.length > 1
              "
              class="list-picker"
            >
              <label for="monthly-list-select">Grocery month</label
              ><select id="monthly-list-select" v-model="selectedMonthlyListId">
                <option
                  v-for="list in monthlyShoppingLists"
                  :key="list.id"
                  :value="list.id"
                >
                  {{
                    list.month
                      ? new Intl.DateTimeFormat("en-ZA", {
                          month: "long",
                          year: "numeric",
                        }).format(new Date(`${list.month}T12:00:00`))
                      : list.name
                  }}
                </option>
              </select>
            </div>
            <form class="add-item-form" @submit.prevent="addItem">
              <label class="shopping-input-wrap"
                ><Plus :size="18" /><input
                  v-model="itemName"
                  :disabled="!home.connected.value || !currentShoppingList"
                  placeholder="Add something to the list…"
                  aria-label="Shopping item" /></label
              ><input
                v-model="itemQuantity"
                class="quantity-input"
                aria-label="Quantity"
                placeholder="Qty"
              /><input
                v-model="itemPrice"
                class="price-input"
                type="number"
                min="0"
                step="0.01"
                aria-label="Estimated price in rand"
                placeholder="R —"
              /><button
                class="button button-primary"
                type="submit"
                :disabled="
                  !itemName.trim() ||
                  !currentShoppingList ||
                  !home.connected.value
                "
              >
                <Plus :size="16" /><span>Add</span>
              </button>
            </form>
            <div
              v-if="currentShoppingList && visibleShoppingItems.length"
              class="shopping-items"
            >
              <div class="shopping-group-title">
                <span>TO PICK UP</span
                ><span
                  >{{
                    visibleShoppingItems.filter((item) => !item.purchased)
                      .length
                  }}
                  items</span
                >
              </div>
              <article
                v-for="item in visibleShoppingItems.filter(
                  (thing) => !thing.purchased,
                )"
                :key="item.id"
                class="shopping-item"
              >
                <button
                  class="shopping-check"
                  type="button"
                  :disabled="!home.connected.value"
                  :aria-label="`Mark ${item.name} purchased`"
                  @click="toggleItem(item)"
                >
                  <span></span>
                </button>
                <div class="shopping-item-copy">
                  <strong>{{ item.name }}</strong><small
                    >{{ item.quantity
                    }}{{
                      item.assigned_to.length
                        ? ` · ${item.assigned_to.map(actorName).join(", ")}`
                        : ""
                    }}</small
                  >
                </div>
                <span v-if="item.estimated_price" class="item-price"
                  >R{{ item.estimated_price.toFixed(2) }}</span
                >
                <select
                  class="item-assignment"
                  :value="selectedAssignee(item)"
                  :aria-label="`Assign ${item.name}`"
                  @change="
                    updateItemAssignee(
                      item,
                      ($event.target as HTMLSelectElement).value,
                    )
                  "
                >
                  <option value="">Anyone</option>
                  <option v-if="home.user.value" :value="home.user.value.id">
                    {{ firstName }}
                  </option>
                  <option
                    v-if="home.partner.value"
                    :value="home.partner.value.id"
                  >
                    {{ home.partner.value.display_name.split(" ")[0] }}
                  </option>
                  <option v-if="home.partner.value" value="both">Both</option>
                </select>
                <button
                  class="icon-button small-icon-button item-delete"
                  type="button"
                  :aria-label="`Remove ${item.name}`"
                  @click="runAction(() => home.deleteShoppingItem(item.id))"
                >
                  <Trash2 :size="15" />
                </button>
              </article>
              <div
                v-if="visibleShoppingItems.some((item) => item.purchased)"
                class="shopping-group-title bought-title"
              >
                <span>IN THE BAG</span><span>{{ boughtCount }} picked up</span>
              </div>
              <article
                v-for="item in visibleShoppingItems.filter(
                  (thing) => thing.purchased,
                )"
                :key="item.id"
                class="shopping-item purchased-item"
              >
                <button
                  class="shopping-check checked"
                  type="button"
                  :disabled="!home.connected.value"
                  :aria-label="`Undo purchase of ${item.name}`"
                  @click="toggleItem(item)"
                >
                  <Check :size="13" />
                </button>
                <div class="shopping-item-copy">
                  <strong>{{ item.name }}</strong><small
                    >{{ item.quantity
                    }}{{
                      item.purchased_at
                        ? ` · ${formatRelative(item.purchased_at)}`
                        : ""
                    }}</small
                  >
                </div>
                <span v-if="item.estimated_price" class="item-price"
                  >R{{ item.estimated_price.toFixed(2) }}</span
                >
                <select
                  class="item-assignment"
                  :value="selectedAssignee(item)"
                  :aria-label="`Assign ${item.name}`"
                  @change="
                    updateItemAssignee(
                      item,
                      ($event.target as HTMLSelectElement).value,
                    )
                  "
                >
                  <option value="">Anyone</option>
                  <option v-if="home.user.value" :value="home.user.value.id">
                    {{ firstName }}
                  </option>
                  <option
                    v-if="home.partner.value"
                    :value="home.partner.value.id"
                  >
                    {{ home.partner.value.display_name.split(" ")[0] }}
                  </option>
                  <option v-if="home.partner.value" value="both">Both</option>
                </select>
                <button
                  class="icon-button small-icon-button item-delete"
                  type="button"
                  :aria-label="`Remove ${item.name}`"
                  @click="runAction(() => home.deleteShoppingItem(item.id))"
                >
                  <Trash2 :size="15" />
                </button>
              </article>
            </div>
            <div v-else class="shopping-empty">
              <span><ShoppingBasket :size="24" /></span>
              <h3>Your list is ready when you are.</h3>
              <p>
                Add items as you think of them. Your partner will see them too.
              </p>
            </div>
            <footer class="shopping-panel-footer">
              <span
                ><Users :size="15" /> Shared with
                {{ home.partner.value?.display_name ?? "your partner" }}</span
              ><span v-if="groceryEstimate"
                >Estimated total · R{{ groceryEstimate.toFixed(2) }}</span
              >
            </footer>
          </section>
          <section class="shopping-tip">
            <span>✦</span>
            <p>
              <strong>Shopping tip</strong> Tap the circle as you shop.
              Purchased items stay here for your shared history.
            </p>
          </section>
        </template>

        <template v-else>
          <div class="page-heading">
            <div>
              <p class="eyebrow">Your shared home</p>
              <h1>
                Activity<span
                  v-if="home.unreadCount.value"
                  class="unread-heading-dot"
                ></span>
              </h1>
              <p>Household activity and updates for you.</p>
            </div>
            <button
              v-if="home.unreadCount.value"
              class="button button-soft"
              type="button"
              @click="runAction(home.markAllNotificationsRead)"
            >
              <CheckCheck :size="16" /> Mark all read
            </button>
          </div>
          <section class="section-card full-activity-card">
            <div class="activity-date-label">
              <span class="activity-line"></span><span>NEW & RECENT</span
              ><span class="activity-line"></span>
            </div>
            <div v-if="!householdFeed.length" class="empty-card inside-empty">
              <span class="empty-big-icon"><Activity :size="25" /></span>
              <h2>All quiet at home</h2>
              <p>
                New household activity and personal updates will appear here.
              </p>
            </div>
            <article
              v-for="entry in householdFeed"
              :key="entry.id"
              :class="[
                'full-activity-row',
                {
                  'feed-row-unread':
                    entry.notification && !entry.notification.read_at,
                },
              ]"
            >
              <span
                :class="[
                  'activity-avatar',
                  entry.actorId === home.user.value?.id
                    ? 'avatar-you'
                    : 'avatar-partner',
                ]"
                >{{
                  (entry.actorId ? actorName(entry.actorId) : "KwaDyani")
                    .slice(0, 1)
                    .toUpperCase()
                }}</span
              >
              <div>
                <p>
                  <strong>{{
                    entry.actorId ? actorName(entry.actorId) : "KwaDyani"
                  }}</strong>
                  {{ entry.summary }}
                </p>
                <p v-if="entry.detail" class="feed-detail">
                  {{ entry.detail }}
                </p>
                <small>{{ formatRelative(entry.createdAt) }}</small>
              </div>
              <button
                v-if="entry.notification && !entry.notification.read_at"
                class="feed-mark-read"
                type="button"
                aria-label="Mark update as read"
                :disabled="!home.connected.value"
                @click="markFeedEntryRead(entry)"
              >
                <Check :size="15" />
              </button>
              <span
                v-if="entry.notification && !entry.notification.read_at"
                class="notification-unread-dot"
                aria-label="Unread"
              ></span>
              <span class="activity-event-icon"
                ><Check
                  v-if="entry.kind.includes('completed')"
                  :size="15" /><ShoppingBasket
                  v-else-if="entry.kind.includes('shopping')"
                  :size="15" /><MessageCircle
                  v-else-if="entry.kind.includes('comment')"
                  :size="15" /><Sparkles v-else :size="15"
              /></span>
            </article>
          </section>
        </template>
      </div>

      <nav class="mobile-nav" aria-label="Mobile navigation">
        <button
          v-for="item in navItems"
          :key="item.id"
          type="button"
          :class="{ active: page === item.id }"
          @click="page = item.id"
        >
          <span class="mobile-nav-icon"
            ><component :is="item.icon" :size="20" /></span
          ><span>{{ item.label }}</span
          ><i v-if="item.id === 'activity' && home.unreadCount.value"></i>
        </button>
      </nav>
    </section>

    <div
      v-if="showPeoplePanel"
      class="modal-backdrop people-backdrop"
      @click.self="showPeoplePanel = false"
      @keydown.esc="showPeoplePanel = false"
    >
      <section
        id="people-panel"
        class="people-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="people-panel-title"
      >
        <header class="modal-header people-modal-header">
          <div>
            <p class="eyebrow">Your shared home</p>
            <h2 id="people-panel-title">Your People</h2>
            <p>{{ home.householdName.value }}</p>
          </div>
          <button
            class="icon-button"
            type="button"
            aria-label="Close Your People"
            @click="showPeoplePanel = false"
          >
            <X :size="20" />
          </button>
        </header>
        <div class="people-modal-content">
          <div
            v-if="errorMessage || home.error.value"
            class="inline-alert error-alert"
            role="alert"
          >
            <AlertCircle :size="16" />{{ errorMessage || home.error.value
            }}<button
              type="button"
              aria-label="Dismiss"
              @click="
                errorMessage = '';
                home.error.value = '';
              "
            >
              <X :size="15" />
            </button>
          </div>
          <div
            v-else-if="successMessage"
            class="inline-alert success-alert"
            role="status"
          >
            <Check :size="16" />{{ successMessage
            }}<button
              type="button"
              aria-label="Dismiss"
              @click="successMessage = ''"
            >
              <X :size="15" />
            </button>
          </div>
          <div class="people-list">
            <p class="nav-caption">Your People</p>
            <div class="partner-row">
              <span class="avatar avatar-you">{{
                firstName.slice(0, 1).toUpperCase()
              }}</span>
              <span
                ><strong>{{ firstName }} <small>You</small></strong
                ><small>At home</small></span
              >
              <span class="online-indicator"></span>
            </div>
            <div v-if="home.partner.value" class="partner-row">
              <span class="avatar avatar-partner">{{
                home.partner.value.display_name.slice(0, 1).toUpperCase()
              }}</span>
              <span
                ><strong>{{ home.partner.value.display_name }}</strong
                ><small>Your partner</small></span
              >
              <span class="online-indicator"></span>
            </div>
            <button
              v-else
              class="invite-partner"
              type="button"
              :disabled="createInviteBusy"
              @click="createInvitation"
            >
              <span class="invite-plus"><Plus :size="14" /></span>
              {{ createInviteBusy ? "Making a code..." : "Invite your person" }}
            </button>
            <div v-if="inviteCode" class="invite-code-box">
              <small>Share this private code · valid 7 days</small>
              <div>
                <code>{{ inviteCode }}</code>
                <button
                  type="button"
                  aria-label="Copy invitation"
                  @click="copyInvite"
                >
                  <Copy :size="14" />
                </button>
              </div>
            </div>
          </div>
          <div class="account-preferences">
            <p class="nav-caption">YOUR EXPERIENCE</p>
            <label class="celebration-toggle">
              <span>
                <Sparkles :size="15" />
                <span>
                  Task celebrations
                  <small>Show a little delight when a task is done.</small>
                </span>
              </span>
              <input
                type="checkbox"
                :checked="home.celebrationsEnabled.value"
                :disabled="!home.connected.value || actionBusy"
                @change="changeCelebrationSetting"
              />
            </label>
          </div>
          <button
            class="people-signout"
            type="button"
            @click="signOutFromPeoplePanel"
          >
            <LogOut :size="17" /> Sign out
          </button>
        </div>
      </section>
    </div>

    <div
      v-if="showTaskEditor"
      class="modal-backdrop"
      @click.self="showTaskEditor = false"
    >
      <section
        class="task-modal"
        role="dialog"
        aria-modal="true"
        :aria-label="editingTask ? 'Edit household task' : 'Add household task'"
      >
        <header class="modal-header">
          <div>
            <p class="eyebrow">
              {{ editingTask ? "Tend to a task" : "One thing at a time" }}
            </p>
            <h2>{{ editingTask ? "Update task" : "Add household task" }}</h2>
          </div>
          <button
            class="icon-button"
            type="button"
            aria-label="Close"
            @click="showTaskEditor = false"
          >
            <X :size="20" />
          </button>
        </header>
        <form class="task-form" @submit.prevent="saveTask">
          <label class="field"
            ><span>What needs doing?</span
            ><input
              v-model="taskDraft.title"
              maxlength="160"
              placeholder="What needs to get done?"
              required
              autofocus
          /></label>
          <label class="field"
            ><span>More details <small>OPTIONAL</small></span
            ><textarea
              v-model="taskDraft.description"
              rows="3"
              placeholder="Add a note to make it easier…"
            ></textarea>
          </label>
          <div class="field">
            <span>Who can see this?</span>
            <select v-model="taskDraft.visibility">
              <option value="shared">Shared with both of you</option>
              <option
                value="private"
                :disabled="
                  !!editingTask &&
                  editingTask.created_by !== home.user.value?.id
                "
              >
                Private — only me
              </option>
            </select>
            <small
              v-if="taskDraft.visibility === 'private'"
              class="private-task-explanation"
              ><LockKeyhole :size="14" /> Just between you and your plans. Your
              partner won't see this task.</small
            >
            <small
              v-else-if="
                editingTask && editingTask.created_by !== home.user.value?.id
              "
              class="field-hint"
              >Only the person who created a task can make it private.</small
            >
          </div>
          <div class="form-row">
            <label class="field"
              ><span>Category</span
              ><select :value="taskDraft.category" @change="onCategoryChange">
                <option
                  v-for="category in home.categories.value"
                  :key="category.id"
                >
                  {{ category.name }}
                </option>
                <option v-if="!home.categories.value.length">Other</option>
                <option value="__add_category">＋ Create a category…</option>
              </select></label
            >
            <label class="field"
              ><span>Priority</span
              ><select v-model="taskDraft.priority">
                <option value="low">Low</option>
                <option value="normal">Normal</option>
                <option value="high">High</option>
                <option value="urgent">Urgent</option>
              </select></label
            >
          </div>
          <div class="form-row">
            <label class="field"
              ><span>Due date <small>OPTIONAL</small></span
              ><input v-model="taskDraft.dueDate" type="date"
            /></label>
            <label class="field"
              ><span>Status</span
              ><select v-model="taskDraft.status">
                <option value="todo">To do</option>
                <option value="in_progress">In progress</option>
                <option value="done">Done</option>
              </select></label
            >
          </div>
          <label class="field"
            ><span>Gentle reminder <small>OPTIONAL</small></span
            ><input v-model="taskDraft.reminderDate" type="datetime-local"
          /></label>
          <div v-if="taskDraft.visibility === 'shared'" class="field">
            <span>Who’s on it?</span>
            <div class="assignee-options">
              <label class="assignee-choice"
                ><input
                  v-model="taskDraft.assigned_to"
                  type="checkbox"
                  :value="home.user.value?.id"
                /><span class="avatar mini-avatar avatar-you">{{
                  firstName.slice(0, 1).toUpperCase()
                }}</span
                >{{ firstName }}</label
              ><label v-if="home.partner.value" class="assignee-choice"
                ><input
                  v-model="taskDraft.assigned_to"
                  type="checkbox"
                  :value="home.partner.value.id"
                /><span class="avatar mini-avatar avatar-partner">{{
                  home.partner.value.display_name.slice(0, 1).toUpperCase()
                }}</span
                >{{ home.partner.value.display_name.split(" ")[0] }}</label
              ><small v-if="!taskDraft.assigned_to.length" class="field-hint"
                >Leave both empty and either of you can pick it up.</small
              >
            </div>
          </div>
          <div v-else class="private-assignee-note">
            <LockKeyhole :size="14" /> Assigned to you · only you can see it.
          </div>
          <label class="field"
            ><span>Tags <small>SEPARATE WITH COMMAS</small></span
            ><input
              v-model="taskDraft.tagsText"
              placeholder="e.g. weekend, bedroom"
          /></label>
          <div class="form-row recurrence-row">
            <label class="field"
              ><span><Repeat2 :size="14" /> Repeats</span
              ><select v-model="taskDraft.recurrence">
                <option value="none">Doesn’t repeat</option>
                <option value="daily">Every day</option>
                <option value="weekly">Every week</option>
                <option value="monthly">Every month</option>
                <option value="custom">Custom days</option>
              </select></label
            >
            <label v-if="taskDraft.recurrence === 'custom'" class="field"
              ><span>Every how many days?</span
              ><input
                v-model.number="taskDraft.recurrenceInterval"
                type="number"
                min="1"
                max="365"
            /></label>
          </div>
          <div v-if="editingTask" class="comments-section">
            <div class="comments-heading">
              <span
                ><MessageCircle :size="15" />
                {{
                  taskDraft.visibility === "private"
                    ? "Private notes"
                    : "Notes together"
                }}</span
              ><small>{{ home.comments.value.length }}</small>
            </div>
            <div v-if="home.comments.value.length" class="comment-list">
              <article v-for="comment in home.comments.value" :key="comment.id">
                <span class="avatar mini-avatar">{{
                  actorName(comment.author_id).slice(0, 1).toUpperCase()
                }}</span>
                <p>
                  <strong>{{
                    actorName(comment.author_id).split(" ")[0]
                  }}</strong><span>{{ comment.body }}</span
                  ><small>{{ formatRelative(comment.created_at) }}</small>
                </p>
              </article>
            </div>
            <p v-else class="no-comments">
              No notes yet. Add context to coordinate with each other.
            </p>
            <div class="comment-form">
              <input
                v-model="taskCommentsText"
                placeholder="Write a note…"
                maxlength="2000"
                @keydown.enter.prevent="postComment"
              /><button
                class="icon-button"
                type="button"
                aria-label="Send comment"
                :disabled="!taskCommentsText.trim()"
                @click="postComment"
              >
                <Send :size="16" />
              </button>
            </div>
          </div>
          <footer class="modal-footer">
            <button
              v-if="editingTask"
              class="delete-task-button"
              type="button"
              @click="deleteTask(editingTask)"
            >
              <Trash2 :size="15" /> Delete
            </button>
            <span v-else class="modal-footnote">
              <LockKeyhole
                v-if="taskDraft.visibility === 'private'"
                :size="13"
              />
              <Heart v-else :size="13" />
              {{
                taskDraft.visibility === "private"
                  ? "Just for you"
                  : "Made to share"
              }}
            </span>
            <div>
              <button
                class="button button-quiet"
                type="button"
                @click="showTaskEditor = false"
              >
                Cancel
              </button>
              <button
                class="button button-primary"
                type="submit"
                :disabled="actionBusy || !home.connected.value"
              >
                <LoaderCircle v-if="actionBusy" class="spin" :size="15" />{{
                  editingTask ? "Save changes" : "Add task"
                }}
              </button>
            </div>
          </footer>
        </form>
      </section>
    </div>
    <CelebrationOverlay :celebration="taskCelebration.current.value" />
    <div v-if="needRefresh" class="update-banner">
      <span>A new app update is ready.</span
      ><button type="button" @click="updateServiceWorker()">Refresh app</button
      ><button type="button" aria-label="Dismiss" @click="needRefresh = false">
        <X :size="15" />
      </button>
    </div>
  </div>
</template>
