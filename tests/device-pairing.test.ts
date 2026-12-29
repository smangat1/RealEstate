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

const schema = read("prisma/schema.prisma");
const migration = read("prisma/migrations/20260813130000_device_pairing/migration.sql");
const pairingLibrary = read("lib/device-pairing.ts");
const createRoute = read("app/api/mobile/device-pairings/route.ts");
const statusRoute = read("app/api/mobile/device-pairings/[id]/route.ts");
const approvalRoute = read("app/api/mobile/device-pairings/[id]/approve/route.ts");
const completionRoute = read("app/api/mobile/device-pairings/[id]/complete/route.ts");
const sharedClient = read(
  "ios/HomeboardNative/HomeboardNative/Shared/HomeboardExtensionSync.swift",
);
const macApp = read("ios/HomeboardNative/HomeboardMac/HomeboardMacApp.swift");
const phonePairingView = read(
  "ios/HomeboardNative/HomeboardNative/Sources/MacDevicePairingView.swift",
);
const appModel = read("ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift");
const workspace = read(
  "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift",
);
const infoPlist = read("ios/HomeboardNative/HomeboardNative/Info.plist");
const packageManifest = read("package.json");

test("device pairing persists only hashed short-lived challenge secrets", () => {
  assert.match(schema, /enum DevicePairingStatus/);
  assert.match(schema, /model DevicePairing/);
  assert.match(schema, /clientSecretHash\s+String\s+@unique/);
  assert.match(schema, /approvalCodeHash\s+String/);
  assert.match(schema, /expiresAt\s+DateTime/);
  assert.match(schema, /approvalAttempts\s+Int\s+@default\(0\)/);
  assert.match(migration, /CREATE TABLE "DevicePairing"/);
  assert.match(pairingLibrary, /3 \* 60 \* 1000/);
  assert.match(pairingLibrary, /timingSafeEqual/);
  assert.match(pairingLibrary, /DEVICE_PAIRING_MAX_APPROVAL_ATTEMPTS = 5/);
});

test("deployments regenerate Prisma after schema changes", () => {
  assert.match(packageManifest, /"prebuild": "prisma generate"/);
  assert.match(packageManifest, /"postinstall": "prisma generate"/);
});

test("the QR never contains the Mac polling secret or an existing phone session", () => {
  assert.match(createRoute, /clientSecretHash: z\.string\(\)\.regex/);
  assert.match(createRoute, /approvalCodeHash: hashDevicePairingValue\(approvalCode\)/);
  assert.match(createRoute, /deepLink: devicePairingDeepLink/);
  assert.match(pairingLibrary, /new URLSearchParams\(\{ id, code: approvalCode, device: deviceName \}\)/);
  assert.doesNotMatch(pairingLibrary, /clientSecret/);
  assert.match(sharedClient, /SecRandomCopyBytes/);
  assert.match(sharedClient, /clientSecretHash: sha256Hex\(clientSecret\)/);
  assert.match(sharedClient, /X-Homeboard-Pairing-Secret/);
  assert.match(statusRoute, /matchesDevicePairingHash\(clientSecret, pairing\.clientSecretHash\)/);
});

test("phone approval mints a separate one-time Supabase session for the Mac", () => {
  assert.match(approvalRoute, /requireMobileAppUser\(request\)/);
  assert.match(approvalRoute, /status: "approving"/);
  assert.match(approvalRoute, /auth\.admin\.generateLink/);
  assert.match(approvalRoute, /type: "magiclink"/);
  assert.match(approvalRoute, /data\.properties\.hashed_token/);
  assert.match(sharedClient, /path: "auth\/v1\/verify"/);
  assert.match(sharedClient, /var type = "magiclink"/);
  assert.match(sharedClient, /HomeboardSharedAuthStore\.save\(context\)/);
  assert.match(completionRoute, /requireMobileAppUser\(request\)/);
  assert.match(completionRoute, /pairing\.userId !== user\.id/);
  assert.match(completionRoute, /tokenHash: null/);
});

test("Mac and iPhone expose the complete QR pairing workflow", () => {
  assert.match(macApp, /CIFilter\.qrCodeGenerator\(\)/);
  assert.match(macApp, /startDevicePairing\(\)/);
  assert.match(macApp, /pollDevicePairing/);
  assert.match(macApp, /MATCH CODE/);
  assert.match(macApp, /Open Homeboard → Settings → Connect a Mac/);
  assert.match(phonePairingView, /DataScannerViewController/);
  assert.match(phonePairingView, /\.barcode\(symbologies: \[\.qr\]\)/);
  assert.match(phonePairingView, /MAKE SURE THIS MATCHES THE MAC/);
  assert.match(phonePairingView, /ShareLink/);
  assert.match(phonePairingView, /Send Mac setup link/);
  assert.match(phonePairingView, /appModel\.approveMacPairing/);
  assert.match(appModel, /MacDevicePairingRequest\(url: url\)/);
  assert.match(workspace, /title: "Connect a Mac"/);
  assert.match(infoPlist, /NSCameraUsageDescription/);
  assert.match(infoPlist, /scan a QR code that connects your Mac/);
});
