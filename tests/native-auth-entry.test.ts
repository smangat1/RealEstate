import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import test from "node:test";

function nativeSource(filename: string) {
  return readFileSync(
    resolve(
      process.cwd(),
      "ios/HomeboardNative/HomeboardNative/Sources",
      filename,
    ),
    "utf8",
  );
}

const apiSource = nativeSource("HomeboardAPI.swift");
const configSource = nativeSource("HomeboardConfig.swift");
const appModelSource = ["ios/HomeboardNative/HomeboardNative/Sources/AppModel.swift", "ios/HomeboardNative/HomeboardNative/Sources/AppModel+AuthAndSession.swift", "ios/HomeboardNative/HomeboardNative/Sources/AppModel+Onboarding.swift", "ios/HomeboardNative/HomeboardNative/Sources/AppModel+BoardAndListings.swift", "ios/HomeboardNative/HomeboardNative/Sources/AppModel+ChatSafetyFinance.swift", "ios/HomeboardNative/HomeboardNative/Sources/AppModel+PersistenceAndSync.swift"].map((p) => readFileSync(p, "utf8")).join("\n");
const boardShellSource = nativeSource("BoardShellView.swift");
const authViewSource = nativeSource("AccountOnboardingView.swift");
const appleAuthViewSource = nativeSource("AppleAuthView.swift");
const welcomeSource = nativeSource("WelcomeView.swift");
const rootSource = nativeSource("RootView.swift");
const appleSignInSource = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardNative/Shared/HomeboardAppleSignIn.swift",
  ),
  "utf8",
);
const entitlements = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardNative/HomeboardNative.entitlements",
  ),
  "utf8",
);
const debugEntitlements = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardNative/HomeboardNativeDebug.entitlements",
  ),
  "utf8",
);
const macEntitlements = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardMac/HomeboardMac.entitlements",
  ),
  "utf8",
);
const macDebugEntitlements = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardMac/HomeboardMacDebug.entitlements",
  ),
  "utf8",
);
const macAuthSource = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardMac/HomeboardMacApp.swift",
  ),
  "utf8",
);
const extensionSyncSource = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardNative/Shared/HomeboardExtensionSync.swift",
  ),
  "utf8",
);
const workspaceSource = ["ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapView.swift", "ios/HomeboardNative/HomeboardNative/Sources/SharedSearchMapComponents.swift", "ios/HomeboardNative/HomeboardNative/Sources/SharedListingDetailView.swift", "ios/HomeboardNative/HomeboardNative/Sources/SharedGroupAndChatView.swift", "ios/HomeboardNative/HomeboardNative/Sources/SharedSettingsAndSafetyView.swift", "ios/HomeboardNative/HomeboardNative/Sources/SharedWorkspaceView.swift"].map((p) => readFileSync(p, "utf8")).join("\n");
const accountRouteSource = readFileSync(
  resolve(process.cwd(), "app/api/mobile/account/route.ts"),
  "utf8",
);
const nativeProjectSource = readFileSync(
  resolve(
    process.cwd(),
    "ios/HomeboardNative/HomeboardNative.xcodeproj/project.pbxproj",
  ),
  "utf8",
);
const nativeProjectDefinition = readFileSync(
  resolve(process.cwd(), "ios/HomeboardNative/project.yml"),
  "utf8",
);
const boardDataSource = ["lib/board-mappers.ts", "lib/board-scoring.ts", "lib/board-members.ts", "lib/board-listings.ts", "lib/board-data.ts"].map((p) => readFileSync(resolve(process.cwd(), p), "utf8")).join("\n");
const authSource = readFileSync(resolve(process.cwd(), "lib/auth.ts"), "utf8");
const commuteServiceSource = readFileSync(
  resolve(process.cwd(), "lib/commute-service.ts"),
  "utf8",
);
const mobileSessionRouteSource = readFileSync(
  resolve(process.cwd(), "app/api/mobile/session/route.ts"),
  "utf8",
);
test("native signup distinguishes email confirmation from a failed account", () => {
  assert.match(apiSource, /enum NativeSignUpOutcome/);
  assert.match(apiSource, /case confirmationRequired\(email: String\)/);
  assert.match(apiSource, /var resolvedUser: SupabaseUserPayload\?/);
  assert.match(apiSource, /guard let id else \{ return nil \}/);
  assert.match(apiSource, /if response\.resolvedUser != nil/);
  assert.match(apiSource, /path: "\/auth\/v1\/resend"/);

  assert.match(appModelSource, /case \.confirmationRequired\(let confirmationEmail\)/);
  assert.match(appModelSource, /pendingConfirmationEmail = confirmationEmail/);
  assert.match(appModelSource, /authMode = \.signIn/);
  assert.match(appModelSource, /Account created\. Confirm the email/);
  assert.match(authViewSource, /Resend confirmation email/);
});

test("a valid Supabase session survives a temporarily unavailable backend", () => {
  const authFlow = appModelSource.slice(
    appModelSource.indexOf("func submitAuth"),
    appModelSource.indexOf("func continueAfterAuthentication"),
  );

  assert.match(
    authFlow,
    /authSession = session[\s\S]*NativeAuthSessionStore\.save\(session\)[\s\S]*api\.fetchSession/,
  );
  assert.match(appModelSource, /func retryAuthenticatedSession\(\) async/);
  assert.match(appModelSource, /You are signed in, but Homeboard's data service is offline/);
  assert.match(authViewSource, /Label\("Retry connection", systemImage: "arrow\.clockwise"\)/);
});

test("device sign-in uses the stable HTTPS backend and bounded network waits", () => {
  const productionOrigin = /https:\/\/real-estate-samyanmangat-6662s-projects\.vercel\.app/;
  assert.match(nativeProjectSource, productionOrigin);
  assert.match(nativeProjectDefinition, productionOrigin);
  assert.doesNotMatch(nativeProjectSource, /Samyans-Laptop|192\.168\.1\.203/);
  assert.doesNotMatch(nativeProjectDefinition, /Samyans-Laptop|192\.168\.1\.203/);
  assert.match(configSource, /private static let productionBackendBaseURL/);
  assert.doesNotMatch(configSource, /UserDefaults\.standard\.string\(forKey: "homeboard\.apiBaseURL"\)/);
  assert.doesNotMatch(configSource, /return URL\(string: "http:\/\/127\.0\.0\.1:3000"\)!/);
  assert.match(apiSource, /timeoutInterval: 8/);
  assert.match(apiSource, /private let backendRequestTimeout: TimeInterval = 12/);
  assert.match(apiSource, /private let boardRequestTimeout: TimeInterval = 20/);
  assert.match(apiSource, /configuration\.waitsForConnectivity = true/);
  assert.match(apiSource, /dataForRequestWithTransientRetry/);
  assert.match(apiSource, /request\.httpMethod == "GET"/);
  assert.match(apiSource, /request\.timeoutInterval = 12/);
  assert.match(apiSource, /request\.timeoutInterval = backendRequestTimeout/);
  assert.match(apiSource, /request\.timeoutInterval = timeoutInterval \?\? backendRequestTimeout/);
  assert.match(boardShellSource, /Button\("Retry"\)[\s\S]*refreshCurrentBoard/);
});

test("startup returns the first board in one authenticated backend request", () => {
  assert.match(apiSource, /func fetchBootstrapSession/);
  assert.match(apiSource, /\/api\/mobile\/session\?includeBoard=1/);
  assert.match(appModelSource, /api\.fetchBootstrapSession/);
  assert.match(appModelSource, /response\.activeBoard/);
  assert.match(appModelSource, /applyBoardLoadResponse\(activeBoard, id: firstBoard\.id\)/);
  assert.match(mobileSessionRouteSource, /includeBoard/);
  assert.match(mobileSessionRouteSource, /activeBoard: activeBoardData/);
  assert.match(mobileSessionRouteSource, /buildMobileBoardPayload\(activeBoardData\)/);
  assert.match(mobileSessionRouteSource, /includeCommutes: false/);
});

test("startup refreshes auth only for an unauthorized response", () => {
  const bootstrapFlow = appModelSource.slice(
    appModelSource.indexOf("func bootstrap"),
    appModelSource.indexOf("func openAuth"),
  );

  assert.match(bootstrapFlow, /catch HomeboardAPIError\.unauthorized/);
  assert.match(bootstrapFlow, /catch \{[\s\S]*boardError = readable\(error\)/);
  assert.match(bootstrapFlow, /A slow board or temporary backend failure is not an expired login/);
});

test("board creation never seeds the catalog or waits indefinitely on commute enrichment", () => {
  const createBoardFlow = boardDataSource.slice(
    boardDataSource.indexOf("export async function createBoardAndReturnId"),
    boardDataSource.indexOf("export async function saveBoardProfile"),
  );
  const commuteFlow = commuteServiceSource.slice(
    commuteServiceSource.indexOf("export async function estimateCommutes"),
  );

  assert.doesNotMatch(createBoardFlow, /ensureStarterCatalog/);
  assert.doesNotMatch(createBoardFlow, /ensureDefaultDemoCatalog|DEFAULT_DEMO_LISTINGS|attachDefaultDemoListings/);
  assert.doesNotMatch(createBoardFlow, /boardListings:\s*\{\s*create:/);
  assert.match(boardDataSource, /isDemoModeEnabled\(\) \|\| options\.includeCommutes === false/);
  assert.match(commuteServiceSource, /COMMUTE_REQUEST_TIMEOUT_MS = 2_500/);
  assert.ok(
    commuteFlow.indexOf("input.listings.length === 0")
      < commuteFlow.indexOf("uniqueAnchors.map(async (anchor)"),
  );
  assert.ok((commuteServiceSource.match(/AbortSignal\.timeout\(COMMUTE_REQUEST_TIMEOUT_MS\)/g) ?? []).length >= 2);
});

test("board loading avoids read-time maintenance writes and shows cached data immediately", () => {
  const boardRead = boardDataSource.slice(
    boardDataSource.indexOf("export async function getBoardPageData"),
    boardDataSource.indexOf("export async function createBoardAndReturnId"),
  );
  assert.match(boardRead, /prisma\.searchBoard\.findFirst/);
  assert.match(boardRead, /members: \{ some: \{ userId: viewerUserId \} \}/);
  assert.match(boardRead, /expiresAt: \{ gt: new Date\(\) \}/);
  assert.doesNotMatch(boardRead, /ensureOwnerMembership|expireStaleBoardInvitations|ensureBoard\(/);

  const continueFlow = appModelSource.slice(
    appModelSource.indexOf("func continueAfterAuthenticationWithoutInvite"),
    appModelSource.indexOf("func requestPasswordReset"),
  );
  assert.match(continueFlow, /let cachedBoard = localBoardsById\[firstBoard\.id\]/);
  assert.match(continueFlow, /isBoardLoading = cachedBoard == nil/);
  assert.match(continueFlow, /Task \{[\s\S]*try await loadBoard\(id: firstBoard\.id\)/);
});

test("native cached board state clears only after a successful different-user response", () => {
  const initFlow = appModelSource.slice(
    appModelSource.indexOf("init(api: HomeboardAPI"),
    appModelSource.indexOf("func bootstrap"),
  );
  const sessionFlow = appModelSource.slice(
    appModelSource.indexOf("func applySessionResponse"),
    appModelSource.indexOf("func seedOnboardingMessagesIfNeeded"),
  );
  const localMergeFlow = appModelSource.slice(
    appModelSource.indexOf("func applyLocalBoardContributions"),
    appModelSource.indexOf("func removePersistedStressTestListings"),
  );
  const syntheticMemberFlow = appModelSource.slice(
    appModelSource.indexOf("func ensureCurrentAccountMemberPresence"),
    appModelSource.length,
  );

  assert.doesNotMatch(initFlow, /restoredRemoteBoardLacksMembership|restoredIdentityMismatch/);
  assert.doesNotMatch(initFlow, /clearWorkspaceStateForAccountTransition\(\)/);
  assert.match(sessionFlow, /cachedAppUserID != response\.user\.id/);
  assert.match(sessionFlow, /restoredAuthUserID != session\.userId/);
  assert.match(sessionFlow, /if authenticatedAccountChanged \{\s*clearWorkspaceStateForAccountTransition\(\)/);
  assert.doesNotMatch(sessionFlow, /currentRemoteBoardIsUnauthorized|responseBoardIDs/);
  assert.match(localMergeFlow, /board\.members\.removeAll[\s\S]*\$0\.roommateId == nil/);
  assert.match(localMergeFlow, /isDeviceLocalBoard \|\| \$0\.status == "commute point"/);
  assert.match(syntheticMemberFlow, /guard canSynthesizeLocalMember else \{ return \}/);
  assert.match(appModelSource, /Board snapshots and optimistic member data are device-local conveniences/);
});

test("onboarding requires an explicit authenticated no-membership response", () => {
  const bootstrapFlow = appModelSource.slice(
    appModelSource.indexOf("func bootstrap"),
    appModelSource.indexOf("func openAuth"),
  );
  const continueFlow = appModelSource.slice(
    appModelSource.indexOf("func continueAfterAuthenticationWithoutInvite"),
    appModelSource.indexOf("func requestPasswordReset"),
  );

  assert.match(apiSource, /case authenticatedNoMembership = "authenticated_no_membership"/);
  assert.match(mobileSessionRouteSource, /membershipState: boards\.length === 0 \? "authenticated_no_membership" : "member"/);
  assert.match(bootstrapFlow, /response\.membershipState == \.authenticatedNoMembership/);
  assert.match(continueFlow, /authenticatedMembershipState == \.authenticatedNoMembership/);
  assert.match(continueFlow, /Your cached data was kept; retry the connection/);
  assert.doesNotMatch(bootstrapFlow, /catch HomeboardAPIError\.unauthorized \{[\s\S]*clearSessionState\(\)/);
});

test("verified Apple or email auth adopts only an unbound matching app user", () => {
  assert.match(authSource, /where: \{ authUserId: authUser\.id \}/);
  assert.match(authSource, /email: \{ equals: email, mode: "insensitive" \}/);
  assert.match(authSource, /existingByEmail\?\.authUserId && existingByEmail\.authUserId !== authUser\.id/);
  assert.match(authSource, /existingByEmail && !authUser\.email_confirmed_at/);
  assert.match(authSource, /data: \{ \.\.\.profileData, authUserId: authUser\.id \}/);
});

test("launch intro overlaps bootstrap and hands off immediately to a restored board", () => {
  const bootstrapFlow = appModelSource.slice(
    appModelSource.indexOf("func bootstrap"),
    appModelSource.indexOf("func openAuth"),
  );

  assert.match(
    bootstrapFlow,
    /let canShowRestoredBoard = currentScreen == \.board && board\.id != nil/,
  );
  assert.match(bootstrapFlow, /isBootstrapping = !canShowRestoredBoard/);
  assert.match(bootstrapFlow, /isRestoredBoardRefreshing = canShowRestoredBoard/);
  assert.match(bootstrapFlow, /isRestoredBoardRefreshing = false/);
  assert.match(
    workspaceSource,
    /if appModel\.isListingInventoryLoading \|\| appModel\.isRestoredBoardRefreshing/,
  );
  assert.match(rootSource, /\.task \{[\s\S]*await appModel\.bootstrap\(\)[\s\S]*\.task \{/);
  assert.match(rootSource, /Task\.sleep\(for: \.seconds\(1\.45\)\)/);
});

test("the post-auth board chooser is compact, immediate, and does not reset tab navigation", () => {
  assert.match(rootSource, /if appModel\.showsPostAuthInvitePrompt/);
  assert.match(rootSource, /PostAuthInvitePrompt\(\)/);
  assert.doesNotMatch(appleAuthViewSource, /if appModel\.showsPostAuthInvitePrompt/);
  assert.doesNotMatch(appleAuthViewSource, /\.sheet\(isPresented: postAuthInviteBinding\)/);
  assert.match(authViewSource, /\.frame\(maxWidth: 360\)/);
  assert.match(authViewSource, /continueAfterAuthenticationWithoutInvite\(\)/);
  assert.match(appModelSource, /func continueAfterAuthenticationWithoutInvite\(\)/);

  const boardRefresh = appModelSource.slice(
    appModelSource.indexOf("func refreshCurrentBoard()"),
    appModelSource.indexOf("func loadListingInventory"),
  );
  assert.doesNotMatch(boardRefresh, /boardTab = \.board/);

  const boardLoad = appModelSource.slice(
    appModelSource.indexOf("func loadBoard"),
    appModelSource.indexOf("func applySessionResponse"),
  );
  assert.doesNotMatch(boardLoad, /boardTab = \.board/);
});

test("every native build configuration uses Apple-only account entry", () => {
  assert.match(rootSource, /case \.auth:[\s\S]*AppleAuthView\(\)/);
  assert.match(appleAuthViewSource, /SignInWithAppleButton\(\.continue\)/);
  assert.match(appleAuthViewSource, /HomeboardAppleSignIn\.prepare\(request\)/);
  assert.match(appleAuthViewSource, /appModel\.submitAppleAuth/);
  assert.match(appleSignInSource, /request\.nonce = hashed\(nonce\)/);
  assert.match(appleSignInSource, /SecRandomCopyBytes/);
  assert.match(apiSource, /grant_type=id_token/);
  assert.match(apiSource, /var provider = "apple"/);
  assert.match(appModelSource, /func submitAppleAuth/);
  assert.match(entitlements, /com\.apple\.developer\.applesignin/);
  assert.match(welcomeSource, /SignInWithAppleButton\(\.continue\)/);
  assert.match(welcomeSource, /HomeboardAppleSignIn\.prepare\(request\)/);
  assert.match(welcomeSource, /appModel\.submitAppleAuth/);
  assert.doesNotMatch(appleAuthViewSource, /developmentLogin|DEVELOPMENT ACCOUNT|Personal Team/);
  assert.doesNotMatch(appleAuthViewSource, /SecureField\("Password"/);
  assert.match(appleAuthViewSource, /SignInWithAppleButton[\s\S]*\.frame\(height: 50\)/);
  assert.doesNotMatch(appModelSource, /func submitDevelopmentAuth/);
  assert.match(debugEntitlements, /com\.apple\.developer\.applesignin/);
  assert.match(debugEntitlements, /<key>aps-environment<\/key>[\s\S]*<string>development<\/string>/);
  assert.match(entitlements, /<key>aps-environment<\/key>[\s\S]*<string>production<\/string>/);
  assert.match(macEntitlements, /com\.apple\.developer\.applesignin/);
  assert.match(macDebugEntitlements, /com\.apple\.developer\.applesignin/);
  assert.match(
    nativeProjectDefinition,
    /Debug:[\s\S]*CODE_SIGN_ENTITLEMENTS: HomeboardMac\/HomeboardMacDebug\.entitlements[\s\S]*PRODUCT_BUNDLE_IDENTIFIER: com\.homeboard\.native\.mac\.dev/,
  );
  assert.match(macAuthSource, /SignInWithAppleButton\(\.continue\)/);
  assert.doesNotMatch(macAuthSource, /SecureField|Enter your Homeboard email and password/);
  assert.match(macAuthSource, /That Apple identity has no Homeboard yet/);
  assert.match(macAuthSource, /scan the QR code to connect the exact account/);
  assert.match(macAuthSource, /QR pairing is safest when Hide My Email/);
  assert.match(extensionSyncSource, /static func signInWithApple/);
  assert.match(extensionSyncSource, /grant_type", value: "id_token"/);
});

test("native account deletion has no reusable development-account bypass", () => {
  const deletionHelper = readFileSync(
    resolve(process.cwd(), "lib/account-deletion.ts"),
    "utf8",
  );
  const authSource = readFileSync(resolve(process.cwd(), "lib/auth.ts"), "utf8");
  const uploadRoute = readFileSync(
    resolve(process.cwd(), "app/api/mobile/boards/[id]/uploads/route.ts"),
    "utf8",
  );

  assert.match(appModelSource, /func deleteAccount/);
  assert.match(appModelSource, /HomeboardShareDiagnosticStore\.clear\(\)/);
  assert.match(appModelSource, /HomeboardShareBootDiagnosticStore\.clear\(\)/);
  assert.match(workspaceSource, /"Delete account permanently"/);
  assert.match(accountRouteSource, /supabaseAdmin\.auth\.admin\.deleteUser/);
  assert.match(accountRouteSource, /deleteAccountListingImages/);
  assert.match(accountRouteSource, /deleteAccountApplicationData/);
  assert.match(accountRouteSource, /homeboard_deletion_pending/);
  assert.match(authSource, /homeboard_deletion_pending === true/);
  assert.match(deletionHelper, /chatMessage\.deleteMany/);
  assert.match(deletionHelper, /analyticsEvent\.deleteMany/);
  assert.match(deletionHelper, /roommateProfile\.deleteMany/);
  assert.match(deletionHelper, /boardListings: \{ none: \{\} \}/);
  assert.match(deletionHelper, /LISTING_IMAGE_BUCKET/);
  assert.match(uploadRoute, /`\$\{user\.id\}\/\$\{id\}\//);
  assert.doesNotMatch(appModelSource, /isDevelopmentAccount|wipeDevelopmentAccount|demoaccount/);
  assert.doesNotMatch(workspaceSource, /Wipe account|demoaccount/);
  assert.doesNotMatch(accountRouteSource, /mode === "wipe"|demoaccount|wiped: true/);
});

test("relaunch recognizes the same authenticated account without clearing queued listings", () => {
  assert.match(appModelSource, /var authenticatedAuthUserID: String\?/);
  assert.match(appModelSource, /authenticatedAuthUserID: authSession\?\.userId \?\? restoredAuthUserID/);
  assert.match(appModelSource, /restoredAuthUserID != session\.userId/);
  assert.doesNotMatch(appModelSource, /restoredRemoteBoardLacksMembership/);
  assert.doesNotMatch(appModelSource, /board\.members\.contains\(where: \{ \$0\.userId == appUserID \}\)/);
  assert.doesNotMatch(appModelSource, /restoredAccountID != session\.userId/);
});

test("entry uses solid fixed cards that track reversible vertical swipes", () => {
  assert.doesNotMatch(welcomeSource, /TabView\(selection: \$selectedPage\)/);
  assert.match(welcomeSource, /selectedPage == 0/);
  assert.match(welcomeSource, /DragGesture\(minimumDistance: 8, coordinateSpace: \.global\)/);
  assert.match(welcomeSource, /-value\.translation\.height/);
  assert.match(welcomeSource, /verticalTravel >= 68/);
  assert.match(welcomeSource, /verticalTravel > horizontalTravel \* 1\.15/);
  assert.match(welcomeSource, /welcomeDragOffset = min\(0, value\.translation\.height\)/);
  assert.match(welcomeSource, /geometry\.size\.height \+ welcomeDragOffset/);
  assert.match(welcomeSource, /private var welcomeReturnGesture/);
  assert.match(welcomeSource, /welcomeDragOffset = max\(0, value\.translation\.height\)/);
  assert.match(welcomeSource, /selectedPage = 0/);
  assert.match(welcomeSource, /@GestureState private var welcomeGestureActive/);
  assert.match(welcomeSource, /onChange\(of: welcomeGestureActive\)/);
  assert.match(welcomeSource, /interactiveSpring\(response: 0\.38, dampingFraction: 0\.88/);
  assert.doesNotMatch(welcomeSource, /Vignette|vignette/);
  assert.doesNotMatch(welcomeSource, /swipeProgress/);
  assert.match(welcomeSource, /\.ignoresSafeArea\(\.container, edges: \.bottom\)/);
  assert.match(welcomeSource, /\.ignoresSafeArea\(\.keyboard, edges: \.bottom\)/);
  assert.match(welcomeSource, /let bottomMargin = max\(geometry\.safeAreaInsets\.bottom \+ 18, 54\)/);
  assert.match(welcomeSource, /y: topMargin \+ \(height \/ 2\)/);
  assert.doesNotMatch(welcomeSource, /forwardProgress|returnProgress/);
  assert.doesNotMatch(welcomeSource, /\.opacity\(selectedPage/);
  assert.match(welcomeSource, /Swipe up to continue/);
  assert.match(welcomeSource, /Image\(systemName: "arrow\.up"\)/);
  assert.match(welcomeSource, /Text\("SWIPE DOWN"\)/);
  assert.match(welcomeSource, /Image\(systemName: "arrow\.down"\)/);
});

test("onboarding skips arbitrary group size and captures routable commute access", () => {
  assert.match(authViewSource, /case \.city:[\s\S]*citySearchAnswer/);
  assert.match(authViewSource, /Start typing a city or metro/);
  assert.match(authViewSource, /Optional autocomplete from Apple Maps/);
  assert.match(authViewSource, /addressSearch\.updateCity\(query: value\)/);
  assert.match(authViewSource, /resolvedSearchArea\(for suggestion:/);
  assert.match(authViewSource, /case \.city:\s*return \[\]/);
  assert.doesNotMatch(
    authViewSource,
    /return \["New York City", "Jersey City", "Boston"/,
  );
  const activeOnboarding = authViewSource.slice(
    authViewSource.indexOf("private enum OnboardingQuestion"),
    authViewSource.indexOf("private struct LegacyOnboardingView"),
  );
  assert.doesNotMatch(activeOnboarding, /case groupSize|case \.groupSize|How many people need a home/);
  assert.match(authViewSource, /OnboardingAddressSearch/);
  assert.match(authViewSource, /MKLocalSearchCompleter/);
  assert.match(authViewSource, /completer\.region = MKCoordinateRegion/);
  assert.match(authViewSource, /latitudeDelta: 1\.2, longitudeDelta: 1\.2/);
  assert.match(authViewSource, /resolveRegionIfNeeded\(for: pendingCity\)/);
  assert.match(authViewSource, /Midtown Manhattan or 350 5th Ave/);
  assert.match(authViewSource, /Your board members can see this destination\. Apple Maps receives searches and route endpoints\. Use a neighborhood, or skip commute matching\./);
  assert.match(authViewSource, /Your office neighborhood is enough if a precise address feels unsafe/);
  assert.match(authViewSource, /Car or consistent ride/);
  assert.match(authViewSource, /No car, transit first/);
  assert.match(authViewSource, /Sometimes \/ either/);
  assert.match(authViewSource, /appModel\.profile\.commuteAccess/);
  assert.doesNotMatch(
    authViewSource,
    /case \.commuteTarget:\s*return \["I work remotely", "Skip commute matching"\]/,
  );
});

test("onboarding keeps only core setup steps and teaches the first listing save", () => {
  assert.match(
    authViewSource,
    /var questions: \[OnboardingQuestion\] = \[[\s\S]*\.city,[\s\S]*\.moveIn,[\s\S]*\.budget,[\s\S]*\.commuteTarget,[\s\S]*\.priorities,[\s\S]*\.review/,
  );
  assert.doesNotMatch(
    authViewSource.slice(
      authViewSource.indexOf("private var onboardingQuestions"),
      authViewSource.indexOf("private var onboardingStepCount"),
    ),
    /\.groupSize/,
  );
  assert.match(authViewSource, /includesNameQuestion \? \.name : \.city/);
  assert.match(authViewSource, /HOW CAN YOU USUALLY GET THERE\?/);
  assert.match(authViewSource, /COMFORTABLE COMMUTE RANGE/);
  assert.match(authViewSource, /No hard requirements/);
  assert.match(authViewSource, /No hard dealbreakers/);
  assert.match(
    welcomeSource,
    /Finding a place with friends doesn’t have to end your friendship/,
  );
  assert.match(appModelSource, /homeboard\.guide\.first-listing\.pending/);
  assert.match(workspaceSource, /homeboard\.guide\.safari-extension-v1\.dismissed/);
  assert.match(workspaceSource, /SharedListingShareWorkflowGuide/);
  assert.match(workspaceSource, /Save from Safari/);
  assert.match(workspaceSource, /Enable Safari capture once/);
  assert.match(workspaceSource, /Open Safari settings/);
  assert.match(workspaceSource, /SFSafariExtensionManager\.stateOfExtension/);
  assert.match(workspaceSource, /SFSafariSettings\.openExtensionsSettings/);
  assert.match(workspaceSource, /If Settings shows the Extensions list, tap Save to Homeboard/);
  assert.match(workspaceSource, /Turn on Allow Extension/);
  assert.match(workspaceSource, /Open Website Access and choose Allow/);
  assert.match(workspaceSource, /Open Safari Settings/);
  assert.match(workspaceSource, /puzzlepiece\.extension/);
  assert.match(workspaceSource, /CFBundleIcons/);
  assert.match(workspaceSource, /Swipe left to the next unit/);
  assert.match(workspaceSource, /Edit details/);
  assert.match(workspaceSource, /Scroll to tuck away · tap the tab to reopen/);
  const safariGuide = workspaceSource.slice(
    workspaceSource.indexOf("struct SharedSafariSaveGuideSheet"),
    workspaceSource.indexOf("struct SharedSettingsSheet"),
  );
  assert.doesNotMatch(safariGuide, /ScrollView/);
  assert.doesNotMatch(workspaceSource, /label: "AirDrop"|label: "Messages"|label: "Mail"/);
  assert.match(workspaceSource, /Keep Website Access set to Allow/);
  assert.match(workspaceSource, /Open a listing; its pill appears/);
  assert.match(workspaceSource, /No pill\? Use Page Menu → Save to Homeboard/);
  assert.doesNotMatch(workspaceSource, /Share and choose Homeboard/);
});

test("the search brief can change the shared move-in time", () => {
  assert.match(workspaceSource, /OnboardingView\(\s*purpose: \.editSearchBrief/);
  assert.match(authViewSource, /case \.moveIn:/);
  assert.match(authViewSource, /appModel\.profile\.moveInDate = option/);
  assert.match(appModelSource, /func saveSearchBriefEdits\(\) async -> Bool/);
  assert.match(appModelSource, /await saveBoardBrief\(\)/);
});
