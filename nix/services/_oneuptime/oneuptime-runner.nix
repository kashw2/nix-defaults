import ./workspace.nix {
  defaultPort = 3876;

  environment = _: {
    ONEUPTIME_RUNNER_ENABLE_CODE_FIXES = "false";
  };
}
