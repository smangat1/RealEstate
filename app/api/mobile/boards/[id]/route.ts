import { NextResponse } from "next/server";
import { z } from "zod";

import { getBoardPageData, renameBoard, saveBoardProfile } from "@/lib/board-data";
import { isCommunityRuleError, sharedContentWarning } from "@/lib/content-filter";
import { requireMobileAppUser } from "@/lib/mobile-auth";
import { buildMobileBoardPayload } from "@/lib/mobile-payloads";
import { sendOperationalAlert } from "@/lib/monitoring";
import { createOnboardingDraftProfile } from "@/lib/onboarding-flow";
import type { RentalProfile } from "@/lib/types";

const rentalReadinessSchema = z
  .object({
    hasOfferLetter: z.boolean().optional(),
    needsGuarantor: z.boolean().optional(),
    hasProofOfIncome: z.boolean().optional(),
    incomeProofType: z.enum(["pay_stubs", "employment_letter", "tax_returns", "bank_statements", "guarantor", "unsure"]).optional(),
    documentStatus: z.enum(["ready", "can_request", "not_started"]).optional(),
    usesGuarantor: z.boolean().optional(),
  })
  .partial();

const profileSchema = z.object({
  id: z.string().min(0).max(120).optional(),
  boardId: z.string().min(0).max(120).optional(),
  name: z.string().max(160),
  email: z.string().email().optional(),
  city: z.string().max(160).optional(),
  moveInDate: z.string().max(120).optional(),
  budgetMin: z.number().finite().nonnegative().optional(),
  budgetMax: z.number().finite().nonnegative().optional(),
  stretchBudget: z.number().finite().nonnegative().optional(),
  neighborhoods: z.array(z.string().max(120)).max(20),
  commuteTarget: z.string().max(160).optional(),
  commuteAccess: z.enum(["car", "transit", "flexible", "remote", "skip"]).optional(),
  minCommuteMinutes: z.number().int().nonnegative().max(300).optional(),
  maxCommuteMinutes: z.number().int().nonnegative().max(300).optional(),
  mustHaves: z.array(z.string().max(120)).max(30),
  dealbreakers: z.array(z.string().max(120)).max(30),
  niceToHaves: z.array(z.string().max(120)).max(30),
  priorities: z.array(z.string().max(120)).max(20),
  pets: z.boolean().optional(),
  parking: z.boolean().optional(),
  groupSize: z.number().int().positive().max(20).optional(),
  hasRoommates: z.boolean().optional(),
  rentalReadiness: rentalReadinessSchema.optional(),
  advisorFinancialMode: z.enum(["available_on_request", "provided", "template"]).optional(),
  advisorIncomeMultiple: z.string().trim().max(40).nullable().optional(),
  advisorCreditScore: z.string().trim().max(40).nullable().optional(),
  advisorSetupCompletedAt: z.string().datetime().nullable().optional(),
  advisorSetupVersion: z.number().int().min(1).max(20).optional(),
  completionStatus: z.enum(["incomplete", "complete", "confirmed"]),
  notes: z.string().max(5000).nullable().optional(),
  createdAt: z.string().max(80),
  updatedAt: z.string().max(80),
  intent: z.enum(["rent", "buy"]).nullable().optional(),
  propertyType: z.enum(["apartment", "house", "condo", "room", "unknown"]).nullable().optional(),
  locations: z.array(z.string().max(160)).max(20),
  bedroomsPreferred: z.number().int().nonnegative().max(20).nullable().optional(),
  bedroomsFlexible: z.array(z.string().max(80)).max(20),
  moveInTimeframe: z.string().max(120).nullable().optional(),
  petsRequired: z.boolean().nullable().optional(),
  parkingRequired: z.boolean().nullable().optional(),
  laundryRequired: z.boolean().nullable().optional(),
});

const boardTitleSchema = z.object({ title: z.string().trim().min(1).max(160) });

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    const boardData = await getBoardPageData(id, user.id, {
      includeSuggestedListings: false,
      includeCommutes: false,
    });

    if (!boardData) {
      return NextResponse.json({ error: "Board not found." }, { status: 404 });
    }

    return NextResponse.json({
      board: buildMobileBoardPayload(boardData),
      profile: boardData.profile,
      completion: boardData.completion,
      missingFields: boardData.missingFields,
    });
  } catch (error) {
    await sendOperationalAlert(error, { area: "mobile_api", operation: "load_board", requestId: request.headers.get("x-homeboard-request-id") });
    const message = error instanceof Error ? error.message : "Unauthorized";
    return NextResponse.json(
      { error: message === "MOBILE_AUTH_REQUIRED" ? "Unauthorized" : "Unable to load board." },
      { status: message === "MOBILE_AUTH_REQUIRED" ? 401 : 500 },
    );
  }
}

export async function PATCH(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    const rawBody = await request.json().catch(() => null);
    const parsed = profileSchema.safeParse(rawBody?.profile);

    if (!parsed.success) {
      return NextResponse.json({ error: "Invalid profile payload." }, { status: 400 });
    }

    const profile: RentalProfile = {
      ...createOnboardingDraftProfile({
        name: parsed.data.name || user.displayName,
        email: parsed.data.email || user.email,
      }),
      ...parsed.data,
      id: parsed.data.id || "mobile-profile",
      boardId: parsed.data.boardId || id,
      name: parsed.data.name || user.displayName,
      email: parsed.data.email || user.email,
    };

    await saveBoardProfile(id, user.id, profile);
    const boardData = await getBoardPageData(id, user.id, {
      includeSuggestedListings: false,
      includeCommutes: false,
    });

    if (!boardData) {
      return NextResponse.json({ error: "Board not found." }, { status: 404 });
    }

    return NextResponse.json({
      board: buildMobileBoardPayload(boardData),
      profile: boardData.profile,
      completion: boardData.completion,
      missingFields: boardData.missingFields,
    });
  } catch (error) {
    await sendOperationalAlert(error, { area: "mobile_api", operation: "save_board_brief", requestId: request.headers.get("x-homeboard-request-id") });
    const message = error instanceof Error ? error.message : "Unable to save board brief.";
    const status = message === "MOBILE_AUTH_REQUIRED" ? 401 : isCommunityRuleError(error) ? 400 : 500;
    return NextResponse.json(
      { error: status === 401 ? "Unauthorized" : status === 400 ? sharedContentWarning : "Unable to save board brief." },
      { status },
    );
  }
}

export async function PUT(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    const current = await getBoardPageData(id, user.id, {
      includeSuggestedListings: false,
      includeCommutes: false,
    });
    if (!current) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    const parsed = boardTitleSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return NextResponse.json({ error: "Invalid board title." }, { status: 400 });
    await renameBoard(id, user.id, parsed.data.title);
    const next = await getBoardPageData(id, user.id, {
      includeSuggestedListings: false,
      includeCommutes: false,
    });
    if (!next) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    return NextResponse.json({ board: buildMobileBoardPayload(next), profile: next.profile, missingFields: next.missingFields });
  } catch (error) {
    await sendOperationalAlert(error, { area: "mobile_api", operation: "rename_board", requestId: request.headers.get("x-homeboard-request-id") });
    const message = error instanceof Error ? error.message : "Unable to rename board.";
    const status = message === "MOBILE_AUTH_REQUIRED" ? 401 : isCommunityRuleError(error) ? 400 : 500;
    return NextResponse.json(
      { error: status === 401 ? "Unauthorized" : status === 400 ? sharedContentWarning : "Unable to rename board." },
      { status },
    );
  }
}
