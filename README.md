# Tsuki · pure Blood rewrite

A rewrite of the Android app **Tsuki** (`com.tsuki.mai`, version 1.7.2 / build 46, the "Suki" keyframe video editor)
in pure [Blood](https://github.com/anomalyco/blood), with a Bone Native mobile UI.

Every source file in this repository is Blood. There is no Java, Kotlin, JavaScript or bundled script code.

## Download

**Prebuilt APK:** [`dist/Tsuki-1.7.2.apk`](dist/Tsuki-1.7.2.apk) — 635 KB, `com.tsuki.mai`, version 1.7.2 (46),
`arm64-v8a`, Android 9+ (minSdk 28). It is signed with the standard debug key, so install it with
`adb install -r dist/Tsuki-1.7.2.apk` or copy it to the phone and open it.

> **Scope note:** the upstream app's *Luminar* frame-interpolation feature and its *tools* category are
> intentionally **not** ported. They were dropped from the model, JSON format, effects, UI and tests.

## Layout

```
Blood-Test/
├── package.blood          # app package (UI) – depends on bone + core
├── app.blood              # reactive shell: State, Msg, initial(), on(), draw() and the 5 tabs
├── app_tests.blood        # 10 end-to-end UI tests driven through bone.Test
├── Info.plist             # bundle metadata (Tsuki / com.tsuki.mai / 1.7.2 / 46)
├── icon-192.png           # launcher icon (taken from the upstream Tsuki adaptive icon)
├── dist/
│   └── Tsuki-1.7.2.apk    # built, aligned and signed APK (arm64-v8a)
└── core/                  # dependency-free domain package (runs in the VM test engine too)
    ├── model.blood        # Project, Layer, Track, Key, easing, keyframe edit operations
    ├── playback.blood     # Transport: play/pause, ticks, loop wrap, skip debounce, jog frame stepping
    ├── history.blood      # undo / redo snapshot stacks (limit 50)
    ├── effects.blood      # Wave sharpness math + motion blur shutter / sample math
    ├── scripts.blood      # script registry, sandbox policy, instruction budget, built-in scripts
    ├── policy.blood       # AccountPolicy JSON, gate state, feature restrictions, messages
    ├── project_io.blood   # project / settings JSON serialization
    ├── export.blood       # export presets, SHA-256, cache keys, ExportJob state machine, ExportCache
    └── *_tests.blood      # 49 domain tests (VM engine)
```

## Running

The workspace used during development is a `workspace.blood` with the packages `bone-native/bone`,
`Blood-Test/core` and `Blood-Test`.

```sh
blood check Blood-Test                # type/ownership check (clean)
blood lint Blood-Test                 # lint (clean, exit 0)
blood test --engine vm -k "core."     # 49 domain tests in the VM
blood test -k "app."                  # 10 end-to-end UI tests (native engine, Bone Native bone.Test)
```

Results at the time of writing:

| Suite | Engine | Passed |
|---|---|---|
| `core.*` domain tests | VM | 49 / 49 |
| `app.*` UI tests | native (Bone Native `bone.Test`) | 10 / 10 |

### Building the Android APK

`dist/Tsuki-1.7.2.apk` was produced from this source by Bone Native's Android flow (`blood build droid --release
--opt=z --lto=full --emit cdylib --target android-arm64`) and Android SDK build-tools 35 + NDK r27c:

1. `python tools/names.py <path to Blood-Test>` in the `bone-native` checkout copies the app to `build/app` and
   regenerates `bone/parts.blood`, `workspace.blood` and the `droid`/`entry` package files.
2. Because `app` depends on the sibling `core` package, move `build/app/core` to `build/core`, point `app`'s
   `core` dependency at `../core`, and list `build/core` next to `build/app` in `bone-native/workspace.blood`.
   (`app.State` has field defaults and `app.initial()` is just `State {}`, so the stock `droid` and `entry`
   front doors compile unchanged.)
3. Run `blood pkg lock` and the `blood build droid ... -o build/android/Tsuki/lib/arm64-v8a/libapp.so` step.
4. Generate `classes.dex` with `blood run tools/classes.blood -- build/android/Tsuki/classes.dex` (no optional
   `BoneAlarm`/`BoneNotify`/… classes are needed by this app).
5. Copy `tools/AndroidManifest.xml`, fill in `com.tsuki.mai` / `Tsuki` and set versionCode 46 / versionName 1.7.2,
   run `tools/features.py android`, compile the icon with `aapt2 compile`, link with `aapt2 link -I android.jar`,
   append `classes.dex` and `lib/arm64-v8a/libapp.so` stored, `zipalign -P 16 4`, and sign with `apksigner`
   (v3 scheme; the debug keystore is generated with `keytool`).

The resulting package was verified with `apksigner verify`, `zipalign -c -P 16 4`, `aapt2 dump badging` and
`dexdump`. It has not been run on a physical device or emulator in the authoring environment.

## What the app does

Five bottom tabs, no Luminar and no tools tab:

| Tab | Contents |
|---|---|
| **Editor** | Gradient preview with live timecode and selected-layer coverage, scrub slider, transport (skip −1 s/+1 s, play/pause, loop, frame-jog), add layer of any of 6 kinds, layer list with visibility/lock chips, duplicate / split / raise / lower / delete, undo / redo, and a keyframe inspector (Opacity, Position X/Y, Scale, Rotation) with live values at the playhead and add/remove key buttons. |
| **FX** | Wave sharpness (soft ↔ sharp), amplitude, speed, compact/expanded overlay with live sample count and an 18-bar preview; Motion blur switch, shutter angle (5° steps), sub-frame samples and computed blur length in ms. |
| **Export** | Five presets (720p30, 1080p30, 1080p60, 4k30, square), render queue with state chip, progress bar, frame counter, ETA and message, export/cancel buttons, and a render cache with size, per-entry remove and clear. |
| **Scripts** | Instruction budget (`150,000,000` per run) with resets, aborts and cooperative cancel; the three built-in scripts (Push In, Shake, Fade Out); and an output log. Script edits go through the normal undo history. |
| **Account** | Account gate with state chip, message, uid/status and feature chips (export / scripts); paste-and-apply policy JSON; seven demo policies (active, suspended, banned, link required, refresh required, offline local, export limited); and preferences (dark/light theme, Tsuki/Transform motion style, save/load project through the `storage` bridge). |

Dark and light palettes are applied at draw time (`v.env.dark`).

## Parity: ported vs simplified vs omitted

### Ported faithfully (pure Blood)

- **Timeline model** – projects, layers and their 5 scalar tracks (opacity, position X/Y, scale, rotation),
  keyframes with easing (`Linear`, `Hold`, `EaseIn`, `EaseOut`, `EaseInOut`), track sampling, splitting tracks
  at the playhead, layer add/remove/duplicate/reorder/split, visibility, locking, playhead stepping and
  timecode formatting.
- **Playback transport** – play/pause/loop wrap, end-of-timeline stop, rate clamping, skip-button 30 ms
  debounce, 1 s seek vs. 1-frame jog step, `jog_banner` text, scrub-pauses-playback.
- **Undo / redo** – whole-project snapshots, redo branch cleared on a new edit, limit of 50 with oldest trimmed.
- **Wave sharpness math** – `clampSharpness` behaviour (non-finite → 0, clamp to ±1), touch-x and
  screen-x conversions, oscillate evaluation, sharpness label format, overlay sample counts (compact vs.
  expanded, sharpness-dependent), expanded `yMax` resolution, handle picking.
- **Motion blur math** – shutter angle → blur milliseconds for a frame rate, per-layer override,
  sample-count clamping, sample time offsets, active check.
- **Account policy** – JSON field names and defaults (`uid`, `accountStatus`, `telegramLinked`,
  `restrictedFeatures`, `customMessage`, `restrictionReason`, `verificationRequired`, `verificationReason`,
  `pendingTelegramUsername`, `botUsername`, `suspensionExpiresAt`, `policyTtlSec`, …), gate state machine
  (`Verified`, `RestrictedLock`, `LinkRequired`, `RefreshRequired`, `Checking`), banned/expiry/verification
  rules, feature restrictions, local-offline and banned fallbacks, message selection, ISO-8601 instant parsing
  to epoch milliseconds, default TTL 900 s and TTL expiry check.
- **Script host sandbox policy** – class shutter always false, enhanced Java access feature disabled,
  observer threshold 50 000, JS-like coercion helpers (`asDouble`/`asInt`/`asLong`/`asBool`, NaN fallback,
  Java-style rounding, truthiness), 150 M instruction budget, cancellation, abort counters, cost accounting.
- **Export cache behaviour** – real SHA-256 (own implementation, FIPS test vectors verified) over the
  normalized project JSON + preset geometry + renderer version; playhead / selection / next-id changes do
  not change the key; preset selection, frame counts, cache hit/miss counters, LRU-style eviction by age,
  entry replacement, remove and clear.
- **Persistence format** – project JSON (layers, tracks, keys, interpolation codes, effect settings) and
  settings JSON, with version guard and clamping on load.

### Simplified / simulated

- **Export rendering** – there is no MediaCodec / encoder binding. `ExportJob` is the real state machine
  (Idle → Preparing → Rendering → Finalizing → Done, plus Cancelled / Failed) driven by a 50 ms timer and a
  simulated high-speed encoder. The cache key and cache entries are real; finished renders are not actual files.
- **Scripts** – no Rhino/JS engine is embedded. The sandbox policy and budget are real; the three built-in
  scripts run as native operations that produce the same keyframes and log lines.
- **Networking** – no Telegram bot calls, Firebase sync or remote policy worker are made. Policies are
  applied from JSON text or from the built-in demo policies; offline-local mode is modelled in `core`.
- **Theme and motion-style settings** – persisted in the model and applied to the UI palette/labels, but
  not written to disk automatically; projects are saved/loaded only via the explicit buttons.

### Intentionally omitted

- **Luminar frame interpolation** – removed from the project model, JSON, effects, tests and UI.
- **Tools category** – removed entirely.

## Performance notes

- Domain logic is a dependency-free `core` package; the UI shell (`app.blood`) only holds state and draws.
- Pure value structs (`Look`, `Transport`, `RunBudget`, `AbortKind`, `Sound`) are `@derive(Copy)`.
- Playback and export timers only exist while playing / rendering (`v.every`), so an idle screen schedules
  no wake-ups.
- The cache never exceeds 512 MB and evicts the oldest entries first (`try_remove` instead of panicking paths).
- Undo trimming copies the kept tail once instead of shifting in a loop.
- No `catch-all` handlers drop failures in `core`; failures are matched by name or avoided with checked APIs.

## Known limitations

- The APK is arm64-v8a only and signed with a debug key; it is not a Play Store release build.
- Export is simulated (see above); no media files are read, decoded or encoded.
- The UI is functional and tested at the Bone tree level, but has not been visually inspected on a device.
