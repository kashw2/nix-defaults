{
  config,
  pkgs,
  lib,
  ...
}:
{
  options.oneuptime.provisioning = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, ... }:
        {
          options = {
            sources = lib.mkOption {
              type = lib.types.listOf lib.types.path;
              default = [ ];
              description = "JSON files, one record each.";
            };

            settings = lib.mkOption {
              type = lib.types.listOf (lib.types.attrsOf (pkgs.formats.json { }).type);
              default = [ ];
              description = "Records written inline, one attrset each, added to those from `sources`.";
            };

            project = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default =
                if
                  name == "project"
                  ||
                    (
                      builtins.length (config.oneuptime.provisioning.project.sources or [ ])
                      + builtins.length (config.oneuptime.provisioning.project.settings or [ ])
                    ) != 1
                then
                  null
                else if (config.oneuptime.provisioning.project.settings or [ ]) != [ ] then
                  (builtins.head config.oneuptime.provisioning.project.settings).name
                else
                  (builtins.fromJSON (
                    builtins.readFile (builtins.head config.oneuptime.provisioning.project.sources)
                  )).name;
              description = "Project these records belong to. Defaults to the one declared under `project`, null when there is not exactly one.";
            };

            identifier = lib.mkOption {
              type = lib.types.str;
              default = "name";
              description = "Field records are looked up by, to create or update.";
            };

            createOmit = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Fields the API refuses on create, held back and written by the update that follows it.";
            };

            writeOnly = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Fields the API takes but never returns, such as a connection string: never read back, and written again on every run.";
            };
          };
        }
      )
    );
    default = { };
    description = ''
      Records to provision, keyed by API path segment: `dashboard` POSTs to
      /api/dashboard. Records come from `settings` written inline, from
      `sources` read as JSON files, or both. A `{"$ref": {"kind": _, "name": _}}`
      anywhere in a record becomes that record's id, and waits for it, so kinds
      need no order.
    '';
    example = {
      project.settings = [ { name = "Default"; } ];
      monitor = {
        project = "Default";
        settings = [
          {
            name = "API";
            monitorType = "Website";
          }
        ];
      };
      dashboard = {
        project = "Default";
        sources = [ ./dashboard.json ];
      };
    };
  };

  config.settings.processes."oneuptime:provisioning" =
    lib.mkIf (config.oneuptime.provisioning != { })
      (
        with config.services.oneuptime-app."oneuptime:app";
        {
          inherit namespace;

          command = "${pkgs.python3Minimal}/bin/python3 -I ${./provisioner.py}";

          environment = {
            ONEUPTIME_URL = "http://${listenAddress}:${toString port}";
            ONEUPTIME_ADMIN_EMAIL = admin.email;
            ONEUPTIME_ADMIN_PASSWORD = admin.password;
            ONEUPTIME_PROVISIONING_MANIFEST = "${(pkgs.formats.json { }).generate "oneuptime-provisioning.json"
              (
                lib.mapAttrs (_: entry: {
                  inherit (entry)
                    project
                    identifier
                    createOmit
                    writeOnly
                    ;
                  records = map lib.importJSON entry.sources ++ entry.settings;
                }) config.oneuptime.provisioning
              )
            }";
          };

          # A new monitor gets the probes that have registered by then.
          depends_on =
            lib.genAttrs
              (
                [ "oneuptime:app" ]
                ++ lib.attrNames (lib.filterAttrs (_: probe: probe.enable) config.services.oneuptime-probe)
              )
              (_: {
                condition = "process_healthy";
              });

          availability.restart = "exit_on_failure";
        }
      );
}
