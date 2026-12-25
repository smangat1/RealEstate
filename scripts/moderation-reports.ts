import { config } from "dotenv";

config({ path: ".env.local" });
config({ path: ".env" });

import {
  listContentReports,
  moderationReportStatuses,
  resolveContentReport,
  type ModerationReportStatus,
} from "../lib/moderation-queue";
import { prisma } from "../lib/prisma";

function argValue(flag: string) {
  const index = process.argv.indexOf(flag);
  if (index === -1) return undefined;
  return process.argv[index + 1];
}

async function main() {
  const resolveId = argValue("--resolve") ?? argValue("--dismiss");
  const isDismiss = Boolean(argValue("--dismiss"));
  const removeMessage = process.argv.includes("--remove-message");

  if (resolveId) {
    const updated = await resolveContentReport({
      reportId: resolveId,
      status: isDismiss ? "dismissed" : "resolved",
      removeReportedMessage: removeMessage,
    });
    if (!updated) {
      throw new Error(`Report ${resolveId} was not found.`);
    }
    process.stdout.write(`${JSON.stringify({ updated }, null, 2)}\n`);
    return;
  }

  const rawStatus = argValue("--status") ?? "open";
  const status: ModerationReportStatus = moderationReportStatuses.includes(
    rawStatus as ModerationReportStatus,
  )
    ? (rawStatus as ModerationReportStatus)
    : "open";
  const reports = await listContentReports({ status });
  process.stdout.write(`${JSON.stringify({ status, count: reports.length, reports }, null, 2)}\n`);
}

main()
  .catch((error) => {
    process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
