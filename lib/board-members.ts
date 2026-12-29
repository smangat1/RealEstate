

import type {
  RoommateRecord,
  SearchBoardSummary,
} from "@/lib/types";
import {
  mapProfileRow,
} from "@/lib/rental-logic";
import { prisma } from "@/lib/prisma";
import { trackEvent } from "@/lib/analytics";
import { assertCommunityText } from "@/lib/content-filter";
import { DEMO_BOARD_TITLE, DEMO_OWNER_EMAIL } from "@/lib/demo-roommate-seed";


import {
  addBoardEvent,
  createInviteCode,
  DEMO_BOARD_INVITE_CODE,
  invitationIsExpired,
  json,
  mapInvitationRow,
  mapUserRow,
  parseJsonArray,
  touchBoard,
} from "@/lib/board-mappers";

export async function getUserById(userId: string) {
  const row = await prisma.user.findUnique({ where: { id: userId } });
  return row ? mapUserRow(row) : null;
}

export async function getUserByAuthId(authUserId: string) {
  const row = await prisma.user.findUnique({ where: { authUserId } });
  return row ? mapUserRow(row) : null;
}

export async function updateUserProfile(userId: string, input: { displayName: string; workAddress?: string; secondaryWorkAddress?: string }) {
  await prisma.user.update({
    where: { id: userId },
    data: {
      displayName: input.displayName.trim() || "Board member",
      workAddress: input.workAddress?.trim() || null,
      secondaryWorkAddress: input.secondaryWorkAddress?.trim() || null,
    },
  });
}

export async function updateBoardMetadataForUser(
  boardId: string,
  userId: string,
  input: {
    title?: string;
  },
) {
  const board = await prisma.searchBoard.findFirst({
    where: {
      id: boardId,
      userId,
    },
  });

  if (!board) {
    throw new Error("Only the workspace owner can update workspace details.");
  }

  const nextTitle = input.title?.trim() || board.title;
  assertCommunityText(nextTitle);
  if (nextTitle !== board.title) {
    await prisma.searchBoard.update({
      where: { id: boardId },
      data: { title: nextTitle },
    });

    await addBoardEvent(
      boardId,
      "system",
      "System",
      "board_renamed",
      `The workspace was renamed from "${board.title}" to "${nextTitle}".`,
    );
  }

  await touchBoard(boardId);
}

export async function completeJoinedMemberSetup(
  boardId: string,
  userId: string,
  input: {
    workAddress?: string;
    budgetMin?: string;
    idealBudget?: string;
    budgetMax?: string;
    stretchBudget?: string;
    commuteDestination?: string;
    preferredCommuteMinutes?: string;
    maxCommuteMinutes?: string;
    preferredNeighborhoods?: string;
    mustHaves?: string;
    dealbreakers?: string;
    petsRequired?: string;
    accessibilityNeeds?: string;
    notes?: string;
  },
) {
  const board = await ensureBoard(boardId, userId);
  if (!board) {
    throw new Error("Workspace not found.");
  }

  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) {
    throw new Error("Account not found.");
  }

  await prisma.user.update({
    where: { id: userId },
    data: {
      workAddress: input.workAddress?.trim() || null,
    },
  });

  const roommate = await prisma.roommateProfile.findFirst({
    where: { boardId, linkedUserId: userId },
  });

  if (!roommate) {
    throw new Error("Member profile not found.");
  }

  await updateRoommateProfile(roommate.id, {
    budgetMin: input.budgetMin,
    idealBudget: input.idealBudget,
    budgetMax: input.budgetMax,
    stretchBudget: input.stretchBudget,
    commuteDestination: input.commuteDestination || input.workAddress,
    preferredCommuteMinutes: input.preferredCommuteMinutes,
    maxCommuteMinutes: input.maxCommuteMinutes,
    preferredNeighborhoods: input.preferredNeighborhoods,
    mustHaves: input.mustHaves,
    dealbreakers: input.dealbreakers,
    petsRequired: input.petsRequired,
    accessibilityNeeds: input.accessibilityNeeds,
    notes: input.notes,
    commutePriority: roommate.commutePriority,
    neighborhoodPriority: roommate.neighborhoodPriority,
    spacePriority: roommate.spacePriority,
    privacyPriority: roommate.privacyPriority,
  });

  await addBoardEvent(
    boardId,
    "system",
    "System",
    "member_setup_completed",
    `${user.displayName} added their member setup details.`,
  );
  await touchBoard(boardId);
}

export async function updateLinkedMemberProfile(
  boardId: string,
  userId: string,
  input: {
    workAddress?: string;
    budgetMin?: string;
    idealBudget?: string;
    budgetMax?: string;
    stretchBudget?: string;
    commuteDestination?: string;
    preferredCommuteMinutes?: string;
    maxCommuteMinutes?: string;
    preferredNeighborhoods?: string;
    mustHaves?: string;
    dealbreakers?: string;
    petsRequired?: string;
    accessibilityNeeds?: string;
    notes?: string;
    commutePriority?: string;
    neighborhoodPriority?: string;
    spacePriority?: string;
    privacyPriority?: string;
  },
) {
  const board = await ensureBoard(boardId, userId);
  if (!board) {
    throw new Error("Workspace not found.");
  }

  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) {
    throw new Error("Account not found.");
  }

  await prisma.user.update({
    where: { id: userId },
    data: {
      workAddress: input.workAddress?.trim() || null,
    },
  });

  const roommate = await prisma.roommateProfile.findFirst({
    where: { boardId, linkedUserId: userId },
  });

  if (!roommate) {
    throw new Error("Member profile not found.");
  }

  await updateRoommateProfile(roommate.id, {
    budgetMin: input.budgetMin,
    idealBudget: input.idealBudget,
    budgetMax: input.budgetMax,
    stretchBudget: input.stretchBudget,
    commuteDestination: input.commuteDestination || input.workAddress,
    preferredCommuteMinutes: input.preferredCommuteMinutes,
    maxCommuteMinutes: input.maxCommuteMinutes,
    preferredNeighborhoods: input.preferredNeighborhoods,
    mustHaves: input.mustHaves,
    dealbreakers: input.dealbreakers,
    petsRequired: input.petsRequired,
    accessibilityNeeds: input.accessibilityNeeds,
    notes: input.notes,
    commutePriority: input.commutePriority || roommate.commutePriority,
    neighborhoodPriority: input.neighborhoodPriority || roommate.neighborhoodPriority,
    spacePriority: input.spacePriority || roommate.spacePriority,
    privacyPriority: input.privacyPriority || roommate.privacyPriority,
  });

  await addBoardEvent(
    boardId,
    "roommate",
    user.displayName,
    "member_preferences_updated",
    `${user.displayName} updated their collaborator preferences and commute tradeoffs.`,
  );
  await touchBoard(boardId);
}

export async function getRecentBoardsForUser(userId: string, limit = 8): Promise<SearchBoardSummary[]> {
  return (
    await prisma.searchBoard.findMany({
      where: { members: { some: { userId } } },
      orderBy: { updatedAt: "desc" },
      take: limit,
      include: { searchProfile: true },
    })
  ).map((board) => ({
    id: board.id,
    userId: board.userId,
    title: board.title,
    name: board.title,
    city: board.searchProfile ? mapProfileRow({
      ...board.searchProfile,
      id: board.searchProfile.id,
      boardId: board.searchProfile.boardId,
      createdAt: board.searchProfile.createdAt.toISOString(),
      updatedAt: board.searchProfile.updatedAt.toISOString(),
    }).city : undefined,
    createdAt: board.createdAt.toISOString(),
    updatedAt: board.updatedAt.toISOString(),
  }));
}

export async function deleteBoardForUser(boardId: string, userId: string) {
  const board = await prisma.searchBoard.findFirst({
    where: {
      id: boardId,
      userId,
    },
  });

  if (!board) {
    throw new Error("Only the workspace owner can delete this workspace.");
  }

  await prisma.searchBoard.delete({
    where: { id: boardId },
  });
}

export async function ensureBoard(boardId: string, userId: string) {
  const board = await prisma.searchBoard.findFirst({
    where: {
      id: boardId,
      OR: [
        { members: { some: { userId } } },
        { userId },
      ],
    },
  });
  return board
    ? {
        id: board.id,
        userId: board.userId,
        title: board.title,
        createdAt: board.createdAt.toISOString(),
        updatedAt: board.updatedAt.toISOString(),
      }
    : null;
}

export async function createBoardInvitation(
  boardId: string,
  invitedByUserId: string,
) {
  const expiresAt = new Date(Date.now() + 1000 * 60 * 60 * 24 * 14);

  const board = await prisma.searchBoard.findFirst({
    where: { id: boardId, userId: invitedByUserId },
    include: { user: { select: { email: true, isDemoAccount: true } } },
  });
  if (!board) throw new Error("Only the workspace owner can create invite links.");
  if (
    board.title === DEMO_BOARD_TITLE
    || board.user.isDemoAccount
    || board.user.email?.toLowerCase() === DEMO_OWNER_EMAIL
  ) {
    throw new Error("Invitations cannot be modified for the shared review board.");
  }

  const invitation = await prisma.$transaction(async (transaction) => {
    // Updating the parent row takes a board-level write lock. Concurrent link
    // rotations therefore serialize: the later one revokes the earlier one's
    // pending link before creating its replacement.
    await transaction.searchBoard.update({
      where: { id: boardId },
      data: { updatedAt: new Date() },
    });
    await transaction.boardInvitation.updateMany({
      where: { boardId, status: "pending" },
      data: { status: "revoked" },
    });

    return transaction.boardInvitation.create({
      data: {
        boardId,
        invitedByUserId,
        email: null,
        inviteCode: createInviteCode(),
        expiresAt,
      },
    });
  });

  await addBoardEvent(
    boardId,
    "system",
    "System",
    "invitation_created",
    "A new single-use roommate invitation link was created.",
  );
  await trackEvent("invite_created", {
    boardId,
    invitedByUserId,
    invitationId: invitation.id,
  });
  await touchBoard(boardId);
  return mapInvitationRow(invitation);
}

export async function revokeBoardInvitation(invitationId: string, actingUserId: string) {
  const invitation = await prisma.boardInvitation.findUnique({
    where: { id: invitationId },
    include: { board: true },
  });

  if (!invitation) {
    throw new Error("Invite not found or no longer available.");
  }

  if (invitation.board.userId !== actingUserId) {
    throw new Error("Only the workspace owner can revoke invites.");
  }

  if (invitation.status !== "pending") {
    throw new Error("Only pending invites can be canceled.");
  }

  await prisma.boardInvitation.update({
    where: { id: invitationId },
    data: { status: "revoked" },
  });

  await addBoardEvent(
    invitation.boardId,
    "system",
    "System",
    "invitation_revoked",
    "Shareable roommate invitation revoked.",
  );
  await trackEvent("invite_revoked", {
    boardId: invitation.boardId,
    invitationId: invitation.id,
    actingUserId,
  });
  await touchBoard(invitation.boardId);
  return invitation.boardId;
}

export async function removeBoardMember(boardId: string, actingUserId: string, memberUserId: string) {
  const board = await prisma.searchBoard.findUnique({
    where: { id: boardId },
    include: {
      members: {
        include: {
          user: true,
        },
      },
    },
  });

  if (!board) {
    throw new Error("Workspace not found.");
  }

  if (board.userId !== actingUserId) {
    throw new Error("Only the workspace owner can remove members.");
  }

  if (memberUserId === board.userId) {
    throw new Error("The workspace owner cannot be removed.");
  }

  const member = board.members.find((entry) => entry.userId === memberUserId);
  if (!member) {
    throw new Error("Collaborator not found.");
  }

  await prisma.boardMember.delete({
    where: { boardId_userId: { boardId, userId: memberUserId } },
  });

  await prisma.roommateProfile.deleteMany({
    where: {
      boardId,
      linkedUserId: memberUserId,
    },
  });

  await addBoardEvent(
    boardId,
    "system",
    "System",
    "member_removed",
    `${member.user.displayName} was removed from the workspace.`,
  );
  await touchBoard(boardId);
}

export async function leaveBoard(boardId: string, userId: string) {
  const board = await prisma.searchBoard.findUnique({
    where: { id: boardId },
    include: {
      members: {
        include: {
          user: true,
        },
      },
    },
  });

  if (!board) {
    throw new Error("Workspace not found.");
  }

  if (board.userId === userId) {
    throw new Error("The workspace owner cannot leave their own workspace.");
  }

  const member = board.members.find((entry) => entry.userId === userId);
  if (!member) {
    throw new Error("You are not a member of this workspace.");
  }

  await prisma.boardMember.delete({
    where: { boardId_userId: { boardId, userId } },
  });

  await prisma.roommateProfile.deleteMany({
    where: {
      boardId,
      linkedUserId: userId,
    },
  });

  await addBoardEvent(
    boardId,
    "system",
    "System",
    "member_left",
    `${member.user.displayName} left the workspace.`,
  );
  await touchBoard(boardId);
}

export async function getInvitationByCode(inviteCode: string) {
  const invitation = await prisma.boardInvitation.findUnique({
    where: { inviteCode },
    include: {
      board: true,
      invitedByUser: true,
    },
  });

  if (!invitation) return null;
  const wasExpired = invitationIsExpired(invitation);

  if (wasExpired) {
    await prisma.boardInvitation.update({
      where: { id: invitation.id },
      data: { status: "revoked" },
    });
    invitation.status = "revoked";
  }

  return {
    invitation: mapInvitationRow(invitation),
    board: {
      id: invitation.board.id,
      userId: invitation.board.userId,
      title: invitation.board.title,
      createdAt: invitation.board.createdAt.toISOString(),
      updatedAt: invitation.board.updatedAt.toISOString(),
    },
    invitedBy: mapUserRow(invitation.invitedByUser),
    wasExpired,
  };
}

export async function acceptBoardInvitation(inviteCode: string, userId: string) {
  const invitation = await prisma.boardInvitation.findUnique({ where: { inviteCode } });
  if (!invitation) {
    throw new Error("This invite is no longer available.");
  }
  const isDemoBoardInvite = invitation.inviteCode.toUpperCase() === DEMO_BOARD_INVITE_CODE.toUpperCase();

  const existingMembership = await prisma.boardMember.findUnique({
    where: { boardId_userId: { boardId: invitation.boardId, userId } },
  });
  if (existingMembership) return invitation.boardId;

  if (invitation.status === "accepted") {
    throw new Error("This invite has already been used.");
  }

  if (invitation.status !== "pending") {
    throw new Error("This invite is no longer available.");
  }
  if (!isDemoBoardInvite && invitationIsExpired(invitation)) {
    await prisma.boardInvitation.update({
      where: { id: invitation.id },
      data: { status: "revoked" },
    });
    throw new Error("This invite has expired.");
  }

  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) throw new Error("Account not found.");
  if (
    !isDemoBoardInvite
    && (user.isDemoAccount || user.email?.toLowerCase() === DEMO_OWNER_EMAIL)
  ) {
    throw new Error("The shared review account can only access Demo Board.");
  }

  const acceptedAt = new Date();
  await prisma.$transaction(async (transaction) => {
    if (!isDemoBoardInvite) {
      // Atomically claim the bearer link before adding membership. PostgreSQL
      // rechecks this predicate after a concurrent update, so exactly one user
      // can move a pending link to accepted.
      const claim = await transaction.boardInvitation.updateMany({
        where: {
          id: invitation.id,
          status: "pending",
          OR: [
            { expiresAt: null },
            { expiresAt: { gt: acceptedAt } },
          ],
        },
        data: { status: "accepted", acceptedAt },
      });
      if (claim.count !== 1) {
        throw new Error("This invite has already been used.");
      }
    }

    await transaction.boardMember.create({
      data: {
        boardId: invitation.boardId,
        userId,
        role: "member",
      },
    });

    const existingRoommate = await transaction.roommateProfile.findFirst({
      where: { boardId: invitation.boardId, linkedUserId: userId },
    });

    if (!existingRoommate) {
      const previousRoommate = await transaction.roommateProfile.findFirst({
        where: {
          linkedUserId: userId,
          boardId: { not: invitation.boardId },
        },
        orderBy: { updatedAt: "desc" },
      });
      await transaction.roommateProfile.create({
        data: {
          boardId: invitation.boardId,
          linkedUserId: userId,
          name: user.displayName,
          roleLabel: "roommate",
          budgetMin: null,
          budgetMax: null,
          stretchBudget: null,
          commuteDestination: previousRoommate?.commuteDestination ?? user.workAddress,
          commuteAccess: previousRoommate?.commuteAccess ?? null,
          preferredCommuteMinutes: previousRoommate?.preferredCommuteMinutes ?? null,
          maxCommuteMinutes: previousRoommate?.maxCommuteMinutes ?? null,
          commutePriority: previousRoommate?.commutePriority ?? "medium",
          neighborhoodPriority: "medium",
          spacePriority: "medium",
          privacyPriority: "medium",
          preferredNeighborhoods: json([]),
          mustHaves: json([]),
          dealbreakers: json([]),
          notes: null,
        },
      });
    }
  });

  await addBoardEvent(invitation.boardId, "system", "System", "invitation_accepted", `${user.displayName} joined the workspace.`);
  await trackEvent("invite_accepted", {
    boardId: invitation.boardId,
    invitationId: invitation.id,
    userId,
  });
  await touchBoard(invitation.boardId);

  return invitation.boardId;
}

export async function addRoommateToBoard(
  boardId: string,
  input: {
    name: string;
    roleLabel?: string;
    budgetMin?: string;
    idealBudget?: string;
    budgetMax?: string;
    stretchBudget?: string;
    commuteDestination?: string;
    commuteAccess?: string;
    preferredCommuteMinutes?: string;
    maxCommuteMinutes?: string;
    petsRequired?: string;
    accessibilityNeeds?: string;
  },
) {
  assertCommunityText(input.name, input.commuteDestination, input.accessibilityNeeds);
  const roommate = await prisma.roommateProfile.create({
    data: {
      boardId,
      name: input.name.trim() || "New roommate",
      roleLabel: input.roleLabel?.trim() || "roommate",
      budgetMin: input.budgetMin ? Number(input.budgetMin) : null,
      idealBudget: input.idealBudget ? Number(input.idealBudget) : null,
      budgetMax: input.budgetMax ? Number(input.budgetMax) : null,
      stretchBudget: input.stretchBudget ? Number(input.stretchBudget) : null,
      commuteDestination: input.commuteDestination?.trim() || null,
      commuteAccess: input.commuteAccess?.trim() || null,
      preferredCommuteMinutes: input.commuteDestination?.trim() && input.preferredCommuteMinutes
        ? Number(input.preferredCommuteMinutes)
        : null,
      maxCommuteMinutes: input.commuteDestination?.trim() && input.maxCommuteMinutes
        ? Number(input.maxCommuteMinutes)
        : null,
      commutePriority: "medium",
      neighborhoodPriority: "medium",
      spacePriority: "medium",
      privacyPriority: "medium",
      preferredNeighborhoods: json([]),
      mustHaves: json([]),
      dealbreakers: json([]),
      petsRequired:
        input.petsRequired === "true" ? true : input.petsRequired === "false" ? false : null,
      accessibilityNeeds: json(
        input.accessibilityNeeds?.split(",").map((value) => value.trim()).filter(Boolean) ?? [],
      ),
      notes: null,
    },
  });
  await addBoardEvent(boardId, "system", "System", "member_profile_added", `${roommate.name} was added to the group brief.`);
  await touchBoard(boardId);
}

export async function updateRoommateProfile(
  roommateId: string,
  input: {
    name?: string;
    budgetMin?: string;
    idealBudget?: string;
    budgetMax?: string;
    stretchBudget?: string;
    commuteDestination?: string;
    commuteAccess?: string;
    preferredCommuteMinutes?: string;
    maxCommuteMinutes?: string;
    commutePriority?: string;
    neighborhoodPriority?: string;
    spacePriority?: string;
    privacyPriority?: string;
    preferredNeighborhoods?: string;
    mustHaves?: string;
    dealbreakers?: string;
    petsRequired?: string;
    accessibilityNeeds?: string;
    notes?: string;
  },
) {
  const current = await prisma.roommateProfile.findUnique({ where: { id: roommateId } });
  if (!current) throw new Error("Member profile not found.");
  assertCommunityText(
    input.name,
    input.commuteDestination,
    input.preferredNeighborhoods,
    input.mustHaves,
    input.dealbreakers,
    input.accessibilityNeeds,
    input.notes,
  );
  const wasComplete =
    current.idealBudget !== null &&
    current.budgetMax !== null &&
    (Boolean(current.commuteDestination) || parseJsonArray(current.preferredNeighborhoods).length > 0) &&
    parseJsonArray(current.mustHaves).length > 0 &&
    parseJsonArray(current.dealbreakers).length > 0;

  const parseBudget = (value: string | undefined, fallback: number | null) =>
    value === undefined ? fallback : value ? Number(value) : null;
  const nextBudgetMin = parseBudget(input.budgetMin, current.budgetMin);
  const nextIdealBudget = parseBudget(input.idealBudget, current.idealBudget);
  const nextBudgetMax = parseBudget(input.budgetMax, current.budgetMax);
  const nextStretchBudget = parseBudget(input.stretchBudget, current.stretchBudget);
  const nextCommuteDestination =
    input.commuteDestination === undefined
      ? current.commuteDestination
      : input.commuteDestination.trim() || null;
  const nextMaxCommuteMinutes =
    input.maxCommuteMinutes === undefined
      ? current.maxCommuteMinutes
      : nextCommuteDestination && input.maxCommuteMinutes
        ? Number(input.maxCommuteMinutes)
        : null;
  const nextPreferredCommuteMinutes =
    input.preferredCommuteMinutes === undefined
      ? current.preferredCommuteMinutes
      : nextCommuteDestination && input.preferredCommuteMinutes
        ? Number(input.preferredCommuteMinutes)
        : null;

  if (nextBudgetMin !== null && nextBudgetMax !== null && nextBudgetMin > nextBudgetMax) {
    throw new Error("The comfortable minimum cannot be higher than the comfortable maximum.");
  }
  if (nextIdealBudget !== null && nextBudgetMin !== null && nextIdealBudget < nextBudgetMin) {
    throw new Error("The ideal budget cannot be lower than the minimum contribution.");
  }
  if (nextIdealBudget !== null && nextBudgetMax !== null && nextIdealBudget > nextBudgetMax) {
    throw new Error("The ideal budget cannot be higher than the absolute maximum.");
  }
  if (nextStretchBudget !== null && nextBudgetMax !== null && nextStretchBudget < nextBudgetMax) {
    throw new Error("The stretch budget cannot be lower than the comfortable maximum.");
  }
  if (nextMaxCommuteMinutes !== null && !nextCommuteDestination) {
    throw new Error("Add a commute address before setting a commute limit.");
  }
  if (
    nextPreferredCommuteMinutes !== null &&
    nextMaxCommuteMinutes !== null &&
    nextPreferredCommuteMinutes > nextMaxCommuteMinutes
  ) {
    throw new Error("The preferred commute cannot be longer than the maximum commute.");
  }

  const roommate = await prisma.roommateProfile.update({
    where: { id: roommateId },
    data: {
      ...(input.name !== undefined ? { name: input.name.trim() || current.name } : {}),
      ...(input.budgetMin !== undefined ? { budgetMin: nextBudgetMin } : {}),
      ...(input.idealBudget !== undefined ? { idealBudget: nextIdealBudget } : {}),
      ...(input.budgetMax !== undefined ? { budgetMax: nextBudgetMax } : {}),
      ...(input.stretchBudget !== undefined ? { stretchBudget: nextStretchBudget } : {}),
      ...(input.commuteDestination !== undefined ? { commuteDestination: nextCommuteDestination } : {}),
      ...(input.commuteAccess !== undefined
        ? { commuteAccess: input.commuteAccess.trim() || null }
        : {}),
      ...(input.preferredCommuteMinutes !== undefined
        ? { preferredCommuteMinutes: nextPreferredCommuteMinutes }
        : {}),
      ...(input.maxCommuteMinutes !== undefined ? { maxCommuteMinutes: nextMaxCommuteMinutes } : {}),
      ...(input.commutePriority !== undefined
        ? { commutePriority: input.commutePriority as RoommateRecord["commutePriority"] }
        : {}),
      ...(input.neighborhoodPriority !== undefined
        ? { neighborhoodPriority: input.neighborhoodPriority as RoommateRecord["neighborhoodPriority"] }
        : {}),
      ...(input.spacePriority !== undefined
        ? { spacePriority: input.spacePriority as RoommateRecord["spacePriority"] }
        : {}),
      ...(input.privacyPriority !== undefined
        ? { privacyPriority: input.privacyPriority as RoommateRecord["privacyPriority"] }
        : {}),
      ...(input.preferredNeighborhoods !== undefined
        ? {
            preferredNeighborhoods: json(
              input.preferredNeighborhoods
                .split(",")
                .map((value) => value.trim())
                .filter(Boolean),
            ),
          }
        : {}),
      ...(input.mustHaves !== undefined
        ? { mustHaves: json(input.mustHaves.split(",").map((value) => value.trim()).filter(Boolean)) }
        : {}),
      ...(input.dealbreakers !== undefined
        ? { dealbreakers: json(input.dealbreakers.split(",").map((value) => value.trim()).filter(Boolean)) }
        : {}),
      ...(input.petsRequired !== undefined
        ? { petsRequired: input.petsRequired === "true" ? true : input.petsRequired === "false" ? false : null }
        : {}),
      ...(input.accessibilityNeeds !== undefined
        ? {
            accessibilityNeeds: json(
              input.accessibilityNeeds.split(",").map((value) => value.trim()).filter(Boolean),
            ),
          }
        : {}),
      ...(input.notes !== undefined ? { notes: input.notes.trim() || null } : {}),
    },
  });
  await addBoardEvent(roommate.boardId, "system", "System", "member_profile_updated", `${roommate.name}'s preferences were updated.`);
  const isComplete =
    roommate.idealBudget !== null &&
    roommate.budgetMax !== null &&
    (Boolean(roommate.commuteDestination) || parseJsonArray(roommate.preferredNeighborhoods).length > 0) &&
    parseJsonArray(roommate.mustHaves).length > 0 &&
    parseJsonArray(roommate.dealbreakers).length > 0;
  if (!wasComplete && isComplete) {
    await addBoardEvent(
      roommate.boardId,
      "roommate",
      roommate.name,
      "preferences_completed",
      `${roommate.name} completed their individual search limits.`,
    );
    await trackEvent("preferences_completed", {
      boardId: roommate.boardId,
      roommateId: roommate.id,
    });
  }
  await touchBoard(roommate.boardId);
}

export async function removeRoommateProfile(roommateId: string) {
  const roommate = await prisma.roommateProfile.findUnique({ where: { id: roommateId } });
  if (!roommate) throw new Error("Member profile not found.");
  if (roommate.linkedUserId) throw new Error("Account-backed members must be removed through board membership controls.");
  await prisma.roommateProfile.delete({ where: { id: roommateId } });
  await addBoardEvent(roommate.boardId, "system", "System", "roommate_profile_removed", `${roommate.name} was removed from the board.`);
  await touchBoard(roommate.boardId);
}

