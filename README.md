# Murmur

Hold **Fn**, speak, and release to paste into the app you're using. Murmur transcribes English on your Mac with [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR). Connect your ChatGPT plan to clean up punctuation, filler words and self-corrections.

<p align="center">
  <img src="Design/Murmur.jpg" alt="Murmur — Hold fn to talk. Release to paste." width="640">
</p>

## Build and run

You'll need an Apple Silicon Mac running macOS 14 or later and the Xcode Command Line Tools. If needed, run `xcode-select --install` first.

From the repository folder, run

```sh
./Build.command
```

The first build downloads the native library, TinyASR model and voice detector from GitHub and verifies them against [SHA256SUMS](SHA256SUMS). It builds and opens `Murmur.app` in this folder. After that, dictation works offline without an API key or account.

1. Grant **Microphone** and **Accessibility** access. If the app is missing in Accessibility, add the copy you just built.
2. In **System Settings → Keyboard**, set the Globe key action to **Do Nothing**. Disable any other double-Fn shortcut.
3. Click a text field and hold **Fn** to speak. Open Murmur from the menu bar to search, copy or delete previous dictations.

## Shortcuts

| Action | Shortcut |
| --- | --- |
| Proofread selected text with ChatGPT | Hold Control and tap Fn |
| Copy the completed edit | Tap Fn or click Copy |
| Cancel or dismiss the preview | Esc |
| Push to talk | Hold Fn, release to finish |
| Hands-free | Tap Fn twice to start, once to finish |
| Cancel recording without saving | Esc |
| Skip proofreading and use the original | Tap Fn during cleanup |
| Paste last transcript in another app | ⌃⌥⌘V |
| Search history | ⌘F |
| Settings | ⌘, |

The **Dictate** button records to History. For dictation in other apps, Murmur checks focus and tries direct insertion. When using ⌘V as a fallback, it tries to restore the clipboard after one second. If the target changes or paste fails, copy the transcript from History. Clipboard managers can retain temporary text. Avoid dictating secrets.

## Edit selected text

Enable **Settings → ChatGPT cleanup → Proofread selected text with Control + Fn** after connecting ChatGPT. This is off by default and independent of dictation cleanup.

1. Select text in another app, including a read-only page. Hold **Control**, tap **Fn**, then release Control.
2. Once Murmur has read the selection you can switch apps. Watch the edit appear in the preview. Scroll to review long results.
3. When the edit is ready, tap **Fn** or click **Copy** for the full plain text. Paste anywhere with **⌘V**. **Esc** cancels or dismisses the preview. Murmur leaves the original in place.

Murmur sends the selection and vocabulary even for short phrases. Select smaller sections for inputs over 12,000 UTF-8 bytes. Only completed responses can be copied. History saves the edit and original selection when proofreading finishes, even if you dismiss the result. Failed and cancelled requests are not saved.

The app must expose selected text through Accessibility or support **⌘C**. The latter temporarily uses the clipboard. If automatic capture fails, press ⌘C to copy your selection, then click **Proofread Clipboard** to send that new copy to ChatGPT. Clipboard managers may retain text. Some editors copy a whole line with no selection, so always select the exact text first.

## Vocabulary and History

Add names or paste one phrase per line in **Vocabulary**. Click an entry to edit it. Up to 32 preferred terms go to TinyASR, prioritizing context matches. ChatGPT gets up to 100 entries including aliases such as Marmer → Murmur. Entries have an 80-character limit. In History, use the pencil to edit text or select a phrase to save to Vocabulary. The menu can reprocess the original with ChatGPT for review before saving.

**Settings → Advanced** tunes beam width (1–16) and CPU threads for the next recording. Defaults are 4 and 1.

## ChatGPT cleanup

In Settings, choose **Continue with ChatGPT**, authorize plan usage, and pick an available model. Connecting enables cleanup. You need an [eligible ChatGPT plan](https://developers.openai.com/siwc/token-sharing-open-source). Requests count toward your plan limits.

- **Use writing context** adapts recognition and writing style to the active app and input. It is on by default. With ChatGPT enabled, the app name, window title and limited text around the selection also go to OpenAI.
- **Instant replies** skips cleanup for dictations of five words or fewer.
- With cleanup and writing context enabled, native terminals format a few unambiguous spoken Git commands locally, before the instant-reply check. For example, “get commit dash m” becomes `git commit -m`.
- **Copy original** recovers the unedited text. Transcript details show the prompt, response, timings and reported token use.

Audio stays in memory. Cleanup sends the finished transcript and dictionary to OpenAI. History includes original text and cleanup details in a local SQLite database without app-level encryption. Read the [privacy notice](PRIVACY.md) before connecting.

## How it works

[AVAudioEngine](Sources/Audio.swift) streams microphone audio to a configurable English decoder. [Murmur](Sources/App.swift) finishes decoding on release, optionally sends the text for [proofreading](Sources/ChatGPT.swift), then attempts to [paste](Sources/Insert.swift) and saves the result to [History](Sources/Core.swift).

## Development

Quit the running app before replacing it. `make build` rebuilds and signs `Murmur.app` without launching it. Use `./Build.command --stage` to create a separate copy in Release. Builds are ad-hoc signed by default. Set `MURMUR_SIGN_IDENTITY` to a local signing identity to reuse it. If macOS stops recognizing Accessibility permission, remove the old entry and add the new app.

Run `./test.sh` after building. To include the audio pipeline test, put the [JFK sample](https://github.com/ggml-org/whisper.cpp/blob/master/samples/jfk.wav) at `.cache/sample.wav`.

### Measure local performance

```sh
./benchmark.sh path/to/mono-16k.wav 1
```

One Apple Silicon run with the 11-second JFK sample processed audio at **7.7× real time** with **20.2 ms** median finalization over five passes. Peak resident memory for the benchmark process was **198 MiB**. These figures exclude microphone startup, the app UI, ChatGPT and paste. Results vary by recording and hardware.

### Evaluate the cleanup prompt

With a current Murmur sign-in, run one of these commands. `make eval` uses [the source prompt](Prompts/cleanup.txt) by default.

```sh
make eval PROMPT_FILE=Prompts/cleanup.txt
make eval PROMPT='Lightly proofread the dictation. Preserve the words and return only the edit.'
```

The [Python runner](Tests/evaluate_cleanup.py) reads Murmur’s saved session and sends [30 reference cases](Tests/cleanup-examples.json) to GPT-6-Luna. It grades the returned text, checks exact commands and protected wording, and prints summary and case-by-case tables. The score gives one point for a pass and half a point for a minor issue. It writes the full report to `.cache/cleanup-evals/` and leaves the app bundle untouched. Use `LIMIT=5` for a quick run or `FIXTURE=path/to/examples.json` for a custom set.

## License

Murmur's original code is available under the [MIT License](LICENSE). The speech models, native library and other dependencies retain their [third-party licenses and notices](Notices/README.md).

Murmur is an independent project and is not affiliated with Telegram or OpenAI.
