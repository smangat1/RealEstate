import { NextResponse } from "next/server";
import { z } from "zod";

import { isAppEnabled } from "@/lib/app-mode";
import { getMobileAppUser } from "@/lib/mobile-auth";
import {
  listContentReports,
  moderationReportStatuses,
  resolveContentReport,
  type ModerationReportStatus,
} from "@/lib/moderation-queue";
import { isOperatorUser } from "@/lib/operator-access";

const patchSchema = z.object({
  reportId: z.string().trim().min(1).max(128),
  status: z.enum(["resolved", "dismissed"]),
  removeReportedMessage: z.boolean().optional(),
});

async function requireOperator(request: Request) {
  if (!isAppEnabled()) {
    return { error: NextResponse.json({ error: "Homeboard is currently disabled." }, { status: 403 }) };
  }
  const user = await getMobileAppUser(request);
  if (!user) {
    return { error: NextResponse.json({ error: "Unauthorized" }, { status: 401 }) };
  }
  if (!isOperatorUser(user)) {
    return { error: NextResponse.json({ error: "Forbidden" }, { status: 403 }) };
  }
  return { user };
}

export async function GET(request: Request) {
  const auth = await requireOperator(request);
  if (auth.error) return auth.error;

  const url = new URL(request.url);
  const rawStatus = url.searchParams.get("status") ?? "open";
  const status: ModerationReportStatus = moderationReportStatuses.includes(
    rawStatus as ModerationReportStatus,
  )
    ? (rawStatus as ModerationReportStatus)
    : "open";
  const reports = await listContentReports({ status });
  return NextResponse.json({ reports }, { headers: { "Cache-Control": "no-store" } });
}

export async function PATCH(request: Request) {
  const auth = await requireOperator(request);
  if (auth.error) return auth.error;

  const parsed = patchSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) {
    return NextResponse.json({ error: "Invalid moderation action." }, { status: 400 });
  }

  const updated = await resolveContentReport(parsed.data);
  if (!updated) {
    return NextResponse.json({ error: "Report not found." }, { status: 404 });
  }
  return NextResponse.json({ report: updated });
}
