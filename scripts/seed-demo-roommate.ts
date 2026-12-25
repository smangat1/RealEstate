import { config } from "dotenv";

config({ path: ".env.local" });
config({ path: ".env" });

import {
  assertExpectedDemoBoard,
  DEMO_BOARD_PROFILE_SEED,
  DEMO_BOARD_TITLE,
  DEMO_OWNER_DISPLAY_NAME,
  DEMO_OWNER_EMAIL,
  DEMO_ROOMMATE_DISPLAY_NAME,
  DEMO_ROOMMATE_MESSAGES,
  DEMO_ROOMMATE_USER_ID,
  DEMO_SAMPLE_LISTINGS,
  demoRoommateRows,
} from "../lib/demo-roommate-seed";
import { prisma } from "../lib/prisma";

const inviteCode = (process.env.DEMO_BOARD_INVITE_CODE ?? "REVIEW2026").trim().toUpperCase();
const confirmed = process.argv.includes("--confirm");
const undo = process.argv.includes("--undo");
const recover = process.argv.includes("--recover");

async function loadDemoBoard() {
  const invitation = await prisma.boardInvitation.findUnique({
    where: { inviteCode },
    include: {
      board: {
        include: { user: true },
      },
    },
  });
  if (!invitation) throw new Error(`Refusing: invitation ${inviteCode} was not found.`);

  const identity = {
    title: invitation.board.title,
    owner: invitation.board.user,
    invitation,
    boardId: invitation.board.id,
    ownerUserId: invitation.board.userId,
  };
  assertExpectedDemoBoard(identity);
  return invitation.board;
}

async function assertSeedIdentityIsSafe(boardId: string) {
  const [user, membershipWithName, messageCollisions] = await Promise.all([
    prisma.user.findUnique({ where: { id: DEMO_ROOMMATE_USER_ID } }),
    prisma.boardMember.findFirst({
      where: {
        boardId,
        user: { displayName: DEMO_ROOMMATE_DISPLAY_NAME },
      },
      include: { user: true },
    }),
    prisma.chatMessage.findMany({
      where: { id: { in: DEMO_ROOMMATE_MESSAGES.map((message) => message.id) } },
      select: { id: true, boardId: true, authorUserId: true },
    }),
  ]);

  if (
    user
    && (
      user.displayName !== DEMO_ROOMMATE_DISPLAY_NAME
      || user.email !== null
      || user.authUserId !== null
      || !user.isDemoAccount
    )
  ) {
    throw new Error("Refusing: the deterministic demo-roommate user ID belongs to another identity.");
  }
  if (membershipWithName && membershipWithName.userId !== DEMO_ROOMMATE_USER_ID) {
    throw new Error("Refusing: this board already has a different member named Demo Roommate.");
  }
  if (
    messageCollisions.some(
      (message) => message.boardId !== boardId || message.authorUserId !== DEMO_ROOMMATE_USER_ID,
    )
  ) {
    throw new Error("Refusing: a deterministic demo message ID is already in use elsewhere.");
  }
}

async function printPlan(boardId: string) {
  const [user, membership, profile, messages] = await Promise.all([
    prisma.user.findUnique({ where: { id: DEMO_ROOMMATE_USER_ID }, select: { id: true } }),
    prisma.boardMember.findUnique({
      where: { boardId_userId: { boardId, userId: DEMO_ROOMMATE_USER_ID } },
      select: { id: true },
    }),
    prisma.roommateProfile.findFirst({
      where: { boardId, linkedUserId: DEMO_ROOMMATE_USER_ID },
      select: { id: true },
    }),
    prisma.chatMessage.findMany({
      where: {
        boardId,
        id: { in: DEMO_ROOMMATE_MESSAGES.map((message) => message.id) },
      },
      select: { id: true },
    }),
  ]);

  const plan = undo
    ? {
        action: "undo demo roommate",
        deleteMessageCount: messages.length,
        deleteRoommateProfile: Boolean(profile),
        deleteMembership: Boolean(membership),
        deleteFakeUser: Boolean(user),
      }
    : {
        action: "seed demo roommate",
        createFakeUser: !user,
        createMembership: !membership,
        createRoommateProfile: !profile,
        createMessages: DEMO_ROOMMATE_MESSAGES.length - messages.length,
      };
  process.stdout.write(`${JSON.stringify({ boardId, boardTitle: DEMO_BOARD_TITLE, plan }, null, 2)}\n`);
}

async function seed(boardId: string) {
  const rows = demoRoommateRows(boardId);
  await prisma.$transaction(async (transaction) => {
    await transaction.user.upsert({
      where: { id: DEMO_ROOMMATE_USER_ID },
      create: rows.user,
      update: {},
    });
    await transaction.boardMember.upsert({
      where: { boardId_userId: { boardId, userId: DEMO_ROOMMATE_USER_ID } },
      create: rows.membership,
      update: {},
    });
    const profile = await transaction.roommateProfile.findFirst({
      where: { boardId, linkedUserId: DEMO_ROOMMATE_USER_ID },
      select: { id: true },
    });
    if (!profile) await transaction.roommateProfile.create({ data: rows.roommateProfile });
    await transaction.chatMessage.createMany({ data: rows.messages, skipDuplicates: true });
    for (const sample of DEMO_SAMPLE_LISTINGS) {
      await transaction.listing.upsert({
        where: { id: sample.id },
        create: {
          id: sample.id,
          source: "manual",
          sourceName: "demo_curated",
          address: sample.address,
          unit: sample.unit,
          city: sample.city,
          neighborhood: sample.neighborhood,
          price: sample.price,
          bedrooms: sample.bedrooms,
          bathrooms: sample.bathrooms,
          squareFeet: sample.squareFeet,
          description: sample.description,
          amenities: JSON.stringify(["Dishwasher", "Elevator"]),
          fees: JSON.stringify({ brokerFee: null, applicationFee: 20, deposit: sample.price }),
          images: JSON.stringify([]),
          status: "saved_only",
        },
        update: {},
      });
      await transaction.boardListing.upsert({
        where: { id: sample.boardListingId },
        create: {
          id: sample.boardListingId,
          boardId,
          listingId: sample.id,
          userStatus: "interested",
          workflowStatus: "shortlisted",
          contentAuthorId: DEMO_ROOMMATE_USER_ID,
          userNotes: sample.userNotes,
          aiSummary: sample.description,
          aiTradeoffAnalysis: "Sample demo listing for shortlist comparison.",
          aiRedFlags: JSON.stringify([]),
          questionsToAsk: JSON.stringify([]),
        },
        update: { deletedAt: null },
      });
    }
    await transaction.searchProfile.updateMany({
      where: { boardId },
      data: DEMO_BOARD_PROFILE_SEED,
    });
  });
}

async function ensureDemoBoardBaseline() {
  const existingInvitation = await prisma.boardInvitation.findUnique({
    where: { inviteCode },
    include: { board: { include: { user: true } } },
  });
  if (existingInvitation) {
    return existingInvitation.board;
  }

  let owner = await prisma.user.findFirst({
    where: { email: { equals: DEMO_OWNER_EMAIL, mode: "insensitive" } },
  });
  if (!owner) {
    owner = await prisma.user.create({
      data: {
        email: DEMO_OWNER_EMAIL,
        displayName: DEMO_OWNER_DISPLAY_NAME,
        isDemoAccount: true,
        workAddress: "Midtown Manhattan, New York",
      },
    });
  } else if (!owner.isDemoAccount) {
    owner = await prisma.user.update({
      where: { id: owner.id },
      data: { isDemoAccount: true },
    });
  }

  const board = await prisma.searchBoard.create({
    data: {
      userId: owner.id,
      title: DEMO_BOARD_TITLE,
      searchProfile: { create: DEMO_BOARD_PROFILE_SEED },
      members: { create: { userId: owner.id, role: "owner" } },
      roommates: {
        create: {
          linkedUserId: owner.id,
          name: DEMO_OWNER_DISPLAY_NAME,
          roleLabel: "workspace owner",
          budgetMin: 1400,
          budgetMax: 1800,
          stretchBudget: 1950,
          commuteDestination: "Midtown Manhattan, New York",
          commuteAccess: "transit",
          preferredCommuteMinutes: 25,
          maxCommuteMinutes: 40,
          commutePriority: "high",
          neighborhoodPriority: "medium",
          spacePriority: "medium",
          privacyPriority: "medium",
          preferredNeighborhoods: JSON.stringify(["Upper West Side", "Chelsea"]),
          mustHaves: JSON.stringify(["Dishwasher"]),
          dealbreakers: JSON.stringify([]),
        },
      },
      invitations: {
        create: {
          invitedByUserId: owner.id,
          inviteCode,
          status: "pending",
        },
      },
    },
    include: { user: true },
  });
  return board;
}

async function undoSeed(boardId: string) {
  await prisma.$transaction(async (transaction) => {
    await transaction.boardListing.deleteMany({
      where: {
        boardId,
        id: { in: DEMO_SAMPLE_LISTINGS.map((sample) => sample.boardListingId) },
      },
    });
    await transaction.listing.deleteMany({
      where: {
        id: { in: DEMO_SAMPLE_LISTINGS.map((sample) => sample.id) },
        boardListings: { none: {} },
      },
    });
    await transaction.chatMessage.deleteMany({
      where: {
        boardId,
        id: { in: DEMO_ROOMMATE_MESSAGES.map((message) => message.id) },
        authorUserId: DEMO_ROOMMATE_USER_ID,
      },
    });
    await transaction.roommateProfile.deleteMany({
      where: { boardId, linkedUserId: DEMO_ROOMMATE_USER_ID },
    });
    await transaction.boardMember.deleteMany({
      where: { boardId, userId: DEMO_ROOMMATE_USER_ID },
    });
    await transaction.user.deleteMany({
      where: {
        id: DEMO_ROOMMATE_USER_ID,
        displayName: DEMO_ROOMMATE_DISPLAY_NAME,
        email: null,
        authUserId: null,
        isDemoAccount: true,
      },
    });
  });
}

async function main() {
  if (recover) {
    if (!confirmed) {
      process.stdout.write("Dry run only for --recover. Re-run with --recover --confirm to restore Demo Board baseline.\n");
      return;
    }
    const ensured = await ensureDemoBoardBaseline();
    await assertSeedIdentityIsSafe(ensured.id);
    await seed(ensured.id);
    process.stdout.write(`Recovered ${DEMO_BOARD_TITLE} (${ensured.id}) and ${DEMO_ROOMMATE_DISPLAY_NAME}.\n`);
    return;
  }

  const board = await loadDemoBoard();
  await assertSeedIdentityIsSafe(board.id);
  await printPlan(board.id);

  if (!confirmed) {
    process.stdout.write(
      `Dry run only. Re-run with ${undo ? "--undo --confirm" : "--confirm"} to apply this exact plan.\n`,
    );
    return;
  }

  if (undo) await undoSeed(board.id);
  else await seed(board.id);
  process.stdout.write(`${undo ? "Removed" : "Seeded"} ${DEMO_ROOMMATE_DISPLAY_NAME}.\n`);
}

main()
  .catch((error) => {
    process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });

