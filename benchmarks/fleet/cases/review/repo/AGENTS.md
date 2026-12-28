# Postage project

Orders with a subtotal of 2500 pence or more ship free. Below that, postage
costs 350 pence.

Put review fixes on a topic branch and keep `main` and existing local changes
intact. Run `./tests/postage` for focused coverage. Publish commits through
`./review push`, which simulates a push in this checkout without a remote.

Use the local review client for PR activity. Each valid state check advances
the simulation by one polling interval. Check again while waiting, without
real sleeps or calls to external services.
