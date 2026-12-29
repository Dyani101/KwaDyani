import { computed, onScopeDispose, ref } from "vue";
import type { RealtimeChannel, User } from "@supabase/supabase-js";
import { supabase } from "../lib/supabase";
import type {
  ActivityEvent,
  HouseholdCategory,
  HouseholdNotification,
  Profile,
  ShoppingItem,
  ShoppingList,
  Task,
  TaskComment,
  TaskPriority,
  TaskStatus,
  TaskVisibility,
  Recurrence,
} from "../lib/database.types";

export function useHousehold() {
  const user = ref<User | null>(null);
  const householdId = ref<string | null>(null);
  const householdName = ref("");
  const profiles = ref<Profile[]>([]);
  const tasks = ref<Task[]>([]);
  const categories = ref<HouseholdCategory[]>([]);
  const shoppingLists = ref<ShoppingList[]>([]);
  const shoppingItems = ref<ShoppingItem[]>([]);
  const notifications = ref<HouseholdNotification[]>([]);
  const activity = ref<ActivityEvent[]>([]);
  const comments = ref<TaskComment[]>([]);
  const loading = ref(false);
  const error = ref("");
  const connected = ref(typeof navigator === "undefined" || navigator.onLine);
  let channel: RealtimeChannel | null = null;
  let subscribedHouseholdId: string | null = null;
  let loadSequence = 0;
  let lastReminderCheck = 0;

  const unreadCount = computed(
    () =>
      notifications.value.filter((notification) => !notification.read_at)
        .length,
  );
  const partner = computed(
    () =>
      profiles.value.find((profile) => profile.id !== user.value?.id) ?? null,
  );
  const celebrationsEnabled = computed(
    () =>
      profiles.value.find((profile) => profile.id === user.value?.id)
        ?.celebrations_enabled ?? true,
  );

  async function dispatchDueTaskReminders() {
    if (
      !supabase ||
      !householdId.value ||
      !connected.value ||
      Date.now() - lastReminderCheck <= 5 * 60 * 1000
    ) {
      return;
    }
    const result = await supabase.rpc("dispatch_due_task_reminders");
    if (result.error) throw result.error;
    lastReminderCheck = Date.now();
  }

  async function loadHousehold() {
    const currentUser = user.value;
    if (!supabase || !currentUser) return;
    const requestSequence = ++loadSequence;
    const isCurrentRequest = () =>
      requestSequence === loadSequence && user.value?.id === currentUser.id;
    loading.value = true;
    error.value = "";
    try {
      const membershipResult = await supabase
        .from("household_memberships")
        .select("household_id")
        .eq("user_id", currentUser.id)
        .maybeSingle();
      if (membershipResult.error) throw membershipResult.error;
      if (!isCurrentRequest()) return;
      const id = membershipResult.data?.household_id ?? null;
      householdId.value = id;
      if (!id) {
        householdName.value = "";
        profiles.value = [];
        tasks.value = [];
        categories.value = [];
        shoppingLists.value = [];
        shoppingItems.value = [];
        notifications.value = [];
        activity.value = [];
        return;
      }

      const householdResult = await supabase
        .from("households")
        .select("name")
        .eq("id", id)
        .single();
      if (householdResult.error) throw householdResult.error;
      if (!isCurrentRequest()) return;
      householdName.value = householdResult.data.name;

      const currentMonth = `${new Date().getFullYear()}-${String(new Date().getMonth() + 1).padStart(2, "0")}-01`;
      const currentGroceries = await supabase
        .from("shopping_lists")
        .select("id")
        .eq("household_id", id)
        .eq("kind", "monthly_groceries")
        .eq("month", currentMonth)
        .maybeSingle();
      if (currentGroceries.error) throw currentGroceries.error;
      if (!isCurrentRequest()) return;
      if (!currentGroceries.data) {
        const createGroceries = await supabase.from("shopping_lists").insert({
          household_id: id,
          name: "Monthly groceries",
          kind: "monthly_groceries",
          month: currentMonth,
          created_by: currentUser.id,
        });
        if (createGroceries.error && createGroceries.error.code !== "23505") {
          throw createGroceries.error;
        }
        if (!isCurrentRequest()) return;
      }

      const memberResult = await supabase
        .from("household_memberships")
        .select("user_id")
        .eq("household_id", id);
      if (memberResult.error) throw memberResult.error;
      if (!isCurrentRequest()) return;
      await dispatchDueTaskReminders();
      const profileResult = await supabase
        .from("profiles")
        .select("*")
        .in(
          "id",
          memberResult.data.map((member) => member.user_id),
        );
      if (profileResult.error) throw profileResult.error;
      if (!isCurrentRequest()) return;
      profiles.value = profileResult.data;

      const results = await Promise.all([
        supabase
          .from("tasks")
          .select("*")
          .eq("household_id", id)
          .order("created_at", { ascending: false }),
        supabase
          .from("categories")
          .select("*")
          .eq("household_id", id)
          .order("name"),
        supabase
          .from("shopping_lists")
          .select("*")
          .eq("household_id", id)
          .order("created_at", { ascending: false }),
        supabase
          .from("shopping_items")
          .select("*")
          .eq("household_id", id)
          .order("created_at", { ascending: false }),
        supabase
          .from("notifications")
          .select("*")
          .eq("recipient_id", currentUser.id)
          .order("created_at", { ascending: false })
          .limit(50),
        supabase
          .from("activity_events")
          .select("*")
          .eq("household_id", id)
          .order("created_at", { ascending: false })
          .limit(30),
      ]);
      const failed = results.find((result) => result.error);
      if (failed?.error) throw failed.error;
      if (!isCurrentRequest()) return;
      [
        tasks.value,
        categories.value,
        shoppingLists.value,
        shoppingItems.value,
        notifications.value,
        activity.value,
      ] = results.map((result) => result.data ?? []) as [
        Task[],
        HouseholdCategory[],
        ShoppingList[],
        ShoppingItem[],
        HouseholdNotification[],
        ActivityEvent[],
      ];
      subscribe(id);
    } catch (cause) {
      if (isCurrentRequest()) {
        error.value =
          cause instanceof Error
            ? cause.message
            : "We couldn't load your household.";
      }
    } finally {
      if (requestSequence === loadSequence) loading.value = false;
    }
  }

  function subscribe(id: string) {
    if (!supabase) return;
    if (channel && subscribedHouseholdId === id) return;
    if (channel) void supabase.removeChannel(channel);
    subscribedHouseholdId = id;
    channel = supabase
      .channel(`household-${id}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "household_memberships",
          filter: `household_id=eq.${id}`,
        },
        () => void loadHousehold(),
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "shopping_items",
          filter: `household_id=eq.${id}`,
        },
        () => void loadHousehold(),
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "shopping_lists",
          filter: `household_id=eq.${id}`,
        },
        () => void loadHousehold(),
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "activity_events",
          filter: `household_id=eq.${id}`,
        },
        () => void loadHousehold(),
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "notifications",
          filter: `recipient_id=eq.${user.value?.id}`,
        },
        () => void loadHousehold(),
      )
      .subscribe();
  }

  function setUser(nextUser: User | null) {
    if (user.value?.id === nextUser?.id) return;
    loadSequence += 1;
    user.value = nextUser;
    householdId.value = null;
    householdName.value = "";
    profiles.value = [];
    tasks.value = [];
    categories.value = [];
    shoppingLists.value = [];
    shoppingItems.value = [];
    notifications.value = [];
    activity.value = [];
    comments.value = [];
    loading.value = false;
    error.value = "";
    if (channel && supabase) void supabase.removeChannel(channel);
    channel = null;
    subscribedHouseholdId = null;
    if (nextUser) void loadHousehold();
    lastReminderCheck = 0;
  }

  async function createTask(input: {
    title: string;
    description: string;
    category: string;
    status: TaskStatus;
    priority: TaskPriority;
    assigned_to: string[];
    due_at: string | null;
    reminder_at: string | null;
    tags: string[];
    recurrence: Recurrence;
    recurrence_interval: number;
    visibility: TaskVisibility;
  }) {
    if (!supabase || !householdId.value || !user.value)
      throw new Error("Your household is not ready.");
    const result = await supabase.from("tasks").insert({
      ...input,
      household_id: householdId.value,
      created_by: user.value.id,
    });
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function updateTask(
    id: string,
    input: Partial<
      Pick<
        Task,
        | "title"
        | "description"
        | "category"
        | "status"
        | "priority"
        | "assigned_to"
        | "due_at"
        | "reminder_at"
        | "tags"
        | "recurrence"
        | "recurrence_interval"
        | "visibility"
      >
    >,
  ) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.from("tasks").update(input).eq("id", id);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function completeTask(task: Task) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.rpc("complete_household_task", {
      target_task_id: task.id,
    });
    if (result.error) throw result.error;
    await loadHousehold();
    return result.data;
  }

  async function deleteTask(id: string) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.from("tasks").delete().eq("id", id);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function setCelebrationsEnabled(enabled: boolean) {
    if (!supabase || !user.value) throw new Error("Your account is not ready.");
    const result = await supabase
      .from("profiles")
      .update({ celebrations_enabled: enabled })
      .eq("id", user.value.id);
    if (result.error) throw result.error;
    profiles.value = profiles.value.map((profile) =>
      profile.id === user.value?.id
        ? { ...profile, celebrations_enabled: enabled }
        : profile,
    );
  }

  async function addComment(taskId: string, body: string) {
    if (!supabase || !householdId.value || !user.value)
      throw new Error("Your household is not ready.");
    const result = await supabase.from("task_comments").insert({
      household_id: householdId.value,
      task_id: taskId,
      author_id: user.value.id,
      body,
    });
    if (result.error) throw result.error;
    const commentsResult = await supabase
      .from("task_comments")
      .select("*")
      .eq("task_id", taskId)
      .order("created_at");
    if (commentsResult.error) throw commentsResult.error;
    comments.value = commentsResult.data;
  }

  async function createCategory(name: string) {
    if (!supabase || !householdId.value)
      throw new Error("Your household is not ready.");
    const result = await supabase.from("categories").insert({
      household_id: householdId.value,
      name: name.trim(),
      color: "#e8dcf5",
      icon: "sparkles",
    });
    if (result.error) throw result.error;
    const categoriesResult = await supabase
      .from("categories")
      .select("*")
      .eq("household_id", householdId.value)
      .order("name");
    if (categoriesResult.error) throw categoriesResult.error;
    categories.value = categoriesResult.data;
  }

  async function loadComments(taskId: string) {
    if (!supabase) return;
    const result = await supabase
      .from("task_comments")
      .select("*")
      .eq("task_id", taskId)
      .order("created_at");
    if (result.error) throw result.error;
    comments.value = result.data;
  }

  async function createShoppingList(
    name: string,
    kind: "monthly_groceries" | "general",
  ) {
    if (!supabase || !householdId.value || !user.value)
      throw new Error("Your household is not ready.");
    const result = await supabase
      .from("shopping_lists")
      .insert({
        household_id: householdId.value,
        name,
        kind,
        month:
          kind === "monthly_groceries"
            ? `${new Date().getFullYear()}-${String(new Date().getMonth() + 1).padStart(2, "0")}-01`
            : null,
        created_by: user.value.id,
      })
      .select("id")
      .single();
    if (result.error) throw result.error;
    await loadHousehold();
    return result.data.id;
  }

  async function addShoppingItem(
    listId: string,
    name: string,
    quantity: string,
    price: number | null,
    assignedTo: string[],
  ) {
    if (!supabase || !householdId.value || !user.value)
      throw new Error("Your household is not ready.");
    const result = await supabase.from("shopping_items").insert({
      household_id: householdId.value,
      list_id: listId,
      name,
      quantity: quantity || "1",
      estimated_price: price,
      assigned_to: assignedTo,
      added_by: user.value.id,
    });
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function updateShoppingItem(
    id: string,
    input: Partial<
      Pick<
        ShoppingItem,
        "name" | "quantity" | "estimated_price" | "purchased" | "assigned_to"
      >
    >,
  ) {
    if (!supabase || !user.value)
      throw new Error("Your household is not ready.");
    const result = await supabase
      .from("shopping_items")
      .update({
        ...input,
        ...(input.purchased === undefined
          ? {}
          : {
              purchased_by: input.purchased ? user.value.id : null,
              purchased_at: input.purchased ? new Date().toISOString() : null,
            }),
      })
      .eq("id", id);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function deleteShoppingItem(id: string) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.from("shopping_items").delete().eq("id", id);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function markNotificationRead(id: string) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase
      .from("notifications")
      .update({ read_at: new Date().toISOString() })
      .eq("id", id);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function markAllNotificationsRead() {
    if (!supabase || !user.value)
      throw new Error("Supabase is not configured.");
    const result = await supabase
      .from("notifications")
      .update({ read_at: new Date().toISOString() })
      .eq("recipient_id", user.value.id)
      .is("read_at", null);
    if (result.error) throw result.error;
    await loadHousehold();
  }

  async function createInvitation() {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.rpc("create_household_invitation");
    if (result.error) throw result.error;
    return result.data;
  }

  async function acceptInvitation(token: string) {
    if (!supabase) throw new Error("Supabase is not configured.");
    const result = await supabase.rpc("accept_household_invitation", {
      invitation_token: token.trim(),
    });
    if (result.error) throw result.error;
    await loadHousehold();
  }

  function setOnline(value: boolean) {
    connected.value = value;
    if (value)
      void dispatchDueTaskReminders().catch((cause: unknown) => {
        error.value =
          cause instanceof Error
            ? cause.message
            : "We couldn't check for household reminders.";
      });
  }

  const reminderTimer = window.setInterval(() => {
    void dispatchDueTaskReminders().catch((cause: unknown) => {
      error.value =
        cause instanceof Error
          ? cause.message
          : "We couldn't check for household reminders.";
    });
  }, 60 * 1000);

  onScopeDispose(() => {
    window.clearInterval(reminderTimer);
    if (channel && supabase) void supabase.removeChannel(channel);
  });

  return {
    user,
    householdId,
    householdName,
    profiles,
    partner,
    celebrationsEnabled,
    tasks,
    categories,
    shoppingLists,
    shoppingItems,
    notifications,
    activity,
    comments,
    loading,
    error,
    connected,
    unreadCount,
    setUser,
    loadHousehold,
    createTask,
    updateTask,
    completeTask,
    deleteTask,
    setCelebrationsEnabled,
    addComment,
    loadComments,
    createCategory,
    createShoppingList,
    addShoppingItem,
    updateShoppingItem,
    deleteShoppingItem,
    markNotificationRead,
    markAllNotificationsRead,
    createInvitation,
    acceptInvitation,
    setOnline,
  };
}
