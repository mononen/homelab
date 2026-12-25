#!/usr/bin/env bash
# Set a new random password for an application role on a NEW-cluster StackGres primary and store it
# in a sops Secret (Phase 7 step 5). The password is never printed.
#
# Usage: scripts/pg-rotate-password.sh <sgcluster> <role> <secret.sops.yaml> <secret-name> <key> [secret-namespace]
#   e.g. scripts/pg-rotate-password.sh ops harbor kubernetes/apps/development/harbor/app/secret.sops.yaml harbor-db password
# The file is created if missing (Secret <secret-name>, stringData.<key>), otherwise only
# stringData.<key> is set/replaced. NS=<ns> overrides the cluster namespace map.
set -euo pipefail

DB="${1:?cluster}"; ROLE="${2:?role}"; FILE="${3:?sops file}"; NAME="${4:?secret name}"; KEY="${5:?key}"; SECRET_NS="${6:-}"
case "${DB}" in
  ops) NS="${NS:-storage}" ;;
  prd-db-cluster) NS="${NS:-production}" ;;
  media-db-cluster) NS="${NS:-media}" ;;
  omniview-db) NS="${NS:-omniview-db}" ;;
  *) NS="${NS:?unknown cluster ${DB}; set NS}" ;;
esac
NEW_KUBECONFIG="${NEW_KUBECONFIG:-${HOME}/.kube/homelab-talos}"
: "${SOPS_AGE_KEY_FILE:=${HOME}/.config/sops/age/keys.txt}"
export SOPS_AGE_KEY_FILE
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"
new() { kubectl --kubeconfig "${NEW_KUBECONFIG}" "$@"; }

primary=""
for r in primary master; do
  primary="$(new get pods -n "${NS}" -l "stackgres.io/cluster-name=${DB},role=${r}" -o name | head -n1)"
  [[ -n "${primary}" ]] && break
done
[[ -n "${primary}" ]] || { echo "no primary for ${NS}/${DB}" >&2; exit 1; }

PW="$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | cut -c1-32)"
export PW KEY NAME SECRET_NS
# psql reads the statement from stdin, so the password never appears in argv.
printf "ALTER ROLE %s WITH LOGIN PASSWORD '%s';\n" "\"${ROLE}\"" "${PW}" \
  | new exec -i -n "${NS}" "${primary#pod/}" -c postgres-util -- psql -U postgres -q -v ON_ERROR_STOP=1 >/dev/null

mkdir -p "$(dirname "${FILE}")"
if [[ -f "${FILE}" ]]; then
  plain="$(sops -d "${FILE}")"
else
  plain="$(yq -n '.apiVersion = "v1" | .kind = "Secret" | .metadata.name = strenv(NAME) | .type = "Opaque"')"
  [[ -z "${SECRET_NS}" ]] || plain="$(printf '%s\n' "${plain}" | yq '.metadata.namespace = strenv(SECRET_NS)')"
fi
printf '%s\n' "${plain}" | yq '.stringData[strenv(KEY)] = strenv(PW)' \
  | sops -e --filename-override "${FILE}" --input-type yaml --output-type yaml /dev/stdin >"${FILE}.tmp"
mv "${FILE}.tmp" "${FILE}"
echo "role ${ROLE} on ${NS}/${DB}: new password stored in ${FILE} (${NAME}.${KEY})"
