#!/usr/bin/env bash
# Adds the VPN tile and dialog to end4's right sidebar. Run it again after an end4 update.
source "$(dirname "$0")/installer/common.sh"

patch=$here/installer/end4.patch
helper=scripts/vpn/end4-vpn-helper

for command in cargo git jq nmcli; do
    command -v "$command" >/dev/null || die "$command is missing. Install it first."
done
[ -d "$ii" ] || die "end4's shell was not found in $ii."

mapfile -t new_files < <(cd "$here/src" && find . -type f -printf '%P\n' | sort)
new_files+=("$helper")
mapfile -t patched < <(patched_files "$patch")
old_files=()
first_time=yes
if [ -f "$state/files" ]; then
    mapfile -t old_files <"$state/files"
    first_time=no
fi

for file in "${new_files[@]}"; do
    if [ -e "$ii/$file" ] && ! printf '%s\n' "${old_files[@]}" | grep -qxF "$file"; then
        die "$ii/$file already exists and is not from end4-vpn."
    fi
done

stage_live "${patched[@]}"
if [ "$first_time" = no ]; then undo_patch; fi
cp -r "$stage/new" "$stage/original"
for file in "${patched[@]}"; do
    apply "$patch" "$stage/new" "$file" ||
        die "$file is different in this end4 version, so the VPN tile can't be added yet."
done

echo "Building the helper..."
cargo build --quiet --release --locked --manifest-path "$here/helper/Cargo.toml" ||
    die "The helper could not be built."

begin_changes "${new_files[@]}" "${patched[@]}" "${old_files[@]}"
for file in "${new_files[@]}"; do
    if [ "$file" = "$helper" ]; then
        install -Dm755 "$here/helper/target/release/end4-vpn-helper" "$ii/$file"
    else
        install -Dm644 "$here/src/$file" "$ii/$file"
    fi
done
for file in "${patched[@]}"; do
    cmp -s "$stage/new/$file" "$ii/$file" || cp "$stage/new/$file" "$ii/$file"
done
for file in "${old_files[@]}"; do
    printf '%s\n' "${new_files[@]}" | grep -qxF "$file" || remove_file "$file"
done

mkdir -p "$state/original"
cp -r "$stage/original/." "$state/original/"
cp "$patch" "$state/end4.patch"
printf '%s\n' "${new_files[@]}" >"$state/files"
trap - ERR INT TERM

echo "Installed in $ii."
toggles=.sidebar.quickToggles.android.toggles
if [ "$first_time" = yes ]; then
    if [ -f "$config" ] && jq -e "$toggles | type == \"array\"" "$config" >/dev/null 2>&1; then
        jq -e "$toggles | any(.type == \"vpn\")" "$config" >/dev/null ||
            change_config "$toggles += [{\"size\": 2, \"type\": \"vpn\"}]"
        echo "The VPN tile is in the right sidebar, after your other tiles."
    else
        echo "To show the tile: open the right sidebar, click the pencil, then click the VPN tile."
    fi
fi
pacman -Qq networkmanager-openvpn >/dev/null 2>&1 || echo "For OpenVPN configs, also install networkmanager-openvpn."
command -v kdialog >/dev/null || echo "To choose config files, also install kdialog."
