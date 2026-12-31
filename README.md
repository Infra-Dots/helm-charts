# InfraDots Helm charts

```bash
helm repo add infradots https://infra-dots.github.io/helm-charts
helm repo update
```

| Chart | |
|---|---|
| [`infradots-runner`](charts/infradots-runner) | Run InfraDots in your own cluster. The agent runner reviews and implements infrastructure changes with your own model account; the executor runs Terraform/OpenTofu/Terragrunt. |
| [`infradots-platform`](charts/infradots-platform) | Run the whole platform in your own cluster: API, dashboard, workers, runners, module registry and policy engine, in flavours from `simple` to `full`. Enterprise plan only. |

Docs: [infradots.com/docs/self-hosted-runners](https://infradots.com/docs/self-hosted-runners)

## Contributing

Each chart lives in `charts/<name>`. Bump its `version` in `Chart.yaml` with every change. Pull requests are linted,
schema-checked and installed on a kind cluster (`.github/workflows/lint-test.yaml`). A merge to `main` releases every
new chart version to the repository above.

Locally:
```bash
ct lint --config ct.yaml --all
helm template t charts/infradots-runner -f charts/infradots-runner/examples/with-executor.yaml
helm template t charts/infradots-platform -f charts/infradots-platform/examples/trial.yaml
```

## License

[Apache-2.0](LICENSE). The license covers the charts; the runner images are distributed separately.
