# Personal Library

A local web app for private files, photos, and video. Supabase Auth handles email/password sign-in. Files live under `personal-library/<Supabase user ID>/` in a private Backblaze B2 bucket, and music can go to a private Cloudflare R2 bucket instead. The iPhone and Mac apps have a form for making an account; the website does not.

## Run locally

Requires Node.js 22.9 or later.

1. Run `npm ci`.
2. Fill in `.env` using `.env.example`. The B2 key needs read/write access to the private bucket and its `personal-library/` prefix. Use the S3-compatible HTTPS endpoint with the matching region. Keep these values in the ignored `.env` file. The `R2_` values are optional; see Music below.
3. Create or confirm your email/password user in Supabase Auth.
4. Run `npm start` and open http://127.0.0.1:8787. Use `PORT=8789 npm start` if that port is in use.

Sign-in sessions stay local to the app process and reset when it restarts. The earlier prototype's files at the root of `personal-library/` do not belong to an authenticated user's folder and are not listed automatically.

## Video playback

The app stores and serves each original file byte for byte. It recognizes common video extensions including MP4, MOV, MKV, WebM, and AVI. Playback and seeking depend on the browser and device supporting the file’s container and codecs. All originals can be downloaded. The app streams the original with HTTP byte-range support. Playback copies from earlier versions are no longer used and are still in B2 if they were previously generated.

Uploads pass through the local app, with multipart transfers from the local app to B2 for larger files. The browser upload itself does not resume across a connection loss.

Before public deployment, disable self-service Supabase signups if this project is intended only for invited users. Cloudflare deployment needs HTTPS session handling and direct-to-B2 uploads for large files. Native backups and on-device file encryption are not enabled in this build.

## Music

With the four `R2_` settings filled in, new audio files (MP3, M4A, FLAC, WAV, AAC, OGG and Opus) are stored in that R2 bucket. Movies, photos, other files and all thumbnails stay in B2. R2 charges nothing for downloads and is free up to 10 GB for the whole Cloudflare account, so once the music bucket would pass 9 GB, further songs go to B2. The apps show both as one library. Music already in B2 stays there and keeps playing. Leave the four settings empty to keep everything in B2; songs already in R2 are then not listed.

`node --test test/*.test.mjs` checks these rules, and the iPhone app's cloud function, without reading `.env` or using the network.

## Mac app

A native SwiftUI app in [mac/](mac/), for macOS 26 or later. It shows films only. Like the iPhone app it talks to Supabase and Backblaze directly, so no server has to run. `mac/build-app.sh` builds `mac/dist/Personal Library.app` with the project's address and publishable key from `.env`. Built any other way, as in the tests, it uses a local server on port 8789. `mac/project.yml` is the source of the Xcode project: run `xcodegen generate` in `mac/` after adding files.

Upload with the toolbar button or by dropping files on the window. Movies can be given a thumbnail in the upload sheet, on the progress panel while they upload, or later from the movie's More menu. It is stored in B2 beside the original. **Select** in Movies, or a film's menu, deletes films. Deleting removes every stored version from B2, and cannot be undone; the key needs permission to delete files. The app remembers on this Mac where each movie was left, and keeps one frame per movie in `~/Library/Caches/local.personallibrary.mac`, so originals are not read from B2 again for thumbnails. Signing out deletes those pictures.

MP4 and MOV play in Apple's player. MKV, WebM, AVI, WMV, FLV and Ogg, and anything Apple's player refuses, play through mpv, from the LGPL build of [MPVKit](https://github.com/mpvkit/MPVKit) 1.1.1. Its frameworks are kept in `mac/Packages/MPV/Frameworks`; if they are missing, run `mac/Packages/MPV/fetch.sh`, which downloads and checks them. With mpv there is no picture in picture, HDR films are shown in standard range, and no frame is taken for the thumbnail, so choose one yourself.

In the player, double-click the left or right side to skip 10 seconds and the middle for full screen. Pinch to zoom, then drag or scroll to move the picture. Keys: Space plays and pauses, the left and right arrows skip, up and down change the volume, F is full screen, Z fills the window, 0 resets the zoom, M mutes and Esc goes back. Subtitles and audio languages come from the file; an SRT or VTT file can be added and is kept on this Mac only.

The tests run the real `server.mjs` with in-memory storage and a synthetic account, without reading `.env` or touching B2. The media folder needs a short MP4, and one named `Two Languages.mp4`, about a minute long, with English and Tamil audio and two subtitle tracks. `Two Languages.mkv` is the same film as an MKV, with the title `Dolby 5.1` on its English audio. Start it, then press **Product → Test**:

```sh
FIXTURE_MEDIA=/folder/with/test/movies PORT=8791 node --import ./mac/TestSupport/fixture.mjs server.mjs
```

The line figures on the sign-in and empty screens are Hairline figures, drawn with the engine of [@lucasmarkes/hairline](https://www.npmjs.com/package/@lucasmarkes/hairline) (MIT). Their sources are `sleeves.js` and `tin.js` in `mac/Design`; `embed.mjs` there writes the pages the app loads.

## iPhone app

A native SwiftUI app in [ios/](ios/), for iOS 26.1 or later. It looks like Apple TV on an iPhone and does what the Mac app does: MKV and the other formats through mpv, subtitles and audio languages, resuming, thumbnails, selecting and permanent deletion. Photos, music and other files are not shown; they stay in the storage for apps of their own. Its screens are its own. Everything behind them is in [shared/](shared/), which both apps build from. `ios/project.yml` is the source of the Xcode project: run `xcodegen generate` in `ios/` after adding files.

In the player, double-tap the left or right side to skip 10 seconds and the middle to fill the screen. Pinch to zoom, then drag to move the picture. Upload films from Files or the photo library with the arrow button, and keep the app open until an upload has finished. Where each film was left is remembered on each device by itself.

The app needs no Mac and no server of ours. Supabase signs in, a small function in the same project ([supabase/functions/library](supabase/functions/library/)) checks what the account may do and hands out private links that work for 12 hours, and films go straight between Backblaze and the iPhone. The storage keys stay in Supabase; the app holds only the project's address and publishable key.

There is one library, and each account has a role in it, set in Supabase under **Table Editor → library_members → role**:

| Role | May |
|---|---|
| `none` | Nothing. Every new account starts here |
| `viewer` | Watch the films and play the music |
| `admin` | Also upload, change, save copies and delete |

People make their own account in the app, and an admin then gives each a role. To let everyone in at once instead, run `supabase/open-door.sql` in the Supabase SQL editor. The function checks it on every request, so a change works at once. Links already handed out last up to 12 hours. The website still uses the local server, where everyone has a library of their own.

A sign-in has no end date. It is kept on the device and renewed until the person signs out, and being offline or a busy server does not end it.

To share an app, share the built app. It has the project's address and publishable key inside, so nobody needs a key. Only someone who builds from this source needs those two lines in a `.env` file.

1. Run `supabase/deploy.sh` once, and again after changing the function or the B2 key. It opens Supabase's sign-in in the browser.
2. Run `ios/build-ipa.sh` and add `ios/dist/Personal Library.ipa` in [LiveContainer](https://livecontainer.github.io).

The tests in `shared/Tests` run in both apps, against the same offline test server as above. Start it, then press **Product → Test** with an iPhone simulator chosen.

## Android app

A native Kotlin app in [android/](android/), for Android 12 or later on 64-bit ARM phones. It is built with Jetpack Compose and Material 3 Expressive, so it looks like a Pixel's own apps: the colours come from the wallpaper, and it follows the light or dark theme. It does what the iPhone app does, with the same cloud function and the same roles, so run `supabase/deploy.sh` as described above first.

It is laid out for foldables. A folded phone gets a bar along the foot and one page at a time; an open one gets a rail down the side, with the list of films next to the chosen film and the gap between them on the hinge. Half folded on a table, the film plays on the upright half and the controls lie on the other. Folding and unfolding do not interrupt a film.

Films play in Android's own player (Media3). Anything it can't play whole, such as DTS sound or WMV, plays through mpv. Leaving the app while a film plays puts it in a small window; songs play on in the background, except those that need mpv. Double-tap the left or right side to skip 10 seconds and the middle to fill the screen. Pinch to zoom. Saved copies go to Downloads. Keep the app open until an upload has finished. Songs stored in R2 are not listed.

1. Install a JDK (17 or later) and the Android SDK, and give the SDK's folder in `android/local.properties` as `sdk.dir=/path/to/sdk`, or open `android/` in Android Studio, which does it for you.
2. Fill in `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in `.env`. Only these two are read, and only they go into the app.
3. Turn on USB debugging on the phone, connect it, and run `./gradlew :app:installRelease` in `android/`.

Without `android/keystore.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) the release is signed with this computer's debug key. That is fine for your own phone, but an update must be signed with the same key as the app it replaces.

To try the app without Supabase or B2, start the test cloud. It runs the real cloud function with in-memory storage and three synthetic accounts, an admin, a viewer and one with no access, and prints their sign-ins:

```sh
FIXTURE_MEDIA=/folder/with/test/files node android/TestSupport/cloud.mjs
adb reverse tcp:8792 tcp:8792
cd android && ./gradlew :app:installDebug -PlibraryUrl=http://127.0.0.1:8792 -PlibraryKey=sb_publishable_fixture
```

`./gradlew :app:testDebugUnitTest :app:lintDebug` runs the unit tests and checks. On the Android emulator, mpv decodes video without the hardware decoder, which gives it no picture there.

mpv comes from [libmpv-android](https://github.com/jarnedemeulemeester/libmpv-android) 1.1.0, which is GPL-3.0-or-later, unlike the LGPL build in the Mac and iPhone apps. Keep that in mind before giving the built app to others. The typeface is Google Sans Flex, under the [Open Font License](android/licenses/GoogleSansFlex-OFL.txt).

## Music app

A native SwiftUI app in [music/](music/), for iOS 26.1 or later, called My Music. It uses the same accounts and roles as the film apps. Songs are in Cloudflare R2, up to 9 GB, and what they are called is in the `songs` table in Supabase. It asks the same cloud function, under `/library/music`.

Admins add songs from Files with the plus at the top: MP3, M4A, AAC, FLAC, WAV and AIFF. Title, artist, album, track, year and cover are read from the file, and can be corrected before adding or later with **Edit** in a song's menu. Keep the app open until the songs have been added. Everyone can play, shuffle, repeat, queue and search, with playback in the background and controls on the lock screen. Favourites and what was played lately are kept on each iPhone by itself. It is laid out like Apple Music, with Home, New, Library and Search, and follows the iPhone's light or dark setting.

Run `music/build-ipa.sh` and add `music/dist/My Music.ipa` in LiveContainer. If nothing happens after choosing files, hold the app's icon in LiveContainer, open its settings and turn on **Fix File Picker**. The film app needs the same for uploading from Files. `music/project.yml` is the source of the Xcode project. The line figure is `music/Design/turntable.js`; `embed.mjs` there writes the page the app loads, and `icon.swift` draws the icon.

The tests need the offline test cloud, which runs the real function with everything else in memory:

```sh
FIXTURE_MUSIC=/folder/with/songs node music/TestSupport/cloud.mjs
```
