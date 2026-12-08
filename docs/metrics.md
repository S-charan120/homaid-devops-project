# Delivery measurement template

Deployment duration is only reported from recorded runs. Target: a main-branch release (tests, image build and push, ECS rollout) in under six minutes.

Record at least five comparable successful main-branch deployments:

| Run URL | Commit | CI start (UTC) | ECS update requested (UTC) | Both services stable (UTC) | Total |
|---|---|---|---|---|---|
| | | | | | |
| | | | | | |
| | | | | | |
| | | | | | |
| | | | | | |

Use the same start/end definitions for every run. Separate test/build/push time from ECS rollout time. Report median and range; exclude failed/retried runs only with a documented reason. Do not present one unusually fast run as a reliable baseline.
