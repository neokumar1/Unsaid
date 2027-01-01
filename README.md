# Unsaid

Unsaid takes private details out of screenshots, photos and PDFs before you share them. It finds names, addresses, phone and card numbers and marks them in yellow. You decide what goes, and it turns to ink. Then it opens the finished copy and tries to read what you hid.

Unsaid is for Macs with Apple silicon and macOS 26 or later. It's free and open source. **There's no download yet.** Until the first release you can [build it yourself](#install) with one command.

<img src="docs/pictures/letter.png" width="900" alt="A letter in Unsaid. Names are covered in black ink. An address, phone numbers and emails are still marked in yellow. The side panel counts 10 of 21 hidden.">

The letter and everyone in it are made up.

## What it does

- **Finds** names, addresses, emails, phone numbers, card numbers, Social Security and tax numbers, IP addresses and faces. Scanned pages are read too.
- **Hides what you choose:** one mark, a whole kind, or everything. Draw a bar over anything it missed, or type a word to hide it on every page.
- **Keeps PDFs searchable.** The words you didn't hide can still be found and copied.
- **Copies a page straight to the clipboard**, for a quick screenshot in a chat.
- **Fits in with your Mac.** The window and the icon follow its look. Under Settings you can keep them light or dark, and choose between three icons.
- **Leaves out what you can't see:** the place a photo was taken, camera details, comments, links, attachments, and text hidden in a PDF. The original is never changed.

There are five ways to hide something, for everything or for one mark at a time.

<img src="docs/pictures/styles.png" width="900" alt="The same line in five styles: a black bar, a bar that says Person 1, pixels, dots and a blur.">

**Label** gives everyone a number, and the same person keeps it on every page. That way a letter still makes sense after the names are gone. Pixels, Dots and Blur can be finer or coarser.

## Why not just blur it in another app?

- **Blurred or pixelated text can often be worked out again**, because each block still depends on the letters below it. In Unsaid, the blocks over words are random. A test covers different words and expects exactly the same pixels.
- **A black box in a PDF often lies on top of the text**, and copying the line brings it back. Unsaid makes every page again from the picture you see, so there's nothing below the ink.
- **You'd have to notice a mistake yourself.** Unsaid reads every copy again before it saves it. If it can still read something you hid, it doesn't save the file. If the same name is on another page, it tells you which one.

## What it can't promise

- **It won't find everything**, above all unusual names and handwriting. That's why nothing is hidden until you say so, and why you should look through the copy once before you send it.
- **A bar shows roughly how long a word was.** If that matters, make the bar longer.
- **The rest of the text can give someone away.** "The mayor's sister" needs no name.
- Faces become very coarse blocks. If nobody must recognise the person, use Ink.
- Finding details works best in English and with US addresses and numbers. API keys, QR codes and Word files aren't covered yet.

## Install

The first release isn't out yet, so for now build it yourself, as shown below. Once it's out:

1. **Download** [Unsaid.dmg](https://github.com/neokumar1/Unsaid/releases/latest) and open it.
2. **Drag Unsaid onto the Applications folder.**
3. **Open Unsaid from your Applications folder.** macOS says it can't check it. Click **Done**.
4. **Tell macOS it's fine.** Open **System Settings > Privacy & Security**, scroll down to Security, click **Open Anyway** next to Unsaid, and enter your password. You do this once for each version.

macOS warns you because Unsaid isn't signed with a paid Apple developer account, so Apple can't say who made it or whether it's safe. Only continue if you trust this page. You can also build it yourself, which avoids the warning.

The first file takes a minute or two, while macOS prepares its text reader for a new app. After that, a page takes about a second.

<details open>
<summary>Build it yourself</summary>

You don't need Xcode, only Apple's free command line tools. If you don't have them, run `xcode-select --install` first.

```
git clone https://github.com/neokumar1/Unsaid
cd Unsaid
make install
```
</details>

<details>
<summary>Check your download</summary>

GitHub builds every release from the source here and signs a statement about it. With [GitHub's command line tool](https://cli.github.com), this checks yours:

```
gh attestation verify Unsaid.dmg --repo neokumar1/Unsaid
```
</details>

## Privacy

Everything happens on your Mac, with the text reader that's part of macOS. Unsaid runs in Apple's sandbox and hasn't asked for internet access, so macOS doesn't let it go online. It can open only the files you give it. There's no account and no tracking, and it can't look for updates either: new versions are [here](https://github.com/neokumar1/Unsaid/releases).

You can check that yourself. This shows what the app may do, and there's no network in the list:

```
codesign -d --entitlements - /Applications/Unsaid.app
```

## Others who do this

[TopSecret](https://setapp.com/apps/topsecret) on Setapp gave me the idea. [RedactDesk](https://github.com/RedactDesk/redactdesk-mac) is free and open source too, and finds details in PDFs with a language model.

## Contributing

Unsaid is written in Swift and has no dependencies. [CONTRIBUTING.md](CONTRIBUTING.md) shows how to try it with made-up documents and which rules keep it safe. Something wrong, or an idea? [Open an issue](https://github.com/neokumar1/Unsaid/issues), but never attach a real document.

It's available under the [MIT licence](LICENSE). The letters of the name are [Archivo](https://github.com/Omnibus-Type/Archivo) by Omnibus-Type, under the [Open Font License](Sources/Unsaid/Resources/Archivo%20OFL.txt).
