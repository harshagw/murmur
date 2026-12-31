# Murmur privacy notice

December 31, 2026

Murmur runs on your Mac. It has no developer-operated server, ads or analytics. You can dictate offline without connecting an account. The first build downloads the speech models and runtime from GitHub.

## During dictation

- Microphone access lets Murmur capture speech while you dictate. TinyASR processes audio in memory. Murmur does not write audio recordings to disk or upload them.
- Accessibility lets Murmur detect shortcuts, check the focused app and insert text. It listens for key events to recognize gestures and does not keep a keystroke log.
- Writing context is on by default. Murmur can read the active app, up to 160 characters of window title and up to 800 UTF-16 units around the cursor, including selected text. Disable **Use writing context** in Settings to skip these hints.
- When direct insertion is unavailable, Murmur temporarily replaces supported clipboard contents and tries to restore them after one second if the clipboard hasn't changed. Other apps and clipboard managers can retain pasted text. Avoid dictating secrets. Secure-field detection depends on the receiving app.

## Selected text

Selection proofreading is off by default and independent of dictation cleanup. With it enabled, holding Control and tapping Fn sends the selected text and spelling dictionary to OpenAI for proofreading, even when writing context is off or Instant replies is on. Murmur does not include surrounding text or the window title for this shortcut. Avoid selecting secrets. Esc closes the preview but cannot recall a request already sent.

Murmur reads selections through Accessibility when possible. Otherwise it temporarily uses the clipboard to request two matching copies and attempts to restore supported clipboard contents. Clipboard managers may retain these copies. Some editors copy a whole line if there is no selection.

The preview displays the response as it arrives and can stay visible when you change apps. If capture fails, you can copy text with ⌘C and explicitly choose **Proofread Clipboard** to send the new clipboard text. Murmur never pastes the result automatically. History saves the original selection, the completed edit, its source and cleanup details even if you dismiss the finished preview. Cancelling before completion prevents a History entry. Pressing Fn or clicking Copy when the edit is ready puts the full result on the system clipboard. Esc dismisses the preview.

## On your Mac

History stores transcripts, app names, dates and durations in `~/Library/Application Support/Murmur/history.sqlite`. With cleanup enabled, entries can also contain the original transcript, response, prompt including dictionary entries, model, request identifiers, timing, usage and error details. The database has no separate app-level encryption. People with access to your account or backups may be able to read it.

Delete an entry from its menu or use **Settings → Clear history** to delete all entries. Otherwise they remain on disk, even if you remove the app. Deleting history does not clear backups, the clipboard, pasted text or data already sent elsewhere. The dictionary, model selection, preferences and installation identifier live in macOS preferences. Remove dictionary entries in Vocabulary. History edits retain the original transcript until the entry is deleted. macOS logs can contain request status and timing.

## Optional ChatGPT connection

If you choose **Continue with ChatGPT**, OpenAI handles sign-in in your browser. Murmur requests account identity and permission to use your eligible plan. It stores the registration, account identifiers, email if returned and credentials in your macOS Keychain. While connected, Murmur can contact OpenAI to load available models on launch and refresh credentials even if proofreading is off.

Connecting enables cleanup. During cleanup, Murmur sends the finished transcript, instructions, spelling dictionary and selected model directly to OpenAI. With writing context on, this includes the app, window title and nearby input described above. Murmur does not save the raw context excerpt to History. The generated transcript may incorporate information from it. OpenAI also receives network and account information associated with the request. Murmur requests `store: false`. OpenAI's own retention rules may still apply. See [OpenAI's privacy policy](https://openai.com/policies/privacy-policy/).

- Turn off both dictation cleanup and selection proofreading to stop both kinds of requests. Instant replies skips cleanup for five words or fewer. Pressing Fn during proofreading cannot recall a request already sent.
- Choose **Disconnect** to disable cleanup, remove local access and refresh tokens and attempt to revoke access. Registration metadata can remain in Keychain. You can also review connected apps and usage in [ChatGPT settings](https://chatgpt.com/#settings).
- The optional developer evaluation command sends its test inputs, dictionary and prompts to OpenAI and prints the results locally.

If you report an issue, omit private transcripts, account details and credentials.
