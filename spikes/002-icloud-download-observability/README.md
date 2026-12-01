# Spike 002 code (throwaway)

Write-up, procedure and results: [`docs/spikes/002-icloud-download-observability.md`](../../docs/spikes/002-icloud-download-observability.md).

Started from spike 001's unsandboxed variant. Spike 001's code is unchanged.

```sh
./build.sh             # builds build/LastByteSpike002.app, signed ad-hoc
./make-test-files.sh   # puts about 2 GiB of random test files into iCloud Drive/LastByteSpike002/
```

Log: `~/Library/Logs/LastByteSpike002/probe.log`. Open `Package.swift` in Xcode to read or debug the code.
