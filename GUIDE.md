# Barline guide

[Overview](README.md) · [العربية](Start-AR.md) · [Test coverage](RELEASE-CHECKS.md)

## Using the toolbar

- Use **Sync** for local files. Choose **Suno** to write a prompt, generate audio and browse results. The gear opens MIDI and file settings.
- Click the pin to keep Barline above FL Studio or let other windows cover it. An orange pin means on top. Barline retains this preference on the device.
- Drag an edge for a custom window. Use the large-window button to enlarge the workspace and click it again to restore your previous size.
- The inward arrows collapse the window to a strip. Click the waveform logo to alternate between Sync and the prompt field. **Review** expands your draft. After rendering, the Sync strip provides a drag handle. The outward arrows restore your previous workspace.

## Start here

| Platform | Opening Barline | What you need |
| --- | --- | --- |
| Mac | Extract the ZIP and open Barline.app. Control + Option + B toggles the toolbar. | Apple Silicon, macOS 14 or newer. Node.js 22+ for Suno. The native decoder handles supported compressed files. Install FFmpeg for the fallback decoder. |
| Windows preview | Extract the whole ZIP into a new folder. Run Start-Barline.cmd. Keep the companion files together. | [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) and [Node.js 22+](https://nodejs.org/). MP3 and M4A require [FFmpeg](https://ffmpeg.org/download.html) on PATH. |

The Mac build is signed locally and has no Apple notarisation. The Windows package is a framework-dependent build without an installer or a publisher signature. Systems may block these development builds. The source package provides a local build route.

## From audio to the Playlist

1. Enter a constant **BPM**, a one-based **Start bar**, the number of **Bars**, and the number of quarter notes per bar. At 128 BPM in 4/4, eight bars take 15 seconds.
2. Import a loop or 1 to 48 stems. Choose the same start, end and sample rate when exporting the stems. Unzip a multitrack archive first. Use WAV where available. Lossy formats can have decoder delay or end padding. Barline checks decoded frame counts and sample rates before returning the batch.
3. Use a drum stem as the reference. Click the filename above the waveform on Mac. On Windows, open **Mixer inserts** and choose **Use first**. The Windows reference moves to the first lane.
4. Press **Sync & render**. For a timing check first, choose **Analyse**. On Mac, **Use** adopts the detected BPM and bar count. If the pulse is ambiguous, automatic rendering stops. Use **Manual** on Mac or **Manual timing** on Windows to set boundaries and select a mode. Check any intentional pickups or silence.
5. Compare **A Original** with **B Aligned** at the first, middle and final bars. The timing button shows the adjustments. Changing a setting requires a new render. Expand **Mixer inserts** to edit the labels. Clearing the current set leaves files on disk.
6. Choose your destination.

| Destination | How to send | Result |
| --- | --- | --- |
| Current project | Drag the **Drag stems** handle to an FL Playlist track header. Choose **As audio tracks** if offered. | FL controls placement and track creation. Drop on the requested starting bar. For **Pad from bar 1**, drop at bar 1. |
| New project | **Send to FL** creates a ZIP. Save any work in FL before choosing to open it. | One clip per lane with matching labelled mixer inserts, starting at insert 1. The project positions the clips at the selected range, accounting for padding. |

Keep the original returns with your project when dragging. The ZIP is self-contained. The experimental FLP writer reads the stock Empty.flp from your FL installation. Only compatible blank templates are accepted. If needed select the file under Data/Templates/Empty. Use the drag workflow if your template differs. No FL templates ship with Barline.

## Timing modes

| Mode | Action | Best for |
| --- | --- | --- |
| Trim / pad | Keep playback speed, cut excess or add silence | Correct tempo, extra tail or leading silence |
| Fit length | Fit the chosen interval using overlapping slices | Steady tempo difference |
| Fix drift | Map bar positions using the reference stem and a shared stretch plan | Small tempo changes within the source |

All stems use the same timing plan. The stretch ratio is limited to 0.74–1.34 per segment. Pitch preservation is approximate. Sustained sounds can reveal edits. The Mac waveform supports correcting a marker manually by entering a relative bar and clicking its attack. Windows currently uses detected drift markers. For exact loop exports from FL, select the intended range and use WAV with **Tail → Cut remainder**. **Leave remainder** may add audio after the boundary. Avoid stretching an aligned file twice. [FL export options](https://www.image-line.com/fl-studio-learning/fl-studio-online-manual/html/fformats_save_export.htm)

The target duration is limited to 15 minutes. The per-file limit, including rendered padding, is 44 million frames on Mac and 43.2 million on Windows. Higher sample rates reduce the available duration. Split longer or tempo-automated projects into constant-tempo sections.

## Optional timing link

- On Mac, choose **Settings → Add controller script** or copy device_Barline.py to Settings/Hardware/Barline under the FL Studio user data folder. Start Barline before refreshing devices. Use the two CoreMIDI endpoints named Barline.
- On Windows copy device_Barline.py from the extracted folder to Settings/Hardware/Barline under the FL Studio user data folder. Provide two virtual MIDI ports called Barline and Barline Return. Assign the first as the FL input and the second as its output. In Barline choose **Settings → Connect MIDI return**.
- In FL MIDI settings, refresh devices. Enable the controller input, choose the Barline controller type and assign the input and output the same unused FL port number. Leave master sync off. Use Song mode and a /4 meter. Select the range on the Playlist ruler and choose **Use FL range** in Barline. Check the numbers before rendering.

This captures a timing snapshot. Suno Studio arrangement edits, transport, effects and individual synth parameters do not transfer live. You can use manual timing with no controller. For Suno Studio arrangements, export all parts over one shared range. On Mac **Watch folder** queues newly completed audio files from a folder you choose.

## Prompting in Barline

1. Open **Suno**. You can type before signing in. Choose **Loop**, **One-shot** or **Song**. Select **Instrumental** for a song without vocals. The choices available for generation depend on the actions that Suno exposes to the session.
2. **Use FL timing** starts on for loops. It uses the current Barline grid, entered manually or captured with **Use FL range**. A one-shot can use the tempo without taking the whole selection length. Songs start free of timing constraints. Suno can return a different length. Align the result in **Sync**.
3. Choose **Sign in with Suno**. Authorisation opens the system browser. Return to Barline, check the credits and use **Review & generate**. From the main prompt field you can also use Command + Return on Mac or Control + Enter on Windows. Your local audio stays on the device. **Back to edit** retains your text. **Generate** submits the reviewed request once. The review expires after five minutes.
4. For background jobs press **Check status** if available. It retrieves results without resubmitting the prompt. If Suno returns no compatible status action, open **Library** in Barline and choose **Load**. Play the available previews, select **Get audio**, review the download format and approve any separate credit charge. Import an authorised file into **Sync**. **Open Studio** and song links are optional external shortcuts.
5. The refresh button by the balance retrieves credits and rates. A dash means the value is unknown. Multiple results may cost more than one sound. The sliders icon opens the advanced actions and JSON editor if your account requires additional fields.

The Mac connector looks for Node 22+ in /usr/local/bin, /opt/homebrew/bin and /opt/local/bin. FFmpeg fallback uses the same locations. Windows uses PATH. See [Suno MCP features](https://help.suno.com/en/articles/14551361), [sign-in and credits](https://help.suno.com/en/articles/14486145) and [download limits](https://help.suno.com/en/articles/13876865).

## Privacy

The distribution includes no user account, sample library or FL template. Audio alignment is local. Barline sends the requested fields to Suno when you use its connector. It never attaches your local stems to the loop draft. The OAuth callback listens on loopback temporarily. Tokens are kept in memory for this session. The power button disconnects, clears the account panel, draft and search text, and closes the connector. Normal browser sign-in state is managed by your browser. Preview playback may cache audio temporarily.

New FL projects use a neutral project title and clear identity fields inherited from the stock template. Your audio, its filenames and the mixer labels you choose can still identify a project. Review them before sharing. Outputs are in Music/Barline/Returns. Mac downloads and decoded inputs use Music/Barline/Suno and Music/Barline/Decoded. Windows keeps imported audio and compressed reference copies under Returns. Remove unneeded files only after checking your FL projects. Keep login links, signed URLs, private tracks and account data out of public issues.

## Source builds

The source archive includes the generated bridge and third-party notices under Dist. No package installation is required for the native Mac build.

- Mac with the Swift compiler and macOS SDK installed, run `bash Build.command`. The output is Build/Barline.app.
- Windows with the .NET 8 SDK, run `./Windows/build.ps1` from PowerShell. The output is Build/Windows.
- Run `bash Tests/run.sh` on Apple Silicon with Swift, Python 3 and Node 22+. Set the FLTEM environment variable to the full path of a local stock Empty.flp for the optional FL project structure checks. Tests use simulated service responses and generated audio test signals.
- To rebuild the connector, install esbuild 0.27.3 on PATH. Run npm ci --ignore-scripts followed by `bash Bridge/build.sh`. The lockfile covers the runtime dependency graph. The bridge build also regenerates Dist/Notices.txt.
