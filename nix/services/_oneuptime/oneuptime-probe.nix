{
  lib,
  config,
  ...
}:
{
  imports = [
    (import ./workspace.nix {
      defaultPort = 3874;
      command = "oneuptime --role probe";

      environment = name: {
        PROBE_KEY = "oneuptime-probe";
        PROBE_NAME = name;
      };
    })
  ];

  options.allowLoopbackMonitors = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Let Website, API and External Status Page monitors reach this machine's loopback addresses, which the probe otherwise always refuses. For local development only.";
  };

  config.extraEnvironment = lib.mkIf config.allowLoopbackMonitors {
    PROBE_ALLOW_LOOPBACK_MONITORS = "true";
  };
}
