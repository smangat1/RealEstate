import { NextResponse } from "next/server";

import { assertThrottle, isThrottleError } from "@/lib/action-throttle";
import {
  allocateExpenseShares,
  boardExpenseCreateSchema,
  calculateExpenseBalances,
  normalizeExpenseShares,
  resolveRequestedSplitUserIds,
  sanitizeStoredExpenseShares,
  sanitizeStoredSplitUserIds,
} from "@/lib/group-finance";
import { checkObjectionableText } from "@/lib/content-filter";
import { contentVisibility } from "@/lib/content-moderation";
import { requireMobileAppUser } from "@/lib/mobile-auth";
import { prisma } from "@/lib/prisma";

async function accessibleBoard(boardId: string, userId: string) {
  return prisma.searchBoard.findFirst({
    where: { id: boardId, OR: [{ userId }, { members: { some: { userId } } }] },
    select: {
      id: true,
      user: { select: { id: true, displayName: true } },
      members: { select: { user: { select: { id: true, displayName: true } } } },
      boardListings: {
        where: { deletedAt: null },
        select: { id: true, contentAuthorId: true, listing: { select: { address: true, unit: true } } },
      },
    },
  });
}

async function payload(board: NonNullable<Awaited<ReturnType<typeof accessibleBoard>>>, viewerId: string) {
  const [blocks, reports] = await Promise.all([
    prisma.userBlock.findMany({ where: { blockerUserId: viewerId }, select: { blockedUserId: true } }),
    prisma.contentReport.findMany({ where: { boardId: board.id, reporterUserId: viewerId }, select: { contentKey: true } }),
  ]);
  const hidden = contentVisibility(blocks, reports);
  const currentMembers = [board.user, ...board.members.map((member) => member.user)]
    .filter((member, index, all) => all.findIndex((candidate) => candidate.id === member.id) === index);
  const expenses = await prisma.boardExpense.findMany({
    where: { boardId: board.id },
    include: {
      paidBy: { select: { displayName: true } },
      boardListing: { select: { contentAuthorId: true, listing: { select: { address: true, unit: true } } } },
    },
    orderBy: [{ paidAt: "desc" }, { createdAt: "desc" }],
    take: 200,
  });
  const historicalUserIds = new Set<string>();
  for (const expense of expenses) {
    historicalUserIds.add(expense.paidByUserId);
    for (const userId of sanitizeStoredSplitUserIds(expense.splitUserIds)) {
      historicalUserIds.add(userId);
    }
    for (const share of sanitizeStoredExpenseShares(expense.splitShares, expense.amountCents)) {
      historicalUserIds.add(share.userId);
    }
  }
  const historicalUsers = historicalUserIds.size > 0
    ? await prisma.user.findMany({
        where: { id: { in: [...historicalUserIds] } },
        select: { id: true, displayName: true },
      })
    : [];
  const memberNames = new Map([
    ...historicalUsers.map((member) => [member.id, member.displayName] as const),
    ...currentMembers.map((member) => [member.id, member.displayName] as const),
    ...expenses.map((expense) => [expense.paidByUserId, expense.paidByName?.trim() || expense.paidBy.displayName] as const),
  ]);
  const normalizedExpenses = expenses.map((expense) => {
    const shares = normalizeExpenseShares({
      amountCents: expense.amountCents,
      storedShares: expense.splitShares,
      storedSplitUserIds: expense.splitUserIds,
      fallbackUserIds: currentMembers.map((member) => member.id),
      memberNames,
    });
    const splitUserIds = shares.map((share) => share.userId);
    const address = expense.boardListing?.listing.address?.trim() ?? "";
    const unit = expense.boardListing?.listing.unit?.trim() ?? "";
    const listingHidden = expense.boardListingId
      ? hidden("listing", expense.boardListingId, expense.boardListing?.contentAuthorId)
      : false;
    const payerHidden = hidden("member", expense.paidByUserId, expense.paidByUserId);
    const expenseHidden = hidden("expense", expense.id, expense.contentAuthorId);
    return {
      id: expense.id,
      contentAuthorId: expense.contentAuthorId,
      description: expenseHidden || payerHidden ? "Hidden description" : expense.description,
      category: expense.category,
      amountCents: expense.amountCents,
      paidAt: expense.paidAt.toISOString(),
      paidByUserId: expense.paidByUserId,
      paidByName: payerHidden ? "Hidden member" : (expense.paidByName?.trim() || expense.paidBy.displayName),
      boardListingId: expense.boardListingId,
      listingName: listingHidden ? null : ([address, unit].filter(Boolean).join(" · ") || null),
      splitUserIds,
      splitNames: shares.map((share) => share.name),
      shares,
    };
  });
  const totalCents = normalizedExpenses.reduce((sum, expense) => sum + expense.amountCents, 0);
  const balances = calculateExpenseBalances(
    normalizedExpenses,
    currentMembers.map((member) => ({ id: member.id, name: member.displayName })),
  );
  return {
    totalCents,
    splitMode: "equal",
    expenses: normalizedExpenses,
    balances,
  };
}

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    const board = await accessibleBoard(id, user.id);
    if (!board) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    return NextResponse.json(await payload(board, user.id), { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    const unauthorized = error instanceof Error && error.message === "MOBILE_AUTH_REQUIRED";
    return NextResponse.json({ error: unauthorized ? "Unauthorized" : "Unable to load group expenses." }, { status: unauthorized ? 401 : 500 });
  }
}

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    assertThrottle({ scope: "board-expense", key: `${user.id}:${id}`, limit: 50, windowMs: 60 * 60 * 1_000, message: "Expenses are being added too quickly." });
    const parsed = boardExpenseCreateSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return NextResponse.json({ error: "Expense details are invalid." }, { status: 400 });
    const board = await accessibleBoard(id, user.id);
    if (!board) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    if (checkObjectionableText(parsed.data.description).isObjectionable) return NextResponse.json({error:"Please revise the description to follow the community rules."}, {status:400});
    const memberIds = new Set([board.user.id, ...board.members.map((member) => member.user.id)]);
    const memberNames = new Map([
      [board.user.id, board.user.displayName] as const,
      ...board.members.map((member) => [member.user.id, member.user.displayName] as const),
    ]);
    const paidByUserId = parsed.data.paidByUserId ?? user.id;
    if (!memberIds.has(paidByUserId)) {
      return NextResponse.json({ error: "The selected payer is not on this board." }, { status: 400 });
    }
    const splitUserIds = resolveRequestedSplitUserIds(parsed.data.splitUserIds, [...memberIds]);
    if (!splitUserIds) {
      return NextResponse.json({ error: "Every split participant must be on this board." }, { status: 400 });
    }
    if (parsed.data.boardListingId
      && !board.boardListings.some((listing) => listing.id === parsed.data.boardListingId)) {
      return NextResponse.json({ error: "The selected listing is not on this board." }, { status: 400 });
    }
    const { boardListingId } = parsed.data;
    const splitShares = allocateExpenseShares(parsed.data.amountCents, splitUserIds, memberNames);
    await prisma.$transaction([
      prisma.boardExpense.create({
        data: {
          boardId: id,
          paidByUserId,
          contentAuthorId: user.id,
          paidByName: memberNames.get(paidByUserId) ?? user.displayName,
          boardListingId,
          splitUserIds,
          splitShares,
          description: parsed.data.description,
          category: parsed.data.category,
          amountCents: parsed.data.amountCents,
        },
      }),
      prisma.boardEvent.create({
        data: {
          boardId: id,
          actorType: "roommate",
          actorName: user.displayName,
          eventType: "group_expense_added",
          content: `${user.displayName} recorded $${(parsed.data.amountCents / 100).toFixed(2)} for ${parsed.data.description}.`,
        },
      }),
      prisma.searchBoard.update({ where: { id }, data: { updatedAt: new Date() } }),
    ]);
    return NextResponse.json(await payload(board, user.id));
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unable to add expense.";
    return NextResponse.json({ error: message === "MOBILE_AUTH_REQUIRED" ? "Unauthorized" : isThrottleError(error) ? message : "Unable to add expense." }, { status: message === "MOBILE_AUTH_REQUIRED" ? 401 : isThrottleError(error) ? 429 : 500 });
  }
}
