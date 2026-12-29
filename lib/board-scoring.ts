

import type {
  BoardListingRecord,
  ListingBrowseRequest,
  ListingRecord,
  RoommateRecord,
  SearchProfileData,
  SuggestedListingRecord,
} from "@/lib/types";
import { getDemoScenarioListingIds, isDemoModeEnabled } from "@/lib/demo-mode";
import {
  parseListingBrowseRequest,
} from "@/lib/rental-logic";
import { estimateCommutes } from "@/lib/commute-service";
import { getNeighborhoodSignal } from "@/lib/neighborhood-signals";
import { prisma } from "@/lib/prisma";
import { buildStarterListings } from "@/lib/starter-listings";
import { getDemoPropertyById, getDemoPropertiesForScenario } from "@/lib/demo-properties";
import { matchDemoScenarioForProfile } from "@/lib/demo-scenarios";
import { analyzeListingForGroup } from "@/lib/listing-analysis";


import { ensureStarterCatalog, mapListingRow, starterSeedToListingRecord } from "@/lib/board-mappers";

export function scoreListing(
  profile: SearchProfileData,
  listing: ListingRecord,
  commute: {
    bestDurationMinutes: number | null;
  } | null,
) {
  let score = 0;

  if (profile.locations.length === 0 && profile.city === undefined) score += 10;
  else if (
    [...profile.locations, ...(profile.city ? [profile.city] : [])].some((location) =>
      [listing.city, listing.neighborhood].filter(Boolean).some((part) => part?.toLowerCase() === location.toLowerCase()),
    )
  ) {
    score += 40;
  } else {
    score -= 12;
  }

  if (profile.budgetMax != null && listing.price !== null) {
    if (listing.price <= profile.budgetMax) score += 35;
    else if (listing.price <= profile.budgetMax + 300) score += 12;
    else score -= 20;
  }

  if (profile.bedroomsPreferred != null && listing.bedrooms !== null) {
    if (listing.bedrooms === profile.bedroomsPreferred) score += 20;
    else if (Math.abs(listing.bedrooms - profile.bedroomsPreferred) <= 1) score += 8;
    else score -= 10;
  }

  if (profile.laundryRequired && listing.amenities.includes("laundry")) score += 10;
  if (profile.parkingRequired && listing.amenities.includes("parking")) score += 8;
  if (profile.petsRequired && listing.amenities.includes("pet friendly")) score += 8;
  if (listing.squareFeet) score += Math.min(12, Math.round(listing.squareFeet / 120));
  if (listing.status === "active") score += 6;
  if (listing.status === "unknown") score -= 4;
  if (listing.status === "saved_only") score -= 6;

  if (commute && commute.bestDurationMinutes !== null) {
    const commuteWeight = profile.priorities.includes("commute") ? 1 : 0.55;
    if (commute.bestDurationMinutes <= 20) score += Math.round(18 * commuteWeight);
    else if (commute.bestDurationMinutes <= 35) score += Math.round(12 * commuteWeight);
    else if (commute.bestDurationMinutes <= 50) score += Math.round(6 * commuteWeight);
    else if (commute.bestDurationMinutes >= 70) score -= Math.round(8 * commuteWeight);
  }

  return score;
}

export function describeListingFit(
  profile: SearchProfileData,
  listing: ListingRecord,
  score: number,
  commute: {
    bestDurationMinutes: number | null;
    bestDistanceMiles: number | null;
    bestOriginLabel: string | null;
  } | null,
  neighborhoodSignal: {
    tags: string[];
    summary: string;
  } | null,
) {
  const withinBudget = profile.budgetMax != null && listing.price !== null ? listing.price <= profile.budgetMax : null;
  const locationLabel = [listing.neighborhood, listing.city].filter(Boolean).join(", ") || "this area";
  const priceLabel = listing.price ? `$${listing.price.toLocaleString()}` : "price still unclear";
  const priorities = profile.priorities;
  const commuteLine =
    commute && commute.bestDurationMinutes !== null
      ? ` The strongest commute read is about ${commute.bestDurationMinutes} min${commute.bestOriginLabel ? ` to ${commute.bestOriginLabel}` : ""}.`
      : "";
  const neighborhoodLine = neighborhoodSignal ? ` ${neighborhoodSignal.summary}` : "";

  if (score >= 85) {
    return {
      fitLabel: "best practical fit" as const,
      fitReason: `${locationLabel} is landing as one of the cleanest practical matches in the starter catalog.${commuteLine}${neighborhoodLine}`,
      tradeoffSummary: `It lines up well on the basics, especially ${withinBudget ? "budget" : "overall balance"}, and it should be one of the first places your group reviews together.`,
    };
  }

  if (score >= 55) {
    return {
      fitLabel: "worth a look" as const,
      fitReason: `${locationLabel} looks viable enough to keep in the first pass, especially if ${priorities[0] ?? "flexibility"} matters most.${commuteLine}${neighborhoodLine}`,
      tradeoffSummary: `At ${priceLabel}, this is not a slam dunk, but it feels real enough to put in front of roommates instead of dismissing immediately.`,
    };
  }

  if (score >= 30) {
    return {
      fitLabel: "stretch option" as const,
      fitReason: `${locationLabel} starts to look more like a compromise than a clean fit.${commuteLine}${neighborhoodLine}`,
      tradeoffSummary: "This one probably needs a strong reason to survive, like better space or a better building setup than the safer group options.",
    };
  }

  return {
    fitLabel: "risky but interesting" as const,
    fitReason: `${locationLabel} has enough mismatch or uncertainty that I would treat it cautiously.${commuteLine}${neighborhoodLine}`,
    tradeoffSummary: "This feels more like a curiosity card than a core target unless the group loosens up.",
  };
}

export function getCommuteAnchors(roommates: RoommateRecord[]) {
  const anchors: Array<{ label: string; query: string }> = [];

  for (const roommate of roommates) {
    if (roommate.commuteDestination) {
      anchors.push({ label: roommate.name, query: roommate.commuteDestination });
    }
  }

  return Array.from(new Map(anchors.map((anchor) => [`${anchor.label}:${anchor.query}`.toLowerCase(), anchor])).values()).slice(0, 3);
}

export async function getSuggestedListings(
  profile: SearchProfileData,
  boardListings: BoardListingRecord[],
  roommates: RoommateRecord[],
  includeCommutes: boolean,
): Promise<SuggestedListingRecord[]> {
  if (isDemoModeEnabled()) {
    await ensureStarterCatalog();
    const scenario = matchDemoScenarioForProfile(profile);
    if (scenario) {
      const existingByListingId = new Map(
        boardListings.map((entry) => [entry.listingId, { id: entry.id, status: entry.userStatus }] as const),
      );
      const scenarioIds = scenario.listingIds;
      const normalizedStarterListings = buildStarterListings();
      const scenarioSeeds = scenarioIds
        .map((id) => normalizedStarterListings.find((seed) => seed.id === id))
        .filter((seed): seed is NonNullable<(typeof normalizedStarterListings)[number]> => Boolean(seed));
      const fallbackScenarioProperties = getDemoPropertiesForScenario(scenario.id);
      const scenarioListings =
        scenarioSeeds.length > 0
          ? scenarioSeeds.map((seed, index) => ({
              seed,
              property: getDemoPropertyById(seed.id ?? `seed-${index}`),
            }))
          : fallbackScenarioProperties.map((property, index) => ({
              seed: normalizedStarterListings.find((entry) => entry.id === property.id) ?? {
                id: property.id,
                source: "api" as const,
                sourceName: property.sourceName?.trim() || "demo_property",
                sourceUrl: property.sourceUrl?.trim() || null,
                city: property.city,
                state: property.state,
                neighborhood: property.neighborhood,
                address: property.address,
                price: property.price,
                bedrooms: property.bedrooms,
                bathrooms: property.bathrooms,
                squareFeet: property.squareFeet,
                propertyType: property.propertyType,
                amenities: property.amenities,
                description: property.description,
                images: property.images,
                status: "active" as const,
              },
              property,
            }));

      return scenarioListings
        .map(({ seed, property }, index) => {
          const listing = starterSeedToListingRecord(seed, index);
          const existing = existingByListingId.get(listing.id) ?? null;
          const commute = {
            listingId: listing.id,
            bestDurationMinutes: property?.demoCommuteMinutes ?? null,
            bestDistanceMiles: property?.demoCommuteMiles ?? null,
            bestOriginLabel: property?.demoCommuteLabel ?? null,
            evaluatedAnchors: property?.demoCommuteLabel ? [property.demoCommuteLabel] : [],
            routes: property?.demoCommuteLabel
              ? [{
                  originLabel: property.demoCommuteLabel,
                  durationMinutes: property.demoCommuteMinutes ?? null,
                  distanceMiles: property.demoCommuteMiles ?? null,
                }]
              : [],
          };

          return {
            listing,
            existingBoardListingId: existing?.id ?? null,
            existingStatus: existing?.status ?? null,
            fitLabel: property?.demoFitLabel ?? "worth a look",
            fitReason:
              property?.demoFitReason ??
              `${listing.neighborhood}, ${listing.city} is one of the curated demo options for this exact search.`,
            tradeoffSummary:
              property?.demoTradeoffSummary ??
              "This is a demo-mode listing, so the workspace is presenting a staged recommendation instead of a live match.",
            commute,
            neighborhoodSignal: getNeighborhoodSignal(listing.city, listing.neighborhood),
            analysis: analyzeListingForGroup({
              listing,
              members: roommates,
              routes: commute.routes,
              sourceConfirmed: false,
            }),
          };
        })
        .filter((entry) => entry.existingStatus === null);
    }
  }

  const listings = isDemoModeEnabled()
    ? buildStarterListings().map(starterSeedToListingRecord)
    : (
        await prisma.listing.findMany({
          where: {
            source: "api",
            sourceName: "rentcast",
            NOT: { status: "removed" },
          },
          orderBy: { updatedAt: "desc" },
          take: 500,
        })
      ).map(mapListingRow);

  const existingByListingId = new Map(
    boardListings.map((entry) => [entry.listingId, { id: entry.id, status: entry.userStatus }] as const),
  );

  const scenarioListingIds = isDemoModeEnabled() ? new Set(getDemoScenarioListingIds(profile)) : null;
  const commuteAnchors = getCommuteAnchors(roommates);
  const commuteEstimates = !includeCommutes || isDemoModeEnabled()
    ? listings.map((listing) => ({
        listingId: listing.id,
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
        listings: listings.map((listing) => ({
          listingId: listing.id,
          address: listing.address,
          city: listing.city,
          neighborhood: listing.neighborhood,
        })),
      });
  const commuteByListingId = new Map(commuteEstimates.map((entry) => [entry.listingId, entry]));

  return listings
    .map((listing) => {
      const commute = commuteByListingId.get(listing.id) ?? null;
      const neighborhoodSignal = getNeighborhoodSignal(listing.city, listing.neighborhood);
      const score = scoreListing(profile, listing, commute);
      const fit = describeListingFit(profile, listing, score, commute, neighborhoodSignal);
      const existing = existingByListingId.get(listing.id) ?? null;

      return {
        listing,
        score,
        existingBoardListingId: existing?.id ?? null,
        existingStatus: existing?.status ?? null,
        fitLabel: fit.fitLabel,
        fitReason: fit.fitReason,
        tradeoffSummary: fit.tradeoffSummary,
        commute,
        neighborhoodSignal,
        analysis: analyzeListingForGroup({
          listing,
          members: roommates,
          routes: commute?.routes ?? [],
          sourceConfirmed: false,
        }),
      };
    })
    .filter((entry) => entry.score > 0 && entry.existingStatus === null)
    .sort((left, right) => {
      if (scenarioListingIds && scenarioListingIds.size > 0) {
        const leftPinned = scenarioListingIds.has(left.listing.id) ? 1 : 0;
        const rightPinned = scenarioListingIds.has(right.listing.id) ? 1 : 0;
        if (leftPinned !== rightPinned) return rightPinned - leftPinned;
      }
      return right.score - left.score;
    })
    .slice(0, 500)
    .map(({ score: _score, ...entry }) => entry);
}

function hashString(value: string) {
  let hash = 2166136261;
  for (let index = 0; index < value.length; index += 1) {
    hash ^= value.charCodeAt(index);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
}

function reorderForRequest(listings: SuggestedListingRecord[], request: ListingBrowseRequest | null) {
  if (!request) return listings;
  const seedBase = `${request.requestIndex}:${request.message.toLowerCase()}`;

  return [...listings].sort((left, right) => {
    const leftSeed = hashString(`${seedBase}:${left.listing.id}`);
    const rightSeed = hashString(`${seedBase}:${right.listing.id}`);
    return rightSeed - leftSeed;
  });
}

export function getBrowseRequests(messages: Array<{ role: string; content: string }>) {
  const requests: ListingBrowseRequest[] = [];
  let previousCount = 12;

  for (const [index, message] of messages.filter((entry) => entry.role === "user").entries()) {
    const request = parseListingBrowseRequest(message.content, index + 1, previousCount);
    if (!request) continue;
    requests.push(request);
    previousCount = request.count;
  }

  return requests;
}

export function buildDeckListings(listings: SuggestedListingRecord[], requests: ListingBrowseRequest[]) {
  const currentRequest = requests.at(-1) ?? null;
  const ordered = reorderForRequest(listings, currentRequest);
  if (!currentRequest) return ordered.slice(0, 12);

  const batchSize = currentRequest.count;
  let offset = 0;
  let previousCount = 0;

  for (const request of requests) {
    if (request.isMoreRequest && previousCount > 0) offset += previousCount;
    else offset = 0;
    previousCount = request.count;
  }

  return ordered.slice(offset, offset + batchSize);
}

