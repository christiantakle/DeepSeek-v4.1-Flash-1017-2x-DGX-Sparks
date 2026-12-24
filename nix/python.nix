{ pkgs }:
let
  python = pkgs.python312;
  ps = python.pkgs;
  # Match the CUDA wheel's NVSHMEM requirement without a local device build.
  nvshmem = pkgs.stdenv.mkDerivation {
    pname = "nvshmem-host";
    version = "3.4.5";
    src = pkgs.fetchurl {
      url = "https://files.pythonhosted.org/packages/dc/0f/05cc9c720236dcd2db9c1ab97fff629e96821be2e63103569da0c9b72f19/nvidia_nvshmem_cu13-3.4.5-py3-none-manylinux2014_aarch64.manylinux_2_17_aarch64.whl";
      sha256 = "6dc2a197f38e5d0376ad52cd1a2a3617d3cdc150fd5966f4aee9bcebb1d68fe9";
    };
    nativeBuildInputs = [ pkgs.unzip pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.cudaPackages_13_4.cuda_cudart ];
    autoPatchelfIgnoreMissingDeps = [ "libcuda.so.1" ];
    dontUnpack = true;
    dontStrip = true;
    installPhase = ''
      mkdir -p "$out/lib" "$out/share/licenses/nvshmem"
      unzip -j "$src" '*/lib/libnvshmem_host.so*' -d "$out/lib"
      unzip -j "$src" '*/licenses/*' -d "$out/share/licenses/nvshmem"
    '';
  };
  # The recipe imports a compiler API that was removed in Triton 3.9.
  triton = ps.triton-bin.overridePythonAttrs (_: {
    version = "3.7.1";
    src = pkgs.fetchurl {
      url = "https://files.pythonhosted.org/packages/94/fa/f856e24deb462d5f18bd4b5a746957862ab9b6ee5834bda60605ec348366/triton-3.7.1-cp312-cp312-manylinux_2_27_aarch64.manylinux_2_28_aarch64.whl";
      sha256 = "9497f2e696ee368862a181a90b2dcc03ca978cc4f602abd67c7d81022a6988e1";
    };
  });
  # The locked torch-bin selects a CPU wheel on aarch64-linux.
  torch = ps.torch-bin.overridePythonAttrs (old: {
    version = "2.13.0";
    src = pkgs.fetchurl {
      name = "torch-2.13.0+cu130-cp312-cp312-manylinux_2_28_aarch64.whl";
      url = "https://download-r2.pytorch.org/whl/cu130/torch-2.13.0%2Bcu130-cp312-cp312-manylinux_2_28_aarch64.whl";
      sha256 = "5ebd552c887e707c8e64927aceb8377ca2e81588c4e7494bcd23cb8ac0aca14d";
    };
    buildInputs = builtins.filter (p: !(pkgs.lib.hasInfix "libnvshmem" p.name)) old.buildInputs ++ [ nvshmem pkgs.cudaPackages_13_4.libcurand ];
    dependencies = old.dependencies ++ [ triton ];
  });
  # Avoid a second source build of PyTorch solely for safetensors tests.
  safe = ps.safetensors.overridePythonAttrs (_: {
    doCheck = false;
    nativeCheckInputs = [ ];
  });
in
assert torch.version == "2.13.0";
python.withPackages (p: [ torch triton p.pillow safe p.av p.numpy ])
