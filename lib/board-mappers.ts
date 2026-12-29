import { randomBytes, randomUUID } from "node:crypto";

import { Prisma } from "@prisma/client";

import type {
  BoardActivityRecord,
  BoardInvitationRecord,
  BoardMemberRecord,
  GroupSynthesis,
  ListingRecord,
  AuthUserRecord,
  RoommateRecord,
  SearchProfileData,
} from "@/lib/types";
import {
  encodeNotesPayload,
} from "@/lib/rental-logic";
import { prisma } from "@/lib/prisma";
import { buildStarterListings } from "@/lib/starter-listings";
import { summarizeMemberAffordability } from "@/lib/group-affordability";

import { refreshListingImageUrl } from "@/lib/listing-image-urls";


export const RECENTLY_DELETED_RETENTION_MS = 7 * 24 * 60 * 60 * 1_000;
export const DEMO_BOARD_INVITE_CODE = process.env.DEMO_BOARD_INVITE_CODE ?? "REVIEW2026";
export const COMMUNITY_RULES_MESSAGE = "This message can't be sent because it may break the community rules.";

export function recentlyDeletedCutoff() {
  return new Date(Date.now() - RECENTLY_DELETED_RETENTION_MS);
}

export function parseJsonArray(value: string | null | undefined): string[] {
  if (!value) return [];
  try {
    const parsed = JSON.parse(value);
    return Array.isArray(parsed) ? parsed.map(String) : [];
  } catch {
    return [];
  }
}

export function parseJsonObject(value: string | null | undefined): Record<string, unknown> {
  if (!value) return {};
  try {
    const parsed = JSON.parse(value);
    return typeof parsed === "object" && parsed ? parsed : {};
  } catch {
    return {};
  }
}

export function json(value: unknown) {
  return JSON.stringify(value);
}

export function toIso(value: Date | string) {
  return typeof value === "string" ? value : value.toISOString();
}

export function unique(values: string[]) {
  return Array.from(new Set(values.filter(Boolean)));
}

export function sameStringArray(left: string[], right: string[]) {
  if (left.length !== right.length) return false;
  return left.every((value, index) => value === right[index]);
}

export function summarizeProfileChanges(previous: SearchProfileData, next: SearchProfileData) {
  const changed: string[] = [];

  if (previous.city !== next.city || previous.locations.join("|") !== next.locations.join("|")) changed.push("city");
  if (previous.moveInDate !== next.moveInDate || previous.moveInTimeframe !== next.moveInTimeframe) changed.push("move-in timing");
  if (previous.budgetMin !== next.budgetMin || previous.budgetMax !== next.budgetMax || previous.stretchBudget !== next.stretchBudget) changed.push("budget");
  if (previous.groupSize !== next.groupSize || previous.hasRoommates !== next.hasRoommates) changed.push("group setup");
  if (
    previous.commuteTarget !== next.commuteTarget
    || previous.commuteAccess !== next.commuteAccess
    || previous.minCommuteMinutes !== next.minCommuteMinutes
    || previous.maxCommuteMinutes !== next.maxCommuteMinutes
  ) changed.push("commute");
  if (!sameStringArray(previous.neighborhoods, next.neighborhoods)) changed.push("neighborhoods");
  if (!sameStringArray(previous.mustHaves, next.mustHaves)) changed.push("must-haves");
  if (!sameStringArray(previous.niceToHaves, next.niceToHaves)) changed.push("nice-to-haves");
  if (!sameStringArray(previous.dealbreakers, next.dealbreakers)) changed.push("dealbreakers");
  if (!sameStringArray(previous.priorities, next.priorities)) changed.push("priorities");
  if (previous.pets !== next.pets) changed.push("pets");
  if (previous.parking !== next.parking) changed.push("parking");

  return changed;
}

export function createInviteCode() {
  return randomBytes(16).toString("hex").toUpperCase();
}

export function starterSeedToListingRecord(seed: ReturnType<typeof buildStarterListings>[number], index: number): ListingRecord {
  return {
    id: seed.id ?? `demo-seed-${index}`,
    source: seed.source,
    sourceName: seed.sourceName ?? null,
    sourceUrl: seed.sourceUrl ?? null,
    externalId: null,
    address: seed.address,
    unit: null,
    city: seed.city,
    state: seed.state,
    zip: null,
    neighborhood: seed.neighborhood,
    latitude: null,
    longitude: null,
    price: seed.price,
    bedrooms: seed.bedrooms,
    bathrooms: seed.bathrooms,
    squareFeet: seed.squareFeet,
    availableDate: null,
    propertyType: seed.propertyType,
    amenities: seed.amenities,
    fees: {
      brokerFee: null,
      applicationFee: 50,
      deposit: Math.round(seed.price * 0.75),
      utilitiesIncluded: null,
    },
    description: seed.description,
    images: seed.images ?? [],
    providerData: {},
    providerStatus: null,
    providerListedAt: null,
    providerLastSeenAt: null,
    providerFetchedAt: null,
    status: seed.status,
    createdAt: new Date(0).toISOString(),
    updatedAt: new Date(0).toISOString(),
  };
}

export function normalizeLooseText(value: string | null | undefined) {
  return value?.trim().toLowerCase().replace(/\s+/g, " ") ?? "";
}

export function formatListingLabel(input: {
  neighborhood?: string | null;
  city?: string | null;
  address?: string | null;
  price?: number | null;
}) {
  const place = [input.neighborhood, input.city].filter(Boolean).join(", ") || input.address || "Untitled listing";
  if (input.price) {
    return `${place} at $${input.price.toLocaleString()}`;
  }
  return place;
}

export function levelWeight(level: "low" | "medium" | "high") {
  if (level === "high") return 3;
  if (level === "medium") return 2;
  return 1;
}

export function profilePriorityWeight(profile: SearchProfileData, label: string) {
  return profile.priorities.includes(label) ? 3 : 2;
}

export function summarizeGroup(roommates: RoommateRecord[], profile: SearchProfileData): GroupSynthesis {
  const budgets = roommates.map((roommate) => roommate.budgetMax).filter((value): value is number => value !== null);
  const affordability = summarizeMemberAffordability(roommates);
  const groupBudgetMax = affordability.groupBudgetMax;
  const commuteDestinations = unique(roommates.map((roommate) => roommate.commuteDestination ?? ""));
  const preferredNeighborhoods = unique([
    ...profile.neighborhoods,
    ...roommates.flatMap((roommate) => roommate.preferredNeighborhoods),
  ]);
  const mustHaves = unique([
    ...profile.mustHaves,
    ...roommates.flatMap((roommate) => roommate.mustHaves),
  ]);
  const dealbreakers = unique([
    ...profile.dealbreakers,
    ...roommates.flatMap((roommate) => roommate.dealbreakers),
  ]);

  const priorityTallies = [
    { label: "price", score: profilePriorityWeight(profile, "price") },
    { label: "space", score: profilePriorityWeight(profile, "space") },
    {
      label: "commute",
      score: profilePriorityWeight(profile, "commute") + roommates.reduce((sum, roommate) => sum + levelWeight(roommate.commutePriority), 0),
    },
    {
      label: "neighborhood",
      score: profilePriorityWeight(profile, "neighborhood") + roommates.reduce((sum, roommate) => sum + levelWeight(roommate.neighborhoodPriority), 0),
    },
    { label: "amenities", score: profilePriorityWeight(profile, "amenities") },
    { label: "privacy", score: roommates.reduce((sum, roommate) => sum + levelWeight(roommate.privacyPriority), 0) },
  ]
    .sort((left, right) => right.score - left.score)
    .slice(0, 3)
    .map((entry) => entry.label);

  const neighborhoodCounts = new Map<string, number>();
  for (const neighborhood of preferredNeighborhoods) {
    neighborhoodCounts.set(neighborhood, (neighborhoodCounts.get(neighborhood) ?? 0) + 1);
  }

  const compromiseAreas = [...neighborhoodCounts.entries()]
    .sort((left, right) => right[1] - left[1])
    .slice(0, 3)
    .map(([neighborhood]) => neighborhood);

  const tensionFlags: string[] = [];
  if (budgets.length >= 2 && Math.max(...budgets) - Math.min(...budgets) > 900) {
    tensionFlags.push("The roommate budget ceilings are spread out enough that price fairness will matter.");
  }
  if (commuteDestinations.length > 1) {
    tensionFlags.push("There are multiple commute targets, so the board needs a compromise area rather than a perfect winner.");
  }
  if (
    roommates.some((roommate) => roommate.neighborhoodPriority === "high") &&
    roommates.some((roommate) => roommate.commutePriority === "high")
  ) {
    tensionFlags.push("Neighborhood energy and commute convenience are both pulling hard, so tradeoffs need to stay explicit.");
  }

  const compromiseLine =
    compromiseAreas.length > 0
      ? `The current center of gravity is around ${compromiseAreas.join(", ")}.`
      : "The group has not settled on obvious compromise neighborhoods yet.";

  const budgetFloor = affordability.groupBudgetMin;
  const budgetCeiling = affordability.groupBudgetMax;
  const budgetSpread = budgets.length >= 2 ? Math.max(...budgets) - Math.min(...budgets) : 0;
  const budgetOverlapStatus: GroupSynthesis["budgetOverlapStatus"] =
    budgets.length <= 1 ? "strong" : budgetSpread <= 300 ? "strong" : budgetSpread <= 800 ? "mixed" : "weak";
  const commuteAlignment: GroupSynthesis["commuteAlignment"] =
    commuteDestinations.length <= 1 ? "aligned" : commuteDestinations.length === 2 ? "mixed" : "split";
  const neighborhoodAlignment: GroupSynthesis["neighborhoodAlignment"] =
    compromiseAreas.length >= 2 ? "aligned" : preferredNeighborhoods.length <= 1 ? "aligned" : compromiseAreas.length === 1 ? "mixed" : "split";
  const budgetRangeText =
    budgetFloor !== null && budgetCeiling !== null
      ? `$${budgetFloor.toLocaleString()}–$${budgetCeiling.toLocaleString()} combined`
      : groupBudgetMax !== null
        ? `Up to $${groupBudgetMax.toLocaleString()} combined`
        : "Waiting for member budgets";
  const confidencePenalty =
    (budgetOverlapStatus === "weak" ? 2 : budgetOverlapStatus === "mixed" ? 1 : 0) +
    (commuteAlignment === "split" ? 2 : commuteAlignment === "mixed" ? 1 : 0) +
    (neighborhoodAlignment === "split" ? 1 : 0) +
    (roommates.length === 0 ? 2 : 0);
  const confidenceLabel: GroupSynthesis["confidenceLabel"] =
    confidencePenalty <= 1 ? "high" : confidencePenalty <= 3 ? "medium" : "low";
  const confidenceReason =
    confidenceLabel === "high"
      ? "The board has enough aligned member signal that comparisons should be pretty trustworthy."
      : confidenceLabel === "medium"
        ? "The board has usable group signal, but a few tradeoffs could still swing the shortlist."
        : "The board is still provisional because budget, commute, or neighborhood preferences are not aligned enough yet.";

  const summary =
    roommates.length === 0
      ? "This board is still basically single-player right now. Add roommates so the group tradeoff view starts becoming real."
      : `This board is balancing ${priorityTallies.join(", ")} across ${roommates.length} roommates. ${compromiseLine} ${
          tensionFlags[0] ?? confidenceReason
        }`;

  return {
    groupBudgetMin: affordability.groupBudgetMin,
    groupBudgetMax,
    groupStretchBudget: affordability.groupStretchBudget,
    budgetMemberCount: affordability.budgetMemberCount,
    missingBudgetMemberNames: affordability.missingBudgetMemberNames,
    budgetRangeText,
    budgetOverlapStatus,
    commuteDestinations,
    commuteAlignment,
    preferredNeighborhoods,
    neighborhoodAlignment,
    mustHaves,
    dealbreakers,
    topSharedPriorities: priorityTallies,
    compromiseAreas,
    tensionFlags,
    confidenceLabel,
    confidenceReason,
    summary,
  };
}

export function groupByKey<T extends Record<string, unknown>>(items: T[], key: keyof T) {
  return items.reduce<Record<string, T[]>>((accumulator, item) => {
    const bucket = String(item[key]);
    accumulator[bucket] ??= [];
    accumulator[bucket].push(item);
    return accumulator;
  }, {});
}

export function mapUserRow(row: {
  id: string;
  authUserId: string | null;
  email: string | null;
  displayName: string;
  workAddress: string | null;
  secondaryWorkAddress: string | null;
  createdAt: Date;
  updatedAt: Date;
}): AuthUserRecord {
  return {
    id: row.id,
    authUserId: row.authUserId ?? "",
    email: row.email ?? "",
    displayName: row.displayName,
    workAddress: row.workAddress,
    secondaryWorkAddress: row.secondaryWorkAddress,
    emailConfirmedAt: null,
    lastSignInAt: null,
    authProviders: [],
    createdAt: row.createdAt.toISOString(),
    updatedAt: row.updatedAt.toISOString(),
  };
}

export function mapBoardMemberRow(row: {
  id: string;
  boardId: string;
  userId: string;
  role: string;
  joinedAt: Date;
  createdAt: Date;
  user: {
    id: string;
    authUserId: string | null;
    email: string | null;
    displayName: string;
    workAddress: string | null;
    secondaryWorkAddress: string | null;
    createdAt: Date;
    updatedAt: Date;
  };
}): BoardMemberRecord {
  return {
    id: row.id,
    boardId: row.boardId,
    userId: row.userId,
    role: row.role as BoardMemberRecord["role"],
    joinedAt: row.joinedAt.toISOString(),
    createdAt: row.createdAt.toISOString(),
    user: {
      id: row.user.id,
      email: row.user.email ?? "",
      displayName: row.user.displayName,
      workAddress: row.user.workAddress,
      secondaryWorkAddress: row.user.secondaryWorkAddress,
    },
  };
}

export function mapInvitationRow(row: {
  id: string;
  boardId: string;
  invitedByUserId: string;
  email: string | null;
  inviteCode: string;
  status: string;
  createdAt: Date;
  acceptedAt: Date | null;
  expiresAt: Date | null;
}): BoardInvitationRecord {
  return {
    id: row.id,
    boardId: row.boardId,
    invitedByUserId: row.invitedByUserId,
    email: row.email,
    inviteCode: row.inviteCode,
    status: row.status as BoardInvitationRecord["status"],
    createdAt: row.createdAt.toISOString(),
    acceptedAt: row.acceptedAt ? row.acceptedAt.toISOString() : null,
    expiresAt: row.expiresAt ? row.expiresAt.toISOString() : null,
  };
}

export function invitationIsExpired(row: { status: string; expiresAt: Date | null }) {
  return row.status === "pending" && Boolean(row.expiresAt && row.expiresAt.getTime() < Date.now());
}

export function mapListingRow(row: {
  id: string;
  source: string;
  sourceName: string | null;
  sourceUrl: string | null;
  externalId: string | null;
  address: string | null;
  unit: string | null;
  city: string | null;
  state: string | null;
  zip: string | null;
  neighborhood: string | null;
  latitude: number | null;
  longitude: number | null;
  price: number | null;
  bedrooms: number | null;
  bathrooms: number | null;
  squareFeet: number | null;
  availableDate: Date | null;
  propertyType: string | null;
  amenities: string | null;
  fees: string | null;
  description: string | null;
  images: string | null;
  providerData: unknown;
  providerStatus: string | null;
  providerListedAt: Date | null;
  providerLastSeenAt: Date | null;
  providerFetchedAt: Date | null;
  status: string;
  createdAt: Date;
  updatedAt: Date;
}): ListingRecord {
  return {
    id: row.id,
    source: row.source as ListingRecord["source"],
    sourceName: row.sourceName,
    sourceUrl: row.sourceUrl,
    externalId: row.externalId,
    address: row.address,
    unit: row.unit,
    city: row.city,
    state: row.state,
    zip: row.zip,
    neighborhood: row.neighborhood,
    latitude: row.latitude,
    longitude: row.longitude,
    price: row.price,
    bedrooms: row.bedrooms,
    bathrooms: row.bathrooms,
    squareFeet: row.squareFeet,
    availableDate: row.availableDate ? row.availableDate.toISOString() : null,
    propertyType: row.propertyType,
    amenities: parseJsonArray(row.amenities),
    fees: parseJsonObject(row.fees),
    description: row.description,
    images: parseJsonArray(row.images).map(refreshListingImageUrl),
    providerData:
      row.providerData && typeof row.providerData === "object" && !Array.isArray(row.providerData)
        ? row.providerData as Record<string, unknown>
        : {},
    providerStatus: row.providerStatus,
    providerListedAt: row.providerListedAt?.toISOString() ?? null,
    providerLastSeenAt: row.providerLastSeenAt?.toISOString() ?? null,
    providerFetchedAt: row.providerFetchedAt?.toISOString() ?? null,
    status: row.status as ListingRecord["status"],
    createdAt: row.createdAt.toISOString(),
    updatedAt: row.updatedAt.toISOString(),
  };
}

export function mapRoommateRow(row: {
  id: string;
  boardId: string;
  linkedUserId: string | null;
  name: string;
  roleLabel: string;
  budgetMin: number | null;
  idealBudget: number | null;
  budgetMax: number | null;
  stretchBudget: number | null;
  commuteDestination: string | null;
  commuteAccess: string | null;
  preferredCommuteMinutes: number | null;
  maxCommuteMinutes: number | null;
  commutePriority: string;
  neighborhoodPriority: string;
  spacePriority: string;
  privacyPriority: string;
  preferredNeighborhoods: string | null;
  mustHaves: string | null;
  dealbreakers: string | null;
  petsRequired: boolean | null;
  accessibilityNeeds: string | null;
  preferenceSignals: Prisma.JsonValue;
  notes: string | null;
  createdAt: Date;
  updatedAt: Date;
}): RoommateRecord {
  return {
    id: row.id,
    boardId: row.boardId,
    linkedUserId: row.linkedUserId,
    name: row.name,
    roleLabel: row.roleLabel,
    budgetMin: row.budgetMin,
    idealBudget: row.idealBudget,
    budgetMax: row.budgetMax,
    stretchBudget: row.stretchBudget,
    commuteDestination: row.commuteDestination,
    commuteAccess:
      row.commuteAccess === "car"
      || row.commuteAccess === "transit"
      || row.commuteAccess === "flexible"
      || row.commuteAccess === "remote"
      || row.commuteAccess === "skip"
        ? row.commuteAccess
        : null,
    preferredCommuteMinutes: row.preferredCommuteMinutes,
    maxCommuteMinutes: row.maxCommuteMinutes,
    commutePriority: row.commutePriority as RoommateRecord["commutePriority"],
    neighborhoodPriority: row.neighborhoodPriority as RoommateRecord["neighborhoodPriority"],
    spacePriority: row.spacePriority as RoommateRecord["spacePriority"],
    privacyPriority: row.privacyPriority as RoommateRecord["privacyPriority"],
    preferredNeighborhoods: parseJsonArray(row.preferredNeighborhoods),
    mustHaves: parseJsonArray(row.mustHaves),
    dealbreakers: parseJsonArray(row.dealbreakers),
    petsRequired: row.petsRequired,
    accessibilityNeeds: parseJsonArray(row.accessibilityNeeds),
    preferenceSignals:
      row.preferenceSignals && typeof row.preferenceSignals === "object" && !Array.isArray(row.preferenceSignals)
        ? Object.fromEntries(Object.entries(row.preferenceSignals).filter((entry): entry is [string, number] => typeof entry[1] === "number"))
        : {},
    notes: row.notes,
    createdAt: row.createdAt.toISOString(),
    updatedAt: row.updatedAt.toISOString(),
  };
}

export async function ensureStarterCatalog() {
  const count = await prisma.listing.count({
    where: { sourceName: { in: ["demo_curated", "starter_catalog"] } },
  });
  if (count > 0) return;

  const now = new Date();
  await prisma.listing.createMany({
    data: buildStarterListings().map((seed) => ({
      id: randomUUID(),
      source: seed.source,
      sourceName: seed.sourceName,
      address: seed.address,
      city: seed.city,
      state: seed.state,
      neighborhood: seed.neighborhood,
      price: seed.price,
      bedrooms: seed.bedrooms,
      bathrooms: seed.bathrooms,
      squareFeet: seed.squareFeet,
      propertyType: seed.propertyType,
      amenities: json(seed.amenities),
      fees: json({
        brokerFee: null,
        applicationFee: 50,
        deposit: Math.round(seed.price * 0.75),
        utilitiesIncluded: null,
      }),
      description: seed.description,
      images: json(seed.images ?? []),
      sourceUrl: seed.sourceUrl ?? null,
      status: seed.status,
      createdAt: now,
      updatedAt: now,
    })),
  });
}

export async function addBoardEvent(boardId: string, actorType: BoardActivityRecord["actorType"], actorName: string, eventType: string, content: string) {
  await prisma.boardEvent.create({
    data: { boardId, actorType, actorName, eventType, content },
  });
}

export async function touchBoard(boardId: string) {
  await prisma.searchBoard.update({ where: { id: boardId }, data: { updatedAt: new Date() } });
}

export async function updateProfile(nextProfile: SearchProfileData) {
  await prisma.searchProfile.update({
    where: { id: nextProfile.id },
    data: {
      intent: nextProfile.intent,
      propertyType: nextProfile.propertyType,
      locations: json(nextProfile.locations),
      budgetMin: nextProfile.budgetMin,
      budgetMax: nextProfile.budgetMax,
      bedroomsPreferred: nextProfile.bedroomsPreferred,
      bedroomsFlexible: json(nextProfile.bedroomsFlexible),
      moveInTimeframe: nextProfile.moveInTimeframe,
      mustHaves: json(nextProfile.mustHaves),
      niceToHaves: json(nextProfile.niceToHaves),
      dealbreakers: json(nextProfile.dealbreakers),
      priorities: json(nextProfile.priorities),
      petsRequired: nextProfile.petsRequired,
      parkingRequired: nextProfile.parkingRequired,
      laundryRequired: nextProfile.laundryRequired,
      commuteTarget: nextProfile.commuteTarget,
      notes: encodeNotesPayload(nextProfile),
    },
  });
}

