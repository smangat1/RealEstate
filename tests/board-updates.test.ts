import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import test from "node:test";

const read = (path: string) => {
  const group: Record<string, string[]> = {
    "lib/board-data.ts": ['lib/board-mappers.ts', 'lib/board-scoring.ts', 'lib/board-members.ts', 'lib/board-listings.ts', 'lib/board-data.ts'],
    "ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift": ['ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+AuthAndSession.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+Onboarding.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+BoardAndListings.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+ChatSafetyFinance.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+PersistenceAndSync.swift'],
    "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift": ['ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapComponents.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedListingDetailView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedGroupAndChatView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSettingsAndSafetyView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift'],
  };
  return (group[path] ?? [path]).map((p) => readFileSync(resolve(process.cwd(), p), "utf8")).join("\n");
};

const boardData = read("lib/board-data.ts");
const updateRoute = read("app/api/mobile/boards/[id]/updates/route.ts");
const appModel = read("ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift");
const workspace = read(
  "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift",
);

test("group messages are persisted in the same timeline the Group screen renders", () => {
  const updateWrite = boardData.slice(
    boardData.indexOf("export async function addManualBoardUpdate"),
    boardData.indexOf("export async function addBoardDecision"),
  );
  assert.match(updateWrite, /prisma\.chatMessage\.create/);
  assert.match(updateWrite, /role: "user"/);
  assert.match(updateWrite, /authorUserId: actor\.userId/);
  assert.match(updateWrite, /content: message/);
  assert.match(updateRoute, /\{ userId: user\.id, authorName: user\.displayName \}/);
});

test("native group messages post optimistically and restore failed text", () => {
  assert.match(appModel, /var isPostingBoardUpdate = false/);
  assert.match(appModel, /id: temporaryID[\s\S]*content: message/);
  assert.match(appModel, /board\.chatMessages\.removeAll \{ \$0\.id == temporaryID \}/);
  assert.match(appModel, /Your message was put back in the composer/);
  assert.match(workspace, /let posted = await appModel\.addBoardUpdate\(message\)/);
  assert.match(workspace, /if !posted \{[\s\S]*updateDraft = message/);
  assert.match(workspace, /if appModel\.isPostingBoardUpdate[\s\S]*ProgressView\(\)/);
});
