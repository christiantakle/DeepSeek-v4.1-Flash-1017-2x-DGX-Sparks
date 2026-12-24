{ pkgs, python, cuda, nvcc }:
let
  compat = "${cuda.cuda_compat}/compat";
  ptxas = import ./ptxas.nix { inherit pkgs nvcc; };
in
assert nvcc.version == "13.3.73";
pkgs.dockerTools.buildLayeredImage {
  name = "tensorfold-dsv41-python";
  architecture = "arm64";
  contents = [ pkgs.dockerTools.usrBinEnv ];
  extraCommands = ''
    mkdir -p tmp workspace run/nvidia-driver/lib
    ln -s /usr/lib/aarch64-linux-gnu/libnvidia-ml.so.1 run/nvidia-driver/lib/libnvidia-ml.so.1
  '';
  fakeRootCommands = "chmod 1777 tmp";
  config = {
    Cmd = [ "python3" ];
    WorkingDir = "/workspace";
    Env = [
      "PATH=${python}/bin:${pkgs.coreutils}/bin:/usr/bin:/bin"
      "HOME=/tmp"
      "LD_LIBRARY_PATH=${compat}:/run/nvidia-driver/lib"
      "TRITON_PTXAS_BLACKWELL_PATH=${ptxas}/bin/ptxas"
      "TRITON_LIBCUDA_PATH=${compat}"
      "NVIDIA_VISIBLE_DEVICES=all"
      "NVIDIA_DRIVER_CAPABILITIES=compute,utility"
    ];
  };
}
