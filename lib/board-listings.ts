
import { Prisma } from "@prisma/client";
import { GROUP_DECISION_REQUIRES_TWO_MEMBERS } from "@/lib/board-decisions";

import type {
  BoardListingRecord,
  BoardListingVerificationRecord,
  BoardListingVoteRecord,
  ListingModelInsight,
} from "@/lib/types";
import { prisma } from "@/lib/prisma";
import { trackEvent } from "@/lib/analytics";
import { detectListingProvider, previewListingImport } from "@/lib/listing-sources";
import { submitBoardListingSource } from "@/lib/catalog-listing-sources";
import { assertCommunityText } from "@/lib/content-filter";

import { isApprovedListingImageUrl } from "@/lib/listing-image-urls";

import {
  addBoardEvent,
  formatListingLabel,
  normalizeLooseText,
  json,
  recentlyDeletedCutoff,
  touchBoard,
} from "@/lib/board-mappers";
import { ensureBoard } from "@/lib/board-members";

function extractListingFromText(text: string) {
  const normalized = text.replace(/,/g, "");
  const price = normalized.match(/\$?(\d+(?:\.\d+)?k?)/i);
  const bedroom = normalized.match(/(\d(?:\.\d)?)\s*(?:bed|bedroom|br)/i);
  const bathroom = normalized.match(/(\d(?:\.\d)?)\s*(?:bath|bathroom|ba)/i);
  const squareFeet = normalized.match(/(\d{3,5})\s*(?:sq ?ft|square feet)/i);
  const cityMatch = ["Jersey City", "Hoboken", "Brooklyn", "Queens", "New York", "Los Angeles", "Phoenix", "San Diego"].find((city) =>
    text.toLowerCase().includes(city.toLowerCase()),
  );
  const neighborhood = [
    "Downtown",
    "Journal Square",
    "Newport",
    "Williamsburg",
    "Astoria",
    "Harlem",
    "Midtown",
    "Silver Lake",
    "Echo Park",
    "North Park",
  ].find((entry) => text.toLowerCase().includes(entry.toLowerCase()));

  return {
    price: price ? Number(price[1].replace(/k/i, "000")) : null,
    bedrooms: bedroom ? Number(bedroom[1]) : null,
    bathrooms: bathroom ? Number(bathroom[1]) : null,
    squareFeet: squareFeet ? Number(squareFeet[1]) : null,
    city: cityMatch ?? null,
    neighborhood: neighborhood ?? null,
  };
}

export async function addListingToBoard(
  boardId: string,
  input: {
    method: "pasted_link" | "pasted_text" | "manual";
    sourceUrl?: string;
    pastedText?: string;
    listingTitle?: string;
    address?: string;
    unit?: string;
    city?: string;
    neighborhood?: string;
    latitude?: number;
    longitude?: number;
    price?: string;
    bedrooms?: string;
    bathrooms?: string;
    squareFeet?: string;
    availableDate?: string;
    amenities?: string[];
    modelInsights?: ListingModelInsight[];
    description?: string;
    imageUrl?: string;
    userNotes?: string;
    agentName?: string;
    agentPhone?: string;
    agentEmail?: string;
    brokerage?: string;
    actorRoommateId?: string;
    actorUserId: string;
  },
) {
  if (!(await ensureBoard(boardId, input.actorUserId))) {
    throw new Error("Workspace not found.");
  }
  const extracted = input.pastedText ? extractListingFromText(input.pastedText) : null;
  const rawSourceUrl = normalizeLooseText(input.sourceUrl);
  const parsedPrice = input.price ? Number(input.price) : extracted?.price ?? null;
  const parsedBedrooms = input.bedrooms ? Number(input.bedrooms) : extracted?.bedrooms ?? null;
  const parsedBathrooms = input.bathrooms ? Number(input.bathrooms) : extracted?.bathrooms ?? null;
  const importPreview = rawSourceUrl
    ? previewListingImport({
        url: rawSourceUrl,
        address: input.address,
        unit: input.unit,
        price: parsedPrice,
        bedrooms: parsedBedrooms,
        bathrooms: parsedBathrooms,
      })
    : null;
  const normalizedSourceUrl = importPreview?.normalizedUrl ?? rawSourceUrl;
  const normalizedAddress = normalizeLooseText(
    input.address || importPreview?.suggestedAddress,
  );
  const normalizedUnit = normalizeLooseText(input.unit || importPreview?.suggestedUnit);
  const normalizedCity = normalizeLooseText(input.city || extracted?.city);
  const normalizedNeighborhood = normalizeLooseText(input.neighborhood || extracted?.neighborhood);
  const rawAvailableDate = normalizeLooseText(input.availableDate);
  const parsedAvailableDate = rawAvailableDate && !Number.isNaN(Date.parse(rawAvailableDate))
    ? new Date(rawAvailableDate)
    : null;

  assertCommunityText(input.listingTitle, input.address, input.city, input.neighborhood, input.unit, input.description, input.userNotes, input.pastedText, ...(input.amenities ?? []));
  const existingBoardListings = await prisma.boardListing.findMany({
    where: {
      boardId,
      OR: [
        { deletedAt: null },
        { deletedAt: { gt: recentlyDeletedCutoff() } },
      ],
    },
    include: { listing: true },
  });

  const duplicateBoardListing = existingBoardListings.find((entry) => {
    const listing = entry.listing;
    if (
      normalizedSourceUrl
      && normalizedSourceUrl === normalizeLooseText(listing.sourceUrl)
      && normalizedUnit === normalizeLooseText(listing.unit)
    ) return true;
    if (!normalizedSourceUrl && normalizedAddress && normalizedAddress === normalizeLooseText(listing.address)) {
      const samePrice = parsedPrice === null || listing.price === null || parsedPrice === listing.price;
      const sameBedrooms = parsedBedrooms === null || listing.bedrooms === null || parsedBedrooms === listing.bedrooms;
      const sameCity = !normalizedCity || normalizedCity === normalizeLooseText(listing.city);
      const sameNeighborhood = !normalizedNeighborhood || normalizedNeighborhood === normalizeLooseText(listing.neighborhood);
      return samePrice && sameBedrooms && (sameCity || sameNeighborhood);
    }
    return false;
  });

  if (duplicateBoardListing) {
    const rawCapturedImageUrl = input.imageUrl?.trim();
    const capturedImageUrl = rawCapturedImageUrl && isApprovedListingImageUrl(rawCapturedImageUrl)
      ? rawCapturedImageUrl
      : undefined;
    const capturedTitle = input.listingTitle?.trim();
    const existingProviderData = duplicateBoardListing.listing.providerData;
    const listingRefresh = input.modelInsights?.length || capturedTitle || capturedImageUrl
      ? prisma.listing.update({
          where: { id: duplicateBoardListing.listing.id },
          data: {
            ...(capturedImageUrl ? { images: json([capturedImageUrl]) } : {}),
            providerData: {
              ...(existingProviderData && typeof existingProviderData === "object" && !Array.isArray(existingProviderData)
                ? existingProviderData as Record<string, unknown>
                : {}),
              ...(input.modelInsights?.length
                ? { homeboardModelInsights: input.modelInsights }
                : {}),
              ...(capturedTitle
                ? { homeboardListingTitle: capturedTitle }
                : {}),
            } as Prisma.InputJsonValue,
          },
        })
      : Promise.resolve();
    await Promise.all([
      prisma.boardListing.update({
        where: { id: duplicateBoardListing.id },
        data: {
          userStatus: duplicateBoardListing.userStatus === "rejected" ? "maybe" : duplicateBoardListing.userStatus,
          deletedAt: null,
        },
      }),
      listingRefresh,
      addBoardEvent(
        boardId,
        "system",
        "System",
        "listing_deduped",
        `A duplicate listing was folded back into the workspace instead of creating a second copy: ${formatListingLabel(duplicateBoardListing.listing)}.`,
      ),
      touchBoard(boardId),
    ]);
    return;
  }

  const approvedNewImageUrl = isApprovedListingImageUrl(input.imageUrl) ? input.imageUrl?.trim() : null;
  const listing = await prisma.listing.create({
    data: {
      source: input.method,
      sourceUrl: normalizedSourceUrl,
      address: normalizedAddress,
      unit: input.unit?.trim() || importPreview?.suggestedUnit || null,
      city: input.city?.trim() || extracted?.city || null,
      neighborhood: input.neighborhood?.trim() || extracted?.neighborhood || null,
      latitude: Number.isFinite(input.latitude) ? input.latitude : null,
      longitude: Number.isFinite(input.longitude) ? input.longitude : null,
      price: parsedPrice,
      bedrooms: parsedBedrooms,
      bathrooms: parsedBathrooms,
      squareFeet: input.squareFeet ? Number(input.squareFeet) : extracted?.squareFeet ?? null,
      availableDate: parsedAvailableDate,
      description: input.description?.trim() || input.pastedText?.trim() || null,
      amenities: json(input.amenities ?? []),
      providerData: {
        homeboardModelInsights: input.modelInsights ?? [],
        ...(rawAvailableDate ? { homeboardAvailableDateText: rawAvailableDate } : {}),
        ...(input.listingTitle?.trim()
          ? { homeboardListingTitle: input.listingTitle.trim() }
          : {}),
      } as Prisma.InputJsonValue,
      fees: json({ brokerFee: null, applicationFee: null, deposit: null, utilitiesIncluded: null }),
      images: json(approvedNewImageUrl ? [approvedNewImageUrl] : []),
      propertyType: null,
      state: null,
      zip: null,
      sourceName:
        input.method === "pasted_link" && input.sourceUrl
          ? detectListingProvider(input.sourceUrl)
          : input.method === "pasted_text"
            ? "pasted text"
            : "manual entry",
      status: input.method === "pasted_link" ? "saved_only" : "unknown",
    },
  });

  const analysis = {
    aiSummary: listing.description ? "Listing added to the workspace for review." : "Listing saved with partial details.",
    aiTradeoffAnalysis: "This was added manually, so the key thing is to confirm the missing details before anyone overcommits to it.",
    aiRedFlags: json(["Align on room split and check that the move-in timing works for the group."]),
    questionsToAsk: json(["Can you confirm the current availability and full monthly cost?"]),
  };

  const boardListing = await prisma.boardListing.create({
    data: {
      boardId,
      listingId: listing.id,
      userStatus: "new",
      workflowStatus: input.sourceUrl ? "source_confirmed" : "suggested",
      contentAuthorId: input.actorUserId,
      userNotes: input.userNotes?.trim() || null,
      ...analysis,
    },
  });

  const submitSource = async () => {
    const sourceURL = input.sourceUrl?.trim();
    if (!sourceURL || (!input.actorRoommateId && !input.actorUserId)) return;
    const actor = input.actorRoommateId
      ? await prisma.roommateProfile.findUnique({
          where: { id: input.actorRoommateId },
          select: { linkedUserId: true },
        })
      : await prisma.roommateProfile.findFirst({
          where: { boardId, linkedUserId: input.actorUserId },
          select: { linkedUserId: true },
        });
    if (actor?.linkedUserId) {
      await submitBoardListingSource({
        boardListingId: boardListing.id,
        userId: actor.linkedUserId,
        url: sourceURL,
        label: `${detectListingProvider(sourceURL)} listing`,
      });
    }
  };

  await Promise.all([
    submitSource(),
    listing.price !== null
      ? prisma.priceHistory.create({
          data: {
            listingId: listing.id,
            price: listing.price,
            observedAt: new Date(),
            source: "manual",
          },
        })
      : Promise.resolve(),
    addBoardEvent(
      boardId,
      "system",
      "System",
      "listing_added",
      `${
        input.method === "pasted_link"
          ? "A link was saved"
          : input.method === "pasted_text"
            ? "A pasted listing was added"
            : "A manual listing was created"
      }: ${formatListingLabel(listing)}.`,
    ),
    trackEvent("listing_imported", {
      boardId,
      boardListingId: boardListing.id,
      listingId: listing.id,
      method: input.method,
      provider: listing.sourceName,
    }),
    touchBoard(boardId),
  ]);
}

export async function updateBoardListingStatus(
  boardListingId: string,
  status: BoardListingRecord["userStatus"],
  actorUserId: string,
) {
  const existing = await prisma.boardListing.findUnique({
    where: { id: boardListingId },
    select: { boardId: true },
  });
  if (!existing || !(await ensureBoard(existing.boardId, actorUserId))) {
    throw new Error("Listing not found.");
  }
  const boardListing = await prisma.boardListing.update({
    where: { id: boardListingId },
    data: { userStatus: status },
    include: { listing: true },
  });
  await addBoardEvent(
    boardListing.boardId,
    "system",
    "System",
    "listing_status_updated",
    `${formatListingLabel(boardListing.listing)} is now marked ${status}.`,
  );
  await trackEvent("listing_status_changed", {
    boardId: boardListing.boardId,
    boardListingId,
    status,
  });
  await touchBoard(boardListing.boardId);
}

export async function moveBoardListingToRecentlyDeleted(
  boardListingId: string,
  actorUserId: string,
) {
  const existing = await prisma.boardListing.findUnique({
    where: { id: boardListingId },
    include: { listing: true },
  });
  if (!existing || !(await ensureBoard(existing.boardId, actorUserId))) {
    throw new Error("Listing not found.");
  }

  // A network retry must not restart the seven-day retention clock.
  if (!existing.deletedAt) {
    await prisma.boardListing.update({
      where: { id: boardListingId },
      data: { deletedAt: new Date() },
    });
    await addBoardEvent(
      existing.boardId,
      "system",
      "System",
      "listing_moved_to_recently_deleted",
      `${formatListingLabel(existing.listing)} was moved to Recently Deleted.`,
    );
    await trackEvent("listing_moved_to_recently_deleted", {
      boardId: existing.boardId,
      boardListingId,
    });
    await touchBoard(existing.boardId);
  }
}

export async function restoreRecentlyDeletedBoardListing(
  boardListingId: string,
  actorUserId: string,
) {
  const existing = await prisma.boardListing.findUnique({
    where: { id: boardListingId },
    include: { listing: true },
  });
  if (!existing || !(await ensureBoard(existing.boardId, actorUserId))) {
    throw new Error("Listing not found.");
  }

  if (existing.deletedAt) {
    await prisma.boardListing.update({
      where: { id: boardListingId },
      data: { deletedAt: null },
    });
    await addBoardEvent(
      existing.boardId,
      "system",
      "System",
      "listing_restored",
      `${formatListingLabel(existing.listing)} was restored to the board.`,
    );
    await touchBoard(existing.boardId);
  }
}

export async function clearRecentlyDeletedBoardListings(
  boardId: string,
  actorUserId: string,
) {
  const ownedBoard = await prisma.searchBoard.findFirst({
    where: { id: boardId, userId: actorUserId },
    select: { id: true },
  });
  if (!ownedBoard) {
    throw new Error("RECENTLY_DELETED_OWNER_REQUIRED");
  }
  const result = await prisma.boardListing.deleteMany({
    where: { boardId, deletedAt: { not: null } },
  });
  if (result.count > 0) {
    await addBoardEvent(
      boardId,
      "system",
      "System",
      "recently_deleted_cleared",
      `Recently Deleted was cleared (${result.count} listing${result.count === 1 ? "" : "s"}).`,
    );
    await touchBoard(boardId);
  }
  return result.count;
}

export async function purgeExpiredRecentlyDeletedBoardListings(
  boardId: string,
  actorUserId: string,
) {
  if (!(await ensureBoard(boardId, actorUserId))) {
    throw new Error("Workspace not found.");
  }
  const cutoff = recentlyDeletedCutoff();
  return prisma.boardListing.deleteMany({
    where: { boardId, deletedAt: { lte: cutoff } },
  });
}

export async function updateBoardListingWorkflow(
  boardListingId: string,
  workflowStatus: BoardListingRecord["workflowStatus"],
  actorName = "A member",
) {
  const boardListing = await prisma.boardListing.update({
    where: { id: boardListingId },
    data: { workflowStatus },
    include: { listing: true },
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    actorName,
    "listing_workflow_updated",
    `${formatListingLabel(boardListing.listing)} moved to ${workflowStatus.replaceAll("_", " ")}.`,
  );
  await trackEvent("listing_status_changed", {
    boardId: boardListing.boardId,
    boardListingId,
    workflowStatus,
  });
  await touchBoard(boardListing.boardId);
}

export async function attachBoardListingSource(
  boardListingId: string,
  roommateId: string,
  input: { url: string; label?: string; kind?: "confirmed_exact" | "member_reference" },
) {
  assertCommunityText(input.label);
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({ where: { id: boardListingId }, include: { listing: true } }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }
  if (!roommate.linkedUserId) {
    throw new Error("Sign in with the member account before attaching a source.");
  }
  const result = await submitBoardListingSource({
    boardListingId,
    userId: roommate.linkedUserId,
    url: input.url,
    label: input.label,
  });
  const provider = detectListingProvider(input.url);
  await prisma.boardListing.update({
    where: { id: boardListingId },
    data: { workflowStatus: "source_confirmed" },
  });

  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_source_added",
    `${roommate.name} attached a board source for ${formatListingLabel(boardListing.listing)}.`,
  );
  await trackEvent("listing_source_confirmed", {
    boardId: boardListing.boardId,
    boardListingId,
    roommateId,
    provider,
    trustStatus: result.status,
  });
  await touchBoard(boardListing.boardId);
  return result;
}

export async function verifyBoardListing(
  boardListingId: string,
  roommateId: string,
  status: BoardListingVerificationRecord["status"],
  note?: string,
) {
  assertCommunityText(note);
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({ where: { id: boardListingId }, include: { listing: true } }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }

  await prisma.boardListingVerification.create({
    data: {
      boardListingId,
      roommateId,
      status,
      note: note?.trim() || null,
    },
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_verified",
    `${roommate.name} marked ${formatListingLabel(boardListing.listing)} as ${status.replaceAll("_", " ")}.`,
  );
  await touchBoard(boardListing.boardId);
}

export async function saveBoardListingReview(
  boardListingId: string,
  roommateId: string,
  input: {
    tourIntent: "yes" | "maybe" | "no";
    interiorAppeal?: number | null;
    naturalLight: "unknown" | "poor" | "fair" | "good" | "excellent";
    mainConcern?: string;
    sourceViewed?: boolean;
  },
) {
  assertCommunityText(input.mainConcern);
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({ where: { id: boardListingId }, include: { listing: true } }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }

  await prisma.boardListingReview.upsert({
    where: { boardListingId_roommateId: { boardListingId, roommateId } },
    create: {
      boardListingId,
      roommateId,
      tourIntent: input.tourIntent,
      interiorAppeal: input.interiorAppeal ?? null,
      naturalLight: input.naturalLight,
      mainConcern: input.mainConcern?.trim() || null,
      sourceViewedAt: input.sourceViewed ? new Date() : null,
    },
    update: {
      tourIntent: input.tourIntent,
      interiorAppeal: input.interiorAppeal ?? null,
      naturalLight: input.naturalLight,
      mainConcern: input.mainConcern?.trim() || null,
      ...(input.sourceViewed ? { sourceViewedAt: new Date() } : {}),
    },
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_reviewed",
    `${roommate.name} completed a post-gallery review for ${formatListingLabel(boardListing.listing)}.`,
  );
  await trackEvent("listing_reviewed", {
    boardId: boardListing.boardId,
    boardListingId,
    roommateId,
    tourIntent: input.tourIntent,
  });
  await touchBoard(boardListing.boardId);
}

export async function voteOnBoardListingDecision(
  boardListingId: string,
  roommateId: string,
  type: "shortlist" | "request_viewing" | "apply",
  choice: "yes" | "no" | "abstain",
) {
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({ where: { id: boardListingId }, include: { listing: true } }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }

  await prisma.$transaction(async (transaction) => {
    await transaction.$queryRaw`SELECT pg_advisory_xact_lock(hashtext(${`${boardListingId}:${type}`}))`;
    const memberCount = await transaction.boardMember.count({
      where: { boardId: boardListing.boardId },
    });
    if (memberCount < 2) {
      throw new Error(GROUP_DECISION_REQUIRES_TWO_MEMBERS);
    }
    let decision = await transaction.boardListingDecision.findFirst({
      where: { boardListingId, type, closedAt: null },
      orderBy: { createdAt: "desc" },
    });
    decision ??= await transaction.boardListingDecision.create({
      data: { boardListingId, type, createdByRoommateId: roommateId },
    });

    await transaction.boardListingDecisionVote.upsert({
      where: { decisionId_roommateId: { decisionId: decision.id, roommateId } },
      create: { decisionId: decision.id, roommateId, choice },
      update: { choice },
    });
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_decision_voted",
    `${roommate.name} voted ${choice} on whether to ${type.replaceAll("_", " ")} ${formatListingLabel(boardListing.listing)}.`,
  );
  await trackEvent("listing_vote_cast", {
    boardId: boardListing.boardId,
    boardListingId,
    roommateId,
    type,
    choice,
  });
  await touchBoard(boardListing.boardId);
}

export async function updateBoardListingDetails(
  boardListingId: string,
  editorId: string,
  input: {
    address?: string;
    city?: string;
    neighborhood?: string;
    price?: number | null;
    bedrooms?: number | null;
    bathrooms?: number | null;
    description?: string;
    sourceUrl?: string;
    imageUrl?: string;
    userNotes?: string;
  },
) {
  const existing = await prisma.boardListing.findUnique({
    where: { id: boardListingId },
    include: {
      listing: {
        include: { _count: { select: { boardListings: true } } },
      },
    },
  });
  if (!existing) throw new Error("Listing not found.");

  assertCommunityText(input.address, input.city, input.neighborhood, input.description, input.userNotes);
  const nextPrice = input.price === undefined ? existing.listing.price : input.price;
  await prisma.$transaction(async (tx) => {
    let editedListingId = existing.listingId;
    if (existing.listing.source === "api" || existing.listing._count.boardListings > 1) {
      const cloned = await tx.listing.create({
        data: {
          source: existing.listing.source,
          sourceName: existing.listing.sourceName,
          sourceUrl: existing.listing.sourceUrl,
          externalId: null,
          address: existing.listing.address,
          unit: existing.listing.unit,
          city: existing.listing.city,
          state: existing.listing.state,
          zip: existing.listing.zip,
          neighborhood: existing.listing.neighborhood,
          latitude: existing.listing.latitude,
          longitude: existing.listing.longitude,
          price: existing.listing.price,
          bedrooms: existing.listing.bedrooms,
          bathrooms: existing.listing.bathrooms,
          squareFeet: existing.listing.squareFeet,
          availableDate: existing.listing.availableDate,
          propertyType: existing.listing.propertyType,
          amenities: existing.listing.amenities,
          fees: existing.listing.fees,
          description: existing.listing.description,
          images: existing.listing.images,
          providerData: existing.listing.providerData ?? Prisma.JsonNull,
          providerStatus: existing.listing.providerStatus,
          providerListedAt: existing.listing.providerListedAt,
          providerRemovedAt: existing.listing.providerRemovedAt,
          providerLastSeenAt: existing.listing.providerLastSeenAt,
          providerFetchedAt: existing.listing.providerFetchedAt,
          status: existing.listing.status,
        },
      });
      editedListingId = cloned.id;
      await tx.boardListing.update({
        where: { id: boardListingId },
        data: { listingId: editedListingId },
      });
    }
    const approvedUpdateImageUrl = isApprovedListingImageUrl(input.imageUrl) ? input.imageUrl?.trim() : null;
    await tx.listing.update({
      where: { id: editedListingId },
      data: {
        address: input.address?.trim() || existing.listing.address,
        city: input.city?.trim() || existing.listing.city,
        neighborhood: input.neighborhood?.trim() || existing.listing.neighborhood,
        price: nextPrice,
        bedrooms: input.bedrooms === undefined ? existing.listing.bedrooms : input.bedrooms,
        bathrooms: input.bathrooms === undefined ? existing.listing.bathrooms : input.bathrooms,
        description: input.description?.trim() || existing.listing.description,
        sourceUrl: input.sourceUrl?.trim() || existing.listing.sourceUrl,
        images: approvedUpdateImageUrl ? json([approvedUpdateImageUrl]) : existing.listing.images,
      },
    });
    await tx.boardListing.update({
      where: { id: boardListingId },
      data: {
        ...(input.description !== undefined || input.userNotes !== undefined || input.imageUrl !== undefined || input.address !== undefined ? { contentAuthorId: editorId } : {}),
        ...(input.userNotes !== undefined && {userNotes: input.userNotes.trim() || null}),
      },
    });
    if (nextPrice !== null && nextPrice !== existing.listing.price) {
      await tx.priceHistory.create({
        data: {
          listingId: editedListingId,
          price: nextPrice,
          observedAt: new Date(),
          source: "user_update",
        },
      });
    }
  });

  await addBoardEvent(
    existing.boardId,
    "system",
    "System",
    "listing_updated",
    `${formatListingLabel({ ...existing.listing, price: nextPrice })} was updated.`,
  );
  await touchBoard(existing.boardId);
}

export async function saveBoardListingVote(
  boardListingId: string,
  roommateId: string,
  vote: BoardListingVoteRecord["vote"],
  note?: string,
) {
  assertCommunityText(note);
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({
      where: { id: boardListingId },
      include: { listing: true },
    }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }
  const voteRecord = await prisma.boardListingVote.upsert({
    where: { boardListingId_roommateId: { boardListingId, roommateId } },
    create: { boardListingId, roommateId, vote, note: note?.trim() || null },
    update: { vote, note: note?.trim() || null },
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_vote_saved",
    `${roommate.name} marked ${formatListingLabel(boardListing.listing)} as ${voteRecord.vote}.`,
  );
  await trackEvent("listing_reaction_added", {
    boardId: boardListing.boardId,
    boardListingId,
    roommateId,
    vote: voteRecord.vote,
  });
  await touchBoard(boardListing.boardId);
}

export async function addBoardListingComment(boardListingId: string, roommateId: string, content: string) {
  const trimmedContent = content.trim();
  assertCommunityText(trimmedContent);
  if (!trimmedContent || trimmedContent.length > 2_000) {
    throw new Error("Comment must be between 1 and 2,000 characters.");
  }
  const [boardListing, roommate] = await Promise.all([
    prisma.boardListing.findUnique({
      where: { id: boardListingId },
      include: { listing: true },
    }),
    prisma.roommateProfile.findUnique({ where: { id: roommateId } }),
  ]);
  if (!boardListing || !roommate || roommate.boardId !== boardListing.boardId) {
    throw new Error("Listing or member profile not found.");
  }
  await prisma.boardListingComment.create({
    data: { boardListingId, roommateId, content: trimmedContent },
  });
  await addBoardEvent(
    boardListing.boardId,
    "roommate",
    roommate.name,
    "listing_comment_added",
    "A listing comment was posted.",
  );
  await trackEvent("listing_comment_added", {
    boardId: boardListing.boardId,
    boardListingId,
    roommateId,
  });
  await touchBoard(boardListing.boardId);
}

export async function saveBoardListingRatings(
  boardListingId: string,
  roommateId: string,
  ratings: Record<string, number>,
) {
  await prisma.boardListingRating.upsert({
    where: { boardListingId_roommateId: { boardListingId, roommateId } },
    create: { boardListingId, roommateId, ratings },
    update: { ratings },
  });
  const boardListing = await prisma.boardListing.findUnique({
    where: { id: boardListingId },
    include: { listing: true },
  });
  const roommate = await prisma.roommateProfile.findUnique({ where: { id: roommateId } });
  if (boardListing && roommate) {
    await addBoardEvent(
      boardListing.boardId,
      "roommate",
      roommate.name,
      "listing_dimensions_rated",
      `${roommate.name} updated their group fit read on ${formatListingLabel(boardListing.listing)}.`,
    );
    await trackEvent("listing_rated", {
      boardId: boardListing.boardId,
      boardListingId,
      roommateId,
    });
    await touchBoard(boardListing.boardId);
  }
}

