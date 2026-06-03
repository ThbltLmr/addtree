# addtree - Create a git worktree from a branch name
# Usage: addtree <branch-name>
# Example: addtree feat/new-thing → creates worktree at ../feat-new-thing
#
# Add to your .bashrc/.zshrc:
#   source /path/to/scripts/addtree

addtree() {
    # --- Argument validation ---
    if [[ $# -eq 0 ]]; then
        echo "Usage: addtree <branch-name>"
        echo "Example: addtree feat/new-thing → creates worktree at ../feat-new-thing"
        return 1
    fi
    if [[ $# -gt 1 ]]; then
        echo "Error: too many arguments"
        echo "Usage: addtree <branch-name>"
        return 1
    fi

    local branch="$1"

    # --- Must be inside a git repo ---
    local source_dir
    source_dir="$(git rev-parse --show-toplevel 2>/dev/null)" || {
        echo "Error: not inside a git repository"
        return 1
    }

    # --- Derive worktree directory ---
    local dir_name="${branch//\//-}"
    local worktree_path
    worktree_path="$(dirname "$source_dir")/$dir_name"

    if [[ -d "$worktree_path" ]]; then
        echo "Error: target directory already exists: $worktree_path"
        return 1
    fi

    # --- Smart branch detection ---
    if git show-ref --verify --quiet "refs/heads/$branch" 2>/dev/null; then
        echo "Local branch '$branch' found"
        git worktree add "$worktree_path" "$branch" || return 1
    elif git show-ref --verify --quiet "refs/remotes/origin/$branch" 2>/dev/null; then
        echo "Remote branch 'origin/$branch' found"
        git worktree add "$worktree_path" "$branch" || return 1
    else
        echo "Branch '$branch' not found, creating new branch"
        git worktree add -b "$branch" "$worktree_path" || return 1
    fi

    # --- Copy .env files (recursive) ---
    local copied=()
    while IFS= read -r -d '' env_file; do
        local rel_path="${env_file#$source_dir/}"
        local target_dir="$worktree_path/$(dirname "$rel_path")"
        mkdir -p "$target_dir"
        cp "$env_file" "$worktree_path/$rel_path"
        copied+=("$rel_path")
    done < <(find "$source_dir" -maxdepth 10 \
        \( -name ".env" -o -name ".env.local" -o -name ".env.test" -o -name ".env.ci" \) \
        -not -path "*/.git/*" \
        -not -path "*/node_modules/*" \
        -print0)

    if [[ ${#copied[@]} -gt 0 ]]; then
        echo "Copied env files: ${copied[*]}"
    fi

    # --- Copy agentic instruction files/folders (root-level) ---
    local agent_items=(".claude" ".agents" "CLAUDE.md" "AGENTS.md" "CLAUDE.local.md")
    local copied_agents=()
    local item
    for item in "${agent_items[@]}"; do
        if [[ -e "$source_dir/$item" ]]; then
            cp -R "$source_dir/$item" "$worktree_path/$item"
            copied_agents+=("$item")
        fi
    done

    if [[ ${#copied_agents[@]} -gt 0 ]]; then
        echo "Copied agentic instructions: ${copied_agents[*]}"
    fi

    # --- Change to the new worktree ---
    cd "$worktree_path" || return 1
    echo "Changed directory to: $worktree_path"

    # --- Auto-detect and run install commands ---
    if [[ -f "package.json" ]]; then
        local cmd=""
        if [[ -f "bun.lockb" || -f "bun.lock" ]]; then
            cmd="bun"
        elif [[ -f "pnpm-lock.yaml" ]]; then
            cmd="pnpm"
        elif [[ -f "yarn.lock" ]]; then
            cmd="yarn"
        elif [[ -f "package-lock.json" ]]; then
            cmd="npm"
        else
            # Check packageManager field in package.json
            local pm
            pm=$(grep -o '"packageManager"[[:space:]]*:[[:space:]]*"[^"]*"' package.json 2>/dev/null | head -1)
            if [[ -n "$pm" ]]; then
                pm=$(echo "$pm" | sed 's/.*"packageManager"[[:space:]]*:[[:space:]]*"//;s/@.*//')
                case "$pm" in
                    bun|pnpm|yarn|npm) cmd="$pm" ;;
                esac
            fi
        fi

        if [[ -n "$cmd" ]]; then
            if command -v "$cmd" >/dev/null 2>&1; then
                echo "Running $cmd install..."
                "$cmd" install
            else
                echo "Warning: $cmd not found, skipping install"
            fi
        fi
    elif [[ -f "go.mod" ]]; then
        if command -v go >/dev/null 2>&1; then
            echo "Running go mod download..."
            go mod download
        else
            echo "Warning: go not found, skipping install"
        fi
    elif [[ -f "Cargo.toml" ]]; then
        if command -v cargo >/dev/null 2>&1; then
            echo "Running cargo fetch..."
            cargo fetch
        else
            echo "Warning: cargo not found, skipping install"
        fi
    fi
}
