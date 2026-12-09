# zoxide: records every visited directory (PROMPT_COMMAND hook) + z/zi commands
# loads last among ~/.bash/*.sh so the hook lands after trueline's prompt setup
eval "$(/usr/bin/zoxide init bash)"

# zoxide's z uses builtin cd, which skips the venv-activating cd() —
# jump through the wrapper so entering a project activates its venv
function z() {
    local dir
    dir="$(command zoxide query --exclude "$PWD" -- "$@")" || return 1
    cd "$dir"
}
