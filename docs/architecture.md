# Scheduler architecture

The scheduler has one owner, one active trip and two FIFO lanes. The priority lane is selected first. Floors range from 1 through the configured count; the default limit is 64 outstanding requests, including any active trip. Each floor has at most one outstanding request; promoting a waiting normal request moves it to the back of the priority lane. Repeated inputs do not reorder either lane.

| State or event | Policy |
| --- | --- |
| Accept a floor | Validate floor and priority before changing state. Reject a new floor if the outstanding limit is reached. |
| Dispatch | Choose the oldest priority request, then the oldest normal request. Issuing a trip does not permit a second dispatch. |
| Complete | Require the active trip handle and the expected floor. A mismatched arrival leaves the active trip unchanged. |
| Recover | With the active handle, drop the trip or return it to the front of its original lane. A redispatch has a fresh handle. |
| Reset | Clear both lanes and the active trip. Earlier trip handles remain invalid. |
| Observe | Return a snapshot without exposing mutable scheduler state. |

The floor index makes duplicate detection constant-time on average. Array removal, promotion and front-of-lane retry move at most the configured number of outstanding entries. The bounded arrays keep the example small and make order easy to inspect.

I use strict priority rather than aging to keep dispatch deterministic and easy to explain. A continuous priority stream can delay normal requests. Fairness, decisions about who can request priority, and physical safety checks belong outside this policy. The candidate uses synthetic floors and contains no Roblox networking or scene integration.

See the [integration notes](integration.md), [verification record](verification.md) and [provenance](provenance.md).
