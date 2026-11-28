# OpenWall community catalog

`catalog.json` is the list of video wallpapers that OpenWall shows in its **Explore** tab. Anyone can add a wallpaper with a pull request.

## Rules

- Only add videos you made yourself, or videos under **CC0 / public domain** or a license that explicitly allows redistribution (for example CC BY, with the author credited).
- Do not add videos taken from other wallpaper apps, films, games or stock sites whose license forbids redistribution.
- Use H.264 or HEVC in `.mp4` or `.mov`, ideally 4K or 1440p, 10–60 seconds, looping cleanly, no audio.
- Host the file somewhere permanent with a direct download link (for example a GitHub Release asset of your own repo).

## Entry format

```json
{
  "id": "your-name-mountain-fog",
  "title": "Mountain Fog",
  "author": "Your Name",
  "license": "CC0-1.0",
  "video": "https://example.com/mountain-fog.mp4",
  "preview": "https://example.com/mountain-fog.jpg",
  "source": "https://example.com/where-it-comes-from",
  "tags": ["nature", "calm"]
}
```

`id` must be unique. `preview` (a 16:9 image around 640×360), `source` and `tags` are optional.
