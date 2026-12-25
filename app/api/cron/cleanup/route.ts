import { NextResponse } from "next/server";

import {
  purgeExpiredRecentlyDeletedListings,
  retryPendingAccountDeletions,
} from "@/lib/account-deletion";
import { isAdvisorCronRequestAuthorized } from "@/lib/github-actions-oidc";
import { sendOperationalAlert } from "@/lib/monitoring";

export const dynamic = "force-dynamic";
export const maxDuration = 60;

export async function GET(request: Request) {
  if (!(await isAdvisorCronRequestAuthorized(request))) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  const now = new Date();
  let pendingDeletions = { scanned: 0, deleted: 0, failed: 0 };
  let expiredListings = { purgedBoardListings: 0, purgedOrphanListings: 0 };

  try {
    pendingDeletions = await retryPendingAccountDeletions();
  } catch (error) {
    await sendOperationalAlert(error, {
      area: "account_deletion",
      operation: "retry_pending_deletions",
      severity: "error",
    });
  }

  try {
    expiredListings = await purgeExpiredRecentlyDeletedListings(now);
  } catch (error) {
    await sendOperationalAlert(error, {
      area: "listing_retention",
      operation: "purge_expired_recently_deleted",
      severity: "error",
    });
  }

  return NextResponse.json(
    {
      ok: true,
      pendingDeletions,
      expiredListings,
      checkedAt: now.toISOString(),
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}
