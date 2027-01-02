# Upgrading

## fess chart 0.3.0

Themes installed from the admin UI are now kept on the Fess volume. Themes installed with an earlier chart version were in the container file system and are gone after the upgrade: install them again.

The volume is mounted on `/usr/share/fess/app/themes`. If `fess.extraVolumeMounts` mounts something on that path, remove it before the upgrade: Kubernetes rejects two mounts on one path.

## fess chart 0.2.0

`fess.heapSize` is now empty by default, so the Fess web application uses the heap of its image, 512m; earlier versions set 1g. To keep 1g, set `fess.heapSize: 1g`.

With `fess.existingSecret`, the named Secret has to exist. Earlier versions started the Pod without it, using the `admin` / `admin` login (when Fess was not exposed) and the public cipher key.

Check the Secret before `helm upgrade`, with the name you set in `fess.existingSecret`:

```bash
kubectl -n fess get secret fess-secrets
```

If it is missing, the new Pod waits for it, and Fess is unavailable until you create it. Give it the `cipher-key` that the release was first started with. If it never had one, leave that key out: secrets stored so far can no longer be decrypted with a new key.
