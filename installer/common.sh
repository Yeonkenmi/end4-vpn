# Shared by install.sh and uninstall.sh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ii=${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii
config=${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json
state=${XDG_STATE_HOME:-$HOME/.local/state}/end4-vpn # what is installed: files, end4.patch, original/

die() {
    printf '%s\n' "$@" "Nothing was changed." >&2
    exit 1
}

patched_files() { sed -n 's#^+++ b/##p' "$1"; }

# git apply never guesses: lines may have moved, but the text around a change has to match.
apply() { # patch, folder, file, extra options
    (cd "$2" && GIT_CEILING_DIRECTORIES=$(dirname "$PWD") git apply --include="$3" "${@:4}" "$1" 2>/dev/null)
}

# Copies the end4 files we change from the live shell to $stage/new.
stage_live() {
    stage=$(mktemp -d)
    trap 'rm -rf "${stage:?}"' EXIT
    mkdir "$stage/new"
    local file
    for file in "$@"; do
        [ -f "$ii/$file" ] || die "This end4 version has no $file."
        install -Dm644 "$ii/$file" "$stage/new/$file"
    done
}

# Takes the installed changes out of $stage/new.
undo_patch() {
    local file
    while read -r file; do
        if apply "$state/end4.patch" "$stage/new" "$file" -R; then
            continue
        fi
        # An end4 update already put its own version back
        apply "$state/end4.patch" "$stage/new" "$file" --check ||
            die "The VPN lines in $ii/$file were edited, so they can't be removed safely."
    done < <(patched_files "$state/end4.patch")
}

# From here on a failure puts the live shell back as it was. Arguments: every file we may touch.
begin_changes() {
    touched=("$@")
    local file
    for file in "${touched[@]}"; do
        case "/$file/" in
        //* | */../*) die "Unexpected path in $state/files: $file" ;;
        esac
        if [ -e "$ii/$file" ]; then
            mkdir -p "$(dirname "$stage/backup/$file")"
            cp -p "$ii/$file" "$stage/backup/$file"
        fi
    done
    trap 'roll_back' ERR INT TERM
}

roll_back() {
    trap - ERR INT TERM
    set +e
    local file
    for file in "${touched[@]}"; do
        if [ -e "$stage/backup/$file" ]; then
            if ! cmp -s "$stage/backup/$file" "$ii/$file"; then
                mkdir -p "$(dirname "$ii/$file")"
                cp -p "$stage/backup/$file" "$ii/$file"
            fi
        else
            remove_file "$file"
        fi
    done
    echo "Something failed, so your shell was put back as it was." >&2
    exit 1
}

remove_file() {
    rm -f -- "${ii:?}/${1:?}"
    # Also the folders this leaves empty
    local folder
    folder=$(dirname "$1")
    while [ "$folder" != . ] && rmdir -- "${ii:?}/${folder:?}" 2>/dev/null; do folder=$(dirname "$folder"); done
}

change_config() { # jq filter
    jq "$1" "$config" >"$stage/config.json"
    # Written in place: the running shell watches this file
    cat "$stage/config.json" >"$config"
}
