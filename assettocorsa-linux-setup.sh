#! /usr/bin/env bash

set -u # Checks for unbound variables
shopt -s expand_aliases # Enables usage of aliases inside the script
bash -n "$0" || exit "$?" # Checks for errors before running

# Preventing from running as root
if [[ "$USER" == "root" ]]; then
  echo "Please do not run as root."
  exit 1
fi

# Constants
GE_VERSION="9-20"
CSP_VERSION="0.3.1"
REPO_URL="https://github.com/sihawido/assettocorsa-linux-setup"
ISSUES_URL="$REPO_URL/issues"

# Text styles
RESET=$'\e[0m'
BOLD=$'\e[1m'
RED=$'\e[31m'
YELLOW=$'\e[33m'

# Embeds a url into some text.
hyperlink() {
  local text="$1" url="$2"
  printf '\e]8;;%s\e\\%s\e]8;;\e\\\n' "$url" "$text"
}

# Provides a yes/no prompt.
ask() {
  while true; do
    read -rp "$* [y/n]: " yn
    case "$yn" in
      [Yy]*) return 0 ;;
      [Nn]*) return 1 ;;
    esac
  done
}

# Executes given command, exits with an error if the command fails.
run() {
  local output status
  output="$("$@" 2>&1)"
  status="$?"
  [[ "$status" == "0" ]] &&
    return
  local line
  line="$(caller | awk '{print $1}')"
  echo "
${RED}Encountered an error while running '$*' at line $line:${RESET}
$output

${YELLOW}If this is an issue, please report it on $(hyperlinkg Github "$ISSUES_URL").${RESET}
"
  exit "$status"
}

# Given a command name, prints either what its aliased to, or the path to the
# executable.
getbin() {
  local name="$1"
  declare -p BASH_ALIASES > /dev/null || declare -A BASH_ALIASES=()
  local first_alias="${BASH_ALIASES[$1]-}"
  if [[ -n "$first_alias" ]]; then
    echo "$first_alias"
    return
  fi
  local path_to_bin
  path_to_bin="$(which "$name" 2> /dev/null)"
  local status="$?"
  if [[ "$status" == "0" && -n "$path_to_bin" ]]; then
    echo "$path_to_bin"
  else
    return 1
  fi
}

is-in-array() {
  local arg="$1"
  shift
  for item; do
    [[ "$arg" == "$item" ]] &&
      return 0
  done
  return 1
}

get-os-release-var() {
  local name="$1"
  bash -c "source /etc/os-release && echo \"\$$name\""
}

check-deps() {
  local deps=(wget tar unzip glib2 winetricks protontricks)

  local distro_id distro_name distro_id_like
  distro_id="$(get-os-release-var ID)"
  distro_name="$(get-os-release-var NAME)"
  distro_id_like="$(get-os-release-var ID_LIKE)"

  distro-in() {
    is-in-array "$distro_id" "$@" || is-in-array "$distro_id_like" "$@"
  }

  if distro-in debian ubuntu linuxmint pop zorin neon; then
    pm_install="apt install"
  elif distro-in fedora nobara ultramarine; then
    pm_install="dnf install"
  elif distro-in arch endeavouros steamos cachyos artix; then
    pm_install="pacman -S"
  elif distro-in opensuse-tumbleweed; then
    pm_install="zypper install"
  elif distro-in slackware salix; then
    pm_install="slackpkg install or sboinstall"
    deps=(wget tar infozip glib2 protontricks)
  elif distro-in gentoo; then
    pm_install="emerge"
    deps=(
      net-misc/wget
      app-arch/tar
      app-arch/unzip
      dev-libs/glib2
      app-emulation/protontricks
    )
  elif distro-in void; then
    pm_install="xbps-install -S"
    deps=(wget tar unzip glib protontricks)
  elif distro-in crux; then
    pm_install="prt-get depinst"
  else
    echo "\
$distro_name is not currently supported.
You can open an issue on $(hyperlink Github "$ISSUES_URL") with your system \
details to add it as supported."
    exit 1
  fi

  for package in "${deps[@]}"; do
    bin="$(basename "$package")"
    if [[ "$bin" == "glib2" ]] || [[ "$bin" == "glib" ]]; then
      bin="gio"
    elif [[ "$bin" == "infozip" ]]; then
      bin="unzip"
    fi
    if ! getbin "$bin" > /dev/null; then
      install_command="${BOLD}sudo $pm_install $package${RESET}"
      echo "$bin is not installed, run $install_command to install."
      exit 1
    fi
  done
}
check-deps

# Checking temp dir
if [[ -e "temp/" ]]; then
  echo "'temp/' directory found inside current directory."
  echo "It needs to be removed or renamed for this script to work."
  if ask "Move 'temp/' to trash?"; then
    run gio trash "temp/"
  else
    exit 1
  fi
fi

# Getting steam installation path
NATIVE_STEAM_DIR="$HOME/.local/share/Steam"
FLATPAK_STEAM_DIR="$HOME/.var/app/com.valvesoftware.Steam/data/Steam"
SNAP_STEAM_DIR="$HOME/snap/steam/common/.local/share/Steam"

[[ ! -d "$NATIVE_STEAM_DIR" ]] &&
  resolved="$(realpath "$HOME/.steam/root" 2> /dev/null)" &&
    NATIVE_STEAM_DIR="$resolved"

[[ ! -d "$SNAP_STEAM_DIR" ]] &&
  resolved="$(realpath "$HOME/snap/steam/current/.local/share/Steam" 2> /dev/null)" &&
    SNAP_STEAM_DIR="$resolved"

STEAM_INSTALL="?"
AVAILABLE_INSTALLS=()

[[ -d "$NATIVE_STEAM_DIR" ]] && AVAILABLE_INSTALLS+=("Native")
[[ -d "$FLATPAK_STEAM_DIR" ]] && AVAILABLE_INSTALLS+=("Flatpak")
[[ -d "$SNAP_STEAM_DIR" ]] && AVAILABLE_INSTALLS+=("Snap")

if [[ ${#AVAILABLE_INSTALLS[@]} -gt 1 ]]; then
  echo "Multiple Steam installations found."
  PS3="Select which installation of Steam to use: "
  select installation_method in "${AVAILABLE_INSTALLS[@]}"; do
    # Converting to lowercase and getting the first word
    installation_method="$(echo "${installation_method,,}" | awk '{print $1}')"
    STEAM_INSTALL="$installation_method"
    break
  done
elif [[ ${#AVAILABLE_INSTALLS[@]} -eq 1 ]]; then
  echo "${AVAILABLE_INSTALLS[0]} installation of Steam found."
  STEAM_INSTALL="$(echo "${AVAILABLE_INSTALLS[0],,}" | awk '{print $1}')"
else
  echo "Steam installation not found."
  exit 1
fi

if [[ "$STEAM_INSTALL" == "native" ]]; then
  STEAM_DIR="$NATIVE_STEAM_DIR"
  APPLAUNCH_AC="steam -applaunch 244210 %u"
elif [[ "$STEAM_INSTALL" == "flatpak" ]]; then
  STEAM_DIR="$FLATPAK_STEAM_DIR"
  APPLAUNCH_AC="flatpak run com.valvesoftware.Steam -applaunch 244210 %u"
elif [[ "$STEAM_INSTALL" == "snap" ]]; then
  STEAM_DIR="$SNAP_STEAM_DIR"
  APPLAUNCH_AC="snap run steam -applaunch 244210 %u"
else
  echo "Invalid STEAM_INSTALL '$STEAM_INSTALL'"
  exit 1
fi

# Setting paths dependent on STEAM_DIR
AC_COMMON="$STEAM_DIR/steamapps/common/assettocorsa"
COMPAT_TOOLS_DIR="$STEAM_DIR/compatibilitytools.d"
# Setting universal paths
AC_DESKTOP="$HOME/.local/share/applications/Assetto Corsa.desktop"

# Getting path to Assetto Corsa
ac-path-prompt() {
  echo "Enter path to ${BOLD}steamapps/common/assettocorsa${RESET}:"
  local path
  while true; do
    read -rei "$PWD/" path
    path="${path%"/"}" # removing the trailing slash
    path="${path/#\~/$HOME}" # expanding ~ to /home/user
    if [[ -d "$path" && $(basename "$path") == "assettocorsa" ]]; then
      AC_COMMON="$path"
      break
    else
      echo "Invalid path."
    fi
    history -s "$path"
  done
}

LIBRARYFOLDERS_FILE="$STEAM_DIR/steamapps/libraryfolders.vdf"
# Getting path from libraryfolders.vdf config
if [[ -f "$LIBRARYFOLDERS_FILE" ]]; then
  # Getting from Steam library paths
  path_list=$(grep 'path' "$LIBRARYFOLDERS_FILE" | awk -F'"' '{print $4}')
  for path in $path_list; do
    path="${path}/steamapps/common/assettocorsa"
    if [[ -d "$path" ]]; then
      AC_COMMON="$path"
      break
    fi
  done
fi

if [[ -d "$AC_COMMON" ]]; then
  echo "Found ${BOLD}$AC_COMMON${RESET}"
  ask "Is that the right installation?" || ac-path-prompt
else
  echo "Could not find Assetto Corsa."
  ac-path-prompt
fi

# Setting paths dependent on path to Assetto Corsa
STEAMAPPS="${AC_COMMON%"/common/assettocorsa"}"
AC_COMPATDATA="$STEAMAPPS/compatdata/244210"

# Checking for potential disk issues
check-disk() {
  local dev_path
  dev_path="$(findmnt -no SOURCE --target "$AC_COMPATDATA")"
  dev_path="${dev_path%\[/home\]}"
  local filesystem_type
  filesystem_type="$(lsblk -no fstype "$dev_path")"
  [[ "$filesystem_type" == "ntfs" ]] &&
    echo "${YELLOW}Assetto Corsa is installed on a NTFS partition. This will cause issues.${RESET}"
  local free_space
  free_space="$(df -P "$AC_COMPATDATA" | tail -1 | awk '{print $3}')"
  (( free_space < 1000000 )) &&
    echo "${YELLOW}The disk that Assetto Corsa is installed on has less than 1GB of free space.${RESET}"
}
check-disk

# Checking if Assetto Corsa is running
if pgrep "AssettoCorsa.ex" &> /dev/null; then
  if ask "Assetto Corsa is running. Stop Assetto Corsa to proceed?"; then
    pkill "AssettoCorsa.ex"
  else
    exit 1
  fi
fi

# Optional steps:

# Asking whether to delete start menu shortcut which might cause content manager to crash
check-start-menu-shortcut() {
  local link_file="$AC_COMPATDATA/pfx/drive_c/users/steamuser/AppData/Roaming/Microsoft/Windows/Start Menu/Programs/Content Manager.lnk"
  if [[ -f "$link_file" ]]; then
    echo "Start Menu Shortcut for Content Manager found. This might be causing crashes on start-up."
    ask "Delete the shortcut?" && run rm "$link_file"
    return 0
  else
    return 1
  fi
}

# Checking if ProtonGE is installed
check-proton() {
  local ProtonGE="ProtonGE $GE_VERSION"
  local verb
  [[ -d "$COMPAT_TOOLS_DIR/GE-Proton$GE_VERSION" ]] &&
    verb="Reinstall" || verb="Install"
  echo "$ProtonGE is the latest tested version that works. Other versions may cause issues."
  ask "$verb $ProtonGE?" && install-proton
  return 0
}

install-proton() {
  local repo_url="https://github.com/GloriousEggroll/proton-ge-custom"
  local download_url="$repo_url/releases/download"
  download_url="$download_url/GE-Proton$GE_VERSION/GE-Proton$GE_VERSION.tar.gz"
  # Downloading
  echo "Downloading $ProtonGE..."
  run wget -q "$download_url" -P "temp/"
  # Removing previous install
  if [[ -d "$COMPAT_TOOLS_DIR/GE-Proton$GE_VERSION" ]]; then
    echo "Removing previous installation of $ProtonGE..."
    run rm -rf "$COMPAT_TOOLS_DIR/GE-Proton$GE_VERSION"
  fi
  # Extracting
  echo "Installing $ProtonGE..."
  run mkdir -p "$COMPAT_TOOLS_DIR"
  run tar -xzf "temp/GE-Proton$GE_VERSION.tar.gz" -C "temp/"
  run cp -rfa "temp/GE-Proton$GE_VERSION" "$COMPAT_TOOLS_DIR"
  run rm -rf "temp/"
  echo "${BOLD}To enable ProtonGE for Assetto Corsa:
 1. Restart Steam
 2. Go to Assetto Corsa > Properties > Compatability
 3. Turn on 'Force the use of a specific Steam Play compatability tool'
 4. From the drop-down, select $ProtonGE.${RESET}"
}

# Asking whether to delete wineprefix
check-wineprefix() {
  if [[ -d "$AC_COMPATDATA/pfx" ]]; then
    echo "Found existing Wineprefix. Deleting it may solve AC not launching/crashing."
    local prompt="Delete existing Wineprefix and Content Manager? (preserves configs, presets and mods)"
    ask "$prompt" && delete-wineprefix
    return 0
  else
    return 1
  fi
}

delete-wineprefix() {
  # asking whether to get rid of previous configs
  if [[ -d "ac_configs/" ]]; then
    echo "Found previous save of AC and CM configs in ${BOLD}$PWD/ac_configs/${RESET}."
    if ask "Delete previous saves to proceed?"; then
      run rm -r "ac_configs/"
    else
      exit 2
    fi
  fi
  # Saving configs
  local ac_config_dir="$AC_COMPATDATA/pfx/drive_c/users/steamuser/Documents/Assetto Corsa"
  local cm_config_dir="$AC_COMPATDATA/pfx/drive_c/users/steamuser/AppData/Local/AcTools Content Manager"
  run mkdir "ac_configs/"
  if [[ -d "$ac_config_dir" ]]; then
    echo "Saving AC configs and presets..."
    run cp -r "$ac_config_dir" "ac_configs/"
  fi
  if [[ -d "$cm_config_dir" ]]; then
    echo "Saving CM configs and presets..."
    run cp -r "$cm_config_dir" "ac_configs/"
  fi
  # Deleting Wineprefix
  if [[ -d "$AC_COMPATDATA/pfx" ]]; then
    echo "Deleting Wineprefix..."
    run rm -rf "$AC_COMPATDATA"
  fi
  # Copying back the saved configs
  local -i copied=0
  if [[ -d "ac_configs/Assetto Corsa" ]]; then
    echo "Copying saved AC configs and presets..."
    run mkdir -p "$AC_COMPATDATA/pfx/drive_c/users/steamuser/Documents"
    run cp -r "ac_configs/Assetto Corsa" "$ac_config_dir"
    copied+=1
  fi
  if [[ -d "ac_configs/AcTools Content Manager" ]]; then
    echo "Copying saved CM configs and presets..."
    run mkdir -p "$AC_COMPATDATA/pfx/drive_c/users/steamuser/AppData/Local"
    run cp -r "ac_configs/AcTools Content Manager" "$cm_config_dir"
    copied+=1
  fi
  # Deleting the saved configs
  [[ -d "ac_configs/" && "$copied" == "2" ]] &&
    run rm -r "ac_configs/"
  # Deleting Content Manager
  local ac_exe="$AC_COMMON/AssettoCorsa.exe"
  local ac_original_exe="$AC_COMMON/AssettoCorsa_original.exe"
  [[ ! -f "$ac_original_exe" ]] &&
    return
  echo "Deleting Content Manager..."
  run rm "$ac_exe"
  run mv "$ac_original_exe" "$ac_exe"
}

# Checking if Content Manager is installed
check-content-manager() {
  local verb
  [[ -f "$AC_COMMON/AssettoCorsa_original.exe" ]] &&
    verb="Reinstall" || verb="Install"
  ask "$verb Content Manager?" && install-content-manager
  return 0
}

install-content-manager() {
  echo "Installing Content Manager..."
  run wget -q "https://acstuff.club/app/latest.zip" -P "temp/"
  run unzip -q "temp/latest.zip" -d "temp/"
  [[ -e "$AC_COMMON/AssettoCorsa.exe" ]] &&
    [[ ! -e "$AC_COMMON/AssettoCorsa_original.exe" ]] &&
      run mv -n "$AC_COMMON/AssettoCorsa.exe" "$AC_COMMON/AssettoCorsa_original.exe"
  run rm "temp/latest.zip"
  run cp -r "temp/"* "$AC_COMMON/"
  run rm -rf "temp/"
  run mv "$AC_COMMON/Content Manager.exe" "$AC_COMMON/AssettoCorsa.exe"

  echo "Installing fonts required for Content Manager..."
  run wget -q "https://files.acstuff.ru/shared/T0Zj/fonts.zip" -P "temp/"
  run unzip -qo "temp/fonts.zip" -d "temp/"
  run rm "temp/fonts.zip"
  run cp -r "temp/system" "$AC_COMMON/content/fonts/"
  run rm -rf "temp/"

  echo "Creating symlink..."
  local link_from="$STEAM_DIR/config/loginusers.vdf"
  local link_to="$AC_COMPATDATA/pfx/drive_c/Program Files (x86)/Steam/config/loginusers.vdf"
  run ln -sf "$link_from" "$link_to"

  if [[ -f "$AC_DESKTOP" ]]; then
    local mimelist="$HOME/.config/mimeapps.list"
    # Cleaning up previous modifications to mimeapps.list
    if [[ -f "$mimelist" ]]; then
      run sed "s|x-scheme-handler/acmanager=Assetto Corsa.desktop;||g" -i "$mimelist"
      run sed "s|x-scheme-handler/acmanager=Assetto Corsa.desktop||g" -i "$mimelist"
      run sed '$!N; /^\(.*\)\n\1$/!P; D' -i "$mimelist"
    fi
    echo "Adding ability to open acmanager links..."
    run sed "s|steam steam://rungameid/244210|$APPLAUNCH_AC|g" -i "$AC_DESKTOP"
    run gio mime x-scheme-handler/acmanager "Assetto Corsa.desktop" 1>& /dev/null
    echo "Opening ${BOLD}acmanager://${RESET} links will only work if Content Manager/Assetto Corsa is not open already."
  else
    echo "Assetto Corsa does not have a .desktop shortcut, URI links to CM will not work."
  fi
  echo "When starting Content Manager, set the root Assetto Corsa folder to ${BOLD}Z:$AC_COMMON${RESET}"
}

check-csp() {
  local current_csp_version=""
  local data_manifest_file="$AC_COMMON/extension/config/data_manifest.ini"
  if [[ -f "$data_manifest_file" ]]; then
    current_csp_version="$(grep "SHADERS_PATCH=" "$data_manifest_file")"
    current_csp_version="${current_csp_version#"SHADERS_PATCH="}"
  fi
  local verb
  [[ "$current_csp_version" == "$CSP_VERSION" ]] &&
    verb="Reinstall" || verb="Install"
  ask "$verb Custom Shaders Patch v$CSP_VERSION?" && install-csp
  return 0
}

install-csp() {
  echo "Downloading CSP..."
  run wget -q "https://acstuff.club/patch/?get=$CSP_VERSION" -P "temp/"
  echo "Installing CSP..."
  # For some reason the downloaded file name is weird so we have to rename it
  run mv -f "temp/index.html?get=$CSP_VERSION" "temp/lights-patch-v$CSP_VERSION.zip"
  run unzip -qo "temp/lights-patch-v$CSP_VERSION.zip" -d "temp/"
  run rm "temp/lights-patch-v$CSP_VERSION.zip"
  run cp -r "temp/." "$AC_COMMON"
  run rm -rf "temp/"
}

apply-csp-fixes() {
  ask "Apply fixes for CSP?" || return 0
  echo "Adding override for dwrite.dll..."
  local cmd='wine reg add "HKEY_CURRENT_USER\Software\Wine\DllOverrides" /v "dwrite" /d "native,builtin" /f'
  run protontricks -c "$cmd" 244210
  echo "Installing fonts required for CSP... (this might take a while)"
  # Add the STEAM_DIR environment variable to the protontricks command so that it can find the Steam installation path.
  export STEAM_DIR="$STEAM_DIR"
  run protontricks 244210 corefonts
}

check-csp-config() {
  local cfg_file="$AC_COMMON/extension/config/data_alt_mapping.ini"
  grep "\[NAMES_WINE\]" "$cfg_file" &> /dev/null ||
    return
  local prompt="Resolve some input mapping issues? (Only do this step if you have issues mapping your inputs)"
  if ask "$prompt"; then
    run sed '/\[NAMES_WINE\]/,$d' "$cfg_file" -i
  fi
}

check-dxvk() {
  if ask "Install DXVK? (can improve performance in some cases)"; then
    echo "Installing DXVK..."
    run protontricks --no-background-wineserver 244210 dxvk
  fi
}

check-generated-files() {
  if [[ ! -d "$AC_COMPATDATA/pfx/drive_c/Program Files (x86)/Steam/config" ]]; then
    echo "\
${BOLD}Before proceeding, please do the following to generate the wineprefix:
 1. Launch Assetto Corsa with Proton-GE $GE_VERSION
 2. Wait until Assetto Corsa launches (it takes a while)
 3. Exit Assetto Corsa
Then start the script again, and skip the step relating to deleting the wineprefix.${RESET}"
    exit 1
  else
    return 1
  fi
}

OPTIONAL_STEPS=(
  check-start-menu-shortcut
  check-proton
  check-wineprefix
  check-generated-files
  check-content-manager
  check-csp
  apply-csp-fixes
  check-csp-config
  check-dxvk
)
echo
for func in "${OPTIONAL_STEPS[@]}"; do
  $func && echo
done
echo "${BOLD}All done!${RESET}"
