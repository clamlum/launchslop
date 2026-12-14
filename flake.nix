{
  description = "Native macOS dmenu/fuzzel replacement built in Swift";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      supportedSystems = [ "aarch64-darwin" "x86_64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs supportedSystems (system: f {
        inherit system;
        pkgs = nixpkgs.legacyPackages.${system};
      });
    in
    {
      packages = forAllSystems ({ pkgs, ... }: {
        default = pkgs.swift.stdenv.mkDerivation {
          pname = "launchslop";
          version = "0.1.0";
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [
              ./Package.swift
              ./Sources
            ];
          };

          nativeBuildInputs = [
            pkgs.swift
            pkgs.swiftpm
          ];

          buildPhase = ''
            runHook preBuild
            swift build -c release --disable-sandbox
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall
            mkdir -p $out/bin
            cp .build/release/menu-daemon $out/bin/
            cp .build/release/menu-cli $out/bin/
            runHook postInstall
          '';
        };
      });

      devShells = forAllSystems ({ pkgs, ... }: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            swift
            swiftpm
            zsh
          ];
          shellHook = ''
            exec ${pkgs.zsh}/bin/zsh
          '';
        };
      });

      homeManagerModules.default = { pkgs, ... }: {
        home.packages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];

        launchd.agents.launchslop = {
          enable = true;
          config = {
            ProgramArguments = [ "${self.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/menu-daemon" ];
            KeepAlive = true;
            RunAtLoad = true;
          };
        };
      };
    };
}
