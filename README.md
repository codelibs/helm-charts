# CodeLibs Helm Charts

[Helm](https://helm.sh/) charts for [CodeLibs](https://www.codelibs.org/) projects.

| Chart | Description |
|-------|-------------|
| [fess](charts/fess) | [Fess](https://fess.codelibs.org/), an open-source enterprise search server built on OpenSearch |

## Usage

Released charts are published as OCI artifacts:

```bash
helm install fess oci://ghcr.io/codelibs/charts/fess --version 0.1.1 --namespace fess --create-namespace
```

See the chart's README for the settings, and in particular for what to set before using it in production.

## Development

```bash
helm repo add opensearch https://opensearch-project.github.io/helm-charts/
helm dependency build charts/fess
helm lint --strict charts/fess
helm install fess charts/fess --namespace fess --create-namespace
```

## Releasing

1. Set `version` in `charts/<chart>/Chart.yaml` and the same version in the `helm install` commands of both READMEs (CI checks this), and merge it into `main`.

   For a new Fess version, also update `appVersion`, `opensearch.image.tag` in `values.yaml`, the OpenSearch chart version in `dependencies` (then run `helm dependency update charts/fess`), and the versions named in the READMEs.
2. Push the tag `<chart>-<version>`, e.g. `fess-0.1.0`. The release workflow publishes the chart and refuses to overwrite a published version.

## License

[Apache License 2.0](LICENSE)
