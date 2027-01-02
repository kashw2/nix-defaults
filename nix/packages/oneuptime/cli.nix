{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-cli = pkgs.stdenvNoCC.mkDerivation {
        pname = "oneuptime-cli";
        inherit (upstream) version;

        __structuredAttrs = true;

        dontUnpack = true;

        # Not the server's own `oneuptime`, which is a different program.
        installPhase = ''
          runHook preInstall

          install -d $out/bin
          ln -s ${self'.packages.oneuptime-rust}/bin/oneuptime-cli $out/bin/oneuptime

          runHook postInstall
        '';

        nativeInstallCheckInputs = [ pkgs.versionCheckHook ];
        doInstallCheck = true;
        versionCheckProgramArg = "--version";

        meta = upstream.meta // {
          description = "Command-line interface for managing OneUptime resources";
          mainProgram = "oneuptime";
        };
      };
    };
}
