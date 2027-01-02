{ inputs, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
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
        patches = lib.filesystem.listFilesRecursive ./patches;
      };

      meta = {
        description = "Open-source observability and incident management platform";
        homepage = "https://oneuptime.com";
        changelog = "https://github.com/OneUptime/oneuptime/releases/tag/${version}";
        license = lib.licenses.asl20;
        platforms = lib.platforms.linux;
      };

      # Separate npm projects that depend on each other by path.
      npmProjects = [
        "Common"
        "App"
      ]
      ++ map (name: "App/FeatureSet/${name}") [
        "Accounts"
        "AdminDashboard"
        "BrowserRecorder"
        "Dashboard"
        "PublicDashboard"
        "StatusPage"
      ];

      npmDeps = pkgs.stdenvNoCC.mkDerivation {
        name = "oneuptime-npm-deps-${version}";
        inherit src;

        nativeBuildInputs = [
          pkgs.cacert
          pkgs.npm-lockfile-fix
          pkgs.prefetch-npm-deps
        ];

        # Some of the lockfiles lack the `resolved` and `integrity` that fetching needs.
        buildPhase = ''
          for project in ${toString npmProjects}; do
            npm-lockfile-fix packages/$project/package-lock.json
            mkdir -p $out/$project
            prefetch-npm-deps packages/$project/package-lock.json $out/$project
          done
        '';

        dontInstall = true;
        dontFixup = true;

        outputHashMode = "recursive";
        outputHash = "sha256-glBYOmKtUfoUZz9YTcmMbLofDQK01KWYGdwcpDU8osw=";
      };
    in
    {
      # The server, which is also the probe (`--role probe`), with its runner, host agent and
      # command-line interface. Upstream needs a newer Rust than our nixpkgs has.
      packages.oneuptime-server =
        inputs.nixpkgs-unstable.legacyPackages.${system}.rustPlatform.buildRustPackage
          {
            pname = "oneuptime-server";
            inherit version src;

            # Cargo still finds upstream's .cargo/config.toml above it.
            sourceRoot = "${src.name}/rust";
            cargoHash = "sha256-ecmlqJIB7rw1pFgIZR1d8FHv6bg/cxfQpkCSz/kLPEQ=";

            # Upstream pins its own OpenSSL and configures its own jemalloc.
            dontCargoUseSystemLibs = true;

            nativeBuildInputs = [
              pkgs.cmake
              pkgs.makeWrapper
              pkgs.perl
            ];

            # The runner only looks for this program where its image has it.
            postPatch = ''
              substituteInPlace crates/ou-js-step-sandbox/src/lib.rs \
                --replace-fail /usr/lib/oneuptime-runner/javascript-sandbox-no-network \
                  "$out/bin/javascript-sandbox-no-network"
            '';

            # Upstream's thin LTO with one codegen unit needs over 20 GB to link the server.
            env = {
              CARGO_PROFILE_RELEASE_LTO = "off";
              CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
            };

            cargoBuildFlags = map (bin: "--bin=${bin}") [
              "oneuptime"
              "oneuptime-agent"
              "oneuptime-cli"
              "oneuptime-runner"
              "javascript-sandbox-no-network"
            ];

            # The tests need databases.
            doCheck = false;

            # Monitors and runbook steps shell out to these.
            postInstall = ''
              for program in oneuptime oneuptime-runner; do
                wrapProgram $out/bin/$program \
                  --set APP_VERSION ${version} \
                  --prefix PATH : ${
                    lib.makeBinPath [
                      pkgs.bash
                      pkgs.fping
                      pkgs.git
                      pkgs.iproute2
                      pkgs.iputils
                      pkgs.openssh
                      pkgs.tcpdump
                      pkgs.traceroute
                    ]
                  }
              done
            '';

            meta = meta // {
              mainProgram = "oneuptime";
            };
          };

      # What the server serves, for ONEUPTIME_FILES_ROOT. Apart from it, so that neither
      # rebuilds the other.
      packages.oneuptime-web = pkgs.buildNpmPackage {
        pname = "oneuptime-web";
        inherit version src;

        sourceRoot = "${src.name}/packages/App";

        nodejs = pkgs.nodejs_26;
        npmDeps = "${npmDeps}/App";
        npmBuildScript = "build-frontends:prod";

        env = {
          PRODUCTION = "true";
          PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
          # Part of the service worker's cache key, which is otherwise the time of the build.
          GIT_SHA = version;
          APP_VERSION = version;
        };

        postPatch = ''
          chmod -R u+w ../..
          for project in ${toString npmProjects}; do
            cp ${npmDeps}/$project/package-lock.json ../$project/
          done
        '';

        # npm already installed App's own.
        preBuild = ''
          for project in ${toString (lib.remove "App" npmProjects)}; do
            (cd ../$project && npmDeps=${npmDeps}/$project npmConfigHook)
          done
        '';

        # The steps of upstream's rust/Dockerfile.app that follow the frontends.
        postBuild = ''
          node ../Common/Scripts/build-mermaid-browser.js
          npm run build-docs-css
          node ../Common/UI/esbuild-precompress.js --write \
            ../Common/Static/{Vendor,Brand} \
            ../Common/build/mermaid-browser \
            FeatureSet/BrowserRecorder/public/dist \
            FeatureSet/Docs/{Static,build/tailwind} \
            FeatureSet/APIReference/build/tailwind
          cp ../../rust/crates/ou-app/frontend/render-pages.js .
          node -r ts-node/register/transpile-only render-pages.js "$PWD"
        '';

        # Without their modes, as patchShebangs would otherwise point the install scripts
        # that the server hands out at this machine's store.
        installPhase = ''
          runHook preInstall

          mkdir -p $out/{app,Common/build}
          cp -r --no-preserve=mode --parents \
            FeatureSet/{Accounts,AdminDashboard,Dashboard,PublicDashboard,StatusPage}/{public,views} \
            FeatureSet/BrowserRecorder/public \
            FeatureSet/Docs/{Content,Locales,Static,build,nav.json} \
            FeatureSet/APIReference/{Locales,Static,build} \
            $out/app
          cp -r --no-preserve=mode ../Common/Static $out/Common
          cp -r --no-preserve=mode ../Common/build/mermaid-browser $out/Common/build
          cp -r --no-preserve=mode ../../{agents,HelmChart,Install,LICENSE,NOTICE} $out

          runHook postInstall
        '';

        inherit meta;
      };
    };
}
