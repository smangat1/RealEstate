import { prisma } from "@/lib/prisma";

export const moderationReportStatuses = ["open", "resolved", "dismissed"] as const;
export type ModerationReportStatus = (typeof moderationReportStatuses)[number];

export async function listContentReports(options?: {
  status?: ModerationReportStatus;
  limit?: number;
}) {
  const status = options?.status ?? "open";
  const take = Math.min(Math.max(options?.limit ?? 50, 1), 200);
  return prisma.contentReport.findMany({
    where: { status },
    select: {
      id: true,
      boardId: true,
      messageId: true,
      contentKey: true,
      reportedUserId: true,
      reporterUserId: true,
      reason: true,
      details: true,
      contentSnapshot: true,
      status: true,
      createdAt: true,
      resolvedAt: true,
    },
    orderBy: { createdAt: "desc" },
    take,
  });
}

export async function resolveContentReport(input: {
  reportId: string;
  status: "resolved" | "dismissed";
  removeReportedMessage?: boolean;
}) {
  const existing = await prisma.contentReport.findUnique({
    where: { id: input.reportId },
    select: { id: true, messageId: true, status: true },
  });
  if (!existing) return null;

  return prisma.$transaction(async (tx) => {
    if (input.removeReportedMessage && existing.messageId) {
      await tx.chatMessage.deleteMany({ where: { id: existing.messageId } });
    }
    return tx.contentReport.update({
      where: { id: existing.id },
      data: {
        status: input.status,
        resolvedAt: new Date(),
      },
    });
  });
}
