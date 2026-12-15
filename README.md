# opencode_docker_container

A small set of helper scripts to build a Docker image, create a container,
and run the OpenCode web-based editor on Windows. The repository provides
convenience PowerShell scripts to build the image, create the container and
start it with a secure, restricted runtime configuration so the editor has
limited access to your host filesystem.

**Purpose**
- **Build**: create a Docker image containing OpenCode and its runtime.
- **Create**: assemble the image with appropriate UID/GID build args.
- **Run**: launch a hardened Docker container that mounts your projects
	folder into the container at `/workspace`.

**Why run OpenCode in a container?**
- Isolation: the editor runs inside a container so it cannot freely access
	your full host filesystem — only the folder you explicitly mount is
	available to the service.
- Hardening: the container is started with reduced capabilities, no-new-
	privileges and other runtime limits to reduce risk.

**Prerequisites**
- Docker Desktop for Windows (WSL2 backend recommended)
- Git
- PowerShell (Windows PowerShell 5.1 or PowerShell Core)

**Quickstart (Windows)**
1. Clone this repository into your regular Git/projects folder. For example:

		```powershell
		cd C:\Users\YourUser\git
		git clone <repository-url> opencode_docker_container
		cd opencode_docker_container
		```

2. Build the image (recommended):

		```powershell
		pwsh .\create-container.ps1
		# or, if you prefer the simpler builder:
		pwsh .\build-image.ps1 -ImageName opencode-web -ImageTag latest
		```

3. Start the container (defaults: port 9090, mounts parent folder to /workspace):

		```powershell
		pwsh .\start-container.ps1
		```

4. Optional: override defaults (mount a different folder, change port/password):

		```powershell
		pwsh .\start-container.ps1 -ProjectsDir 'D:\work' -HostPort 8080 -OpenCodeServerPassword 'mypassword'
		# or via environment variable
		$env:PROJECTS_DIR='D:\work'; pwsh .\start-container.ps1
		```

**Accessing your files from the OpenCode UI**
- The host folder that is mounted into the container is exposed inside the
	editor at `/workspace/`. Use the OpenCode file browser or navigate directly
	to `/workspace/` in the web UI to open and edit your project files.

**Defaults & useful notes**
- Default image name/tag: `opencode-web:latest` (see [create-container.ps1](create-container.ps1)).
- Default container name: `opencode-web` and default host port `9090` (see [start-container.ps1](start-container.ps1)).
- Default web user: `opencode`. The default password can be changed with the
	`-OpenCodeServerPassword` parameter or `OPENCODE_SERVER_PASSWORD` environment variable.
- Resource limits: `16g` memory and `512` pids by default. Override with
	`-MemoryLimit` / `-PidsLimit` (or `MEMORY_LIMIT` / `PIDS_LIMIT`).
- Log level: `INFO` by default. Use `-LogLevel DEBUG` (or `OPENCODE_LOG_LEVEL=DEBUG`) when reproducing a bug.

**Playwright / headless browser support**
- The image pre-installs `@playwright/test@1.66.0` globally (which bundles the
  `playwright` CLI), plus Chromium and all of Chromium's system libraries, so
  agents can drive a real browser without root or sudo.
- Browser binaries live in `PLAYWRIGHT_BROWSERS_PATH`
  (`/home/opencode/.cache/ms-playwright`) inside the image, owned by the `opencode` user.
- For projects using `@playwright/test` + `@axe-core/playwright` (accessibility
  testing), the normal workflow works as-is: `npm install` in the project,
  then `npx playwright test`. `@axe-core/playwright` resolves from the
  project's `node_modules` (its peer `playwright-core >= 1.0.0` is satisfied).
- If a project pins a different Playwright version, run
  `npx playwright install chromium` inside the container (no root needed) to fetch
  the matching browser build.
- Quick check inside the container:
  `docker exec -it opencode-web playwright --version` and
  `docker exec -it opencode-web npx playwright screenshot https://example.com /tmp/shot.png`
  (or just `chromium --version`-style smoke test via the Playwright CLI).

**Debugging crashes**
- The container runs [opencode-run.sh](opencode-run.sh), which starts `opencode web` in the
	background. The startup banner (the URL line) goes to
	`~/.local/share/opencode/log/console.log` instead of holding up the terminal.
- If opencode crashes, the wrapper prints a post-mortem to `docker logs`: the exit
	code, the cgroup OOM counters (`/sys/fs/cgroup/memory.events`, `memory.peak`),
	and the tail of both `console.log` and `opencode.log`.
- `start-container.ps1` saves the previous run's logs to `./logs/<timestamp>/`
	before removing the container, so a restart does not destroy the evidence.
- After a crash, run `.\postmortem.ps1` to collect container state, OOM events,
	Docker logs and OpenCode logs into `./logs/<timestamp>/`.
- Exit code guide: `137` = SIGKILL (OOM or force-stop), `139` = segfault,
	`134` = abort (often a heap OOM), `143` = SIGTERM.

**Security & cleanup**
- The container is started with reduced privileges and resource limits. Only
	the folder you mount (the `ProjectsDir`) is available to the editor.
- Stop and remove the container with the standard Docker commands:

		```powershell
		docker logs -f opencode-web
		docker stop opencode-web
		docker rm opencode-web
		```

See the helper scripts for more options: [build-image.ps1](build-image.ps1),
[create-container.ps1](create-container.ps1), [start-container.ps1](start-container.ps1),
and [postmortem.ps1](postmortem.ps1).
