#!/bin/zsh
set -euo pipefail
source "${0:A:h}/_common.zsh"

LARAVEL_BIN_DIR="${HOME}/.laravel/bin"
LARAVEL_ENV_SH="${HOME}/.config/laravel-cli/env.sh"
ZSHRC_MARKER='[[ -f "$HOME/.config/laravel-cli/env.sh" ]] && . "$HOME/.config/laravel-cli/env.sh"'

laravel_cli_on_path() {
    command_exists laravel && laravel --version 2>/dev/null | grep -q 'Laravel CLI'
}

# Drop bare installer appends; keep the guarded tracked zshrc line.
laravel_cli_strip_installer_zshrc() {
    local zshrc="${HOME}/.zshrc"
    [[ -e $zshrc ]] || return 0
    grep -qE '^\. "\$HOME/\.config/laravel-cli/env\.sh"$|# add binaries to PATH if they aren' "$zshrc" 2>/dev/null || return 0

    local tmp
    tmp=$(mktemp)
    awk '
        /^\. "\$HOME\/\.config\/laravel-cli\/env\.sh"$/ { next }
        /^\. "\$HOME\/\.laravel\/env"$/ { next }
        /# add binaries to PATH if they aren.t added yet/ { skip=1; next }
        skip && /PATH/ { next }
        skip && /case ":\$\{PATH\}:"/ { next }
        skip && /\*:\"\$HOME\/\.laravel\/bin\":\*/ { next }
        skip && /export PATH=/ { next }
        skip && /^esac$/ { skip=0; next }
        skip && /^[[:space:]]*$/ { next }
        skip { next }
        { print }
    ' "$zshrc" > "$tmp"

    if ! cmp -s "$zshrc" "$tmp"; then
        cat "$tmp" > "$zshrc"
        print_info "Removed Laravel CLI installer snippets from zshrc"
    fi
    rm -f "$tmp"
}

# With LARAVEL_CLI_NO_MODIFY_PATH the installer writes no env.sh, so write the
# one zshrc sources.
laravel_cli_ensure_env_sh() {
    [[ -f $LARAVEL_ENV_SH ]] && return 0
    mkdir -p "${LARAVEL_ENV_SH:h}"
    cat > "$LARAVEL_ENV_SH" <<'EOF'
#!/bin/sh
case ":${PATH}:" in
    *:"$HOME/.laravel/bin":*) ;;
    *) export PATH="$HOME/.laravel/bin:$PATH" ;;
esac
EOF
}

laravel_cli_ensure_zshrc() {
    laravel_cli_ensure_env_sh
    laravel_cli_strip_installer_zshrc
    local tracked="${DOTFILES_ROOT}/config/zshrc"
    [[ -f $tracked ]] || tracked="${HOME}/.zshrc"

    if grep -qxF "$ZSHRC_MARKER" "$tracked" 2>/dev/null; then
        print_success "zshrc already sources laravel-cli env.sh"
        return 0
    fi

    local tmp
    tmp=$(mktemp)
    awk -v marker="$ZSHRC_MARKER" '
        /^# Per-machine overrides/ && !done {
            print "# Laravel CLI (https://laravel.com/docs/installation) — run: dot php"
            print marker
            print ""
            done=1
        }
        { print }
        END {
            if (!done) {
                print ""
                print "# Laravel CLI (https://laravel.com/docs/installation) — run: dot php"
                print marker
            }
        }
    ' "$tracked" > "$tmp"
    cat "$tmp" > "$tracked"
    rm -f "$tmp"
    print_success "Added laravel-cli env.sh to zshrc"
}

php_install_laravel_cli() {
    print_step "Installing Laravel CLI..."
    if curl -fsSL https://laravel.com/install.sh | LARAVEL_CLI_NO_MODIFY_PATH=1 sh; then
        print_success "Laravel CLI installed → ${LARAVEL_BIN_DIR}/laravel"
    else
        print_error "Laravel CLI install failed"
        return 1
    fi

    [[ -x "${LARAVEL_BIN_DIR}/laravel" ]] || {
        print_error "laravel binary missing at ${LARAVEL_BIN_DIR}/laravel"
        return 1
    }

    laravel_cli_ensure_zshrc
    export PATH="${LARAVEL_BIN_DIR}:${PATH}"
    if laravel_cli_on_path; then
        print_info "$(laravel --version 2>/dev/null | head -n 1)"
    else
        print_warn "laravel on disk but version check failed — open a new shell"
    fi
}

cmd_apply() {
    for cmd in php pie composer; do
        if ! command_exists "$cmd"; then
            print_error "$cmd not found — run: dot brew"
            return 1
        fi
    done
    print_info "PHP: $(php --version | head -n 1)"
    print_info "pie: $(pie --version | head -n 1)"
    print_info "Composer: $(composer --version | head -n 1)"

    dot_load_composer_packages
    if (( ${#reply_composer_packages} == 0 )); then
        reply_composer_packages=(psy/psysh)
    fi
    print_step "Installing global Composer packages..."
    if composer global require "${reply_composer_packages[@]}"; then
        print_success "Global Composer packages installed"
    else
        print_error "Composer global require failed"
        return 1
    fi

    echo
    if laravel_cli_on_path; then
        print_info "Laravel CLI already installed ($(laravel --version 2>/dev/null | head -n 1))"
        laravel_cli_ensure_zshrc
    elif confirm_yn "Install Laravel CLI (laravel new / laravel …)?" yes; then
        php_install_laravel_cli || return 1
    else
        print_info "Skipping Laravel CLI"
    fi
}

cmd_check() {
    typeset -i err=0
    for cmd in php composer pie; do
        if command_exists "$cmd"; then
            print_success "$cmd on PATH"
        else
            print_warn "$cmd not on PATH — run: dot brew && dot php"
            err=1
        fi
    done
    if laravel_cli_on_path; then
        print_success "$(laravel --version 2>/dev/null | head -n 1)"
    else
        print_warn "Laravel CLI not installed — run: dot php"
    fi
    (( err == 0 ))
}

case "${1:-}" in
    apply) cmd_apply ;;
    check) cmd_check ;;
    *) print_error "Usage: php.zsh apply|check"; exit 1 ;;
esac
