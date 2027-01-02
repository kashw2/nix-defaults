# What the packages share.
pkgs: rec {
  version = "19.2.0";

  # Each patch is off until its variable is set, but for the two that only fix names and
  # edges missing from the dashboard (rum-*):
  # - local-access: ONEUPTIME_ALLOW_LOCAL_ACCESS, ONEUPTIME_AUTO_LOGIN_EMAIL,
  #   ONEUPTIME_DEFAULT_API_KEY and ONEUPTIME_DEFAULT_INGESTION_KEY
  # - loopback-databases: DATA_OBSERVABILITY_ALLOW_LOOPBACK_DATABASES
  # - loopback-monitors: PROBE_ALLOW_LOOPBACK_MONITORS
  src = pkgs.applyPatches {
    name = "oneuptime-${version}";
    src = pkgs.fetchFromGitHub {
      owner = "OneUptime";
      repo = "oneuptime";
      tag = version;
      hash = "sha256-ldSg4cB5NpE1qJr8ESP5rFH2l+lOALk/dJEbnn5LVpo=";
    };
    patches = pkgs.lib.filesystem.listFilesRecursive ./patches;
  };

  meta = {
    description = "Open-source observability and incident management platform";
    homepage = "https://oneuptime.com";
    changelog = "https://github.com/OneUptime/oneuptime/releases/tag/${version}";
    license = pkgs.lib.licenses.asl20;
    platforms = pkgs.lib.platforms.linux;
  };
}
