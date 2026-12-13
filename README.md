# JiuMi-Inventory

An offline-first inventory management application for footwear and apparel businesses (Windows & Android in Phase 1, with cross-platform headroom for iOS).

## Core Scope

- Track **Style (款式)** by **Item Code (货号)** and **SKU** by **Color (颜色)** × **Size (码数)** across **Warehouses (仓库)** (two seeded warehouses in Phase 1).
- **Offline / standalone**: append-only **Stock Movement (库存流水)** ledger on local SQLite with real-time **On-Hand Quantity (在库数量)** aggregation; zero network requests in Phase 1.
- **Export & Backup**: export inventory and movements to `.xlsx` / `.csv`, and create verifiable `.jmbak` local backups with safe restore.
- **Roadmap**: see [docs/ROADMAP.md](docs/ROADMAP.md) for Phase 1–3 milestones (Phase 2 pricing/images, Phase 3 serverless LAN sync).

## Development Environment & Toolchain

All development tools and build caches are configured outside `C:` (verified on Windows 10 x64 under `D:\Tools\`). Before contributing or running agent tasks, also read the repository guidelines in [AGENTS.md](AGENTS.md).

### Verified Tool Versions

| Tool | Verified Version | Purpose | Local Install Path (Reference) |
| --- | --- | --- | --- |
| **Flutter SDK** | `3.50.3` (`stable`, rev `493b58a7f9`) | Cross-platform UI & build CLI | `D:\Tools\flutter` |
| **Dart SDK** | `3.14.3` (DevTools `2.61.0`) | Bundled with Flutter SDK | `D:\Tools\flutter\bin` |
| **Visual Studio** | `Community 2022 17.14.25` (`17.14.36915.13`) | Windows desktop build (`Desktop development with C++` workload, Windows 10 SDK `10.0.26100.0`) | `D:\Microsoft Visual Studio\2022\Community` |
| **JDK** | `Eclipse Temurin OpenJDK 17.0.21.1+2` | Android Gradle build runtime | `D:\Tools\jdk-17` |
| **Android SDK** | `cmdline-tools 17093898`, `platform-tools 37.0.3` (`adb 1.0.41`), `platforms;android-36` & `android-35`, `build-tools 36.0.0` & `35.0.0` | Android APK build (CLI-only, no Android Studio required) | `D:\Tools\Android\Sdk` |
| **Inno Setup** | `7.1.1` (x64) | Windows Per-User installer packaging (`.exe`) | `D:\Tools\InnoSetup6` |
| **Git** | `2.51.0.windows.1` | Version control | `D:\Git` |

### Environment Variables

Set the following user-level environment variables before running `flutter` or Gradle so caches stay off `C:`:

- `PUB_CACHE` = `D:\Tools\cache\pub`
- `GRADLE_USER_HOME` = `D:\Tools\cache\gradle`
- `JAVA_HOME` = `D:\Tools\jdk-17`
- `ANDROID_HOME` = `D:\Tools\Android\Sdk`
- `PATH` includes: `D:\Tools\flutter\bin`, `D:\Tools\jdk-17\bin`, `D:\Tools\Android\Sdk\cmdline-tools\latest\bin`, `D:\Tools\Android\Sdk\platform-tools`, `D:\Tools\InnoSetup6`

Configure Flutter to point directly to the standalone SDK/JDK:

```powershell
flutter config --android-sdk "D:\Tools\Android\Sdk" --jdk-dir "D:\Tools\jdk-17" --enable-windows-desktop
```

### Verification

Run `flutter doctor -v` and confirm all required checks pass (`Flutter`, `Android toolchain`, `Visual Studio`, `Connected device` — `No issues found!`).

## Project Docs & Guidelines

- **Repository & Agent Guidelines**: [AGENTS.md](AGENTS.md) (branching policy, PR rules, issue tracker & domain conventions)
- **Domain Glossary**: [GLOSSARY.md](GLOSSARY.md)
- **Product Roadmap**: [docs/ROADMAP.md](docs/ROADMAP.md)
- **Architecture Decision Records**: [docs/adr/](docs/adr/)
