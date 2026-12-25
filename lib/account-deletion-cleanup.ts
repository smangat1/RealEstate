export type PendingAuthUser = {
  id: string;
  app_metadata?: Record<string, unknown> | null;
};

export async function runPendingAccountDeletionRetries(dependencies: {
  listAuthUsers: () => Promise<PendingAuthUser[]>;
  deleteAuthUser: (authUserId: string) => Promise<{ error: { message?: string } | null }>;
  cleanupApplicationUser: (authUserId: string) => Promise<void>;
}) {
  const pendingUsers = await dependencies.listAuthUsers();
  let deleted = 0;
  let failed = 0;

  for (const pending of pendingUsers) {
    if (pending.app_metadata?.homeboard_deletion_pending !== true) continue;
    try {
      await dependencies.cleanupApplicationUser(pending.id);
      const { error } = await dependencies.deleteAuthUser(pending.id);
      if (error && !/not found/i.test(error.message ?? "")) {
        failed += 1;
      } else {
        deleted += 1;
      }
    } catch {
      failed += 1;
    }
  }

  return { scanned: pendingUsers.length, deleted, failed };
}
