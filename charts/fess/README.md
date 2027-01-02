# Fess Helm Chart

Deploys [Fess](https://fess.codelibs.org/) 15.10 on Kubernetes, with a single-node OpenSearch by default.

## Requirements

- Kubernetes 1.25 or later and Helm 3.8 or later
- A default StorageClass, or `persistence.storageClass` and `opensearch.persistence.storageClass`
- About 4 GiB of free memory for the two pods; 6 GiB or more is recommended for crawling files
- A namespace that allows containers running as root: the Fess entrypoint needs it (a `restricted` Pod Security level rejects the chart)
- `vm.max_map_count` of 262144 or more on the nodes. By default a **privileged** init container sets it; if your cluster does not allow that, configure the nodes yourself and set `opensearch.sysctlInit.enabled=false`

## Install

```bash
helm install fess oci://ghcr.io/codelibs/charts/fess --version 0.2.0 --namespace fess --create-namespace
kubectl -n fess rollout status deployment/fess --timeout=15m
kubectl -n fess port-forward service/fess 8080:8080
```

Open http://localhost:8080/ to search and http://localhost:8080/admin to administer. The first login is `admin` / `admin`, and Fess asks you to change the password.

## Before using it in production

Set the initial admin password and the cipher key **before the first start**. Put them in a Secret:

```bash
kubectl create namespace fess
kubectl -n fess create secret generic fess-secrets \
  --from-literal=admin-password="$(openssl rand -base64 18)" \
  --from-literal=cipher-key="$(openssl rand -hex 16)"
```

and name it in your values file:

```yaml
fess:
  existingSecret: fess-secrets
```

The Pod does not start until the Secret exists. A key that is missing from it, or under another name, is ignored, except `admin-password` while Fess is exposed.

`fess.adminPassword` and `fess.cipherKey` take the same two values directly. They are strings: quote them in a values file, or use `--set-string`.

- The admin password applies only when Fess creates its user index. Changing it later has no effect; change the password in the admin UI.
- The cipher key (16, 24 or 32 bytes) encrypts stored secrets. Without it Fess uses the key shipped in its distribution, which is public. Keep it safe and do not change it: secrets already stored could no longer be decrypted.

The chart refuses to expose Fess (ingress, `NodePort`, `LoadBalancer`) while neither `fess.adminPassword` nor `fess.existingSecret` is set.

### Volume size

The search index is on the volume of the bundled OpenSearch, 8 GiB by default. Set `opensearch.persistence.size` before the first install: `helm upgrade` fails if you change it later, because Kubernetes does not allow changing the volume claim template of a StatefulSet. To grow the volume afterwards, expand its PersistentVolumeClaim (the StorageClass has to allow expansion) and leave the value as it was.

### Backup

The chart takes no backups, and the bundled OpenSearch is a single node.

- **Settings:** the admin UI (System Info > Backup) downloads the crawl and other settings, users, `system.properties` and logs. Upload the `.bulk` files on the same page to restore the settings and users; the logs cannot be uploaded. In Fess 15.10.0, an uploaded `system.properties` is applied but not written to its file, so a restart discards it. The indexed documents are not included; crawl again to restore them.
- **Everything:** stop both pods, take a snapshot of the two volumes with the tool of your storage, then start them again:

  ```bash
  kubectl -n fess scale deployment/fess --replicas=0
  kubectl -n fess scale statefulset/fess-search-master --replicas=0
  # snapshot the volumes
  kubectl -n fess scale statefulset/fess-search-master --replicas=1
  kubectl -n fess scale deployment/fess --replicas=1
  ```

Keep the cipher key with the backup.

### Time zone

Fess runs in UTC, so the times of scheduled jobs are UTC. To use another time zone:

```yaml
fess:
  extraEnv:
    - name: TZ
      value: Asia/Tokyo
```

### Security context

`podSecurityContext` applies to the Fess pod, `securityContext` to the `fess` container and `initSecurityContext` to its init containers. All three are empty by default. The OpenSearch pod has its own settings under `opensearch`.

Chart 0.1.0 does not have these values and ignores them without an error. With Fess 15.10.0 (the default and the `-noble` image), installing, signing in, installing a plugin and restarting work with these settings:

```yaml
podSecurityContext:
  seccompProfile:
    type: RuntimeDefault
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]
    add: [CHOWN, DAC_OVERRIDE, KILL, SETGID, SETUID]
initSecurityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]
    add: [CHOWN, DAC_OVERRIDE]
```

The image starts as root and then runs Fess as the `fess` user, which limits what you can restrict in the `fess` container (tested with the default image):

- Without `SETUID` and `SETGID`, Fess does not start.
- Without `CHOWN`, Fess cannot write its log files, and without `DAC_OVERRIDE`, the plugins in `fess.plugins` are not installed. The pod becomes ready in both cases.
- Without `KILL`, Fess cannot be stopped cleanly: the pod is killed after `terminationGracePeriodSeconds`.
- `runAsNonRoot: true` and another `runAsUser` stop the pod from starting. So does `runAsNonRoot: true` in `podSecurityContext` or `initSecurityContext`, because `init-volume` runs as root.
- With `readOnlyRootFilesystem: true`, the pod becomes ready, but Fess cannot write its log files or install plugins.

### Ingress

```yaml
ingress:
  enabled: true
  className: nginx
  hosts:
    - host: fess.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: fess-tls
      hosts:
        - fess.example.com
fess:
  existingSecret: fess-secrets
  extraEnv:
    # Behind a TLS-terminating proxy, mark the session cookie Secure and name the public origin.
    - name: FESS_CONFIG_SESSION_COOKIE_SECURE
      value: "true"
    - name: FESS_CONFIG_THEME_API_CSRF_SERVER_ORIGINS
      value: "https://fess.example.com"
```

ingress-nginx rejects requests over 1 MiB by default, which stops larger uploads in the admin UI, such as backup files and themes. Raise `nginx.ingress.kubernetes.io/proxy-body-size` in `ingress.annotations`.

Behind an ingress controller, Fess sees every client at the controller's address, so login attempts are counted together: too many failed logins from one client lock out everyone for 15 minutes. List the controller as a trusted proxy under `fess.extraEnv`, so that Fess counts by the client address the controller forwards:

```yaml
    # Replace 10.244.0.10 with the address of your ingress controller Pod; list every Pod if there are several.
    - name: FESS_CONFIG_RATE_LIMIT_TRUSTED_PROXIES
      value: "127.0.0.1,::1,10.244.0.10"
```

Fess accepts single IP addresses only, not CIDR ranges, and a controller Pod can get a new address when it is recreated. The first time Fess ignores a forwarded header, it logs a warning that names the address of the proxy.

## The bundled OpenSearch

It is one node of the [official OpenSearch chart](https://github.com/opensearch-project/helm-charts) running [`ghcr.io/codelibs/fess-opensearch`](https://github.com/codelibs/docker-fess), **with the security plugin disabled**: anything that can reach port 9200 can read and change all data. Do not expose it. The chart adds a NetworkPolicy that admits only the Fess and OpenSearch pods; it works only if your cluster's network plugin enforces NetworkPolicy.

A single node has no redundancy. Take snapshots or back up its volume, or use an OpenSearch cluster you operate yourself.

Values of the OpenSearch chart can be set under `opensearch`, for example:

```yaml
opensearch:
  opensearchJavaOpts: "-Xms4g -Xmx4g"
  resources:
    requests:
      memory: 8Gi
  persistence:
    size: 100Gi
```

## Using an external OpenSearch

```yaml
opensearch:
  enabled: false
searchEngine:
  url: https://opensearch.example.com:9200
  username: fess
  existingSecret: search-engine-credentials   # key "password"
```

Fess exits and is restarted while it cannot reach the cluster. For a certificate signed by a private CA, mount it with `fess.extraVolumes` and `fess.extraVolumeMounts` and point Fess's `search_engine.http.ssl.certificate_authorities` setting at it, e.g. through `FESS_CONFIG_SEARCH_ENGINE_HTTP_SSL_CERTIFICATE_AUTHORITIES`.

The OpenSearch needs the Fess plugins (the ones in the `fess-opensearch` image), and `searchEngine.dictionaryPath` has to equal its `configsync.config_path`.

Without the Fess plugins, set `searchEngine.type` to `vanilla` (or `aws` for Amazon OpenSearch Service). The cluster still needs the analysis plugins and k-NN, and you lose the dictionary administration, near-duplicate detection and result collapsing. See [`compose/vanilla`](https://github.com/codelibs/docker-fess/tree/main/compose/vanilla) for an example.

## Thumbnails

The default image has no tools to make thumbnails of images, PDF and Office files, so among crawled documents only HTML pages can get one. For the others, use the Ubuntu-based image of the same Fess version, which is larger:

```yaml
image:
  tag: "15.10.0-noble"
```

This tag replaces the chart's default, so change it when you move to a newer Fess. To show thumbnails in search results, also enable "Show Thumbnail" in the admin UI (System > General).

## What is kept

| Data | Where | Survives a pod restart |
|------|-------|------------------------|
| Indexed documents, crawl settings, users, search and crawl logs | OpenSearch volume | yes |
| Settings saved in the admin UI (General, etc.), thumbnails | Fess volume (`persistence`) | yes |
| Themes installed from the admin UI (chart 0.3.0 or later) | Fess volume (`persistence`) | yes |
| Plugins installed from the admin UI | container file system | **no** |
| Log files (System Info > Log Files) | container file system | **no** |

List plugins in `fess.plugins` so that they are installed at every start. A plugin that fails to download is only logged. The main log files are also written to `kubectl logs`.

Since chart 0.3.0, the chart mounts the Fess volume on `/usr/share/fess/app/themes` and copies the themes of the image to it at every start, so they follow the image. A theme you installed stays as it is: after moving to a new Fess version, install the theme version that matches it.

Fess runs as a single instance; the chart has no replica setting.

## Upgrade and uninstall

Changes to this chart that need action are listed in [UPGRADING.md](https://github.com/codelibs/helm-charts/blob/main/UPGRADING.md).

Read the [Fess upgrade notes](https://github.com/codelibs/fess/blob/main/UPGRADING.md) and the [notes for the container image](https://github.com/codelibs/docker-fess/blob/main/UPGRADING.md), and back up OpenSearch before moving to a new Fess version. A plugin is built for one Fess version, so change the versions in `fess.plugins` together with the image.

`helm uninstall fess -n fess` removes the Fess volume. The volume of the OpenSearch StatefulSet stays; delete its PersistentVolumeClaim to remove the data.

If you install again while that volume exists, Fess uses the data in it: the previous `admin` password stays in effect and a new `fess.adminPassword` is ignored. Set the same cipher key as before, or stored secrets can no longer be decrypted. Settings saved under System > General and the themes you installed were on the Fess volume: enter the settings and install the themes again.

## A second release

The OpenSearch Service has a fixed name, so install one release per namespace.

## Main values

| Key | Default | Description |
|-----|---------|-------------|
| `fess.heapSize` | `""` | Heap of the Fess web application; empty keeps the image default (512m). Crawler jobs use additional memory |
| `fess.adminPassword` | `""` | Initial `admin` password |
| `fess.cipherKey` | `""` | Encryption key for stored secrets |
| `fess.existingSecret` | `""` | Secret with `admin-password` and/or `cipher-key`; `admin-password` is required when Fess is exposed |
| `fess.plugins` | `[]` | Plugins to install at startup (`name:version`) |
| `fess.javaOpts` | `""` | Extra JVM options |
| `fess.extraEnv`, `fess.extraEnvFrom` | `[]` | Extra environment variables, e.g. `FESS_CONFIG_*` |
| `persistence.enabled`, `persistence.size` | `true`, `5Gi` | Fess volume |
| `ingress.enabled` | `false` | Create an Ingress |
| `resources` | requests `500m` / `2Gi` | Fess pod resources |
| `podSecurityContext`, `securityContext`, `initSecurityContext` | `{}` | [Security context](#security-context) of the Fess pod, container and init containers |
| `networkPolicy.enabled` | `true` | Restrict access to the bundled OpenSearch |
| `opensearch.enabled` | `true` | Deploy the bundled OpenSearch |

See [values.yaml](values.yaml) for all of them.
