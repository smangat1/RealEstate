export const DEMO_BOARD_TITLE = "Demo Board";
export const DEMO_OWNER_DISPLAY_NAME = "App Review";
export const DEMO_OWNER_EMAIL = "app-review@joinhomeboard.com";
export const DEMO_ROOMMATE_USER_ID = "app-review-demo-roommate";
export const DEMO_ROOMMATE_DISPLAY_NAME = "Demo Roommate";

export const DEMO_SAMPLE_LISTINGS = [
  {
    id: "app-review-demo-listing-1",
    boardListingId: "app-review-demo-board-listing-1",
    address: "321 Test Lane",
    unit: "4B",
    city: "New York",
    neighborhood: "Upper West Side",
    price: 3200,
    bedrooms: 2,
    bathrooms: 1,
    squareFeet: 880,
    description: "Fictional sample rental for App Review comparison and commute checks.",
    userNotes: "Bright corner living room near the train.",
  },
  {
    id: "app-review-demo-listing-2",
    boardListingId: "app-review-demo-board-listing-2",
    address: "456 Example Way",
    unit: "2A",
    city: "New York",
    neighborhood: "Chelsea",
    price: 3400,
    bedrooms: 2,
    bathrooms: 2,
    squareFeet: 940,
    description: "Second fictional sample rental for side-by-side shortlist comparison.",
    userNotes: "Two full bathrooms and quiet courtyard exposure.",
  },
] as const;

export const DEMO_BOARD_PROFILE_SEED = {
  intent: "rent",
  propertyType: "apartment",
  locations: JSON.stringify(["New York"]),
  budgetMin: 2800,
  budgetMax: 3600,
  bedroomsPreferred: 2,
  bedroomsFlexible: JSON.stringify(["2"]),
  moveInTimeframe: "Next 60 days",
  mustHaves: JSON.stringify(["Dishwasher", "In-building laundry"]),
  niceToHaves: JSON.stringify(["Natural light", "Near subway"]),
  dealbreakers: JSON.stringify(["No pets"]),
  priorities: JSON.stringify(["commute", "price", "space"]),
  commuteTarget: "Midtown Manhattan, New York",
} as const;

export const DEMO_ROOMMATE_MESSAGES = [
  {
    id: "app-review-demo-roommate-message-1",
    content: "Hi! I am the fictional demo roommate. I can help compare the saved listings.",
  },
  {
    id: "app-review-demo-roommate-message-2",
    content: "The light and commute notes look useful. Thanks for adding them.",
  },
  {
    id: "app-review-demo-roommate-message-3",
    content: "I am happy to review options together before the next tour.",
  },
] as const;

type DemoBoardIdentity = {
  title: string;
  owner: {
    displayName: string;
    email: string | null;
  };
  invitation: {
    boardId: string;
    invitedByUserId: string;
    status: string;
  };
  boardId: string;
  ownerUserId: string;
};

export function assertExpectedDemoBoard(identity: DemoBoardIdentity) {
  if (identity.title !== DEMO_BOARD_TITLE) {
    throw new Error(`Refusing: expected board title ${JSON.stringify(DEMO_BOARD_TITLE)}.`);
  }
  if (
    identity.owner.displayName !== DEMO_OWNER_DISPLAY_NAME
    || identity.owner.email?.toLowerCase() !== DEMO_OWNER_EMAIL
  ) {
    throw new Error(
      `Refusing: expected ${DEMO_OWNER_DISPLAY_NAME} (${DEMO_OWNER_EMAIL}) to own the demo board.`,
    );
  }
  if (
    identity.invitation.boardId !== identity.boardId
    || identity.invitation.invitedByUserId !== identity.ownerUserId
    || identity.invitation.status !== "pending"
  ) {
    throw new Error("Refusing: the reusable review invitation does not match the demo board owner.");
  }
}

export function demoRoommateRows(boardId: string) {
  return {
    user: {
      id: DEMO_ROOMMATE_USER_ID,
      authUserId: null,
      email: null,
      displayName: DEMO_ROOMMATE_DISPLAY_NAME,
      isDemoAccount: true,
    },
    membership: {
      boardId,
      userId: DEMO_ROOMMATE_USER_ID,
      role: "member" as const,
    },
    roommateProfile: {
      boardId,
      linkedUserId: DEMO_ROOMMATE_USER_ID,
      name: DEMO_ROOMMATE_DISPLAY_NAME,
      roleLabel: "roommate",
      commutePriority: "medium" as const,
      neighborhoodPriority: "medium" as const,
      spacePriority: "medium" as const,
      privacyPriority: "medium" as const,
      preferredNeighborhoods: "[]",
      mustHaves: "[]",
      dealbreakers: "[]",
    },
    messages: DEMO_ROOMMATE_MESSAGES.map((message) => ({
      ...message,
      boardId,
      role: "user" as const,
      authorUserId: DEMO_ROOMMATE_USER_ID,
      authorName: DEMO_ROOMMATE_DISPLAY_NAME,
    })),
  };
}
