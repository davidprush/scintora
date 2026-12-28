# Contributing to Scintora

Thank you for your interest in Scintora. Issues and pull requests are welcome.

## Before you start

- Search existing issues before opening a new one, and describe the macOS version, the Scintora version and the steps to reproduce.
- For larger changes, open an issue first so the approach can be agreed before you write code.
- Keep changes small and focused. One pull request should do one thing.

## Development

Scintora is a native macOS app for Apple Silicon, written as a Swift Package Manager package.

```sh
git clone https://github.com/davidprush/scintora.git
cd scintora
swift build -c release
swift test
scripts/bundle.sh           # Scintora.app in a DMG, in dist/
/Applications/Scintora.app/Contents/MacOS/Scintora --self-check
```

- Every pull request must build cleanly and pass the full test suite.
- Add or update tests for behaviour you change.
- Keep the modular layout: each Swift target keeps one job, and lower modules do not depend on the window.
- Do not add code that needs `sudo` or an administrator password.

## Privacy rules

- Screenshots and logs must use made-up Mac names and demo folders. Never include pairing digits from a real pairing, real hostnames, addresses, account names or home paths.
- Do not commit secrets, tokens, private keys, real IP addresses, private hostnames or personal data.
- Keep screenshots free of private details, and use Light and Dark views of the current interface.

## Style

- Follow the existing Swift style in the file you edit.
- Update `README.md` and `CHANGELOG.md` when a change affects users.
- Keep [NOTICE](NOTICE) and the license texts accurate when dependencies change.

## License

By contributing, you agree that your contributions are licensed under the MIT License in [LICENSE](LICENSE). Inherited third-party licenses stay in force.
