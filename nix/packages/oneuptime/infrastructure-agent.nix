{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-infrastructure-agent = pkgs.stdenvNoCC.mkDerivation {
        pname = "oneuptime-infrastructure-agent";
        inherit (upstream) version;

        __structuredAttrs = true;

        dontUnpack = true;

        # The one agent there is now reports the host's metrics unless told otherwise.
        installPhase = ''
          runHook preInstall

          install -d $out/bin
          ln -s ${self'.packages.oneuptime-rust}/bin/oneuptime-agent $out/bin/oneuptime-infrastructure-agent

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "Agent that reports host metrics to a OneUptime server";
          mainProgram = "oneuptime-infrastructure-agent";
        };
      };
    };
}
