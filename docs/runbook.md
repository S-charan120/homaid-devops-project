# Runbook

## Quick health check

```bash
kubectl get applications -n argocd                 # homaid and monitoring: Synced / Healthy
kubectl get pods,ingress,hpa -n homaid             # all pods Running and Ready
kubectl get events -n homaid --sort-by=.lastTimestamp | tail -20
kubectl logs -n homaid -l app.kubernetes.io/component=api --tail=50
```

In Grafana, the **Homaid API** dashboard shows request rate, 5xx ratio, p50/p95 latency, bookings created, pod restarts, and CPU and memory against limits.

## Alerts

| Alert | What it means | First checks |
|---|---|---|
| `HomaidApiHighErrorRate` | More than 5% of API requests return 5xx for 5 minutes | API logs, MongoDB pod, recent deployments in Argo CD |
| `HomaidApiHighLatency` | p95 latency above 1s for 10 minutes | CPU against limits, HPA status, MongoDB pod resources |
| `HomaidApiNoReadyPods` | No API pod is Ready for 2 minutes | `/ready` pings MongoDB: check the `homaid-mongodb` pod and the `MONGODB_URI` secret |
| `HomaidPodCrashLooping` | A pod restarted more than 3 times in 15 minutes | `kubectl describe pod`, previous logs (`kubectl logs --previous`), memory limits |

## Common problems

| Symptom | First checks |
|---|---|
| Pods `Pending` | `kubectl describe pod`: node capacity, the HPA asking for more replicas than nodes can fit, the MongoDB PVC not bound (is the gp3 StorageClass present?) |
| `ImagePullBackOff` | The tag in `values-dev.yaml` exists in ECR, the repository URL is right, and the node role has ECR read access |
| `CrashLoopBackOff` on the API | The `homaid-api-secrets` Secret exists with both keys (the API exits at startup without them); `kubectl logs --previous` shows the reason |
| API pods Running but not Ready | MongoDB is unreachable: check the `homaid-mongodb` pod, its PVC and the `MONGODB_URI` value. If this happens at startup, the API logs `mongodb_unavailable` with its next retry time; later drops are reconnected by the MongoDB driver |
| Ingress has no address | AWS Load Balancer Controller logs (`kubectl logs -n kube-system deploy/aws-load-balancer-controller`) and the public subnet tags |
| Argo CD app `OutOfSync` or `Degraded` | Open the app in the Argo CD UI; the failing resource and its events are listed there |
| Booking returns 400 | Required fields, a valid service ID, a valid email and address, and a future time |
| Booking lookup 404 | The booking ID and the original one-time booking token |
| Status update 401 or 409 | The admin token header (401), or a state transition that is not allowed (409) |

## Rollback

Find the tag-bump commit for the bad release and revert it:

```bash
git log --oneline -- helm/homaid/values-dev.yaml
git revert <commit> && git push
```

Argo CD picks up the revert and rolls the pods back to the previous image. In a hurry, you can also roll back to an earlier revision in the Argo CD UI, but revert the commit afterwards so Git stays the source of truth.

## Things to try

1. **Roll back through Git.** Push a change, watch Argo CD deploy it, then revert the tag-bump commit.
2. **Make an alert fire.** Run `kubectl scale sts homaid-mongodb -n homaid --replicas=0`. The API pods stay Running but drop out of Ready, and `HomaidApiNoReadyPods` fires. Scale back to 1 to clear it.
3. **Watch the HPA scale.** Put load on `/api/services` (for example with `hey` or `k6`) and run `kubectl get hpa -n homaid -w`.
4. **Self-healing.** Run `kubectl delete deployment homaid-web -n homaid` and watch Argo CD recreate it.
5. **Drain a node.** Run `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`. The PodDisruptionBudgets keep at least one web and one API pod serving.
