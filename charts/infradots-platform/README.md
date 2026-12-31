# infradots-platform

The whole InfraDots platform in your own cluster — the API, the dashboard, the background workers, the
Terraform/OpenTofu executor, the agent runner, the private module registry and the policy engine. **Enterprise
plan only**: the platform images are served by the InfraDots image registry, which checks your license and your plan.

Running only the runners against InfraDots' own hosted platform? Use
[`infradots-runner`](../infradots-runner) instead.

## Flavours

`flavour` picks which components the release runs. Any component's own `enabled: true`/`false` overrides it, so
`--set flavour=simple --set registry.enabled=true` is a flavour plus one component.

| `flavour` | Components | |
|---|---|---|
| `simple` (default) | `api` `worker` `scheduler` `app` `executor` | The platform, the dashboard, and Terraform/OpenTofu execution |
| `agents` | …and `agent` | …and the agent that reviews and implements infrastructure changes |
| `full` | …and `registry` `opa` | …and the private module registry and plan policy checks |

`api`, `worker` and `scheduler` are the platform itself: the API serves requests, the worker runs every job and the
scheduler fires the periodic tasks. None of the three is useful without the others, so every flavour has all three.

## Before you install

Bring:

| | |
|---|---|
| **PostgreSQL 14+** | `DATABASE_URL`. The platform's only database — or `postgresql.enabled` to run `postgres:17-alpine` in the cluster: one replica, one PVC, **no backups**, see *Datastores* |
| **Redis 6+** | `REDIS_URL`. Celery's broker and the cache — or `redis.enabled` to run `redis:7-alpine` the same way |
| **An S3 bucket** | `S3_BUCKET_NAME`. Terraform configurations, state, plan files and job output live here — it is not optional. For S3-compatible storage, boto3 reads `AWS_ENDPOINT_URL_S3` |
| **A hostname and a TLS certificate** | One hostname serves everything: `externalUrl` |

## Install

1. Store your license, and the database and Redis this install uses:
   ```bash
   kubectl create namespace infradots
   kubectl -n infradots create secret docker-registry infradots-license \
     --docker-server=registry.infradots.com --docker-username="<your organization>" \
     --docker-password=<pull token>
   kubectl -n infradots create secret generic idp-credentials \
     --from-literal=DATABASE_URL=postgres://idp:<pw>@postgres:5432/idp \
     --from-literal=REDIS_URL=redis://default:<pw>@redis:6379/0
   ```
   Skip the second Secret entirely to run both in the cluster: `--set postgresql.enabled=true --set
   redis.enabled=true` below. Either way the chart generates `DJANGO_SECRET_KEY`, `IDP_JWT_KEY` and
   `IDP_ENCRYPTION_KEY` for you — unless you pass `platform.existingSecret`, which the chart never writes to.
2. Install:
   ```bash
   helm repo add infradots https://infra-dots.github.io/helm-charts
   helm -n infradots install idp infradots/infradots-platform \
     --set externalUrl=https://idp.example.com \
     --set license.existingSecret=infradots-license \
     --set platform.existingSecret=idp-credentials \
     --set ingress.className=nginx --set ingress.tls.secretName=idp-example-com-tls
   ```
   The API's init container migrates the database, creates the permission rows and materialises the schedules
   before anything serves traffic.
3. Point `idp.example.com` at your ingress controller and sign up — the first account creates the first
   organization.
4. **Deploy the runners.** A pool's registration token is issued by the platform, so it cannot exist before this
   install does: the chart leaves a runner out until it has one, and `helm install` says so. Create one pool per
   runner kind under **Organization settings → Worker Pools**, then:
   ```bash
   kubectl -n infradots create secret generic idp-executor-pool --from-literal=REGISTRATION_TOKEN=<token>
   helm -n infradots upgrade idp infradots/infradots-platform --reuse-values \
     --set executor.registration.existingSecret=idp-executor-pool
   ```

Examples: [`trial.yaml`](examples/trial.yaml) (the smallest install that works: datastores in the cluster,
nothing to create first),
[`enterprise.yaml`](examples/enterprise.yaml) (every component, external secrets, the agent on Bedrock).

## The platform Secret

`platform.existingSecret` names a Secret of environment variables — the same shape as
`kubectl create secret generic --from-literal=`. Keep it out of the chart's values; `platform.secretData` exists
for trials only.

Without `platform.existingSecret` the chart owns the Secret (`<release>-credentials`) and **generates the three
keys below that you did not supply**, keeping each one across upgrades by reading the Secret it wrote last time.
Two consequences: `helm template` cannot read a cluster, so its output carries freshly generated keys every
render — install and upgrade with helm, not with a rendered file — and a Secret you bring yourself is never
written to, so it must carry every key itself.

**Required**

| Key | |
|---|---|
| `DATABASE_URL` | `postgres://user:password@host:5432/idp`. Not needed with `postgresql.enabled` |
| `REDIS_URL` | `redis://default:password@host:6379/0`. Not needed with `redis.enabled` |
| `DJANGO_SECRET_KEY` | Signs sessions. Rotating it logs everyone out. *Generated when absent* |
| `IDP_JWT_KEY` | Signs the platform's own API tokens. Rotating it invalidates every issued token. *Generated when absent* |
| `IDP_ENCRYPTION_KEY` | Encrypts stored credentials (VCS tokens, cloud keys, variables). A Fernet key: the base64 of 32 bytes, i.e. `openssl rand -base64 32`, not `-hex`. *Generated when absent* — and **lose it and that data is unreadable**, so back up the Secret before you back up the database |

**Optional**, each enabling one integration

| Key | |
|---|---|
| `IDP_AWS_ACCESS_KEY_ID`, `IDP_AWS_SECRET_ACCESS_KEY` | The bucket's credentials. Omit both to use the pod's instance role or IRSA |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | Your GitHub OAuth app, for GitHub repositories and GitHub sign-in |
| `GOOGLE_OAUTH_CLIENT_ID` | Google sign-in |
| `SLACK_CLIENT_ID`, `SLACK_CLIENT_SECRET` | The Slack integration |
| `ANTHROPIC_API_KEY` | Agent runs executed in the worker rather than on an agent runner |
| `RECAPTCHA_SECRET` | reCAPTCHA on sign-up |
| `MAILGUN_API_KEY` | Outbound mail, with `platform.email.enabled` |

Non-secret settings go in `platform.extraEnv`, e.g. `S3_BUCKET_NAME`, `AWS_REGION`,
`DJANGO_ACCOUNT_ALLOW_REGISTRATION`.

With `registry` enabled, `registry.existingSecret` holds its own four: `IDP_API_TOKEN` (a service account with the
`registry` scope), `REGISTRY_SIGNING_KEY`, `REGISTRY_BLOB_URL` and the module bucket's credentials.

## Datastores

`postgresql.enabled` and `redis.enabled` each add a single-replica StatefulSet with one `ReadWriteOnce` PVC, and
build the matching URL into `<release>-datastore` — a password is generated unless you set `auth.password`, and
kept across upgrades the same way the platform keys are. The URLs reach the pods as `env`, which wins over the
platform Secret's `envFrom`, so a stale `DATABASE_URL` in that Secret cannot take over.

| | PostgreSQL | Redis |
|---|---|---|
| Image | `postgres:17-alpine` | `redis:7-alpine` |
| PVC | `postgresql.persistence.size`, default `20Gi` | `redis.persistence.size`, default `8Gi` |
| Runs as | uid `70` (the alpine image's user; Debian tags use `999`) | uid `999` |
| Config | `auth.database`, `auth.username` | `--appendonly yes`, no `maxmemory` — evicting a broker's keys loses queued jobs |

One replica, no replication, no failover, **no backups**, and `helm uninstall` leaves the PVCs behind. This is the
trial and small-install option; run the database you cannot lose somewhere that gets backed up, and point
`DATABASE_URL` at it instead. Resizing the PVC later means editing the PVC, not the StatefulSet, which rejects the
change.

## Email

Off by default. The platform then uses Django's dummy mail backend and `IDP_EMAIL_CONFIRMATION_REQUIRED=false`:
a new sign-up is active immediately rather than waiting for a confirmation link it would never receive.
Invitations and password-reset mails are dropped too, so add members from the dashboard and reset passwords
in the Django admin.

With `platform.email.enabled: true` the platform sends through Mailgun's EU API; add `MAILGUN_API_KEY` to the
platform Secret and set `platform.fromEmail` to an address on your Mailgun domain.

## Routing

One hostname serves everything. The dashboard takes `/`, the API every prefix below it:

| Path | Service |
|---|---|
| `/api`, `/ws`, `/static`, `/idp_admin`, `/.well-known/terraform.json` | `api` |
| `/api/registry` | `registry`, when enabled — Terraform addresses modules by the platform's own hostname, so the registry gets none of its own |
| `/` | `app` |

`ingress.*` renders an Ingress; `httpRoute.*` a Gateway API HTTPRoute for the same paths. Turn both off to bring
your own. OPA and the runners are reachable only inside the cluster.

The HTTPRoute sets `Strict-Transport-Security` on every rule (`httpRoute.hsts`), replacing the 60s header the API
sends: an ingress controller usually sends this itself, a Gateway does not. Empty it when TLS ends elsewhere.

## The runners

`executor` and `agent` are the same images as the [`infradots-runner`](../infradots-runner) chart, with their values
in the same places. Here they default to the API's in-cluster Service (`runners.idpUrl`), so runner traffic never
leaves the cluster. For runners in **another** cluster, install `infradots-runner` there against `externalUrl` —
that chart also carries the NetworkPolicy and the full model-provider matrix.

Each replica handles one job or run at a time. `executor.terminationGracePeriodSeconds` (default `3600`) lets a
running apply finish before the pod exits; set it longer than your longest apply.

## Values

| Value | Default | |
|---|---|---|
| `externalUrl` | — | **Required.** The URL this install is served on |
| `flavour` | `simple` | See *Flavours* |
| `license.existingSecret` / `.token` | — | The image gate's credentials (a `docker-registry` Secret, or the `idp_...` token) |
| `license.organization` | — | Your InfraDots organization's name: the registry username. Required with `license.token`. A rename invalidates its tokens |
| `platform.existingSecret` / `.secretData` | — | See *The platform Secret* |
| `platform.image.tag` | chart `appVersion` | The platform release of `api`, `worker` and `scheduler` |
| `platform.adminUrl` | `idp_admin/` | Where the Django admin is served |
| `platform.email.enabled` | `false` | Send mail through Mailgun. Off: no mail, and sign-ups are active at once |
| `postgresql.enabled` / `redis.enabled` | `false` | Run that datastore in the cluster. See *Datastores* |
| `postgresql.auth.password` / `redis.auth.password` | generated | Kept across upgrades. Alphanumeric: it goes into the URL unescaped |
| `postgresql.persistence.size` / `.storageClass` | `20Gi` / default class | Redis: `8Gi` |
| `platform.schedules` | 16 tasks | The periodic tasks the scheduler runs |
| `platform.extraEnv` / `.extraEnvFrom` | `[]` | Added to `api`, `worker` and `scheduler` |
| `api.migrations` | `true` | Run `migrate` before the API starts |
| `worker.agentCloudRunners` | `""` | Organizations whose agent runs go to the agent runners: `""`, `all`, or names |
| `<component>.replicaCount` | 1–2 | `scheduler` must stay at `1`: two fire every periodic task twice |
| `<component>.enabled` | from `flavour` | Override one component |
| `<component>.image.*`, `.resources`, `.extraEnv`, `.nodeSelector`, `.tolerations`, `.affinity`, `.podAnnotations`, `.podLabels`, `.priorityClassName` | | Usual pod settings |
| `runners.idpUrl` | the API's Service | Where the runners register |
| `agent.model.provider` / `.map` / `.existingSecret` | `anthropic` / `{}` / — | Your model account; see the runner chart |
| `ingress.*` / `httpRoute.*` | Ingress on | See *Routing* |
| `serviceAccount.annotations` | `{}` | Workload identity (IRSA, GKE, Azure) |
| `proxy.httpsProxy` / `.httpProxy` / `.noProxy` | — | Egress proxy for the runners |

`values.schema.json` rejects unknown top-level keys and bad values at install time.

Every pod runs as non-root with no privilege escalation, every Linux capability dropped, a `RuntimeDefault` seccomp
profile and no Kubernetes API token. The runners, the registry and OPA also run on a read-only root filesystem.

## Upgrades

```bash
helm repo update && helm -n infradots upgrade idp infradots/infradots-platform --reuse-values
```

The chart's `appVersion` is the platform release; the chart's own `version` changes for chart fixes too. The API's
init container migrates before the new code serves, so upgrades are in-place and one-way — **back up the database
first**. Runners are versioned separately and keep working across a platform upgrade; one that is too old is marked
**needs upgrade** on its pool.

## Not in this chart

PostgreSQL, Redis, an object store, an ingress controller, cert-manager, HorizontalPodAutoscalers,
PodDisruptionBudgets, NetworkPolicies and backups. Bring your cluster's own.

The Slack bot is not deployed either: it is a separate service with its own Slack app, and nothing here routes
`/slack`.
