# Slug Watcher

Slug Watcher is a multiplatform Flutter app for tracking online serialized publications across Android, iPad/iOS, and Web. Each tracked source records the publication name, URL, latest chapter read, and last read date, and syncs across your devices with offline-first conflict resolution and deletion tombstones.

## Features

- Add a source with name, URL, and current chapter.
- Update latest chapter read (automatically refreshes last read date).
- Manually edit the last read date or source URL.
- Tap a URL to copy it to the clipboard.
- Delete a source (propagates across synced devices via tombstones).
- Responsive layout for phone, iPad/tablet (2–3 column grid), and desktop web.
- Light, dark, and system theme modes.
- Multi-device sync via **GitHub Gist** (recommended) or **Google Drive `appDataFolder`**, plus manual JSON export/import backup.

## Safely Upgrading Your Existing Android App

> **Important:** To keep the bookmarks already stored on your Android phone, install the new build over your existing app using the **same package ID (`com.sumeetv.slugwatcher`)** and **same signing key**. Uninstalling first or switching signing keys wipes app-local storage.

Before migrating devices, the new app also reads your existing local `tracked_sources` data seamlessly (legacy items without `updatedAt` timestamps are preserved and migrated on first sync/edit). As an extra safety net, open **Sync settings → Copy backup JSON** right after upgrading to save a copy of your bookmarks.

## Installing on iPad

You have three options depending on whether you want zero-maintenance updates or a native Xcode build:

### Option 1: Installable iPad Web App (PWA — Recommended, no 7-day re-sign)
1. In GitHub, open **Settings → Pages** and set **Source** to **GitHub Actions**.
2. Go to **Actions → Deploy Web PWA to GitHub Pages → Run workflow**.
3. On your iPad, open the published URL (`https://<username>.github.io/slug-watcher/`) in Safari.
4. Tap **Share → Add to Home Screen** to install Slug Watcher full-screen with its own icon.
5. Open the app and connect sync (see below) to pull your Android bookmarks immediately.

### Option 2: Native iPad Build via Xcode (macOS)
1. Install full Xcode from the App Store and CocoaPods (`brew install cocoapods`).
2. Run `flutter pub get` and open `ios/Runner.xcworkspace`.
3. Under **Runner → Signing & Capabilities**, select your Apple ID / Team.
4. Connect your iPad and run `flutter run -d <ipad-id> --release` (or click Run in Xcode).

### Option 3: Unsigned IPA from GitHub Actions (AltStore / SideStore)
Every push to `main` builds an unsigned `SlugWatcher-unsigned.ipa` artifact under **Actions → CI → Build iOS (Unsigned IPA)** that can be sideloaded with AltStore or SideStore.

## Multi-Device Sync Setup

### Option A: GitHub Gist Sync (Recommended — Zero OAuth Console Setup)
Works identically on Android, iPad (native & PWA), and Web using a private secret gist named `slug_watcher_sync.json`.

1. On GitHub, go to **Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token**.
2. Under **Repository access**, leave **Public Repositories (read-only)** or none (no repository access is required).
3. Under **Account / User permissions**, set **Gists** to **Read and write**.
4. In Slug Watcher on your **Android phone**, tap **Set up sync**, stay on **GitHub Gist**, paste your token, and tap **Connect & sync**.
   - Slug Watcher automatically discovers any existing `slug_watcher_sync.json` gist or creates a new secret gist and uploads your bookmarks.
5. Copy the **Gist ID** (optional — it is also auto-discovered) and connect on your **iPad** using the same token.
   - Your token is stored securely in Keychain / Android Keystore via `flutter_secure_storage` (never committed to git or included in exported JSON backups).

### Option B: Google Drive `appDataFolder` Sync
Uses the non-sensitive `https://www.googleapis.com/auth/drive.appdata` scope to store `slug_watcher_sync.json` in your app-private Google Drive folder.

1. Create OAuth clients in Google Cloud Console and enable the **Google Drive API**.
2. **Android:** Keep package name `com.sumeetv.slugwatcher` and register your debug/release SHA-1 fingerprints.
3. **iOS / iPadOS:** Create `ios/Runner/GoogleSignIn.local.xcconfig` (git-ignored):
   ```xcconfig
   GOOGLE_IOS_CLIENT_ID = YOUR_IOS_CLIENT_ID.apps.googleusercontent.com
   GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps.YOUR_IOS_CLIENT_ID
   ```
   Or pass `--dart-define=GOOGLE_IOS_CLIENT_ID=YOUR_IOS_CLIENT_ID.apps.googleusercontent.com` at build time (along with the reversed URL scheme). Without this configuration, Google Sign-In safely shows a setup hint instead of crashing on iOS.
4. **Web:** Add your local and GitHub Pages origins to authorized JavaScript origins and build with:
   ```sh
   flutter build web --release --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID
   ```

> If you previously signed in before Drive sync was added, sign out and sign in once so Google grants the `drive.appdata` scope.

### Option C: Manual JSON Export / Import
Inside **Set up sync / Sync settings**, use **Copy backup JSON** on one device and **Import backup JSON** on another. Imports merge safely using the same per-item last-write-wins sync engine.

## Development Commands

```sh
flutter pub get
dart format .
flutter analyze
flutter test
flutter build apk --release
flutter build web --release
flutter build ios --release --no-codesign
```
