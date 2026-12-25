import { NextResponse } from "next/server";

import { assertThrottle, isThrottleError } from "@/lib/action-throttle";
import { DEMO_BOARD_TITLE, DEMO_OWNER_EMAIL } from "@/lib/demo-roommate-seed";
import { prisma } from "@/lib/prisma";
import { supabaseAdmin } from "@/lib/supabase/admin";

const REVIEWER_EMAIL = DEMO_OWNER_EMAIL;

function clientIp(request: Request) {
  const forwarded = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return forwarded || request.headers.get("x-real-ip")?.trim() || "unknown";
}

export async function POST(request: Request) {
  try {
    assertThrottle({
      scope: "mobile-review-session-ip",
      key: clientIp(request),
      limit: 10,
      windowMs: 10 * 60 * 1_000,
      message: "Too many review session attempts. Please wait a few minutes.",
    });
    assertThrottle({
      scope: "mobile-review-session-global",
      key: "global",
      limit: 40,
      windowMs: 10 * 60 * 1_000,
      message: "Review sign-in is temporarily busy. Please try again shortly.",
    });

    const body = await request.json().catch(() => ({})) as { inviteCode?: unknown };
    const inviteCode = typeof body.inviteCode === "string"
      ? body.inviteCode.trim().toUpperCase()
      : "";
    const demoInviteCode = (process.env.DEMO_BOARD_INVITE_CODE ?? "REVIEW2026")
      .trim()
      .toUpperCase();

    if (!inviteCode || inviteCode !== demoInviteCode) {
      return NextResponse.json({ error: "This review invitation is not available." }, { status: 404 });
    }

    const invitation = await prisma.boardInvitation.findUnique({
      where: { inviteCode },
      select: {
        status: true,
        board: { select: { title: true } },
      },
    });
    if (invitation?.status !== "pending" || invitation.board.title !== DEMO_BOARD_TITLE) {
      return NextResponse.json({ error: "This review invitation is not available." }, { status: 404 });
    }

    const { data: linkData, error: linkError } = await supabaseAdmin.auth.admin.generateLink({
      type: "magiclink",
      email: REVIEWER_EMAIL,
      options: { data: { displayName: "App Review" } },
    });
    if (linkError || !linkData.properties?.hashed_token) {
      throw linkError ?? new Error("Unable to create the review session link.");
    }

    const verificationType = linkData.properties.verification_type;
    if (verificationType !== "signup" && verificationType !== "magiclink") {
      throw new Error("Unexpected review session verification type.");
    }

    const { data: authData, error: authError } = await supabaseAdmin.auth.verifyOtp({
      token_hash: linkData.properties.hashed_token,
      type: verificationType,
    });
    if (authError || !authData.session || !authData.user) {
      throw authError ?? new Error("Unable to verify the review session.");
    }

    await prisma.user.updateMany({
      where: {
        OR: [
          { authUserId: authData.user.id },
          { email: { equals: REVIEWER_EMAIL, mode: "insensitive" } },
        ],
      },
      data: { isDemoAccount: true },
    });

    const metadataName = authData.user.user_metadata?.displayName;
    const displayName = typeof metadataName === "string" && metadataName.trim()
      ? metadataName.trim()
      : "App Review";

    return NextResponse.json({
      accessToken: authData.session.access_token,
      refreshToken: authData.session.refresh_token,
      userId: authData.user.id,
      email: authData.user.email ?? REVIEWER_EMAIL,
      displayName,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unable to continue with the review invitation.";
    return NextResponse.json(
      { error: isThrottleError(error) ? message : "Unable to continue with the review invitation." },
      { status: isThrottleError(error) ? 429 : 500 },
    );
  }
}
