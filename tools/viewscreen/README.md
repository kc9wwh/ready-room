# VIEWSCREEN spike

A throwaway test: does Plex Web play well enough in a `WKWebView`, at the sizes the MEDIA section's VIDEO mode would use? It doesn't touch the app.

```bash
bash tools/viewscreen/build.sh && open build/Viewscreen.app
```

- The orange bar drags the window. **2X / 3X / WIDE** set the size, and the readout shows the web view's size.
- **PROBE** lists what WebKit says it can play (HEVC, AC-3/E-AC-3, MSE, Media Session) and the user agent.
- `VIEWSCREEN_URL=http://<server>:32400/web build/Viewscreen.app/Contents/MacOS/Viewscreen` tries your server's own Plex Web.
- `VIEWSCREEN_PLAIN_UA=1` drops the Safari token from the user agent, to see whether Plex treats WebKit differently without it.
- Right-click › Inspect Element opens Web Inspector (`isInspectable`).

## Checklist

| Test | Result |
|---|---|
| Sign in at app.plex.tv | |
| Still signed in after quit and relaunch | |
| H.264/AAC MP4 plays | |
| HEVC MKV plays (direct stream or transcode? check the dashboard) | |
| Text subtitles (SRT) | |
| Image subtitles (PGS) | |
| Switching audio tracks | |
| Plays through the server's `/web` too | |
| Fullscreen and back | |
| Media keys (play/pause), with Spotify open and closed | |
| Space / arrow keys | |
| Usable at 2X and 3X: player controls, browsing | |
| `video.volume` changes from the console (for ducking under COMMS) | |
