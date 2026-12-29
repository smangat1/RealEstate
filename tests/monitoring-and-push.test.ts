import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (path: string) => {
  const group: Record<string, string[]> = {
    "lib/board-data.ts": ['lib/board-mappers.ts', 'lib/board-scoring.ts', 'lib/board-members.ts', 'lib/board-listings.ts', 'lib/board-data.ts'],
    "ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift": ['ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+AuthAndSession.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+Onboarding.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+BoardAndListings.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+ChatSafetyFinance.swift', 'ios/HomeboardNative/HomeboardNative/Sources/AppModel+PersistenceAndSync.swift'],
    "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift": ['ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapComponents.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedListingDetailView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedGroupAndChatView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedSettingsAndSafetyView.swift', 'ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift'],
  };
  return (group[path] ?? [path]).map((p) => readFileSync(resolve(root, p), "utf8")).join("\n");
};

test("web and server failures are connected to privacy-safe Sentry monitoring", () => {
  const packageJson = read("package.json");
  const instrumentation = read("instrumentation.ts");
  const client = read("instrumentation-client.ts");
  const server = read("sentry.server.config.ts");
  const privacy = read("lib/sentry-privacy.ts");
  const monitoring = read("lib/monitoring.ts");
  const globalError = read("app/global-error.tsx");
  const healthWorkflow = read(".github/workflows/production-health.yml");
  const healthRoute = read("app/api/health/route.ts");

  assert.match(packageJson, /"@sentry\/nextjs"/);
  assert.match(instrumentation, /Sentry\.captureRequestError/);
  assert.match(client, /sendDefaultPii: false/);
  assert.match(client, /beforeSend: scrubSentryEvent/);
  assert.match(privacy, /delete event\.request\.data/);
  assert.match(privacy, /\/invite\/\[redacted\]/);
  assert.match(server, /sendDefaultPii: false/);
  assert.match(monitoring, /HOMEBOARD_ALERT_WEBHOOK_URL/);
  assert.match(monitoring, /x-homeboard-request-id|homeboard\.request_id/);
  assert.match(globalError, /Sentry\.captureException\(error\)/);
  assert.match(healthWorkflow, /cron: "\*\/10 \* \* \* \*"/);
  assert.match(healthWorkflow, /\/api\/health/);
  assert.match(healthWorkflow, /body\.ok===false/);
  assert.match(healthRoute, /const betaReady = ok/);
  assert.match(healthRoute, /runtime\.boardChatPushConfigured/);
});

test("native crash and hang diagnostics are retained until authenticated upload", () => {
  const nativeApp = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardNativeApp.swift");
  const appModel = read("ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift");
  const api = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardAPI.swift");
  const route = read("app/api/mobile/diagnostics/route.ts");

  assert.match(nativeApp, /import MetricKit/);
  assert.match(nativeApp, /MXMetricManager\.shared\.add\(self\)/);
  assert.match(nativeApp, /didReceive\(_ payloads: \[MXDiagnosticPayload\]\)/);
  assert.match(nativeApp, /PendingNativeDiagnostics\.append/);
  assert.match(appModel, /uploadPendingNativeDiagnostics/);
  assert.match(api, /\/api\/mobile\/diagnostics/);
  assert.match(route, /scope\.addAttachment/);
  assert.match(route, /metrickit_diagnostic/);
  assert.doesNotMatch(route, /email|boardId|listing|comment|preference/);
});

test("API failures and build versions stay internal without exposing secrets", () => {
  const health = read("app/api/health/route.ts");
  const buildInfo = read("lib/build-info.ts");
  const envContract = read("scripts/check-env-contract.ts");
  const api = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardAPI.swift");
  const config = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardConfig.swift");
  const appModel = read("ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift");
  const settings = read("ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift");

  assert.match(health, /apiVersion: API_VERSION/);
  assert.match(health, /serverCommit: getServerCommit\(\)/);
  assert.match(buildInfo, /VERCEL_GIT_COMMIT_SHA/);
  assert.doesNotMatch(buildInfo, /SECRET|TOKEN|PASSWORD/);
  assert.match(envContract, /trustedBuildMetadataVariables = new Set\(\[\s*"GIT_COMMIT_SHA",\s*"SOURCE_VERSION",\s*"VERCEL_GIT_COMMIT_SHA",\s*\]\)/);
  assert.match(envContract, /!trustedBuildMetadataVariables\.has\(name\)/);
  assert.match(envContract, /!documentedVariables\.has\(name\)/);
  assert.match(api, /var diagnosticDescription: String/);
  assert.match(api, /Endpoint \\\(endpoint\) · status \\\(status\) · content type \\\(contentType\) · body \\\(bodyExcerpt\)/);
  assert.match(api, /contentType\.lowercased\(\)\.contains\("text\/html"\)/);
  assert.match(api, /String\(compactBody\.prefix\(240\)\)/);
  assert.match(api, /func fetchHealth/);
  assert.match(config, /static var appCommit/);
  assert.match(appModel, /func refreshVersionInfo/);
  assert.doesNotMatch(settings, /title: "Build information"/);
  assert.doesNotMatch(settings, /App commit:|Build channel:|API origin:|Origin source:/);
});

test("settings sends authenticated bug reports and returns a tracking receipt", () => {
  const workspace = read("ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift");
  const appModel = read("ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift");
  const api = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardAPI.swift");
  const config = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardConfig.swift");
  const route = read("app/api/mobile/bug-reports/route.ts");
  const analytics = read("lib/analytics.ts");

  assert.match(workspace, /title: "Saw a bug\?"/);
  assert.match(workspace, /tracking ID/i);
  assert.match(workspace, /appModel\.submitBugReport/);
  assert.match(appModel, /func submitBugReport/);
  assert.match(api, /\/api\/mobile\/bug-reports/);
  assert.match(api, /shareDiagnostics: String/);
  assert.match(api, /appCommit: HomeboardConfig\.appCommit/);
  assert.match(api, /buildChannel: HomeboardConfig\.buildChannel/);
  assert.match(config, /components\.user = nil[\s\S]*components\.password = nil/);
  assert.match(api, /apiOrigin: HomeboardConfig\.backendOrigin/);
  assert.match(api, /apiOriginSource: HomeboardConfig\.backendConfigurationSource/);
  assert.match(appModel, /shareDiagnostics: HomeboardShareReportDiagnostics\.exportText\(\)/);
  assert.match(appModel, /await refreshVersionInfo\(\)[\s\S]*apiVersion: apiVersion,[\s\S]*apiCommit: apiCommit/);
  assert.match(route, /requireMobileAppUser/);
  assert.match(route, /scope: "mobile-bug-report"/);
  assert.match(route, /receivedAt: receivedAt\.toISOString\(\)/);
  assert.doesNotMatch(`${workspace}\n${route}`, /within two days|2 \* 24 \* 60 \* 60 \* 1_000/i);
  assert.match(route, /Sentry\.captureFeedback/);
  assert.match(route, /sanitizeDiagnosticTrace/);
  assert.match(route, /scope\.addAttachment/);
  assert.match(route, /scope\.setContext\("homeboard_build"/);
  assert.match(route, /share-diagnostics\.txt/);
  assert.match(route, /trackEvent\("bug_report_submitted"/);
  assert.match(analytics, /"bug_report_submitted"/);
});

test("push delivery supports board chat notifications cleanly", () => {
  const apns = read("lib/apns.ts");
  const apnsToken = read("lib/apns-token.ts");
  const messages = read("app/api/mobile/boards/[id]/messages/route.ts");
  const updates = read("app/api/mobile/boards/[id]/updates/route.ts");
  const rootView = read("ios/HomeboardNative/HomeboardNative/Sources/RootView.swift");
  const nativeApp = read("ios/HomeboardNative/HomeboardNative/Sources/HomeboardNativeApp.swift");

  assert.match(apns, /api\.push\.apple\.com/);
  assert.match(apns, /api\.sandbox\.push\.apple\.com/);
  assert.match(apnsToken, /ES256/);
  assert.match(apns, /export async function notifyBoardMembers/);
  assert.match(apns, /"listing_change"/);
  assert.match(apns, /excludeUserIds/);
  assert.match(apns, /apns-collapse-id/);
  assert.match(messages, /notifyBoardChat/);
  assert.match(updates, /action: z\.literal\("update"\)[\s\S]*notifyBoardChat/);
  assert.match(rootView, /roommate messages and genuinely urgent listing or safety alerts/);
  assert.match(nativeApp, /homeboardOpenBoardChat/);
  assert.match(nativeApp, /willPresent notification/);
  assert.match(nativeApp, /boardNotificationTypes/);
});
