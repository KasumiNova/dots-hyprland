# This script depends on `functions.sh' .
# This script is not for direct execution, instead it should be sourced by other script. It does not need execution permission or shebang.

# shellcheck shell=bash

# This file is provided for any distros, mainly non-Arch(based) distros.

install-Rubik(){
  x mkdir -p $REPO_ROOT/cache/Rubik
  x cd $REPO_ROOT/cache/Rubik
  try git init -b main
  try git remote add origin https://github.com/googlefonts/rubik.git
  x git pull origin main && git submodule update --init --recursive
	x sudo mkdir -p /usr/local/share/fonts/TTF/
	x sudo cp fonts/variable/Rubik*.ttf /usr/local/share/fonts/TTF/
	x sudo mkdir -p /usr/local/share/licenses/ttf-rubik/
	x sudo cp OFL.txt /usr/local/share/licenses/ttf-rubik/LICENSE
  x fc-cache -fv
  x cd $REPO_ROOT
}

install-Gabarito(){
  x mkdir -p $REPO_ROOT/cache/Gabarito
  x cd $REPO_ROOT/cache/Gabarito
  try git init -b main
  try git remote add origin https://github.com/naipefoundry/gabarito.git
  x git pull origin main && git submodule update --init --recursive
	x sudo mkdir -p /usr/local/share/fonts/TTF/
	x sudo cp fonts/ttf/Gabarito*.ttf /usr/local/share/fonts/TTF/
	x sudo mkdir -p /usr/local/share/licenses/ttf-gabarito/
	x sudo cp OFL.txt /usr/local/share/licenses/ttf-gabarito/LICENSE
  x fc-cache -fv
  x cd $REPO_ROOT
}

install-bibata(){
  x mkdir -p $REPO_ROOT/cache/bibata-cursor
  x cd $REPO_ROOT/cache/bibata-cursor
  name="Bibata-Modern-Classic"
  file="$name.tar.xz"
  try rm $file
  x curl -JLO https://github.com/ful1e5/Bibata_Cursor/releases/latest/download/$file
  tar -xf $file
  x sudo mkdir -p /usr/local/share/icons
  x sudo cp -r $name /usr/local/share/icons
  x cd $REPO_ROOT
}

install-MicroTeX(){
  x mkdir -p $REPO_ROOT/cache/MicroTeX
  x cd $REPO_ROOT/cache/MicroTeX
  try git init -b master
  try git remote add origin https://github.com/NanoMichael/MicroTeX.git
  x git pull origin master && git submodule update --init --recursive
  x mkdir -p build
  x cd build
  x cmake ..
  x make -j32
	x sudo mkdir -p /opt/MicroTeX
  x sudo cp ./LaTeX /opt/MicroTeX/
  x sudo cp -r ./res /opt/MicroTeX/
  x cd $REPO_ROOT
}

install-uv(){
  x bash <(curl -LJs "https://astral.sh/uv/install.sh")
}

install-python-packages(){
  UV_NO_MODIFY_PATH=1
  ILLOGICAL_IMPULSE_VIRTUAL_ENV=$XDG_STATE_HOME/quickshell/.venv
  x mkdir -p $(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)
  # we need python 3.12 https://github.com/python-pillow/Pillow/issues/8089
  try uv venv --prompt .venv $(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV) -p 3.12
  x source $(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate
  if [[ "$INSTALL_VIA_NIX" = true ]]; then
    x nix-shell ${REPO_ROOT}/sdata/uv/shell.nix --run "uv pip install -r ${REPO_ROOT}/sdata/uv/requirements.txt"
  else
    x uv pip install -r ${REPO_ROOT}/sdata/uv/requirements.txt
  fi
  x deactivate
}

install-vision-models(){
  local model_dir="${XDG_STATE_HOME}/quickshell/models"
  local model_name="omniparser_v2_icon_detect.onnx"
  local model_path="${model_dir}/${model_name}"
  local expected_sha256="c0d3d261e3368a5e51fe0d632c5d62e4bd4da489ac4b95fbbee450eb640e36fe"
  local hf_endpoint="${HF_ENDPOINT:-https://huggingface.co}"
  while [[ "$hf_endpoint" == */ ]]; do
    hf_endpoint="${hf_endpoint%/}"
  done
  local model_url="${hf_endpoint}/onnx-community/OmniParser-v2.0_icon_detect/resolve/main/onnx/model.onnx"

  x mkdir -p "$model_dir"

  if [[ -f "$model_path" ]]; then
    local existing_sha256
    existing_sha256="$(sha256sum "$model_path" | awk '{print $1}')"
    if [[ "$existing_sha256" == "$expected_sha256" ]]; then
      echo -e "${STY_GREEN}[$0]: Vision model already installed and verified: ${model_path}${STY_RST}"
      return 0
    fi
    echo -e "${STY_YELLOW}[$0]: Vision model checksum mismatch (${existing_sha256}), re-downloading: ${model_path}${STY_RST}"
  fi

  (
    local tmp_file
    tmp_file="$(mktemp "${model_dir}/.${model_name}.XXXXXX")" || {
      echo -e "${STY_RED}[$0]: Failed to create temporary file in ${model_dir}.${STY_RST}" >&2
      exit 1
    }
    trap 'rm -f "$tmp_file"' EXIT INT TERM

    echo -e "${STY_BLUE}[$0]: Downloading OmniParser v2 ONNX model from ${model_url}${STY_RST}"
    if ! curl -fL --retry 3 --retry-delay 2 "$model_url" -o "$tmp_file"; then
      echo -e "${STY_RED}[$0]: Failed to download ${model_url}. You can set HF_ENDPOINT to a mirror and retry.${STY_RST}" >&2
      exit 1
    fi

    local actual_sha256
    actual_sha256="$(sha256sum "$tmp_file" | awk '{print $1}')"
    if [[ "$actual_sha256" != "$expected_sha256" ]]; then
      echo -e "${STY_RED}[$0]: SHA256 mismatch for ${model_name}: expected ${expected_sha256}, got ${actual_sha256}.${STY_RST}" >&2
      exit 1
    fi

    if ! mv -f "$tmp_file" "$model_path"; then
      echo -e "${STY_RED}[$0]: Failed to move verified model into ${model_path}.${STY_RST}" >&2
      exit 1
    fi
  ) || return 1
  echo -e "${STY_GREEN}[$0]: Vision model installed and verified: ${model_path}${STY_RST}"
}
