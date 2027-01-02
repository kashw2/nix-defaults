_: {
  perSystem =
    { pkgs, lib, ... }:
    let
      source = import ./_source.nix pkgs;
      inherit (source) version src;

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

        inherit (source) meta;
      };
    };
}
