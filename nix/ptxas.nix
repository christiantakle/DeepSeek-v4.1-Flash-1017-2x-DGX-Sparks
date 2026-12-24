{ pkgs, nvcc }:
let
  # Match the assembler used by the NVIDIA 26.07 build without retaining nvcc.
  # Extract from the locked source to avoid a second CUDA driver compatibility tree.
  ptxas = pkgs.stdenvNoCC.mkDerivation {
    pname = "ptxas";
    inherit (nvcc) version src;
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    dontStrip = true;
    installPhase = ''
      install -Dm755 bin/ptxas "$out/bin/ptxas"
      install -Dm644 LICENSE "$out/share/licenses/ptxas/LICENSE"
    '';
  };
in
assert nvcc.version == "13.3.73";
ptxas
