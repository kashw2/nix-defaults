{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.oneuptime-app = pkgs.buildNpmPackage (finalAttrs: {
        pname = "oneuptime-app";
        inherit (config.flake.lib.oneuptime pkgs) version src;

        __structuredAttrs = true;

        sourceRoot = "${finalAttrs.src.name}/packages/App";

        nodejs = pkgs.nodejs_26;

        npmDepsHash = "sha256-TyDSebrKiLOOrsooSqwvEABrgWBYuy8NCkfIO90u6Jc=";

        nativeBuildInputs = [ pkgs.makeWrapper ];

        patches = [
          # The exceptions views only read Services by id, so RUM applications had no name.
          ./patches/rum-application-names.patch
          # Local development without a login or key. Each part is off until its variable is set:
          # - ONEUPTIME_DEFAULT_INGESTION_KEY takes telemetry with no known key as sent with this one.
          # - ONEUPTIME_DEFAULT_API_KEY is the key given to the API key named Default.
          # - ONEUPTIME_AUTO_LOGIN_EMAIL signs a browser on this machine in as this account.
          # - ONEUPTIME_ALLOW_LOCAL_ACCESS lets requests from this machine do anything.
          ./patches/local-access.patch
          # Adds the loopback allowance to the guard that the next patch turns on.
          ./patches/loopback-monitors.patch
          # Lets Data Observability read a database on this machine, when
          # DATA_OBSERVABILITY_ALLOW_LOOPBACK_DATABASES is set.
          ./patches/loopback-databases.patch
          # Draws calls from RUM applications on the service map, which only took Services as callers.
          ./patches/rum-service-map-callers.patch
        ];

        # The patches reach into Common, which sits outside sourceRoot: they apply from the
        # repository's root, and unpackPhase only makes sourceRoot writable.
        prePatch = ''
          cd ../..
          chmod -R u+w .
        '';

        postPatch = ''
          cd packages/App
        '';

        # Common and the six frontends are separate npm projects that depend on
        # each other by path, so each needs its own deps.
        preBuild = pkgs.lib.concatLines (
          pkgs.lib.mapAttrsToList
            (dir: deps: ''
              (
                cd ../${dir}
                # npmConfigHook requires both lockfiles to be identical, so take the
                # repaired one back out of the fetched deps.
                cp ${deps}/package-lock.json package-lock.json
                export npmDeps=${deps}
                npmConfigHook
              )
            '')
            (
              builtins.mapAttrs
                (
                  dir: hash:
                  pkgs.fetchNpmDeps {
                    name = "oneuptime-${pkgs.lib.toLower (baseNameOf dir)}-npm-deps-${finalAttrs.version}";
                    src = "${finalAttrs.src}/packages/${dir}";
                    # Upstream ships some of these lockfiles without `resolved`/`integrity` on a chunk of their entries, which cannot be fetched
                    nativeBuildInputs = [ pkgs.npm-lockfile-fix ];
                    preBuild = "npm-lockfile-fix package-lock.json";
                    inherit hash;
                  }
                )
                {
                  "Common" = "sha256-eOSvmtZxmPc39LJfLnBNrQ5rrYHEowV2UR9XBlYRDBA=";
                  "App/FeatureSet/Accounts" = "sha256-ls+Y6V2kpSUCQvn8A7WVt4sFKx4puPnFVkBPWFFoFrA=";
                  "App/FeatureSet/AdminDashboard" = "sha256-qmn2HG0+VvC7A9s+otEXVJCg92on5/KQOPjVqU3PCp8=";
                  "App/FeatureSet/BrowserRecorder" = "sha256-uCBKC5UoERvFHA0TkSgvEuxT3ISZ1qe52GYXNjEfuEI=";
                  "App/FeatureSet/Dashboard" = "sha256-fLp38NVIWVBeKi60ng8DpQuu8tVe4G9MGfhJEllD6ns=";
                  "App/FeatureSet/PublicDashboard" = "sha256-gTduh2gb946u4+wZAIFaskYibE2oXUcbwRzWnBz5GSE=";
                  "App/FeatureSet/StatusPage" = "sha256-6FHeE5k4t+5aREwWu28ulmOhQ/JwxrUROB8hM0tMt4c=";
                }
            )
        );

        npmBuildScript = "build-frontends:prod";

        # The Dashboard service worker bakes both into its cache key at build time,
        # falling back to md5(Date.now()), which would make $out unreproducible.
        env = {
          GIT_SHA = finalAttrs.version;
          APP_VERSION = finalAttrs.version;
        };

        postBuild = ''
          # The same generator stamps a wall-clock timestamp nothing reads.
          sed -i 's/^ \* Generated at: .*/ * Generated at: (reproducible build)/' \
            FeatureSet/Dashboard/public/sw.js

          # Read at runtime by the docs and the API reference.
          node ../Common/Scripts/build-mermaid-browser.js
          npm run build-docs-css
        '';

        installPhase = ''
          runHook preInstall

          install -d $out/lib/oneuptime
          cp -a ../Common $out/lib/oneuptime/Common
          cp -a . $out/lib/oneuptime/App

          # The install scripts the app serves at /install. Copied without their modes, as
          # patchShebangs would point executable ones at this machine's store.
          for dir in agents HelmChart/AirGap HelmChart/Public packages/{CLI,Probe,Runner}/Install; do
            install -d "$out/lib/oneuptime/$(dirname "$dir")"
            cp -r --no-preserve=mode "../../$dir" "$out/lib/oneuptime/$dir"
          done
          substituteInPlace $out/lib/oneuptime/App/FeatureSet/Install/Config.ts \
            --replace-fail '"/usr/src"' "\"$out/lib/oneuptime\""

          # Some FeatureSets and Common resolve views, assets and docs against the Docker image's WORKDIR rather than their own location.
          find $out/lib/oneuptime -type f \( -name '*.ts' -o -name '*.ejs' \) \
            -not -path '*/node_modules/*' -not -path '*/Tests/*' \
            -exec sed -i \
              "s#/usr/src/app#$out/lib/oneuptime/App#g; s#/usr/src/Common#$out/lib/oneuptime/Common#g" {} +

          makeWrapper ${pkgs.lib.getExe pkgs.nodejs_26} $out/bin/oneuptime-app \
            --chdir $out/lib/oneuptime/App \
            --add-flags "--no-node-snapshot --require ts-node/register $out/lib/oneuptime/App/Index.ts" \
            --set TS_NODE_TRANSPILE_ONLY 1 \
            --set PRODUCTION true \
            --set APP_VERSION ${finalAttrs.version}

          makeWrapper ${pkgs.lib.getExe pkgs.nodejs_26} $out/bin/oneuptime-app-migrate \
            --chdir $out/lib/oneuptime/App \
            --add-flags "--no-node-snapshot --require ts-node/register $out/lib/oneuptime/App/Migrate.ts" \
            --set TS_NODE_TRANSPILE_ONLY 1 \
            --set PRODUCTION true \
            --set APP_VERSION ${finalAttrs.version}

          runHook postInstall
        '';

        # Updates every OneUptime package, as they share one version.
        passthru.updateScript = pkgs.writeShellApplication {
          name = "oneuptime-update";
          runtimeInputs = pkgs.stdenv.initialPath ++ [
            pkgs.curl
            pkgs.git
          ];
          text = ''
            export NIX_CONFIG="extra-experimental-features = nix-command flakes"
            die() {
              echo "oneuptime-update: $*" >&2
              exit 1
            }

            cd "$(git rev-parse --show-toplevel)"
            lib=nix/libs/oneuptime.nix
            packages=(nix/packages/oneuptime/*.nix)
            git diff --quiet -- "$lib" "''${packages[@]}" || die "commit or stage your OneUptime changes first"

            latest=https://github.com/OneUptime/oneuptime/releases/latest
            version=$(basename "$(curl -fsSLo /dev/null -w '%{url_effective}' "$latest")")
            [[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "could not look up the latest release"
            if grep -qF "version = \"$version\";" "$lib"; then
              echo "OneUptime is already at $version, the latest release." >&2
              exit
            fi

            # Any failure puts every file back, so a half-finished update is never left behind.
            trap 'git restore -- "$lib" "''${packages[@]}"' EXIT

            # Nix reuses a store path that matches a hash even when the version has moved on, so a
            # stale hash can pass unnoticed. Give each one a unique placeholder instead, and swap in
            # what Nix reports for it.
            sri='sha256-[A-Za-z0-9+/]{43}='
            refresh() {
              gawk -i inplace -v sri="$sri" '{ sub(sri, sprintf("sha256-%042d0=", ++n)) } 1' "''${files[@]}"
              log=$(nix build --no-link --keep-going "$@" 2>&1 | tee >(cat >&2)) || true
              sed -i -f <(sed -nE "/specified:/{N;s~.*($sri).*($sri).*~s#\1#\2#~p}" <<< "$log") "''${files[@]}"
              ! grep -nE 'sha256-0{30}' "''${files[@]}" >&2 || die "Nix reported no hash for the lines above"
            }

            sed -i -E "s/^( *version = )\"[^\"]*\";/\1\"$version\";/" "$lib"
            files=("$lib")
            refresh .#oneuptime-app.src

            mapfile -t files < <(grep -lE "$sri" "''${packages[@]}")
            targets=("''${files[@]##*/}")
            targets=("''${targets[@]/#/.#oneuptime-}")
            refresh "''${targets[@]%.nix}"

            trap - EXIT
            echo "OneUptime is at $version. Review with git diff." >&2
          '';
          meta.description = "Update OneUptime to its latest release, with every hash that follows from it";
        };

        meta = (config.flake.lib.oneuptime pkgs).meta // {
          description = "OneUptime app monolith — dashboard, API, workers and telemetry ingestion";
          mainProgram = "oneuptime-app";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
