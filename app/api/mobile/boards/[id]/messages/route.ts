import { after, NextResponse } from "next/server";
import { z } from "zod";

import { assertThrottle, isThrottleError } from "@/lib/action-throttle";
import { notifyBoardChat } from "@/lib/apns";
import { COMMUNITY_RULES_MESSAGE, getBoardPageData, sendChat } from "@/lib/board-data";
import {
  InvalidChatReplyTargetError,
  storeChatReplyLink,
  validateChatReplyTarget,
} from "@/lib/chat-replies";
import { checkObjectionableText } from "@/lib/content-filter";
import { requireMobileAppUser } from "@/lib/mobile-auth";
import { buildMobileBoardPayload } from "@/lib/mobile-payloads";
import { sendOperationalAlert } from "@/lib/monitoring";
import { prisma } from "@/lib/prisma";

const schema = z.object({
  content: z.string().trim().min(1).max(4000),
  messageId: z.string().uuid().optional(),
  replyToMessageId: z.string().trim().min(1).max(64).optional(),
});

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const user = await requireMobileAppUser(request);
    const { id } = await context.params;
    assertThrottle({
      scope: "mobile-board-message",
      key: `${user.id}:${id}`,
      limit: 30,
      windowMs: 60 * 1_000,
      message: "Messages are being sent too quickly. Please wait a moment.",
    });
    const parsed = schema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return NextResponse.json({ error: "Message cannot be empty." }, { status: 400 });
    const boardData = await getBoardPageData(id, user.id);
    if (!boardData) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    if (checkObjectionableText(parsed.data.content).isObjectionable) {
      return NextResponse.json({ error: COMMUNITY_RULES_MESSAGE }, { status: 400 });
    }
    const rawReplyTarget = parsed.data.replyToMessageId
      ? await prisma.chatMessage.findUnique({
        where: { id: parsed.data.replyToMessageId },
        select: {
          id: true,
          boardId: true,
          role: true,
        },
      })
      : null;
    try {
      validateChatReplyTarget(
        id,
        parsed.data.replyToMessageId,
        rawReplyTarget
          ? {
            id: rawReplyTarget.id,
            boardId: rawReplyTarget.boardId,
            role: String(rawReplyTarget.role),
          }
          : null,
      );
    } catch (error) {
      if (error instanceof InvalidChatReplyTargetError) {
        return NextResponse.json({ error: error.message }, { status: 400 });
      }
      throw error;
    }

    const sentMessage = await sendChat(
      id,
      parsed.data.content,
      { userId: user.id, authorName: user.displayName },
      { messageId: parsed.data.messageId },
    );
    await storeChatReplyLink({
      boardId: id,
      messageId: sentMessage.id,
      replyToMessageId: parsed.data.replyToMessageId,
      create: (args) => prisma.chatMessageReply.create(args),
      diagnostic: (event) => console.info(`[Homeboard][ChatReply] ${event}`),
    });
    after(async () => {
      try {
        await notifyBoardChat({
          boardId: id,
          authorUserId: user.id,
          authorName: user.displayName,
          content: parsed.data.content,
        });
      } catch (error) {
        await sendOperationalAlert(error, {
          area: "push",
          operation: "notify_board_message",
          severity: "error",
        });
      }
    });
    const next = await getBoardPageData(id, user.id);
    if (!next) return NextResponse.json({ error: "Board not found." }, { status: 404 });
    return NextResponse.json({
      board: buildMobileBoardPayload(next),
      profile: next.profile,
      missingFields: next.missingFields,
    });
  } catch (error) {
    await sendOperationalAlert(error, {
      area: "mobile_api",
      operation: "post_board_message",
      requestId: request.headers.get("x-homeboard-request-id"),
    });
    const message = error instanceof Error ? error.message : "Unable to send message.";
    return NextResponse.json(
      {
        error: message === "MOBILE_AUTH_REQUIRED"
          ? "Unauthorized"
          : isThrottleError(error)
            ? message
            : "Unable to send message.",
      },
      { status: message === "MOBILE_AUTH_REQUIRED" ? 401 : isThrottleError(error) ? 429 : 500 },
    );
  }
}
