# Spike 001 code (throwaway)

Write-up, procedure and results: [`docs/spikes/001-icloud-upload-observability.md`](../../docs/spikes/001-icloud-upload-observability.md).

```sh
./build.sh            # builds build/LastByteSpike-{unsandboxed,sandboxed}.app, signed ad-hoc
./make-test-file.sh   # puts a 2 GB file of random data into iCloud Drive/LastByteSpike/
```

Open `Package.swift` in Xcode to read or debug the code.
