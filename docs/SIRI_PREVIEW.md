# Siri developer preview

Auto Subtitle reports working, ready to save, saved or idle from its existing model. It never selects files, saves output or speaks paths, errors or subtitle text.

Each action lives in the app target. It requires an Apple silicon Mac,
the preview compilation flag and the 27.3 App Intents SDK. The whole
declaration is available from macOS 27.3. The app still targets macOS 15.0.
Normal builds omit these actions. This change leaves release assembly, updater,
permissions and the pinned Platform revision alone.

## Development check

Set `PLATFORM` to a local Platform checkout containing the Siri test tools.
Run from the repository root on macOS 27.3 with Xcode 27.3 or later.

```sh
swift test --package-path macos --scratch-path "$(mktemp -d)" --disable-automatic-resolution -Xswiftc -DSIRI_PREVIEW --filter SiriPreviewTests
node "$PLATFORM/scripts/check-swiftpm-siri.mjs" macos AutoSubtitle AutoSubtitleApp 15.0 SubtitleStatusIntent ExplainSubtitleTimingIntent ShowFastSubtitlesIntent
```

The probe builds the Swift executable and extracts the metadata in a fresh
temporary directory. It checks the tool identifiers, macOS 27.3 availability
and the binary minimum. This does not assemble or install a complete app.
For a live test, include the source in the development app target using
Platform's `SiriPreview.xcconfig`. Use the app's own resources and entitlements,
check the embedded profile, and test on a dedicated Mac with fictional data.
Keep the flag off for ordinary builds and to roll back.

## Review the latest completed job

Ask “Is this a constant offset or drift in Auto Subtitle?” The answer reports
the accepted correction for existing subtitles. Inconclusive evidence calls
for playback review. Generated subtitles have no alignment to compare.
“Show fast subtitles in Auto Subtitle” lists timestamps and visible character
rates from the local report in descending order. Only the timing summary
returns to Siri. Neither action writes a file or starts processing.
