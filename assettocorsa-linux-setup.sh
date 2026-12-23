#! /usr/bin/env bash

set -u # Checks for unbound variables
shopt -s expand_aliases # Enables usage of aliases inside the script
bash -n "$0" || exit "$?" # Checks for errors before running

# Preventing from running as root
if [[ "$USER" == "root" ]]; then
  echo "Please do not run as root."
  exit 1
fi

is-in-array() {
  local arg="$1"
  shift
  for item; do
    [[ "$arg" == "$item" ]] &&
      return 0
  done
  return 1
}

# Links
REPO_URL="https://github.com/sihawido/assettocorsa-linux-setup"
ISSUES_URL="$REPO_URL/issues"

# Text styles
RESET=$'\e[0m'
BOLD=$'\e[1m'
RED=$'\e[31m'
YELLOW=$'\e[33m'

# Constants
CPU_ARCH="$(uname -m)"
if ! is-in-array "$CPU_ARCH" x86_64 aarch64; then
  echo "Unsupported CPU architecture: $CPU_ARCH"
  exit 1
fi
GE_VERSION="11-19"
PROTON_NAME="GE-Proton$GE_VERSION"
CSP_VERSION="0.3.1"
LAUNCH_OPTIONS="WINE_DBGHELP_OLD_PDB=1 PROTON_USE_WAYLAND=1 %command%"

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

${YELLOW}If this is an issue, please report it on $(hyperlink Github "$ISSUES_URL").${RESET}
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

get-os-release-var() {
  local name="$1"
  bash -c "source /etc/os-release && echo \"\$$name\""
}

DISTRO_NAME="$(get-os-release-var NAME)"
DISTRO_ID="$(get-os-release-var ID)"
DISTRO_ID_LIKE="$(get-os-release-var ID_LIKE)"

distro-in() {
  is-in-array "$DISTRO_ID" "$@" || is-in-array "$DISTRO_ID_LIKE" "$@"
}

# Getting the distro-specific install command and names of dependencies
DEPS=(wget tar unzip glib2 winetricks protontricks)
if distro-in debian ubuntu linuxmint pop zorin neon; then
  INSTALL_CMD="apt install"
elif distro-in fedora nobara ultramarine; then
  INSTALL_CMD="dnf install"
elif distro-in arch endeavouros steamos cachyos artix; then
  INSTALL_CMD="pacman -S"
elif distro-in opensuse-tumbleweed; then
  INSTALL_CMD="zypper install"
elif distro-in slackware salix; then
  INSTALL_CMD="slackpkg install or sboinstall"
  DEPS=(wget tar infozip glib2 protontricks)
elif distro-in gentoo; then
  INSTALL_CMD="emerge"
  DEPS=(
    net-misc/wget
    app-arch/tar
    app-arch/unzip
    dev-libs/glib2
    app-emulation/protontricks
  )
elif distro-in void; then
  INSTALL_CMD="xbps-install -S"
  DEPS=(wget tar unzip glib protontricks)
elif distro-in crux; then
  INSTALL_CMD="prt-get depinst"
else
  echo "\
$DISTRO_NAME is not currently supported.
You can open an issue on $(hyperlink Github "$ISSUES_URL") with your system \
details to add it as supported."
  exit 1
fi

# Ensuring the packages this script relies on are installed
for package in "${DEPS[@]}"; do
  bin="$(basename "$package")"
  if [[ "$bin" == "glib2" ]] || [[ "$bin" == "glib" ]]; then
    bin="gio"
  elif [[ "$bin" == "infozip" ]]; then
    bin="unzip"
  fi
  if ! getbin "$bin" > /dev/null; then
    echo "$bin is not installed, run ${BOLD}sudo $INSTALL_CMD $package${RESET} to install."
    exit 1
  fi
done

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
  RUN_STEAM="steam"
elif [[ "$STEAM_INSTALL" == "flatpak" ]]; then
  STEAM_DIR="$FLATPAK_STEAM_DIR"
  RUN_STEAM="flatpak run com.valvesoftware.Steam"
elif [[ "$STEAM_INSTALL" == "snap" ]]; then
  STEAM_DIR="$SNAP_STEAM_DIR"
  RUN_STEAM="snap run steam"
else
  echo "Invalid STEAM_INSTALL '$STEAM_INSTALL'"
  exit 1
fi

RUN_AC="$RUN_STEAM -applaunch 244210 %u"
AC_COMMON="$STEAM_DIR/steamapps/common/assettocorsa"
STEAM_CONFIG="$STEAM_DIR/config/config.vdf"
COMPAT_TOOLS_DIR="$STEAM_DIR/compatibilitytools.d"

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
COMPATDATA_DIR="$STEAMAPPS/compatdata"
AC_COMPATDATA_DIR="$STEAMAPPS/compatdata/244210"

# Warning about assetto being installed on an ntfs partition
INSTALLED_ON="$(findmnt -no SOURCE --target "$COMPATDATA_DIR")"
INSTALLED_ON="${INSTALLED_ON%\[/home\]}"
FS_TYPE="$(lsblk -no fstype "$INSTALLED_ON")"
[[ "$FS_TYPE" == "ntfs" ]] &&
  echo "${YELLOW}Assetto Corsa is installed on a NTFS partition. This will cause issues.${RESET}"

# Warning about low available space on the partition
FREE_SPACE="$(df -P "$COMPATDATA_DIR" | tail -1 | awk '{print $3}')"
(( FREE_SPACE < 1000000 )) &&
  echo "${YELLOW}The partition Assetto Corsa is installed on has less than 1GB of free space.${RESET}"

# Checking if Assetto Corsa is running
if pgrep "AssettoCorsa.ex" &> /dev/null; then
  if ask "Assetto Corsa is running. Stop Assetto Corsa to proceed?"; then
    pkill "AssettoCorsa.ex"
  else
    exit 1
  fi
fi

echo

# Asks the user a yes/no question using the given prompt and then runs the
# given command if the user selects "yes".
ask-to-run() {
  local prompt="$1"
  shift
  ask "$prompt" && "$@"
  echo
}

# Asking whether to delete start menu shortcut which might cause content manager to crash
CM_START_MENU_LNK="$AC_COMPATDATA_DIR/pfx/drive_c/users/steamuser/AppData/Roaming\
/Microsoft/Windows/Start Menu/Programs/Content Manager.lnk"
if [[ -f "$CM_START_MENU_LNK" ]]; then
  echo "Start Menu Shortcut for Content Manager found. This can cause crashes on launch."
  ask-to-run "Delete the shortcut?" run rm "$CM_START_MENU_LNK"
fi

install-proton-ge() {
  local download_url="https://github.com/GloriousEggroll/proton-ge-custom\
/releases/download/$PROTON_NAME/$PROTON_NAME-$CPU_ARCH.tar.gz"
  echo "Downloading..."
  run wget -q "$download_url" -P "temp/"
  local old_install_dir="$COMPAT_TOOLS_DIR/$PROTON_NAME-$CPU_ARCH"
  [[ -d "$old_install_dir" ]] &&
    run rm -rf "$old_install_dir"
  echo "Extracting..."
  run mkdir -p "$COMPAT_TOOLS_DIR"
  run tar -xzf "temp/$PROTON_NAME-$CPU_ARCH.tar.gz" -C "temp/"
  run cp -rfa "temp/$PROTON_NAME-$CPU_ARCH" "$COMPAT_TOOLS_DIR"
  run rm -rf "temp/"
}

[[ -d "$COMPAT_TOOLS_DIR/$PROTON_NAME-$CPU_ARCH" ]] &&
  verb="Reinstall" || verb="Install"
echo "${BOLD}$PROTON_NAME${RESET} is the latest tested version that works. \
Other versions may cause issues."
ask-to-run "$verb ${BOLD}$PROTON_NAME${RESET}?" install-proton-ge

dequote() {
  for arg; do
    arg="${arg#"\""}"
    arg="${arg%"\""}"
    echo "$arg"
  done
}

NL_STEAM_CONFIG="$(nl "$STEAM_CONFIG")"

get-proton-line-number() {
  local app_id="$1"
  local start_ln end_ln buf
  start_ln="$(grep "CompatToolMapping" <<< "$NL_STEAM_CONFIG" | awk '{print $1}')"
  end_ln="$(grep "priority" <<< "$NL_STEAM_CONFIG" | tail -n 1 | awk '{print $1}')"
  buf="$(sed -n "${start_ln},${end_ln}p" <<< "$NL_STEAM_CONFIG" | grep "$app_id")" ||
    return "$?"
  start_ln="$(head -n 1 <<< "$buf" | awk '{print $1}')"
  end_ln="$(sed -n "${start_ln},${end_ln}p" <<< "$NL_STEAM_CONFIG" | grep "}" | head -n 1 | awk '{print $1}')"
  sed -n "${start_ln},${end_ln}p" <<< "$NL_STEAM_CONFIG" | grep "name" | awk '{print $1}'
}

get-selected-proton() {
  local line_num
  line_num="$(get-proton-line-number 244210 || get-proton-line-number 0)"
  dequote "$(sed "${line_num}q;d" "$STEAM_CONFIG" | awk '{print $2}')"
}

set-selected-proton() {
  local line_num five_tabs replacement
  five_tabs=$'\t\t\t\t\t'
  replacement="$five_tabs\t\"name\""$'\t\t'"\"$PROTON_NAME-$CPU_ARCH\""
  if line_num="$(get-proton-line-number 244210)"; then
    run sed -i "${line_num}s/.*/$replacement/" "$STEAM_CONFIG"
  else
    line_num="$(get-proton-line-number 0)"
    line_num=$((line_num - 2))
    replacement="\
${five_tabs}\"244210\"
${five_tabs}{
$replacement
${five_tabs}\t\"config\"\t\t\"\"
${five_tabs}\t\"priority\"\t\t\"250\"
${five_tabs}}"
    awk -i inplace --assign x="$replacement" \
      "NR==${line_num}"' {print x} {print}' "$STEAM_CONFIG"
  fi
}

CHANGE_SELECTED_PROTON=false
SELECTED_PROTON="$(get-selected-proton)"
echo "Assetto Corsa is currently using $SELECTED_PROTON."
if [[ "$SELECTED_PROTON" != "$PROTON_NAME-$CPU_ARCH" ]]; then
  ask "Change to $PROTON_NAME?" &&
    CHANGE_SELECTED_PROTON=true
fi
echo

declare -A USER_NAME_TO_ID
LOGINUSERS_FILE="$STEAM_DIR/config/loginusers.vdf"
NL_LOGINUSERS="$(nl "$LOGINUSERS_FILE")"
while IFS= read -r line; do
  user_name="$(awk '{print $3}' <<< "$line")"
  user_name="$(dequote "$user_name")"
  line_num="$(awk '{print $1}' <<< "$line")"
  user_id_ln="$(head -n "$line_num" <<< "$NL_LOGINUSERS" | grep "{" | tail -n 1 | awk '{print $1}')"
  user_id_ln=$((user_id_ln - 1))
  user_id="$(sed -n "${user_id_ln}p" <<< "$NL_LOGINUSERS" | awk '{print $2}')"
  user_id="$(dequote "$user_id")"
  user_id=$((user_id - 76561197960265728))
  USER_NAME_TO_ID["$user_name"]="$user_id"
done <<< "$(grep "PersonaName" <<< "$NL_LOGINUSERS")"

N_USERS="${#USER_NAME_TO_ID[@]}"
SELECTED_USER_ID=""
if ((N_USERS < 1)); then
  echo "${RED}Could not find any logged in Steam users.{$RESET}"
  exit 1
elif ((N_USERS == 1)); then
  for key in "${!USER_NAME_TO_ID[@]}"; do
    SELECTED_USER_ID="${USER_NAME_TO_ID[$key]}"
    break
  done
elif ((N_USERS > 1)); then
  echo "Multiple logged in Steam users found."
  PS3="Select your account: "
  select key in "${!USER_NAME_TO_ID[@]}"; do
    SELECTED_USER_ID="${USER_NAME_TO_ID[$key]}"
    break
  done
fi

LOCALCONFIG_FILE="$STEAM_DIR/userdata/$SELECTED_USER_ID/config/localconfig.vdf"
NL_LOCALCONFIG="$(nl "$LOCALCONFIG_FILE")"

get-ac-localconfig-block() {
  while IFS= read -r line; do
    start_ln="$(awk '{print $1}' <<< "$line")"
    next_ln=$((start_ln + 1))
    next_word="$(sed -n "${next_ln}p" <<< "$NL_LOCALCONFIG" | awk '{print $2}')"
    [[ "$next_word" != "{" ]] &&
      continue
    depth=1
    cur_ln=$((next_ln + 1))
    while ((depth > 0)); do
      word="$(sed -n "${cur_ln}p" <<< "$NL_LOCALCONFIG" | awk '{print $2}')"
      if [[ "$word" == "{" ]]; then
        depth=$((depth + 1))
      elif [[ "$word" == "}" ]]; then
        depth=$((depth - 1))
      fi
      cur_ln=$((cur_ln + 1))
    done
    end_ln=$((cur_ln - 2))
    start_ln=$((start_ln + 2))
    sed -n "${start_ln},${end_ln}p" <<< "$NL_LOCALCONFIG"
    break
  done <<< "$(grep "244210" <<< "$NL_LOCALCONFIG")"
}

get-launch-options() {
  local block line words
  block="$(get-ac-localconfig-block)"
  line="$(grep "LaunchOptions" <<< "$block")" ||
    return 1
  read -ra words <<< "$line"
  dequote "${words[*]:2}"
}

set-launch-options() {
  local block line line_num replacement
  replacement=$'\t\t\t\t\t\t'"\"LaunchOptions\""$'\t\t'"\"$LAUNCH_OPTIONS\""
  block="$(get-ac-localconfig-block)"
  if line="$(grep "LaunchOptions" <<< "$block")"; then
    line_num="$(awk '{print $1}' <<< "$line")"
    run sed -i "${line_num}s/.*/$replacement/" "$LOCALCONFIG_FILE"
  else
    line_num="$(head -n 1 <<< "$block" | awk '{print $1}')"
    run awk -i inplace --assign x="$replacement" \
      "NR==${line_num}"' {print x} {print}' "$LOCALCONFIG_FILE"
  fi
}

if CURRENT_LAUNCH_OPTIONS="$(get-launch-options)"; then
  echo "Current launch options:"
  echo "${BOLD}${CURRENT_LAUNCH_OPTIONS}${RESET}"
fi

CHANGE_LAUNCH_OPTIONS=false
if [[ "$LAUNCH_OPTIONS" != "$CURRENT_LAUNCH_OPTIONS" ]]; then
  echo "Recommended launch options:"
  echo "${BOLD}${LAUNCH_OPTIONS}${RESET}"
  ask "Change to recommended launch options for Assetto Corsa?:" &&
    CHANGE_LAUNCH_OPTIONS=true
fi
echo

stop-steam() {
  run $RUN_STEAM "steam://exit"
  while pgrep "steam" &> /dev/null; do
    sleep 1
  done
}

start-steam() {
  $RUN_STEAM &> /dev/null & disown
}

if [[ "$CHANGE_SELECTED_PROTON" == true || "$CHANGE_LAUNCH_OPTIONS" == true ]]; then
  pgrep "steam" &> /dev/null
  IS_STEAM_RUNNING="$?"
  if [[ "$IS_STEAM_RUNNING" == "0" ]]; then
    echo "Steam requires a restart to apply these changes."
    ask "Restart Steam now?" || exit 1
    stop-steam
    echo
  fi
  [[ "$CHANGE_SELECTED_PROTON" == true ]] &&
    set-selected-proton
  [[ "$CHANGE_LAUNCH_OPTIONS" == true ]] &&
    set-launch-options
  [[ "$IS_STEAM_RUNNING" == "0" ]] &&
    run start-steam
fi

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
  local ac_config_dir="$AC_COMPATDATA_DIR/pfx/drive_c/users/steamuser/Documents/Assetto Corsa"
  local cm_config_dir="$AC_COMPATDATA_DIR/pfx/drive_c/users/steamuser/AppData/Local/AcTools Content Manager"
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
  if [[ -d "$AC_COMPATDATA_DIR/pfx" ]]; then
    echo "Deleting wineprefix..."
    run rm -rf "$AC_COMPATDATA_DIR"
  fi
  # Copying back the saved configs
  local -i copied=0
  if [[ -d "ac_configs/Assetto Corsa" ]]; then
    echo "Copying saved AC configs and presets..."
    run mkdir -p "$AC_COMPATDATA_DIR/pfx/drive_c/users/steamuser/Documents"
    run cp -r "ac_configs/Assetto Corsa" "$ac_config_dir"
    copied+=1
  fi
  if [[ -d "ac_configs/AcTools Content Manager" ]]; then
    echo "Copying saved CM configs and presets..."
    run mkdir -p "$AC_COMPATDATA_DIR/pfx/drive_c/users/steamuser/AppData/Local"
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

if [[ -f "$AC_COMPATDATA_DIR/pfx/user.reg" && -d "$AC_COMPATDATA_DIR/pfx/drive_c" ]]; then
  echo "Found existing wineprefix. Deleting it may solve AC not launching/crashing."
  ask-to-run "Delete the wineprefix and Content Manager? (preserves configs, \
presets and mods)" delete-wineprefix
fi

if [[ ! -d "$AC_COMPATDATA_DIR/pfx/drive_c/Program Files (x86)/Steam/config" ]]; then
  echo "\
Before proceeding, please do the following to generate the wineprefix:
 1. Launch Assetto Corsa with $PROTON_NAME.
 2. Wait until it launches (it'll take a while).
 3. Close Assetto Corsa.

Then start the script again, and skip the step which deletes the wineprefix."
  exit 1
fi

install-content-manager() {
  run wget -q "https://acstuff.club/app/latest.zip" -P "temp/"
  run unzip -q "temp/latest.zip" -d "temp/"
  [[ -e "$AC_COMMON/AssettoCorsa.exe" ]] &&
    [[ ! -e "$AC_COMMON/AssettoCorsa_original.exe" ]] &&
      run mv -n "$AC_COMMON/AssettoCorsa.exe" "$AC_COMMON/AssettoCorsa_original.exe"
  run rm "temp/latest.zip"
  run cp -r "temp/"* "$AC_COMMON/"
  run rm -rf "temp/"
  run mv "$AC_COMMON/Content Manager.exe" "$AC_COMMON/AssettoCorsa.exe"
  echo "When starting Content Manager, set the root Assetto Corsa folder to:"
  echo "${BOLD}Z:${AC_COMMON//\//\\}${RESET}"
}

[[ -f "$AC_COMMON/AssettoCorsa_original.exe" ]] &&
  verb="Reinstall" || verb="Install"
ask-to-run "$verb Content Manager?" install-content-manager

apply-content-manager-fixes() {
  echo "Installing fonts required for Content Manager..."
  run wget -q "https://files.acstuff.ru/shared/T0Zj/fonts.zip" -P "temp/"
  run unzip -qo "temp/fonts.zip" -d "temp/"
  run rm "temp/fonts.zip"
  run cp -r "temp/system" "$AC_COMMON/content/fonts/"
  run rm -rf "temp/"

  echo "Creating a symlink to loginusers.vdf..."
  local link_from="$STEAM_DIR/config/loginusers.vdf"
  local link_to="$AC_COMPATDATA_DIR/pfx/drive_c/Program Files (x86)/Steam/config/loginusers.vdf"
  run ln -sf "$link_from" "$link_to"

  local desktop_entry="$HOME/.local/share/applications/Assetto Corsa.desktop"
  if [[ ! -f "$desktop_entry" ]]; then
    echo "Assetto Corsa does not have a .desktop entry, ${BOLD}acmanager://${RESET} links will not work."
    return
  fi
  local mimeapps_list="$HOME/.config/mimeapps.list"
  if [[ -f "$mimeapps_list" ]]; then
    # Cleaning up previous modifications to mimeapps.list
    run sed "s|x-scheme-handler/acmanager=Assetto Corsa.desktop;||g" -i "$mimeapps_list"
    run sed "s|x-scheme-handler/acmanager=Assetto Corsa.desktop||g" -i "$mimeapps_list"
    run sed '$!N; /^\(.*\)\n\1$/!P; D' -i "$mimeapps_list"
  fi
  echo "Adding ability to open ${BOLD}acmanager://${RESET} URIs..."
  run sed "s|steam steam://rungameid/244210|$RUN_AC|g" -i "$desktop_entry"
  run gio mime "x-scheme-handler/acmanager" "Assetto Corsa.desktop"
  echo "Opening ${BOLD}acmanager://${RESET} URIs will only work if Content Manager/Assetto Corsa is not running already."
}

ask-to-run "Apply fixes for Content Manager?" apply-content-manager-fixes

install-csp() {
  echo "Downloading..."
  run wget -q "https://acstuff.club/patch/?get=$CSP_VERSION" -P "temp/"
  echo "Extracting..."
  # For some reason the downloaded file name is weird so we have to rename it
  run mv -f "temp/index.html?get=$CSP_VERSION" "temp/lights-patch-v$CSP_VERSION.zip"
  run unzip -qo "temp/lights-patch-v$CSP_VERSION.zip" -d "temp/"
  run rm "temp/lights-patch-v$CSP_VERSION.zip"
  run cp -r "temp/." "$AC_COMMON"
  run rm -rf "temp/"
}

CURRENT_CSP_VERSION=""
CSP_MANIFEST_FILE="$AC_COMMON/extension/config/data_manifest.ini"
if [[ -f "$CSP_MANIFEST_FILE" ]]; then
  CURRENT_CSP_VERSION="$(grep "SHADERS_PATCH=" "$CSP_MANIFEST_FILE")"
  CURRENT_CSP_VERSION="${CURRENT_CSP_VERSION#"SHADERS_PATCH="}"
fi
[[ "$CURRENT_CSP_VERSION" == "$CSP_VERSION" ]] &&
  verb="Reinstall" || verb="Install"
ask-to-run "$verb Custom Shaders Patch v$CSP_VERSION?" install-csp

apply-csp-fixes() {
  echo "Adding override for dwrite.dll..."
  local cmd='wine reg add "HKEY_CURRENT_USER\Software\Wine\DllOverrides" /v "dwrite" /d "native,builtin" /f'
  run protontricks -c "$cmd" 244210
  echo "Installing fonts required for CSP... (this might take a while)"
  # Add the STEAM_DIR environment variable to the protontricks command so that it can find the Steam installation path.
  export STEAM_DIR="$STEAM_DIR"
  run protontricks 244210 corefonts
}

ask-to-run "Apply fixes for CSP?" apply-csp-fixes

CSP_ALT_MAPPING_FILE="$AC_COMMON/extension/config/data_alt_mapping.ini"
if grep "\[NAMES_WINE\]" "$CSP_ALT_MAPPING_FILE" &> /dev/null; then
  # shellcheck disable=SC2016
  ask-to-run "Resolve some input mapping issues? (Only do this step if you \
have issues mapping your inputs)" \
    run sed '/\[NAMES_WINE\]/,$d' "$CSP_ALT_MAPPING_FILE" -i
fi

ask-to-run "Install DXVK? (can improve performance in some cases)" \
  run protontricks --no-background-wineserver 244210 dxvk

echo "${BOLD}All done!${RESET}"
