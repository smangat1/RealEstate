import type { Metadata } from "next";

import { InfoFooter, InfoHeader } from "../info-shell";
import styles from "../info.module.css";

export const metadata: Metadata = {
  title: "Privacy",
  description: "How Homeboard handles and protects your data.",
};

const sectionBodyStyle = {
  display: "flex",
  flexDirection: "column" as const,
  gap: "8px",
};

const supportEmail =
  process.env.NEXT_PUBLIC_SUPPORT_EMAIL?.trim() || "support@joinhomeboard.com";

export default function PrivacyPage() {
  return (
    <main className={styles.page}>
      <InfoHeader />
      <div className={styles.main}>
        <span className={styles.kicker}>privacy_policy · read-only</span>
        <h1>How Homeboard handles your data.</h1>
        <p className={styles.lead}>
          Homeboard is an iOS roommate house-hunting app. Groups make boards,
          shortlist listings, score commutes, and chat. We collect only what is
          required to run the app, keep sensitive details on your device, and
          never sell your information.
        </p>

        <div className={styles.sections}>
          <article>
            <h2>What we collect</h2>
            <div style={sectionBodyStyle}>
              <p>
                <strong>Account information:</strong> Your name and email
                address when you register using email and password or Sign in
                with Apple.
              </p>
              <p>
                <strong>Group house-hunting content:</strong> Shared boards,
                shortlisted listings, group chat messages, message replies,
                listing comments, roommate votes, custom ratings, reviews,
                tour availability, and roommate decision votes.
              </p>
              <p>
                <strong>Housing and commute preferences:</strong> Target
                neighborhoods, budget ranges, move-in dates, priorities,
                must-haves, dealbreakers, and saved commute destinations or
                work addresses.
              </p>
              <p>
                <strong>Listing photos:</strong> Photos you upload directly for
                listings are stored in private cloud storage and optimized for
                the app. Homeboard does not import third-party listing photos or
                agent contact information from external rental websites.
              </p>
              <p>
                <strong>Shared expenses:</strong> House-hunting costs you log on
                a board (such as application fees, deposits, or moving
                expenses) to calculate roommate split balances. Balances are
                informational only; no payment or fund transfer occurs.
              </p>
              <p>
                <strong>Moderation and safety reports:</strong> If you report a
                message, listing, photo, expense, or member, we store a snapshot
                of the reported item, the reason, and any details you submit so
                our team can review abuse.
              </p>
              <p>
                <strong>Device tokens and pairings:</strong> Apple Push
                Notification service (APNs) device tokens and time zones (if you
                enable notifications), and cryptographic pairing codes if you
                connect a Mac or browser companion. Push alerts do not include
                private chat message text.
              </p>
              <p>
                <strong>Payment status:</strong> Payment funding and Stripe
                wallet contributions are disabled on iPhone in this release. No
                in-app purchases, payment cards, or bank numbers are collected.
              </p>
              <p>
                <strong>First-party operational activity:</strong> Essential
                product events (like creating a board or importing a listing)
                are logged in our database to keep the service working and
                troubleshoot problems.
              </p>
            </div>
          </article>

          <article>
            <h2>What stays on your device</h2>
            <div style={sectionBodyStyle}>
              <p>
                <strong>Private financial inputs:</strong> Sensitive numbers
                entered into the Advisor financial tool (such as individual
                income or credit score ranges) are saved on your device in the
                iOS Keychain. They are not stored on our application servers.
              </p>
              <p>
                <strong>Commute routing and address search:</strong> Address
                autocomplete and travel-time routing on iPhone use Apple MapKit,
                which sends your entered search query and route origin or
                destination to Apple&apos;s Maps service over encrypted
                connections. Entering a neighborhood instead of a street address
                or skipping commute matching is always optional.
              </p>
            </div>
          </article>

          <article>
            <h2>Homeboard Advisor</h2>
            <div style={sectionBodyStyle}>
              <p>
                The Homeboard Advisor is not available in this version of the
                app and will be released in a later update. No advisor features
                collect or process any data today.
              </p>
            </div>
          </article>

          <article>
            <h2>What we never collect</h2>
            <div style={sectionBodyStyle}>
              <p>
                We never sell or rent your personal data to brokerages,
                advertisers, or data brokers.
              </p>
              <p>
                No third-party advertising SDKs or tracking networks (no ad
                pixels, no cross-app tracking).
              </p>
              <p>
                No bank account or credit card numbers stored on our servers
                (payments are handled directly by Stripe).
              </p>
              <p>
                No retention dark patterns. You can delete your account at any
                time directly in app settings.
              </p>
            </div>
          </article>

          <article>
            <h2>Third parties</h2>
            <div style={sectionBodyStyle}>
              <p>
                We use trusted third parties strictly to operate the service:
              </p>
              <p>
                <strong>Supabase:</strong> Database hosting, authentication
                (including Sign in with Apple), and private storage for
                uploaded listing photos.
              </p>
              <p>
                <strong>Vercel:</strong> Web application hosting and API
                routing.
              </p>
              <p>
                <strong>Apple:</strong> Sign in with Apple (authentication),
                Apple MapKit (address search and commute routing), and Apple
                Push Notification service (delivering push alerts without
                private chat text).
              </p>
              <p>
                <strong>Sentry:</strong> Error tracking, optional opt-in crash
                diagnostics, and trace ingestion. Sentry requests automatically
                scrub personal data, tokens, and query strings.
              </p>
              <p>
                <strong>RentCast:</strong> Stored rental listing catalog data
                used for map and inventory comparison where available.
              </p>
              <p>
                <strong>Equivalent safeguards:</strong> All infrastructure and
                service providers process data solely on Homeboard&apos;s
                instructions and maintain confidentiality and security
                safeguards equivalent to this policy. None receive your data for
                advertising or tracking.
              </p>
            </div>
          </article>

          <article>
            <h2>Notifications</h2>
            <div style={sectionBodyStyle}>
              <p>
                Push notification device tokens are stored only if you choose to
                enable notifications.
              </p>
              <p>
                Notifications keep you informed about board updates, new
                listings, and messages. You can change your preferences or turn
                notifications off at any time in iOS Settings.
              </p>
            </div>
          </article>

          <article>
            <h2>Bug reports and diagnostics</h2>
            <div style={sectionBodyStyle}>
              <p>
                If you voluntarily submit an in-app bug report, we receive your
                description, app version, device kind, and a diagnostic trace.
                The trace automatically redacts authentication tokens, email
                addresses, and web links.
              </p>
              <p>
                Diagnostic crash and performance traces (MetricKit logs) are
                strictly opt-in via Settings (&ldquo;Share crash
                diagnostics&rdquo;). You can withdraw consent at any time by
                turning off that toggle, which immediately stops collection and
                clears any queued reports.
              </p>
            </div>
          </article>

          <article>
            <h2>Retention and deleting your data</h2>
            <div style={sectionBodyStyle}>
              <p>
                We keep account, board, message, and uploaded photo data while
                your account remains active. You can delete your account at any
                time directly in app settings or during onboarding before a
                board exists.
              </p>
              <p>
                Account deletion removes your user profile, authentication
                credentials, uploaded photos, chat messages, and owned boards,
                and requests Sign in with Apple token revocation where
                available (with automated retries if cleanup is temporarily
                pending).
              </p>
              <p>
                Deleted listings on an active board remain in Recently Deleted
                for 7 days so roommates can recover mistakes, after which they
                are permanently purged. Moderation report snapshots submitted
                about third-party content may be retained with user identifiers
                unlinked as needed for safety and abuse prevention.
              </p>
            </div>
          </article>

          <article>
            <h2>Contact</h2>
            <div style={sectionBodyStyle}>
              <p>
                For questions about this privacy policy or your personal data,
                contact us:
              </p>
              <a
                className={styles.emailLink}
                href={`mailto:${supportEmail}`}
              >
                {supportEmail}
              </a>
            </div>
          </article>
        </div>

        <p className={styles.notice}>
          Homeboard is built for roommate groups. We collect only what is
          required to run your search and never sell or monetize your personal
          information.
        </p>
      </div>
      <InfoFooter />
    </main>
  );
}
