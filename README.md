# rsbx

Interactive launcher for coding agents (Claude Code by default) in [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/). Opens, creates, stops and removes sandboxes via `gum` and `fzf` menus.

## Install

Requires macOS 14+ on Apple silicon.

```sh
brew trust docker/tap
brew bundle
sbx login
ln -s "$PWD/rsbx" ~/.local/bin/rsbx  # or any other directory on your PATH
```

## Usage

```sh
rsbx            # interactive
rsbx NAME       # open the existing sandbox NAME directly, no menus
rsbx --dry-run  # print the sbx commands instead of running them
```

Esc goes back one step (for example, from the sandbox picker back to the main menu, so you can choose "Create" instead). Esc on the main menu, or Ctrl-C at any point, quits.

Pick projects from the directories in `$GIT_PROJECTS_ROOT` (default: `~`) to mount into the sandbox VM at the same paths as on the host. The agent starts in the one you choose as primary. `GIT_PROJECTS_ROOT` takes a colon-separated list, like `PATH`, so projects can stay in separate directories (for example, one per org with its own git identity):

```sh
export GIT_PROJECTS_ROOT="$HOME/work/acme:$HOME/work/personal"
```

With one root the list shows project names; with several it shows `~/...` paths so that same-named projects stay distinct.

Each sandbox is a separate named VM (default `<agent>-<project>`, e.g. `claude-myapp`) with its own mounts, so you can keep one per project and run several at once. Run `rsbx` again to reopen, stop or remove them.

Before each launch, `rsbx` copies the git `user.name` and `user.email` that apply to the primary project (honoring `include` and `includeIf`) into the sandbox's `/etc/sandbox-persistent.sh`, so the agent's commits are authored as you rather than `agent@<sandbox>.docker.internal`.

When it creates a sandbox, `rsbx` stores your host's GitHub token (`gh auth token`) as that sandbox's `github` secret, so `git push` and `gh` work inside without `gh auth login`. `gh auth status` in the sandbox still reports logged out; that's expected. It's skipped with a warning if `gh` isn't installed or logged in on the host.

## Build directories

Projects are shared with your Mac, so a `.venv` or `node_modules` built in the sandbox would put Linux binaries in your checkout (and break tools like `ruff` on the Mac). To prevent this, `rsbx` mounts a sandbox-only directory over each project's build directories on every launch: `node_modules`, `.venv`, `target`, `.direnv`, Go's `bin`/`dist`, and the Zig, Elixir and Haskell equivalents. The Mac and the sandbox each keep their own, so run `uv sync`, `npm install` etc. once in each sandbox. Missing directories are created empty in your checkout so there is something to mount over.

Projects created mid-session aren't covered until the next launch. As a fallback for uv, the sandbox sets `UV_PROJECT_ENVIRONMENT=.venv-linux`, and `rsbx` adds `.venv-linux/` to `.git/info/exclude`.

If a `.venv` already has Linux binaries, rebuild it on the Mac: `rm -rf .venv && uv sync`.

## Disk space

Every so often sbx builds a new image for the sandboxes you create, a full copy of about 1.5 GB that shares nothing with older ones. `sbx rm` keeps these images even after the last sandbox using one is gone, so they pile up. Recreating sandboxes to save space makes it worse.

After **Remove sandboxes**, `rsbx` removes the sbx-built images (`sandbox-kit-assembled` and `sbx/<agent>` for the current `RSBX_AGENT`) that no sandbox uses any more, stopped sandboxes included. Then it prints `sbx df`. To clean up without removing a sandbox, choose **Remove unused images** from the main menu. The base `sandbox-templates` image is kept because new sandboxes are built from it. So is any image a sandbox still uses, because a sandbox needs the image it was created from. `rsbx --dry-run` lists the `sbx template rm` commands without running them.

`rsbx` works out which images are in use from the `sbx df -v` table. If that table's layout changes, it warns and removes nothing.

A sandbox's own disk only grows. Deleting files inside it doesn't give the space back to the host, so its `SIZE` in `sbx df -v` stays at the most it has ever held. The freed space is reused before the disk grows again. To get that space back, remove the sandbox and create it again.

## Environment variables

To give sandboxes environment variables (API keys and so on), put them in sops-encrypted dotenv files in `~/.config/rsbx/` (or `$XDG_CONFIG_HOME/rsbx/`). `rsbx` loads every file ending in `enc.env` there:

```sh
mkdir -p ~/.config/rsbx
cat > ~/.config/rsbx/api.env <<'EOF'
OPENAI_API_KEY=sk-...
STRIPE_KEY=rk_test_...
EOF
sops encrypt --output ~/.config/rsbx/api.enc.env ~/.config/rsbx/api.env
rm ~/.config/rsbx/api.env
```

sops needs a key set up first, for example an age key and a `.sops.yaml` creation rule; see the [sops docs](https://github.com/getsops/sops#usage). To change a file, run `sops edit ~/.config/rsbx/api.enc.env`.

Each line is `KEY=value`. The value is everything after the first `=`, taken literally, so don't quote it. Blank lines and lines starting with `#` are skipped, and so are lines whose key isn't a valid shell variable name (with a warning). When the same key is in more than one file, the file that sorts last wins.

The variables are loaded on every launch, not when the sandbox is created, so you never have to recreate a sandbox to change them. Before each `sbx run`, `rsbx` decrypts the files on the host and replaces the variables it wrote into the sandbox's `/etc/sandbox-persistent.sh` last time. The decrypted values go to the sandbox over stdin, so they never appear in a command line. That file is sourced before every shell command in the sandbox, so a sandbox that's already running sees the new values in its next command.

- **Deleted file:** its variables are removed from the sandbox at the next launch. Deleting every file clears them all.
- **File that fails to decrypt:** its variables keep their values from the last launch, and you get a warning. The other files still update.
- **`sops` not installed:** nothing changes, and you get a warning. Install it with `brew install sops`.

## Agent

New sandboxes run the sbx agent named by `RSBX_AGENT` (default `claude`; for example `export RSBX_AGENT=codex`). Opening an existing sandbox runs whatever agent it was created with. Host-side agent config comes from `~/.agents`, not from any one agent's directory, so swapping the agent doesn't move your skills or instructions.

## Skills and global instructions

Before each launch, `rsbx` runs `sbx skills import --force`, copying skills from `~/.agents/skills` into sbx's shared store. (sbx also scans `~/.claude/skills`, `~/.cursor/skills` and so on after it, and the first copy of each name wins, so keep your skills in `~/.agents/skills`.) Sandboxes see them in their agent's skills directory (`~/.claude/skills` for Claude) from their next start, so stop a running sandbox (`rsbx` → Stop) to pick up new skills. Skills deleted on the host stay in the store until `sbx skills rm <name>`.

Sandboxes don't read your user-level agent config from the host, so `rsbx` also copies `~/.agents/AGENTS.md` into the sandbox's `~/.agents/AGENTS.md` before each launch, and adds an import of it (`@~/.agents/AGENTS.md`) at the end of the agent's own global instructions, `~/.claude/CLAUDE.md` for Claude. The rules the sandbox image ships in that file stay, with yours on top; keep yours from contradicting them (for example, git in a sandbox pushes over HTTPS, not SSH). Edits on the host reach the sandbox at the next launch; an agent session that's already running keeps what it loaded. Deleting the host file removes the copy and the import at the next launch.

