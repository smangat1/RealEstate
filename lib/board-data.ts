
import { Prisma } from "@prisma/client";
import { pendingBoardQuestions } from "@/lib/board-decisions";

import type {
  BoardActivityRecord,
  BoardListingCommuteRecord,
  BoardListingCommentRecord,
  BoardListingDecisionRecord,
  BoardListingRatingRecord,
  BoardListingRecord,
  BoardListingReviewRecord,
  BoardListingSourceRecord,
  BoardListingVerificationRecord,
  BoardListingVoteRecord,
  BoardPageData,
  SearchProfileData,
} from "@/lib/types";
import { getDemoComparisonCopy, isDemoModeEnabled } from "@/lib/demo-mode";
import {
  createBlankProfile,
  finalizeProfileState,
  generateComparison,
  encodeNotesPayload,
  getMissingFields,
  getProfileCompletion,
  mapProfileRow,
} from "@/lib/rental-logic";
import { estimateCommutes, getCommuteServiceMode } from "@/lib/commute-service";
import { prisma } from "@/lib/prisma";
import { trackEvent } from "@/lib/analytics";
import { analyzeListingForGroup } from "@/lib/listing-analysis";
import { loadChatReplyLinks } from "@/lib/chat-replies";
import { assertCommunityText, checkObjectionableText } from "@/lib/content-filter";
import { contentVisibility, filterVisibleChatMessages } from "@/lib/content-moderation";

import { listingImageStoragePath } from "@/lib/listing-image-urls";
import {
  listingSourceTrustWarning,
  sourceIsGloballyDiscoverable,
} from "@/lib/listing-source-policy";

import {
  addBoardEvent,
  COMMUNITY_RULES_MESSAGE,
  ensureStarterCatalog,
  formatListingLabel,
  groupByKey,
  json,
  mapBoardMemberRow,
  mapInvitationRow,
  mapListingRow,
  mapRoommateRow,
  parseJsonArray,
  recentlyDeletedCutoff,
  summarizeGroup,
  summarizeProfileChanges,
  toIso,
  touchBoard,
  updateProfile,
} from "@/lib/board-mappers";
import { buildDeckListings, getBrowseRequests, getCommuteAnchors, getSuggestedListings } from "@/lib/board-scoring";
import { ensureBoard } from "@/lib/board-members";

export { COMMUNITY_RULES_MESSAGE } from "@/lib/board-mappers";
export {
  getUserById,
  getUserByAuthId,
  updateUserProfile,
  updateBoardMetadataForUser,
  completeJoinedMemberSetup,
  updateLinkedMemberProfile,
  getRecentBoardsForUser,
  deleteBoardForUser,
  ensureBoard,
  createBoardInvitation,
  revokeBoardInvitation,
  removeBoardMember,
  leaveBoard,
  getInvitationByCode,
  acceptBoardInvitation,
  addRoommateToBoard,
  updateRoommateProfile,
  removeRoommateProfile,
} from "@/lib/board-members";
export {
  addListingToBoard,
  updateBoardListingStatus,
  moveBoardListingToRecentlyDeleted,
  restoreRecentlyDeletedBoardListing,
  clearRecentlyDeletedBoardListings,
  purgeExpiredRecentlyDeletedBoardListings,
  updateBoardListingWorkflow,
  attachBoardListingSource,
  verifyBoardListing,
  saveBoardListingReview,
  voteOnBoardListingDecision,
  updateBoardListingDetails,
  saveBoardListingVote,
  addBoardListingComment,
  saveBoardListingRatings,
} from "@/lib/board-listings";

export async function getBoardPageData(
  boardId: string,
  viewerUserId: string,
  options: { includeSuggestedListings?: boolean; includeCommutes?: boolean } = {
    includeSuggestedListings: false,
    includeCommutes: true,
  },
): Promise<BoardPageData | null> {
  const recentlyDeletedCutoffDate = recentlyDeletedCutoff();
  const demoMode = isDemoModeEnabled();
  if (demoMode && options.includeSuggestedListings === true) {
    await ensureStarterCatalog();
  }

  const board = await prisma.searchBoard.findFirst({
    where: {
      id: boardId,
      OR: [
        { members: { some: { userId: viewerUserId } } },
        { userId: viewerUserId },
      ],
    },
    include: {
      user: true,
      searchProfile: true,
      roommates: { orderBy: [{ createdAt: "asc" }, { name: "asc" }] },
      members: {
        orderBy: [{ role: "asc" }, { createdAt: "asc" }],
        include: { user: true },
      },
      invitations: {
        where: {
          status: "pending",
          OR: [
            { expiresAt: null },
            { expiresAt: { gt: new Date() } },
          ],
        },
        orderBy: { createdAt: "desc" },
      },
      chatMessages: { orderBy: { createdAt: "desc" }, take: 250 },
      boardListings: {
        where: {
          OR: [
            { deletedAt: null },
            { deletedAt: { gt: recentlyDeletedCutoffDate } },
          ],
        },
        orderBy: { updatedAt: "desc" },
        include: {
          listing: true,
          votes: { include: { roommate: true }, orderBy: { createdAt: "desc" } },
          comments: { include: { roommate: true }, orderBy: { createdAt: "desc" }, take: 100 },
          ratings: { include: { roommate: true }, orderBy: { updatedAt: "desc" } },
          sources: {
            include: {
              createdByRoommate: true,
              catalogSource: {
                include: {
                  _count: {
                    select: {
                      boardSources: true,
                      attestations: { where: { attestedAt: { not: null } } },
                      reports: true,
                    },
                  },
                },
              },
            },
            orderBy: { createdAt: "desc" },
            take: 50,
          },
          verifications: { include: { roommate: true }, orderBy: { createdAt: "desc" }, take: 50 },
          reviews: { include: { roommate: true }, orderBy: { updatedAt: "desc" } },
          decisions: {
            include: {
              votes: { include: { roommate: true }, orderBy: { updatedAt: "desc" } },
            },
            orderBy: { createdAt: "desc" },
            take: 50,
          },
        },
      },
      boardEvents: { orderBy: { createdAt: "desc" }, take: 18 },
    },
  });

  if (!board || !board.searchProfile) return null;

  // Pending questions must not expire when they fall outside the recent feed.
  const decisionEvents = await prisma.boardEvent.findMany({
    where: { boardId: board.id, eventType: { in: ["decision_opened", "decision_resolved"] } },
    select: { eventType: true, content: true, createdAt: true },
    orderBy: { createdAt: "desc" },
  });

  const profile = mapProfileRow({
    ...board.searchProfile,
    locations: board.searchProfile.locations,
    bedroomsFlexible: board.searchProfile.bedroomsFlexible,
    mustHaves: board.searchProfile.mustHaves,
    niceToHaves: board.searchProfile.niceToHaves,
    dealbreakers: board.searchProfile.dealbreakers,
    priorities: board.searchProfile.priorities,
    commuteTarget: board.searchProfile.commuteTarget,
    notes: board.searchProfile.notes,
    createdAt: toIso(board.searchProfile.createdAt),
    updatedAt: toIso(board.searchProfile.updatedAt),
  } as Record<string, unknown>);

  const roommates = board.roommates
    .map(mapRoommateRow);
  const householdRoommates = roommates.filter(
    (roommate) => roommate.roleLabel !== "commute point",
  );

  const members = board.members.map(mapBoardMemberRow);
  const requiredMemberIds = new Set(members.map((member) => member.userId));
  const requiredReviewMemberIds = new Set(householdRoommates
    .filter((roommate) => !roommate.linkedUserId || requiredMemberIds.has(roommate.linkedUserId))
    .map((roommate) => roommate.id));
  const invitations = board.invitations.map(mapInvitationRow);
  const groupSynthesis = summarizeGroup(householdRoommates, profile);
  const effectiveProfile: SearchProfileData = {
    ...profile,
    budgetMin: groupSynthesis.groupBudgetMin ?? undefined,
    budgetMax: groupSynthesis.groupBudgetMax ?? undefined,
    stretchBudget: groupSynthesis.groupStretchBudget ?? undefined,
    commuteTarget: groupSynthesis.commuteDestinations[0] ?? undefined,
  };

  const [blocks, reports] = await Promise.all([
    prisma.userBlock.findMany({
      where: { blockerUserId: viewerUserId },
      select: { blockedUserId: true },
    }),
    prisma.contentReport.findMany({
      where: { reporterUserId: viewerUserId, boardId: board.id },
      select: { messageId: true, contentKey: true },
    }),
  ]);
  const hidden = contentVisibility(blocks, reports);
  const blockedUserIds = new Set(blocks.map((block) => block.blockedUserId));
  const reportedMemberIds = new Set(
    reports.flatMap((report) => (
      report.contentKey?.startsWith("member:")
        ? [report.contentKey.slice("member:".length)]
        : []
    )),
  );
  const hiddenUserIds = new Set([...blockedUserIds, ...reportedMemberIds]);
  const hiddenAuthorNames = new Set<string>();
  for (const member of members) {
    if (hiddenUserIds.has(member.userId)) {
      hiddenAuthorNames.add(member.user.displayName);
    }
  }
  for (const roommate of roommates) {
    if (roommate.linkedUserId && hiddenUserIds.has(roommate.linkedUserId)) {
      hiddenAuthorNames.add(roommate.name);
      roommate.name = "Hidden member";
      roommate.commuteDestination = null;
      roommate.preferredNeighborhoods = [];
      roommate.mustHaves = [];
      roommate.dealbreakers = [];
      roommate.accessibilityNeeds = [];
      roommate.notes = null;
    }
  }
  for (const member of members) {
    if (hiddenUserIds.has(member.userId)) {
      member.user.displayName = "Hidden member";
      member.user.workAddress = null;
      member.user.secondaryWorkAddress = null;
    }
  }
  const orderedMessages = [...board.chatMessages].reverse();
  const visibleMessages = filterVisibleChatMessages(
    orderedMessages,
    hiddenUserIds,
    new Set(reports.flatMap((report) => report.messageId ? [report.messageId] : [])),
  );
  const visibleMessageIds = new Set(visibleMessages.map((message) => message.id));
  const replyLinks = await loadChatReplyLinks({
    boardId: board.id,
    messageIds: visibleMessages.map((message) => message.id),
    query: (args) => prisma.chatMessageReply.findMany(args),
    diagnostic: (event) => console.info(`[Homeboard][ChatReply] ${event}`),
  });
  const messages = visibleMessages.map((message) => {
    const replyToMessageId = replyLinks.get(message.id) ?? null;
    return {
      id: message.id,
      boardId: message.boardId,
      role: message.role,
      authorUserId: message.authorUserId,
      authorName: message.authorName,
      content: message.content,
      createdAt: message.createdAt.toISOString(),
      replyToMessageId: replyToMessageId && visibleMessageIds.has(replyToMessageId)
        ? replyToMessageId
        : null,
    };
  });

  const hiddenListingLabels = new Set<string>();
  const hiddenListingIds = new Set<string>();
  // Keep ledger and voting records while hiding the contributor's free text and photos.
  for (const entry of board.boardListings) {
    const listingHidden = hidden("listing", entry.id, entry.contentAuthorId);
    const photoHidden = listingHidden || hidden("photo", entry.id, entry.contentAuthorId);
    if (!listingHidden) {
      if (photoHidden) {
        entry.listing.images = null;
      } else if (entry.listing.images && hiddenUserIds.size > 0) {
        const filteredImages = parseJsonArray(entry.listing.images).filter((url) => {
          const storagePath = listingImageStoragePath(url);
          if (!storagePath) return true;
          const uploaderId = storagePath.split("/")[0];
          return !hiddenUserIds.has(uploaderId);
        });
        entry.listing.images = json(filteredImages);
      }
      continue;
    }
    hiddenListingIds.add(entry.id);
    hiddenListingLabels.add(formatListingLabel(entry.listing));
    if (entry.listing.address?.trim()) hiddenListingLabels.add(entry.listing.address.trim());
    entry.userNotes = null;
    entry.aiSummary = null;
    entry.aiTradeoffAnalysis = null;
    Object.assign(entry.listing, {
      address: "Hidden listing", unit: null, description: null, images: null,
      sourceUrl: null, neighborhood: null, amenities: null, fees: null,
      providerData: null, rawData: null,
    });
    entry.sources = [];
  }
  const mapBoardListing = (entry: (typeof board.boardListings)[number]): BoardListingRecord => ({
    id: entry.id,
    boardId: entry.boardId,
    listingId: entry.listingId,
    userStatus: entry.userStatus as BoardListingRecord["userStatus"],
    workflowStatus: entry.workflowStatus,
    contentAuthorId: entry.contentAuthorId,
    userNotes: entry.userNotes,
    aiSummary: entry.aiSummary,
    aiTradeoffAnalysis: entry.aiTradeoffAnalysis,
    aiRedFlags: parseJsonArray(entry.aiRedFlags),
    questionsToAsk: parseJsonArray(entry.questionsToAsk),
    deletedAt: entry.deletedAt?.toISOString() ?? null,
    createdAt: entry.createdAt.toISOString(),
    updatedAt: entry.updatedAt.toISOString(),
    listing: mapListingRow(entry.listing),
  });
  const boardListings = board.boardListings
    .filter((entry) => entry.deletedAt === null)
    .map(mapBoardListing);
  const recentlyDeletedBoardListings = board.boardListings
    .filter((entry) => entry.deletedAt !== null)
    .map(mapBoardListing);
  const activeBoardListingRows = board.boardListings.filter((entry) => entry.deletedAt === null);

  const voteRows: BoardListingVoteRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.votes
      .filter((vote) => !vote.roommate.linkedUserId || !hiddenUserIds.has(vote.roommate.linkedUserId))
      .map((vote) => ({
        id: vote.id,
        boardListingId: vote.boardListingId,
        roommateId: vote.roommateId,
        vote: vote.vote as BoardListingVoteRecord["vote"],
        note: hiddenListingIds.has(entry.id) ? null : vote.note,
        createdAt: vote.createdAt.toISOString(),
        roommate: {
          id: vote.roommate.id,
          name: vote.roommate.name,
          roleLabel: vote.roommate.roleLabel,
        },
      })),
  );

  const commentRows: BoardListingCommentRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.comments
      .filter((comment) => !hidden("comment", comment.id, comment.roommate.linkedUserId) && (!comment.roommate.linkedUserId || !hiddenUserIds.has(comment.roommate.linkedUserId)))
      .map((comment) => ({
        authorUserId: comment.roommate.linkedUserId,
        id: comment.id,
        boardListingId: comment.boardListingId,
        roommateId: comment.roommateId,
        content: comment.content,
        createdAt: comment.createdAt.toISOString(),
        roommate: {
          id: comment.roommate.id,
          name: comment.roommate.name,
          roleLabel: comment.roommate.roleLabel,
        },
      })),
  );

  const ratingRows: BoardListingRatingRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.ratings
      .filter((rating) => !rating.roommate.linkedUserId || !hiddenUserIds.has(rating.roommate.linkedUserId))
      .map((rating) => ({
        id: rating.id,
        boardListingId: rating.boardListingId,
        roommateId: rating.roommateId,
        ratings: Object.fromEntries(
          Object.entries(rating.ratings as Record<string, unknown>)
            .filter((entry): entry is [string, number] => typeof entry[1] === "number"),
        ),
        createdAt: rating.createdAt.toISOString(),
        updatedAt: rating.updatedAt.toISOString(),
        roommate: {
          id: rating.roommate.id,
          name: rating.roommate.name,
          roleLabel: rating.roommate.roleLabel,
          linkedUserId: rating.roommate.linkedUserId,
        },
      })),
  );

  const sourceRows: BoardListingSourceRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.sources
      .filter((source) => !source.createdByRoommate?.linkedUserId || !hiddenUserIds.has(source.createdByRoommate.linkedUserId))
      .map((source) => ({
      id: source.id,
      boardListingId: source.boardListingId,
      catalogSourceId: source.catalogSourceId,
      url: source.url,
      label: source.label,
      kind: source.kind,
      createdByRoommateId: source.createdByRoommateId,
      confirmedAt: source.confirmedAt?.toISOString() ?? null,
      createdAt: source.createdAt.toISOString(),
      createdByRoommate: source.createdByRoommate
        ? { id: source.createdByRoommate.id, name: source.createdByRoommate.name }
        : null,
      catalogSource: source.catalogSource
        ? {
            id: source.catalogSource.id,
            trustStatus: source.catalogSource.trustStatus,
            resolutionStatus: source.catalogSource.resolutionStatus,
            warning: listingSourceTrustWarning(source.catalogSource.trustStatus),
            boardCount: source.catalogSource._count.boardSources,
            confirmationCount: source.catalogSource._count.attestations,
            reportCount: source.catalogSource._count.reports,
            globallyDiscoverable: sourceIsGloballyDiscoverable(source.catalogSource.trustStatus),
          }
        : null,
    })),
  );

  const verificationRows: BoardListingVerificationRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.verifications
      .filter((verification) => !verification.roommate?.linkedUserId || !hiddenUserIds.has(verification.roommate.linkedUserId))
      .map((verification) => ({
      id: verification.id,
      boardListingId: verification.boardListingId,
      roommateId: verification.roommateId,
      status: verification.status,
      note: verification.note,
      createdAt: verification.createdAt.toISOString(),
      roommate: verification.roommate
        ? { id: verification.roommate.id, name: verification.roommate.name }
        : null,
    })),
  );

  const reviewRows: BoardListingReviewRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.reviews
      .filter((review) => !review.roommate.linkedUserId || !hiddenUserIds.has(review.roommate.linkedUserId))
      .map((review) => ({
      id: review.id,
      boardListingId: review.boardListingId,
      roommateId: review.roommateId,
      tourIntent: review.tourIntent,
      interiorAppeal: review.interiorAppeal,
      naturalLight: review.naturalLight,
      mainConcern: review.mainConcern,
      sourceViewedAt: review.sourceViewedAt?.toISOString() ?? null,
      createdAt: review.createdAt.toISOString(),
      updatedAt: review.updatedAt.toISOString(),
      roommate: {
        id: review.roommate.id,
        name: review.roommate.name,
        linkedUserId: review.roommate.linkedUserId,
      },
    })),
  );

  const decisionRows: BoardListingDecisionRecord[] = activeBoardListingRows.flatMap((entry) =>
    entry.decisions.map((decision) => ({
      id: decision.id,
      boardListingId: decision.boardListingId,
      type: decision.type,
      createdByRoommateId: decision.createdByRoommateId,
      createdAt: decision.createdAt.toISOString(),
      closedAt: decision.closedAt?.toISOString() ?? null,
      votes: decision.votes
        .filter((vote) => !vote.roommate.linkedUserId || !hiddenUserIds.has(vote.roommate.linkedUserId))
        .map((vote) => ({
        id: vote.id,
        roommateId: vote.roommateId,
        choice: vote.choice,
        createdAt: vote.createdAt.toISOString(),
        updatedAt: vote.updatedAt.toISOString(),
        roommate: {
          id: vote.roommate.id,
          name: vote.roommate.name,
          linkedUserId: vote.roommate.linkedUserId,
        },
      })),
    })),
  );

  const activity: BoardActivityRecord[] = board.boardEvents
    .filter((event) => {
      if (["chat_message", "listing_comment_added", "group_expense_added", "board_update"].includes(event.eventType)) {
        return false;
      }
      if (hiddenAuthorNames.has(event.actorName)) return false;
      for (const name of hiddenAuthorNames) {
        if (name && event.content.includes(name)) return false;
      }
      for (const label of hiddenListingLabels) {
        if (label && event.content.includes(label)) return false;
      }
      return true;
    })
    .map((event) => ({
    id: event.id,
    boardId: event.boardId,
    actorType: event.actorType as BoardActivityRecord["actorType"],
    actorName: event.actorName,
    eventType: event.eventType,
    content: event.content,
    createdAt: event.createdAt.toISOString(),
  }));

  const suggestedListings =
    options.includeSuggestedListings === true
      ? await getSuggestedListings(
          effectiveProfile,
          [...boardListings, ...recentlyDeletedBoardListings],
          householdRoommates,
          options.includeCommutes !== false,
        )
      : [];
  const commuteAnchors = getCommuteAnchors(roommates);
  const savedListingCommutesRaw = isDemoModeEnabled() || options.includeCommutes === false
    ? boardListings.map((entry) => ({
        listingId: entry.id,
        bestDurationMinutes: null,
        bestDistanceMiles: null,
        bestOriginLabel: null,
        evaluatedAnchors: [] as string[],
        routes: commuteAnchors.map((anchor) => ({
          originLabel: anchor.label,
          durationMinutes: null,
          distanceMiles: null,
        })),
      }))
    : await estimateCommutes({
        anchors: commuteAnchors,
        listings: boardListings.map((entry) => ({
          listingId: entry.id,
          address: entry.listing.address,
          city: entry.listing.city,
          neighborhood: entry.listing.neighborhood,
        })),
      });
  const boardListingCommutesByBoardListingId = savedListingCommutesRaw.reduce<Record<string, BoardListingCommuteRecord>>(
    (accumulator, entry) => {
      accumulator[entry.listingId] = {
        boardListingId: entry.listingId,
        bestDurationMinutes: entry.bestDurationMinutes,
        bestDistanceMiles: entry.bestDistanceMiles,
        bestOriginLabel: entry.bestOriginLabel,
        evaluatedAnchors: entry.evaluatedAnchors,
        routes: entry.routes,
      };
      return accumulator;
    },
    {},
  );
  const listingSourcesByBoardListingId = groupByKey(sourceRows, "boardListingId");
  const listingVerificationsByBoardListingId = groupByKey(verificationRows, "boardListingId");
  const listingReviewsByBoardListingId = groupByKey(reviewRows, "boardListingId");
  const listingDecisionsByBoardListingId = groupByKey(decisionRows, "boardListingId");
  const listingAnalysisByBoardListingId = Object.fromEntries(
    boardListings.map((entry) => {
      const sources = listingSourcesByBoardListingId[entry.id] ?? [];
      const verifications = listingVerificationsByBoardListingId[entry.id] ?? [];
      return [
        entry.id,
        analyzeListingForGroup({
          listing: entry.listing,
          members: householdRoommates,
          routes: boardListingCommutesByBoardListingId[entry.id]?.routes ?? [],
          reviews: listingReviewsByBoardListingId[entry.id] ?? [],
          requiredReviewMemberIds,
          sourceConfirmed: sources.some((source) => source.confirmedAt !== null),
          latestVerification: verifications[0]?.status ?? "unverified",
        }),
      ];
    }),
  );
  const browseRequests = getBrowseRequests(messages);
  const currentBrowseRequest = browseRequests.at(-1) ?? null;
  const commuteMode = getCommuteServiceMode(demoMode);

  return {
    isDemoMode: demoMode,
    commuteMode,
    board: {
      id: board.id,
      userId: board.userId,
      title: board.title,
      name: board.title,
      city: profile.city,
      createdByProfileId: profile.id,
      members,
      listings: boardListings.map((entry) => entry.listing),
      groupProfile: groupSynthesis,
      createdAt: board.createdAt.toISOString(),
      updatedAt: board.updatedAt.toISOString(),
    },
    profile,
    roommates,
    members,
    invitations,
    groupSynthesis,
    activity,
    pendingDecisionQuestions: pendingBoardQuestions(decisionEvents),
    messages,
    boardListings,
    recentlyDeletedBoardListings,
    boardListingCommutesByBoardListingId,
    listingVotesByBoardListingId: groupByKey(voteRows, "boardListingId"),
    listingCommentsByBoardListingId: groupByKey(commentRows, "boardListingId"),
    listingRatingsByBoardListingId: groupByKey(ratingRows, "boardListingId"),
    listingSourcesByBoardListingId,
    listingVerificationsByBoardListingId,
    listingReviewsByBoardListingId,
    listingDecisionsByBoardListingId,
    listingAnalysisByBoardListingId,
    suggestedListings,
    currentDeckListings: buildDeckListings(suggestedListings, browseRequests),
    currentBrowseRequest,
    comparison: demoMode
      ? getDemoComparisonCopy(effectiveProfile) ?? generateComparison(effectiveProfile, boardListings)
      : generateComparison(effectiveProfile, boardListings),
    missingFields: getMissingFields(effectiveProfile),
    completion: getProfileCompletion(effectiveProfile),
  };
}


export async function createBoardAndReturnId(input: {
  title?: string;
  userId: string;
  authorName: string;
  creationRequestId?: string;
  profileSeed?: Partial<SearchProfileData>;
  initialAssistantMessage?: string;
}) {
  const title = input.title?.trim() || "New workspace";
  assertCommunityText(title);
  const blankProfile = createBlankProfile("temp");
  const seededProfile = finalizeProfileState({ ...blankProfile, ...(input.profileSeed ?? {}) });
  assertCommunityText(
    seededProfile.name,
    seededProfile.city,
    seededProfile.commuteTarget,
    seededProfile.notes,
    ...seededProfile.locations,
    ...seededProfile.neighborhoods,
    ...seededProfile.mustHaves,
    ...seededProfile.niceToHaves,
    ...seededProfile.dealbreakers,
  );

  await prisma.user.update({
    where: { id: input.userId },
    data: {
      workAddress:
        seededProfile.commuteAccess === "remote" || seededProfile.commuteAccess === "skip"
          ? null
          : seededProfile.commuteTarget?.trim() || null,
    },
  });

  if (input.creationRequestId) {
    const existing = await prisma.searchBoard.findUnique({
      where: { creationRequestId: input.creationRequestId },
      select: { id: true, userId: true },
    });
    if (existing) {
      if (existing.userId !== input.userId) {
        throw new Error("This board creation request belongs to another account.");
      }
      return existing.id;
    }
  }

  let board: { id: string; title: string };
  try {
    board = await prisma.searchBoard.create({
      data: {
        userId: input.userId,
        creationRequestId: input.creationRequestId,
        title,
        searchProfile: {
          create: {
            intent: seededProfile.intent,
            propertyType: seededProfile.propertyType,
            locations: json(seededProfile.locations),
            budgetMin: seededProfile.budgetMin,
            budgetMax: seededProfile.budgetMax,
            bedroomsPreferred: seededProfile.bedroomsPreferred,
            bedroomsFlexible: json(seededProfile.bedroomsFlexible),
            moveInTimeframe: seededProfile.moveInTimeframe,
            mustHaves: json(seededProfile.mustHaves),
            niceToHaves: json(seededProfile.niceToHaves),
            dealbreakers: json(seededProfile.dealbreakers),
            priorities: json(seededProfile.priorities),
            petsRequired: seededProfile.petsRequired,
            parkingRequired: seededProfile.parkingRequired,
            laundryRequired: seededProfile.laundryRequired,
            commuteTarget: seededProfile.commuteTarget,
            notes: encodeNotesPayload(seededProfile),
          },
        },
        boardEvents: {
          create: {
            actorType: "system",
            actorName: "System",
            eventType: "board_created",
            content: `${input.authorName} created this shared workspace.`,
          },
        },
        members: {
          create: {
            userId: input.userId,
            role: "owner",
          },
        },
        roommates: {
          create: {
            linkedUserId: input.userId,
            name: input.authorName,
            roleLabel: "workspace owner",
            budgetMin: seededProfile.budgetMin,
            budgetMax: seededProfile.budgetMax,
            stretchBudget: seededProfile.stretchBudget,
            commuteDestination: seededProfile.commuteTarget,
            commuteAccess: seededProfile.commuteAccess ?? null,
            preferredCommuteMinutes: seededProfile.minCommuteMinutes,
            maxCommuteMinutes: seededProfile.maxCommuteMinutes,
            commutePriority: "medium",
            neighborhoodPriority: "medium",
            spacePriority: "medium",
            privacyPriority: "medium",
            preferredNeighborhoods: json([]),
            mustHaves: json([]),
            dealbreakers: json([]),
            notes: null,
          },
        },
      },
      select: { id: true, title: true },
    });
  } catch (error) {
    if (input.creationRequestId
      && error instanceof Prisma.PrismaClientKnownRequestError
      && error.code === "P2002") {
      const existing = await prisma.searchBoard.findUnique({
        where: { creationRequestId: input.creationRequestId },
        select: { id: true, userId: true },
      });
      if (existing?.userId === input.userId) {
        return existing.id;
      }
    }
    throw error;
  }

  await trackEvent("board_created", {
    boardId: board.id,
    userId: input.userId,
    title: board.title,
  });

  return board.id;
}

export async function saveBoardProfile(boardId: string, actingUserId: string, nextProfile: SearchProfileData) {
  const boardData = await getBoardPageData(boardId, actingUserId, { includeSuggestedListings: true });
  if (!boardData) {
    throw new Error("Workspace not found.");
  }

  const finalizedProfile = finalizeProfileState({
    ...boardData.profile,
    ...nextProfile,
    id: boardData.profile.id,
    boardId: boardData.profile.boardId,
    name: nextProfile.name || boardData.profile.name,
    email: nextProfile.email || boardData.profile.email,
    city: nextProfile.city || boardData.profile.city,
    locations: nextProfile.city
      ? [nextProfile.city]
      : (nextProfile.locations.length > 0 ? nextProfile.locations : boardData.profile.locations),
    updatedAt: new Date().toISOString(),
  });
  assertCommunityText(
    finalizedProfile.name,
    finalizedProfile.city,
    finalizedProfile.commuteTarget,
    finalizedProfile.notes,
    ...finalizedProfile.locations,
    ...finalizedProfile.neighborhoods,
    ...finalizedProfile.mustHaves,
    ...finalizedProfile.niceToHaves,
    ...finalizedProfile.dealbreakers,
  );

  await updateProfile(finalizedProfile);

  await prisma.roommateProfile.updateMany({
    where: { boardId, linkedUserId: actingUserId },
    data: {
      commuteDestination: finalizedProfile.commuteTarget ?? null,
      commuteAccess: finalizedProfile.commuteAccess ?? null,
      preferredCommuteMinutes: finalizedProfile.minCommuteMinutes ?? null,
      maxCommuteMinutes: finalizedProfile.maxCommuteMinutes ?? null,
    },
  });

  await prisma.user.update({
    where: { id: actingUserId },
    data: {
      workAddress:
        finalizedProfile.commuteAccess === "remote" || finalizedProfile.commuteAccess === "skip"
          ? null
          : finalizedProfile.commuteTarget?.trim() || null,
    },
  });

  const changedFields = summarizeProfileChanges(boardData.profile, finalizedProfile);
  if (changedFields.length > 0) {
    await addBoardEvent(
      boardId,
      "system",
      "System",
      "profile_updated",
      `Board brief updated: ${changedFields.join(", ")}.`,
    );
  }

  await touchBoard(boardId);
  return finalizedProfile;
}

export async function sendChat(
  boardId: string,
  content: string,
  author: { userId: string; authorName: string },
  options?: { messageId?: string },
) {
  if (!(await ensureBoard(boardId, author.userId))) throw new Error("Workspace not found.");
  const message = content.trim();
  if (!message || message.length > 4_000) throw new Error("Message must be between 1 and 4,000 characters.");
  if (checkObjectionableText(message).isObjectionable) throw new Error(COMMUNITY_RULES_MESSAGE);
  const created = await prisma.chatMessage.create({
    data: {
      ...(options?.messageId ? { id: options.messageId } : {}),
      boardId,
      role: "user",
      authorUserId: author.userId,
      authorName: author.authorName,
      content: message,
    },
  });
  await addBoardEvent(boardId, "roommate", author.authorName, "chat_message", "A new group message was posted.");
  await touchBoard(boardId);
  return created;
}

export async function renameBoard(boardId: string, actorUserId: string, title: string) {
  const cleanedTitle = title.trim();
  if (!cleanedTitle) throw new Error("Board title is required.");
  assertCommunityText(cleanedTitle);
  const board = await ensureBoard(boardId, actorUserId);
  if (!board) throw new Error("Workspace not found.");
  await prisma.searchBoard.update({ where: { id: boardId }, data: { title: cleanedTitle } });
  const actor = await prisma.user.findUnique({ where: { id: actorUserId }, select: { displayName: true } });
  await addBoardEvent(boardId, "roommate", actor?.displayName || "A member", "board_renamed", `Renamed the workspace to ${cleanedTitle}.`);
  await touchBoard(boardId);
}

export async function addManualBoardUpdate(
  boardId: string,
  actor: { userId: string; authorName: string },
  content: string,
  options?: { messageId?: string },
) {
  const message = content.trim();
  if (!message) throw new Error("Update cannot be empty.");
  assertCommunityText(message);

  const [created] = await prisma.$transaction([
    prisma.chatMessage.create({
      data: {
        ...(options?.messageId ? { id: options.messageId } : {}),
        boardId,
        role: "user",
        authorUserId: actor.userId,
        authorName: actor.authorName,
        content: message,
      },
    }),
    prisma.boardEvent.create({
      data: {
        boardId,
        actorType: "roommate",
        actorName: actor.authorName,
        eventType: "board_update",
        content: "A board update was posted.",
      },
    }),
    prisma.searchBoard.update({
      where: { id: boardId },
      data: { updatedAt: new Date() },
    }),
  ]);
  return created;
}

export async function addBoardDecision(boardId: string, actorName: string, question: string) {
  const text = question.trim();
  if (!text) throw new Error("Decision cannot be empty.");
  assertCommunityText(text);
  await addBoardEvent(boardId, "roommate", actorName, "decision_opened", text);
  await touchBoard(boardId);
}

export async function resolveBoardDecision(boardId: string, actorName: string, question: string, resolution?: string) {
  const text = question.trim();
  if (!text) throw new Error("Decision cannot be empty.");
  const result = resolution?.trim();
  assertCommunityText(text, result);
  await addBoardEvent(
    boardId,
    "roommate",
    actorName,
    "decision_resolved",
    result ? `${text} || ${result}` : text,
  );
  await touchBoard(boardId);
}


export async function updateBoardProfileForUser(
  boardId: string,
  userId: string,
  input: {
    name?: string;
    city?: string;
    moveInDate?: string;
    budgetMin?: number | null;
    budgetMax?: number | null;
    stretchBudget?: number | null;
    groupSize?: number | null;
    hasRoommates?: boolean | null;
    commuteTarget?: string;
    commuteAccess?: SearchProfileData["commuteAccess"];
    maxCommuteMinutes?: number | null;
    neighborhoods?: string[];
    mustHaves?: string[];
    niceToHaves?: string[];
    dealbreakers?: string[];
    priorities?: string[];
    pets?: boolean | null;
    parking?: boolean | null;
    rentalReadiness?: SearchProfileData["rentalReadiness"];
  },
) {
  const board = await ensureBoard(boardId, userId);
  if (!board) {
    throw new Error("Workspace not found.");
  }

  const data = await getBoardPageData(boardId, userId, { includeSuggestedListings: true });
  if (!data) {
    throw new Error("Shared brief not found.");
  }
  const previousProfile = data.profile;

  assertCommunityText(
    input.name,
    input.city,
    input.commuteTarget,
    ...(input.neighborhoods ?? []),
    ...(input.mustHaves ?? []),
    ...(input.niceToHaves ?? []),
    ...(input.dealbreakers ?? []),
  );

  const nextProfile = finalizeProfileState({
    ...data.profile,
    name: input.name?.trim() || data.profile.name,
    city: input.city?.trim() || undefined,
    locations: input.city?.trim() ? [input.city.trim()] : data.profile.locations,
    moveInDate: input.moveInDate?.trim() || undefined,
    moveInTimeframe: input.moveInDate?.trim() || null,
    budgetMin: input.budgetMin ?? undefined,
    budgetMax: input.budgetMax ?? undefined,
    stretchBudget: input.stretchBudget ?? undefined,
    groupSize: input.groupSize ?? undefined,
    hasRoommates: input.hasRoommates ?? undefined,
    commuteTarget: input.commuteTarget?.trim() || undefined,
    commuteAccess: input.commuteAccess ?? data.profile.commuteAccess,
    maxCommuteMinutes: input.maxCommuteMinutes ?? undefined,
    neighborhoods: input.neighborhoods ?? [],
    mustHaves: input.mustHaves ?? [],
    niceToHaves: input.niceToHaves ?? [],
    dealbreakers: input.dealbreakers ?? [],
    priorities: input.priorities ?? [],
    pets: input.pets ?? undefined,
    parking: input.parking ?? undefined,
    petsRequired: input.pets ?? null,
    parkingRequired: input.parking ?? null,
    rentalReadiness: input.rentalReadiness ?? data.profile.rentalReadiness,
  });

  await updateProfile(nextProfile);
  const changedFields = summarizeProfileChanges(previousProfile, nextProfile);
  if (changedFields.length > 0) {
    await addBoardEvent(
      boardId,
      "system",
      "System",
      "profile_updated",
      `The shared brief was updated manually${changedFields.length > 0 ? ` across ${changedFields.slice(0, 4).join(", ")}` : ""}.`,
    );
  }
  await touchBoard(boardId);
}


export async function confirmBoardProfileForUser(boardId: string, userId: string) {
  const board = await ensureBoard(boardId, userId);
  if (!board) {
    throw new Error("Workspace not found.");
  }

  const data = await getBoardPageData(boardId, userId, { includeSuggestedListings: true });
  if (!data) {
    throw new Error("Shared brief not found.");
  }

  const nextProfile = finalizeProfileState(data.profile, "confirmed");
  await updateProfile(nextProfile);
  await addBoardEvent(
    boardId,
    "system",
    "System",
    "profile_confirmed",
    "The shared brief was confirmed and is ready to drive shared matching.",
  );
  await touchBoard(boardId);
  await trackEvent("profile_completed", {
    boardId,
    userId,
    completionStatus: nextProfile.completionStatus,
  });
}


export async function saveSuggestedListingToBoard(
  boardId: string,
  listingId: string,
  status: BoardListingRecord["userStatus"],
  actorUserId: string,
) {
  const boardData = await getBoardPageData(boardId, actorUserId, {
    includeSuggestedListings: true,
    includeCommutes: false,
  });
  if (!boardData) throw new Error("Workspace not found.");

  let board = await prisma.boardListing.findFirst({ where: { boardId, listingId } });
  if (board?.deletedAt && board.deletedAt <= recentlyDeletedCutoff()) {
    await prisma.boardListing.delete({ where: { id: board.id } });
    board = null;
  }
  if (board) {
    await prisma.boardListing.update({
      where: { id: board.id },
      data: { userStatus: status, deletedAt: null },
    });
    const existingListing = await prisma.listing.findUnique({ where: { id: listingId } });
    await addBoardEvent(
      boardId,
      "system",
      "System",
      "listing_resurfaced",
      `${formatListingLabel(existingListing ?? {})} was updated to ${status} from the match deck.`,
    );
    await touchBoard(boardId);
    return;
  }

  const listing = boardData.suggestedListings.find((entry) => entry.listing.id === listingId);
  if (!listing) throw new Error("Listing is not available in this workspace.");
  const analysis = listing
    ? {
        aiSummary: listing.fitReason,
        aiTradeoffAnalysis: listing.tradeoffSummary,
        aiRedFlags: json(["Compare bedroom sizes to decide a fair rent split across roommates."]),
        questionsToAsk: json(["Can you confirm the total move-in cost and exact availability date?"]),
      }
    : {
        aiSummary: "Saved from the match deck.",
        aiTradeoffAnalysis: "Keep this on the board long enough to compare it against the cleaner practical options.",
        aiRedFlags: json([]),
        questionsToAsk: json([]),
      };

  await prisma.boardListing.create({
    data: {
      boardId,
      listingId,
      userStatus: status,
      ...analysis,
    },
  });
  const listingRow = await prisma.listing.findUnique({ where: { id: listingId } });
  await addBoardEvent(
    boardId,
    "system",
    "System",
    "listing_saved_from_deck",
    `${formatListingLabel(listingRow ?? {})} was saved from the match deck as ${status}.`,
  );
  await touchBoard(boardId);
}

