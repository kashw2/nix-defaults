{
  description = "A project using nix-defaults";

  inputs = {
    nix-defaults.url = "github:kashw2/nix-defaults";
    nixpkgs.follows = "nix-defaults/nixpkgs";
    flake-parts.follows = "nix-defaults/flake-parts";
    process-compose-flake.follows = "nix-defaults/process-compose-flake";
    services-flake.follows = "nix-defaults/services-flake";
  };

  outputs =
    inputs@{ flake-parts, nix-defaults, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      imports = [
        inputs.process-compose-flake.flakeModule
        nix-defaults.flakeModules.treefmt
        # Runs treefmt before each commit, so it needs the module above.
        nix-defaults.flakeModules.git-hooks
      ];

      perSystem =
        { pkgs, self', ... }:
        {
          # Start with `nix run .#services`
          process-compose.services.imports = [
            inputs.services-flake.processComposeModules.default
            nix-defaults.processComposeModules.database
          ];

          devShells.default = pkgs.mkShell {
            # Installs the git hooks when the shell opens
            inputsFrom = [ self'.devShells.git-hooks ];
            packages = [ pkgs.nodejs ];
          };
        };
    };
}
