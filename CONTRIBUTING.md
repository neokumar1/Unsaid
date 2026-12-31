# Contributing

You need a Mac with Apple silicon, macOS 26 or later and Apple's command line tools (`xcode-select --install`). Xcode isn't necessary.

```
make try      # opens a separate copy with a made-up letter
make test     # builds and runs every test
make recall   # counts the words the text reader misses on made-up pages
```

After every build, macOS prepares its text reader again for the new program. That can take a minute, and the tests wait for it.

Never add a real document to the project, a test or an issue. `make samples` writes made-up ones to `build/samples`.

## Where things are

| Folder | What it does |
|---|---|
| `Sources/UnsaidCore` | Reads pages, finds details and keeps the list of marks |
| `Sources/UnsaidPress` | Draws the styles, writes the clean copy and checks it |
| `Sources/Unsaid` | The app: page, side panel, menus, settings |
| `Sources/UnsaidRender` | Made-up documents, the icon and measurements, for developers |

## The icon

`Support/AppIcon.icon` is the drawing with its colours for light, dark, clear and tinted. macOS needs it as `Support/Assets.car`, and only Xcode can make that. With Xcode, run `make icon`. Without it, run **Icon** under Actions on GitHub, look at the pictures it makes, and copy its `Assets.car` to `Support`. The looks somebody can pick in Settings are drawn by `AppIcon.swift`.

## Rules that keep it safe

- **Blocks over words are random.** `PressTests` covers four different texts and expects exactly the same pixels. A new style has to pass it.
- **A copy is made of new pixels only.** Nothing from the original file is passed on. The words that keep a PDF searchable are read from the page after it's been covered.
- **Nothing is saved before it's been checked.** `Check` opens the copy like any other file and tries to read what was hidden.
- **No internet.** `Support/Unsaid.entitlements` doesn't ask for it, so macOS blocks it. Please keep it that way.

Apple's text reader leaves out lines without saying so. `Eyes.swift` paints over what it has read and reads the rest again, strip by strip. If you change it, compare `make recall` before and after.

## Releasing

Change the version in `Support/Info.plist` and describe it in `CHANGELOG.md`. Pushing a tag such as `v1.0.1` makes a draft release on GitHub.
