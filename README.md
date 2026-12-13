# ssh-config-build

Compose one `~/.ssh/config` from small, ordered host fragments. The include
order lives in a JSON manifest; the builder checks every path, merges the
fragments, and writes a file whose header says it is generated.

## Quick start

```sh
./bin/ssh-config-build --list
./bin/ssh-config-build --out "$HOME/.ssh/config"
```

`--list` prints one line per fragment and marks any that are missing.
Composing to stdout lets you read the result before replacing the real file:

```
$ ./bin/ssh-config-build | head -n 7
# composed by ssh-config-build - edit the fragments, not this file
# fragments: 2

# ---- fragments/00-base.conf ----
Host *
    ServerAliveInterval 45
    AddKeysToAgent yes
```

## How it works

1. `lib/merge.sh` pulls the `include_order` array out of the manifest.
2. Each entry must be relative, free of `..`, and use safe characters.
3. Fragments are concatenated in order, each under its own banner line.
4. Duplicate `Host` patterns are reported on stderr.
5. Output goes to a temp file and is moved into place, so a failed run never
   leaves a half-written config behind.

## Manifest

`config/fragments.json` stays deliberately flat: valid JSON, but only the
array matters to the builder.

```json
{
  "version": 1,
  "include_order": [
    "fragments/00-base.conf",
    "fragments/10-work.conf"
  ]
}
```

## Options

| flag | default | meaning |
| --- | --- | --- |
| `--config PATH` | `config/fragments.json` | manifest holding the include order |
| `--root PATH` | `config` | directory fragment paths are relative to |
| `--out PATH` | `-` | destination file; `-` prints to stdout |
| `--list` | off | print the include order and exit |
| `--strict` | off | duplicate `Host` patterns become an error |

Exit codes: `0` composed, `2` bad arguments or unreadable fragment, `3` strict
conflict. With `--strict` the run stops before the output file is replaced, so
the previous config stays in place.

Both `--config` and `--root` also work against a checkout of another project,
which is exactly what the test suite does with its temp fixtures.

## Adding a host

Drop a file under `config/fragments/` and place it in `include_order` where it
should be read:

```sh
cat > config/fragments/20-lab.conf <<'CONF'
Host lab-gw
    HostName 10.20.0.5
    User operator
CONF
./bin/ssh-config-build --list
```

## Tests

```sh
./tests/run-tests.sh
```

The suite builds throwaway manifests in a temp directory and covers merge
order, missing fragments, traversal attempts, and the strict exit code.

## Limitations

- Only the flat `include_order` array is understood, not general JSON.
- Comments and blank lines inside fragments are copied through untouched.
- Nothing is validated against `sshd`; use `ssh -G <host>` to inspect the
  effective configuration.
