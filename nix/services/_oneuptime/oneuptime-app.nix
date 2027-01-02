{
  lib,
  name,
  config,
  ...
}:
{
  options = {
    package = lib.mkOption {
      type = lib.types.package;
      description = "Package to run.";
    };

    webPackage = lib.mkOption {
      type = lib.types.package;
      description = "Package with the files the app serves.";
    };

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address the app is reached on.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3002;
      description = "Port the HTTP server listens on.";
    };

    admin = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      description = "Admin account provisioned at startup.";
    };

    telemetryIngestionKey = lib.mkOption {
      type = lib.types.str;
      default = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
      readOnly = true;
      description = "Key other services send OpenTelemetry data in with. Provisioned with the app, to reference rather than set.";
    };

    apiKey = lib.mkOption {
      type = lib.types.str;
      default = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
      readOnly = true;
      description = "Key the OneUptime API takes in the `apikey` header, with full access to its project. Provisioned with the app, to reference rather than set. For local development only.";
    };

    disableAuth = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Need no login or key from this machine. For local development only.";
    };

    allowLoopbackDatabases = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Let Data Observability connect to databases on this machine's loopback addresses, which the app otherwise always refuses. For local development only.";
    };

    extraEnvironment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "Extra environment variables, merged last.";
    };
  };

  config.outputs.settings.processes = {
    "${name}-migrate" = {
      # It also creates the admin, on a server without accounts.
      environment = {
        ONEUPTIME_FIRST_ADMIN_NAME = config.admin.name;
        ONEUPTIME_FIRST_ADMIN_EMAIL = config.admin.email;
        ONEUPTIME_FIRST_ADMIN_PASSWORD = config.admin.password;
      }
      // config.extraEnvironment;

      command = "${lib.getExe config.package} migrate";

      availability.restart = "exit_on_failure";
    };

    "${name}" = {
      environment = {
        PORT = toString config.port;
        ONEUPTIME_FILES_ROOT = "${config.webPackage}";
        ONEUPTIME_DEFAULT_API_KEY = config.apiKey;
        # Telemetry ClickHouse has yet to store. Its default is one directory in /tmp, where
        # another stack on this machine takes over what a stopped one left.
        TELEMETRY_WAL_DIR = "${config.dataDir}/telemetry-wal";
      }
      // lib.optionalAttrs config.disableAuth {
        ONEUPTIME_DEFAULT_INGESTION_KEY = config.telemetryIngestionKey;
        ONEUPTIME_AUTO_LOGIN_EMAIL = config.admin.email;
        ONEUPTIME_ALLOW_LOCAL_ACCESS = "true";
      }
      // lib.optionalAttrs config.allowLoopbackDatabases {
        DATA_OBSERVABILITY_ALLOW_LOOPBACK_DATABASES = "true";
      }
      // config.extraEnvironment;

      command = lib.getExe config.package;

      depends_on."${name}-migrate".condition = "process_completed_successfully";

      readiness_probe = {
        http_get = {
          host = config.listenAddress;
          inherit (config) port;
          path = "/status/ready";
        };
        initial_delay_seconds = 10;
        period_seconds = 5;
        timeout_seconds = 5;
        success_threshold = 1;
        failure_threshold = 60;
      };

      availability = {
        restart = "on_failure";
        max_restarts = 3;
      };
    };
  };
}
