# Murmur

Local English dictation for Apple Silicon, macOS 14 or newer. Open Murmur.app. The app is ad-hoc signed for local use. No network connection, Rust installation, API key or additional model download is required to run the built app.

## First run

1. Grant Microphone and Accessibility in the setup window. If Murmur is absent from the Accessibility list, use the plus button to select Murmur.app. Reopen the app after granting access if needed.
2. In System Settings → Keyboard, set Press Globe key to Do Nothing. Murmur uses passive AppKit monitors and never rewrites your keyboard preferences. Disable other Fn dictation shortcuts.
3. Hold Fn for 180 ms to start talking. Release it to finish. For hands-free, tap Fn twice (up to 460 ms between taps), release, speak, then tap Fn once to finish. Esc cancels without saving.
4. Open Settings from the gear button or press ⌘,. The Fn shortcut row shows the most recent gesture detected. The live preview is optional and off by default.
5. The Dictate button records directly into History. With the cursor in another app, use Fn and Murmur will try to insert into the focused input at finish. Without a focused input the transcript is silently saved.

Murmur checks the focused app and field again before insertion. Direct Accessibility insertion is preferred. The fallback posts Command-V and restores supported clipboard data after 450 ms if unchanged. Apps can ignore the shortcut and clipboard managers may retain temporary text. Unsupported fields and complex clipboard contents can result in history-only output. Detected secure inputs are blocked, but avoid dictating secrets.

Audio is processed in memory. Local transcripts, source app names, timestamps and durations remain until deleted in ~/Library/Application Support/Murmur/history.sqlite. The file has no app-level encryption. No analytics or online speech service. The bundled English/Russian/Ukrainian pack runs with the language fixed to en.

## Optional ChatGPT cleanup

In Murmur Settings, choose Continue with ChatGPT, select a model your account offers, then enable cleanup. Murmur sends the finished transcript to OpenAI and uses your ChatGPT plan allowance. Audio stays on your Mac. Entries in the optional spelling dictionary are sent with the transcript. If the request fails or takes too long, Murmur uses the original transcript.

## Evaluate the cleanup prompt

With a current ChatGPT sign-in in Murmur, run this from the repository in Terminal:

```sh
Murmur.app/Contents/MacOS/Murmur --evaluate-cleanup gpt-6-luna Prompts/cleanup.txt Tests/cleanup-examples.json > .cache/luna-cleanup.jsonl
```

The command sends the 20 examples using your ChatGPT plan and writes one JSON record per result. Edit the prompt or fixture and rerun to compare results without rebuilding. The evaluation does not paste text or add to History.

To compare latency and token usage, append `Prompts/cleanup-short.txt` and save to a new file:

```sh
Murmur.app/Contents/MacOS/Murmur --evaluate-cleanup gpt-6-luna Prompts/cleanup.txt Tests/cleanup-examples.json Prompts/cleanup-short.txt > .cache/luna-latency.jsonl
```

This runs the baseline, baseline with reasoning effort set to `none`, and short prompt with default effort. It sends one request at a time in rotating order and records response-header time, first-text time, total request time, and OpenAI's token usage and reported reasoning effort when available.

## Development

- Run ./test.sh after building for gesture, focus, history and compilation checks. With .cache/sample.wav present it also exercises stereo audio through the capture pool, resampling and TinyASR.
- Quit Murmur before rebuilding. ./Build.command --no-launch builds and signs with Apple command line tools. The first clean build retrieves three pinned artifacts and verifies SHA256SUMS. Cached builds work offline. Rebuilding may require reauthorizing Accessibility.
- ./benchmark.sh path/to/mono-16k.wav 1 runs five streaming passes on a local 16 kHz mono WAV. The default sample in this workspace is [whisper.cpp's JFK recording](https://github.com/ggml-org/whisper.cpp/blob/master/samples/jfk.wav). The final argument selects the thread count. RSS includes the CLI and audio buffer. Finalization excludes mic startup, UI and insertion.
- TinyASR C API and models come from [upstream](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84). The native static archive is from [TinyASRSwift](https://github.com/cayde-6/TinyASRSwift/tree/184239067f25fedb0a1b0f855debcf0c08d1d073). See Notices for licensing.
- To reuse a local Apple development signing identity across builds, set MURMUR_SIGN_IDENTITY to its certificate name before running Build.command. The default remains ad-hoc. After a rebuild, if the Accessibility toggle is on but the app has no access, remove its old entry and add the current app with the plus button.
