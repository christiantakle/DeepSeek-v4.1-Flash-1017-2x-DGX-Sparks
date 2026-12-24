{
  description = "TensorFold serving image for DGX Spark";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      system = "aarch64-linux";
      # Keep the host driver compatibility layer out of the compiler inputs.
      engine = import ./nix/tensorfold-engine.nix {
        pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
      };
      cudaPkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          enableCudaDriverCompat = true;
          cudaCapabilities = [ "12.1" ];
        };
      };
      runtime = import ./nix/runtime.nix { inherit engine; pkgs = cudaPkgs; };
      helper = import ./nix/python-image.nix {
        inherit pkgs;
        python = import ./nix/python.nix { pkgs = cudaPkgs; };
        cuda = cudaPkgs.cudaPackages_13_4;
        nvcc = cudaPkgs.cudaPackages_13_3.cuda_nvcc;
      };
      image = import ./nix/image.nix {
        inherit pkgs;
        inherit engine runtime;
        nixpkgsRev = nixpkgs.rev;
      };
      pkgs = import nixpkgs { inherit system; };
      # Accept a Docker inspect array or the config JSON from a Docker archive.
      identity = pkgs.writeShellScript "tensorfold-identity" ''
        set -eo pipefail
        ${pkgs.lib.getExe pkgs.jq} -ceS '
          (if type == "array" then .[] else . end)
          | select(.rootfs or .RootFS)
          | [(.architecture // .Architecture), (.rootfs.diff_ids // .RootFS.Layers),
             ((.config // .Config) | [.Env, .Entrypoint, .Cmd, .WorkingDir, .User, .Labels])]
        ' | ${pkgs.coreutils}/bin/sha256sum | ${pkgs.coreutils}/bin/cut -d' ' -f1
      '';
      imageIdentity = image: pkgs.runCommand "tensorfold-image-identity" { } ''
        set -o pipefail
        tar -xOzf ${image} --wildcards '*.json' | ${identity} > "$out"
      '';
      app = action: {
        type = "app";
        program = toString (pkgs.writeShellScript "tensorfold-${action}" ''
          export TENSORFOLD_PREBUILT=1 IMAGE_IDENTITY=${identity}
          export IMAGE=${image.imageName}:${image.imageTag} PYTHON_IMAGE=${helper.imageName}:${helper.imageTag}
          export RANK_ARCHIVE=${image} RANK_ID=${imageIdentity image}
          export HELPER_ARCHIVE=${helper} HELPER_ID=${imageIdentity helper}
          exec bash ./nix/run.sh ${action} "$@"
        '');
      };
    in {
      apps.${system} = pkgs.lib.genAttrs [ "prepare" "serve" "stage" ] app;
      packages.${system} = {
        inherit engine runtime image;
        default = image;
        inherit helper;
      };
      checks.${system} = {
        routing = pkgs.runCommand "tensorfold-launcher-test" { } ''
          mkdir nix
          cp ${./nix/run.sh} nix/run.sh
          bash ${./nix/test-run.sh}
          touch "$out"
        '';
        patches = engine.sourceCheck;
        inherit runtime image helper;
      };
    };
}
