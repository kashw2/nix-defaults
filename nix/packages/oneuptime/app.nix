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

        postPatch = ''
          # unpackPhase only makes sourceRoot writable, and Common sits outside it.
          chmod -R u+w ..

          # The exceptions views only read Services by id, so RUM applications are read alongside them.
          substituteInPlace FeatureSet/Dashboard/src/Components/Exceptions/ExceptionsDashboard.tsx \
            --replace-fail 'import Service from "Common/Models/DatabaseModels/Service";' 'import Service from "Common/Models/DatabaseModels/Service"; import { readServicesAndRumApplications } from "../../Utils/RumApplicationsAsServices";' \
            --replace-fail 'await RecordsById.read<Service>({' 'await readServicesAndRumApplications({'

          substituteInPlace FeatureSet/Dashboard/src/Components/Exceptions/ExceptionsViewer.tsx \
            --replace-fail 'import Service from "Common/Models/DatabaseModels/Service";' 'import Service from "Common/Models/DatabaseModels/Service"; import { readRumApplicationsAsServices } from "../../Utils/RumApplicationsAsServices";' \
            --replace-fail 'const servicesOnPage: TelemetryServicesOnPage = useTelemetryServicesOnPage();' 'const servicesOnPage: TelemetryServicesOnPage = useTelemetryServicesOnPage(); const [rumServices, setRumServices] = useState<Array<Service>>([]);' \
            --replace-fail 'void servicesOnPage.readServicesOf(serviceIdsOnPage);' 'void servicesOnPage.readServicesOf(serviceIdsOnPage); void readRumApplicationsAsServices(serviceIdsOnPage).then(setRumServices);' \
            --replace-fail 'of serviceNameSearch.services) {' 'of [...rumServices, ...serviceNameSearch.services]) {' \
            --replace-fail '    serviceNameSearch.services,' '    serviceNameSearch.services, rumServices,'

          cp ${./patches/RumApplicationsAsServices.ts} FeatureSet/Dashboard/src/Utils/RumApplicationsAsServices.ts

          # Without ONEUPTIME_DEFAULT_INGESTION_KEY these change nothing. With it, telemetry
          # sent with no key, or one that is not known, is taken as if sent with that key.
          substituteInPlace ../Common/Server/Middleware/TelemetryIngest.ts \
            --replace-fail 'req.headers["x-oneuptime-ingestion-key"] as' '(req.headers["x-oneuptime-ingestion-key"] || process.env["ONEUPTIME_DEFAULT_INGESTION_KEY"]) as' \
            --replace-fail 'TelemetryIngestionKeyService.getPolicyFromSecretKey(' 'TelemetryIngestionKeyService.getPolicyFromSecretKeyOrDefault('

          substituteInPlace FeatureSet/Telemetry/GrpcServer.ts \
            --replace-fail 'ingestionKeyValues[0]?.toString();' 'ingestionKeyValues[0]?.toString() || process.env["ONEUPTIME_DEFAULT_INGESTION_KEY"];' \
            --replace-fail 'TelemetryIngestionKeyService.getPolicyFromSecretKey(' 'TelemetryIngestionKeyService.getPolicyFromSecretKeyOrDefault('

          substituteInPlace ../Common/Server/Services/TelemetryIngestionKeyService.ts \
            --replace-fail 'public async getProjectIdFromSecretKey(' 'public async getPolicyFromSecretKeyOrDefault(secretKey: string): Promise<TelemetryIngestionKeyPolicy | null> {
              const policy: TelemetryIngestionKeyPolicy | null = await this.getPolicyFromSecretKey(secretKey);
              const defaultKey: string | undefined = process.env["ONEUPTIME_DEFAULT_INGESTION_KEY"];
              return policy || !defaultKey ? policy : await this.getPolicyFromSecretKey(defaultKey);
            }

            @CaptureSpan()
            public async getProjectIdFromSecretKey('

          # Signs a local browser in as ONEUPTIME_AUTO_LOGIN_EMAIL, and refuses while that is unset.
          substituteInPlace FeatureSet/Identity/API/Authentication.ts \
            --replace-fail 'export default router;' "$(cat ${./patches/auto-login.ts})"

          substituteInPlace FeatureSet/Accounts/src/Pages/Login.tsx \
            --replace-fail '} from "Common/UI/Config";' '  IDENTITY_URL,
            } from "Common/UI/Config";' \
            --replace-fail 'const isMagicLinkTurnedOff: boolean =' 'React.useEffect(() => {
              if (UserUtil.isLoggedIn()) {
                return;
              }

              API.post<JSONObject>({ url: URL.fromURL(IDENTITY_URL).addRoute("/auto-login"), data: {} })
                .then((result: HTTPResponse<JSONObject> | HTTPErrorResponse) => {
                  if (!(result instanceof HTTPErrorResponse)) {
                    LoginUtil.login({ user: result.data });
                  }
                })
                .catch(() => {});
            }, []);

            const isMagicLinkTurnedOff: boolean ='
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

        meta = (config.flake.lib.oneuptime pkgs).meta // {
          description = "OneUptime app monolith — dashboard, API, workers and telemetry ingestion";
          mainProgram = "oneuptime-app";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
