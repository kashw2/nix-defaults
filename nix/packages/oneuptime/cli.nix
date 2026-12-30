{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.oneuptime-cli = pkgs.buildNpmPackage (finalAttrs: {
        pname = "oneuptime-cli";
        inherit (config.flake.lib.oneuptime pkgs) version src;

        __structuredAttrs = true;

        sourceRoot = "${finalAttrs.src.name}/packages/CLI";

        nodejs = pkgs.nodejs_26;

        npmDepsHash = "sha256-0fI/aZl+MqvrI07h1fdWWVfGob/S1hpyeCqv0FZ48rU=";

        nativeInstallCheckInputs = [ pkgs.versionCheckHook ];
        doInstallCheck = true;

        # unpackPhase only makes sourceRoot writable, and Common sits outside it.
        postPatch = ''
          chmod -R u+w ..
        '';

        # The build bundles the parts of Common the CLI uses, and CLI's own lockfile
        # does not carry Common's dependencies, so they have to be there.
        preBuild = ''
          (
            cd ../Common
            export npmDeps=${
              pkgs.fetchNpmDeps {
                name = "oneuptime-common-npm-deps-${finalAttrs.version}";
                src = "${finalAttrs.src}/packages/Common";
                hash = "sha256-/2s0V0M3FrIkxNQJMieJOYcbwjT3BGde8AZNKmQJXlk=";
              }
            }
            npmConfigHook
          )
        '';

        versionCheckProgramArg = "version";

        meta = (config.flake.lib.oneuptime pkgs).meta // {
          description = "Command-line interface for managing OneUptime resources";
          mainProgram = "oneuptime";
          platforms = pkgs.lib.platforms.all;
        };
      });
    };
}
