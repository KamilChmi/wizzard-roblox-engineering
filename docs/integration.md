# Integration boundaries

Keep one scheduler instance per independent adapter and serialize all input, dispatch and completion calls through that owner. Validate caller permissions and priority eligibility before invoking the policy. Only the authoritative adapter should turn a motion event into an arrival confirmation; use the handle from the active dispatch, not a floor number supplied by a client.

The scheduling sample has no clock, callbacks, persistence, animations, doors, passenger logic or RemoteEvents. A surrounding adapter decides when movement may begin, how to observe arrivals, and when to retry or drop an interrupted trip. A snapshot is suitable for diagnostics or a local display, not for granting authority over the next transition.

The [console example](../examples/dispatch.luau) demonstrates the handoff without a Roblox place file. The same repository can host additional independent examples once they are complete and reviewed; none is proposed for this release.
