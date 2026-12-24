{ pkgs, engine, runtime, nixpkgsRev }:
let
  root = pkgs.buildEnv {
    name = "tensorfold-image-root";
    paths = [ runtime pkgs.bash pkgs.coreutils pkgs.findutils ];
    pathsToLink = [ "/bin" ];
  };
in
pkgs.dockerTools.buildLayeredImage {
  name = "tensorfold-dsv41-spark";
  architecture = "arm64";
  contents = [ root pkgs.dockerTools.usrBinEnv ];
  extraCommands = ''
    mkdir -p opt workspace tmp run/nvidia-driver/lib
    ln -s ${engine} opt/tensorfold
    # NVIDIA Container Toolkit injects the host's NVML into this ARM64 path.
    ln -s /usr/lib/aarch64-linux-gnu/libnvidia-ml.so.1 run/nvidia-driver/lib/libnvidia-ml.so.1
  '';
  fakeRootCommands = ''
    chmod 1777 tmp
  '';
  config = {
    Cmd = [ "tensorfold-runtime-check" ];
    WorkingDir = "/workspace";
    Env = [
      "PATH=${runtime}/bin:/opt/tensorfold/bin:/bin"
      "HOME=/tmp"
      "NVIDIA_VISIBLE_DEVICES=all"
      "NVIDIA_DRIVER_CAPABILITIES=compute,utility"
      "TF_RUNTIME_EXTRA_LIBRARY_PATH=/run/nvidia-driver/lib"
    ];
    Labels = {
      "org.opencontainers.image.title" = "TensorFold 1214 serving runtime for DGX Spark";
      "tf.engine" = "zig-dsv41";
      "tf.ref" = engine.engineRef;
      "tf.nix.nixpkgs" = nixpkgsRev;
    };
  };
}
