# Illustrations plan

v1 uses placeholder covers: each story's `color` as a gradient with its `emoji`
(`CoverArt` in `Pagewing/Theme/Theme.swift`).

Plan for real art:

1. One consistent style for the whole library (soft, flat, warm palette, diverse characters),
   one cover plus one image per page for levels 1–6 and a cover only for levels 7–12.
2. Add an optional `images` array (per page) and `cover` field to the story JSON, pointing at
   assets in `Pagewing/Assets.xcassets/Stories/<story-id>/`. `CoverArt` falls back to the
   emoji when there is no image, so stories can be illustrated a few at a time.
3. Every image is reviewed by a parent before it ships, with the same content rules as the text
   (no pork or pigs, kid-safe).
4. Personalised stories keep the emoji cover; an on-device Image Playground cover (iOS 18.1+ with
   Apple Intelligence) is a possible later addition that keeps everything on the device.
