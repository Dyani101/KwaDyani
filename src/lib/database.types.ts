export type TaskStatus = "todo" | "in_progress" | "done";
export type TaskPriority = "low" | "normal" | "high" | "urgent";
export type Recurrence = "none" | "daily" | "weekly" | "monthly" | "custom";
export type TaskVisibility = "shared" | "private";

type Table<Row, Insert = Partial<Row>, Update = Partial<Insert>> = {
  Row: Row;
  Insert: Insert;
  Update: Update;
  Relationships: [];
};

export interface Database {
  public: {
    Tables: {
      profiles: Table<{
        id: string;
        display_name: string;
        avatar_url: string | null;
        celebrations_enabled: boolean;
        created_at: string;
      }>;
      households: Table<{
        id: string;
        name: string;
        created_by: string;
        created_at: string;
      }>;
      household_memberships: Table<{
        household_id: string;
        user_id: string;
        role: "owner" | "partner";
        created_at: string;
      }>;
      household_invitations: Table<{
        id: string;
        household_id: string;
        token_hash: string;
        invited_by: string;
        expires_at: string;
        accepted_at: string | null;
        created_at: string;
      }>;
      categories: Table<{
        id: string;
        household_id: string;
        name: string;
        color: string;
        icon: string;
        created_at: string;
      }>;
      tasks: Table<{
        id: string;
        household_id: string;
        visibility: TaskVisibility;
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
        attachments: string[];
        created_by: string;
        created_at: string;
        updated_at: string;
        completed_at: string | null;
        reminder_sent_at: string | null;
      }>;
      task_comments: Table<{
        id: string;
        household_id: string;
        task_id: string;
        author_id: string;
        body: string;
        created_at: string;
      }>;
      shopping_lists: Table<{
        id: string;
        household_id: string;
        name: string;
        kind: "monthly_groceries" | "general";
        month: string | null;
        created_by: string;
        created_at: string;
      }>;
      shopping_items: Table<{
        id: string;
        household_id: string;
        list_id: string;
        name: string;
        quantity: string;
        estimated_price: number | null;
        purchased: boolean;
        assigned_to: string[];
        added_by: string;
        purchased_by: string | null;
        purchased_at: string | null;
        created_at: string;
        updated_at: string;
      }>;
      notifications: Table<{
        id: string;
        household_id: string;
        recipient_id: string;
        actor_id: string | null;
        kind: string;
        title: string;
        body: string;
        entity_id: string | null;
        read_at: string | null;
        created_at: string;
      }>;
      activity_events: Table<{
        id: string;
        household_id: string;
        actor_id: string;
        kind: string;
        summary: string;
        entity_id: string | null;
        created_at: string;
      }>;
    };
    Views: Record<string, never>;
    Functions: {
      create_household: { Args: { household_name: string }; Returns: string };
      create_household_invitation: {
        Args: Record<string, never>;
        Returns: string;
      };
      accept_household_invitation: {
        Args: { invitation_token: string };
        Returns: string;
      };
      complete_household_task: {
        Args: { target_task_id: string };
        Returns: boolean;
      };
      dispatch_due_task_reminders: {
        Args: Record<string, never>;
        Returns: undefined;
      };
    };
    Enums: Record<string, never>;
    CompositeTypes: Record<string, never>;
  };
}

export type Task = Database["public"]["Tables"]["tasks"]["Row"];
export type ShoppingList =
  Database["public"]["Tables"]["shopping_lists"]["Row"];
export type ShoppingItem =
  Database["public"]["Tables"]["shopping_items"]["Row"];
export type HouseholdNotification =
  Database["public"]["Tables"]["notifications"]["Row"];
export type ActivityEvent =
  Database["public"]["Tables"]["activity_events"]["Row"];
export type HouseholdCategory =
  Database["public"]["Tables"]["categories"]["Row"];
export type TaskComment = Database["public"]["Tables"]["task_comments"]["Row"];
export type Profile = Database["public"]["Tables"]["profiles"]["Row"];
