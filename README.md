# Where to Watch

Tell it which streaming services you have; search any movie or show and it
shows where you can watch it: **on your services** first, then free (with
ads, or with a library card via Kanopy/Hoopla), other subscriptions, rent and
buy. Also:

- **On My Services**: what's popular right now on the services you have
- **Siri / Shortcuts**: "Where to watch in Where to Watch" → it asks for a
  title and answers out loud
- **Shared with family**: Services → Share with family sends an
  invitation; whoever accepts sees the same list, and changes either of you
  make sync to both (iCloud/CloudKit, no server)
- **Sign in**: each of your services has a Sign in button that opens its app
  or sign-in page, where iCloud Keychain AutoFill offers the login. To share
  logins with family, keep them in a shared group in the Passwords app
  (Passwords → + → New Shared Group). The app never sees or stores passwords.

Runs on iPhone, iPad and Mac (the iPad app, via TestFlight). Data comes from
[TMDB](https://www.themoviedb.org); streaming availability comes from
JustWatch through TMDB. No ads, no tracking, no account.

## Setup

Uses the organization's signing secrets like the other apps (`TEAMID`,
`GH_PAT`, `FASTLANE_KEY_ID`, `FASTLANE_ISSUER_ID`, `FASTLANE_KEY`,
`MATCH_PASSWORD`, plus `Match-Secrets`).

1. **TMDB key**: themoviedb.org → Settings → API → request a Developer key.
   Copy the **API Read Access Token** and add it to this repo as the
   Actions secret **`TMDB_TOKEN`**. It's built into the app, so nobody has to
   enter it.
2. **Actions → 1. Add identifier → Run workflow** (registers
   `com.TEAMID.wheretowatch` with iCloud).
3. **iCloud container** (for sharing the list), same as the Budget app:
   - [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list/cloudContainer)
     → Identifiers → filter **iCloud Containers** → **+** →
     `iCloud.com.TEAMID.wheretowatch` (this one really is the word TEAMID;
     the app uses that exact container name).
   - **App IDs** → `com.TEAMID.wheretowatch` → iCloud → **Configure** →
     tick that container → **Save**.
   - **Actions → 1. Add identifier** again, so the profile includes it.
4. **CloudKit record type** (browser only, no Xcode):
   [CloudKit Console](https://icloud.developer.apple.com/) →
   `iCloud.com.TEAMID.wheretowatch` (literally) → **Development** → Schema → Record
   Types → **+** → name it `Services` → add a field `providers`, type
   **String** → Save. Then **Deploy Schema Changes…** to Production.
5. **App Store Connect → Apps → + → New App**: iOS, name "Where to Watch"
   (or any free name), bundle ID `com.TEAMID.wheretowatch`, any SKU.
6. **Actions → 2. Build to TestFlight → Run workflow**, then add testers in
   App Store Connect → TestFlight.
7. In the app: pick your services, then **Services → Share with family**
   and send the invitation to Mindy. She opens it on her iPhone (with the app
   installed from TestFlight) and the list appears.

**0. Check build** compiles on every push. **5. Screenshots** runs it in the
Simulator against the real TMDB API (needs the secret).

This product uses the TMDB API but is not endorsed or certified by TMDB.
