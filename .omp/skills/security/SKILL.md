---
name: security
description: Addit's security posture as Google's CASA assessment sees it (ADA-CASA AL1, required for the restricted drive scope, due 2027-03-06 and renewed every year) — the rules that keep it true (tokens, network sessions, IDs from links, Drive queries, logging, the site's headers and CSP), the answer to each of the spec's 48 checks with where the evidence lives, the mobile questionnaire, what a scanner will flag and how to explain it, and the yearly re-check. READ THIS before changing sign-in or token storage, a URLSession, anything that builds a Drive query or request path from an ID, logging, Info.plist or entitlements, the hollowpoint.tv headers, CSP or Functions, or before answering the lab.
---

# Security posture (Addit)

Google approves the restricted `drive` scope only after an annual CASA
assessment by one of the App Defense Alliance's authorized labs (listed at
appdefensealliance.org/certification/authorized-labs). Addit's first was
required by **2027-03-06** (Google's email of 2026-12-06), at **AL1**
(formerly Tier 2). Google's email named TAC Security as its preferred lab,
but any listed lab's letter counts: SecusyAI, for one, is the self-serve
shop of ValueMentor, which is on the list. The lab scans the app, reviews a
questionnaire, and asks for evidence (TAC took KeePassium's `.ipa`;
ValueMentor asks for build access and code snippets). It sends its Letter of
Validation to Google itself; then reply to Google's 2026-12-06 email in that
thread.

Addit's shape makes most of the spec simple: **no backend**. The phone talks
to Google and Microsoft directly; hollowpoint.tv serves public pages and
anonymous cover thumbnails and never sees a token or a user's data. Most web
requirements are answered "no server: the provider enforces it". The ones
with real Addit answers are below, with the rules that keep them true.

Spec: ADA CASA v2.1.1 (2026-06-03), 48 test cases, written for web apps and
their APIs (github.com/appdefensealliance/ASA-WG, `CASA/`). Audited against
it 2026-12-12; that pass made the changes marked *(12-12)*.

## Rules that keep it true

- **Tokens live in the Keychain, "after first unlock, this device only".**
  Google's through GoogleSignIn (GTMAppAuth's `KeychainStore`), Microsoft's
  in `MSKeychain` *(12-12; before that, not "this device only", migrated on
  launch)*. Access tokens stay in memory. Never a token in UserDefaults, a
  file, a URL or a log. "After first unlock" because a locked phone in a
  pocket still has to fetch the next track.
- **No network layer writes what it fetched to disk.** `CloudSession` and the
  Microsoft token/profile requests are `.ephemeral` *(12-12)*: no URL cache,
  no cookies. Everything else (`AsyncImage`'s profile photos, GoogleSignIn's
  own sessions) caches through `URLCache.shared`, which `AdditApp.init`
  makes memory-only after emptying what earlier builds left *(12-12)*.
  Before that, `Library/Caches/<bundle>/Cache.db` held 16 Drive file
  responses, Graph's `/me` (name and email) and people's profile photos. A
  new `URLSession` is ephemeral too. The only places drive data is kept are
  the deliberate ones: covers (`AlbumArtService`), audio for offline play
  (`AudioCacheService`), SwiftData.
- **An ID from outside the drive's own answers passes `CloudID` first.**
  Share links and chat song links are parsed by `AlbumShareLink.init?(url:)`,
  which refuses a folder or song ID that isn't shaped like one *(12-12)*.
  Drive's IDs are URL-safe base64; Graph's add `!`, `.` and `~`, and Addit's
  OneDrive IDs are `driveId|itemId`. IDs Drive or Graph hand back are taken
  as they come.
- **Every value in a Drive `q` goes through `GoogleDriveService.queryLiteral`**
  (backslash, then quote) *(12-12; the quote-only escaping let a name ending
  in `\` close its quotes)*. Every OneDrive ID in a path goes through
  `OneDriveService.pathSegment`. Never interpolate a value into either by
  hand.
- **OAuth is authorization code + PKCE in the system browser, nothing else.**
  Google: GoogleSignIn (AppAuth), `adopt(_:)` gate, scopes `drive` plus
  openid/email/profile. Microsoft: hand-rolled in `MicrosoftAuthService`,
  PKCE S256, a `state` checked on the callback *(12-12)*, fixed redirect
  `addit-msauth://callback`, `/consumers` tenant, scopes `Files.ReadWrite.All
  User.Read offline_access`. Never implicit or password flows, never a web
  view.
- **Logging is debug-only.** Every `print` is inside `#if DEBUG` (0 outside,
  checked 12-12), and none prints a token or an authorization code. Release
  builds log nothing of Addit's own.
- **Nothing runs code it fetched.** No web views, no `eval`, no plugins, no
  downloaded scripts. Audio and images are only decoded by AVFoundation and
  ImageIO.
- **ATS stays at its defaults**: no `NSAppTransportSecurity` key in
  `Info.plist`, so every connection is HTTPS with TLS 1.2+.
- **`/cover` never gets a credential.** It fetches Drive thumbnails
  anonymously, so it can only serve what's already public. A token there
  would create server-side access to Google data, which is exactly what CASA
  assesses hardest (see the memory on the OAuth review).
- **The site's pages stay hashable.** `tools/csp.py` allows inline scripts
  and `<style>` blocks by hash at deploy, and stops the deploy on a `style=""`
  attribute, an `on…=` handler or a `javascript:` link. The Functions set
  their own headers, since Cloudflare doesn't apply `_headers` to them. Keep
  `_headers`' `/*` rule the only one: a second `/*` replaces the first. The
  static pages' policy allows Cloudflare Web Analytics, which the edge
  injects into every HTML page (`static.cloudflareinsights.com`). It reports
  to the site's own `/cdn-cgi/rum` (`'self'`), with `cloudflareinsights.com`
  as its other endpoint. The first deploy left it out, and the policy blocked
  the site's visit counts. After changing any policy, check a live page in a
  real browser: local previews have no injected script.
- **No analytics where the address carries a user's data** (2026-12-16).
  Web Analytics records each page's path (not its query string). A share
  page's path is a Drive folder ID and an artist page's is the artist's name,
  and the privacy policy says what a link carries isn't stored. So both
  Functions answer with `Cache-Control: …, no-transform`, Cloudflare's
  documented opt-out from injecting it, and their policies allow no script,
  so it couldn't run anyway. A new page whose path carries user data does the
  same.

## The 48 checks

"Provider" means Google Drive or OneDrive enforces it server-side for every
request, with the user's own token; Addit can't widen it.

| ID | Check | Addit's answer | Evidence |
|---|---|---|---|
| 1.1.1–1.1.3 | Brute force, initial passwords, password storage | N/A: no passwords or accounts of Addit's own; sign-in is Google's or Microsoft's | `GoogleAuthService`, `MicrosoftAuthService` |
| 1.2.1 | No default credentials | None exist | — |
| 1.3.1–1.3.4 | Out-of-band codes | N/A: none sent | — |
| 2.1.1 | No tokens in URLs | Tokens only in `Authorization` headers. OneDrive's `/content` redirects to a short-lived pre-authenticated CDN URL by Microsoft's design; it's followed internally, never stored or logged | drive services' request builders |
| 2.2.1 | Logout invalidates tokens | Sign-out and Remove Account delete the tokens from the Keychain and memory. Grants are revoked at the provider (myaccount.google.com/permissions, account.live.com/consent) | `CloudAuthCoordinator.signOut`, `removeAccount` |
| 2.2.2 | Password change ends sessions | Provider's | — |
| 2.2.3 | Stateless tokens expire | Provider access tokens last about an hour; refresh tokens are revocable at the provider | — |
| 2.3.1–2.3.4 | Cookie flags, session tokens | N/A: no cookies (ephemeral sessions), no sessions of our own | `CloudSession` |
| 2.4.1 | Re-auth for sensitive actions | Destructive actions confirm first and move to Drive's trash, never a permanent delete; the provider authorizes each | `GoogleDriveService.deleteFile` |
| 3.1.1 | Least privilege | Scopes as above; `drive` justified to Google (drive.file can't reach a shared folder's contents, proven 2026-11-13) | memory `why-addit-needs-full-drive-scope` |
| 3.1.2–3.1.4 | Access control can't be tampered with, fails closed, no IDOR | Provider | — |
| 3.1.5 | Anti-CSRF, anti-automation | OAuth `state` + PKCE; no API of our own to automate; provider rate limits | `MicrosoftAuthService.signIn` |
| 3.1.6 | Directory browsing | Site: Pages lists no directories | — |
| 3.2.1 | Secure OAuth flows only | Authorization code + PKCE, system browser | as above |
| 3.2.2 | redirect_uri and state validated | Google: GoogleSignIn. Microsoft: fixed redirect, `state` compared on the callback | `MicrosoftAuthService.signIn` |
| 3.3.1 | Admin interfaces use MFA | N/A: Addit has no admin interface, and no accounts of its own (users' 2-step is their Google or Microsoft account's). Good practice, not required: 2-step on the accounts that control the app (Google Cloud, Azure, Cloudflare, Apple, GitHub) | — |
| 4.1.1 | TLS 1.2+ everywhere | App: ATS defaults. Site: only TLS 1.2 and 1.3 accepted (1.0/1.1 refused, checked 12-12), HSTS | `Info.plist`, `_headers` |
| 4.1.2 | Trusted certificates | System trust store, no pinning overrides; the site's certificate is Cloudflare's | — |
| 4.1.3 | No weak cryptography | CryptoKit SHA-256 and `SecRandomCopyBytes` only; no custom crypto; no MD5/SHA-1 in the binary | binary imports |
| 4.1.4 | Crypto fails securely | A failed random draw stops the sign-in *(12-12)* | `randomURLSafeString` |
| 5.1.1–5.1.10 | Injection, SSRF, XSS, file inclusion | No server. Drive queries escaped, IDs validated; the site's pages escape everything they echo; `/cover` pins its ID format and fixed hosts (no SSRF) | `queryLiteral`, `CloudID`, `functions/` |
| 5.2.1 | Upload limits, no execution | Uploads are files the user picked, sent to their own drive; never executed | `TransferService` |
| 6.1.1 | No known-vulnerable components | OSV: none for GoogleSignIn 8.0.0, AppAuth 1.7.6, GTMAppAuth 4.1.1, gtm-session-fetcher 3.5.0, GoogleUtilities 8.1.0, AppCheck 11.2.0, Promises 2.4.0 (12-12) | `Package.resolved` |
| 6.2.1 | Debug off in production | Release builds compile out `#if DEBUG`, `get-task-allow` false. Settings → Developer in a release build holds only appearance preferences; its tools are debug-only | `SettingsView` |
| 6.3.1 | Origin header not trusted | N/A | — |
| 6.4.1 | No subdomain takeover | hollowpoint.tv and www point at Cloudflare; nothing dangling | DNS |
| 6.5.1 | No credentials in logs | See logging rule | — |
| 6.6.1 | Nothing sensitive in browser storage | The site uses none (no localStorage, sessionStorage or cookies) | site JS |
| 6.7.1 | Server secrets stored securely | The site's Functions hold none. The retired beta waitlist's D1 binding was the only binding | `tools/retired/api-beta.js` |

## The mobile questionnaire

TAC's report for KeePassium (iOS, no backend, 2024) used 23 questions drawn
from OWASP ASVS, answering the web-only ones "not applicable: no backend
server". Addit's answers, in that order:

1. **Trust boundaries and data flows documented**: this file and the privacy
   policy (hollowpoint.tv/addit/privacy): phone ↔ Google/Microsoft only.
2. **No insecure client technologies**: Swift/SwiftUI on the current SDK; no
   plugins, no web views.
3. **Access control enforced by trusted points, never the client**: the
   provider, on every request.
4. **Sensitive data identified and classified**: tokens (highest), drive
   content and metadata (the user's own, cached in the sandbox), account
   identifiers (emails and names, in app preferences).
5. **Protections applied per level**: tokens in the Keychain, this device
   only; content under iOS Data Protection; nothing leaves the phone except
   to the provider it came from.
6. **Integrity, no untrusted code**: Apple-signed; nothing downloaded runs.
7. **Subdomain takeover**: as 6.4.1; the only domain the app relies on is
   hollowpoint.tv, for universal links (the AASA).
8. **Anti-automation**: no backend; provider quotas; the app paces itself
   (Find Music: four lookups at a time, bounded pages).
9. **Untrusted files outside a web root**: N/A, no web server stores uploads.
10. **Untrusted files scanned**: audio and images are the user's own or
    shared with them by people they chose; only decoded, never executed;
    uploads land in the user's own drive.
11. **No secrets in API URLs**: as 2.1.1.
12. **Authorization at URI and resource level**: the provider's.
13. **HTTP methods restricted**: N/A, no API of our own.
14. **Secure, repeatable build and deploy**: `./deploy` and Xcode archive and
    export; signing in a gitignored config; distribution through App Store
    Connect; the site through `deploy.sh`.
15. **Redeployable from a runbook**: the git repository plus `AGENTS.md`'s
    build steps; the site's `deploy.sh`.
16. **Integrity of security configuration verifiable**: git history of
    `Info.plist`, the entitlements and `_headers`; the yearly re-check below.
17. **Debug modes off**: as 6.2.1.
18. **Origin header**: N/A.
19. **SameSite cookies**: N/A, no cookies.
20. **LDAP injection**: N/A.
21. **File inclusion**: no remote content is executed; on-device paths are
    stored relative to Documents and resolved inside the sandbox; a link
    can't name a file on the phone.
22. **Private data encrypted at rest**: tokens in the hardware-backed
    Keychain; everything else under iOS Data Protection (class "until first
    user authentication", so the lock screen can play the next track).
23. **Constant-time crypto**: CryptoKit and the Security framework only; no
    custom crypto, no secret comparisons.

## What a scanner will flag, and the answer

- **`malloc`, `memcpy`, `sscanf`, `fopen`, `NSLog` among the imports**: from
  the Swift runtime and Google's sign-in libraries. Addit's own code calls
  none of them.
- **Binary not encrypted** (`cryptid 0`): an exported `.ipa` isn't; Apple
  encrypts it for App Store and TestFlight installs.
- **"client_secret" strings, OAuth client IDs, "hardcoded keys"**: AppAuth's
  field names and public client identifiers. Installed apps have no client
  secret; PKCE replaces it.
- **Custom URL schemes**: Google's reversed client ID (its sign-in callback)
  and `addit://`, a Simulator test shim for share links, parsed by the same
  validated `AlbumShareLink`.
- **Data in UserDefaults**: the account list (emails, names, photo URLs) and
  preferences; no tokens. Covered by Data Protection.
- **No jailbreak detection, no certificate pinning**: neither is required at
  AL1; no secrets on the device would be protected by either, beyond the
  Keychain's own protection.
- **Keychain "AfterFirstUnlock"**: needed for locked-screen playback; it's
  "ThisDeviceOnly".
- **Libraries not at their latest major versions**: no known
  vulnerabilities (6.1.1). Upgrading GoogleSignIn needs
  `restorePreviousSignInNoRefresh` rechecked (`skill://cloud-services`).

## What to hand the lab

The App Store export `.ipa` of the build that's on TestFlight
(`build/export/Addit.ipa`), this file's answers, and on request: code
snippets for the rules above, a TestFlight link
(https://testflight.apple.com/join/6mXbb7ph), and the privacy policy.

## The yearly re-check

Each assessment, and after any change to sign-in, networking or the site:

```bash
# Binary: PIE, stack canary, ARC, stripped, no debugger entitlement
A=build/export/Addit.ipa; T=$(mktemp -d); unzip -q "$A" -d "$T"; B="$T"/Payload/Addit.app/Addit
otool -hv "$B" | tail -1                       # flags include PIE
nm -u "$B" | grep -c ___stack_chk_guard        # ≥1
nm "$B" | grep -c ' t '                        # 0 (stripped)
codesign -d --entitlements :- "$T"/Payload/Addit.app | grep -A1 get-task-allow   # false
# Logging outside #if DEBUG: must be none (see the 2026-12-12 audit's script)
# Dependencies: query api.osv.dev for each pin in Package.resolved
# The network cache: after a sim run, Cache.db must hold no googleapis/graph entries
# Site: headers and TLS
curl -sI https://hollowpoint.tv/addit/ | grep -iE 'strict-transport|content-security|x-frame|permissions|access-control'
openssl s_client -connect hollowpoint.tv:443 -tls1_1 -cipher 'DEFAULT:@SECLEVEL=0' </dev/null   # must fail
```
