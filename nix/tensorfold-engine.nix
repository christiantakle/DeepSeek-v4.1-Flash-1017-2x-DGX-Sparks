{ pkgs }:
let
  inherit (pkgs) lib;
  cuda = pkgs.cudaPackages_13_4;
  zig = pkgs.zig_0_17;
  engineRef = "83b5b7f186570f74066f31454b43f499d54a8628";
  engineSrc = pkgs.fetchzip {
    url = "https://github.com/ashhart/TensorFold/archive/${engineRef}.tar.gz";
    hash = "sha256-gOTLHaLCvrnrt0712nD9NXdZtBXHIHvqlW4vOtT3dAk=";
  };
  grammarRev = "97787376faee5ed8466cfad57c99855e4ce2f6aa";
  xgrammar = pkgs.fetchFromGitHub {
    owner = "mlc-ai";
    repo = "xgrammar";
    rev = grammarRev;
    fetchSubmodules = true;
    hash = "sha256-Ff/CLdSjq8ammfci+Eu9hY4433e7csf8EeGu2X9B2rI=";
  };
  patchDir = ../zig/patches-upstream;
  patches = map (name: patchDir + "/${name}")
    (lib.filter (lib.hasSuffix ".patch") (builtins.attrNames (builtins.readDir patchDir)));
  prepare = ''
    for patch in ${lib.escapeShellArgs patches}; do
      git apply --check "$patch"
      git apply "$patch"
    done
    # The pinned nixpkgs Zig carries Nix libc integration.
    test "$(cat .zig-version)" = 0.17.0
    echo ${zig.version} > .zig-version
  '';
  # TensorFold normally runs git describe. Nix verifies the exact commit and
  # submodule tree above, but its immutable fetch output excludes .git.
  grammarVersion = "0.2.8";
  grammar = pkgs.stdenv.mkDerivation {
    pname = "tensorfold-grammar";
    version = grammarVersion;
    src = engineSrc;
    strictDeps = true;
    nativeBuildInputs = [ zig pkgs.gitMinimal ];
    patchPhase = prepare + ''
      substituteInPlace zig/build/grammar.zig \
        --replace-fail '    var code: u8 = 0;
          const tag = b.runAllowFail(&.{ "git", "-C", dir, "describe", "--tags", "--exact-match" }, &code, .ignore) catch return null;' \
        '    const tag = "v${grammarVersion}";'
    '';
    dontConfigure = true;
    buildPhase = ''
      export HOME="$TMPDIR" ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global"
      zig build grammar -Dxgrammar=${xgrammar} -Doptimize=ReleaseFast \
        --cache-dir "$PWD/.zig-cache" --prefix "$TMPDIR/grammar" -j"$NIX_BUILD_CORES"
    '';
    installPhase = ''
      install -Dm755 "$TMPDIR/grammar/native/lib/libtfgrammar.so" "$out/lib/libtfgrammar.so"
      install -Dm644 ${xgrammar}/LICENSE "$out/share/doc/tensorfold/LICENSE-xgrammar"
      cp ${xgrammar}/NOTICE "$out/share/doc/tensorfold/NOTICE-xgrammar"
      cp ${xgrammar}/3rdparty/dlpack/LICENSE "$out/share/doc/tensorfold/LICENSE-dlpack"
    '';
  };
  headers = cuda.cuda_cudart.override { cuda_compat = null; };
  includes = [ headers cuda.cuda_crt cuda.cccl ];
  includeFlags = lib.concatMapStringsSep " " (p: "-I${lib.getOutput "include" p}/include") includes;
  nvcc = lib.getExe cuda.cuda_nvcc;
  # Reject a stale overlay when the stock recipe changes its defaults.
  config = lib.splitString "\n" (builtins.readFile ../scripts/config.sh);
  dockerfile = lib.splitString "\n" (builtins.readFile ../zig/Dockerfile);
  pinsMatch =
    builtins.elem ("TF_REF=\"\${TF_REF:-" + engineRef + "}\"") config
    && builtins.elem ''TF_REPO="''${TF_REPO:-https://github.com/ashhart/TensorFold.git}"'' config
    && builtins.elem "ZIG_VERSION=\"\${ZIG_VERSION:-0.17.0}\"" config
    && builtins.elem "ARG XGRAMMAR_TAG=v${grammarVersion}" dockerfile
    && builtins.elem "ARG XGRAMMAR_COMMIT=${grammarRev}" dockerfile;
in
assert lib.assertMsg pinsMatch "Recipe pins changed. Review nix/tensorfold-engine.nix before building.";
assert zig.version == "0.17.1";
assert pkgs.stdenv.hostPlatform.system == "aarch64-linux";
cuda.backendStdenv.mkDerivation {
  pname = "tensorfold-engine-sm121";
  version = "1214-${builtins.substring 0 12 engineRef}";
  src = engineSrc;
  strictDeps = true;
  nativeBuildInputs = [ zig cuda.cuda_nvcc pkgs.gitMinimal pkgs.binutils ];
  buildInputs = includes;
  dontCompressFatbin = true;
  patchPhase = prepare;
  configurePhase = ''
    export HOME="$TMPDIR/home" ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global"
    mkdir -p "$HOME" "$ZIG_GLOBAL_CACHE_DIR"
    export NVCC_PREPEND_FLAGS="''${NVCC_PREPEND_FLAGS:+$NVCC_PREPEND_FLAGS }${includeFlags}"
  '';
  enableParallelBuilding = true;
  buildPhase = ''
    runHook preBuild
    mkdir -p "$out/share/doc/tensorfold" "$out/lib"
    mailbox="$out/share/tp_mailbox.fatbin"
    ${nvcc} -fatbin -O3 -std=c++17 -gencode=arch=compute_121,code=sm_121 \
      -o "$mailbox" zig/src/fabric/tp/mailbox.cu
    common=(-Doptimize=ReleaseFast -j"$NIX_BUILD_CORES" --cache-dir "$PWD/.zig-cache")
    zig build dsv41-serve -Dnvcc=${nvcc} -Ddsv41-nvcc=${nvcc} -Dsm=121 \
      -Dtp-fatbin="$mailbox" "''${common[@]}" --prefix "$out"
    zig build dsv41-assets dsv41-engram-pack "''${common[@]}" --prefix "$out"
    runHook postBuild
  '';
  installPhase = ''
    cp -R ${grammar}/. "$out/"
    chmod -R u+w "$out"
    cp -a LICENSE NOTICE THIRD_PARTY_NOTICES.md "$out/share/doc/tensorfold/"
    if test -d LICENSES; then cp -a LICENSES "$out/share/doc/tensorfold/"; fi
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    for tool in tensorfold-dsv41 tf-dsv41 tf-dsv41-token-map tf-dsv41-assets tf-dsv41-engram-pack; do
      test -x "$out/bin/$tool"
      readelf -h "$out/bin/$tool" | grep 'Machine:.*AArch64'
    done
    test -s "$out/share/tp_mailbox.fatbin"
    test -s "$out/lib/libtfgrammar.so"
  '';
  passthru = {
    inherit engineRef;
    sourceCheck = pkgs.runCommand "tensorfold-patched-source-check" {
      nativeBuildInputs = [ pkgs.gitMinimal ];
    } ''
      cp -R ${engineSrc} engine
      chmod -R u+w engine
      cd engine
      ${prepare}
      test -f ${xgrammar}/LICENSE
      echo "${engineRef} ${toString (builtins.length patches)}" > "$out"
    '';
  };
  meta = {
    description = "TensorFold DeepSeek 1214 userspace for DGX Spark";
    platforms = [ "aarch64-linux" ];
    license = lib.licenses.asl20;
  };
}
