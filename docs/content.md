# Story content rules

Every bundled and AI-written story must follow these rules. `LibraryTests` and
`ContentFilter` enforce them.

- **No pork in any form.** No pork, ham, bacon, sausage, pepperoni, salami, hot dogs, lard,
  gelatin, marshmallows or gummy sweets, and no pigs as characters. Foods that appear are
  fruit, vegetables, bread, rice, pasta, eggs, cheese, chicken, fish, beef or lamb.
- **Kid-safe.** No violence, weapons, injury, death, horror, romance, alcohol, drugs, insults or
  gambling. Problems are small and solved with curiosity, kindness or teamwork.
- **Readable aloud.** Numbers as words, plain punctuation, names listed in `names` so the
  speech matcher accepts them.
- **Fits the level.** Page count, words per page and question count follow `Level.swift`.

## File format

`PagewingCore/Sources/PagewingCore/Stories/levelNN.json` is an array of stories:

```json
{
  "id": "l03-snail-race", "title": "The Snail Race", "level": 3, "genre": "fiction",
  "emoji": "🐌", "color": "#7BC47F", "summary": "One sentence.",
  "pages": ["Page one text.", "Page two.\n\nA blank line starts a new paragraph."],
  "questions": [{ "prompt": "Why did Sid win?", "choices": ["…", "…", "…"], "answer": 0 }],
  "tags": ["animals"], "names": ["Sid"]
}
```

`genre` is `fiction`, `nonfiction` or `poem`. Run `cd PagewingCore && swift test` after editing.
