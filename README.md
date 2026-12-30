# Barline

**A floating toolbar for FL Studio on macOS and Windows.** Align loops and stems to your project, compare the original and corrected audio, then drag the result into the Playlist or open a new project with labelled mixer inserts.

[العربية](Start-AR.md) · [User guide](GUIDE.md) · [Test coverage](RELEASE-CHECKS.md) · [MIT licence](LICENSE)

![Barline on macOS showing the prompt editor, generation review and compact toolbar](docs/Barline.png)

*Interface preview with sample text and simulated account balances.*

## Download the 0.3.0 preview

The Apple Silicon build is signed locally and has no Apple notarisation. The Windows package is unsigned and has been cross-compiled. The Windows interface still needs on-device testing. Tests of Suno generation used simulated responses.

| Platform | Download | Requirements |
| --- | --- | --- |
| macOS | [Apple Silicon ZIP](../../releases/download/v0.3.0/Barline-0.3.0-macOS-arm64.zip) | macOS 14+. Install Node.js 22+ for the optional Suno connector. |
| Windows | [Windows ZIP](../../releases/download/v0.3.0/Barline-0.3.0-Windows.zip) | [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) and [Node.js 22+](https://nodejs.org/). MP3 and M4A need [FFmpeg](https://ffmpeg.org/download.html) on PATH. |

[SHA-256 checksums](../../releases/download/v0.3.0/SHA256SUMS.txt) · [Build from source](GUIDE.md#source-builds)

Extract the whole archive. On Mac open **Barline.app**. On Windows run **Start-Barline.cmd**. Keep the supporting files together. Barline runs alongside FL Studio as a separate desktop app.

## Align a loop

1. In **Sync**, set BPM, start bar and length, or [read the current FL selection](GUIDE.md#optional-timing-link).
2. Drop a loop or up to 48 stems exported over the same range. Use a drum stem as your reference.
3. Choose **Sync & render**. Check the first and last bars with **A Original** and **B Aligned**. If detection is uncertain, adjust the timing manually.
4. Use **Drag stems** in the current Playlist or **Send to FL** to create a separate ZIP with audio and mixer routes. Save your current work in FL before switching projects.

Start with a constant tempo. For example, 8 bars in 4/4 at 128 BPM should last 15 seconds. For tempo changes, split the arrangement into sections. The experimental project writer requires a compatible stock Empty.flp from your own FL installation.

## Create with Suno

Local sync is free and works offline. The optional [Suno MCP](https://help.suno.com/en/articles/14486145) connection uses your own account and credits.

Write a prompt in **Suno**, choose **Loop**, **One-shot** or **Song**, and decide whether to include FL timing. Sign in through your browser. Review the request in Barline before choosing **Generate**. Use **Check status** when available or refresh **Library**. Download credits require separate approval.

The FL link captures timing when requested. Live transport and Suno Studio arrangement edits do not sync between applications.

## Window controls

The pin keeps Barline on top. Drag an edge to resize, use the large-window control to expand, or collapse to the compact strip. In the strip, click the waveform logo to switch between Sync and the prompt.

## Privacy and licence

Your local stems stay on the device during prompting. Suno receives the fields you approve. Connector tokens last for the session. [Storage and privacy](GUIDE.md#privacy) · [Contributing](CONTRIBUTING.md)

Barline is an independent project licensed under [MIT](LICENSE). The bundled connector includes [third-party notices](Dist/Notices.txt). FL Studio, Suno, their services and generated content have separate terms.
