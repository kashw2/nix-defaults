# nix-defaults

Opinionated Nix defaults for software projects: development shells, formatting and git hooks, and local service stacks you can start with one command. It is a [flake-parts](https://flake.parts) flake, so you can use it directly or import the pieces you want.

## Quick start

You need Nix with the `nix-command` and `flakes` features enabled.

Start a new project from the template:

```sh
git init my-project && cd my-project
nix flake init -t github:kashw2/nix-defaults
git add .
nix develop
nix run .#services
```

The template gives you a Node.js shell, `nix fmt`, git hooks and local databases. Edit `flake.nix` to change any of them.

Or use a shell or service stack without a project:

```sh
nix develop github:kashw2/nix-defaults#nodejs
nix run github:kashw2/nix-defaults#database
```

## Development shells

Open one with `nix develop github:kashw2/nix-defaults#<name>`.

| Shell | Contents |
| --- | --- |
| `base` | git and the latest Nix |
| `git-hooks` | Only the git hooks |
| `nodejs` | Node.js |
| `csharp` | .NET SDK and runtime |
| `golang` | Go, plus `base` |
| `ansible` | Ansible |
| `terraform` | Terraform (unfree) |
| `angular` | `nodejs`, plus Prettier |
| `frontend` | `nodejs` |
| `backend` | `nodejs` and `csharp` |
| `devops` | `ansible` and `terraform`, plus Docker, Syft, Grype, Dive, and the AWS and Azure CLIs (unfree) |
| `default` | Everything above (unfree) |

`language-default`, `framework-default` and `discipline-default` each combine the shells in one directory of `nix/devShells`. The language and discipline ones are unfree too.

Terraform is unfree, so shells that include it need:

```sh
NIXPKGS_ALLOW_UNFREE=1 nix develop --impure github:kashw2/nix-defaults#terraform
```

Every shell installs this repo's git hooks into the repository you open it in.

## Service stacks

Start one with `nix run github:kashw2/nix-defaults#<name>`. Data is kept in `./data`, so run it from your project's root.

| Stack | Services and default ports |
| --- | --- |
| `database` | PostgreSQL 5432, Redis 6379, ClickHouse 9000 (HTTP 8123) |
| `storage` | SeaweedFS S3 8333, filer 8888, master 9333 |
| `lgtp` | Loki 3100, Grafana 3000, Tempo 3200 (OTLP 4318), Prometheus 9090 |
| `openobserve` | OpenObserve 5080 |
| `telemetry` | Alloy 12345 (OTLP gRPC 4327, HTTP 4328), Pyroscope 4040, Grafana 3000 |
| `oneuptime` | OneUptime 7849 (app 3002), plus the `database` services. Linux only |
| `default` | All of the above. Linux only |

Alloy only forwards telemetry to backends in the same configuration, so combine `telemetry` with `lgtp`, `openobserve` or `oneuptime`.

> [!WARNING]
> The stacks use fixed, public credentials, and OneUptime signs local browsers in as its admin. They are for local development only. Never expose them to a network or reuse them in a deployment.

## Using it in your flake

### Flake modules

Import these into a flake-parts flake from `nix-defaults.flakeModules`:

| Module | Provides |
| --- | --- |
| `treefmt` | `nix fmt` and a formatting check |
| `git-hooks` | Pre-commit hooks and a `git-hooks` shell that installs them. Needs `treefmt` |
| `processComposeModules` | The `flake.processComposeModules` option, for exporting your own service modules |

### Service modules

`nix-defaults.processComposeModules` has `database`, `storage`, `lgtp`, `openobserve`, `telemetry`, `proxies` (nginx) and `oneuptime`. Combine them with [services-flake](https://github.com/juspay/services-flake), as the template does:

```nix
process-compose.services.imports = [
  inputs.services-flake.processComposeModules.default
  nix-defaults.processComposeModules.database
  nix-defaults.processComposeModules.storage
  { seaweedfs.buckets = [ "uploads" ]; }
];
```

`oneuptime` also needs `database` and `proxies`.

### Environment helpers

Both take `lib` and the services of a process-compose configuration, and return an empty set when no matching service is enabled.

- `mkOtelEnv lib services` returns the `OTEL_EXPORTER_OTLP_*` variables. It picks the first enabled of Alloy, OpenObserve, OneUptime, then the `lgtp` services.
- `mkS3Env lib services buckets` returns an attribute set keyed by bucket name, each holding `S3_ENDPOINT`, `S3_REGION`, `S3_BUCKET`, `S3_PUBLIC_URL`, `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`.

With the services above:

```nix
perSystem = { config, pkgs, ... }: {
  devShells.api = pkgs.mkShell {
    env =
      nix-defaults.lib.mkOtelEnv pkgs.lib config.process-compose.services.services
      // (nix-defaults.lib.mkS3Env pkgs.lib config.process-compose.services.services [ "uploads" ]).uploads;
  };
};
```

## Working on this repo

```sh
nix develop .#base                                  # shell with the git hooks
nix fmt                                             # format everything
NIXPKGS_ALLOW_UNFREE=1 nix flake check --impure     # formatting, hooks and service tests
nix run .#test                                      # test the default stack outside the Nix sandbox
nix run .#oneuptime-test                            # test the OneUptime stack the same way
```

`nix flake check` builds OneUptime from source, so the first run is slow. Commits follow [Conventional Commits](https://www.conventionalcommits.org).

## License

[GPL-3.0](LICENSE)
