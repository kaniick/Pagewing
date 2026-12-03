# Illustrations

Every bundled story has one AI-generated picture per page (63 stories × 5 pages = 315), gently
animated on the device. Personalised stories keep the emoji cover.

## Style guide

- **Look:** warm picture-book illustration in soft gouache with gentle coloured-pencil texture,
  rounded friendly shapes, soft warm light.
- **Palette:** teal, amber, coral, sage green and cream; one clear focal subject, uncluttered,
  landscape framing (4:3) with breathing room at the edges so the slow zoom never crops anything important.
- **Characters:** original, diverse, friendly. Each story's page 1 is the character sheet: pages 2–5 are
  generated with page 1 as the reference so faces, hair, clothes and colours stay the same.
  (Nonfiction stories without a recurring cast may skip the reference so page-1 motifs don't leak.)
- **Rules (same as the text):** kid-safe and calm; **no pork, ham, bacon or pigs as food**
  (sandwiches are cheese, dumplings chicken and vegetable); no text, letters, numbers or signage
  in the picture; no copyrighted or recognisable characters; nothing scary (soft shadows, friendly machines).
- **Review:** every image is looked at before it ships; images with stray text, off-model
  characters, food that reads as meat, or scary details are regenerated.

## Files

- Pictures: `PagewingCore/Sources/PagewingCore/StoryArt/<story-id>/<page>.webp`
  (1024×768 WebP, quality 78; about 100 KB each), bundled as a package resource.
- Metadata: an `art` array beside `pages` in `Stories/levelNN.json`, one entry per page:

  ```json
  "art": [ { "focus": [0.5, 0.45], "pan": "in", "effect": "clouds" } ]
  ```

  - `focus` — the focal point as fractions of the picture (x, y from the top-left).
  - `pan` — `in`, `out`, `left`, `right`, `up` or `down`.
  - `effect` — `sparkle`, `clouds`, `water`, `leaves`, `stars`, `bubbles`, `snow`, `steam`, `rain`,
    `fireflies`, `fog` or `none`.
- Code: `StoryArt` / `KenBurns` in `PagewingCore/StoryArt.swift` (lookup and camera maths, tested on
  Linux), `Pagewing/Story/StoryArtView.swift` (SwiftUI view and effects), `CoverArt` uses page 1
  as the library cover and falls back to the emoji when a story has no art.
- Source prompts, raw images and the export script live outside the repo in `/workspace/pagewing-art`
  (`spec_*.py`, `build_prompts.py`, `export.py`).

## Animation

- **Ken Burns:** an 18-second eased drift (zoom 1.02–1.12 or a slow pan) toward the page's focal point,
  then it eases back, so there are no jumps; offsets are clamped so an edge never shows.
- **Effects:** a light Canvas overlay of slow particles (water shimmer, drifting clouds, falling leaves,
  snow, rain, bubbles, steam, twinkling stars, fireflies, fog). Low opacity, 30 fps.
- **Parallax:** the effect layer drifts 1.5× as far as the picture, which gives a soft depth feel without
  a separate cut-out foreground (a true foreground layer is a possible later addition).
- **Page turns:** the picture crossfades (0.6 s).
- **Reduce Motion:** a still picture, no overlay, and a quicker fade.
