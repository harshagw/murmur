# Murmur for macOS

The first thing someone sees after a dictation should be what they said. Give it the widest column and the largest text in each entry. Use the originating app’s icon to help find it again.

## Review

The earlier preview spent 158 points on branding. A large serif title, decorative multicolor curves, uppercase date labels and repeated copy and overflow buttons drew attention away from the text. The live overlay used a different visual language from the window.

The revised window uses a compact toolbar, sentence-case dates and the same system type family throughout. On hover or keyboard focus, each entry reveals copy and more actions. Deletion requires confirmation. The top mark and floating meter respond to recording, with no animation loop while idle. The mark stays still with Reduce Motion. The meter still reports the microphone level without interpolating frames.

## References

- [Hallmark](https://github.com/Nutlope/hallmark/blob/main/skills/hallmark/references/flow.md) informed layout, density and motion on app screens.
- [Impeccable](https://github.com/pbakaus/impeccable) informed the independent native critique, simplification and review of rendered output.
- [Wispr Flow](https://docs.wisprflow.ai/articles/5096240724-navigating-the-wispr-flow-app-desktop-ios-and-android) provided a reference for grouped history and hover actions.

## Verification

Run bash Design/preview.sh, then open .cache/MurmurDesign.app. For the light appearance without interpolated motion, pass --reduced. The preview uses sample dictations and generated level values. It does not listen for shortcuts or use the microphone. Run bash Design/export.sh and open .cache/MurmurProof.app to render the sample history in both appearances.

The display components live in Sources/UI.swift and Sources/Wave.swift. Use ./Build.command --stage to leave the current app in place and build Release/Murmur.app. Quit the earlier app before opening the new build. Both use the same local history. The Mac may ask for permissions when the signature changes.
