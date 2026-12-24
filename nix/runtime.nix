{ pkgs, engine }:
let
  inherit (pkgs) lib;
  cuda = pkgs.cudaPackages_13_4;
  # The CUDA compatibility package keeps its driver DSOs in compat/.
  libraryPath = "${cuda.cuda_compat}/compat:${lib.makeLibraryPath [ cuda.libcublas cuda.nccl pkgs.rdma-core pkgs.libjpeg_turbo pkgs.libwebp ]}:${engine}/lib";
  providerPath = "${pkgs.rdma-core}/lib/libibverbs";
  binaries = [ "tensorfold-dsv41" "tf-dsv41" "tf-dsv41-token-map" "tf-dsv41-assets" "tf-dsv41-engram-pack" ];
in
assert pkgs.stdenv.hostPlatform.system == "aarch64-linux";
pkgs.stdenvNoCC.mkDerivation {
  pname = "tensorfold-runtime-sm121";
  inherit (engine) version;
  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  strictDeps = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/share/tensorfold-runtime"
    cat > "$out/share/tensorfold-runtime/environment" <<'EOF'
    # Sourced by the entrypoints below; no host configuration is embedded.
    export PATH=${engine}/bin''${PATH:+:$PATH}
    export LD_LIBRARY_PATH=${libraryPath}
    export TF_TP_KERNEL_IMAGE="''${TF_TP_KERNEL_IMAGE:-${engine}/share/tp_mailbox.fatbin}"
    # Opt-in external plugin and dependencies, appended after the pinned libs.
    if [ -n "''${TF_NCCL_PLUGIN_DIR:-}" ]; then
      if [ ! -d "$TF_NCCL_PLUGIN_DIR" ]; then
        echo "TF_NCCL_PLUGIN_DIR must name an existing directory" >&2
        exit 2
      fi
      export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$TF_NCCL_PLUGIN_DIR"
    fi
    if [ -n "''${TF_RUNTIME_EXTRA_LIBRARY_PATH:-}" ]; then
      export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$TF_RUNTIME_EXTRA_LIBRARY_PATH"
    fi
    EOF
    for binary in ${lib.escapeShellArgs binaries}; do
      cat > "$out/bin/$binary" <<EOF
    #!${pkgs.runtimeShell}
    set -eu
    . "$out/share/tensorfold-runtime/environment"
    exec ${engine}/bin/$binary "\$@"
    EOF
    done
    cat > "$out/bin/tensorfold-runtime-check" <<EOF
    #!${pkgs.runtimeShell}
    set -eu
    . "$out/share/tensorfold-runtime/environment"
    for binary in ${lib.escapeShellArgs binaries}; do
      test -x "${engine}/bin/\$binary"
    done
    test -s ${engine}/share/tp_mailbox.fatbin
    test -s ${engine}/lib/libtfgrammar.so
    test -e ${cuda.cuda_compat}/compat/libcuda.so.1
    test -e ${lib.getLib cuda.libcublas}/lib/libcublas.so.13
    test -e ${lib.getLib cuda.libcublas}/lib/libcublasLt.so.13
    test -e ${lib.getLib cuda.nccl}/lib/libnccl.so.2
    test -e ${pkgs.rdma-core}/lib/libibverbs.so.1
    test -e ${pkgs.rdma-core}/lib/libmlx5.so.1
    test -e ${providerPath}/libmlx5-rdmav65.so
    test -e ${pkgs.rdma-core}/etc/libibverbs.d/mlx5.driver
    test -e ${lib.getLib pkgs.libjpeg_turbo}/lib/libturbojpeg.so.0
    test -e ${lib.getLib pkgs.libwebp}/lib/libwebpdecoder.so.3
    echo "TensorFold runtime files verified"
    EOF
    chmod +x "$out/bin/"*
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/tensorfold-runtime-check"
    runHook postInstallCheck
  '';

  meta = engine.meta // {
    description = "TensorFold serving runtime with pinned CUDA compatibility, collectives, RDMA and native image codecs";
    mainProgram = "tensorfold-dsv41";
  };
}
