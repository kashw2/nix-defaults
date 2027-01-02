import ./workspace.nix {
  defaultPort = 3876;
  command = "oneuptime-runner";
  environment = _: {
    ONEUPTIME_RUNNER_ENABLE_CODE_FIXES = "false";
  };
}
