# Pagewing

A read-aloud rewards app for iPhone and iPad, for kids aged 4 to 16. Children read
illustrated stories out loud while each word lights up as they say it, answer a few
questions, and earn screen time, pocket money, stars, trophies and avatars that a
parent sets up.

Private family project by Innovative Holdings Co. Bundle ID `com.innovativeholdings.pagewing`.

## What it does (v1)

**Reading**
- Word-by-word highlighting with Apple's speech recognition, forced **on-device**
  (`requiresOnDeviceRecognition = true`). The child's voice is never recorded, saved or sent anywhere.
- No skipping: a word only counts once the word before it has been read. The matcher
  forgives what recognisers get wrong with kids (small mispronunciations, homophones like
  to/two/too, numbers, dropped "a"/"the", split compound words, unfamiliar names).
- **Hear word**: says the current word slowly (AVSpeechSynthesizer). Listening pauses while
  it speaks so the app can't hear itself, and the child still has to say the word.
- Tap-to-advance fallback (parent setting) for devices without offline speech or with the mic off.
- Fonts: rounded system font, **Lexend** and **OpenDyslexic** (both SIL OFL 1.1), adjustable size
  per child, extra line spacing for dyslexic readers. Bigger print for younger levels and on iPad.
- Comprehension questions after every story. Wrong answers can be retried; first tries earn the bonus.

**Levels and library**
- 12 levels named after birds (Hatchling, age 4, up to Eagle, age 15–16). Teen levels are
  longer chapters and nonfiction (physics, AI, black holes, rhetoric, immunology, glaciers…).
- 63 original bundled stories with questions, all kid-safe and pork-free (checked by tests):

  | Level | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 |
  |---|---|---|---|---|---|---|---|---|---|---|---|---|
  | Stories | 6 | 6 | 6 | 5 | 5 | 5 | 5 | 5 | 5 | 5 | 5 | 5 |

- Automatic level-up after N different stories at the current level with 2+ stars
  (N is a parent setting, default 4). Parents can set or lock a level.

**Rewards (all per child, in the PIN-protected parent area)**
- Screen-time minutes and/or pocket money per finished story, set **per level**.
- First-try bonus (default +50%), daily maximums, optional rewards for rereads.
- Pagewing keeps the tally; parents tap **Grant** (screen time) or **Mark paid** (money).
  Full reward history and reading history per child.
- Stars (1–3 per story from first-try answers), XP, 17 trophies, 14 avatars unlocked by XP.

**Personalised stories (Story Studio)**
- Optional. A parent enters an OpenAI-compatible endpoint, model and API key (kept in the
  Keychain). Stories are written for a child's first name (optional), age, level, interests and
  an idea, with level-appropriate vocabulary and generated questions.
- A safety prompt plus Pagewing's own content filter (kid-safe, no pork or pig-derived food)
  check every story; it then waits for parent approval before it reaches the child's shelf.
- The app works fully without it.

**Privacy**
- First names only, no accounts, no ads, no analytics, no third-party SDKs.
- Everything is stored in one file on the device (`Application Support/Pagewing/family.json`).
- The parent PIN is a salted SHA-256 hash in the Keychain; Face ID / device passcode can
  open the parent area if the PIN is forgotten.

## Project layout

```
project.yml              XcodeGen spec (the .xcodeproj is generated, not committed)
Pagewing/                SwiftUI app: views, speech, Keychain, theme, fonts, icon
PagewingCore/            Swift package with all logic and the story library
  Sources/PagewingCore/  models, levels, word tracker, rewards, progression,
                         content filter, story generator, Stories/level01-12.json
  Tests/                 44 tests, run on Linux and macOS
PagewingTests/           app unit tests (simulator)
.github/workflows/       ci.yml (build + tests, unsigned), testflight.yml (upload)
docs/                    testflight.md, content.md, illustrations.md
```

## Build

```sh
brew install xcodegen
xcodegen generate
open Pagewing.xcodeproj          # Xcode 26, iOS 26 SDK
cd PagewingCore && swift test    # core tests, also run on Linux
```

## Future options

- **Apple Screen Time integration** (FamilyControls / ManagedSettings / DeviceActivity) to unlock
  apps automatically. It needs Apple's Family Controls entitlement, which must be requested from
  Apple, so v1 keeps a tally instead.
- Real illustrations (see `docs/illustrations.md`).
- iCloud sync between a parent's phone and the kids' iPad (CloudKit private database).
- Read-to-me mode, per-word difficulty stats for parents, more stories per level.
