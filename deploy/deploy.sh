#!/usr/bin/env bash
set -euo pipefail

COMPOSE_FILE="deploy/docker-compose.yaml"

usage() {
  cat <<'EOF'
Usage: docker-compose-build-all.sh [options] [service ...]

Options:
  -s, --service <name>      Add a service to TARGET_SERVICES (can be repeated).
  -o, --operation <command> Add an operation to run (e.g. "build --pull").
  -e, --env-file <path>     Use a specific env file (default: deploy/env/.env).
  -h, --help                Show this help and exit.

If no services are provided, all services are affected.
If no operations are provided, the default sequence is:
  1. down --remove-orphans
  2. build --pull
  3. up -d

The script skips "up" for services already running.
EOF
}

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required but not installed or not in PATH" >&2
  exit 1
fi

if ! command -v docker compose >/dev/null 2>&1; then
  echo "Docker Compose V2 is required (docker compose command)" >&2
  exit 1
fi

if [[ "${DOCKER_BUILDKIT:-}" != "1" ]]; then
  export DOCKER_BUILDKIT=1
  echo "Exported DOCKER_BUILDKIT=1 for build cache reuse"
fi

declare -a TARGET_SERVICES=()
declare -a OPERATIONS=()
COMPOSE_ENV_FILE_REL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--service)
      if [[ $# -lt 2 ]]; then
        echo "Missing value for $1" >&2
        exit 1
      fi
      TARGET_SERVICES+=("$2")
      shift 2
      ;;
    -o|--operation)
      if [[ $# -lt 2 ]]; then
        echo "Missing value for $1" >&2
        exit 1
      fi
      OPERATIONS+=("$2")
      shift 2
      ;;
    -e|--env-file)
      if [[ $# -lt 2 ]]; then
        echo "Missing value for $1" >&2
        exit 1
      fi
      COMPOSE_ENV_FILE_REL="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    *)
      TARGET_SERVICES+=("$1")
      shift
      ;;
  esac
done

if [[ $# -gt 0 ]]; then
  TARGET_SERVICES+=("$@")
fi

if [[ ${#OPERATIONS[@]} -eq 0 ]]; then
  OPERATIONS=("down --remove-orphans" "build --pull" "up -d")
fi

PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$PROJECT_ROOT"


ENV_FILE="$PROJECT_ROOT/$COMPOSE_ENV_FILE_REL"

if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
else
  echo "Required env file not found: $ENV_FILE" >&2
  echo "Set COMPOSE_ENV_FILE or copy $DEFAULT_ENV_FILE.example to $DEFAULT_ENV_FILE and adjust paths." >&2
  exit 1
fi

export COMPOSE_ENV_FILE="$ENV_FILE"

TARGET_DESC="all services"
if [[ ${#TARGET_SERVICES[@]} -gt 0 ]]; then
  TARGET_DESC="services: ${TARGET_SERVICES[*]}"
fi

echo "Operations to run:"
for op in "${OPERATIONS[@]}"; do
  echo "  - $op"
done
echo "Targeting $TARGET_DESC"

read -r -p "Proceed with the operations above? [y/N] " response
response=${response:-N}
if [[ ! $response =~ ^[Yy]$ ]]; then
  echo "Aborted by user"
  exit 0
fi

run_down() {
  local -a args=("$@")
  if [[ ${#TARGET_SERVICES[@]} -eq 0 ]]; then
    echo "Running: docker compose -f $COMPOSE_FILE down ${args[*]}"
    docker compose -f "$COMPOSE_FILE" down "${args[@]}"
    return
  fi

  echo "Stopping services: ${TARGET_SERVICES[*]}"
  docker compose -f "$COMPOSE_FILE" stop "${TARGET_SERVICES[@]}"
  echo "Removing services: ${TARGET_SERVICES[*]}"
  docker compose -f "$COMPOSE_FILE" rm -f "${TARGET_SERVICES[@]}"

  if printf '%s\n' "${args[@]}" | grep -q -- '--remove-orphans'; then
    echo "Note: --remove-orphans not applied when targeting specific services."
  fi
}

run_build() {
  local -a args=("$@")
  echo "Running: docker compose -f $COMPOSE_FILE build ${args[*]} ${TARGET_SERVICES[*]:-<all>}"
  docker compose -f "$COMPOSE_FILE" build "${args[@]}" "${TARGET_SERVICES[@]}"
}

run_up() {
  local -a args=("$@")
  if [[ ${#TARGET_SERVICES[@]} -eq 0 ]]; then
    echo "Running: docker compose -f $COMPOSE_FILE up ${args[*]}"
    docker compose -f "$COMPOSE_FILE" up "${args[@]}"
    return
  fi

  mapfile -t running_services < <(docker compose -f "$COMPOSE_FILE" ps --services --filter "status=running")
  declare -A running_map=()
  for svc in "${running_services[@]}"; do
    [[ -n "$svc" ]] || continue
    running_map["$svc"]=1
  done

  local -a to_start=()
  for svc in "${TARGET_SERVICES[@]}"; do
    if [[ -n "${running_map[$svc]:-}" ]]; then
      echo "Service '$svc' already running; skipping 'up'."
    else
      to_start+=("$svc")
    fi
  done

  if [[ ${#to_start[@]} -eq 0 ]]; then
    echo "All target services already running; skipping 'up'."
    return
  fi

  echo "Running: docker compose -f $COMPOSE_FILE up ${args[*]} ${to_start[*]}"
  docker compose -f "$COMPOSE_FILE" up "${args[@]}" "${to_start[@]}"
}

run_generic() {
  local cmd=$1
  shift
  local -a args=("$@")
  echo "Running: docker compose -f $COMPOSE_FILE $cmd ${args[*]} ${TARGET_SERVICES[*]:-<all>}"
  docker compose -f "$COMPOSE_FILE" "$cmd" "${args[@]}" "${TARGET_SERVICES[@]}"
}

for op in "${OPERATIONS[@]}"; do
  read -r -a tokens <<< "$op"
  if [[ ${#tokens[@]} -eq 0 ]]; then
    continue
  fi
  cmd=${tokens[0]}
  args=("${tokens[@]:1}")

  case "$cmd" in
    down)
      run_down "${args[@]}"
      ;;
    build)
      run_build "${args[@]}"
      ;;
    up)
      run_up "${args[@]}"
      ;;
    *)
      run_generic "$cmd" "${args[@]}"
      ;;
  esac
done

docker compose -f "$COMPOSE_FILE" ps "${TARGET_SERVICES[@]}"
