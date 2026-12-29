import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import test from "node:test";

function source(path: string) {
  const group: Record<string, string[]> = {
    "lib/board-data.ts": ['lib/board-mappers.ts', 'lib/board-scoring.ts', 'lib/board-members.ts', 'lib/board-listings.ts', 'lib/board-data.ts'],
    "ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift": ['ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+AuthAndSession.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+Onboarding.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+BoardAndListings.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+ChatSafetyFinance.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+PersistenceAndSync.swift'],
    "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift": ['ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapComponents.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedListingDetailView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedGroupAndChatView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSettingsAndSafetyView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift'],
  };
  return (group[path] ?? [path]).map((p) => readFileSync(resolve(process.cwd(), p), "utf8")).join("\n");
}

const boardExperience = source("components/board-experience.tsx");
const boardPage = source("app/boards/[id]/page.tsx");
const settingsPage = source("app/settings/page.tsx");
const boardData = source("lib/board-data.ts");

test("the laptop board imports exact links without a suggestion popup", () => {
  assert.doesNotMatch(boardExperience, /MatchDeck|isDeckOpen|Open match deck/);
  assert.match(boardExperience, /id="link-import-section"/);
  assert.match(boardExperience, /action=\{addListingAction\}/);
  assert.match(boardExperience, /name="method" value="pasted_link"/);
  assert.match(boardExperience, /name="sourceUrl"/);
});

test("board pages skip unused suggestion inventory and retain imported URLs", () => {
  assert.match(boardPage, /includeSuggestedListings:\s*false/);
  assert.match(settingsPage, /includeSuggestedListings:\s*false/);
  assert.match(boardData, /sourceUrl:\s*normalizedSourceUrl/);
});
