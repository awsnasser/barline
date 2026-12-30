# Barline 0.3.0 · preview

This is a preview. The Mac build has a local signature and the Windows build is unsigned. See the [build instructions](GUIDE.md#source-builds) to compile it yourself.

## Checks completed

| Scope | Evidence |
| --- | --- |
| Automated checks | 66 passing groups on the Mac with a local FL Studio 2026 template. Includes controller messages, audio alignment, A/B mapping, temporary folder imports, sign-out and credit confirmation. |
| Toolbar | 17 offscreen SwiftUI states tested with synthetic inputs, including Arabic text, compact prompting, large and minimum window sizes, manual timing, routing, library and request review. |
| Privacy | The Mac identifier is app.barline.desktop. A fixture with injected project metadata checks the FL writer. Review requests use synthetic IDs. A distribution scan checks source, binaries, notices, archives and paths. |
| FL project structure | 1, 4, 17 and 48 stems checked for lane placement, durations, names and insert routing. This revision has not had a live FL playback test. |
| Windows | .NET 8 desktop build compiled on macOS. The audio engine and reference waveform ran on Node. The Windows UI, devices, playback, dragging and launch still need a Windows host. |
| Suno | Simulated responses cover login, balance, search, all three prompt types, single-use approvals, cancellation, status lookups and credit confirmation. These checks do not spend credits. |

## Remaining checks for a stable release

- [ ] Run the extracted ZIPs on clean systems. Verify the Mac without Node and with Node. Verify Windows with Desktop Runtime 8, Node 22 and optional FFmpeg. Test non-English names, spaces, a different FL user directory and an older blank template.
- [ ] On both operating systems, use the live MIDI controller and select bars 17 to 25 at 128 BPM in 4/4. Expect start bar 17, eight bars and 15 seconds. Check the placement of an unpadded clip at 17 and a padded clip at 1. Test dragging into an existing Playlist separately from opening a new project.
- [ ] Compare A/B through drift markers on hardware. Check manual fixes, silence, pickups and partial-bar endings. Check master headroom after routing. No limiter is added to the project.
- [ ] Test a real authorised Suno account. Confirm the visible tool list, costs, search, previews, an already-unlocked download, a cancelled request and an expired link. Test the generated draft before an explicitly approved paid action. Keep signed links, account data and original music private.
- [ ] Sign the distribution builds and complete Apple notarisation before the stable release. Test the actual downloaded artefacts with platform protections enabled.
