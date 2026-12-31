# Upgrading

## fess chart 0.2.0

With `fess.existingSecret`, the named Secret has to exist. Earlier versions started the Pod without it, using the `admin` / `admin` login (when Fess was not exposed) and the public cipher key.

Check the Secret before `helm upgrade`, with the name you set in `fess.existingSecret`:

```bash
kubectl -n fess get secret fess-secrets
```

If it is missing, the new Pod waits for it, and Fess is unavailable until you create it. Give it the `cipher-key` that the release was first started with. If it never had one, leave that key out: secrets stored so far can no longer be decrypted with a new key.
