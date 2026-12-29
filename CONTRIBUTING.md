# Contributing to G134Office

[Русская документация](README.md) · [English overview](README.en.md)

Thanks for helping improve this independent editor. Bug reports, documentation fixes, regression tests and small scoped patches are useful contributions.

## Report a problem

Use the [issue tracker](https://github.com/G134T/G134Office/issues). Include the component (desktop, Windows Lite, browser, Android or backend), version/tag or commit, operating system, reproduction steps, expected and actual behavior. A minimal synthetic example document is especially helpful for formatting bugs. Replace any private text with sample text before attaching it.

For a feature proposal, explain the workflow and why it matters; distinguish a request from a confirmed implementation. Do not post passwords, access tokens, OAuth client secrets, private documents, personal account data or logs containing those values. For suspected security issues, avoid public reproduction details or secrets and seek a private reporting channel with the maintainer.

## Development

1. Fork the repository, create a focused branch from current `main`, and read the relevant component documentation.
2. Keep changes scoped; avoid committing generated output, IDE state, local credentials, runtime images or installers.
3. Add a regression test when changing document parsing, saving, layout, encodings or other behavior that can be tested.
4. Run relevant checks and describe what you actually ran in your pull request. If a check cannot run in your environment, say so.
5. Explain the problem, the proposed solution, compatibility impact and any remaining limitations.

### Desktop

JDK 26 with `JAVA_HOME` set; use the Gradle wrapper. On Windows:

```powershell
.\gradlew.bat test
.\gradlew.bat run
```

See [build instructions](README.md#сборка-и-запуск). Desktop regression tests are under `src/test`.

### C++ Lite

```powershell
cmake -S cpp -B cpp/build -A x64
cmake --build cpp/build --config Release
cpp\build\Release\lite_tests.exe
```

See [cpp/README.md](cpp/README.md). Native text tests are under `cpp/tests`.

### Browser, Android and OAuth

Use [cpp/web](cpp/web), [android/README.md](android/README.md) and [oauth-backend/README.md](oauth-backend/README.md) for the corresponding components. The existing [GitHub Actions workflows](.github/workflows) define build checks and Pages deployment.

## Project maintenance

Requested features and planned changes are not guarantees of inclusion or release dates. Keep existing document formats and user data safe; prefer reversible migrations and explicit error reporting instead of silent destructive saves.

By submitting a contribution, ensure that you have the right to contribute it and that it is compatible with the project's [MIT License](LICENSE). Preserve relevant third-party notices and do not copy material whose redistribution rights are unclear.
