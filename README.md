# Where to Watch

Tell it which streaming services you have; search any movie or show and it
shows where you can watch it: **on your services** first, then free (with
ads, or with a library card via Kanopy/Hoopla), other subscriptions, rent and
buy. Also:

- **On My Services**: what's popular right now on the services you have
- **Siri / Shortcuts**: "Where to watch in Where to Watch" → it asks for a
  title and answers out loud
- Your service picks sync across your devices through iCloud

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
   `com.TEAMID.wheretowatch` with iCloud for syncing your service picks).
3. **App Store Connect → Apps → + → New App**: iOS, name "Where to Watch"
   (or any free name), bundle ID `com.TEAMID.wheretowatch`, any SKU.
4. **Actions → 2. Build to TestFlight → Run workflow**, then add testers in
   App Store Connect → TestFlight.

No Xcode step is needed (there's no CloudKit database).

**0. Check build** compiles on every push. **5. Screenshots** runs it in the
Simulator against the real TMDB API (needs the secret).

This product uses the TMDB API but is not endorsed or certified by TMDB.
