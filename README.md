# ssh-config-build

Compose an ssh config from ordered host fragments.

```sh
./bin/ssh-config-build --list
```

Fragments live in `config/fragments/` and the include order is declared in
`config/fragments.json`.
