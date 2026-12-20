# Verification

The standalone test runner returned **21 passed, 0 failed** with the native Linux Luau 0.717 CLI, built from the [official release tag](https://github.com/luau-lang/luau/releases/tag/0.717) (source revision `6f2978e7f7825d87b9a8e4b44b40a1c66d682b55`). The console walkthrough also completed, dispatching priority floor 6, retrying it with a new handle, then completing floors 4 and 2 in order.

| What ran | Coverage |
| --- | --- |
| Scheduler regression suite | FIFO lanes, promotion, duplicate and active destinations, invalid types and floors, wrong or stale arrivals, reset, retry/drop, capacity and immutable trip handles. |
| Stress case | 2,048 synthetic floor requests with mixed priority and exact order verification. |
| Reference-model comparison | 5,000 deterministic mixed operations (seed 12057), checking outcomes and pending/active state after every step. |
| Native type analysis | `luau-analyze` exited successfully with no diagnostics for the scheduler, tests and example. |
| Dispatch console example | A priority trip, recovery with a new handle and ordered completion of the normal queue. |

The included GitHub Actions workflow pins release 0.717 and checks the official Windows/Linux archive hashes before running the analyzer, regressions and example. It has not been run on GitHub Actions; the candidate has not been uploaded. This evidence covers the scheduling policy, not production MERIDIAN, physical cabin behavior, Roblox replication or live clients.
