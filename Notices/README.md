# Third-party software

Murmur's MIT license covers its original code. The following components keep their own licenses.

- [TinyASR](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84) supplies the C interface and runtime. The [Telegram TinyASR model](https://huggingface.co/TelegramMessenger/TinyASR) is distributed under [Apache 2.0](tinyasr-LICENSE).
- The prebuilt native archive comes from [TinyASRSwift](https://github.com/cayde-6/TinyASRSwift/tree/184239067f25fedb0a1b0f855debcf0c08d1d073). See its [license](TinyASRSwift-LICENSE), [notice](TinyASRSwift-NOTICE) and [Rust standard library notices](ThirdParty/Rust/COPYRIGHT-library.html).
- [Silero VAD](https://github.com/snakers4/silero-vad) supplies voice activity detection under its [MIT license](silero-vad-LICENSE).

The build copies this directory into the app bundle. Keep it with redistributed builds.
