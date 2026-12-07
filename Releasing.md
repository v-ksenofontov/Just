1. make sure `make test-offline` passes (no network: request building, `StubURLProtocol` round trips), then
   `make test` (integration with httpbin.org - external, may be flaky).
2. tag the last commit on `master` with the new version number (for example `0.11.0`, without `v`) and push the tag.
3. create a new release on Github with the version number being its name.
