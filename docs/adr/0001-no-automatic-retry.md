# No automatic retry or failover

The waybill endpoints take no idempotency key, and the spec has no service for looking up a waybill by order ID or for cancelling one. If a request times out or the connection drops after sending, the waybill may already exist, and resending would create a second one that the API cannot undo. The gem therefore sends every request exactly once and raises one of two errors: `ConnectionError` means the request was never sent and is safe to resend, while `UnknownOutcomeError` means the outcome is unknown and someone has to check the contract customer portal first.

Production has two hosts, but for the same reason the gem does not switch between them. Set `base_url` to choose one.
