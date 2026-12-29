#!/usr/bin/env bash
# Takes the VPN tile and dialog out of end4's sidebar again. Saved VPN profiles stay.
source "$(dirname "$0")/installer/common.sh"

[ -f "$state/files" ] || die "end4-vpn is not installed."
for command in git jq; do
    command -v "$command" >/dev/null || die "$command is missing. Install it first."
done

mapfile -t files <"$state/files"
mapfile -t patched < <(patched_files "$state/end4.patch")
stage_live "${patched[@]}"
undo_patch

begin_changes "${patched[@]}" "${files[@]}"
for file in "${patched[@]}"; do
    cmp -s "$stage/new/$file" "$ii/$file" || cp "$stage/new/$file" "$ii/$file"
done
for file in "${files[@]}"; do remove_file "$file"; done
trap - ERR INT TERM

toggles=.sidebar.quickToggles.android.toggles
if [ -f "$config" ] && jq -e "$toggles | type == \"array\" and any(.type == \"vpn\")" "$config" >/dev/null 2>&1; then
    change_config "del($toggles[] | select(.type == \"vpn\"))"
fi
rm -rf -- "${state:?}"
echo "Removed. Your VPN profiles are still in NetworkManager: see them with 'nmcli connection'."
