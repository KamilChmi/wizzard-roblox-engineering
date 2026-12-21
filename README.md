# WIZZARD Roblox Engineering

**Elevator scheduling in Luau · WIZZARD Interactive**

An elevator can receive several calls before it finishes moving. I use this standalone example to show how one scheduler can accept those calls, select one destination at a time and reject an arrival that no longer belongs to the active trip.

![Elevator scheduling diagram: validated requests enter priority or normal FIFO lanes, then dispatch issues a single active trip that can complete, retry or be dropped.](assets/social-preview.png)

- **Deterministic dispatch:** priority requests first, with FIFO order within each lane.
- **One outstanding request per floor:** repeated calls preserve queue order. A waiting normal request can be promoted to the priority lane.
- **Bounded recovery:** a trip handle identifies the current dispatch. Retry returns the interrupted floor to its lane; drop and reset invalidate the old trip.

[Read the module](src/elevator/Scheduler.luau) · [Run the tests](tests/elevator/Scheduler.spec.luau) · [Architecture](docs/architecture.md) · [Verification](docs/verification.md) · [Integration](docs/integration.md) · [Provenance](docs/provenance.md)

**Verified on native Luau 0.717 (Linux): 21 regression cases passed**, including a 2,048-floor stress test and a 5,000-operation comparison against a reference scheduler.

## Run locally

Install the [official Luau CLI 0.717](https://github.com/luau-lang/luau/releases/tag/0.717). From the repository root:

```sh
luau tests/elevator/Scheduler.spec.luau
luau examples/dispatch.luau
luau-analyze src/elevator/Scheduler.luau tests/elevator/Scheduler.spec.luau examples/dispatch.luau
```

## API

| Method | Contract |
| --- | --- |
| `Scheduler.new(floorCount, maxOutstanding?)` | Create an empty, bounded scheduler over synthetic integer floor numbers. |
| `request(floor, priority?)` | Accept, promote or reject a floor request and return a status. |
| `dispatch()` | Issue one trip handle for the next destination, or return a status if none can start. |
| `complete(trip, observedFloor)` | Complete only the active trip at its expected floor. |
| `recover(trip, mode)` | Retry the active trip at the front of its lane or drop it. |
| `reset()` / `snapshot()` | Reset scheduling state or read a separate snapshot. |

The tests run without Roblox Studio. This is a standalone policy, not the private MERIDIAN controller; cabin movement, networking and production assets stay outside the sample. See [the review's provenance](docs/provenance.md).

### Join the conversation

Follow WARSAW RACING gameplay and discuss the systems behind MERIDIAN in the [official WIZZARD Interactive Discord](https://discord.gg/K6xVHGqWfK).
