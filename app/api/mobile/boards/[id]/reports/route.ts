import { NextResponse } from "next/server";
import { z } from "zod";
import { assertThrottle, isThrottleError } from "@/lib/action-throttle";
import { contentReportReasons, type SharedContentKind } from "@/lib/content-moderation";
import { requireMobileAppUser } from "@/lib/mobile-auth";
import { sendOperationalAlert } from "@/lib/monitoring";
import { prisma } from "@/lib/prisma";

const reportSchema = z.object({
  kind: z.enum(["comment", "listing", "photo", "expense", "member"]),
  itemId: z.string().trim().min(1).max(128),
  reason: z.enum(contentReportReasons),
  details: z.string().trim().max(500).optional(),
});

// Resolve every target and author on the server within the current board.
async function snapshot(boardId: string, kind: SharedContentKind, id: string) {
  switch (kind) {
    case "comment": {
      const row = await prisma.boardListingComment.findFirst({
        where: { id, boardListing: { boardId } },
        select: { content: true, roommate: { select: { linkedUserId: true } } },
      });
      return row && { author: row.roommate.linkedUserId, text: row.content };
    }
    case "listing": {
      const row = await prisma.boardListing.findFirst({
        where: { id, boardId, deletedAt: null },
        select: { contentAuthorId: true, userNotes: true,
          listing: { select: { address: true, description: true } } },
      });
      return row && { author: row.contentAuthorId, text: JSON.stringify([row.userNotes, row.listing]) };
    }
    case "photo": {
      const row = await prisma.boardListing.findFirst({
        where: { id, boardId, deletedAt: null },
        select: { contentAuthorId: true, listing: { select: { address: true, images: true } } },
      });
      return row && { author: row.contentAuthorId, text: JSON.stringify(row.listing) };
    }
    case "expense": {
      const row = await prisma.boardExpense.findFirst({
        where: { id, boardId }, select: { contentAuthorId: true, description: true },
      });
      return row && { author: row.contentAuthorId, text: row.description };
    }
    case "member": {
      const row = await prisma.boardMember.findFirst({
        where: { userId: id, boardId }, select: { user: { select: { displayName: true } } },
      });
      return row && { author: id, text: row.user.displayName };
    }
  }
}

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id: boardId } = await context.params;
    assertThrottle({ scope: "shared-content-report", key: user.id, limit: 10, windowMs: 60_000, message: "Please try again shortly." });
    const input = reportSchema.safeParse(await request.json().catch(() => null));
    if (!input.success) return NextResponse.json({ error: "Invalid report." }, { status: 400 });
    const board = await prisma.searchBoard.findFirst({
      where: { id: boardId, OR: [{ userId: user.id }, { members: { some: { userId: user.id } } }] },
      select: { id: true },
    });
    if (!board) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    const { kind, itemId, reason, details } = input.data;
    const target = await snapshot(boardId, kind, itemId);
    if (!target) return NextResponse.json({ error: "Item not found." }, { status: 404 });
    if (target.author === user.id) return NextResponse.json({ error: "You cannot report your own content." }, { status: 400 });
    const result = await prisma.contentReport.createMany({
      data: [{ boardId, contentKey: kind + ":" + itemId, reporterUserId: user.id, reportedUserId: target.author,
        contentSnapshot: target.text.slice(0, 8000), reason, details: details ?? "" }],
      skipDuplicates: true,
    });
    if (result.count) {
      await sendOperationalAlert(new Error("A content report needs review."), {
        area: "content_moderation", operation: "new_content_report", severity: "warning",
        metadata: { boardId, kind, reason },
      });
    }
    return NextResponse.json({ ok: true, created: !!result.count });
  } catch (error) {
    const unauthorized = error instanceof Error && error.message === "MOBILE_AUTH_REQUIRED";
    return NextResponse.json({ error: unauthorized ? "Unauthorized" : "Unable to submit report." },
      { status: unauthorized ? 401 : isThrottleError(error) ? 429 : 500 });
  }
}
