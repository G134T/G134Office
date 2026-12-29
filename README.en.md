# G134Office

[Русская документация](README.md) · [Download releases](https://github.com/G134T/G134Office/releases) · [Try the web editor](https://g134t.github.io/G134Office/)

G134Office is an independent, MIT-licensed document and text editor maintained by Anatoly Novikov ([G134T](https://github.com/G134T)). It is intended for everyday document editing, PDF work and creative writing, with particular attention to document layout, Cyrillic text and practical offline workflows.

## Project components

| Component | Implementation | Current scope |
|---|---|---|
| Desktop editor | Kotlin, Java, JavaFX | Rich text and page layout, office-format import/export, PDF work, spell checking and writing tools |
| Windows Lite | Native C++ / Win32 | Standalone plain-text editing, encodings, search/replace and text statistics |
| Browser Lite | JavaScript, C++ WebAssembly, Python-on-demand components | Lightweight browser editing and text tools; not a full replacement for the desktop editor |
| Android | Kotlin / Android Studio | Experimental app scaffold hosting the lightweight web editor |
| GitHub integration | JavaScript serverless backend | Account authorization and repository/Gist integration infrastructure |

## What is available

- Page size, margins, paragraph alignment, indentation and spacing for supported office formats.
- DOCX and ODT export with layout information; RTF and HTML support for paragraph formatting.
- PDF viewing, text search and page operations in the desktop edition.
- Writing and fan-fiction workflow tools, including preview and export components.
- Text editing and encoding preservation in the native Windows Lite application.
- Public source code and automated Windows, C++ and GitHub Pages build workflows.

The desktop editor opens legacy DOC files read-only, with export to supported newer formats. Complex layouts (floating objects, columns, headers/footers, footnotes and fields) are not yet reproduced with full Microsoft Word fidelity. Browser Lite does not implement full DOCX editing or desktop spell checking. Android is an early scaffold, not a feature-complete production port. Use the latest published release for distributed binaries; changes on the main branch may not be present in that release.

## Get started

### Desktop on Windows

Download a published installer from [GitHub Releases](https://github.com/G134T/G134Office/releases). Version 1.0.1 targets Windows 10/11 x64 and includes the Java runtime.

To work on the source, install JDK 26, set `JAVA_HOME` and use the included Gradle Wrapper:

```powershell
.\gradlew.bat test
.\gradlew.bat run
.\gradlew.bat release
```

The build obtains JavaFX artifacts from configured sources. See the [Russian build instructions](README.md#сборка-и-запуск) for packaging, signing and Windows-specific details.

### Native Windows Lite

Requires CMake 3.20+ and a Visual Studio C++ toolchain (x64).

```powershell
cmake -S cpp -B cpp/build -A x64
cmake --build cpp/build --config Release
cpp\build\Release\lite_tests.exe
cpp\build\Release\G134OfficeLite.exe
```

More details: [Lite documentation](cpp/README.md).

### Browser and Android

- [Open the published browser edition](https://g134t.github.io/G134Office/). Browser code lives in [cpp/web](cpp/web).
- Open [android](android) in Android Studio for the experimental mobile scaffold. See [Android notes](android/README.md) and [mobile handoff](docs/MOBILE_HANDOFF.md).
- For optional GitHub authorization setup, see [OAuth backend](oauth-backend/README.md). Never commit OAuth secrets or personal access tokens.

## Contributing and maintenance

- [Contributing guide](CONTRIBUTING.md) — reproducible bug reports, development and testing.
- [Changelog](CHANGELOG.md) — released versions and subsequent repository changes.
- [Roadmap](ROADMAP.md) — proposed directions; not a release schedule.
- [Issue tracker](https://github.com/G134T/G134Office/issues) and [pull requests](https://github.com/G134T/G134Office/pulls).
- [GitHub Actions](https://github.com/G134T/G134Office/actions) — existing build and test workflow history.

Source contributions and bug reports are welcome. This is an independently maintained project; adoption and compatibility are not assumed beyond the available evidence and documented limitations.

## License and other projects

G134Office is distributed under the [MIT License](LICENSE), with [NOTICE](NOTICE) for origin and trademark information. Third-party dependencies and assets have their own licensing terms. G134Office is independent of Apache OpenOffice and the Apache Software Foundation.

Other projects by the same maintainer:

- [G134 Ultimate Studio](https://github.com/G134T/G134_Ultimate_Studio) — separate video-frame extraction and media utility; its public repository has its own licensing status.
- [G134 / G134Kate](https://github.com/G134T/g134) — personal project website, including the Android VK client G134Kate. The website repository does not contain G134Kate's app source.

These are separate projects, not components covered by G134Office's MIT license.
