# Hovrly-Remaster

Native Swift/AppKit remaster of [Hovrly](https://github.com/tarutin/hovrly) for macOS 13+, without third-party dependencies.
The native source, build instructions and regression checks are in **[native/](native/README.md)**.

```sh
cd native
bash test.sh
./make_app.sh
```

The native app imports Electron settings once without changing the original file.
Build artifacts are ad-hoc signed for local use, not Apple-notarized.
