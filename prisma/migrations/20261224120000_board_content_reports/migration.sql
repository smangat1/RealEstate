-- Existing records remain unattributed.
ALTER TABLE "BoardListing" ADD COLUMN "contentAuthorId" TEXT REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "BoardExpense" ADD COLUMN "contentAuthorId" TEXT REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "ContentReport" ADD COLUMN "contentKey" TEXT;
CREATE UNIQUE INDEX "ContentReport_reporterUserId_boardId_contentKey_key"
ON "ContentReport"("reporterUserId", "boardId", "contentKey");
