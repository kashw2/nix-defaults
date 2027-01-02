{
  self,
  inputs,
  config,
  ...
}:
{
  flake.processComposeModules.oneuptime =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    {
      imports = [
        (inputs.services-flake.lib.multiService ./_oneuptime/oneuptime-app.nix)
        (inputs.services-flake.lib.multiService ./_oneuptime/oneuptime-runner.nix)
        (inputs.services-flake.lib.multiService ./_oneuptime/oneuptime-probe.nix)
        ./_oneuptime/provisioning.nix
      ];

      services.clickhouse."database:clickhouse" = {
        initialDatabases = [ { name = "oneuptime"; } ];

        extraConfig = with config.services.clickhouse."database:clickhouse"; {
          interserver_http_port = 9009;
          interserver_http_host = "localhost";
          keeper_server = {
            tcp_port = 9181;
            server_id = 1;
            log_storage_path = "${dataDir}/clickhouse/coordination/log";
            snapshot_storage_path = "${dataDir}/clickhouse/coordination/snapshots";
            coordination_settings = {
              operation_timeout_ms = 10000;
              session_timeout_ms = 30000;
              raft_logs_level = "warning";
            };
            raft_configuration.server = {
              id = 1;
              hostname = "localhost";
              port = 9234;
            };
          };
          zookeeper.node = {
            host = "localhost";
            port = 9181;
          };
          distributed_ddl = {
            path = "/clickhouse/task_queue/ddl";
            replicas_path = "/clickhouse/task_queue/replicas";
          };
          macros = {
            shard = "01";
            replica = "replica-1";
            cluster = "oneuptime";
          };
          remote_servers.oneuptime.shard = {
            internal_replication = true;
            replica = {
              host = "localhost";
              inherit port;
            };
          };
        };
      };

      services.postgres."database:postgresql".initialDatabases = [ { name = "oneuptimedb"; } ];

      oneuptime.provisioning = {
        project.sources = [ ./_oneuptime/project.json ];

        telemetry-ingestion-key = {
          # Named here, as the default is only worked out while there is exactly one
          # project: a consumer adding its own must not leave the key without one.
          project = "Default";
          createOmit = [ "secretKey" ];
          settings = [
            {
              name = "Default";
              secretKey = {
                _type = "ObjectID";
                value = config.services.oneuptime-app."oneuptime:app".telemetryIngestionKey;
              };
            }
          ];
        };

        # The app gives the key named Default the value of the `apiKey` option.
        api-key = {
          project = lib.mkDefault "Default";
          settings = [
            {
              name = "Default";
              description = "Fixed key for local development";
              expiresAt = "2099-01-01T00:00:00.000Z";
            }
          ];
        };

        api-key-permission = {
          project = lib.mkDefault "Default";
          identifier = "apiKeyId";
          settings = [
            {
              apiKeyId."$ref" = {
                kind = "api-key";
                name = "Default";
              };
              permission = "ProjectOwner";
              isBlockPermission = false;
            }
          ];
        };
      };

      services.oneuptime-app."oneuptime:app" = with config.services.oneuptime-app."oneuptime:app"; {
        package = self.packages.${pkgs.stdenv.hostPlatform.system}.oneuptime-server;
        webPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.oneuptime-web;
        enable = true;

        admin = {
          name = "OneUptime Admin";
          email = "admin@oneuptime.local";
          password = "oneuptime-local-dev-admin";
        };

        extraEnvironment = {
          HOST = "${listenAddress}:${toString config.services.nginx."proxies:nginx".port}";
          HTTP_PROTOCOL = "http";

          ONEUPTIME_SECRET = "oneuptime-secret";
          ENCRYPTION_SECRET = "oneuptime-encryption";
          REGISTER_PROBE_KEY = "oneuptime-register-probe";
          GLOBAL_RUNNER_KEY = "oneuptime-global-runner";

          APP_PORT = toString port;
          SERVER_APP_HOSTNAME = listenAddress;

          DATABASE_HOST = config.services.postgres."database:postgresql".listen_addresses;
          DATABASE_PORT = toString config.services.postgres."database:postgresql".port;
          DATABASE_NAME = "oneuptimedb";
          DATABASE_USERNAME = config.services.postgres."database:postgresql".superuser;

          REDIS_HOST = "127.0.0.1";
          REDIS_PORT = toString config.services.redis."database:redis".port;

          CLICKHOUSE_HOST = "127.0.0.1";
          CLICKHOUSE_PORT = toString config.services.clickhouse."database:clickhouse".extraConfig.http_port;
          CLICKHOUSE_USER = "default";
          CLICKHOUSE_PASSWORD = "password";
          CLICKHOUSE_DATABASE = "oneuptime";
        }
        //
          lib.optionalAttrs
            (
              (config.services.alloy."telemetry:alloy".enable or false)
              || (config.services.openobserve."openobserve".enable or false)
            )
            {
              OPENTELEMETRY_EXPORTER_OTLP_ENDPOINT = lib.removeSuffix "/v1/traces" (self.lib.mkOtelEnv lib config.services)
              .OTEL_EXPORTER_OTLP_TRACES_ENDPOINT;
              OPENTELEMETRY_EXPORTER_OTLP_HEADERS =
                (self.lib.mkOtelEnv lib config.services).OTEL_EXPORTER_OTLP_HEADERS or "";
            };
      };

      services.oneuptime-runner."oneuptime:runner" =
        with config.services.oneuptime-app."oneuptime:app";
        with extraEnvironment;
        {
          enable = true;
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.oneuptime-server;
          oneuptimeUrl = "http://${listenAddress}:${toString port}";
          extraEnvironment = {
            # The id OneUptime gives the global runner it creates for GLOBAL_RUNNER_KEY.
            ONEUPTIME_RUNNER_ID = "00000000-0000-0000-0000-000000000002";
            ONEUPTIME_RUNNER_KEY = GLOBAL_RUNNER_KEY;
            ONEUPTIME_RUNNER_ENABLE_AI_COMMANDS = "false";
          };
        };

      services.oneuptime-probe."oneuptime:probe-1" =
        with config.services.oneuptime-app."oneuptime:app";
        with extraEnvironment;
        {
          enable = true;
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.oneuptime-server;
          oneuptimeUrl = "http://${listenAddress}:${toString port}";
          extraEnvironment.REGISTER_PROBE_KEY = REGISTER_PROBE_KEY;
        };

      services.nginx."proxies:nginx" = {
        port = 7849;
        eventsConfig = "worker_connections 16384;";

        # The app answers on every path of upstream's ingress, bar those rewritten here.
        httpConfig = ''
          map $http_upgrade $connection_upgrade {
            default upgrade;
            "" "";
          }

          server {
            listen 127.0.0.1:${toString config.services.nginx."proxies:nginx".port};
            client_max_body_size 50M;

            rewrite ^/(file|identity|notification|workers)(/.*)?$ /api/$1$2 break;
            rewrite ^/status-page-api/(.*)$ /api/status-page/$1 break;
            rewrite ^/status-page-(sso|oidc)-api/(.*)$ /api/identity/status-page-$1/$2 break;
            rewrite ^/status-page-identity-api/(.*)$ /api/identity/status-page/$1 break;
            rewrite ^/public-dashboard-api/(.*)$ /api/dashboard/$1 break;
            rewrite ^/heartbeat(/.*)?$ /incoming-request$1 break;
            rewrite ^/fluentd/logs(.*)$ /fluentd/v1/logs$1 break;
            rewrite ^/l/(.*)$ /api/short-link/redirect-to-shortlink/$1 break;
            rewrite ^/sitemap-(docs|reference)\.xml$ /$1/sitemap.xml break;

            location / {
              proxy_pass http://${config.services.oneuptime-app."oneuptime:app".listenAddress}:${
                toString config.services.oneuptime-app."oneuptime:app".port
              };
              proxy_http_version 1.1;
              proxy_buffering off;
              proxy_read_timeout 300s;
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header Upgrade $http_upgrade;
              proxy_set_header Connection $connection_upgrade;
            }
          }
        '';
      };

      settings.processes = {
        "proxies:nginx" = {
          depends_on."oneuptime:app".condition = "process_healthy";
          log_location = "${config.services.nginx."proxies:nginx".dataDir}/nginx.log";
        };

        "oneuptime:app" = {
          environment.RUN_DATABASE_MIGRATIONS_ON_BOOT = "false";
          log_location = "${config.services.oneuptime-app."oneuptime:app".dataDir}/app.log";
        };

        "oneuptime:runner" = {
          depends_on."oneuptime:app".condition = "process_healthy";
          log_location = "${config.services.oneuptime-runner."oneuptime:runner".dataDir}/runner.log";
        };

        "oneuptime:probe-1" = {
          depends_on."oneuptime:app".condition = "process_healthy";
          log_location = "${config.services.oneuptime-probe."oneuptime:probe-1".dataDir}/probe.log";
        };

        "oneuptime:app-migrate" = {
          depends_on = {
            "database:postgresql".condition = "process_healthy";
            "database:redis".condition = "process_healthy";
            # The init creates the oneuptime database, and only runs once
            # clickhouse is healthy, so waiting on clickhouse itself would still
            # race the CREATE DATABASE.
            "database:clickhouse-init".condition = "process_completed_successfully";
          };
        };

        # Traced, so that the log ends with the check that failed.
        "oneuptime:test" = with config.services.oneuptime-app."oneuptime:app"; {
          inherit namespace;
          command = pkgs.writeShellApplication {
            name = "oneuptime-test";
            runtimeInputs = [
              pkgs.curl
              pkgs.jq
            ];
            text = ''
              set -x
              url="http://127.0.0.1:${toString config.services.nginx."proxies:nginx".port}"

              post() {
                curl -sS -X POST "$url/$1" -H 'Content-Type: application/json' \
                  -H 'Accept: application/json, text/event-stream' --data "$2" "''${@:3}"
              }

              list() {
                post "api/$1/get-list" '{"query":{},"select":{"_id":true},"limit":1,"skip":0}' "''${@:2}"
              }

              curl -fsS "$url/status"
              curl -fsSL "$url/accounts" | grep -ci '<!doctype html'

              # OneUptime cannot write to a table whose replica is read-only.
              curl -fsS "http://${extraEnvironment.CLICKHOUSE_HOST}:${extraEnvironment.CLICKHOUSE_PORT}" \
                --user '${extraEnvironment.CLICKHOUSE_USER}:${extraEnvironment.CLICKHOUSE_PASSWORD}' \
                --data "SELECT count() > 0 AND countIf(is_readonly) = 0 FROM system.replicas WHERE database = '${extraEnvironment.CLICKHOUSE_DATABASE}'" \
                | grep -x 1

              list monitor -H 'apikey: ${apiKey}' | jq -e '.data | type == "array"'
            ''
            + lib.optionalString disableAuth ''

              list project | jq -e '.data | length == 1'
              list user | jq -e '.data | length == 1'
              list project -H 'apikey: unknown' | jq -e '.data | length == 1'
              list project -H 'Origin: http://localhost:5173' | jq -e '.data | length == 1'

              # Needs the permissions a sign-in loads, which listing records does not.
              post api/data-observability/checks/apply '{"manifest":"checks: []","isDryRun":true}' \
                | jq -e 'tostring | test("not authorized|Authenticated") | not'

              # Another website, and one whose name was pointed at this machine.
              list project -H 'Origin: https://example.com' | jq -e 'has("data") | not'
              list project -H 'Host: example.com' | jq -e 'has("data") | not'

              post api/identity/auto-login '{}' -H "Origin: $url" -H 'Sec-Fetch-Site: same-origin' | jq -e 'has("_id")'
              post api/identity/auto-login '{}' -H 'Origin: https://example.com' | jq -e 'has("_id") | not'

              post mcp '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_monitors","arguments":{}}}' \
                | sed 's/^data: //' | jq -eR 'fromjson? | .result | has("content") and (.isError != true)'
            '';
          };
          depends_on = {
            "oneuptime:provisioning".condition = "process_completed_successfully";
            "proxies:nginx".condition = "process_healthy";
          };
        };
      };
    };

  perSystem =
    { pkgs, ... }:
    {
      process-compose.oneuptime.imports = [
        inputs.services-flake.processComposeModules.default
        config.flake.processComposeModules.database
        config.flake.processComposeModules.proxies
        config.flake.processComposeModules.oneuptime
        {
          oneuptime.provisioning = {
            monitor.sources = [ ./_oneuptime/monitor.json ];
            dashboard.sources = [ ./_oneuptime/dashboard.json ];
          };

          settings.processes."oneuptime:monitor-probe-test" = {
            command = pkgs.writeShellApplication {
              name = "oneuptime-monitor-probe-test";
              runtimeInputs = [
                pkgs.curl
                pkgs.jq
              ];
              text = ''
                curl -fsS -X POST http://127.0.0.1:7849/api/monitor-probe/get-list \
                  -H 'Content-Type: application/json' \
                  --data '{"query":{},"select":{"_id":true},"limit":1,"skip":0}' \
                  | jq -e '.data | length == 1'
              '';
            };
            depends_on = {
              "oneuptime:provisioning".condition = "process_completed_successfully";
              "proxies:nginx".condition = "process_healthy";
            };
          };
        }
        ./_test.nix
      ];
    };
}
